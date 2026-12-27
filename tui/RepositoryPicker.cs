/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using gclo.Engine;


namespace gclo.Cli;


/// <summary>Chooses from the exact descriptors already listed and filtered by sync.</summary>
internal sealed class RepositoryPicker(
    bool redirected, Func<(int Width, int Height)> size, Func<ConsoleKey?> read, Action clear)
{
   internal const string Help = """
        Usage: gclo tui --org <name> --target <folder> [sync options]
               gclo tui --account <name> [sync options]

        Select repositories before syncing. Up/Down move, Space toggles one,
        A toggles all, H toggles help, Enter starts, Q or Esc cancels.
        Use 'gclo sync --help' for options. Use an interactive terminal and
        omit --json, --json-lines and --token-stdin.
        """;



   /// <summary>Reject unusable input before opening accounts or contacting a forge.</summary>
   internal void Validate(bool machineOutput, bool stdin)
   {
      if(redirected || machineOutput || stdin)
      {
         throw new CliUsageException("Use an interactive terminal for 'gclo tui'. For pipes or JSON use 'gclo sync'.");
      }
   }



   /// <summary>Wait for explicit selection. A null result cancels before any writes.</summary>
   internal IReadOnlyList<RepoDescriptor>? Choose(
       IReadOnlyList<RepoDescriptor> repos, string target, bool preview, CancellationToken cancellationToken)
   {
      if(repos.Count == 0)
      {
         Terminal.Out("No repositories to select.");
         return [];
      }
      ///////////////////////////////////////////////////////////////
      // discard keys typed while waiting for the remote listing.  //
      // only a new Enter can confirm the displayed selection.     //
      ///////////////////////////////////////////////////////////////
      while(read() is not null)
      {
         cancellationToken.ThrowIfCancellationRequested();
      }

      bool[] selected = Enumerable.Repeat(true, repos.Count).ToArray();
      int count = repos.Count;
      int index = 0;
      bool help = false;
      while(true)
      {
         cancellationToken.ThrowIfCancellationRequested();
         (int width, int height) = size();
         int rows = Math.Max(1, height - 5);
         clear();
         Terminal.Out($"gclo | {(preview ? "Preview" : "Sync")} {count}/{repos.Count} | {target}");
         Terminal.Out("Up/Down move  Space toggle  A all/none  H help  Enter accept  Q quit");
         if(help)
         {
            Terminal.OutVerbatim(Help);
         }
         else
         {
            int first = index / rows * rows;
            for(int i = first; i < Math.Min(first + rows, repos.Count); i++)
            {
               string line = $"{(i == index ? ">" : " ")} [{(selected[i] ? "x" : " ")}] {repos[i].Name}"
                   + (repos[i].IsArchived ? " (archived)" : "");
               string safe = Terminal.Safe(line, Console.Out.Encoding);
               Console.Out.WriteLine(safe[..Math.Clamp(width - 1, 0, safe.Length)]);
            }
         }

         ConsoleKey? key;
         while((key = read()) is null && size() == (width, height))
         {
            cancellationToken.ThrowIfCancellationRequested();
            Thread.Sleep(40);
         }
         switch(key)
         {
            case ConsoleKey.Escape or ConsoleKey.Q:
               Terminal.Error("Canceled.");
               return null;
            case ConsoleKey.H:
               help = !help;
               break;
            case ConsoleKey.UpArrow when !help:
               index = Math.Max(0, index - 1);
               break;
            case ConsoleKey.DownArrow when !help:
               index = Math.Min(repos.Count - 1, index + 1);
               break;
            case ConsoleKey.Spacebar when !help:
               selected[index] = !selected[index];
               count += selected[index] ? 1 : -1;
               break;
            case ConsoleKey.A when !help:
               count = count == repos.Count ? 0 : repos.Count;
               Array.Fill(selected, count > 0);
               break;
            case ConsoleKey.Enter when !help && count > 0:
               return repos.Where((_, i) => selected[i]).ToArray();
         }
      }
   }
}
