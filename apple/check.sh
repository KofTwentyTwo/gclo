#!/usr/bin/env bash
################################################
# Copyright (c) 2026 James Maes (KofTwentyTwo) #
# SPDX-License-Identifier: MIT                 #
################################################

##########################################################
# Check both Apple clients without signing or uploading. #
##########################################################
set -euo pipefail
cd "$(dirname "$0")"
./prepare-git.sh
plutil -lint PrivacyInfo.xcprivacy
swift format lint --strict --recursive Sources Tests ../macos ../ios Package.swift Shortcut.swift
swiftlint lint --strict --no-cache Sources Tests ../ios ../macos Shortcut.swift Package.swift
swift test --jobs 2 -Xswiftc -warnings-as-errors -Xswiftc -strict-concurrency=complete
xcodegen generate

########################################################
# Build only the arm64 slices supplied by the package. #
########################################################
build_client() {
   xcodebuild -project Gclo.xcodeproj -scheme "$1" -configuration Debug \
      -destination "generic/platform=$2" -derivedDataPath "$PWD/DerivedData" \
      -jobs 2 ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
      ENABLE_DEBUG_DYLIB=NO "OTHER_LDFLAGS=\$(inherited) -Wl,-no_adhoc_codesign" build
}

build_client GcloMac macOS
build_client GcloMobile 'iOS Simulator'
build_client GcloMobile iOS
