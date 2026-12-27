#!/usr/bin/env bash
##################################################
## Copyright (c) 2026 James Maes (KofTwentyTwo) ##
## SPDX-License-Identifier: MIT                 ##
##################################################

#############################################################
# Build verified Git sources for the three Apple platforms. #
#############################################################
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .native
cd .native
archive=libgit2-1.9.8.tar.gz
digest=392a850a06ae1810364c0bbdf0c7c25c969a0b9191455a44c256b8c65d4fa4ff
build=$(mktemp -d "$PWD/build.XXXXXXXX")

#####################################################
# Keep the previous framework if replacement fails. #
#####################################################
cleanup() {
   if [[ -d "$build/previous.xcframework" && ! -e "$build/../Git2.xcframework" ]]; then
      mv "$build/previous.xcframework" "$build/../Git2.xcframework" || return 1
   fi
   rm -rf -- "$build"
}
trap cleanup EXIT
if [[ ! -f "$archive" ]]; then
   curl -q --fail --proto '=https' --output "$build/$archive" "https://distfiles.macports.org/libgit2/$archive"
   echo "$digest  $build/$archive" | shasum -a 256 -c -
   mv "$build/$archive" "$archive"
fi
echo "$digest  $archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$build"
cd "$build/libgit2-1.9.8"

#####################################################################################
## The upstream redirect setting still allows a new path or port on the same host. ##
#####################################################################################
sed -i '' 's/if (allow_replay && git_http_response_is_redirect/if (allow_redirect(stream) \&\& allow_replay \&\& git_http_response_is_redirect/' src/libgit2/transports/http.c
grep -Fq 'if (allow_redirect(stream) && allow_replay && git_http_response_is_redirect' src/libgit2/transports/http.c
sed -i '' 's/SSLSetProtocolVersionMin(st->ctx, kTLSProtocol1)/SSLSetProtocolVersionMin(st->ctx, kTLSProtocol12)/' src/libgit2/streams/stransport.c
grep -Fq 'SSLSetProtocolVersionMin(st->ctx, kTLSProtocol12)' src/libgit2/streams/stransport.c

################################################################
## Produce only the slices used by the unsigned Apple builds. ##
################################################################
build_git() {
   cmake -G Ninja -S . -B "../$1" -DCMAKE_POLICY_VERSION_MINIMUM=3.10 -DCMAKE_SYSTEM_NAME="$2" -DCMAKE_OSX_SYSROOT="$1" \
      -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$3" -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_CLI=OFF -DUSE_SSH=OFF -DUSE_NTLMCLIENT=OFF \
      -DUSE_HTTPS=SecureTransport -DREGEX_BACKEND=regcomp -DUSE_ICONV=OFF
   cmake --build "../$1" --parallel 2
}

build_git iphoneos iOS 17.0
build_git iphonesimulator iOS 17.0
build_git macosx Darwin 14.0
cd ..
xcodebuild -create-xcframework \
   -library iphoneos/libgit2.a -headers libgit2-1.9.8/include \
   -library iphonesimulator/libgit2.a -headers libgit2-1.9.8/include \
   -library macosx/libgit2.a -headers libgit2-1.9.8/include \
   -output Git2.xcframework
if [[ -e ../Git2.xcframework ]]; then
   mv ../Git2.xcframework previous.xcframework
fi
mv Git2.xcframework ../
