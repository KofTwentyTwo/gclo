# Desktop state

The [gclo](../README.md) view models connect workspace state and settings to
the [engine](../gclo.Engine/README.md). The [native host](../core/README.md)
uses a session here to keep selections tied to the last repository listing.

From the root with .NET 10 run `dotnet build gclo.ViewModels -warnaserror`.
Run `dotnet test gclo.Engine.Tests --filter FullyQualifiedName~NativeSessionTests`
for the native session or `dotnet test gclo.Engine.Tests` on Windows for all cases.
