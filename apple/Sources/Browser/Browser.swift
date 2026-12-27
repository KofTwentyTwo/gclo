//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

import SwiftUI

//////////////////////////////////////////////////////////////////////////////
// Tie the credentials, in-flight request and selection to one destination. //
//////////////////////////////////////////////////////////////////////////////
@MainActor @Observable final class Browser {
   enum Service {
      case choose, github, gitea
   }

   var service = Service.choose {
      didSet {
         guard service != oldValue else { return }
         guard !host.isEmpty else { return forget() }
         host = ""
      }
   }

   var host = "" { didSet { if host != oldValue { forget() } } }

   var token = "" { didSet { if token != oldValue { resetSession() } } }

   var login = "" { didSet { if login != oldValue { credentialsChanged() } } }

   var gitToken = "" { didSet { if gitToken != oldValue { credentialsChanged() } } }

   var filter = "" { didSet { if filter != oldValue { confirmation = nil } } }

   private(set) var selected = Set<String>() { didSet { if selected != oldValue { confirmation = nil } } }

   var names: [String] = [] { didSet { if names != oldValue { confirmation = nil } } }

   var command = "" {
      didSet {
         guard command != oldValue else { return }
         confirmation = nil
         hint = ""
      }
   }

   private(set) var hint = ""

   private(set) var confirmation: UUID?

   private(set) var message = ""

   private(set) var failures: [String] = []

   private(set) var task: Task<Void, Never>?

   var visible: [String] {
      filter.isEmpty ? names : names.filter { $0.localizedCaseInsensitiveContains(filter) }
   }

   var canLoad: Bool {
      service != .choose && (service != .gitea || !host.isEmpty) && !token.isEmpty && task == nil
   }

   var canSync: Bool {
      canLoad && !selected.isEmpty && !(service == .gitea ? login : gitToken).isEmpty
   }

   private var listing: Listing {
      Listing(host: service == .gitea ? host : nil, token: token)
   }

   ///////////////////////////////////////////////////////////
   // Discard approval even when an edit is later reversed. //
   ///////////////////////////////////////////////////////////
   private func credentialsChanged() {
      confirmation = nil
      if task != nil { cancel() }
   }

   /////////////////////////////////////////////////
   // Keep selections outside the current filter. //
   /////////////////////////////////////////////////
   func toggle(_ name: String) {
      guard names.contains(name) else { return }
      if !selected.insert(name).inserted { selected.remove(name) }
   }

   /////////////////////////////////////////////
   // Reset the selection across all results. //
   /////////////////////////////////////////////
   func clear() {
      selected.removeAll()
   }

   ///////////////////////////////////////////////////////////////
   // Forget also clears Git credentials before a token exists. //
   ///////////////////////////////////////////////////////////////
   func forget() {
      guard !token.isEmpty else { return resetSession() }
      token = ""
   }

   ///////////////////////////////////////////////////
   // Clear all state tied to the previous account. //
   ///////////////////////////////////////////////////
   private func resetSession() {
      cancel()
      gitToken = ""
      login = ""
      names = []
      clear()
      filter = ""
      command = ""
      hint = ""
      failures = []
      message = ""
   }

   /////////////////////////////////////////////////////////////////////
   // An interruption expires consent. Backgrounding also stops work. //
   /////////////////////////////////////////////////////////////////////
   func phaseChanged(_ phase: ScenePhase) {
      if phase != .active { confirmation = nil }
      if phase == .background && task != nil { cancel() }
   }

   ///////////////////////////////////////////////////////////////////
   // Preserve the last complete listing when a refresh is stopped. //
   ///////////////////////////////////////////////////////////////////
   func cancel() {
      confirmation = nil
      task?.cancel()
      task = nil
      message = "Cancelled"
   }

