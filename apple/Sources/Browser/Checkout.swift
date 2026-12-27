//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import CryptoKit
import Darwin
import Foundation
import NativeGit

/////////////////////////////////////////////////////////////////////
// Keep the listing token on its API host, even for GitHub clones. //
/////////////////////////////////////////////////////////////////////
struct Checkout: Sendable {
   let address: String

   let user: String

   let password: String

   /////////////////////////////////////////////////////////////////////////
   // Only the authenticated listing supplies names. Ignore remote links. //
   /////////////////////////////////////////////////////////////////////////
   init(_ listing: Listing, name: String, login: String, gitToken: String) throws {
      _ = try listing.request(page: 1)
      guard name.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}\/[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}/) != nil
      else { throw Failure.invalid }
      let authority = listing.host?.lowercased() ?? "github.com"
      let defaultPort = ":443"
      let host = authority.hasSuffix(defaultPort) ? String(authority.dropLast(defaultPort.count)) : authority
      address = "https://\(host)/\(name).git"
      user = listing.host == nil ? "x-access-token" : login
      password = listing.host == nil ? gitToken : listing.token
      guard user.wholeMatch(of: /[A-Za-z0-9_.-]+/) != nil, !password.isEmpty,
         password.utf8.allSatisfy(Listing.tokenBytes.contains)
      else { throw Failure.invalid }
   }

   /////////////////////////////////////////////////////////////////////////
   // Never present raw transport errors, which may contain server input. //
   /////////////////////////////////////////////////////////////////////////
   enum Failure: String, Error {
      case invalid = "Check the forge, repository and Git credentials."
      case unsafe = "Local changes or unsafe files detected. Original kept."
      case transfer = "Clone failed. Check access, connection and unsupported tree entries."
      case history = "Branch changed or history is not a fast-forward."
      case storage = "Couldn’t save the checkout."
   }

   /////////////////////////////////////////////////////////////////////
   // Keep the native operation synchronous inside the serial worker. //
   /////////////////////////////////////////////////////////////////////
   func stage(path: String, previous: String) throws -> String {
      let revisionCapacity = 1024
      let historyError: Int32 = -2
      var revision = [CChar](repeating: 0, count: revisionCapacity)
      let result = stage_clone(address, path, user, password, previous, &revision) {
         Task.isCancelled ? 1 : 0
      }
      try Task.checkCancellation()
      guard result == 0 else { throw result == historyError ? Failure.history : Failure.transfer }
      return try revision.withUnsafeBufferPointer {
         guard let start = $0.baseAddress, let value = String(validatingCString: start) else {
            throw Failure.transfer
         }
         return value
      }
   }
}

////////////////////////////////////////////////////////////////////////////
// Use no-follow opens for every component, including Git's own metadata. //
////////////////////////////////////////////////////////////////////////////
private struct Snapshot: Codable, Equatable {
   let revision: String

   let digest: Data

   //////////////////////////////////////////////////////////
   // Bind the tree to the origin and recorded branch tip. //
   //////////////////////////////////////////////////////////
   init(_ path: String, key: String, revision: String) throws {
      self.revision = revision
      let tree = try Self.fingerprint(path)
      digest = Data(SHA256.hash(data: Data((key + revision).utf8) + tree))
   }

