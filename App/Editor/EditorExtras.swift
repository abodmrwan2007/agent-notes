import SwiftUI
import UIKit

/// Saved pens on the trailing edge of the page: one tap brings a pen back.
struct FavoritePensRail: View {
    @Bindable var model: EditorModel
    private var favorites: FavoritePens { FavoritePens.shared }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(favorites.presets.enumerated()), id: \.element.id) { index, preset in
                let ink = Color(uiColor: preset.color)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { model.tool.apply(preset) }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Circle()
                            .fill(ink.gradient)
                            .frame(width: 46, height: 46)
                            .overlay(
                                PenShapeView(style: preset.style, ink: .white)
                                    .frame(width: preset.style.glyphWidth * 0.55, height: 26)
                                    .rotationEffect(.degrees(-135)))
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .shadow(color: ink.opacity(0.45), radius: 6, y: 3)
                        Text(verbatim: "\(index + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(ink)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(.white))
                    }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(Text(preset.style.title))
                .accessibilityIdentifier("favorite.pen")
                .contextMenu {
                    Button(role: .destructive) {
                        favorites.remove(preset)
                    } label: {
                        Label("Remove from Favorites", systemImage: "star.slash")
                    }
                }
            }
        }
        .padding(.trailing, 12)
        .padding(.top, 14)
    }
}

/// Reorder, show or hide the tools in the tool bar.
struct ToolbarCustomizer: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ToolbarItemKind.storageKey) private var stored = ""
    @State private var visible: [ToolbarItemKind] = []

    private var hidden: [ToolbarItemKind] {
        ToolbarItemKind.allCases.filter { !visible.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(visible) { item in
                        row(item, isVisible: true)
                    }
                    .onMove { offsets, destination in
                        visible.move(fromOffsets: offsets, toOffset: destination)
                        save()
                    }
                } header: {
                    Text("In the toolbar")
                } footer: {
                    Text("Drag to reorder. The order is kept for every notebook.")
                }
                if !hidden.isEmpty {
                    Section("Hidden tools") {
                        ForEach(hidden) { item in
                            row(item, isVisible: false)
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Customize Toolbar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        visible = ToolbarItemKind.defaultOrder
                        save()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("customize.done")
                }
            }
        }
        .onAppear { visible = ToolbarItemKind.visible(from: stored) }
    }

    private func row(_ item: ToolbarItemKind, isVisible: Bool) -> some View {
        HStack(spacing: 14) {
            Button {
                withAnimation {
                    if isVisible {
                        if visible.count > 1 { visible.removeAll { $0 == item } }
                    } else {
                        visible.append(item)
                    }
                    save()
                }
            } label: {
                Image(systemName: isVisible ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(isVisible ? Vivid.red : Vivid.green)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isVisible ? Text("Hide") : Text("Show"))
            .accessibilityIdentifier("customize.\(item.rawValue)")
            Image(systemName: item.symbol)
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(item.tint)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline)
                Text(item.subtitle).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func save() {
        stored = ToolbarItemKind.store(visible)
    }
}

/// Settings that matter while writing, reachable from the editor.
struct EditorSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var allowsFingerDrawing: Bool
    @AppStorage(SettingsKey.smoothingStrength) private var stabilizer = 0.0
    @AppStorage(SettingsKey.snapShapesOnHold) private var snapShapes = true
    @AppStorage(SettingsKey.scribbleToErase) private var scribbleToErase = true
    @AppStorage(WritingSound.settingKey) private var writingSound = false
    @AppStorage(EditorPrefs.eraserSwitchesBack) private var eraserSwitchesBack = false
    @State private var isCustomizing = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Writing") {
                    Toggle(isOn: $allowsFingerDrawing) {
                        Label { Text("Draw with finger") } icon: { IconBadge(symbol: "hand.point.up.left.fill", color: Vivid.orange) }
                    }
                    VStack(alignment: .leading) {
                        Label { Text("Stabilizer") } icon: { IconBadge(symbol: "scribble.variable", color: Vivid.teal) }
                        Slider(value: $stabilizer, in: 0...1) {
                            Text("Stabilizer")
                        } minimumValueLabel: {
                            Text("Off")
                        } maximumValueLabel: {
                            Text("Strong")
                        }
                    }
                    Toggle(isOn: $snapShapes) {
                        Label { Text("Hold to draw shapes") } icon: { IconBadge(symbol: "square.on.circle", color: Vivid.green) }
                    }
                    Toggle(isOn: $writingSound) {
                        Label { Text("Writing sound") } icon: { IconBadge(symbol: "speaker.wave.2.fill", color: Vivid.pink) }
                    }
                }
                Section("Eraser") {
                    Toggle(isOn: $scribbleToErase) {
                        Label { Text("Scribble to erase") } icon: { IconBadge(symbol: "eraser.fill", color: Vivid.red) }
                    }
                    Toggle(isOn: $eraserSwitchesBack) {
                        Label { Text("Switch back automatically") } icon: { IconBadge(symbol: "arrow.uturn.backward", color: Vivid.purple) }
                    }
                }
                Section {
                    Button {
                        isCustomizing = true
                    } label: {
                        Label { Text("Customize Toolbar") } icon: { IconBadge(symbol: "slider.horizontal.3", color: Vivid.blue) }
                    }
                }
            }
            .navigationTitle("Editor Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $isCustomizing) { ToolbarCustomizer() }
        }
    }
}

/// Floating bar over the page for the tool in use: text actions, object actions or a short hint.
struct ContextBar: View {
    let model: EditorModel
    @AppStorage(EditorPrefs.translateMode) private var translateMode = "rect"

    var body: some View {
        if let content {
            content
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .floatingPanel(cornerRadius: 22)
                .padding(.top, 10)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var content: AnyView? {
        switch model.tool.kind {
        case .text:
            return AnyView(TextSelectionOptions(model: model))
        case .objects:
            return AnyView(HStack(spacing: 14) {
                Button {
                    model.insertObject(kind: .text)
                } label: {
                    Label("Add Text Box", systemImage: "textformat")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Vivid.blue.gradient))
                }
                .accessibilityIdentifier("objects.addText")
                ObjectOptions(model: model)
            })
        case .lasso:
            return AnyView(hint("Circle strokes to select them, then drag to move.", symbol: "lasso", tint: Vivid.purple))
        case .lookup:
            let text: LocalizedStringKey = translateMode == "rect" ? "Drag across text to translate it. Tap the tool again for languages." : "Draw around text to translate it. Tap the tool again for languages."
            return AnyView(hint(text, symbol: "translate", tint: Vivid.teal))
        case .shapes:
            return AnyView(hint("Draw a line, circle, oval, rectangle or triangle: it becomes perfect.",
                                symbol: "square.on.circle", tint: Vivid.green))
        case .laser:
            return AnyView(hint("Laser lines fade away by themselves. Nothing is saved.", symbol: "wand.and.rays", tint: Vivid.red))
        default:
            if model.guide != nil {
                return AnyView(hint(
                    "Move the ruler with one finger, turn it with two. Draw along an edge.",
                    symbol: model.guide?.symbol ?? "ruler", tint: model.guide?.tint ?? Vivid.green))
            }
            return nil
        }
    }

    private func hint(_ text: LocalizedStringKey, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, color: tint, size: 26)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.text)
        }
    }
}
