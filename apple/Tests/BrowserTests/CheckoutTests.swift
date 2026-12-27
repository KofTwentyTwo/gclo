//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import Foundation
import NativeGit
import Testing

@testable import Browser

///////////////////////////////////////////////////////////////////////////
// Keep tokens on their own authorities and reject ambiguous path input. //
///////////////////////////////////////////////////////////////////////////
@Test func destinations() throws {
   let api = Listing(host: nil, token: "api")
   let git = try Checkout(api, name: "one/app", login: "", gitToken: "git")
   #expect(git.address == "https://github.com/one/app.git" && git.password == "git")
   let forge = Listing(host: "git.example.org:8443", token: "fixture")
   let other = try Checkout(forge, name: "one/app", login: "reader", gitToken: "")
   #expect(other.address == "https://git.example.org:8443/one/app.git" && other.password == "fixture")
   for name in ["../app", "a/.git", "a/b/c", "a/b?x", "a/b%2f", "a/b#x", "a/b\\c", "/app"] {
      #expect(throws: Checkout.Failure.invalid) { try Checkout(api, name: name, login: "", gitToken: "git") }
   }
   for host in ["a..b", "-bad.example", "a.:443", "a:00443"] {
      #expect(throws: URLError.self) { try Listing(host: host, token: "fixture").request(page: 1) }
   }
}

