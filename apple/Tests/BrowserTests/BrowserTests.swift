//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import Foundation
import Testing

@testable import Browser

/////////////////////////////////////////////////////////////////////////////
// Verify both endpoints, authorization and short-page pagination offline. //
/////////////////////////////////////////////////////////////////////////////
@Test(arguments: [nil, "git.example.org:8443"] as [String?])
func pages(host: String?) async throws {
   let listing = Listing(host: host, token: "fixture")
   let prefix = host.map { "https://\($0)/api/v1/user/repos" } ?? "https://api.github.com/user/repos"
   let names = try await listing.names { request in
      let url = try #require(request.url)
      let key = host == nil ? "per_page" : "limit"
      let page = url.query == "page=1&\(key)=50" ? 1 : 2
      #expect(url.absoluteString == "\(prefix)?page=\(page)&\(key)=50")
      #expect(request.httpMethod == "GET")
      let auth = host == nil ? "Bearer fixture" : "token fixture"
      #expect(request.value(forHTTPHeaderField: "Authorization") == auth)
      let body = page == 1 ? #"[{"full_name":"org/lib"},{"full_name":"org/lib"}]"# : "[]"
      let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (Data(body.utf8), response)
   }
   #expect(names == ["org/lib"])
}

////////////////////////////////////////////////////////////////////////////
// Refuse ambiguous destinations, header injection and redirect requests. //
////////////////////////////////////////////////////////////////////////////
@Test func boundaries() async throws {
   for host in ["", "http://git", "git@evil", "git/path", "git?x", "git#x", "git:65536"] {
      #expect(throws: URLError.self) { try Listing(host: host, token: "fixture").request(page: 1) }
   }
   #expect(throws: URLError.self) { try Listing(host: nil, token: "x\r\ny").request(page: 1) }
   let url = URL(string: "https://example.org")!
   let session = URLSession(configuration: .ephemeral)
   defer { session.invalidateAndCancel() }
   let response = try #require(HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil, headerFields: nil))
   let next = await DirectOnly().urlSession(
      session, task: session.dataTask(with: url), willPerformHTTPRedirection: response, newRequest: URLRequest(url: url)
   )
   #expect(next == nil)
}

/////////////////////////////////////////////////////////////////////////////////
// Ignore stale completions, including loaders that do not honor cancellation. //
/////////////////////////////////////////////////////////////////////////////////
@Test @MainActor func selection() async {
   let browser = Browser()
   browser.service = .github
   browser.token = "fixture"
   browser.refresh { _ in ["one/app", "two/lib"] }
   await browser.task?.value
   browser.toggle("one/app")
   browser.filter = "LIB"
   #expect(browser.visible == ["two/lib"])
   browser.refresh { _ in [] }
   let stale = browser.task
   browser.cancel()
   await stale?.value
   #expect(browser.selected == ["one/app"])
   browser.service = .gitea
   #expect(browser.token.isEmpty && browser.names.isEmpty && browser.selected.isEmpty)
}

