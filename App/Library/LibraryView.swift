import AgentNotesCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Notes or flashcards, chosen at the top of the library.
enum LibraryMode: String, CaseIterable, Identifiable {
    case notes
    case flashcards

    var id: String { rawValue }
}

struct LibraryView: View {
    let item: SidebarItem

    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.librarySort) private var sortRaw = LibrarySort.modified.rawValue
    @AppStorage(SettingsKey.defaultTemplate) private var defaultTemplateRaw = PageTemplate.ruled.rawValue
    @AppStorage("library.listLayout") private var showsList = false
    @State private var mode = LibraryMode.notes
    @State private var search = ""
    @State private var isImporting = false
    @State private var prompt: NamePrompt?
    @State private var pendingDeletion: DocumentRow?
    @State private var isConfirmingEmptyTrash = false
    @State private var taggedDocument: DocumentRow?
    @State private var historyDocument: DocumentRow?
    @State private var coverPhotoDocument: DocumentRow?
    @State private var pickedCover: PhotosPickerItem?
    @State private var refreshToken = 0

    private var library: LibraryModel { app.library }
    private var sort: LibrarySort { LibrarySort(rawValue: sortRaw) ?? .modified }
    private var isTrash: Bool { item == .trash }

    private var folderID: String? {
        if case .folder(let id) = item { return id }
        return nil
    }

    private var title: Text {
        switch item {
        case .recents: return Text("Recents")
        case .favorites: return Text("Favorites")
        case .trash: return Text("Trash")
        case .folder(let id): return Text(verbatim: library.folderName(id: id) ?? "")
        case .tag(let tag): return Text(verbatim: "#" + tag)
        default: return Text("Home")
        }
    }

    var body: some View {
        Group {
            if mode == .flashcards {
                FlashcardDecksView()
            } else {
                notes
            }
        }
        .toolbar {
            if item == .all {
                ToolbarItem(placement: .principal) {
                    Picker("Library", selection: $mode) {
                        Label("Notes", systemImage: "book.closed").tag(LibraryMode.notes)
                        Label("Flashcards", systemImage: "rectangle.on.rectangle.angled").tag(LibraryMode.flashcards)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 320)
                    .accessibilityIdentifier("library.mode")
                }
            }
        }
    }

    private var showsFolders: Bool {
        search.isEmpty && (item == .all || folderID != nil)
    }

    private var notes: some View {
        let documents = library.documents(for: item, search: search, sort: sort)
        let folders = showsFolders ? library.childFolders(of: folderID) : []

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if !folders.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 16)], spacing: 16) {
                        ForEach(folders) { folder in
                            FolderCard(
                                folder: folder,
                                count: library.documents(for: .folder(folder.id), search: "", sort: sort).count
                            ) {
                                app.sidebarSelection = .folder(folder.id)
                            } onRename: {
                                prompt = NamePrompt(title: "Rename Folder", initialText: folder.name) { name in
                                    library.renameFolder(id: folder.id, to: name)
                                }
                            } onColor: { raw in
                                FolderColors.set(raw, for: folder.id)
                                refreshToken += 1
                            }
                        }
                    }
                    .id(refreshToken)
                }
                if !documents.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text").foregroundStyle(Vivid.blue)
                        let sectionTitle: LocalizedStringKey = isTrash ? "In the Trash" : "Notes"
                        Text(sectionTitle)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.text)
                        Text(verbatim: "\(documents.count)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Vivid.blue.gradient))
                        Spacer()
                    }
                    .padding(.top, 6)
                }
                if showsList {
                    VStack(spacing: 10) {
                        ForEach(documents) { document in
                            DocumentListRow(document: document)
                                .onTapGesture { app.open(document) }
                                .contextMenu { menu(for: document) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("library.card")
                        }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 26)], spacing: 30) {
                        ForEach(documents) { document in
                            DocumentCard(document: document)
                                .onTapGesture { app.open(document) }
                                .contextMenu { menu(for: document) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("library.card")
                        }
                    }
                }
                Spacer(minLength: 90)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color(uiColor: .systemBackground).opacity(0.92))
                    .shadow(color: .black.opacity(0.06), radius: 16, y: 6))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(LibraryBackdrop())
        .overlay {
            if documents.isEmpty, folders.isEmpty { emptyState }
        }
        .overlay {
            if let message = library.busyMessage {
                ProgressView(message)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isTrash { floatingButtons }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: Text("Search titles"))
        .toolbar { toolbar }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.pdf, .image, .agentNote],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { await library.importFiles(urls, folderID: folderID) }
            case .failure(let error):
                library.errorMessage = error.localizedDescription
            }
        }
        .photosPicker(
            isPresented: Binding(get: { coverPhotoDocument != nil }, set: { if !$0 && pickedCover == nil { coverPhotoDocument = nil } }),
            selection: $pickedCover, matching: .images)
        .onChange(of: pickedCover) { _, item in
            guard let item, let document = coverPhotoDocument, let id = document.documentID else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    do {
                        try CoverPhotos.save(data, for: id)
                        library.setPhotoCover(for: document)
                    } catch {
                        library.errorMessage = String(localized: "This picture could not be read.")
                    }
                }
                pickedCover = nil
                coverPhotoDocument = nil
            }
        }
        .namePrompt($prompt)
        .sheet(item: $taggedDocument) { document in
            TagEditor(document: document)
        }
        .sheet(item: $historyDocument) { document in
            VersionHistorySheet(document: document)
        }
        .confirmationDialog(
            "Delete permanently?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { document in
            Button("Delete Permanently", role: .destructive) {
                library.deletePermanently(document)
            }
        } message: { _ in
            Text("This notebook and its handwriting will be removed from this device. This cannot be undone.")
        }
        .confirmationDialog("Empty the trash?", isPresented: $isConfirmingEmptyTrash, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) { library.emptyTrash() }
        } message: {
            Text("All notebooks in the trash will be removed from this device. This cannot be undone.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: library.errorMessage ?? "")
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            title
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            if !isTrash {
                Menu {
                    newNotebookMenu
                    Button {
                        prompt = NamePrompt(title: "New Folder", initialText: "") { name in
                            library.createFolder(name: name, parentID: folderID)
                        }
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                    Button {
                        isImporting = true
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Vivid.blue)
                }
                .accessibilityLabel("Add")
            }
            Spacer()
            Menu {
                Picker("Sort by", selection: $sortRaw) {
                    Text("Date Modified").tag(LibrarySort.modified.rawValue)
                    Text("Date Created").tag(LibrarySort.created.rawValue)
                    Text("Title").tag(LibrarySort.title.rawValue)
                }
            } label: {
                Label {
                    switch sort {
                    case .title: Text("Title")
                    case .created: Text("Date Created")
                    default: Text("Date Modified")
                    }
                } icon: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text.opacity(0.8))
            }
            .disabled(item == .recents)
            Button {
                withAnimation { showsList.toggle() }
            } label: {
                Image(systemName: showsList ? "square.grid.2x2" : "list.bullet")
                    .font(.title3)
                    .foregroundStyle(Theme.text.opacity(0.8))
            }
            .accessibilityLabel(showsList ? Text("Show as Grid") : Text("Show as List"))
        }
    }

    @ViewBuilder
    private var newNotebookMenu: some View {
        Menu {
            ForEach(PageTemplate.allCases, id: \.self) { template in
                Button {
                    createNotebook(template)
                } label: {
                    Label(template.title, systemImage: template.symbol)
                }
            }
        } label: {
            Label("New Notebook", systemImage: "book.closed")
        }
    }

    private var floatingButtons: some View {
        HStack(spacing: 14) {
            Button {
                isImporting = true
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Vivid.blue)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.regularMaterial))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            .accessibilityLabel("Import")
            .accessibilityIdentifier("library.quickImport")
            Button(action: quickNote) {
                Image(systemName: "bolt.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(LinearGradient(colors: [Vivid.purple, Vivid.blue], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: Vivid.purple.opacity(0.4), radius: 8, y: 4)
            }
            .accessibilityLabel("Quick Note")
            .accessibilityIdentifier("library.quickNote")
            Menu {
                newNotebookMenu
                Button {
                    prompt = NamePrompt(title: "New Folder", initialText: "") { name in
                        library.createFolder(name: name, parentID: folderID)
                    }
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(LinearGradient(colors: [Vivid.blue, Color(red: 0.08, green: 0.35, blue: 0.85)], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: Vivid.blue.opacity(0.45), radius: 10, y: 5)
            } primaryAction: {
                createNotebook(defaultTemplate)
            }
            .accessibilityLabel("New Notebook")
            .accessibilityIdentifier("library.new")
        }
        .padding(28)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            switch item {
            case .trash:
                ContentUnavailableView(
                    "Trash is empty", systemImage: "trash",
                    description: Text("Notebooks you delete stay here until you remove them permanently."))
            case .favorites:
                ContentUnavailableView(
                    "No favorites yet", systemImage: "star",
                    description: Text("Touch and hold a notebook and choose Favorite."))
            case .recents:
                ContentUnavailableView(
                    "Nothing opened yet", systemImage: "clock",
                    description: Text("Notebooks you open will appear here."))
            default:
                ContentUnavailableView {
                    Label("No notebooks here", systemImage: "square.and.pencil")
                } description: {
                    Text("Create a notebook or import a PDF to start writing.")
                } actions: {
                    Button("New Notebook") { createNotebook(defaultTemplate) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("library.empty.newNotebook")
                    Button("Import PDF") { isImporting = true }
                }
            }
        }
    }

    private var defaultTemplate: PageTemplate {
        PageTemplate(rawValue: defaultTemplateRaw) ?? .ruled
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if isTrash {
                Button("Empty Trash", role: .destructive) { isConfirmingEmptyTrash = true }
                    .disabled(library.trashCount == 0)
            }
        }
    }

    @ViewBuilder
    private func menu(for document: DocumentRow) -> some View {
        if document.isTrashed {
            Button {
                library.restore(document)
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) {
                pendingDeletion = document
            } label: {
                Label("Delete Permanently", systemImage: "trash.slash")
            }
        } else {
            Button {
                app.open(document)
            } label: {
                Label("Open", systemImage: "square.and.pencil")
            }
            Button {
                prompt = NamePrompt(title: "Rename Notebook", initialText: document.title) { name in
                    library.rename(document, to: name)
                }
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                library.toggleFavorite(document)
            } label: {
                let favoriteTitle: LocalizedStringKey = document.isFavorite ? "Remove Favorite" : "Favorite"
                Label(favoriteTitle, systemImage: document.isFavorite ? "star.slash" : "star")
            }
            Button {
                Task { await library.duplicate(document) }
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            Button {
                taggedDocument = document
            } label: {
                Label("Tags…", systemImage: "tag")
            }
            Button {
                historyDocument = document
            } label: {
                Label("Version History…", systemImage: "clock.arrow.circlepath")
            }
            Menu {
                Button {
                    coverPhotoDocument = document
                } label: {
                    Label("Choose Photo…", systemImage: "photo")
                }
                Button("First Page") { library.setCover(nil, for: document) }
                ForEach(NotebookCover.allCases) { cover in
                    Button {
                        library.setCover(cover, for: document)
                    } label: {
                        Text(cover.title)
                    }
                }
            } label: {
                Label("Cover", systemImage: "book.closed")
            }
            Button {
                Task { await library.setProtected(!document.isProtected, for: document) }
            } label: {
                let title: LocalizedStringKey = document.isProtected ? "Remove Lock" : "Lock…"
                Label(title, systemImage: document.isProtected ? "lock.open" : "lock")
            }
            Menu {
                Button("All Notes (no folder)") { library.move(document, toFolder: nil) }
                ForEach(library.folderPaths, id: \.id) { entry in
                    Button(entry.path) { library.move(document, toFolder: entry.id) }
                }
            } label: {
                Label("Move to", systemImage: "folder")
            }
            Divider()
            Button(role: .destructive) {
                library.moveToTrash(document)
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
        }
    }

    /// One tap to a fresh notebook with a cheerful cover.
    private func quickNote() {
        guard let row = library.createNotebook(template: defaultTemplate, folderID: folderID) else { return }
        if let cover = NotebookCover.allCases.randomElement() {
            library.setCover(cover, for: row)
        }
        app.open(row)
    }

    private func createNotebook(_ template: PageTemplate) {
        if let row = library.createNotebook(template: template, folderID: folderID) {
            app.open(row)
        }
    }
}

/// A folder in the library grid.
struct FolderCard: View {
    let folder: FolderNode
    let count: Int
    let onOpen: () -> Void
    let onRename: () -> Void
    let onColor: (String) -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 16) {
                FolderIcon(color: FolderColors.color(for: folder.id))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: folder.name)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(count) notes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.07), radius: 8, y: 4))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("library.folder")
        .contextMenu {
            Button(action: onRename) {
                Label("Rename", systemImage: "pencil")
            }
            Menu {
                ForEach(FolderColors.choices, id: \.raw) { choice in
                    Button {
                        onColor(choice.raw)
                    } label: {
                        Text(FolderColors.name(choice.raw))
                    }
                }
            } label: {
                Label("Color", systemImage: "paintpalette")
            }
        }
    }
}

