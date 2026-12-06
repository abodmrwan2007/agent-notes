import PencilKit
import PhotosUI
import SwiftUI
import UIKit

/// Keys for editor preferences kept between launches.
enum EditorPrefs {
    static let eraserSwitchesBack = "eraser.switchBack"
    static let translateFrom = "translate.from"
    static let translateTo = "translate.to"
    static let translateSpeak = "translate.speak"
    static let translateSeconds = "translate.seconds"
    static let translateMode = "translate.mode"
    static let railHidden = "editor.railHidden"
}

/// Languages offered by the Translate tool. Names come from the system, in the interface language.
struct TranslationLanguage: Identifiable, Hashable {
    let code: String
    let flag: String

    var id: String { code }

    var name: String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    private static let codes: [(String, String)] = [
        ("en", "🇺🇸"), ("ar", "🇸🇦"), ("fr", "🇫🇷"), ("de", "🇩🇪"), ("es", "🇪🇸"), ("it", "🇮🇹"),
        ("pt", "🇧🇷"), ("tr", "🇹🇷"), ("ru", "🇷🇺"), ("zh-Hans", "🇨🇳"), ("ja", "🇯🇵"), ("ko", "🇰🇷"),
        ("hi", "🇮🇳"), ("id", "🇮🇩"), ("nl", "🇳🇱"), ("pl", "🇵🇱"), ("uk", "🇺🇦"), ("vi", "🇻🇳"), ("th", "🇹🇭")
    ]

    static let all: [TranslationLanguage] = codes.map { TranslationLanguage(code: $0.0, flag: $0.1) }

    static func named(_ code: String) -> TranslationLanguage? {
        all.first { $0.code == code }
    }
}

// MARK: - Tool bar

/// The tools in the middle of the editor's top bar, in the order chosen in Customize Toolbar.
/// Tap a tool to pick it; tap it again for its options.
struct ToolbarTools: View {
    @Bindable var model: EditorModel
    @Binding var allowsFingerDrawing: Bool
    let onImage: () -> Void
    let onCustomize: () -> Void

    @AppStorage(ToolbarItemKind.storageKey) private var stored = ""
    @State private var popover: ToolbarItemKind?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ToolbarItemKind.visible(from: stored)) { item in
                button(item)
            }
            Button(action: onCustomize) {
                ToolbarIcon(symbol: "gearshape", tint: Color.gray, isSelected: false)
            }
            .accessibilityLabel("Customize Toolbar")
            .accessibilityIdentifier("toolbar.customize")
        }
    }

    private func isSelected(_ item: ToolbarItemKind) -> Bool {
        switch item {
        case .handToggle: return allowsFingerDrawing
        case .record: return model.audio.isRecording
        case .stickers, .image: return popover == item
        default: return item.tool == model.tool.kind
        }
    }

    private func button(_ item: ToolbarItemKind) -> some View {
        let selected = isSelected(item)
        return Button {
            tap(item)
        } label: {
            switch item {
            case .pen:
                PenToolIcon(style: model.tool.penStyle, ink: Color(uiColor: model.tool.penColor), isSelected: selected)
            case .highlighter:
                PenToolIcon(style: model.tool.highlighterStyle, ink: Color(uiColor: model.tool.highlighterColor), isSelected: selected)
            default:
                ToolbarIcon(symbol: item.symbol, tint: item.tint, isSelected: selected)
            }
        }
        .accessibilityLabel(Text(item.title))
        .accessibilityIdentifier("tool.\(item.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .popover(isPresented: Binding(get: { popover == item }, set: { if !$0 { popover = nil } })) {
            popoverContent(item)
        }
    }

    private func tap(_ item: ToolbarItemKind) {
        switch item {
        case .stickers:
            popover = .stickers
        case .image:
            onImage()
        case .handToggle:
            allowsFingerDrawing.toggle()
        case .record:
            if model.audio.isRecording { model.stopRecording() } else { model.startRecording() }
        default:
            guard let tool = item.tool else { return }
            if model.tool.kind == tool {
                switch tool {
                case .pen, .highlighter, .shapes, .eraser, .lookup:
                    popover = item
                case .objects:
                    model.insertObject(kind: .text)
                default:
                    break
                }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { model.selectTool(tool) }
            }
        }
    }

    @ViewBuilder
    private func popoverContent(_ item: ToolbarItemKind) -> some View {
        switch item {
        case .pen, .highlighter, .shapes:
            PenPopover(model: model) { popover = nil }
        case .eraser:
            EraserPopover(model: model)
        case .lookup:
            TranslatePopover()
        case .stickers:
            ScrollView {
                StickerGrid(onPick: { data, size in
                    model.insertSticker(pngData: data, size: size)
                    popover = nil
                }, minimumCell: 72)
                .padding(14)
            }
            .frame(width: 440, height: 540)
            .accessibilityIdentifier("stickers.scroll")
        default:
            EmptyView()
        }
    }
}

