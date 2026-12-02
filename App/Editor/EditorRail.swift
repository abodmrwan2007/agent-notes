import AgentNotesCore
import PDFKit
import SwiftUI
import UIKit

/// The narrow column of tools on the leading edge of the editor.
struct EditorRail: View {
    @Bindable var model: EditorModel
    @Binding var allowsFingerDrawing: Bool
    let onSettings: () -> Void

    enum Panel: String, Identifiable {
        case ruler, recordings, bookmarks, contents, timer, search
        var id: String { rawValue }
    }

    @State private var panel: Panel?

    private var hasPDF: Bool { model.manifest.pages.contains { $0.pdf != nil } }

    var body: some View {
        VStack(spacing: 6) {
            railButton("hand.point.up.left", tint: Vivid.orange, isActive: allowsFingerDrawing,
                       title: "Draw with finger", id: "rail.hand") {
                allowsFingerDrawing.toggle()
            }
            railButton(model.guide?.symbol ?? "ruler", tint: Vivid.green, isActive: model.guide != nil,
                       title: "Rulers", id: "tool.ruler") {
                panel = .ruler
            }
            .popover(item: popoverBinding(.ruler)) { _ in RulerPopover(model: model) }
            railButton("plus.forwardslash.minus", tint: Vivid.blue, isActive: model.showsCalculator,
                       title: "Calculator", id: "rail.calculator") {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { model.showsCalculator.toggle() }
            }
            Capsule().fill(Color.secondary.opacity(0.25)).frame(width: 26, height: 1.5).padding(.vertical, 4)
            railButton(model.audio.isRecording ? "stop.circle.fill" : "mic", tint: Vivid.red, isActive: model.audio.isRecording,
                       title: model.audio.isRecording ? "Stop Recording" : "Record", id: "editor.record") {
                if model.audio.isRecording { model.stopRecording() } else { model.startRecording() }
            }
            railButton("waveform", tint: Vivid.pink, isActive: panel == .recordings,
                       title: "Recordings", id: "rail.recordings") {
                panel = .recordings
            }
            .popover(item: popoverBinding(.recordings)) { _ in
                RecordingsList(model: model)
                    .frame(width: 380, height: 480)
            }
            railButton("bookmark", tint: Vivid.purple, isActive: model.currentPage?.isBookmarked == true,
                       title: "Bookmarks", id: "rail.bookmarks") {
                panel = .bookmarks
            }
            .popover(item: popoverBinding(.bookmarks)) { _ in BookmarksPopover(model: model) { panel = nil } }
            if hasPDF {
                railButton("list.bullet.rectangle", tint: Vivid.indigo, isActive: panel == .contents,
                           title: "Contents", id: "rail.contents") {
                    panel = .contents
                }
                .popover(item: popoverBinding(.contents)) { _ in ContentsPopover(model: model) { panel = nil } }
            }
            railButton("timer", tint: Vivid.teal, isActive: CountdownClock.shared.isRunning,
                       title: "Timer", id: "rail.timer") {
                panel = .timer
            }
            .popover(item: popoverBinding(.timer)) { _ in TimerPopover() }
            railButton("magnifyingglass", tint: Vivid.blue, isActive: panel == .search,
                       title: "Search in Notebook", id: "rail.search") {
                panel = .search
            }
            .popover(item: popoverBinding(.search)) { _ in NotebookSearchPopover(model: model) { panel = nil } }
            railButton("book", tint: Vivid.orange, isActive: false, title: "Reading Mode", id: "editor.reading") {
                withAnimation { model.isReadingMode = true }
            }
            Spacer(minLength: 8)
            railButton("gearshape", tint: .gray, isActive: false, title: "Editor Settings", id: "rail.settings", action: onSettings)
        }
        .padding(.vertical, 12)
        .frame(width: 58)
        .background(Theme.surface.opacity(0.92))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.black.opacity(0.06)).frame(width: 0.5)
        }
    }

    private func popoverBinding(_ item: Panel) -> Binding<Panel?> {
        Binding(get: { panel == item ? item : nil }, set: { panel = $0 })
    }

    private func railButton(
        _ symbol: String, tint: Color, isActive: Bool, title: LocalizedStringKey, id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isActive ? Color.white : tint)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isActive ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.10))))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Rulers

