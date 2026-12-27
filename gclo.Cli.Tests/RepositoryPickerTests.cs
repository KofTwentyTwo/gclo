/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using gclo.Engine;
using gclo.ViewModels;


namespace gclo.Cli.Tests;


/// <summary>Drives the same keyboard loop as a terminal without opening a console or contacting a forge.</summary>
public sealed class RepositoryPickerTests : IDisposable
{
   private readonly string _root = Directory.CreateTempSubdirectory().FullName;



   /// <summary>Removes only this test's private directory.</summary>
   public void Dispose() => Directory.Delete(_root, recursive: true);



   /// <summary>Filtering precedes the picker. A confirmed subset goes straight to the engine.</summary>
   [Fact]
   public async Task SyncOnlyChecksOutTheConfirmedRows()
   {
      using var capture = new ConsoleCapture();
      var keys = new Queue<ConsoleKey?>([ConsoleKey.Enter, null, null, null, ConsoleKey.H, ConsoleKey.Enter, ConsoleKey.H,
          ConsoleKey.A, ConsoleKey.Enter, ConsoleKey.A, ConsoleKey.DownArrow, ConsoleKey.UpArrow,
          ConsoleKey.Spacebar, ConsoleKey.DownArrow, ConsoleKey.Enter]);
      int calls = 0;
      var picker = new RepositoryPicker(false, () => (++calls < 4 ? 50 : 60, 6), keys.Dequeue, () => { });
      var git = new FakeGit();
      var lister = new FakeRepoLister { Result = [Repo("one"), Repo("two"), Repo("excluded-project")] };
      int code = await RunAsync(picker, lister, git, _root, "--exclude", "excluded-project");

      Assert.Equal(0, code);
      Assert.Equal(["two"], git.ClonedRepoNames);
      Assert.Contains(RepositoryPicker.Help, capture.Out);
      Assert.DoesNotContain("excluded-project", capture.Out);
      Assert.Empty(keys);
   }



   /// <summary>Cancel and an empty list both leave the destination untouched.</summary>
   [Theory]
   [InlineData(false, 1)]
   [InlineData(true, 0)]
   public async Task NoConfirmationCreatesNothing(bool empty, int expected)
   {
      using var capture = new ConsoleCapture();
      var keys = new Queue<ConsoleKey?>([ConsoleKey.Enter, null, ConsoleKey.Q]);
      var picker = new RepositoryPicker(false, () => (80, 24), keys.Dequeue, () => { });
      var lister = new FakeRepoLister { Result = empty ? [] : [Repo("evil\u001b[2J") with { IsArchived = true }] };
      int code = await RunAsync(picker, lister, new FakeGit(), _root, "--dry-run");

      Assert.Equal(expected, code);
      Assert.DoesNotContain("\u001b", capture.Out, StringComparison.Ordinal);
      Assert.Equal(empty ? 3 : 0, keys.Count);
      Assert.False(Directory.Exists(Path.Combine(_root, "target")));
   }



   /// <summary>Noninteractive options fail before opening an account or sending a token.</summary>
   [Theory]
   [InlineData(true, "--quiet")]
   [InlineData(false, "--json")]
   [InlineData(false, "--json-lines")]
   [InlineData(false, "--token-stdin")]
   public async Task RejectsPipesAndMachineOptions(bool redirected, string option)
   {
      var picker = new RepositoryPicker(redirected, () => default, () => null, () => { });
      await Assert.ThrowsAsync<CliUsageException>(() => SyncCommand.RunAsync(
          [option], _ => throw new InvalidOperationException(), new FakeGit(), _ => throw new InvalidOperationException(),
          new NullLog(), CancellationToken.None, picker));
   }



   /// <summary>Ctrl+C interrupts the idle wait even when there is no key event.</summary>
   [Fact]
   public void CancelDuringSelection()
   {
      using var capture = new ConsoleCapture();
      using var stop = new CancellationTokenSource();
      var picker = new RepositoryPicker(false, () => (80, 20), () =>
      {
         stop.Cancel();
         return null;
      }, () => { });
      Assert.True(CancelKeyPolicy.HoldsBack("tui", false, false));
      Assert.Throws<OperationCanceledException>(() => picker.Choose([Repo("test")], ".", false, stop.Token));
   }



   /// <summary>Builds an offline listing entry.</summary>
   private static RepoDescriptor Repo(string name) => new(name, $"https://example.org/org/{name}.git", "main", false);



   /// <summary>Uses the saved account path with an isolated test vault.</summary>
   private static Task<int> RunAsync(RepositoryPicker picker, FakeRepoLister lister, FakeGit git,
       string root, params string[] args)
   {
      var vault = new InMemoryVault();
      var store = new AccountsStore(vault, root, new NullLog());
      store.Save(new Account
      {
         Id = Guid.NewGuid(),
         Name = "test",
         Organization = "org",
         TargetRoot = Path.Combine(root, "target"),
         CreateOrgSubfolder = false
      }, "fixture");
      return SyncCommand.RunAsync(["--account", "test", .. args], _ => lister, git, _ => (store, vault),
          new NullLog(), CancellationToken.None, picker);
   }
}
