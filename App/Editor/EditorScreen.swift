import AgentNotesCore
import PhotosUI
import SwiftUI
import UIKit

/// Loads the document and shows either the editor or an honest failure screen.
struct EditorHost: View {
    let documentID: UUID

    @Environment(AppModel.self) private var app
    @State private var model: EditorModel?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let model {
                EditorScreen(model: model)
            } else if let loadError {
                ContentUnavailableView {
                    Label("This notebook could not be opened", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: loadError)
                } actions: {
                    Button("Back to Library") { app.closeDocument() }
                }
            } else {
                ProgressView()
            }
        }
        .task {
            guard model == nil, loadError == nil else { return }
            do {
                let editor = try EditorModel(documentID: documentID, store: app.store, thumbnails: app.thumbnails)
                editor.openTarget = app.openTarget
                model = editor
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

private struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SharedImages: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct EditorScreen: View {
    @Bindable var model: EditorModel

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.allowsFingerDrawing) private var allowsFingerDrawing = false
    @AppStorage(EditorPrefs.railHidden) private var railHidden = false
    @State private var showsThumbnails = false
    @State private var prompt: NamePrompt?
    @State private var pagePendingDeletion: PageRecord?
    @State private var sharedFile: SharedFile?
    @State private var isExporting = false
    @State private var isPickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var isPickingBackground = false
    @State private var isPickingSticker = false
    @State private var pickedBackground: PhotosPickerItem?
    @State private var isScanning = false
    @State private var isAddingLink = false
    @State private var isLaserActive = false
    @State private var isGeneratingImage = false
    @State private var isRecognizing = false
    @State private var sharedImages: SharedImages?
    @State private var isCustomizingToolbar = false
    @State private var showsEditorSettings = false

    var body: some View {
        VStack(spacing: 0) {
            if model.isReadingMode { readingBar } else { topBar }
            HStack(spacing: 0) {
                if !model.isReadingMode {
                    if !railHidden {
                        EditorRail(model: model, allowsFingerDrawing: $allowsFingerDrawing) {
                            showsEditorSettings = true
                        }
                        .transition(.move(edge: .leading))
                    }
                    if showsThumbnails {
                        PageSidebar(model: model) { pagePendingDeletion = $0 }
                            .frame(width: 148)
                        Divider()
                    }
                }
                canvas
            }
            // Pages scroll under the home indicator instead of leaving an empty strip.
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Theme.backdrop)
        .overlay {
            if isExporting {
                ProgressView("Exporting…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            } else if isRecognizing {
                ProgressView("Reading the page…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            } else if model.isReadingCircle {
                ProgressView("Reading the text…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            }
        }
        .onChange(of: model.tool.kind) { _, kind in
            // Leaving a selection mode clears its selection.
            if kind != .objects { model.select(nil) }
            if kind != .text { model.setTextSelection(nil) }
        }
        .sheet(item: $model.circleLookup) { request in
            TextToolsSheet(
                title: "Translate", text: request.text, onInsert: { model.insertTextBlock($0) },
                note: "Read from the marked area. Fix any misread letters before translating or searching.",
                extraActions: lookupActions(for: request))
        }
        .sheet(item: $model.textToolsRequest) { request in
            switch request.origin {
            case .recognized:
                TextToolsSheet(
                    title: "Recognized Text", text: request.text,
                    onInsert: { model.insertTextBlock($0) },
                    note: "Check the text: recognition can misread handwriting. Edit it here before putting it on the page.")
            case .selection:
                TextToolsSheet(title: "Text Tools", text: request.text, onInsert: nil, note: nil)
            }
        }
        .sheet(isPresented: $isCustomizingToolbar) { ToolbarCustomizer() }
        .sheet(isPresented: $showsEditorSettings) { EditorSettingsSheet(allowsFingerDrawing: $allowsFingerDrawing) }
        .fullScreenCover(isPresented: $isScanning) {
            DocumentScanner { images in
                model.addImagePages(images)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $sharedImages) { shared in
            ActivityView(items: shared.urls)
        }
        .modifier(ImageGenerationSheet(isPresented: $isGeneratingImage) { data in
            model.insertImage(data: data)
        })
        .sheet(isPresented: $isAddingLink) {
            LinkSheet(pageCount: model.manifest.pages.count, currentPage: model.currentPageIndex) { label, choice in
                switch choice {
                case .page(let index):
                    if model.manifest.pages.indices.contains(index) {
                        model.insertLink(label: label, link: .page(model.manifest.pages[index].id))
                    }
                case .web(let url):
                    model.insertLink(label: label, link: .web(url))
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Leaving the foreground: get everything on disk before the app can be suspended or killed.
            if phase != .active {
                model.persistNow()
                app.library.refreshRow(from: model.manifest)
            }
        }
        .namePrompt($prompt)
        .sheet(item: $sharedFile) { file in
            ActivityView(items: [file.url])
        }
        .sheet(item: $model.textEditTarget) { target in
            TextEditSheet(initialText: target.text) { text in
                model.applyText(text, to: target.selection)
            }
        }
        .photosPicker(isPresented: $isPickingPhoto, selection: $pickedPhoto, matching: .images)
        .photosPicker(isPresented: $isPickingBackground, selection: $pickedBackground, matching: .images)
        .sheet(isPresented: $isPickingSticker) {
            StickerPicker { data, size in
                model.insertSticker(pngData: data, size: size)
            }
        }
        .onChange(of: pickedBackground) { _, item in
            guard let item, let pageID = model.currentPage?.id else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    model.setBackgroundImage(data: data, pageID: pageID)
                } else {
                    model.alertMessage = String(localized: "This picture could not be read.")
                }
                pickedBackground = nil
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                HStack(spacing: 16) {
                    Text(verbatim: notice)
                    Button("Undo") {
                        model.canvas?.undo()
                        model.dismissNotice()
                    }
                    .fontWeight(.semibold)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 28)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("editor.notice")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.notice)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    model.insertImage(data: data)
                } else {
                    model.alertMessage = String(localized: "This picture could not be read.")
                }
                pickedPhoto = nil
            }
        }
        .confirmationDialog(
            "Delete this page?",
            isPresented: Binding(
                get: { pagePendingDeletion != nil },
                set: { if !$0 { pagePendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pagePendingDeletion
        ) { page in
            Button("Delete Page", role: .destructive) { model.deletePage(page.id) }
        } message: { _ in
            Text("The page and its handwriting will be removed. This cannot be undone, and it clears the undo history.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: model.alertMessage ?? "")
        }
    }

    // MARK: Canvas and what floats over it

    private var canvas: some View {
        EditorCanvasView(
            model: model,
            tool: model.tool,
            layoutVersion: model.layoutVersion,
            allowsFingerDrawing: allowsFingerDrawing,
            guide: model.isReadingMode ? nil : model.guide,
            guideStyle: model.guideStyle,
            isReadingMode: model.isReadingMode,
            isListening: model.isListening)
        .overlay {
            if isLaserActive && model.isReadingMode {
                LaserPointerOverlay()
            }
        }
        .overlay(alignment: .top) {
            if !model.isReadingMode {
                ContextBar(model: model)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !model.isReadingMode {
                VStack(alignment: .trailing, spacing: 10) {
                    CountdownPill()
                        .padding(.trailing, 12)
                        .padding(.top, 12)
                    FavoritePensRail(model: model)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text("Page \(model.currentPageIndex + 1) of \(model.manifest.pages.count)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(LinearGradient(
                    colors: [Vivid.blue, Vivid.purple], startPoint: .leading, endPoint: .trailing)))
                .shadow(color: Vivid.blue.opacity(0.3), radius: 6, y: 3)
                .padding(16)
                .allowsHitTesting(false)
        }
        .overlay {
            if model.showsCalculator, !model.isReadingMode {
                CalculatorPanel(onInsert: { model.insertTextBlock($0) }) {
                    withAnimation { model.showsCalculator = false }
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .overlay {
            GeometryReader { geometry in
                if let request = model.translation {
                    TranslationBubble(
                        request: request,
                        onClose: { withAnimation { model.translation = nil } },
                        onInsert: { text in
                            model.insertLinkedText(text, below: request.area, pageID: request.pageID)
                            model.translation = nil
                        },
                        onMore: { text in
                            model.translation = nil
                            model.circleLookup = CircleLookupRequest(text: text, pageID: request.pageID, area: request.area)
                        })
                    .position(bubblePosition(for: request.screenRect, in: geometry.size))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.translation?.id)
        .animation(.easeInOut(duration: 0.2), value: model.tool.kind)
    }

    /// Below the marked text when there is room, otherwise above it; always on screen.
    private func bubblePosition(for rect: CGRect?, in size: CGSize) -> CGPoint {
        let width: CGFloat = 400
        let height: CGFloat = 250
        guard let rect else { return CGPoint(x: size.width / 2, y: 150) }
        let x = min(max(rect.midX, width / 2 + 12), size.width - width / 2 - 12)
        let below = rect.maxY + 14 + height / 2
        let y = below + height / 2 < size.height ? below : max(rect.minY - 14 - height / 2, height / 2 + 12)
        return CGPoint(x: x, y: y)
    }

    // MARK: Top bar

    /// CollaNote-style bar: notebook controls on the leading side, the tools in the middle,
    /// insert, export and pages on the trailing side.
    private var topBar: some View {
        HStack(spacing: 4) {
            Button(action: close) {
                barIcon("chevron.backward", tint: Vivid.blue)
            }
            .accessibilityLabel("Library")
            .accessibilityIdentifier("editor.back")

            Menu {
                Button {
                    prompt = NamePrompt(title: "Rename Notebook", initialText: model.manifest.title) { title in
                        model.rename(to: title)
                    }
                } label: {
                    Label("Rename Notebook", systemImage: "pencil")
                }
                Divider()
                pageActions
                Divider()
                Button {
                    withAnimation { model.isReadingMode = true }
                } label: {
                    Label("Reading Mode", systemImage: "book")
                }
                Button {
                    withAnimation { railHidden.toggle() }
                } label: {
                    let title: LocalizedStringKey = railHidden ? "Show Side Tools" : "Hide Side Tools"
                    Label(title, systemImage: "sidebar.leading")
                }
                Toggle(isOn: $allowsFingerDrawing) {
                    Label("Draw with finger", systemImage: "hand.point.up.left.fill")
                }
                Button {
                    isCustomizingToolbar = true
                } label: {
                    Label("Customize Toolbar", systemImage: "slider.horizontal.3")
                }
            } label: {
                barIcon("line.3.horizontal", tint: Vivid.purple)
            }
            .accessibilityLabel("Page actions")

            Button {
                model.canvas?.undo()
            } label: {
                barIcon("arrow.uturn.backward", tint: Vivid.teal)
            }
            .disabled(!model.canUndo)
            .opacity(model.canUndo ? 1 : 0.35)
            .keyboardShortcut("z", modifiers: .command)
            .accessibilityLabel("Undo")

            Button {
                model.canvas?.redo()
            } label: {
                barIcon("arrow.uturn.forward", tint: Vivid.teal)
            }
            .disabled(!model.canRedo)
            .opacity(model.canRedo ? 1 : 0.35)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .accessibilityLabel("Redo")

            Spacer(minLength: 6)
            ViewThatFits(in: .horizontal) {
                ToolbarTools(model: model, allowsFingerDrawing: $allowsFingerDrawing,
                             onImage: { isPickingPhoto = true }, onCustomize: { isCustomizingToolbar = true })
                ScrollView(.horizontal, showsIndicators: false) {
                    ToolbarTools(model: model, allowsFingerDrawing: $allowsFingerDrawing,
                                 onImage: { isPickingPhoto = true }, onCustomize: { isCustomizingToolbar = true })
                }
            }
            Spacer(minLength: 6)

            Menu {
                Menu {
                    ForEach(PageTemplate.allCases, id: \.self) { template in
                        Button {
                            model.addPage(template: template)
                        } label: {
                            Label(template.title, systemImage: template.symbol)
                        }
                    }
                } label: {
                    Label("Add Page", systemImage: "doc.badge.plus")
                }
                Divider()
                insertItems
            } label: {
                barIcon("plus.circle", tint: Vivid.green)
            }
            .accessibilityLabel("Insert")

            Menu {
                Button {
                    export { try await model.exportPDF() }
                } label: {
                    Label("PDF with annotations (flattened)", systemImage: "doc.richtext")
                }
                Button {
                    export { try await model.exportPackage() }
                } label: {
                    Label("Editable notebook package", systemImage: "shippingbox")
                }
                Button {
                    exportImages()
                } label: {
                    Label("Pages as Images (PNG)", systemImage: "photo.stack")
                }
                Button {
                    printNotebook()
                } label: {
                    Label("Print…", systemImage: "printer")
                }
            } label: {
                barIcon("square.and.arrow.up", tint: Vivid.blue)
            }
            .accessibilityLabel("Export")
            .disabled(isExporting)

            Button {
                withAnimation { showsThumbnails.toggle() }
            } label: {
                barIcon("square.on.square", tint: Vivid.indigo, isActive: showsThumbnails)
            }
            .accessibilityLabel("Page thumbnails")
            .accessibilityIdentifier("editor.pages")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            LinearGradient(
                colors: [Color(red: 0.86, green: 0.93, blue: 1.0), Color(red: 0.93, green: 0.90, blue: 1.0)],
                startPoint: .leading, endPoint: .trailing)
            .opacity(0.9)
            .background(.regularMaterial)
            .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5)
        }
    }

    /// Reading mode: just the page, with a laser pointer for presenting.
    private var readingBar: some View {
        HStack(spacing: 10) {
            Button(action: close) {
                barIcon("chevron.backward", tint: Vivid.blue)
            }
            .accessibilityLabel("Library")
            .accessibilityIdentifier("editor.back")
            Text(verbatim: model.manifest.title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer()
            Button {
                isLaserActive.toggle()
            } label: {
                Label("Laser", systemImage: "light.max")
                    .labelStyle(.titleAndIcon)
                    .barChip(isActive: isLaserActive, tint: Vivid.red)
            }
            .buttonStyle(PressableStyle())
            .accessibilityAddTraits(isLaserActive ? .isSelected : [])
            .accessibilityIdentifier("editor.laser")
            Button {
                withAnimation { model.isReadingMode = false }
            } label: {
                Label("Write", systemImage: "pencil.tip")
                    .labelStyle(.titleAndIcon)
                    .barChip(isActive: true, tint: Vivid.orange)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Reading Mode")
            .accessibilityIdentifier("editor.reading")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private func barIcon(_ symbol: String, tint: Color, isActive: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isActive ? Color.white : tint)
            .frame(width: 40, height: 40)
            .background(Circle().fill(isActive ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.clear)))
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var insertItems: some View {
        Button {
            model.insertObject(kind: .text)
        } label: {
            Label("Text Box", systemImage: "textformat")
        }
        Menu {
            ForEach(NoteStyle.allCases, id: \.self) { style in
                Button {
                    model.insertObject(kind: .stickyNote, noteStyle: style)
                } label: {
                    Label(style.title, systemImage: style.symbol)
                }
            }
        } label: {
            Label("Sticky Note", systemImage: "note.text")
        }
        Menu {
            ForEach(ShapeKind.allCases, id: \.self) { shape in
                Button {
                    model.insertObject(kind: .shape, shape: shape)
                } label: {
                    Label(shape.title, systemImage: shape.symbol)
                }
            }
        } label: {
            Label("Shape", systemImage: "square.on.circle")
        }
        Button {
            isPickingPhoto = true
        } label: {
            Label("Image from Photos", systemImage: "photo")
        }
        Button {
            isPickingSticker = true
        } label: {
            Label("Sticker…", systemImage: "face.smiling")
        }
        Button {
            isScanning = true
        } label: {
            Label("Scan Document", systemImage: "doc.viewfinder")
        }
        .disabled(!DocumentScanner.isAvailable)
        Button {
            isAddingLink = true
        } label: {
            Label("Link…", systemImage: "link")
        }
        ImageGenerationAvailability { supported in
            if supported {
                Button {
                    isGeneratingImage = true
                } label: {
                    Label("Generate Image…", systemImage: "apple.image.playground")
                }
            }
        }
    }

    @ViewBuilder
    private var pageActions: some View {
        if let page = model.currentPage {
            if page.pdf == nil {
                Menu {
                    ForEach(PageTemplate.allCases, id: \.self) { template in
                        Button {
                            model.setTemplate(template, forPage: page.id)
                        } label: {
                            Label(template.title, systemImage: template.symbol)
                        }
                    }
                } label: {
                    Label("Change Template", systemImage: "rectangle.dashed")
                }
                Button {
                    isPickingBackground = true
                } label: {
                    Label("Background Image…", systemImage: "photo.on.rectangle")
                }
                if page.backgroundAsset != nil {
                    Button {
                        model.removeBackgroundImage(pageID: page.id)
                    } label: {
                        Label("Remove Background Image", systemImage: "rectangle.slash")
                    }
                }
            }
            Button {
                recognize(handwritingOnly: true)
            } label: {
                Label("Recognize Handwriting", systemImage: "text.viewfinder")
            }
            Button {
                recognize(handwritingOnly: false)
            } label: {
                Label("Recognize All Text on Page", systemImage: "doc.text.viewfinder")
            }
            Divider()
            Button {
                model.toggleBookmark(page.id)
            } label: {
                let title: LocalizedStringKey = page.isBookmarked ? "Remove Bookmark" : "Bookmark Page"
                Label(title, systemImage: page.isBookmarked ? "bookmark.slash" : "bookmark")
            }
            Button {
                model.duplicatePage(page.id)
            } label: {
                Label("Duplicate Page", systemImage: "plus.square.on.square")
            }
            Button(role: .destructive) {
                pagePendingDeletion = page
            } label: {
                Label("Delete Page", systemImage: "trash")
            }
            .disabled(model.manifest.pages.count <= 1)
        }
    }

    // MARK: Actions

    /// What can be done with marked text besides translate and look up.
    private func lookupActions(for request: CircleLookupRequest) -> [TextToolAction] {
        [
            TextToolAction(id: "web", title: "Search the Web", symbol: "globe", tint: Vivid.blue) { text in
                if let url = Self.webSearchURL(text) { UIApplication.shared.open(url) }
            },
            TextToolAction(id: "link", title: "Put Link on Page", symbol: "link", tint: Vivid.green) { text in
                guard let url = Self.webSearchURL(text) else { return }
                model.insertLink(
                    label: String(text.prefix(40)), link: .web(url), below: request.area, pageID: request.pageID)
            },
            TextToolAction(id: "notes", title: "Search My Notes", symbol: "text.magnifyingglass", tint: Vivid.purple) { text in
                model.persistNow()
                app.library.refreshRow(from: model.manifest)
                app.showSearch(for: text)
            }
        ]
    }

    /// A web search for the text (opened in the browser only when the user taps it).
    static func webSearchURL(_ text: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: text.trimmingCharacters(in: .whitespacesAndNewlines))]
        return components?.url
    }

    private func close() {
        let manifest = model.close()
        app.library.refreshRow(from: manifest)
        // Keep an earlier version for Version History (copied off the main thread).
        let store = app.store
        let id = manifest.id
        Task.detached(priority: .utility) { try? store.saveVersion(of: id) }
        app.closeDocument()
    }

    private func recognize(handwritingOnly: Bool) {
        isRecognizing = true
        Task {
            defer { isRecognizing = false }
            do {
                let text = try await model.recognizeTextOnCurrentPage(handwritingOnly: handwritingOnly)
                model.textToolsRequest = TextToolsRequest(text: text, origin: .recognized)
            } catch {
                model.alertMessage = error.localizedDescription
            }
        }
    }

    private func exportImages() {
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                sharedImages = SharedImages(urls: try await model.exportPageImages())
            } catch {
                model.alertMessage = error.localizedDescription
            }
        }
    }

    /// Prints the flattened PDF (the same file as the PDF export) with the system print dialog.
    private func printNotebook() {
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let url = try await model.exportPDF()
                let controller = UIPrintInteractionController.shared
                let info = UIPrintInfo.printInfo()
                info.jobName = model.manifest.title
                info.outputType = .general
                controller.printInfo = info
                controller.printingItem = url
                controller.present(animated: true)
            } catch {
                model.alertMessage = error.localizedDescription
            }
        }
    }

    private func export(_ operation: @escaping () async throws -> URL) {
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                sharedFile = SharedFile(url: try await operation())
            } catch {
                model.alertMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Page objects

extension NoteStyle {
    var title: LocalizedStringKey {
        switch self {
        case .plain: return "Plain"
        case .lined: return "Lined"
        case .grid: return "Grid Paper"
        case .taped: return "Taped"
        case .pinned: return "Pinned"
        }
    }

    var symbol: String {
        switch self {
        case .plain: return "note"
        case .lined: return "note.text"
        case .grid: return "squareshape.split.3x3"
        case .taped: return "bandage"
        case .pinned: return "pin"
        }
    }
}

extension ShapeKind {
    var title: LocalizedStringKey {
        switch self {
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .line: return "Line"
        case .arrow: return "Arrow"
        }
    }

    var symbol: String {
        switch self {
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.down.right"
        }
    }
}

/// Actions for selected PDF text, shown in the toolbar while the Select Text tool is active.
struct TextSelectionOptions: View {
    let model: EditorModel
    @Environment(AppModel.self) private var app
    @State private var didCopy = false

    var body: some View {
        if let selection = model.textSelection, !selection.text.isEmpty {
            HStack(spacing: 12) {
                Text(verbatim: "“" + String(selection.text.prefix(60)) + (selection.text.count > 60 ? "…" : "") + "”")
                    .font(.footnote)
                    .lineLimit(1)
                    .frame(maxWidth: 110, alignment: .leading)
                    .accessibilityIdentifier("text.selection")
                // Icons only for the common actions, so Explain and Translate fit beside them.
                Button {
                    UIPasteboard.general.string = selection.text
                    didCopy = true
                } label: {
                    let title: LocalizedStringKey = didCopy ? "Copied" : "Copy"
                    Label(title, systemImage: didCopy ? "checkmark" : "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("text.copy")
                Button {
                    let query = selection.text
                    model.persistNow()
                    app.library.refreshRow(from: model.manifest)
                    app.showSearch(for: query)
                } label: {
                    Label("Where Else?", systemImage: "text.magnifyingglass")
                        .labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("text.searchNotes")
                Button {
                    model.textToolsRequest = TextToolsRequest(text: selection.text, origin: .selection)
                } label: {
                    Label("Translate & Look Up", systemImage: "translate")
                        .labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("text.tools")
            }
            .onChange(of: selection) { _, _ in didCopy = false }
        } else if model.textSelection != nil {
            Text("No selectable text here. Scanned pages need OCR, which is not available yet.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            Text("Drag across the text of a PDF page to select it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Actions for the selected object, shown in the toolbar while the Objects tool is active.
struct ObjectOptions: View {
    let model: EditorModel

    private static let stickyColors = ["FFE066", "FFB86B", "B8F2C8", "A8E0FF", "D9C2FF", "FFC2D6", "FFFFFF"]

    var body: some View {
        if let object = model.selectedObject {
            HStack(spacing: 14) {
                if object.hasText {
                    Button {
                        if let selection = model.selection { model.beginEditingText(selection) }
                    } label: {
                        Image(systemName: "character.cursor.ibeam")
                    }
                    .accessibilityLabel("Edit Text")
                    .accessibilityIdentifier("object.editText")
                }

                if object.kind != .image {
                    let palette = object.kind == .stickyNote
                        ? Self.stickyColors
                        : ToolState.presetColors.map(\.hexString)
                    ForEach(palette, id: \.self) { hex in
                        Button {
                            model.updateSelected { $0.colorHex = hex }
                        } label: {
                            Circle()
                                .fill(Color(uiColor: UIColor(hex: hex)))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.gray.opacity(0.5), lineWidth: 1))
                        }
                        .accessibilityLabel("Color")
                    }
                }

                if let link = object.pageLink {
                    Button {
                        model.openLink(link)
                    } label: {
                        Label("Open Link", systemImage: "arrow.up.forward.square")
                    }
                    .accessibilityIdentifier("object.openLink")
                }

                if object.kind == .image {
                    Button {
                        Task { await model.removeBackgroundOfSelectedImage() }
                    } label: {
                        Label("Remove Background", systemImage: "person.crop.rectangle.badge.plus")
                    }
                    .accessibilityIdentifier("object.removeBackground")
                    .disabled(object.isLocked)
                }

                Divider().frame(height: 24)

                Button {
                    model.duplicateSelected()
                } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .accessibilityLabel("Duplicate")
                .accessibilityIdentifier("object.duplicate")

                Button {
                    model.reorderSelected(toFront: true)
                } label: {
                    Image(systemName: "square.3.layers.3d.top.filled")
                }
                .accessibilityLabel("Bring to Front")

                Button {
                    model.reorderSelected(toFront: false)
                } label: {
                    Image(systemName: "square.3.layers.3d.bottom.filled")
                }
                .accessibilityLabel("Send to Back")

                Button {
                    model.rotateSelected()
                } label: {
                    Image(systemName: "rotate.right")
                }
                .accessibilityLabel("Rotate")
                .accessibilityIdentifier("object.rotate")

                Button {
                    model.toggleLockSelected()
                } label: {
                    Image(systemName: object.isLocked ? "lock.fill" : "lock.open")
                }
                .accessibilityLabel(object.isLocked ? Text("Unlock") : Text("Lock"))
                .accessibilityIdentifier("object.lock")

                Button(role: .destructive) {
                    model.deleteSelected()
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete")
                .accessibilityIdentifier("object.delete")
                .disabled(object.isLocked)
            }
            .disabled(false)
        } else {
            Text("Tap an object to select it. Use Insert to add text, notes, shapes and images.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Edits the text of a text box or sticky note.
struct TextEditSheet: View {
    let initialText: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.title3)
                .padding(12)
                .focused($isFocused)
                .accessibilityIdentifier("object.textEditor")
                .navigationTitle("Edit Text")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            onSave(text)
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            text = initialText
            isFocused = true
        }
    }
}

// MARK: - Page thumbnails

struct PageSidebar: View {
    let model: EditorModel
    let onDelete: (PageRecord) -> Void

    var body: some View {
        List {
            ForEach(Array(model.manifest.pages.enumerated()), id: \.element.id) { index, page in
                PageThumbnailCell(model: model, page: page, index: index, isCurrent: index == model.currentPageIndex)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { model.goToPage(index) }
                    .contextMenu {
                        Button {
                            model.toggleBookmark(page.id)
                        } label: {
                            let title: LocalizedStringKey = page.isBookmarked ? "Remove Bookmark" : "Bookmark Page"
                            Label(title, systemImage: page.isBookmarked ? "bookmark.slash" : "bookmark")
                        }
                        Button {
                            model.duplicatePage(page.id)
                        } label: {
                            Label("Duplicate Page", systemImage: "plus.square.on.square")
                        }
                        Button(role: .destructive) {
                            onDelete(page)
                        } label: {
                            Label("Delete Page", systemImage: "trash")
                        }
                        .disabled(model.manifest.pages.count <= 1)
                    }
            }
            .onMove { offsets, destination in
                model.movePages(fromOffsets: offsets, toOffset: destination)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.backdrop)
    }
}

private struct ThumbnailKey: Hashable {
    let pageID: UUID
    let revision: Int
    let template: PageTemplate
}

struct PageThumbnailCell: View {
    let model: EditorModel
    let page: PageRecord
    let index: Int
    let isCurrent: Bool

    @State private var image: UIImage?

    var body: some View {
        let revision = model.inkRevisions[page.id] ?? 0

        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            }
            .aspectRatio(page.size.width / max(page.size.height, 1), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(isCurrent ? 0.18 : 0.10), radius: isCurrent ? 6 : 3, y: 2)
            .padding(3)
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(
                    isCurrent ? Theme.accent : Color.clear, lineWidth: 2.5))
            .overlay(alignment: .topTrailing) {
                if page.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .foregroundStyle(.red)
                        .padding(6)
                }
            }

            Text(index + 1, format: .number)
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? Color.white : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Page \(index + 1)"))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .task(id: ThumbnailKey(pageID: page.id, revision: revision, template: page.template)) {
            image = await model.thumbnails.pageThumbnail(manifest: model.manifest, page: page, revision: revision)
        }
    }
}

// MARK: - UIKit bridges

struct EditorCanvasView: UIViewControllerRepresentable {
    let model: EditorModel
    let tool: ToolState
    let layoutVersion: Int
    let allowsFingerDrawing: Bool
    let guide: DrawingGuide?
    let guideStyle: GuideStyle
    let isReadingMode: Bool
    let isListening: Bool

    final class Coordinator {
        var appliedTool: ToolState?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> EditorCanvasController {
        let controller = EditorCanvasController(model: model)
        model.canvas = controller
        sync(controller, context: context)
        return controller
    }

    func updateUIViewController(_ controller: EditorCanvasController, context: Context) {
        sync(controller, context: context)
        controller.reloadIfNeeded()
    }

    private func sync(_ controller: EditorCanvasController, context: Context) {
        controller.allowsFingerDrawing = allowsFingerDrawing
        if context.coordinator.appliedTool != tool {
            context.coordinator.appliedTool = tool
            controller.apply(tool: tool.makeTool())
        }
        controller.setInteraction(isReadingMode ? .read : (isListening ? .listen : tool.kind.pageInteraction))
        controller.setGuide(guide, style: guideStyle)
    }
}

/// The system share sheet (AirDrop, Save to Files, other apps).
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