////////////////////////////////////////////////////////////
// Repeated pages and denied requests must fail the load. //
////////////////////////////////////////////////////////////
@Test(arguments: [200, 403]) func rejectIncomplete(status: Int) async {
   await #expect(throws: URLError.self) {
      try await Listing(host: nil, token: "fixture").names { request in
         let url = try #require(request.url)
         let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
         return (Data(#"[{"full_name":"org/lib"}]"#.utf8), response)
      }
   }
}

////////////////////////////////////////////////////////////////////////
// A failed transfer must not suppress later repositories in a batch. //
////////////////////////////////////////////////////////////////////////
@Test @MainActor func partialSync() async throws {
   let browser = Browser()
   browser.service = .github
   browser.token = "api"
   browser.gitToken = "git"
   browser.names = ["one/app", "two/lib"]
   browser.toggle("one/app")
   browser.toggle("two/lib")
   browser.requestSync()
   browser.confirmSync(try #require(browser.confirmation)) { checkout in
      if checkout.address.hasSuffix("/one/app.git") { throw Checkout.Failure.transfer }
      let progress = await browser.message
      #expect(progress == "Syncing 2 of 2 · two/lib")
      return checkout.address
   }
   await browser.task?.value
   #expect(browser.message == "Synced 1 of 2 · 1 failed")
   #expect(browser.failures == ["one/app · " + Checkout.Failure.transfer.rawValue])
}

////////////////////////////////////////////////////////////////////////
// Typing alone never dispatches. Only load may call the fake loader. //
////////////////////////////////////////////////////////////////////////
@Test @MainActor func commands() async {
   let browser = Browser()
   #expect(browser.service == .choose)
   browser.token = "fixture"
   browser.command = "load"
   browser.run { _ in
      Issue.record("Loaded without a service")
      return []
   }
   #expect(browser.task == nil)
   browser.service = .gitea
   browser.host = "example.org"
   browser.token = "fixture"
   browser.command = "load"
   #expect(browser.task == nil)
   browser.run { listing in
      #expect(listing.host == "example.org")
      return ["one/app", "two/lib"]
   }
   await browser.task?.value
   browser.toggle("one/app")
   browser.command = "filter LIB"
   browser.run()
   #expect(browser.visible == ["two/lib"])
   browser.command = "select all visible"
   browser.run()
   #expect(browser.selected == ["one/app", "two/lib"])
   browser.command = "clear"
   browser.run()
   #expect(browser.selected.isEmpty && browser.filter == "LIB")
   browser.command = "select all visible"
   browser.run()
   #expect(browser.selected == ["two/lib"])
   browser.command = "filter"
   browser.run()
   #expect(browser.filter.isEmpty)
   browser.command = "help"
   browser.run()
   #expect(browser.hint.contains("select all visible"))
   browser.service = .github
   #expect(browser.host.isEmpty && browser.token.isEmpty && browser.names.isEmpty)
}

///////////////////////////////////////////////////////////////////
// No chained instructions, credentials or textual confirmation. //
///////////////////////////////////////////////////////////////////
@Test @MainActor func staleConfirmation() throws {
   let browser = Browser()
   browser.service = .github
   browser.token = "fixture"
   browser.gitToken = "git"
   browser.names = ["one/app"]
   browser.toggle("one/app")
   for input in ["sync yes", "confirm", "token secret", "load secret", "filter a;sync", "clear\nload", "$(sync)"] {
      browser.command = input
      browser.run { _ in
         Issue.record("Unexpected load")
         return []
      }
      #expect(browser.command.isEmpty && browser.hint.hasPrefix("Unknown command"))
      #expect(browser.confirmation == nil && browser.task == nil && browser.filter.isEmpty)
      #expect(browser.token == "fixture" && browser.selected == ["one/app"])
   }
   browser.command = "sync"
   #expect(browser.confirmation == nil)
   browser.run()
   let old = try #require(browser.confirmation)
   #expect(browser.task == nil)
   browser.toggle("one/app")
   browser.toggle("one/app")
   #expect(browser.confirmation == nil)
   browser.requestSync()
   let fresh = try #require(browser.confirmation)
   browser.confirmSync(old) { _ in
      Issue.record("Accepted stale confirmation")
      return ""
   }
   #expect(browser.task == nil && browser.confirmation == fresh)
   browser.filter = "one"
   #expect(browser.confirmation == nil)
   browser.requestSync()
   browser.gitToken = "changed"
   #expect(browser.confirmation == nil)
   browser.requestSync()
   browser.command = "cancel"
   #expect(browser.confirmation == nil)
   browser.run()
   #expect(browser.message == "Cancelled")
   browser.requestSync()
   browser.service = .gitea
   #expect(browser.confirmation == nil && browser.gitToken.isEmpty)
}

//////////////////////////////////////////////////////////////////////
// SwiftUI can write the same values back when a field loses focus. //
//////////////////////////////////////////////////////////////////////
@Test @MainActor func sameValueWrites() async throws {
   let browser = Browser()
   browser.service = .gitea
   browser.host = "example.org"
   browser.token = "fixture"
   browser.login = "reader"
   browser.refresh { _ in ["one/app"] }
   await browser.task?.value
   browser.toggle("one/app")
   browser.filter = "app"

   func writeBack() {
      browser.service = .gitea
      browser.host = "example.org"
      browser.token = "fixture"
      browser.login = "reader"
      browser.gitToken = ""
      browser.filter = "app"
      browser.command = ""
   }

   writeBack()
   #expect(browser.names == ["one/app"] && browser.selected == ["one/app"])
   #expect(browser.login == "reader" && browser.message == "1 repositories")
   browser.requestSync()
   let approval = try #require(browser.confirmation)
   writeBack()
   #expect(browser.confirmation == approval)
   browser.confirmSync(approval) { $0.address }
   let sync = try #require(browser.task)
   writeBack()
   #expect(browser.task == sync && !sync.isCancelled)
   await sync.value
   #expect(browser.message == "Synced 1 · https://example.org/one/app.git")
}

//////////////////////////////////////////////////////////////////////
// Empty account fields must not prevent an explicit session reset. //
//////////////////////////////////////////////////////////////////////
@Test @MainActor func emptyAccountReset() {
   let browser = Browser()
   browser.gitToken = "fixture"
   browser.service = .gitea
   #expect(browser.gitToken.isEmpty)
   browser.login = "reader"
   browser.host = "example.org"
   #expect(browser.login.isEmpty)
   browser.login = "reader"
   browser.command = "help"
   browser.run()
   browser.forget()
   #expect(browser.login.isEmpty && browser.hint.isEmpty)
}

////////////////////////////////////////////////////////////////////////
// An interruption invalidates approval but preserves a running sync. //
////////////////////////////////////////////////////////////////////////
@Test @MainActor func sceneChanges() async throws {
   let browser = Browser()
   browser.service = .github
   browser.token = "api"
   browser.gitToken = "git"
   browser.names = ["one/app"]
   browser.toggle("one/app")
   browser.requestSync()
   _ = try #require(browser.confirmation)
   browser.phaseChanged(.inactive)
   #expect(browser.confirmation == nil)
   browser.phaseChanged(.active)
   browser.requestSync()
   browser.confirmSync(try #require(browser.confirmation)) { $0.address }
   let sync = try #require(browser.task)
   browser.gitToken = "git"
   browser.phaseChanged(.inactive)
   #expect(browser.task == sync && !sync.isCancelled)
   browser.phaseChanged(.background)
   #expect(browser.task == nil && sync.isCancelled)
   await sync.value
   #expect(browser.message == "Cancelled")
}
