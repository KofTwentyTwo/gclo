/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using System.Text.Json;
using gclo.Engine;
using gclo.ViewModels;


namespace gclo.Cli;


/// <summary>'gclo sync': clone or fast-forward every repository of an organization.</summary>
internal static class SyncCommand
{
   private const string HelpText = """
        Usage: gclo sync --org <name> --target <folder> [options]
               gclo sync --account <name> [options]

        Clones every repository of <name> into <folder>\<repo>. Repositories that
        already exist locally are fetched and fast-forwarded instead. Repositories
        fail independently; one failure never stops the rest.

        Options:
          --org <name>         Organization or user account to sync
                               (required unless --account provides it).
          --forge <kind>       Where the organization lives: github (the default) or
                               gitea (a Gitea or Forgejo server; needs --server).
          --server <address>   The address of the Gitea server, for example
                               https://git.example.com. HTTPS only: it is where the
                               token is sent. Implies --forge gitea.
                               Not with --account: the account says where it
                               lives.
          --target <folder>    Local root folder; each repository becomes a subfolder
                               (required unless --account provides it; created if
                               missing).
          --account <name>     Use a saved account (see 'gclo accounts'; Windows
                               only): seeds --org, --target, and --parallel from
                               the account, syncs from the forge and server the
                               account was added for, and reads the token from
                               Windows Credential Manager. When the account opts into an
                               organization subfolder the target becomes
                               <targetRoot>\<org>. Explicit options override the
                               account's values; a token option overrides the
                               stored token. On completion the run's time and
                               summary are recorded on the account.
          --include <glob>     Only repositories whose name matches the pattern
                               ('*' and '?' wildcards, case-insensitive). Repeatable;
                               a repository is selected when any include matches.
          --exclude <glob>     Skip repositories whose name matches. Repeatable;
                               applied after --include.
          --skip-archived      Skip archived repositories.
          --dry-run            List what the run would do ('<name>  would clone' or
                               'would update') and exit 0 without touching anything.
          --parallel <N>       Maximum simultaneous git operations, 1-64 (default 8).
          --sanitize-paths     When a repository contains paths that are legal in
                               git but invalid on Windows (reserved device names,
                               characters like ':', trailing dots or spaces),
                               rename them to safe suggested names instead of
                               failing the repository. Paths with no safe rename
                               (case-only collisions) are skipped. The renames are
                               listed on stderr and in the activity log, and the
                               repository counts as cloned.
          --token-env <VAR>    Read the token from environment variable VAR
                               (default when no token option is given: GITHUB_TOKEN,
                               or GITEA_TOKEN for a Gitea server; never the other's).
          --token-file <path>  Read the token from the first non-blank line of a file.
          --token-stdin        Read the token as one line from standard input.
          --json               Print no progress lines; end with one line of JSON:
                               {"type":"summary","total":N,"cloned":N,"updated":N,
                                "failed":N,"canceled":N,"wasCanceled":bool,
                                "failures":[{"repo":"...","error":"...",
                                  "invalidPaths":null|[{"path","reason","suggestedName"}]}],
                                "sanitized":[{"repo":"...","renamed":N,"skipped":N,
                                  "skippedPaths":["..."]}]}
          --json-lines         Print one JSON object per status transition on stdout
                               ({"type":"progress","repo","status","error"}), then the
                               same summary object as --json as the last line.
          --quiet              Suppress per-repository progress lines on stdout.
                               Failures still print to stderr and the summary still prints.
          --help               Show this help.

        Output:
          One line per repository status transition, '<name>  <status>', with
          statuses Queued, Cloning, Pulling, Done, Canceled on stdout and
          '<name>  Failed  <error>' on stderr. Clone percent updates are not printed.

          A repository whose paths cannot be created on Windows fails with the
          offending paths listed on stderr (at most 10, plus a count of the
          rest). With --sanitize-paths it is checked out with those paths
          renamed or skipped instead and counts as cloned.

          Ctrl+C cancels gracefully: in-flight git operations stop, remaining
          repositories are marked Canceled, and the summary still prints.

        Exit codes:
          0   every selected repository synced (or --dry-run completed)
          1   run completed but some repositories failed, or it was canceled
          2   fatal: bad arguments, missing token, organization not found, unknown
              account or missing account token, unusable target folder
          3   the token was rejected (401) or may not see the organization (403):
              fix the token, do not retry as is
          4   not your doing (rate limit, network failure, timeout, or an error on
              the server's side): retry later
          70  an unexpected error inside gclo; see the activity log
          With --json or --json-lines, exits 2-70 print no document on stdout.

        Security:
          There is deliberately no '--token <value>' option: process command lines
          are visible to other processes on the machine, so a token passed as an
          argument would leak. Use --token-env, --token-file, or --token-stdin.
        """;



