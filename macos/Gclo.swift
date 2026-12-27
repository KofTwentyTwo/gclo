//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import Browser
import SwiftUI

/////////////////////////////////////////
// Use one session for the Mac window. //
/////////////////////////////////////////
@main struct Gclo: App {
   private let minimumWidth: CGFloat = 440
   private let minimumHeight: CGFloat = 420

   var body: some Scene {
      Window("gclo", id: "browser") {
         RepositoryBrowser().frame(minWidth: minimumWidth, minHeight: minimumHeight)
      }
   }
}
