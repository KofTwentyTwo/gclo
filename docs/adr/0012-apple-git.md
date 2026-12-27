# Share native Git operations between the Apple apps

2026-12-27. Proposed for #228.

## Situation

The [desktop host](0011-native-window.md) starts in .NET and calls a native window.
Its LibGit2Sharp native binary package has no iOS runtime slice. An iPhone or
iPad also needs to run Git inside the app container without a shell.

## Choice

Both SwiftUI apps use one Swift package for listing, selection and checkout.
The Mac command and terminal picker keep using the .NET engine. The [build
script](../../apple/prepare-git.sh) checks the pinned libgit2 source digest
and builds a static XCFramework for Apple silicon. Its two verified source
edits enforce the no-redirect setting and a TLS 1.2 minimum. Recheck both on
every update and remove them when upstream provides equivalent behavior.

## Consequences

We maintain a second Git adapter. Test both engines against the same scenarios
for denied access, selection, clean updates, divergence, cancellation and local
changes. The Apple apps only manage their own snapshots. They trade bandwidth
and disk space for isolation from existing working trees. A desktop process
bridge would leave mobile without Git. To roll back, revert the Apple clients
and workflow and leave the app container and its previous checkouts intact.