struct RulerPopover: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 4) {
                ForEach(DrawingGuide.allCases) { guide in
                    let isChosen = model.guide == guide
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.guide = isChosen ? nil : guide }
                    } label: {
                        Image(systemName: guide.symbol)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(isChosen ? guide.tint : Theme.text.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 14).fill(isChosen ? Color(uiColor: .systemBackground) : .clear))
                            .shadow(color: isChosen ? .black.opacity(0.1) : .clear, radius: 4, y: 2)
                    }
                    .accessibilityLabel(Text(guide.title))
                    .accessibilityIdentifier("guide.choice.\(guide.rawValue)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.secondary.opacity(0.12)))

            VStack(spacing: 6) {
                HStack {
                    Text("Rotation").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(verbatim: "\(Int(model.guideStyle.angle))°").monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: $model.guideStyle.angle, in: -180...180, step: 1)
                    .accessibilityLabel("Rotation")
                HStack {
                    ForEach([-90.0, -45.0, 0.0, 45.0, 90.0], id: \.self) { angle in
                        Button {
                            model.guideStyle.angle = angle
                        } label: {
                            Text(verbatim: "\(Int(angle))°")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        }
                    }
                }
            }
            .settingCard()

            VStack(alignment: .leading, spacing: 8) {
                Text("Color").font(.subheadline.weight(.semibold))
                HueSlider(hue: $model.guideStyle.hue)
                    .frame(height: 34)
            }
            .settingCard()

            Picker("Style", selection: $model.guideStyle.frosted) {
                Text("Clear").tag(false)
                Text("Frosted").tag(true)
            }
            .pickerStyle(.segmented)

            if model.guide != nil {
                Button(role: .destructive) {
                    model.guide = nil
                } label: {
                    Label("Hide Ruler", systemImage: "eye.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Text("Move the ruler with one finger and turn it with two. Draw along an edge: the line snaps onto it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 380)
    }
}

/// A rainbow track to pick a colour by sliding.
struct HueSlider: View {
    @Binding var hue: Double

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(
                        colors: stride(from: 0.0, through: 1.0, by: 0.1).map { Color(hue: $0, saturation: 0.6, brightness: 0.95) },
                        startPoint: .leading, endPoint: .trailing))
                Capsule()
                    .fill(.white)
                    .frame(width: 10, height: geometry.size.height + 6)
                    .shadow(radius: 2)
                    .offset(x: CGFloat(hue) * (width - 10))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                hue = Double(min(max(value.location.x / width, 0), 1))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Color")
        .accessibilityValue(Text(verbatim: "\(Int(hue * 360))°"))
        .accessibilityAdjustableAction { direction in
            hue = direction == .increment ? min(hue + 0.05, 1) : max(hue - 0.05, 0)
        }
    }
}

// MARK: - Bookmarks

struct BookmarksPopover: View {
    @Bindable var model: EditorModel
    let onClose: () -> Void

