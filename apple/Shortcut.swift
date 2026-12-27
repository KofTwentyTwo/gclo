//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import AppIntents

/////////////////////////////////////////////////////////////////////
// Open the browser without passing credentials through Shortcuts. //
/////////////////////////////////////////////////////////////////////
struct BrowseRepositories: AppIntent {
   static let title: LocalizedStringResource = "Browse Repositories"

   static var openAppWhenRun: Bool { true }

   /////////////////////////////////////////////////////
   // The app owns the session and handles all input. //
   /////////////////////////////////////////////////////
   func perform() async throws -> some IntentResult {
      .result()
   }
}

//////////////////////////////////////////////////////////
// Make the browser discoverable in Siri and Shortcuts. //
//////////////////////////////////////////////////////////
struct BrowserShortcuts: AppShortcutsProvider {
   static var appShortcuts: [AppShortcut] {
      AppShortcut(
         intent: BrowseRepositories(), phrases: ["Browse repositories in \(.applicationName)"],
         shortTitle: "Browse Repositories", systemImageName: "folder"
      )
   }
}
