# Native desktop host for [gclo](../README.md)

The [C interface](gclo.h) lends one managed sync session to a trusted native window.
The executable loads only the library beside it. The window passes a service address,
organization and token for listing. Only row numbers and an absolute folder cross back
for sync. Close the window to end the process. See [ADR 0011](../docs/adr/0011-native-window.md).

Build with `dotnet build core -c Release -warnaserror`. Run the offline cases with
`dotnet test gclo.Engine.Tests --filter FullyQualifiedName~NativeSessionTests`.
On Linux run `./core/check.sh` from the repository root to test both sides of the C interface.
Without a matching window library the executable exits with code 2.
