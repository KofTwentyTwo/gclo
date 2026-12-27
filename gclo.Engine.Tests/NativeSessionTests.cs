/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using gclo.ViewModels;


namespace gclo.Engine.Tests;


/// <summary>Checks the native row protocol against the engine fixtures.</summary>
public sealed class NativeSessionTests : IDisposable
{
   private readonly string _target = Directory.CreateTempSubdirectory().FullName;
   private readonly FakeGitClient _git = new();
   private readonly FakeRepositoryLister _lister = new()
   {
      Repositories = [new("one", "https://example.org/org/one.git", "main", false),
          new("two", "https://example.org/org/two.git", "main", true)],
   };



   /// <summary>Remove the isolated target.</summary>
   public void Dispose() => Directory.Delete(_target, recursive: true);



   /// <summary>Both services return plain names and accept only confirmed row numbers.</summary>
   [Theory]
   [InlineData("github", ForgeKind.GitHub)]
   [InlineData("gitea:https://example.org", ForgeKind.Gitea)]
   public async Task OnlyTheChosenRowReachesGit(string server, ForgeKind expected)
   {
      var session = new NativeSession(endpoint =>
      {
         Assert.Equal(expected, endpoint.Kind);
         return _lister;
      }, _git);

      Assert.Equal("[\"one\",\"two\"]", await session.ListAsync("org", server, "fixture", CancellationToken.None));
      Assert.Equal("fixture", Assert.Single(_lister.Calls).Token);
      _lister.Repositories = [];
      Assert.Equal("1 cloned, 0 updated, 0 failed, 0 canceled.",
          await session.SyncAsync(_target, "[1]", CancellationToken.None));
      Assert.Equal(["two"], _git.ClonedRepoNames);
   }



   /// <summary>Ambiguous or stale row numbers cannot start a partial sync.</summary>
   [Theory]
   [InlineData("[-1]")]
   [InlineData("[0,2]")]
   [InlineData("[1,1]")]
   [InlineData("[]")]
   [InlineData("null")]
   public async Task InvalidSelectionsDoNotWrite(string rows)
   {
      var session = new NativeSession(_ => _lister, _git);
      await session.ListAsync("org", "github", "fixture", CancellationToken.None);
      Assert.StartsWith("Load repositories", await session.SyncAsync(_target, rows, CancellationToken.None));
      Assert.StartsWith("Load repositories", await session.SyncAsync("relative", "[0]", CancellationToken.None));
      await Assert.ThrowsAsync<System.Text.Json.JsonException>(() => session.SyncAsync(_target, "oops", CancellationToken.None));
      Assert.Empty(_git.ClonedRepoNames);
   }



   /// <summary>Never reuse an old token or selection after a new connection fails.</summary>
   [Fact]
   public async Task ChangingServiceInvalidatesTheListing()
   {
      var session = new NativeSession(_ => _lister, _git);
      await session.ListAsync("org", "github", "fixture", CancellationToken.None);
      Assert.StartsWith("Check", await session.ListAsync("org", "gitea:http://example.org", "other", CancellationToken.None));
      Assert.StartsWith("Check", await session.ListAsync("org", "gitea:", "other", CancellationToken.None));
      Assert.StartsWith("Check", await session.ListAsync("org", "", "other", CancellationToken.None));
      Assert.StartsWith("Check", await session.ListAsync("", "github", "fixture", CancellationToken.None));
      Assert.StartsWith("Check", await session.ListAsync("org", "github", "", CancellationToken.None));
      Assert.Equal("fixture", Assert.Single(_lister.Calls).Token);
      Assert.StartsWith("Load repositories", await session.SyncAsync(_target, "[0]", CancellationToken.None));
      await Assert.ThrowsAnyAsync<OperationCanceledException>(() =>
          session.ListAsync("org", "github", "fixture", new CancellationToken(true)));
      Assert.Empty(_git.ClonedRepoNames);
   }



   /// <summary>Return the failed name and cause, but redact tokens in both forge and git errors.</summary>
   [Fact]
   public async Task RedactsErrors()
   {
      var session = new NativeSession(_ => _lister, _git);
      _lister.ExceptionToThrow = new ForgeAccessException(ForgeAccessKind.Unauthorized, "token fixture refused", new IOException());
      Assert.Equal("Access failed - token [redacted] refused", await session.ListAsync("org", "github", "fixture", CancellationToken.None));
      _lister.ExceptionToThrow = null;
      _git.CloneHandler = (_, _, _, _, _) => throw new IOException("fixture denied");
      await session.ListAsync("org", "github", "fixture", CancellationToken.None);
      string reply = await session.SyncAsync(_target, "[0]", CancellationToken.None);
      Assert.Contains("one - [redacted] denied", reply);
      Assert.DoesNotContain("fixture", reply);
   }
}