   /// <summary>Everything `gclo sync` reads from its command line, before any work starts.</summary>
   private sealed class SyncOptions
   {
      public string? Org { get; set; }

      public string? Target { get; set; }

      public string? AccountName { get; set; }

      public int? Parallel { get; set; }

      public bool Json { get; set; }

      public bool JsonLines { get; set; }

      public bool Quiet { get; set; }

      public bool SanitizePaths { get; set; }

      public bool DryRun { get; set; }

      public RepoFilterSpec Filter { get; } = new();

      public TokenOptions TokenOptions { get; } = new();

      public ForgeOptions Forge { get; } = new();
   }



   /// <summary>
   /// Parses the sync options; null when --help was asked for (the help text has
   /// been printed). Usage mistakes throw <see cref="CliUsageException"/>.
   /// </summary>
   private static SyncOptions? ParseOptions(string[] args, bool interactive)
   {
      var options = new SyncOptions();
      var reader = new OptionReader(args);
      while(reader.MoveNext())
      {
         if(options.TokenOptions.TryConsume(reader) || options.Forge.TryConsume(reader))
         {
            continue;
         }
         switch(reader.Current)
         {
            case "--help" or "-h":
               Terminal.OutVerbatim(interactive ? RepositoryPicker.Help : HelpText);
               return null;
            case "--org":
               options.Org = reader.RequireValue();
               break;
            case "--target":
               options.Target = reader.RequireValue();
               break;
            case "--account":
               options.AccountName = reader.RequireValue();
               break;
            case "--include":
               options.Filter.Include(reader.RequireValue());
               break;
            case "--exclude":
               options.Filter.Exclude(reader.RequireValue());
               break;
            case "--skip-archived":
               reader.RejectValue();
               options.Filter.SkipArchived = true;
               break;
            case "--dry-run":
               reader.RejectValue();
               options.DryRun = true;
               break;
            case "--parallel":
               options.Parallel = OptionReader.ParseParallel(reader.RequireValue());
               break;
            case "--json":
               reader.RejectValue();
               options.Json = true;
               break;
            case "--json-lines":
               reader.RejectValue();
               options.JsonLines = true;
               break;
            case "--quiet":
               reader.RejectValue();
               options.Quiet = true;
               break;
            case "--sanitize-paths":
               reader.RejectValue();
               options.SanitizePaths = true;
               break;
            default:
               throw new CliUsageException($"Unknown option '{reader.Current}' for 'gclo {(interactive ? "tui" : "sync")}'.");
         }
      }

      if(options.Json && options.JsonLines)
      {
         throw new CliUsageException("Use --json or --json-lines, not both.");
      }
      return options;
   }



