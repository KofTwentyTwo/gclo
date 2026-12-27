# [gclo](../README.md) for Mac

The SwiftUI window targets macOS 14 or later on Apple silicon.
Follow the [Apple build instructions](../apple/README.md) for the GcloMac scheme.
Use Command-R to refresh and Command-period to cancel. The [CLI and interactive
picker](../docs/CLI.md) run separately from the .NET 10 SDK. For a portable command, run
`dotnet publish gclo.Cli -c Release -p:RestoreLockedMode=true -p:UseAppHost=false -o out/command`
from the repository root. Keep the output together and run
`dotnet out/command/gclo.dll help tui` with the .NET 10 runtime.
