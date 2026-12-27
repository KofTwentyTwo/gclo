# Windows app

The [gclo](../README.md) window uses WinUI 3. Start with
[Quick Sync](../README.md#using-the-gui) or open a saved account.
The [view models](../gclo.ViewModels/README.md) own workspace state.

From the repository root on Windows with the WinUI workload, run
`dotnet build gclo/gclo.csproj -p:Platform=x64 -warnaserror`.
On an idle Windows desktop run `dotnet test gclo.UiTests/gclo.UiTests.csproj`.
The tests open the built app with isolated settings.