   /// <summary>
   /// Prints the run's summary (one JSON document, or the human line) and records it
   /// on the saved account when the run came from one.
   /// </summary>
   private static void ReportSummary(
       SyncSummary summary,
       int sanitized,
       ProgressPrinter printer,
       bool machineReadable,
       AccountsStore? store,
       Account? account,
       IActivityLog log)
   {
      string verb = summary.WasCanceled ? "Canceled" : "Finished";
      string clonedText = sanitized > 0
          ? $"{summary.Cloned} cloned ({sanitized} with sanitized paths)"
          : $"{summary.Cloned} cloned";
      string summaryLine = $"{verb}: {clonedText}, {summary.Updated} updated, "
          + $"{summary.Failed} failed, {summary.Canceled} canceled of {summary.Total}.";

      if(machineReadable)
      {
         var result = new SyncJsonResult(
             "summary", summary.Total, summary.Cloned, summary.Updated, summary.Failed,
             summary.Canceled, summary.WasCanceled, printer.Failures, printer.Sanitized);
         Terminal.OutVerbatim(JsonSerializer.Serialize(result, CliJsonContext.Default.SyncJsonResult));
      }
      else
      {
         Terminal.Out(summaryLine);
      }

      if(account is not null)
      {
         // The run completed (exit 0 or 1): remember when and how it went,
         // so 'gclo accounts' and the desktop app can show it.
         TryRecordSyncResult(store!, account, summaryLine, log);
      }
   }



   /// <summary>Composition root: wires the real listers of the forge the run names, the LibGit2 client, and the file log.</summary>
   [System.Diagnostics.CodeAnalysis.ExcludeFromCodeCoverage(
       Justification = "Wires the real network/native collaborators; delegates to the covered core.")]
   public static Task<int> RunAsync(string[] args, CancellationToken cancellationToken, RepositoryPicker? picker = null)
       => RunAsync(
           args,
           endpoint => endpoint.CreateRepositoryLister(), new LibGit2GitClient(), AccountsCommand.Open,
           new FileActivityLog(gclo.ViewModels.GcloPaths.LogDirectory),
           cancellationToken, picker);



   /// <summary>The command with one lister, whatever forge the run names.</summary>
   internal static Task<int> RunAsync(
       string[] args,
       IRepositoryLister lister,
       IGitClient git,
       Func<IActivityLog, (AccountsStore Store, ITokenVault Vault)> openAccounts,
       IActivityLog log,
       CancellationToken cancellationToken)
       => RunAsync(args, _ => lister, git, openAccounts, log, cancellationToken);



