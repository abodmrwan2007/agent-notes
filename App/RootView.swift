import SwiftUI

/// Light, dark or the system's appearance (Settings and the sidebar switch).
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(WhatsNewView.seenKey) private var whatsNewSeen = 0
    @AppStorage(AppearanceChoice.storageKey) private var appearanceRaw = AppearanceChoice.system.rawValue
    @State private var showsWhatsNew = false

    var body: some View {
        @Bindable var app = app
        Group {
            if let documentID = app.openDocumentID {
                EditorHost(documentID: documentID)
                    .id(documentID)
            } else {
                NavigationSplitView {
                    SidebarView(selection: $app.sidebarSelection)
                } detail: {
                    NavigationStack {
                        detail(for: app.sidebarSelection ?? .all)
                    }
                    .id(app.sidebarSelection)
                }
                .sheet(isPresented: $showsWhatsNew) {
                    WhatsNewView()
                }
                .onAppear {
                    if whatsNewSeen < WhatsNewView.contentVersion {
                        whatsNewSeen = WhatsNewView.contentVersion
                        showsWhatsNew = true
                    }
                }
            }
        }
        .preferredColorScheme((AppearanceChoice(rawValue: appearanceRaw) ?? .system).colorScheme)
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .search:
            SearchView()
        case .settings:
            SettingsView()
        default:
            LibraryView(item: item)
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @Binding var selection: SidebarItem?
    @AppStorage(AppearanceChoice.storageKey) private var appearanceRaw = AppearanceChoice.system.rawValue
    @State private var prompt: NamePrompt?
    @State private var folderPendingDeletion: FolderNode?

    var body: some View {
        List(selection: $selection) {
            Section {
                row("Home", symbol: "house.fill", color: Vivid.blue)
                    .tag(SidebarItem.all)
                row("Search", symbol: "magnifyingglass", color: Vivid.indigo)
                    .tag(SidebarItem.search)
                    .accessibilityIdentifier("sidebar.search")
                row("Favorites", symbol: "star.fill", color: Vivid.orange)
                    .tag(SidebarItem.favorites)
                row("Recents", symbol: "clock.fill", color: Vivid.teal)
                    .tag(SidebarItem.recents)
                row("Trash", symbol: "trash.fill", color: Color(white: 0.55))
                    .badge(app.library.trashCount)
                    .tag(SidebarItem.trash)
            } header: {
                AppLogo()
                    .padding(.bottom, 10)
                    .textCase(nil)
            }

            Section("Folders") {
                OutlineGroup(app.library.folderTree, children: \.children) { node in
                    Label {
                        Text(verbatim: node.name)
                    } icon: {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(FolderColors.color(for: node.id).gradient)
                    }
                    .tag(SidebarItem.folder(node.id))
                    .contextMenu {
                        Button {
                            promptNewFolder(parentID: node.id)
                        } label: {
                            Label("New Subfolder", systemImage: "folder.badge.plus")
                        }
                        Button {
                            prompt = NamePrompt(title: "Rename Folder", initialText: node.name) { name in
                                app.library.renameFolder(id: node.id, to: name)
                            }
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            folderPendingDeletion = node
                        } label: {
                            Label("Delete Folder", systemImage: "trash")
                        }
                    }
                }
                Button {
                    promptNewFolder(parentID: nil)
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
            }

            if !app.library.allTags.isEmpty {
                Section("Tags") {
                    ForEach(app.library.allTags, id: \.self) { tag in
                        Label {
                            Text(verbatim: tag)
                        } icon: {
                            Image(systemName: "number").foregroundStyle(Vivid.pink)
                        }
                        .tag(SidebarItem.tag(tag))
                    }
                }
            }

            Section {
                row("Settings", symbol: "gearshape.fill", color: Color(white: 0.5))
                    .tag(SidebarItem.settings)
                Toggle(isOn: Binding(
                    get: { appearanceRaw == AppearanceChoice.dark.rawValue },
                    set: { appearanceRaw = ($0 ? AppearanceChoice.dark : AppearanceChoice.light).rawValue })) {
                    Label {
                        Text("Dark Mode")
                    } icon: {
                        Image(systemName: "moon.fill").foregroundStyle(Vivid.indigo)
                    }
                }
                .accessibilityIdentifier("sidebar.darkMode")
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(Text(verbatim: AppConfig.displayName))
        .toolbar(.hidden, for: .navigationBar)
        .namePrompt($prompt)
        .confirmationDialog(
            "Delete this folder?",
            isPresented: Binding(
                get: { folderPendingDeletion != nil },
                set: { if !$0 { folderPendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: folderPendingDeletion
        ) { node in
            Button("Delete Folder", role: .destructive) {
                if selection == .folder(node.id) { selection = .all }
                app.library.deleteFolder(id: node.id)
            }
        } message: { _ in
            Text("Subfolders are removed. Notes inside are kept and moved to All Notes.")
        }
    }

    private func row(_ title: LocalizedStringKey, symbol: String, color: Color) -> some View {
        Label {
            Text(title).font(.body.weight(.medium))
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color.gradient)
        }
    }

    private func promptNewFolder(parentID: String?) {
        prompt = NamePrompt(title: "New Folder", initialText: "") { name in
            app.library.createFolder(name: name, parentID: parentID)
        }
    }
}

/// The app's name with a pen mark, at the top of the sidebar.
struct AppLogo: View {
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Vivid.blue, Vivid.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "pencil.and.scribble")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)
            .shadow(color: Vivid.blue.opacity(0.35), radius: 6, y: 3)
            Text(verbatim: AppConfig.displayName)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [Vivid.blue, Vivid.purple], startPoint: .leading, endPoint: .trailing))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.top, 8)
    }
}

/// An area of the product that is not built yet. States that plainly instead of faking a screen.
struct PlannedAreaView: View {
    let title: LocalizedStringKey
    let symbol: String
    let milestone: String
    let summary: LocalizedStringKey

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text("Not available in this build.")
            Text(summary)
            Text("Planned for milestone \(milestone).")
        }
        .navigationTitle(title)
    }
}
