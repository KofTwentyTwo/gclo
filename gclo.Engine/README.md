# Sync engine

The [gclo](../README.md) desktop clients use this library to list repositories,
resolve safe target paths and perform clones and fast-forward updates. See the
[package overview](PACKAGE.md) and the XML documentation on
[OrgSyncEngine](OrgSyncEngine.cs).

From the root with .NET 10 run `dotnet build gclo.Engine -warnaserror`.
Run `dotnet test gclo.Engine.Tests` on Windows for the full suite. Use offline
Git fixtures for origin, local change and recovery checks.
