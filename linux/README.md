# [gclo](../README.md) for Linux

Quick Sync lists GitHub or Gitea repositories, lets you choose rows and runs the
[shared engine](../core/README.md). Tokens stay in memory. Saved accounts and
Windows path recovery are unavailable in this preview.

![Quick Sync with one of two repositories selected](../docs/images/gclo-linux.png)

## Build and run

Tested on Debian 13 x86-64 with .NET 10.0.401, CMake 3.31, Ninja, GCC 14,
clang-tidy 19 and Qt 6.8.2. Install `qt6-base-dev` and `qt6-qpa-plugins` for
the Qt headers, libraries and platform plugins. From the repository root run these commands.

```bash
./core/check.sh
(cd linux && cmake --workflow --preset ci)
dotnet publish core -c Release -p:RestoreLockedMode=true -o linux/out/app
cp linux/out/libgclo-window.so linux/out/app/
linux/out/app/gclo-desktop
```

The CMake workflow checks the ABI version and drives the real window offscreen
with an offline service. It saves the selected rows in `out/quick-sync.png`.
Build the [terminal command](../docs/CLI.md) separately with `dotnet build gclo.Cli`.

## Try a sync

Pick a service, check the server address for Gitea, then enter an account or
organization and its token. Press **Load repositories**. All rows start checked.
Use Space on a focused row to exclude it. Browse to an existing directory and
press **Sync selected**. The status area shows totals and failure reasons.
**Cancel** stops pending work. Switching services clears the token and list.

## Distribution

The window dynamically links system Qt Core, GUI, and Widgets under
the LGPL v3 option. Keep the libraries replaceable. See the distribution's
qt6-base copyright file for notices. No Qt binary is included in this repository.
A signed package, install and upgrade checks are still required for release.

For an unsigned Debian 13 amd64 development package, run `./linux/package.sh`.
It runs the workflow and includes both the GUI and `gclo` command.
Use `dpkg-deb --info linux/out/*.deb` to check prerequisites. The preview
requires the .NET 10 runtime and system Qt packages. Extract it into a new
temporary directory with `dpkg-deb -x` to smoke-test `usr/bin/gclo --help`,
`usr/bin/gclo help tui` and `usr/bin/gclo-desktop` before installing anything.
