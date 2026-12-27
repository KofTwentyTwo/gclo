# Desktop command

The [gclo](../README.md) command and [interactive picker](../tui/README.md)
share one executable on Windows, macOS and Linux. From the root with .NET 10
run `dotnet build gclo.Cli -warnaserror`, then
`dotnet run --project gclo.Cli -- help tui`.

Run `dotnet test gclo.Cli.Tests` on Windows for the full suite.
See [command options and exit codes](../docs/CLI.md) for scripting.