   //////////////////////////////////////////////////////////////////
   // Consume one explicit command. Never echo unrecognized input. //
   //////////////////////////////////////////////////////////////////
   func run(load: @escaping @Sendable (Listing) async throws -> [String] = { try await $0.load() }) {
      let input = command
      command = ""
      switch input {
      case "load":
         guard canLoad else {
            hint = "Choose a service, enter account details and wait for any current operation."
            return
         }
         refresh(load: load)
      case "filter": filter = ""
      case "select all visible": selected.formUnion(visible)
      case "clear": clear()
      case "sync": requestSync()
      case "cancel": cancel()
      case "help":
         hint = """
            load fetches repositories. filter owner/name matches part of a name. filter alone resets it.
            select all visible adds matches. clear deselects everything.
            sync requests confirmation for all selected repositories. cancel stops work or dismisses the request.
            help shows these commands. Use only letters, digits, dots, hyphens, underscores and / in filters.
            Enter credentials only in account and Git fields. Press Run to execute a command.
            """
      default:
         guard let match = input.wholeMatch(of: /filter ([A-Za-z0-9_.\/-]{1,201})/) else {
            hint = "Unknown command. Run help for usage."
            return
         }
         filter = String(match.1)
      }
   }

   ////////////////////////////////////////////////////////////////////
   // Both entry points require a separate, single-use confirmation. //
   ////////////////////////////////////////////////////////////////////
   func requestSync() {
      command = ""
      hint = ""
      guard canSync else {
         hint = "Select repositories, enter Git credentials and wait for any current operation."
         return
      }
      confirmation = UUID()
   }

   ///////////////////////////////////////////////////////////////////////
   // Freeze only selected rows from the current authenticated listing. //
   ///////////////////////////////////////////////////////////////////////
   func confirmSync(
      _ id: UUID, save: @escaping @Sendable (Checkout) async throws -> String = { try await GitStore.shared.sync($0) }
   ) {
      guard confirmation == id, canSync else { return }
      confirmation = nil
      let rows = names.filter(selected.contains)
      guard !rows.isEmpty else { return }
      failures = []
      task = Task { [listing, login, gitToken] in
         defer { if !Task.isCancelled { task = nil } }
         for (index, name) in rows.enumerated() {
            guard !Task.isCancelled else { return }
            message = "Syncing \(index + 1) of \(rows.count) · \(name)"
            do {
               let checkout = try Checkout(listing, name: name, login: login, gitToken: gitToken)
               let path = try await save(checkout)
               guard !Task.isCancelled else { return }
               if rows.count == 1 {
                  message = "Synced 1 · \(path)"
                  return
               }
            }
            ///////////////////////////////////////////////////////////////////////
            // Keep the batch running and expose only safe failure descriptions. //
            ///////////////////////////////////////////////////////////////////////
            catch {
               guard !Task.isCancelled else { return }
               let failure = error as? Checkout.Failure ?? .storage
               failures.append("\(name) · \(failure.rawValue)")
            }
         }
         message = "Synced \(rows.count - failures.count) of \(rows.count) · \(failures.count) failed"
      }
   }

   /////////////////////////////////////////////////////////////
   // Publish only complete results from the current request. //
   /////////////////////////////////////////////////////////////
   func refresh(load: @escaping @Sendable (Listing) async throws -> [String] = { try await $0.load() }) {
      guard canLoad else { return }
      confirmation = nil
      failures = []
      message = "Loading…"
      task = Task { [listing] in
         let results = try? await load(listing)
         guard !Task.isCancelled else { return }
         task = nil
         guard let results else {
            message = "Couldn’t load repositories. Check the host, token, access and connection."
            return
         }
         names = results
         selected.formIntersection(results)
         message = "\(results.count) repositories"
      }
   }
}

//////////////////////////////////////////////////////
// Give touch and keyboard users the same commands. //
//////////////////////////////////////////////////////
@MainActor public struct RepositoryBrowser: View {
   @Environment(\.scenePhase) private var phase

   @State private var browser = Browser()

   //////////////////////////////////////////////
   // Start each window with an empty session. //
   //////////////////////////////////////////////
   public init() {}