    var body: some View {
        let bookmarked = model.manifest.pages.enumerated().filter { $0.element.isBookmarked }
        VStack(spacing: 14) {
            if bookmarked.isEmpty {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 54))
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(Vivid.red, Vivid.purple)
                    .padding(.top, 10)
                Text("Add bookmarks to get to important pages quickly.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(bookmarked, id: \.element.id) { item in
                            let index = item.offset
                            Button {
                                model.goToPage(index)
                                onClose()
                            } label: {
                                HStack {
                                    Image(systemName: "bookmark.fill").foregroundStyle(Vivid.purple)
                                    Text("Page \(index + 1)").foregroundStyle(Theme.text)
                                    Spacer()
                                    Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                            }
                            .accessibilityIdentifier("bookmark.row")
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            if let page = model.currentPage {
                Button {
                    model.toggleBookmark(page.id)
                } label: {
                    let title: LocalizedStringKey = page.isBookmarked ? "Remove Bookmark" : "Bookmark This Page"
                    Label(title, systemImage: page.isBookmarked ? "bookmark.slash" : "bookmark.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Vivid.purple)
                .accessibilityIdentifier("bookmark.toggle")
            }
        }
        .padding(18)
        .frame(width: 340)
    }
}

// MARK: - PDF contents

struct ContentsPopover: View {
    let model: EditorModel
    let onClose: () -> Void

    private struct Entry: Identifiable {
        let id = UUID()
        let title: String
        let level: Int
        let pageIndex: Int?
    }

    private var entries: [Entry] {
        var seen = Set<ObjectIdentifier>()
        var result: [Entry] = []
        for page in model.manifest.pages {
            guard let document = model.pdfPage(for: page)?.document else { continue }
            guard seen.insert(ObjectIdentifier(document)).inserted, let root = document.outlineRoot else { continue }
            collect(root, level: 0, into: &result)
        }
        return result
    }

    private func collect(_ outline: PDFOutline, level: Int, into result: inout [Entry]) {
        for index in 0..<outline.numberOfChildren {
            guard let child = outline.child(at: index) else { continue }
            let destination = child.destination?.page
            let pageIndex = destination.flatMap { target in
                model.manifest.pages.firstIndex { model.pdfPage(for: $0) === target }
            }
            result.append(Entry(title: child.label ?? "", level: level, pageIndex: pageIndex))
            if level < 3 { collect(child, level: level + 1, into: &result) }
        }
    }

    var body: some View {
        let list = entries
        VStack(alignment: .leading, spacing: 10) {
            Label("Contents", systemImage: "book.pages.fill")
                .font(.headline)
                .foregroundStyle(Vivid.red)
            if list.isEmpty {
                Text("This PDF has no table of contents.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(list) { entry in
                            Button {
                                if let index = entry.pageIndex { model.goToPage(index) }
                                onClose()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.text.fill")
                                        .foregroundStyle(.white)
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(Vivid.orange))
                                    Text(verbatim: entry.title)
                                        .foregroundStyle(Theme.text)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    if let index = entry.pageIndex {
                                        Text(verbatim: "\(index + 1)").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.leading, CGFloat(entry.level) * 18)
                                .padding(.vertical, 6)
                            }
                            .disabled(entry.pageIndex == nil)
                        }
                    }
                }
                .frame(maxHeight: 460)
            }
        }
        .padding(18)
        .frame(width: 380)
    }
}

// MARK: - Timer

/// A countdown that keeps running while its panel is closed (absolute end date).
@MainActor
@Observable
final class CountdownClock {
    static let shared = CountdownClock()

    var duration: TimeInterval = 5 * 60 + 30
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isActive: Bool { isRunning || isPaused }

    func remaining(at date: Date) -> TimeInterval {
        if let endDate { return max(endDate.timeIntervalSince(date), 0) }
        return pausedRemaining ?? duration
    }

    func start() {
        endDate = Date().addingTimeInterval(pausedRemaining ?? duration)
        pausedRemaining = nil
    }

    func pause() {
        pausedRemaining = remaining(at: Date())
        endDate = nil
    }

    func reset() {
        endDate = nil
        pausedRemaining = nil
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let hours = total / 3600
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, (total % 3600) / 60, total % 60)
            : String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct TimerPopover: View {
    @State private var showsFocus = false
    @State private var hours = 0
    @State private var minutes = 5
    @State private var seconds = 30
    private var clock: CountdownClock { CountdownClock.shared }

    var body: some View {
        VStack(spacing: 14) {
            Picker("Timer", selection: $showsFocus) {
                Image(systemName: "hourglass").tag(false)
                Text("Focus").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.top, 18)

            if showsFocus {
                NavigationStack { FocusTimerView() }
                    .frame(height: 520)
            } else if clock.isActive {
                running
            } else {
                setup
            }
        }
        .frame(width: 380)
    }

    private var setup: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Vivid.blue.opacity(0.10))
                Circle().strokeBorder(Vivid.blue.opacity(0.35), lineWidth: 3)
                HStack(spacing: 0) {
                    wheel($hours, range: 0..<24, unit: "h")
                    wheel($minutes, range: 0..<60, unit: "m")
                    wheel($seconds, range: 0..<60, unit: "s")
                }
                .padding(.horizontal, 30)
            }
            .frame(width: 300, height: 300)
            Button {
                clock.duration = TimeInterval(hours * 3600 + minutes * 60 + seconds)
                if clock.duration > 0 { clock.start() }
            } label: {
                Text("Start")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 220, height: 48)
                    .background(Capsule().fill(Vivid.green.gradient))
            }
            .accessibilityIdentifier("timer.start")
        }
        .padding(.bottom, 18)
    }

    private func wheel(_ value: Binding<Int>, range: Range<Int>, unit: String) -> some View {
        Picker(unit, selection: value) {
            ForEach(range, id: \.self) { number in
                Text(verbatim: "\(number) \(unit)").tag(number)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = clock.remaining(at: context.date)
            VStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.gray.opacity(0.18), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: CGFloat(remaining / max(clock.duration, 1)))
                        .stroke(remaining > 0 ? Vivid.blue : Vivid.red, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 4) {
                        Text(verbatim: CountdownClock.clock(remaining))
                            .font(.system(size: 52, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .accessibilityIdentifier("timer.remaining")
                        if remaining <= 0 {
                            Text("Time's up").font(.headline).foregroundStyle(Vivid.red)
                        }
                    }
                }
                .frame(width: 260, height: 260)
                HStack(spacing: 14) {
                    if clock.isRunning {
                        Button("Pause") { clock.pause() }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("timer.pause")
                    } else {
                        Button("Resume") { clock.start() }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("Reset", role: .destructive) { clock.reset() }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
            .padding(.bottom, 18)
        }
    }
}

/// A small running countdown over the page while the timer panel is closed.
struct CountdownPill: View {
    var body: some View {
        let clock = CountdownClock.shared
        if clock.isActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = clock.remaining(at: context.date)
                Label {
                    Text(verbatim: CountdownClock.clock(remaining)).monospacedDigit()
                } icon: {
                    Image(systemName: remaining > 0 ? "timer" : "bell.fill")
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(remaining > 0 ? Vivid.teal.gradient : Vivid.red.gradient))
                .shadow(color: .black.opacity(0.15), radius: 5, y: 2)
                .accessibilityIdentifier("timer.pill")
            }
        }
    }
}