/////////////////////////////////////////////////////////////////////////
// Cancel before dispatch and never pass an unselected row to storage. //
/////////////////////////////////////////////////////////////////////////
@Test @MainActor func selectedOnly() async throws {
   let browser = Browser()
   browser.service = .github
   browser.token = "api"
   browser.gitToken = "git"
   browser.names = ["one/app", "two/lib"]
   browser.toggle("one/app")
   browser.toggle("unknown/repo")
   browser.requestSync()
   browser.confirmSync(try #require(browser.confirmation)) { checkout in checkout.address }
   await browser.task?.value
   #expect(browser.message == "Synced 1 · https://github.com/one/app.git")
   browser.requestSync()
   browser.confirmSync(try #require(browser.confirmation)) { _ in
      Issue.record("Cancelled request ran")
      return ""
   }
   let task = browser.task
   browser.cancel()
   await task?.value
   #expect(browser.message == "Cancelled")
   browser.host = "other.example"
   #expect(browser.gitToken.isEmpty && browser.selected.isEmpty)
}

//////////////////////////////////////////////////////////////////////////
// Write a two-revision history followed by an unsafe symlink revision. //
//////////////////////////////////////////////////////////////////////////
private func writeObjects(_ origin: URL) throws {
   let files = FileManager.default
   let objects = [
      "ee/2363a4dfc456efa66b2e71979a1f8f8f07a208":
         "eJxLyslPUjBjSEpNyy9KBQAd8wRp",
      "53/5dc8b2471a4bbebba81c3f7066b56a2ec53c0b":
         "eJwrKUpNVTA2YjA0MDAzMVHILEnNZXinnLzk/pGw98uy9Qqnz5Lv72dfxAEAFJkPAw==",
      "52/616e8f71e16d8ecaa5e1461fff9ffceaacf642":
         "eJx9zE0Kg0AMQOGu5xTZCzL/uihij5LE2AoOI0MEj9/SA/jWH49rKZuC8/GhTQRSSAuP5OPgMBIJEY6OwzrYnCll"
         + "9MIpsCWDp35qgxc8cZYLy7FLX9t7Aged/WX4f1a5M2bdLj2bmC/bTCjR",
      "5c/80f32d7908f9c0730c009c70915ab560722778":
         "eJxLyslPUjBlSEwrSS0CABmYBAc=",
      "ec/a4666eea9a64ac9f3dc9e97e2cd013638fbaa3":
         "eJwrKUpNVTA2YjA0MDAzMVHILEnNZYhp+KxbyfHzQDEPw5yCiVFbE4rUKwABWg4G",
      "6f/fd0a1508aa3cd8e9a99e52d58ff6d7bd75b326":
         "eJx9jlEKwjAQBf3OKfIvSDdJtw0U0aOs27dasLaEFHp8iwdwvmdgdJnnqXrqwqkWwEMlMTMgWTiJZoujZuQOQceG"
         + "IsfeHiLRrVLwqb4NTIzeOgLx2B+5tKDEZGbZTCGixik42eprKf7uB7lhl3l947KU59WTPzcHTn8nFf8cZ9NetwL3"
         + "BSbdN/I=",
      "d0/9b80733baa4f6b198f2cf2d62bbfc5b6cbf1f0":
         "eJxLyslPUjA0YNDT088vLSnOTEkFADJuBak=",
      "55/622188bf5aec52a142ea210d64bef721b298c7":
         "eJwrKUpNVTA2YjA0MgAChcyS1FyGC7Mbiq1X+WdL9ut8uqa9/+i20x8/AAANWhDS",
      "22/7d4cbc7ba964b2c3afd4aaa492b3c4a35ee06f":
         "eJx9zk0KwjAQQGHXOcXsBUmmnfxAET3KJJnRgrUlpNDjKx7At/4Wr6zLMndwAU+9iQCRR3QxZiWWQshuRGF0tvox"
         + "iwZ0GVMswWzc5N3Bq1bLjmxkHkqNkjglIawUVX0NuQbKA3rDe3+uDe4w8U0OXraXXNb2uIKDs/1myu+kyz9jdD76"
         + "3sR8AFwuNmY=",
   ]
   for (name, encoded) in objects {
      let file = origin.appendingPathComponent("objects/" + name)
      try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try #require(Data(base64Encoded: encoded)).write(to: file)
   }
}

//////////////////////////////////////////////////////////////////////////
// Use loose Git objects so the native transport runs entirely offline. //
//////////////////////////////////////////////////////////////////////////
@Test func localHistory() async throws {
   let files = FileManager.default
   let base = URL(fileURLWithPath: try GitStore.physicalPath(files.temporaryDirectory) + "/" + UUID().uuidString)
   let origin = base.appendingPathComponent("origin")
   let root = base.appendingPathComponent("copies").path
   try files.createDirectory(at: origin.appendingPathComponent("refs/heads"), withIntermediateDirectories: true)
   defer { try? files.removeItem(at: base) }
   try Data("ref: refs/heads/main\n".utf8).write(to: origin.appendingPathComponent("HEAD"))
   try writeObjects(origin)
   let first = "52616e8f71e16d8ecaa5e1461fff9ffceaacf642"
   let second = "6ffd0a1508aa3cd8e9a99e52d58ff6d7bd75b326"
   let link = "227d4cbc7ba964b2c3afd4aaa492b3c4a35ee06f"

   /////////////////////////////////////////////////////////////////////
   // Move the fixture branch and run the real clone and publication. //
   /////////////////////////////////////////////////////////////////////
   func sync(_ tip: String) async throws -> String {
      try Data((tip + "\n").utf8).write(to: origin.appendingPathComponent("refs/heads/main"))
      return try await GitStore.shared.install(root: root, address: origin.absoluteString) { path, old in
         var output = [CChar](repeating: 0, count: 1024)
         let result = stage_clone(origin.absoluteString, path, "", "", old, &output) { 0 }
         guard result == 0 else { throw result == -2 ? Checkout.Failure.history : Checkout.Failure.transfer }
         return try output.withUnsafeBufferPointer { String(cString: try #require($0.baseAddress)) }
      }
   }

   let path = try await sync(first)
   let item = path + "/item"
   #expect(try String(contentsOfFile: item, encoding: .utf8) == "before")
   #expect(try await sync(second) == path)
   #expect(try String(contentsOfFile: item, encoding: .utf8) == "after")
   await #expect(throws: Checkout.Failure.history) { try await sync(first) }
   await #expect(throws: Checkout.Failure.transfer) { try await sync(link) }
   try files.createSymbolicLink(atPath: path + "/extra", withDestinationPath: origin.path)
   await #expect(throws: Checkout.Failure.unsafe) { try await sync(second) }
   try files.removeItem(atPath: path + "/extra")
   await #expect(throws: Checkout.Failure.unsafe) {
      try await GitStore.shared.install(root: root, address: origin.absoluteString) { _, old in
         try Data("mine".utf8).write(to: URL(fileURLWithPath: item))
         return old
      }
   }
   await #expect(throws: Checkout.Failure.unsafe) { try await sync(second) }
   #expect(try String(contentsOfFile: item, encoding: .utf8) == "mine")
}

///////////////////////////////////////////////////////////////////////////
// A cancellation after staging must leave no published checkout behind. //
///////////////////////////////////////////////////////////////////////////
@Test func cancelledInstall() async throws {
   let files = FileManager.default
   let root = try GitStore.physicalPath(files.temporaryDirectory) + "/" + UUID().uuidString
   defer { try? files.removeItem(atPath: root) }
   let task = Task {
      try await GitStore.shared.install(root: root, address: "fixture") { path, _ in
         try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
         withUnsafeCurrentTask { $0?.cancel() }
         return "fixture"
      }
   }
   await #expect(throws: CancellationError.self) { try await task.value }
   #expect(try files.contentsOfDirectory(atPath: root).isEmpty)
}