struct DocumentCard: View {
    let document: DocumentRow

    @Environment(AppModel.self) private var app
    @State private var cover: UIImage?
    @State private var photo: UIImage?

    private var coverStyle: NotebookCover? {
        document.coverStyle.flatMap(NotebookCover.init(rawValue:))
    }

    private var hasPhotoCover: Bool { document.coverStyle == CoverPhotos.marker }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if document.isProtected {
                    LockedCoverView()
                        .shadow(color: .black.opacity(0.22), radius: 10, x: 2, y: 8)
                } else if hasPhotoCover, let photo {
                    PhotoCoverView(image: photo, title: document.title)
                } else if let coverStyle {
                    NotebookCoverView(cover: coverStyle, title: document.title)
                        .shadow(color: coverStyle.colors.last?.opacity(0.45) ?? .black.opacity(0.2), radius: 12, x: 2, y: 9)
                } else {
                    paperStack
                }
            }
            .aspectRatio(0.74, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                Button {
                    app.library.toggleFavorite(document)
                } label: {
                    Image(systemName: document.isFavorite ? "star.fill" : "star")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(document.isFavorite ? Vivid.orange : Color.gray.opacity(0.7))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.white.opacity(0.9)))
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                }
                .padding(8)
                .accessibilityLabel(document.isFavorite ? Text("Favorite") : Text("Add to Favorites"))
                .opacity(document.isTrashed ? 0 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if document.hasPDF, !document.isProtected {
                    Text(verbatim: "PDF")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.red.gradient))
                        .padding(8)
                }
            }
            .opacity(document.isTrashed ? 0.55 : 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: document.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)

                if !document.tags.isEmpty {
                    Text(verbatim: document.tags.map { "#" + $0 }.joined(separator: " "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Vivid.pink)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Text(document.modifiedAt, format: .dateTime.day().month().year())
                        .foregroundStyle(.secondary)
                    Text(verbatim: "·")
                        .foregroundStyle(.secondary)
                    Text("\(document.pageCount) pages")
                        .fontWeight(.semibold)
                        .foregroundStyle(Vivid.blue)
                }
                .font(.caption)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: document.modifiedAt) {
            // A locked notebook's pages are never rendered in the library.
            guard !document.isProtected, let id = document.documentID else { return }
            if hasPhotoCover { photo = CoverPhotos.image(for: id) }
            cover = await app.thumbnails.cover(for: id, stamp: document.modifiedAt)
        }
        .task(id: document.coverStyle) {
            if hasPhotoCover, let id = document.documentID { photo = CoverPhotos.image(for: id) }
        }
    }
}

