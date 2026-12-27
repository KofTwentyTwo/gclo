# gclo platforms

The Windows app and command share [repository operations](../gclo.Engine/) and
[presentation and settings](../gclo.ViewModels/). See the [layout decision](adr/0005-solution-layout-and-appkit.md).

## What works where

| Task | Windows | macOS and Linux | iPhone and iPad |
| --- | --- | --- | --- |
| List and filter repositories | Quick Sync or command | Command built from source | No mobile host |
| Clone and fast-forward | Window or command | Command built from source | No mobile host |
| Store a token | Windows Credential Manager | Use a token at run time | No mobile host |

The source command on all three desktops includes the [interactive picker](../tui/README.md).
It uses the same filters, token sources except stdin, and exit codes as sync.
Mac and Linux have no native window here yet.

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
