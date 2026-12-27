# gclo platforms

The Windows app and command share [repository operations](../gclo.Engine/) and
[presentation and settings](../gclo.ViewModels/). See the [layout decision](adr/0005-solution-layout-and-appkit.md).

## What works where

| Task | Windows | macOS and Linux | iPhone and iPad |
| --- | --- | --- | --- |
| List and filter repositories | Quick Sync or command | Command on both, Linux window selects, Mac window filters | Filter visible repositories |
| Clone and fast-forward | Window or command | Command or window | App storage |
| Store a token | Windows Credential Manager | Use a token at run time | Session only |

The source command on all three desktops includes the [interactive picker](../tui/README.md).
It uses the same filters, token sources except stdin, and exit codes as sync.
The [Linux preview](../linux/README.md) adds the Qt window on Debian 13 x86-64.
Choose a service, load an organization, uncheck one row, browse to the target
and press Sync selected. Verify only checked rows are cloned. Change service
and verify the credential and listing disappear. Stored accounts remain Windows-only.
The Linux package is a local preview. The [Mac](../macos/README.md) preview
requires Apple silicon and macOS 14. The [universal app](../ios/README.md)
requires iOS or iPadOS 17. Both use the [Apple package](../apple/README.md)
and list repositories visible to the signed-in user. They keep snapshots in
Application Support. Desktop commands use the .NET engine and a target you choose.
On mobile use the in-app commands or open the browser from Shortcuts.

For both Apple windows, load two repositories, select one, filter it out and
check the selection count before syncing. Verify only that repository appears
in app storage. Check cancellation and rejection of a local edit. Before release
test the oldest and current systems, the notarized app alongside the desktop
command, and store installs and upgrades on phone and tablet.

## Preview and sync

For the interactive path, run `gclo tui --org contoso --target ./mirror --dry-run`.
Press Space to exclude the first of two rows, then Enter. Only the second row
should appear in the preview. Resize and repeat with Escape to check cancellation.
See [offline picker tests](../gclo.Cli.Tests/RepositoryPickerTests.cs).

In [Quick Sync](../README.md#using-the-gui), select the forge and organization, choose a target
and load the list. Check the selection before pressing **Sync**. To preview in a script,
supply the token through standard input from a trusted secret source and replace the example
organization and path.

```text
gclo sync --org contoso --target ./mirror --dry-run --token-stdin --json
```

A successful preview exits with zero and writes a JSON result without cloning or pulling.
An invalid option exits with 2 and a diagnostic. See [command output and exit codes](CLI.md).
During a real sync, verify that a diverged branch or a different origin stays untouched.
Keep tokens out of arguments and logs. Test with the offline
[engine fixtures](../gclo.Engine.Tests/) and [command cases](../gclo.Cli.Tests/).

## Build and distribution

Follow the [.NET 10 build instructions](../README.md#build-from-source) and
[test commands](../AGENTS.workflow.md). The [Windows downloads](../README.md#download--install)
include the WinUI desktop app and a separate x64 CLI. Verify a clean install and an update
on Windows 11, including saved accounts and command discovery. Keep stable and development
profiles separate. On Mac and Linux verify the source build with `dotnet run --project gclo.Cli -- --help`.

The [native desktop host](../core/README.md) is a build target for the Linux
window. Its offline session tests cover both services, selection and invalid input.

## Check sync behavior offline

Use the [desktop Git fixtures](../gclo.Engine.Tests/LibGit2GitClientTests.cs),
[desktop selection tests](../gclo.Engine.Tests/NativeSessionTests.cs) and
[Apple checkout fixtures](../apple/Tests/BrowserTests/CheckoutTests.swift)
to compare the same actions without a live token.

| Scenario | Expected on both engines |
| --- | --- |
| Load two rows and select one | Only the selected repository reaches Git |
| Clone a populated branch, then advance it by one commit | New files appear on the first run and the new tip on the second |
| Change history so the old tip is no longer an ancestor | Report a failure and preserve the original checkout |
| Cancel before publishing the new checkout | No partial working tree becomes the current copy |
| Fail one repository in a batch | Report that failure and continue with later rows |

The Apple apps reject more inputs. They require a supported default branch
and refuse a changed snapshot, including untracked files and Git metadata.