extension DocumentCard {
    /// The first page as a sheet of paper with two more sheets peeking out behind it.
    @ViewBuilder
    fileprivate var paperStack: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { layer in
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(white: layer == 0 ? 0.90 : 0.95))
                    .rotationEffect(.degrees(layer == 0 ? 4 : -2.5))
                    .offset(x: layer == 0 ? 6 : -3, y: layer == 0 ? 4 : 2)
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 2)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white)
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: document.hasPDF ? "doc.richtext" : "note.text")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(Theme.accent.opacity(0.5))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.black.opacity(0.06)))
            .shadow(color: .black.opacity(0.16), radius: 10, y: 6)
        }
    }
}

/// A notebook whose cover is a picture from Photos.
struct PhotoCoverView: View {
    let image: UIImage
    let title: String

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                Text(verbatim: title)
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(10)
            }
            .overlay(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.18)).frame(width: geometry.size.width * 0.07)
            }
            .clipShape(NotebookShape())
            .shadow(color: .black.opacity(0.25), radius: 10, x: 2, y: 8)
        }
    }
}

/// A notebook as a row (list layout).
struct DocumentListRow: View {
    let document: DocumentRow
    @Environment(AppModel.self) private var app
    @State private var cover: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.white)
                if let cover, !document.isProtected {
                    Image(uiImage: cover).resizable().scaledToFit()
                } else {
                    Image(systemName: document.isProtected ? "lock.fill" : "note.text").foregroundStyle(Vivid.blue)
                }
            }
            .frame(width: 48, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: document.title).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 6) {
                    Text(document.modifiedAt, format: .dateTime.day().month().year())
                    Text(verbatim: "·")
                    Text("\(document.pageCount) pages").foregroundStyle(Vivid.blue)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if document.isFavorite {
                Image(systemName: "star.fill").foregroundStyle(Vivid.orange)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(uiColor: .secondarySystemGroupedBackground)))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: document.modifiedAt) {
            guard !document.isProtected, let id = document.documentID else { return }
            cover = await app.thumbnails.cover(for: id, stamp: document.modifiedAt)
        }
    }
}

