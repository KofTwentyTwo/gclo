#!/usr/bin/env bash
################################################
# Copyright (c) 2026 James Maes (KofTwentyTwo) #
# SPDX-License-Identifier: MIT                 #
################################################

##################################################
# Test an isolated host with no installed shell. #
##################################################
set -euo pipefail
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
export GCLO_DATA_DIR="$stage/profile"
dotnet publish gclo.Native.csproj -c Release -o "$stage" -p:RestoreLockedMode=true
status=0
"$stage/gclo-desktop" || status=$?
[[ $status == 2 ]]
cc -Wall -Wextra -Werror -shared -fPIC probe.c -o "$stage/libgclo-window.so"
"$stage/gclo-desktop"
