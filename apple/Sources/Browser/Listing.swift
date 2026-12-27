//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import Foundation

///////////////////////////////////////////////////////////////////////
// Never forward authorization, even to a redirect on the same host. //
///////////////////////////////////////////////////////////////////////
final class DirectOnly: NSObject, URLSessionTaskDelegate {
   ///////////////////////////////////////////////////////
   // Leave the original response for the status check. //
   ///////////////////////////////////////////////////////
   func urlSession(
      _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest
   ) async -> URLRequest? {
      nil
   }
}

////////////////////////////////////////////////////////////////////////
// Keep only the qualified repository name for display and selection. //
////////////////////////////////////////////////////////////////////////
private struct Repository: Decodable {
   let fullName: String
}

//////////////////////////////////////////////////////////////////////////////////
// An absent host selects GitHub. Gitea accepts a trusted HTTPS authority only. //
//////////////////////////////////////////////////////////////////////////////////
struct Listing: Sendable {
   static let tokenBytes: ClosedRange<UInt8> = 33...126

   let host: String?

   let token: String

   ////////////////////////////////////////////////////////////////////////////
   // Build each page locally so server links cannot change the destination. //
   ////////////////////////////////////////////////////////////////////////////
   func request(page: Int) throws -> URLRequest {
      let maxDomainBytes = 253
      let maxAuthorityBytes = maxDomainBytes + ":65535".utf8.count
      let httpsPort = 443
      let authority = host ?? "api.github.com"
      guard authority.utf8.count <= maxAuthorityBytes,
         authority.wholeMatch(of: /[A-Za-z0-9.-]+(:[1-9][0-9]{0,4})?/) != nil,
         let domain = authority.split(separator: ":").first, domain.utf8.count <= maxDomainBytes,
         domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
            $0.wholeMatch(of: /[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?/) != nil
         }),
         var parts = URLComponents(string: "https://\(authority)"),
         (1...Int(UInt16.max)).contains(parts.port ?? httpsPort),
         !token.isEmpty, token.utf8.allSatisfy(Self.tokenBytes.contains)
      else { throw URLError(.badURL) }
      parts.path = host == nil ? "/user/repos" : "/api/v1/user/repos"
      let size = URLQueryItem(name: host == nil ? "per_page" : "limit", value: "50")
      parts.queryItems = [URLQueryItem(name: "page", value: String(page)), size]
      guard let url = parts.url else { throw URLError(.badURL) }
      var request = URLRequest(url: url)
      let scheme = host == nil ? "Bearer" : "token"
      request.setValue("\(scheme) \(token)", forHTTPHeaderField: "Authorization")
      return request
   }

   //////////////////////////////////////////////////////////////////////////
   // Short pages can reflect a lower server limit. Stop on an empty page. //
   //////////////////////////////////////////////////////////////////////////
   func names(fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)) async throws -> [String] {
      var names = Set<String>()
      let decoder = JSONDecoder()
      decoder.keyDecodingStrategy = .convertFromSnakeCase
      let maxPages = 500
      let httpOK = 200
      for page in 1...maxPages {
         try Task.checkCancellation()
         let (data, response) = try await fetch(request(page: page))
         guard let http = response as? HTTPURLResponse, http.statusCode == httpOK else {
            throw URLError(.badServerResponse)
         }
         let rows = try decoder.decode([Repository].self, from: data)
         if rows.isEmpty { return names.sorted() }
         let count = names.count
         names.formUnion(rows.map(\.fullName))
         guard count < names.count else { throw URLError(.cannotParseResponse) }
      }
      throw URLError(.dataLengthExceedsMaximum)
   }

   ////////////////////////////////////////////////////////////////////////////
   // Use an isolated session for each load and discard its state afterward. //
   ////////////////////////////////////////////////////////////////////////////
   func load() async throws -> [String] {
      let config = URLSessionConfiguration.ephemeral
      config.urlCredentialStorage = nil
      config.urlCache = nil
      config.httpCookieStorage = nil
      let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
      defer { session.invalidateAndCancel() }
      return try await names { try await session.data(for: $0) }
   }
}
