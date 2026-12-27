# Interactive repository selection

[Run the picker](../docs/CLI.md#select-repositories-in-a-terminal) with the desktop
command. It shares the CLI executable so a selection can pass directly to the
existing sync engine.

Build with `dotnet build gclo.Cli -warnaserror`. Run the offline checks with
`dotnet test gclo.Cli.Tests --filter FullyQualifiedName~RepositoryPickerTests`.