/// Shrinks slightly while pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Adds and removes tags on one notebook. Existing tags from the whole library are offered.
struct TagEditor: View {
    let document: DocumentRow

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var newTag = ""

    private var choices: [String] {
        Array(Set(app.library.allTags).union(selected))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("New tag", text: $newTag)
                            .textInputAutocapitalization(.never)
                            .onSubmit(addTag)
                            .accessibilityIdentifier("tags.newTag")
                        Button("Add", action: addTag)
                            .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if !choices.isEmpty {
                    Section("Tags") {
                        ForEach(choices, id: \.self) { tag in
                            Button {
                                if !selected.insert(tag).inserted { selected.remove(tag) }
                            } label: {
                                HStack {
                                    Text(verbatim: "#" + tag).foregroundStyle(Theme.text)
                                    Spacer()
                                    if selected.contains(tag) {
                                        Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: document.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        addTag()
                        app.library.setTags(Array(selected), for: document)
                        dismiss()
                    }
                    .accessibilityIdentifier("tags.done")
                }
            }
        }
        .onAppear { selected = Set(document.tags) }
    }

    private func addTag() {
        // "#anatomy" and "anatomy" are the same tag.
        let tag = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !tag.isEmpty else { return }
        selected.insert(tag)
        newTag = ""
    }
}