// MARK: - Search in this notebook

struct NotebookSearchPopover: View {
    let model: EditorModel
    let onClose: () -> Void

    private struct Hit: Identifiable {
        let id = UUID()
        let pageIndex: Int
        let pageID: UUID
        let snippet: String
        let isPDF: Bool
    }

    @State private var query = ""
    @State private var searchesHandwriting = false
    @State private var hits: [Hit] = []
    @State private var isSearching = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search in this notebook", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(runSearch)
                    .accessibilityIdentifier("docsearch.field")
                if !query.isEmpty {
                    Button { query = ""; hits = [] } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Vivid.yellow.opacity(0.18)))

            Picker("Search in", selection: $searchesHandwriting) {
                Text(verbatim: "PDF").tag(false)
                Text("Handwriting").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: searchesHandwriting) { _, _ in runSearch() }

            if isSearching {
                let progressTitle: LocalizedStringKey = searchesHandwriting ? "Reading your handwriting…" : "Searching…"
                ProgressView(progressTitle)
                    .padding(.vertical, 30)
            } else if hits.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 54))
                        .foregroundStyle(Vivid.orange, Vivid.blue)
                    let message: LocalizedStringKey = query.isEmpty ? "Search the text of PDFs or your handwritten notes here." : "Nothing found."
                    Text(message)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(hits) { hit in
                            Button {
                                model.goToPage(hit.pageIndex)
                                if hit.isPDF { model.canvas?.highlight(query, onPage: hit.pageID) }
                                onClose()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Page \(hit.pageIndex + 1)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Vivid.blue)
                                    Text(verbatim: hit.snippet)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                            }
                            .accessibilityIdentifier("docsearch.hit")
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
        .padding(18)
        .frame(width: 400)
    }

    private func runSearch() {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { hits = []; return }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        func snippet(_ text: String) -> String? {
            guard let range = text.range(of: needle, options: options) else { return nil }
            let start = text.index(range.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
            return text[start..<end].replacingOccurrences(of: "\n", with: " ")
        }
        let pages = Array(model.manifest.pages.enumerated())
        if !searchesHandwriting {
            hits = pages.compactMap { index, page in
                guard let text = model.pdfPage(for: page)?.string, let found = snippet(text) else { return nil }
                return Hit(pageIndex: index, pageID: page.id, snippet: found, isPDF: true)
            }
            return
        }
        isSearching = true
        Task {
            var found: [Hit] = []
            for (index, page) in pages {
                let typed = model.objects(for: page.id).objects.compactMap(\.text).joined(separator: " ")
                var text = typed
                if let ink = await model.recognizedHandwriting(on: page) { text += " " + ink }
                if let match = snippet(text) {
                    found.append(Hit(pageIndex: index, pageID: page.id, snippet: match, isPDF: false))
                }
            }
            hits = found
            isSearching = false
        }
    }
}
