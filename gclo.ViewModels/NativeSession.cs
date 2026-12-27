/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using System.Collections.Concurrent;
using System.Text.Json;
using gclo.Engine;


namespace gclo.ViewModels;


/// <summary>Retains the exact forge, credentials and descriptors behind one window's selection.</summary>
internal sealed class NativeSession(Func<ForgeEndpoint, IRepositoryLister> createLister, IGitClient git) : IProgress<RepoProgress>
{
   private IReadOnlyList<RepoDescriptor> _repos = [];
   private IRepositoryLister? _lister;
   private string _organization = "";
   private string _token = "";
   private readonly ConcurrentQueue<string> _errors = new();



   /// <summary>Keep failures from concurrent workers and redact credentials before presentation.</summary>
   public void Report(RepoProgress value)
   {
      if(value.Status == SyncStatus.Failed)
      {
         _errors.Enqueue(DisplayText.Escape($"{value.RepoName} - {value.Error}".Replace(_token, "[redacted]", StringComparison.Ordinal)));
      }
   }



   /// <summary>Drop the previous session before changing the destination of any credential.</summary>
   internal void Reset()
   {
      _errors.Clear();
      _repos = [];
      _lister = null;
      _token = "";
      _organization = "";
   }



   /// <summary>Return display names only. Native callers can select rows but never supply clone URLs.</summary>
   internal async Task<string> ListAsync(string organization, string service, string token, CancellationToken cancellationToken)
   {
      Reset();
      bool github = string.Equals(service, "github", StringComparison.Ordinal);
      ForgeKind kind = github ? ForgeKind.GitHub : ForgeKind.Gitea;
      string? server = service.StartsWith("gitea:", StringComparison.Ordinal) ? service[6..] : null;
      if(string.IsNullOrWhiteSpace(organization) || string.IsNullOrWhiteSpace(token)
          || !ForgeEndpoint.TryCreate(kind, server, out ForgeEndpoint? endpoint, out _))
      {
         return ("Check the organization, token and HTTPS server address.");
      }

      IRepositoryLister lister = createLister(endpoint);
      IReadOnlyList<RepoDescriptor> listed;
      try
      {
         listed = await lister.ListOrganizationRepositoriesAsync(organization.Trim(), token, cancellationToken).ConfigureAwait(false);
      }
      catch(ForgeAccessException ex)
      {
         return ($"Access failed - {DisplayText.Escape(ex.Message.Replace(token, "[redacted]", StringComparison.Ordinal))}");
      }
      cancellationToken.ThrowIfCancellationRequested();
      _organization = organization.Trim();
      _token = token;
      _lister = lister;
      _repos = listed;
      return (JsonSerializer.Serialize(listed.Select(repo => DisplayText.Escape(repo.Name))));
   }



   /// <summary>Sync only checked row numbers from the current listing.</summary>
   internal async Task<string> SyncAsync(string target, string selection, CancellationToken cancellationToken)
   {
      int[]? rows = JsonSerializer.Deserialize<int[]>(selection);
      if(_lister is null || !Path.IsPathFullyQualified(target) || rows is not { Length: > 0 }
          || rows.Distinct().Count() != rows.Length || rows.Any(i => i < 0 || i >= _repos.Count))
      {
         return ("Load repositories, choose a folder and select at least one row.");
      }

      _errors.Clear();
      var engine = new OrgSyncEngine(_lister, git);
      var request = new SyncRequest(_organization, _token, target);
      SyncSummary result = await engine.SyncAsync(request, rows.Select(i => _repos[i]).ToArray(),
          this, cancellationToken).ConfigureAwait(false);
      string summary = $"{result.Cloned} cloned, {result.Updated} updated, {result.Failed} failed, {result.Canceled} canceled.";
      return (string.Join(Environment.NewLine, _errors.Prepend(summary)));
   }
}