   internal static async Task<int> RunAsync(
       string[] args,
       Func<ForgeEndpoint, IRepositoryLister> listers,
       IGitClient git,
       Func<IActivityLog, (AccountsStore Store, ITokenVault Vault)> openAccounts,
       IActivityLog log,
       CancellationToken cancellationToken, RepositoryPicker? picker = null)
   {
      SyncOptions? options = ParseOptions(args, picker is not null);
      if(options is null)
      {
         return ExitCodes.Success; // --help was printed
      }
      string? org = options.Org;
      string? target = options.Target;
      int? parallel = options.Parallel;
      bool sanitizePaths = options.SanitizePaths;
      bool dryRun = options.DryRun;
      RepoFilterSpec filter = options.Filter;
      bool machineReadable = options.Json || options.JsonLines;
      picker?.Validate(machineReadable, options.TokenOptions.UsesStdin);

      try
      {
         // --account: seed org/target/parallel from the saved account. Explicit
         // options given alongside win because ??= only fills what is still unset.
         (Account? account, AccountsStore? store, ITokenVault? vault, ForgeEndpoint endpoint) = WhereFrom(options, openAccounts, log);
         if(account is not null)
         {
            org ??= account.Organization;
            target ??= account.CreateOrgSubfolder ? Path.Combine(account.TargetRoot, org) : account.TargetRoot;
            parallel ??= account.MaxConcurrency;
         }
         IRepositoryLister lister = listers(endpoint);

         if(string.IsNullOrWhiteSpace(org))
         {
            throw new CliUsageException("--org is required (or use --account).");
         }
         if(string.IsNullOrWhiteSpace(target))
         {
            throw new CliUsageException("--target is required (or use --account).");
         }
         int effectiveParallel = parallel ?? AppSettings.DefaultConcurrency;
         string organization = org.Trim();
         string targetRoot = target.Trim();

         log.Info($"sync started: org='{organization}', forge={endpoint}, target='{targetRoot}', parallel={effectiveParallel}, "
             + $"filters={filter}, dryRun={dryRun}, sanitizePaths={sanitizePaths}, json={options.Json}, jsonLines={options.JsonLines}, quiet={options.Quiet}"
             + (account is null ? "" : $", account='{account.Name}'"));

         string token = ResolveToken(options.TokenOptions, account, vault, endpoint.Kind);

         if(picker is not null)
         {
            Terminal.Error("Listing repositories...");
         }
         // List first (the desktop app's list-select-sync shape): filters and
         // --dry-run need the descriptors before anything runs, and the engine's
         // subset overload takes exactly that list.
         IReadOnlyList<RepoDescriptor> repositories;
         bool canceledWhileListing = false;
         try
         {
            repositories = await lister
                .ListOrganizationRepositoriesAsync(organization, token, cancellationToken)
                .ConfigureAwait(false);
         }
         catch(OperationCanceledException) when(cancellationToken.IsCancellationRequested)
         {
            repositories = [];
            canceledWhileListing = true;
         }
         catch(InvalidOperationException ex)
         {
            // The listers translate auth failures, rate limiting, and unknown
            // organizations; the kind decides the exit code (2/3/4).
            throw CliErrorException.FromEngine(ex);
         }

         int listed = repositories.Count;
         if(!filter.IsEmpty)
         {
            repositories = repositories.Where(filter.Matches).ToList();
         }
         if(picker is not null && !canceledWhileListing)
         {
            IReadOnlyList<RepoDescriptor>? chosen = picker.Choose(repositories, targetRoot, dryRun, cancellationToken);
            if(chosen is not { Count: > 0 })
            {
               return chosen is null ? ExitCodes.Partial : ExitCodes.Success;
            }
            repositories = chosen;
         }
         log.Info($"sync: {listed} repositories listed, {repositories.Count} selected.");

         if(dryRun)
         {
            return EndDryRun(canceledWhileListing, repositories, git, targetRoot, machineReadable, log);
         }

         OutputMode mode = options.JsonLines ? OutputMode.JsonLines
             : options.Json ? OutputMode.Json
             : options.Quiet ? OutputMode.Quiet
             : OutputMode.Text;
         var printer = new ProgressPrinter(mode);
         var engine = new OrgSyncEngine(lister, git);
         var request = new SyncRequest(organization, token, targetRoot, effectiveParallel);
         var progress = new SyncProgressHandler(printer, log, printDetails: !machineReadable, collectForSanitize: sanitizePaths);

         SyncSummary summary;
         if(canceledWhileListing)
         {
            // Canceled while still listing repositories: nothing was processed yet.
            summary = new SyncSummary(0, 0, 0, 0, 0, WasCanceled: true);
         }
         else
         {
            try
            {
               summary = await engine
                   .SyncAsync(request, repositories, progress, cancellationToken)
                   .ConfigureAwait(false);
            }
            // The engine folds cancellation into the summary itself (remaining
            // repositories are marked Canceled), so only disk failures surface here.
            catch(Exception ex) when(ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
            {
               throw new CliErrorException($"Cannot use target folder '{targetRoot}': {ex.Message}", ex);
            }
         }

         // --sanitize-paths: repositories whose only problem was Windows-invalid
         // paths were held back by the progress handler; retry each with an
         // automatic recovery. A recovered repository counts as cloned.
         (int sanitized, bool sanitizationCutShort) = await SanitizeHeldBackAsync(
             git, progress, printer, log, targetRoot, announce: !machineReadable, cancellationToken).ConfigureAwait(false);
         if(sanitized > 0)
         {
            summary = summary with { Cloned = summary.Cloned + sanitized, Failed = summary.Failed - sanitized };
         }
         if(sanitizationCutShort)
         {
            ////////////////////////////////////////////////////////////////////////
            // The engine had finished every repository, so its summary says the  //
            // run was complete; the recovery that was asked for was not.          //
            ////////////////////////////////////////////////////////////////////////
            summary = summary with { WasCanceled = true };
         }

         log.Info(
             $"sync finished: total={summary.Total}, cloned={summary.Cloned}, updated={summary.Updated}, "
             + $"failed={summary.Failed}, canceled={summary.Canceled}, wasCanceled={summary.WasCanceled}"
             + (sanitizePaths ? $", sanitizedPaths={sanitized}" : ""));

         ReportSummary(summary, sanitized, printer, machineReadable, store, account, log);

         return summary.Failed > 0 || summary.WasCanceled ? ExitCodes.Partial : ExitCodes.Success;
      }
      catch(Exception ex)
      {
         // Fatal path: missing or rejected token, unusable target folder,
         // unknown organization. Program prints the message; the log keeps it.
         log.Error($"sync failed: {ex.Message}", ex);
         throw;
      }
   }



   /// <summary>
   /// What a dry run ends with: the plan, or, when the listing was canceled, the
   /// fact that it was. Nothing was listed then, and an empty plan with exit code 0
   /// would say the organization has no repositories.
   /// </summary>
   private static int EndDryRun(
       bool canceledWhileListing,
       IReadOnlyList<RepoDescriptor> repositories,
       IGitClient git,
       string targetRoot,
       bool machineReadable,
       IActivityLog log)
   {
      if(canceledWhileListing)
      {
         Terminal.Error("Canceled.");
         log.Info("sync --dry-run: canceled while listing repositories.");
         return ExitCodes.Partial;
      }
      return PrintDryRun(repositories, git, targetRoot, machineReadable, log);
   }



   /// <summary>
   /// '--dry-run': says what the run would do with each selected repository and
   /// touches nothing. Exit 0 even for an empty selection.
   /// </summary>
   private static int PrintDryRun(
       IReadOnlyList<RepoDescriptor> repositories, IGitClient git, string targetRoot, bool json, IActivityLog log)
   {
      var entries = repositories
          .Select(r => new DryRunEntry(
              r.Name,
              git.IsValidRepository(Path.Combine(targetRoot, r.Name)) ? "update" : "clone"))
          .ToList();
      int clones = entries.Count(e => string.Equals(e.Action, "clone", StringComparison.Ordinal));
      log.Info($"sync dry run: {clones} would clone, {entries.Count - clones} would update of {entries.Count}.");

      if(json)
      {
         Terminal.OutVerbatim(JsonSerializer.Serialize(
             (IReadOnlyList<DryRunEntry>)entries, CliJsonContext.Default.IReadOnlyListDryRunEntry));
         return ExitCodes.Success;
      }

      foreach(DryRunEntry entry in entries)
      {
         Terminal.Out($"{entry.Repo}  would {entry.Action}");
      }
      Terminal.Out($"Dry run: {clones} would clone, {entries.Count - clones} would update of {entries.Count}.");
      return ExitCodes.Success;
   }



   /// <summary>
   /// The account a run is for, when it is for one, and the place it syncs from: the
   /// forge and server the account was added for, or what <c>--forge</c> and
   /// <c>--server</c> name.
   /// </summary>
   private static (Account? Account, AccountsStore? Store, ITokenVault? Vault, ForgeEndpoint Endpoint) WhereFrom(
       SyncOptions options, Func<IActivityLog, (AccountsStore Store, ITokenVault Vault)> openAccounts, IActivityLog log)
   {
      if(options.AccountName is null)
      {
         return (null, null, null, options.Forge.Resolve());
      }

      ///////////////////////////////////////////////////////////////////////////
      // An account's token belongs to the forge and server the account was    //
      // added for. Nothing on the command line sends it elsewhere.            //
      ///////////////////////////////////////////////////////////////////////////
      if(options.Forge.WasGiven)
      {
         throw new CliUsageException("--forge and --server cannot be used with --account: the account says where it lives.");
      }

      (Account account, AccountsStore store, ITokenVault vault) = OpenAccount(openAccounts, options.AccountName, log);
      return account.TryGetEndpoint(out ForgeEndpoint? endpoint, out string? unusable)
          ? (account, store, vault, endpoint)
          : throw new CliErrorException(
              $"Account '{account.Name}' cannot be used as it is saved: {unusable}. {account.AdviceWhenUnusable("Remove")}");
   }



   /// <summary>
   /// Opens the accounts and finds the one named. A failure of the accounts file or
   /// of the credential store is a fatal error with its reason (or "retry later"
   /// when another gclo process holds the file), as it is for 'gclo accounts'.
   /// </summary>
   private static (Account Account, AccountsStore Store, ITokenVault Vault) OpenAccount(
       Func<IActivityLog, (AccountsStore Store, ITokenVault Vault)> openAccounts, string accountName, IActivityLog log)
   {
      try
      {
         (AccountsStore store, ITokenVault vault) = openAccounts(log);
         Account account = store.FindByName(accountName) ?? throw UnknownAccount(accountName, store);
         AccountsCommand.RefuseASharedName(store, account.Name);
         return (account, store, vault);
      }
      catch(Exception ex) when(CliErrorException.IsStorageFailure(ex))
      {
         throw CliErrorException.FromStorage(ex);
      }
   }



   /// <summary>
   /// The token for this run. Any explicit token option wins; otherwise a saved
   /// account's token comes from Windows Credential Manager; plain runs fall back
   /// to the default environment variable of the forge.
   /// </summary>
   private static string ResolveToken(TokenOptions tokenOptions, Account? account, ITokenVault? vault, ForgeKind forge)
   {
      if(account is null || tokenOptions.HasExplicitSource)
      {
         return tokenOptions.Resolve(forge);
      }

      // vault is non-null whenever account is: both come from AccountsCommand.Open.
      var resolver = new AccountTokenResolver(vault!);
      string? token;
      try
      {
         token = resolver.TryResolve(account);
      }
      catch(Exception ex) when(CliErrorException.IsStorageFailure(ex))
      {
         // The credential store did not answer: say so with its reason (exit 2),
         // not as an unexpected error inside gclo.
         throw CliErrorException.FromStorage(ex);
      }

      if(token is null)
      {
         string fix = account.UsesDefaultToken
             ? "Save a default token in the desktop app's Settings, switch the account to its own token with "
               + "'gclo accounts edit --name <name> --token-stdin',"
             : "Re-enter the token with 'gclo accounts edit --name <name> --token-stdin' or in the desktop app's "
               + "account wizard, restore the credential entry manually,";
         throw new CliErrorException(
             $"Account '{account.Name}' {resolver.MissingDescription(account)}. {fix} "
             + "or pass a token with --token-env, --token-file, or --token-stdin.");
      }
      return token;
   }



   /// <summary>
   /// Records the completed run's time and summary on the account. A persistence
   /// failure must not change the sync's exit code — the repositories are already
   /// on disk — so it is reported as a warning instead of propagating.
   /// </summary>
   private static void TryRecordSyncResult(AccountsStore store, Account account, string summaryLine, IActivityLog log)
   {
      try
      {
         store.RecordSyncResult(account.Id, DateTimeOffset.UtcNow, summaryLine);
      }
      catch(Exception ex)
      {
         log.Error($"could not record the sync result on account '{account.Name}': {ex.Message}", ex);
         Terminal.Error(
             $"Warning: could not record the sync result on account '{account.Name}': {ex.Message}");
      }
   }



   /// <summary>Unknown --account name: tell the user what does exist (exit code 2).</summary>
   private static CliErrorException UnknownAccount(string name, AccountsStore store)
   {
      IReadOnlyList<Account> all = store.GetAll();
      string available = all.Count == 0
          ? "No accounts exist yet; create one with 'gclo accounts add' or in the gclo desktop app."
          : "Available accounts: " + string.Join(", ", all.Select(a => a.Name)) + ".";
      return new CliErrorException($"No account named '{name}'. {available}");
   }



   /// <summary>
   /// Sanitizes every repository the progress handler held back, one after the other.
   /// Says how many now count as cloned, and whether cancellation kept one of them
   /// from being sanitized.
   /// </summary>
   private static async Task<(int Sanitized, bool CutShort)> SanitizeHeldBackAsync(
       IGitClient git,
       SyncProgressHandler progress,
       ProgressPrinter printer,
       IActivityLog log,
       string targetRoot,
       bool announce,
       CancellationToken cancellationToken)
   {
      int sanitized = 0;
      bool cutShort = false;
      foreach(PendingRecovery pending in progress.DrainPendingRecoveries())
      {
         if(await TrySanitizeAsync(git, progress, printer, log, targetRoot, pending, announce, cancellationToken)
             .ConfigureAwait(false))
         {
            sanitized++;
         }
         else if(cancellationToken.IsCancellationRequested)
         {
            cutShort = true;
         }
      }
      return (sanitized, cutShort);
   }



   /// <summary>
   /// Applies an automatic <see cref="PathRecovery"/> (rename to the suggested name,
   /// skip what has none) to one repository that failed with Windows-invalid paths.
   /// Reports the real outcome — Done or Failed — through <paramref name="progress"/>,
   /// which by now forwards to the console again, and records the sanitized shape
   /// for the JSON document. The human-readable note is only printed in the text
   /// modes (<paramref name="announce"/>); the document carries it otherwise.
   /// </summary>
   private static async Task<bool> TrySanitizeAsync(
       IGitClient git,
       SyncProgressHandler progress,
       ProgressPrinter printer,
       IActivityLog log,
       string targetRoot,
       PendingRecovery pending,
       bool announce,
       CancellationToken cancellationToken)
   {
      string path = Path.Combine(targetRoot, pending.Repo);
      try
      {
         cancellationToken.ThrowIfCancellationRequested();
         PathRecovery recovery = PathRecoveryPlanner.FromSuggestions(pending.Paths);
         await git.ApplyRecoveryAsync(path, recovery, cancellationToken).ConfigureAwait(false);

         // Where each renamed path really lands (a rename inside a renamed folder
         // lands under the folder's new name); a rename under a skipped folder is
         // never applied, and is neither listed nor counted.
         List<(string Original, string Destination)> applied = recovery.SegmentRenames.Keys
             .Select(original => (Original: original, Destination: recovery.EffectivePathOf(original)))
             .Where(r => r.Destination is not null)
             .Select(r => (r.Original, r.Destination!))
             .OrderBy(r => r.Original, StringComparer.Ordinal)
             .ToList();
         string detail = string.Join("; ", applied
             .Select(r => $"'{r.Original}' -> '{r.Destination}'")
             .Concat(recovery.SkippedPaths.Order(StringComparer.Ordinal).Select(s => $"skipped '{s}'")));
         if(announce)
         {
            Terminal.Error(
                $"{pending.Repo}  Sanitized  {applied.Count} renamed, "
                + $"{recovery.SkippedPaths.Count} skipped: {detail}");
         }
         log.Info($"{pending.Repo}: cloned with sanitized paths: {detail}");
         printer.RecordSanitized(new SyncSanitized(
             pending.Repo,
             applied.Count,
             recovery.SkippedPaths.Count,
             recovery.SkippedPaths.Order(StringComparer.Ordinal).ToList()));
         progress.Report(new RepoProgress(pending.Repo, SyncStatus.Done));
         return true;
      }
      catch(OperationCanceledException) when(cancellationToken.IsCancellationRequested)
      {
         // Canceled before this repo could be sanitized: surface the original failure.
         progress.Report(new RepoProgress(
             pending.Repo, SyncStatus.Failed, pending.Error, InvalidPaths: pending.Paths));
         return false;
      }
      catch(Exception ex)
      {
         // The paths that made the repository fail are still what is wrong with it,
         // whatever stopped the sanitization (for one, a clone that was checked out
         // normally is never rewritten): the report keeps them.
         progress.Report(new RepoProgress(
             pending.Repo, SyncStatus.Failed, $"path sanitization failed: {ex.Message}",
             InvalidPaths: (ex as InvalidRepositoryPathsException)?.Paths ?? pending.Paths));
         return false;
      }
   }



   /// <summary>One repository held back from failure reporting for a sanitization attempt.</summary>
   private sealed record PendingRecovery(string Repo, string Error, IReadOnlyList<InvalidPathInfo> Paths);



   /// <summary>
   /// Forwards every engine report to the console printer unchanged and mirrors
   /// failures into the activity log, so console output stays exactly what the
   /// printer alone would have produced — with two invalid-path additions: failure
   /// details (the offending paths, up to 10) follow the failure line on stderr,
   /// and with --sanitize-paths such failures are collected for a recovery attempt
   /// instead of being reported at all.
   /// </summary>
   private sealed class SyncProgressHandler : IProgress<RepoProgress>
   {
      private const int MaxListedPaths = 10;

      private readonly Lock _gate = new();

      private readonly ProgressPrinter _printer;

      private readonly IActivityLog _log;

      private readonly bool _printDetails;

      private readonly List<PendingRecovery> _pending = new();

      private bool _collectForSanitize;



      /// <param name="printer"></param>

      /// <param name="log"></param>      /// <param name="printDetails">Write offending-path lines to stderr (off for the JSON modes, whose document carries the full list).</param>
      /// <param name="collectForSanitize">Hold invalid-path failures back for --sanitize-paths instead of reporting them.</param>
      public SyncProgressHandler(ProgressPrinter printer, IActivityLog log, bool printDetails, bool collectForSanitize)
      {
         _printer = printer;
         _log = log;
         _printDetails = printDetails;
         _collectForSanitize = collectForSanitize;
      }



      /// <summary>
      /// Returns the failures held back for sanitization and stops collecting:
      /// from here on Failed reports (the recovery attempts' outcomes) print normally.
      /// </summary>
      public IReadOnlyList<PendingRecovery> DrainPendingRecoveries()
      {
         lock(_gate)
         {
            _collectForSanitize = false;
            PendingRecovery[] drained = _pending.ToArray();
            _pending.Clear();
            return drained;
         }
      }



      // The engine reports from worker threads; the lock keeps a failure line and
      // its detail lines together.
      public void Report(RepoProgress value)
      {
         lock(_gate)
         {
            if(value.Status != SyncStatus.Failed)
            {
               _printer.Report(value);
               return;
            }

            if(_collectForSanitize && value.InvalidPaths is { Count: > 0 })
            {
               _pending.Add(new PendingRecovery(
                   value.RepoName, value.Error ?? "invalid paths", value.InvalidPaths));
               return;
            }

            _log.Error($"{value.RepoName} failed: {value.Error ?? "unknown error"}");
            _printer.Report(value);

            if(_printDetails && value.InvalidPaths is { Count: > 0 })
            {
               // The WHY, for scripts: the failure message itself only carries
               // the first three offending paths.
               foreach(InvalidPathInfo info in value.InvalidPaths.Take(MaxListedPaths))
               {
                  Terminal.Error($"{value.RepoName}    {info.RepoPath}  ({info.Reason})");
               }
               if(value.InvalidPaths.Count > MaxListedPaths)
               {
                  Terminal.Error(
                      $"{value.RepoName}    ... and {value.InvalidPaths.Count - MaxListedPaths} more invalid paths");
               }
            }
         }
      }
   }
}
