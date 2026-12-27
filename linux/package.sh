#!/usr/bin/env bash
################################################
# Copyright (c) 2026 James Maes (KofTwentyTwo) #
# SPDX-License-Identifier: MIT                 #
################################################

####################################################
# Assemble a local preview from the tested builds. #
####################################################
set -euo pipefail
umask 022
cd "$(dirname "$0")"
[[ $(dpkg --print-architecture) == amd64 ]]
cmake --workflow --preset ci
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
root="$stage/usr/lib/gclo"
export NUGET_PACKAGES="${NUGET_PACKAGES:-$HOME/.nuget/packages}"
dotnet publish ../core -c Release -p:RestoreLockedMode=true -o "$root/app"
dotnet publish ../gclo.Cli -c Release -p:RestoreLockedMode=true -o "$root/command"
for client in app command; do
   mv "$root/$client/runtimes" "$stage/$client-runtimes"
   mkdir "$root/$client/runtimes"
   mv "$stage/$client-runtimes/linux-x64" "$root/$client/runtimes/"
   rm -rf -- "$stage/$client-runtimes"
done
cmake --install out --prefix "$stage/usr"
version=$("$root/command/gclo" --version)
version=${version%% *}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+-dev$ ]]
version=${version%-dev}~dev
mkdir -p "$stage/DEBIAN" "$stage/usr/bin" "$stage/usr/share/applications"
ln -s ../lib/gclo/app/gclo-desktop "$stage/usr/bin/gclo-desktop"
ln -s ../lib/gclo/command/gclo "$stage/usr/bin/gclo"
notices="$stage/usr/share/doc/gclo"
install -Dm644 ../LICENSE "$notices/copyright"
printf '\nOctokit 14.0.0, Copyright GitHub 2017, MIT license as above.\n' >>"$notices/copyright"
install -m644 "$NUGET_PACKAGES/communitytoolkit.mvvm/8.4.2/License.md" "$notices/CommunityToolkit.md"
install -m644 "$NUGET_PACKAGES/libgit2sharp/0.32.0/App_Readme/LICENSE.md" "$notices/LibGit2Sharp.md"
install -m644 "$NUGET_PACKAGES/libgit2sharp.nativebinaries/2.0.324/libgit2/libgit2.license.txt" "$notices/libgit2.txt"
install -Dm644 ../gclo/Assets/Brand/gclo-icon.svg "$stage/usr/share/icons/hicolor/scalable/apps/gclo.svg"
cat >"$stage/usr/share/applications/gclo.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=gclo
Exec=gclo-desktop
Icon=gclo
Categories=Development;RevisionControl;
Terminal=false
DESKTOP
cat >"$stage/DEBIAN/control" <<CONTROL
Package: gclo
Version: $version
Architecture: amd64
Maintainer: KofTwentyTwo <noreply@kof22.com>
Depends: dotnet-runtime-10.0, libqt6widgets6 (>= 6.8.2), qt6-qpa-plugins, libicu76
Description: Clone and update organizations from the desktop or terminal
CONTROL
chmod -R u=rwX,go=rX "$stage/usr"
chmod 755 "$stage"
dpkg-deb -Zxz --root-owner-group --build "$stage" "out/gclo_${version}_amd64.deb"
