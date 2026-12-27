# gclo

Level: Installed by others
App: cross-platform

Read [`practice/cross-platform-apps.md`](https://git.kof22.com/KofTwentyTwo/standards/src/commit/d8b16dc19b4a3e747e44d5a429567e76821c4a85/practice/cross-platform-apps.md) and [the platform guide](docs/platforms.md).

Read [AGENTS.workflow.md](AGENTS.workflow.md) before starting. The project rules there apply to every agent.

Use `KofTwentyTwo/standards` on `main` at `~/.local/share/standards`. For a fresh copy, run `git clone --depth 1 --branch main git@git.kof22.com:KofTwentyTwo/standards.git ../kof-standards` in bash.
Read `CORE.md`, `practice/agents.md`, `code/README.md` and `practice/changes.md`. For the files you change, see `code/csharp.md`, `code/shell.md`.

## Commands

```bash
dotnet build gclo.slnx -p:Platform=x64 -warnaserror && dotnet test gclo.Engine.Tests && dotnet test gclo.Cli.Tests
```

## Map

`gclo.Engine/` owns repository updates. `gclo.ViewModels/` connects UI state and the CLI has separate tests.

## Traps

Use offline fixtures for sync tests and protect local edits. UI tests need an idle Windows desktop.

For the Apple clients read `code/swift.md` and [the build guide](apple/README.md). Run `./apple/check.sh` on an Apple silicon Mac.
On Linux run `./core/check.sh` and `./linux/package.sh` for ABI, Qt and package checks.

## Differences

Link every change to an issue. Maintainers handle merges, tags and publication.
Linux uses system Qt 6 Core, Gui, and Widgets under LGPL-3.0 for native controls.
Run Linux checks locally until the shared desktop workflow exists. Docs CI alone cannot qualify a release.
Apple uses libgit2 1.9.8 (GPL-2.0 with linking exception) for in-process Git on mobile.
See [ADR 0012](docs/adr/0012-apple-git.md) for the Apple package and transport patches.
- `lock-files`: SwiftPM removes Package.resolved for this local-only package. The Git source version and SHA-256 are pinned in apple/prepare-git.sh. Remove this exception when adding a remote Swift dependency.