/// A line icon in the tool bar; coloured, and on a soft tile when chosen.
struct ToolbarIcon: View {
    let symbol: String
    let tint: Color
    let isSelected: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isSelected ? tint : tint.opacity(0.7))
            .frame(width: 40, height: 40)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.16) : Color.clear))
            .scaleEffect(isSelected ? 1.06 : 1)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

/// A pen drawn at an angle in its own ink, the way it sits in the tool bar.
struct PenToolIcon: View {
    let style: PenStyle
    let ink: Color
    let isSelected: Bool

    var body: some View {
        PenShapeView(style: style, ink: ink)
            .frame(width: style.glyphWidth * 0.8, height: 36)
            .rotationEffect(.degrees(-135))
            .frame(width: 40, height: 40)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? ink.opacity(0.16) : Color.clear))
            .scaleEffect(isSelected ? 1.08 : 1)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

// MARK: - Pen options

/// Pen options: Basic (pen types, colours, thickness, opacity, favourite) and Advanced
/// (stabilizer, shape snapping, writing sound, scribble to erase).
struct PenPopover: View {
    @Bindable var model: EditorModel
    let onDone: () -> Void

    @State private var showsAdvanced = false
    @AppStorage(SettingsKey.smoothingStrength) private var stabilizer = 0.0
    @AppStorage(SettingsKey.snapShapesOnHold) private var snapShapes = true
    @AppStorage(SettingsKey.scribbleToErase) private var scribbleToErase = true
    @AppStorage(WritingSound.settingKey) private var writingSound = false

    private var styles: [PenStyle] {
        PenStyle.styles(for: model.tool.kind == .highlighter ? .highlighter : .pen)
    }

