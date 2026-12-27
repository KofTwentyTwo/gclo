//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import Browser
import SwiftUI

////////////////////////////////////////////////////////////////
// Keep the repository list accessible on phones and tablets. //
////////////////////////////////////////////////////////////////
@main struct Gclo: App {
   var body: some Scene {
      WindowGroup {
         NavigationStack {
            RepositoryBrowser().navigationTitle("gclo").navigationBarTitleDisplayMode(.inline)
         }
      }
   }
}