   public var body: some View {
      List {
         account
         commands
         if browser.service != .choose { local }
         if !browser.message.isEmpty { Text(browser.message) }
         if !browser.failures.isEmpty {
            Section("Failed repositories") {
               ForEach(browser.failures, id: \.self) { failure in Text(failure) }
            }
         }
         repositories
      }
      .onChange(of: phase) { browser.phaseChanged(phase) }
      .onDisappear(perform: browser.forget)
   }

   private var account: some View {
      Section("Account") {
         Picker("Service", selection: $browser.service) {
            Text("Choose").tag(Browser.Service.choose)
            Text("GitHub").tag(Browser.Service.github)
            Text("Gitea").tag(Browser.Service.gitea)
         }
         .pickerStyle(.segmented)
         if browser.service == .gitea {
            TextField("Trusted host, e.g. git.example.org", text: $browser.host)
               .autocorrectionDisabled()
               #if os(iOS)
                  .textInputAutocapitalization(.never)
               #endif
         }
         if browser.service != .choose {
            SecureField("Read-only access token", text: $browser.token)
               #if os(iOS)
                  .textInputAutocapitalization(.never)
               #endif
         }
         HStack {
            Button("Load") { browser.refresh() }.keyboardShortcut("r")
               .disabled(!browser.canLoad || phase != .active)
            Button("Cancel", action: browser.cancel).keyboardShortcut(".")
               .disabled(browser.task == nil && browser.confirmation == nil)
            Spacer()
            Button("Forget", action: browser.forget).keyboardShortcut("k", modifiers: [.command, .shift])
         }
         .buttonStyle(.borderless)
      }
   }

   private var commands: some View {
      Section("Command") {
         HStack {
            TextField("Type help, then tap Run", text: $browser.command)
               .autocorrectionDisabled()
               #if os(iOS)
                  .textInputAutocapitalization(.never)
               #endif
            Button("Run") { browser.run() }
               .buttonStyle(.borderless)
               .disabled(browser.command.isEmpty || phase != .active)
         }
         if !browser.hint.isEmpty { Text(browser.hint).font(.footnote) }
      }
   }

   private var local: some View {
      Section("Local repositories") {
         Group {
            if browser.service == .gitea {
               TextField("Gitea username", text: $browser.login)
            }
            ////////////////////////////////////////////////////////////////////
            // GitHub uses separate credentials for the API and the Git host. //
            ////////////////////////////////////////////////////////////////////
            else {
               SecureField("Separate Git token for github.com", text: $browser.gitToken)
            }
         }
         .autocorrectionDisabled()
         #if os(iOS)
            .textInputAutocapitalization(.never)
         #endif
         Button("Clone or sync selected", action: browser.requestSync)
            .disabled(!browser.canSync || browser.confirmation != nil || phase != .active)
         if let id = browser.confirmation {
            let destination = browser.service == .github ? "github.com" : browser.host
            Text("Sync all \(browser.selected.count) selections from \(destination), including hidden repositories?")
            HStack {
               Button("Confirm sync") { browser.confirmSync(id) }.disabled(phase != .active)
               Spacer()
               Button("Cancel", action: browser.cancel)
            }
            .buttonStyle(.borderless)
         }
         Text("Only clean fast-forwards. Previous copies stay in Application Support.")
            .font(.footnote)
      }
   }

   private var repositories: some View {
      Section {
         TextField("Filter by owner or repository", text: $browser.filter)
            .autocorrectionDisabled()
         HStack {
            Text("\(browser.visible.count) shown · \(browser.selected.count) selected")
            Spacer()
            Button("Clear", action: browser.clear).keyboardShortcut("d", modifiers: [.command, .shift])
               .disabled(browser.selected.isEmpty)
         }
         ForEach(browser.visible, id: \.self) { name in
            Button {
               browser.toggle(name)
            } label: {
               Label(name, systemImage: browser.selected.contains(name) ? "checkmark.circle.fill" : "circle")
                  .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityAddTraits(browser.selected.contains(name) ? .isSelected : [])
         }
      }
   }
}