    private var ink: Color { Color(uiColor: model.tool.color) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // Quick switch between pen, highlighter and eraser without leaving the panel.
                quickSwitch(.pen) {
                    PenToolIcon(style: model.tool.penStyle, ink: Color(uiColor: model.tool.penColor),
                                isSelected: model.tool.kind == .pen)
                }
                quickSwitch(.highlighter) {
                    PenToolIcon(style: model.tool.highlighterStyle, ink: Color(uiColor: model.tool.highlighterColor),
                                isSelected: model.tool.kind == .highlighter)
                }
                quickSwitch(.eraser) {
                    ToolbarIcon(symbol: "eraser", tint: Vivid.pink, isSelected: model.tool.kind == .eraser)
                }
                Text(model.tool.kind.title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.leading, 4)
                Spacer()
                if model.tool.kind != .eraser {
                    Button {
                        if let preset = model.tool.makePreset() { FavoritePens.shared.add(preset) }
                    } label: {
                        Image(systemName: "star.fill")
                            .font(.headline)
                            .foregroundStyle(Vivid.orange)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(.white))
                    }
                    .accessibilityLabel("Add to Favorites")
                    .accessibilityIdentifier("pen.favorite")
                }
                Button(action: onDone) {
                    Text("Done")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(.white))
                }
                .accessibilityIdentifier("pen.done")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(LinearGradient(colors: [headerColor.opacity(0.95), headerColor.opacity(0.7)], startPoint: .leading, endPoint: .trailing))

            if model.tool.kind == .eraser {
                EraserPopover(model: model)
            } else {
                // The pen exactly as it will write: same engine, colour, thickness and opacity.
                if let style = model.tool.style {
                    BrushPreview(style: style, color: model.tool.color, width: model.tool.width,
                                 opacity: model.tool.opacity, size: CGSize(width: 540, height: 86))
                        .frame(height: 86)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.black.opacity(0.08)))
                        .padding(.horizontal, 18)
                        .padding(.top, 12)
                        .accessibilityElement()
                        .accessibilityLabel(Text(style.title))
                        .accessibilityIdentifier("pen.preview")
                }
                Picker("Options", selection: $showsAdvanced) {
                    Text("Basic").tag(false)
                    Text("Advanced").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)

                ScrollView {
                    if showsAdvanced { advanced } else { basic }
                }
            }
        }
        .frame(width: 580, height: model.tool.kind == .eraser ? 480 : 820)
    }

    private var headerColor: Color {
        model.tool.kind == .eraser ? Vivid.pink : ink
    }

    private func quickSwitch<Icon: View>(_ kind: InkToolKind, @ViewBuilder icon: () -> Icon) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.selectTool(kind) }
        } label: {
            icon()
                .background(Circle().fill(.white.opacity(model.tool.kind == kind ? 0.95 : 0.35)))
        }
        .accessibilityLabel(Text(kind.title))
        .accessibilityIdentifier("pen.switch.\(kind.rawValue)")
        .accessibilityAddTraits(model.tool.kind == kind ? .isSelected : [])
    }

    private var basic: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(96), spacing: 10), GridItem(.fixed(96), spacing: 10)], spacing: 10) {
                    ForEach(styles) { style in
                        PenCard(style: style, color: model.tool.color, width: model.tool.width(of: style),
                                opacity: model.tool.opacity(of: style), isChosen: model.tool.style == style) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { model.tool.setStyle(style) }
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            .frame(height: 202)

            ColorGrid(selection: Binding(get: { model.tool.color }, set: { model.tool.color = $0 }))
                .padding(.horizontal, 18)

            VStack(spacing: 14) {
                if let range = model.tool.widthRange {
                    LabeledSlider(title: "Thickness", value: Binding(get: { model.tool.width }, set: { model.tool.width = $0 }),
                                  range: range, tint: ink, minSymbol: "circle.fill", maxSymbol: "circle.fill")
                }
                LabeledSlider(title: "Opacity", value: Binding(get: { model.tool.opacity }, set: { model.tool.opacity = $0 }),
                              range: 0.1...1, tint: ink, minSymbol: "drop", maxSymbol: "drop.fill")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
            .padding(.horizontal, 18)

            Spacer(minLength: 16)
        }
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Stabilizer", systemImage: "scribble.variable")
                    .font(.headline)
                Slider(value: $stabilizer, in: 0...1) {
                    Text("Stabilizer")
                } minimumValueLabel: {
                    Text("Off")
                } maximumValueLabel: {
                    Text("Strong")
                }
                .tint(ink)
                Text("Smooths shaky lines for neater handwriting. It is applied when you lift the pen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .settingCard()
            VStack(alignment: .leading, spacing: 12) {
                WritingAssistSettings()
            }
            .settingCard()
            Toggle(isOn: $writingSound) {
                SettingLabel(title: "Writing sound", detail: "A soft pen-on-paper sound while you write.")
            }
            .settingCard()
            Toggle(isOn: $scribbleToErase) {
                SettingLabel(title: "Scribble to erase", detail: "Scribble over writing to erase it, without picking the eraser.")
            }
            .settingCard()
        }
        .tint(ink)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }
}

/// One pen in the pen picker: a sample stroke and its name.
struct PenCard: View {
    let style: PenStyle
    let color: UIColor
    let width: CGFloat
    let opacity: CGFloat
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                BrushPreview(style: style, color: color, width: min(width, 14), opacity: opacity,
                             size: CGSize(width: 92, height: 50))
                    .frame(height: 50)
                Text(style.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isChosen ? Color.white : Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(isChosen ? AnyShapeStyle(Vivid.blue.gradient) : AnyShapeStyle(Vivid.blue.opacity(0.10)))
            }
            .frame(width: 92, height: 96)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isChosen ? Vivid.blue : Color.black.opacity(0.08), lineWidth: isChosen ? 2.5 : 1))
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(style.title))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A wave drawn by the real ink engine (the same code that draws on the page), so neon glows,
/// glitter sparkles and the opacity and thickness are what the pen will really leave.
struct BrushPreview: View {
    let style: PenStyle
    let color: UIColor
    let width: CGFloat
    let opacity: CGFloat
    let size: CGSize

