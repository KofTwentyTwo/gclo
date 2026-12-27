# [gclo](../README.md) on Apple devices

The [Mac](../macos/README.md) and [iPhone and iPad](../ios/README.md)
windows share a Swift 6 package. Both are unsigned development builds.

## Try a sync

1. Choose GitHub or Gitea. For Gitea enter a trusted hostname and optional port.
   Use a server rooted at that host. Connections require HTTPS.
2. Enter a read-only API token and press **Load**. Filter the repositories
   visible to your account by owner or name. Select rows. Check the total
   because filtering keeps selections that are out of view.
3. For GitHub enter a separate read-only Git credential for github.com.
   For Gitea enter the username for the token. Press **Clone or sync selected**,
   review the count and destination, then press **Confirm sync**.
4. Use **Cancel** to stop. Sending the app to the background stops a sync.
   A blocking request may take time to return.
   **Forget** clears the credentials and the list. Switching services or
   editing the host also clears them. No credentials are saved.

## Use commands in the window

Type a command and press **Run**. Use lowercase. Enter credentials only in
the secure fields. Type `help` to see all commands. For example, run `load`,
`filter contoso/` and `select all visible`. Run `filter` alone to see all rows
again. Use `clear` to deselect everything. The `sync` command asks you to
confirm every selected row, including hidden rows. Use `cancel` to dismiss
the request or stop an operation. The app never executes a shell command.

## Where the files go

Each checkout lives in the app's Application Support directory under
`gclo/<address digest>/repo`. A receipt next to it tracks the branch, commit
and contents. A changed checkout, including changes under `.git`, stops that
update. Do not edit receipts. Each update downloads a fresh copy and checks
that the same branch can fast-forward. A successful change retains the prior
copy in a UUID folder. Allow room for the entire history and previous copies.

This preview accepts simple ASCII owner and repository names
that start with a letter, digit or underscore. It rejects
empty repositories, links and submodules. See the [Git decision](../docs/adr/0012-apple-git.md).

## Build and test

On Apple silicon use Xcode 27.3 with Swift 6.4.4, XcodeGen 2.49.1, CMake
4.5.1, Ninja 1.13.2, Bash 5 and SwiftLint 0.65.1. From the root run
`./apple/check.sh`. It verifies and builds libgit2, checks formatting and lint,
runs offline Swift tests and builds unsigned Mac, iOS Simulator and iOS device
targets. Open the generated `Gclo.xcodeproj` inside this directory to work on
GcloMac or GcloMobile. Use a development container with disposable repositories.

The first build downloads the pinned libgit2 source archive from MacPorts.
Keep the original license and notices and provide matching sources and patches
with any distribution. The project uses libgit2 under GPL v2 with its linking
exception. No third-party binary or signing key is committed.