   ////////////////////////////////////////////////////////////////////
   // Check the receipt separately so no local Git config is parsed. //
   ////////////////////////////////////////////////////////////////////
   static func verify(_ directory: String, key: String) throws -> Self {
      let receiptLimit = 4096
      let file = open(directory + "/receipt", O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
      guard file >= 0 else { throw Checkout.Failure.unsafe }
      let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
      var info = stat()
      guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
         let data = try handle.read(upToCount: receiptLimit), data.count < receiptLimit,
         let saved = try? JSONDecoder().decode(Self.self, from: data),
         !saved.revision.isEmpty, !saved.revision.utf8.contains(0),
         try Self(directory + "/repo", key: key, revision: saved.revision) == saved
      else { throw Checkout.Failure.unsafe }
      return saved
   }

   //////////////////////////////////////////////
   // Read names from the verified descriptor. //
   //////////////////////////////////////////////
   static func children(_ file: Int32) throws -> [String] {
      let copy = dup(file)
      guard copy >= 0 else { throw Checkout.Failure.unsafe }
      guard let entries = fdopendir(copy) else {
         close(copy)
         throw Checkout.Failure.unsafe
      }
      defer { closedir(entries) }
      var names: [String] = []
      while true {
         errno = 0
         guard let entry = readdir(entries) else {
            guard errno == 0 else { throw Checkout.Failure.unsafe }
            break
         }
         let bytes = withUnsafeBytes(of: entry.pointee.d_name) { Data($0.prefix { $0 != 0 }) }
         guard let name = String(data: bytes, encoding: .utf8) else { throw Checkout.Failure.unsafe }
         if name != "." && name != ".." { names.append(name) }
      }
      return names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
   }

   //////////////////////////////////////////////////////////////////////////
   // Include modes, untracked files, ignored files and empty directories. //
   //////////////////////////////////////////////////////////////////////////
   static func fingerprint(_ path: String) throws -> Data {
      try Task.checkCancellation()
      let file = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
      guard file >= 0 else { throw Checkout.Failure.unsafe }
      defer { close(file) }
      var info = stat()
      guard fstat(file, &info) == 0 else { throw Checkout.Failure.unsafe }
      var hash = SHA256()
      hash.update(data: Data("\(info.st_mode)/".utf8))
      switch info.st_mode & S_IFMT {
      case S_IFREG where info.st_nlink == 1:
         let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
         let blockSize = 65536
         while let block = try handle.read(upToCount: blockSize), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
         }
      case S_IFDIR:
         for name in try children(file) {
            hash.update(data: Data(name.utf8) + [0])
            hash.update(data: try fingerprint(path + "/" + name))
         }
      default:
         throw Checkout.Failure.unsafe
      }
      return Data(hash.finalize())
   }
}

////////////////////////////////////////////////////////////////////////
// Serialize publication across windows and keep the old copy intact. //
////////////////////////////////////////////////////////////////////////
actor GitStore {
   static let shared = GitStore()

   ///////////////////////////////////////////////////////////////////////
   // Resolve only the trusted system directory above the private root. //
   ///////////////////////////////////////////////////////////////////////
   static func physicalPath(_ anchor: URL) throws -> String {
      guard let path = realpath(anchor.path, nil) else { throw Checkout.Failure.storage }
      defer { free(path) }
      return String(cString: path)
   }

   ///////////////////////////////////////////////////////////////////////////
   // A digest keeps forge, port and exact name distinct on folded volumes. //
   ///////////////////////////////////////////////////////////////////////////
   func sync(_ checkout: Checkout) async throws -> String {
      let support = try FileManager.default.url(
         for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      )
      let root = try Self.physicalPath(support) + "/gclo"
      return try install(root: root, address: checkout.address, stage: checkout.stage)
   }

   /////////////////////////////////////////////////////////////////////////
   // Recheck after transfer. Never open an existing checkout in libgit2. //
   /////////////////////////////////////////////////////////////////////////
   func install(root: String, address: String, stage: (String, String) throws -> String) throws -> String {
      try Task.checkCancellation()
      guard mkdir(root, 0o700) == 0 || errno == EEXIST else { throw Checkout.Failure.storage }
      let parent = open(root, O_DIRECTORY | O_NOFOLLOW_ANY)
      guard parent >= 0 else { throw Checkout.Failure.unsafe }
      defer { close(parent) }
      let key = SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
      let destination = root + "/" + key
      var info = stat()
      let exists = fstatat(parent, key, &info, AT_SYMLINK_NOFOLLOW) == 0
      guard exists || errno == ENOENT else { throw Checkout.Failure.storage }
      let prior = exists ? try Snapshot.verify(destination, key: key) : nil
      let temporary = UUID().uuidString
      let directory = root + "/" + temporary
      guard mkdirat(parent, temporary, 0o700) == 0 else { throw Checkout.Failure.storage }
      var published = false
      defer {
         if !published { try? FileManager.default.removeItem(atPath: directory) }
      }
      let path = directory + "/repo"
      let revision = try stage(path, prior?.revision ?? "")
      if revision != prior?.revision {
         let snapshot = try Snapshot(path, key: key, revision: revision)
         let receipt = URL(fileURLWithPath: directory + "/receipt")
         try JSONEncoder().encode(snapshot).write(to: receipt, options: .withoutOverwriting)
      }
      if let prior, try Snapshot.verify(destination, key: key) != prior { throw Checkout.Failure.unsafe }
      try Task.checkCancellation()
      if revision != prior?.revision {
         let flags = exists ? RENAME_SWAP : RENAME_EXCL
         guard renameatx_np(parent, temporary, parent, key, UInt32(flags)) == 0 else { throw Checkout.Failure.storage }
         published = true
      }
      return destination + "/repo"
   }
}