    var body: some View {
        Image(uiImage: Self.image(style: style, color: color, width: width, opacity: opacity, size: size))
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }

    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor static func image(style: PenStyle, color: UIColor, width: CGFloat, opacity: CGFloat, size: CGSize) -> UIImage {
        let key = "\(style.rawValue)|\(color.hexString)|\(Int(width * 10))|\(Int(opacity * 100))|\(Int(size.width))x\(Int(size.height))"
        if let cached = cache[key] { return cached }
        let margin = max(width * 2.6, 10)
        let count = 48
        let samples = (0..<count).map { index -> LiveSample in
            let t = CGFloat(index) / CGFloat(count - 1)
            let x = margin + (size.width - 2 * margin) * t
            let y = size.height / 2 + sin(t * .pi * 2) * (size.height / 2 - margin) * 0.8
            return LiveSample(location: CGPoint(x: x, y: y), time: Double(index) * 0.012,
                              force: 0.35 + 0.4 * sin(t * .pi), azimuth: 0, altitude: .pi / 3)
        }
        let spec = BrushSpec(
            style: style, inkType: style.inkType, color: color.withAlphaComponent(style == .tape ? CoverTape.coveredAlpha : opacity),
            width: width, effect: style.effect, seed: 7, creationDate: Date(timeIntervalSinceReferenceDate: 0))
        let drawing = PKDrawing(strokes: LiveInkBuilder.strokes(spec, samples))
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: CGRect(origin: .zero, size: size), scale: 2)
        }
        if cache.count > 200 { cache.removeAll() }
        cache[key] = image
        return image
    }
}

