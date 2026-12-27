/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

using System.Runtime.InteropServices;
using gclo.Engine;
using gclo.ViewModels;


namespace gclo.Native;


/// <summary>Loads the installed window next to the managed host and lends it one engine session.</summary>
internal static class Program
{
   /// <summary>Borrows both managed callbacks until the event loop exits.</summary>
   [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
   private delegate int Window(int version, Operation run, Action cancel);

   /// <summary>Accepts three borrowed UTF-8 fields for one synchronous request.</summary>
   [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
   private delegate void Operation(int kind, nint first, nint second, nint third, Reply reply);

   /// <summary>Copies a single reply before the callback returns.</summary>
   [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
   private delegate void Reply([MarshalAs(UnmanagedType.LPUTF8Str)] string result);

   private static readonly NativeSession s_session = new(endpoint => endpoint.CreateRepositoryLister(), new LibGit2GitClient());
   private static readonly FileActivityLog s_log = new(GcloPaths.LogDirectory);
   private static readonly Lock s_gate = new();
   private static CancellationTokenSource? s_current;



   /// <summary>The native window owns the event loop for the lifetime of these delegates.</summary>
   public static int Main()
   {
      if(!NativeLibrary.TryLoad(Path.Combine(AppContext.BaseDirectory, "libgclo-window.so"), out nint library)
          || !NativeLibrary.TryGetExport(library, "gclo_window_v1", out nint entry))
      {
         Console.Error.WriteLine("Install the matching gclo window library and its Qt dependencies beside the desktop host.");
         return (2);
      }
      Window window = Marshal.GetDelegateForFunctionPointer<Window>(entry);
      return (window(1, Run, Cancel));
   }



   /// <summary>Serialize cancellation against disposal at the end of the operation.</summary>
   private static void Cancel()
   {
      lock(s_gate)
      {
         try
         {
            s_current?.Cancel();
         }
         catch(AggregateException)
         {
            /////////////////////////////////////////////////////////////
            // callbacks have run. never unwind through a native call. //
            /////////////////////////////////////////////////////////////
            s_log.Error("A native cancellation callback failed.");
         }
      }
   }



   /// <summary>Translate all exceptions at the C boundary without returning secrets or server bodies.</summary>
   private static void Run(int kind, nint first, nint second, nint third, Reply reply)
   {
      using var stop = new CancellationTokenSource();
      lock(s_gate)
      {
         s_current = stop;
      }
      try
      {
         string a = Marshal.PtrToStringUTF8(first) ?? "";
         string b = Marshal.PtrToStringUTF8(second) ?? "";
         if(kind == 0)
         {
            s_session.Reset();
            reply("");
            return;
         }
         Task<string> operation = kind switch
         {
            1 => s_session.ListAsync(a, b, Marshal.PtrToStringUTF8(third) ?? "", stop.Token),
            2 => s_session.SyncAsync(a, b, stop.Token),
            _ => throw new ArgumentOutOfRangeException(nameof(kind)),
         };
         reply(operation.GetAwaiter().GetResult());
      }
      catch(OperationCanceledException)
      {
         reply("Canceled.");
      }
      catch(Exception ex)
      {
         /////////////////////////////////////////////////////////////////////
         // unexpected exceptions may contain credentials or raw responses. //
         /////////////////////////////////////////////////////////////////////
         s_log.Error($"Native operation {kind} failed ({ex.GetType().Name}).");
         reply("Operation failed. Check access, connectivity and the destination.");
      }
      finally
      {
         lock(s_gate)
         {
            s_current = null;
         }
      }
   }
}
