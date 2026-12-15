import SwiftUI

struct AnodyneSettingsScreen: View {
  @AppStorage(PersistenceController.isAnodyneAutoLoadEnabledKey) private var isAutoLoadEnabled = false
  @AppStorage(PersistenceController.showsAnodyneUserNotesKey) private var showsUserNotes = true
  // Empty for the default instance
  @AppStorage(PersistenceController.anodyneInstanceURLKey) private var instanceURL = ""
  @State private var draftInstanceURL = ""
  @FocusState private var isEditingInstanceURL: Bool
  @State private var cacheSize: Int64 = 0

  private var host: String {
    AnodyneSubstance.baseURL.host() ?? "AnodyneWiki"
  }

  // The instance in the field once it is a web address, which is only saved when editing ends, so a tap on the
  // link right after typing opens the new one
  private var linkedInstance: URL {
    let draft = draftInstanceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    if draft.isEmpty {
      return AnodyneSubstance.defaultBaseURL
    }
    return AnodyneSubstance.instanceURL(from: draft) ?? AnodyneSubstance.baseURL
  }

  private var isDraftInvalid: Bool {
    let draft = draftInstanceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    return !draft.isEmpty && AnodyneSubstance.instanceURL(from: draft) == nil
  }

  var body: some View {
    List {
      Section {
        Toggle("Load Automatically", isOn: $isAutoLoadEnabled)
          .tint(.accentColor)
      } footer: {
        Text(
          "Substance pages then load AnodyneWiki's data as they open. You can also load it from the Sources menu. "
            + "Each load tells \(host) which substance you looked at; "
            + "loaded data is kept on this device for a week."
        )
      }
      Section {
        Toggle("Show Public User Notes", isOn: $showsUserNotes)
          .tint(.accentColor)
      } footer: {
        Text("Show and download notes from AnodyneWiki userpages. This setting applies to notes on substance pages.")
      }
      Section {
        TextField(AnodyneSubstance.defaultBaseURL.absoluteString, text: $draftInstanceURL)
          .keyboardType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.done)
          .focused($isEditingInstanceURL)
          .onSubmit(applyInstanceURL)
        if !instanceURL.isEmpty {
          Button("Use \(AnodyneSubstance.defaultBaseURL.host() ?? "anodyne.wiki")") {
            draftInstanceURL = ""
            applyInstanceURL()
          }
        }
      } header: {
        Text("Instance")
      } footer: {
        if isDraftInvalid {
          Text("Enter a web address, such as wiki.example.org.")
            .foregroundColor(.red)
        } else {
          Text(
            "The AnodyneWiki to load data from and link to. Changing it deletes the data downloaded from the "
              + "previous one."
          )
        }
      }
      Section {
        Button("Delete Downloaded Data", role: .destructive) {
          Task {
            await AnodyneClient.shared.clearCache()
            cacheSize = await AnodyneClient.shared.cacheSize()
          }
        }
        .disabled(cacheSize == 0)
      } footer: {
        Text("\(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file)) downloaded")
      }
      Section {
        NavigationLink(value: GlobalNavigationDestination.anodyneSearch(query: "")) {
          Label("Browse AnodyneWiki", systemImage: "magnifyingglass")
        }
        NavigationLink(value: GlobalNavigationDestination.webView(articleURL: linkedInstance)) {
          Label(linkedInstance.host() ?? "AnodyneWiki", systemImage: "books.vertical")
        }
      } footer: {
        Text(
          "AnodyneWiki is a meta-wiki that aggregates substance data from many sources. Its content is in the public "
            + "domain unless noted otherwise. Its dose tiers are derived from logged doses via DBI-IGS and are not "
            + "recommendations."
        )
      }
    }
    .navigationTitle("AnodyneWiki")
    .onAppear {
      draftInstanceURL = instanceURL
    }
    .onChange(of: isEditingInstanceURL) { _, isEditing in
      if !isEditing {
        applyInstanceURL()
      }
    }
    .onDisappear(perform: applyInstanceURL)
    .task {
      cacheSize = await AnodyneClient.shared.cacheSize()
    }
  }

  // Stores a valid address (none for the default instance) and drops the data loaded from the previous one.
  // An invalid one stays in the field, marked, until it is corrected.
  private func applyInstanceURL() {
    let draft = draftInstanceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    let newValue: String
    if draft.isEmpty {
      newValue = ""
    } else if let url = AnodyneSubstance.instanceURL(from: draft) {
      newValue = url == AnodyneSubstance.defaultBaseURL ? "" : url.absoluteString
    } else {
      return
    }
    draftInstanceURL = newValue
    guard newValue != instanceURL else { return }
    Task {
      await AnodyneClient.shared.applyInstanceChange {
        UserDefaults.standard.set(newValue, forKey: PersistenceController.anodyneInstanceURLKey)
      }
      cacheSize = await AnodyneClient.shared.cacheSize()
    }
  }
}