/// A wave drawn the way the pen draws.
struct PenStrokeSample: View {
    let style: PenStyle
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            path.move(to: CGPoint(x: 12, y: midY))
            for step in 1...30 {
                let x = 12 + (size.width - 24) * CGFloat(step) / 30
                let y = midY + sin(CGFloat(step) / 30 * .pi * 2) * size.height * 0.22
                path.addLine(to: CGPoint(x: x, y: y))
            }
            let width = min(style.defaultWidth, 12)
            let round = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            switch style {
            case .dashed:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [7, 5]))
            case .dotted:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 7]))
            case .rainbow:
                context.stroke(path, with: .linearGradient(
                    Gradient(colors: [.red, .orange, .yellow, .green, .blue, .purple]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), style: round)
            case .gradient:
                context.stroke(path, with: .linearGradient(
                    Gradient(colors: [color, Vivid.purple, Vivid.pink]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), style: round)
            case .neon:
                context.stroke(path, with: .color(color.opacity(0.3)), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                context.stroke(path, with: .color(color.opacity(0.6)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            case .doubleLine:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            case .glitter:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                for index in 0..<16 {
                    let x = 14 + (size.width - 28) * CGFloat(index) / 15
                    let y = midY + sin(CGFloat(index) / 15 * .pi * 2) * size.height * 0.22 + CGFloat((index * 7) % 9) - 4
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.5, height: 2.5)), with: .color(index % 2 == 0 ? color : Vivid.yellow))
                }
            case .marker, .wideMarker, .straightMarker, .softMarker:
                let opacity = style == .softMarker ? 0.3 : 0.5
                var line = path
                if style == .straightMarker {
                    line = Path()
                    line.move(to: CGPoint(x: 12, y: midY))
                    line.addLine(to: CGPoint(x: size.width - 12, y: midY))
                }
                context.stroke(line, with: .color(color.opacity(opacity)),
                               style: StrokeStyle(lineWidth: style == .wideMarker ? 18 : 12, lineCap: .butt, lineJoin: .round))
            case .pencil, .sketchPencil:
                context.stroke(path, with: .color(color.opacity(style == .sketchPencil ? 0.55 : 0.8)),
                               style: StrokeStyle(lineWidth: style == .sketchPencil ? 6 : 2.5, lineCap: .round, dash: [1.5, 0.8]))
            case .crayon:
                context.stroke(path, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [2, 1]))
            case .watercolor:
                context.stroke(path, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                context.stroke(path, with: .color(color.opacity(0.25)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            case .tape:
                context.stroke(path, with: .color(color.opacity(0.75)), style: StrokeStyle(lineWidth: 16, lineCap: .butt))
            case .calligraphy, .brushPen:
                for offset in stride(from: -2.5, through: 2.5, by: 0.5) {
                    context.stroke(path.offsetBy(dx: offset * 0.6, dy: offset), with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            case .fineliner:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            default:
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(width * 0.8, 2.5), lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The big colour grid, with a custom colour at the end.
struct ColorGrid: View {
    @Binding var selection: UIColor
    @AppStorage("colorTheme") private var themeName = ColorTheme.neon.rawValue

    private var theme: ColorTheme { ColorTheme(rawValue: themeName) ?? .neon }

    var body: some View {
        VStack(spacing: 8) {
            // Colour themes: pick a set, then one of its colours.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ColorTheme.allCases) { choice in
                        let chosen = choice == theme
                        Button {
                            themeName = choice.rawValue
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(LinearGradient(colors: choice.colors.prefix(5).map { Color(uiColor: $0) },
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 14, height: 14)
                                Text(choice.title).font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(chosen ? Vivid.purple.opacity(0.18) : Color(white: 0.5).opacity(0.10)))
                            .overlay(Capsule().strokeBorder(chosen ? Vivid.purple : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("color.theme.\(choice.rawValue)")
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach(Array(theme.colors.enumerated()), id: \.offset) { index, color in
                    let isChosen = color.isClose(to: selection)
                    Button {
                        selection = color
                    } label: {
                        Circle()
                            .fill(Color(uiColor: color))
                            .shadow(color: theme == .neon ? Color(uiColor: color).opacity(0.8) : .clear, radius: 4)
                            .overlay(Circle().strokeBorder(Color.white.opacity(isChosen ? 1 : 0), lineWidth: 2.5))
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                            .frame(width: 30, height: 30)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Color")
                    .accessibilityIdentifier("color.swatch.\(index)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme == .neon || theme == .galaxy
                                                                 ? Color(white: 0.12) : Color(white: 0.5).opacity(0.10)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 14), spacing: 6) {
                ForEach(Array(ToolState.paletteGrid.enumerated()), id: \.offset) { _, color in
                    let isChosen = color.isClose(to: selection)
                    Button {
                        selection = color
                    } label: {
                        Circle()
                            .fill(Color(uiColor: color))
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.10), lineWidth: 0.5))
                            .overlay {
                                if isChosen {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(color.isLight ? Color.black : Color.white)
                                }
                            }
                            .frame(width: 26, height: 26)
                    }
                    .accessibilityLabel("Color")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.5).opacity(0.10)))
            ColorPicker("Custom color", selection: Binding(get: { Color(uiColor: selection) }, set: { selection = UIColor($0) }),
                        supportsOpacity: false)
                .font(.subheadline.weight(.semibold))
        }
    }
}

struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let tint: Color
    let minSymbol: String
    let maxSymbol: String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Vivid.blue)
                .frame(width: 84, alignment: .leading)
            Image(systemName: minSymbol)
                .font(.system(size: 6))
                .foregroundStyle(tint)
            Slider(value: $value, in: range)
                .tint(Vivid.blue)
                .accessibilityLabel(Text(title))
            Image(systemName: maxSymbol)
                .font(.system(size: 16))
                .foregroundStyle(tint)
        }
    }
}

struct SettingLabel: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension View {
    func settingCard() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
    }
}

extension UIColor {
    func isClose(to other: UIColor) -> Bool {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return abs(r1 - r2) + abs(g1 - g2) + abs(b1 - b2) < 0.03
    }

    var isLight: Bool {
        var white: CGFloat = 0, alpha: CGFloat = 0
        getWhite(&white, alpha: &alpha)
        return white > 0.7
    }
}

// MARK: - Eraser

struct EraserPopover: View {
    @Bindable var model: EditorModel
    @AppStorage(EditorPrefs.eraserSwitchesBack) private var switchesBack = false
    @AppStorage(SettingsKey.scribbleToErase) private var scribbleToErase = true

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                modeCard(.stroke, title: "Whole stroke")
                modeCard(.pixel, title: "Partial")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Size").font(.headline)
                    Spacer()
                    Text(verbatim: "\(Int(model.tool.eraserWidth))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                HStack {
                    Circle().stroke(Color.secondary).frame(width: 6, height: 6)
                    Slider(value: $model.tool.eraserWidth, in: 4...60)
                        .accessibilityLabel("Size")
                    Circle().stroke(Color.secondary).frame(width: 22, height: 22)
                }
            }
            .settingCard()
            Toggle(isOn: $switchesBack) {
                SettingLabel(title: "Switch back automatically", detail: "When you lift the eraser, the pen or highlighter you used before comes back.")
            }
            .settingCard()
            Toggle(isOn: $scribbleToErase) {
                SettingLabel(title: "Scribble to erase", detail: "Scribble over writing to erase it, without picking the eraser.")
            }
            .settingCard()
        }
        .tint(Vivid.blue)
        .padding(18)
        .frame(width: 400)
    }

    private func modeCard(_ mode: EraserMode, title: LocalizedStringKey) -> some View {
        let isChosen = model.tool.eraserMode == mode
        return Button {
            model.tool.eraserMode = mode
        } label: {
            VStack(spacing: 10) {
                Canvas { context, size in
                    var path = Path()
                    path.move(to: CGPoint(x: 8, y: size.height * 0.6))
                    path.addQuadCurve(to: CGPoint(x: size.width - 8, y: size.height * 0.45),
                                      control: CGPoint(x: size.width / 2, y: size.height * 1.1))
                    let color = mode == .stroke ? Vivid.blue : Color.gray
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    context.fill(Path(ellipseIn: CGRect(x: size.width * 0.42, y: size.height * 0.25, width: 22, height: 22)),
                                 with: .color(Vivid.pink.opacity(0.35)))
                }
                .frame(height: 50)
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isChosen ? Vivid.blue : .clear, lineWidth: 2.5))
            .overlay(alignment: .topTrailing) {
                if isChosen {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Vivid.blue).padding(8)
                }
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

// MARK: - Translate

struct TranslatePopover: View {
    @AppStorage(EditorPrefs.translateMode) private var mode = "rect"
    @AppStorage(EditorPrefs.translateFrom) private var from = ""
    @AppStorage(EditorPrefs.translateTo) private var to = "ar"
    @AppStorage(EditorPrefs.translateSpeak) private var speak = "off"
    @AppStorage(EditorPrefs.translateSeconds) private var seconds = 7.0

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                modeCard("rect", title: "Rectangle", detail: "Drag across the text")
                modeCard("free", title: "Freehand", detail: "Draw around the text")
            }
            HStack(alignment: .center, spacing: 8) {
                languagePicker(title: "From", selection: $from, allowsDetect: true)
                Button {
                    guard !from.isEmpty else { return }
                    let old = from
                    from = to
                    to = old
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Vivid.blue.opacity(0.12)))
                }
                .accessibilityLabel("Swap languages")
                .disabled(from.isEmpty)
                languagePicker(title: "To", selection: $to, allowsDetect: false)
            }
            .settingCard()
            VStack(alignment: .leading, spacing: 8) {
                Text("Read aloud").font(.headline)
                Picker("Read aloud", selection: $speak) {
                    Image(systemName: "speaker.slash").tag("off")
                    Text("Original").tag("source")
                    Text("Translation").tag("target")
                }
                .pickerStyle(.segmented)
            }
            .settingCard()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Result on screen").font(.headline)
                    Spacer()
                    if seconds >= 16 {
                        Text("Until closed").foregroundStyle(.secondary)
                    } else {
                        let count = Int(seconds)
                        Text("\(count) seconds").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Image(systemName: "timer")
                    Slider(value: $seconds, in: 3...16, step: 1)
                        .accessibilityLabel("Result on screen")
                    Image(systemName: "infinity")
                }
                .foregroundStyle(.secondary)
            }
            .settingCard()
            Text("Translation runs on this iPad with Apple's translation. The first time, iPadOS may ask to download the languages.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .tint(Vivid.blue)
        .padding(18)
        .frame(width: 440)
    }

    private func languagePicker(title: LocalizedStringKey, selection: Binding<String>, allowsDetect: Bool) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Menu {
                if allowsDetect {
                    Button {
                        selection.wrappedValue = ""
                    } label: {
                        Text("Detect Language")
                    }
                }
                ForEach(TranslationLanguage.all) { language in
                    Button {
                        selection.wrappedValue = language.code
                    } label: {
                        Text(verbatim: language.flag + "  " + language.name)
                    }
                }
            } label: {
                VStack(spacing: 4) {
                    if let language = TranslationLanguage.named(selection.wrappedValue) {
                        Text(verbatim: language.flag).font(.largeTitle)
                        Text(verbatim: language.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    } else {
                        Image(systemName: "sparkle.magnifyingglass").font(.largeTitle)
                        Text("Detect Language").font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                }
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func modeCard(_ value: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        let isChosen = mode == value
        return Button {
            mode = value
        } label: {
            VStack(spacing: 8) {
                Group {
                    if value == "rect" {
                        RoundedRectangle(cornerRadius: 4).strokeBorder(Vivid.teal, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                            .frame(width: 70, height: 40)
                    } else {
                        Ellipse().strokeBorder(Vivid.teal, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                            .frame(width: 80, height: 40)
                    }
                }
                .frame(height: 44)
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isChosen ? Vivid.blue : .clear, lineWidth: 2.5))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(title))
    }
}

// MARK: - Pen drawings

extension PenStyle {
    /// Width of the pen drawing in the toolbar and pen picker.
    var glyphWidth: CGFloat {
        switch self {
        case .marker, .straightMarker, .wideMarker, .softMarker, .tape: return 20
        case .crayon, .calligraphy, .markerPen: return 18
        case .fineliner, .pencil, .sketchPencil: return 13
        default: return 15
        }
    }
}

/// A pen seen from the side, tip up, drawn for each pen type.
struct PenShapeView: View {
    let style: PenStyle
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let tipHeight = h * 0.30
            let barrel = CGRect(x: 0.5, y: tipHeight, width: w - 1, height: h - tipHeight)
            let bodyPath = Path(roundedRect: barrel, cornerRadius: 3)

            switch style {
            case .pencil, .sketchPencil:
                context.fill(bodyPath, with: .color(Color(red: 0.98, green: 0.78, blue: 0.30)))
            case .crayon, .tape:
                context.fill(bodyPath, with: .color(ink))
                context.fill(Path(CGRect(x: 0.5, y: tipHeight + 6, width: w - 1, height: h * 0.4)), with: .color(.white.opacity(0.5)))
            case .fountainPen, .calligraphy:
                context.fill(bodyPath, with: .color(ink))
                context.fill(Path(CGRect(x: 0.5, y: tipHeight + 3, width: w - 1, height: 3)),
                             with: .color(Color(red: 0.92, green: 0.75, blue: 0.30)))
            case .watercolor, .brushPen:
                context.fill(bodyPath, with: .color(Color(red: 0.82, green: 0.58, blue: 0.35)))
                context.fill(Path(CGRect(x: 0.5, y: tipHeight, width: w - 1, height: 6)), with: .color(Color(white: 0.78)))
            case .rainbow:
                context.fill(bodyPath, with: .linearGradient(
                    Gradient(colors: [.red, .orange, .yellow, .green, .blue, .purple]),
                    startPoint: CGPoint(x: 0, y: tipHeight), endPoint: CGPoint(x: 0, y: h)))
            case .neon, .glitter, .gradient:
                context.fill(bodyPath, with: .linearGradient(
                    Gradient(colors: [ink, Vivid.purple]),
                    startPoint: CGPoint(x: 0, y: tipHeight), endPoint: CGPoint(x: 0, y: h)))
            default:
                context.fill(bodyPath, with: .color(Color(white: 0.97)))
                context.fill(bodyPath, with: .color(ink.opacity(0.22)))
                context.fill(Path(CGRect(x: 0.5, y: tipHeight + 5, width: w - 1, height: 5)), with: .color(ink))
            }
            context.fill(Path(CGRect(x: w * 0.64, y: tipHeight, width: w * 0.36 - 0.5, height: h - tipHeight)),
                         with: .color(.black.opacity(0.08)))
            context.stroke(bodyPath, with: .color(.black.opacity(0.18)), lineWidth: 0.8)

            var tip = Path()
            switch style {
            case .marker, .straightMarker, .wideMarker, .softMarker:
                tip.move(to: CGPoint(x: 1, y: tipHeight))
                tip.addLine(to: CGPoint(x: w * 0.22, y: tipHeight * 0.30))
                tip.addLine(to: CGPoint(x: w * 0.78, y: 1))
                tip.addLine(to: CGPoint(x: w - 1, y: tipHeight))
                tip.closeSubpath()
                context.fill(tip, with: .color(ink))
            case .watercolor, .brushPen:
                tip.move(to: CGPoint(x: 1.5, y: tipHeight))
                tip.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: 0, y: tipHeight * 0.35))
                tip.addQuadCurve(to: CGPoint(x: w - 1.5, y: tipHeight), control: CGPoint(x: w, y: tipHeight * 0.35))
                tip.closeSubpath()
                context.fill(tip, with: .color(ink))
            case .pencil, .sketchPencil:
                tip.move(to: CGPoint(x: 1, y: tipHeight))
                tip.addLine(to: CGPoint(x: w / 2, y: 0))
                tip.addLine(to: CGPoint(x: w - 1, y: tipHeight))
                tip.closeSubpath()
                context.fill(tip, with: .color(Color(red: 0.96, green: 0.86, blue: 0.68)))
                var lead = Path()
                lead.move(to: CGPoint(x: w * 0.36, y: tipHeight * 0.36))
                lead.addLine(to: CGPoint(x: w / 2, y: 0))
                lead.addLine(to: CGPoint(x: w * 0.64, y: tipHeight * 0.36))
                lead.closeSubpath()
                context.fill(lead, with: .color(ink))
            case .crayon, .tape:
                tip.move(to: CGPoint(x: 1, y: tipHeight))
                tip.addLine(to: CGPoint(x: w * 0.3, y: tipHeight * 0.25))
                tip.addQuadCurve(to: CGPoint(x: w * 0.7, y: tipHeight * 0.25), control: CGPoint(x: w / 2, y: -1))
                tip.addLine(to: CGPoint(x: w - 1, y: tipHeight))
                tip.closeSubpath()
                context.fill(tip, with: .color(ink))
            case .fountainPen:
                tip.move(to: CGPoint(x: 1.5, y: tipHeight))
                tip.addQuadCurve(to: CGPoint(x: w / 2, y: 0.5), control: CGPoint(x: w * 0.05, y: tipHeight * 0.3))
                tip.addQuadCurve(to: CGPoint(x: w - 1.5, y: tipHeight), control: CGPoint(x: w * 0.95, y: tipHeight * 0.3))
                tip.closeSubpath()
                context.fill(tip, with: .color(Color(red: 0.93, green: 0.77, blue: 0.33)))
                var slit = Path()
                slit.move(to: CGPoint(x: w / 2, y: 1))
                slit.addLine(to: CGPoint(x: w / 2, y: tipHeight * 0.6))
                context.stroke(slit, with: .color(.black.opacity(0.5)), lineWidth: 1)
            case .calligraphy:
                tip.move(to: CGPoint(x: 1.5, y: tipHeight))
                tip.addLine(to: CGPoint(x: w * 0.15, y: 1))
                tip.addLine(to: CGPoint(x: w * 0.85, y: 1))
                tip.addLine(to: CGPoint(x: w - 1.5, y: tipHeight))
                tip.closeSubpath()
                context.fill(tip, with: .color(Color(white: 0.75)))
                context.fill(Path(CGRect(x: w * 0.15, y: 0.5, width: w * 0.7, height: 2.5)), with: .color(ink))
            default:
                tip.move(to: CGPoint(x: 1, y: tipHeight))
                tip.addLine(to: CGPoint(x: w * 0.42, y: 1.5))
                tip.addLine(to: CGPoint(x: w * 0.58, y: 1.5))
                tip.addLine(to: CGPoint(x: w - 1, y: tipHeight))
                tip.closeSubpath()
                context.fill(tip, with: .color(Color(white: 0.85)))
                var nib = Path()
                nib.move(to: CGPoint(x: w * 0.36, y: tipHeight * 0.35))
                nib.addLine(to: CGPoint(x: w * 0.42, y: 1.5))
                nib.addLine(to: CGPoint(x: w * 0.58, y: 1.5))
                nib.addLine(to: CGPoint(x: w * 0.64, y: tipHeight * 0.35))
                nib.closeSubpath()
                context.fill(nib, with: .color(ink))
            }
            context.stroke(tip, with: .color(.black.opacity(0.15)), lineWidth: 0.6)
        }
        .shadow(color: .black.opacity(0.18), radius: 1.5, x: 1, y: 1)
    }
}
