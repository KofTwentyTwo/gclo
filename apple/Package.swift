// swift-tools-version: 6.0
//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import PackageDescription

let package = Package(
   name: "Browser",
   platforms: [.macOS(.v14), .iOS(.v17)],
   products: [.library(name: "Browser", targets: ["Browser"])],
   targets: [
      .binaryTarget(name: "Git2", path: ".native/Git2.xcframework"),
      .target(
         name: "NativeGit", dependencies: ["Git2"],
         linkerSettings: [.linkedLibrary("z"), .linkedFramework("Security"), .linkedFramework("CoreFoundation")]
      ),
      .target(name: "Browser", dependencies: ["NativeGit"]),
      .testTarget(name: "BrowserTests", dependencies: ["Browser", "NativeGit"]),
   ]
)
