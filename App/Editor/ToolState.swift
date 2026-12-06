import PencilKit
import SwiftUI
import UIKit

/// The tools that act on the page.
enum InkToolKind: String, CaseIterable, Identifiable {
    /// Pens and brushes (all writing pens).
    case pen
    case highlighter
    case eraser
    case lasso
    /// Text boxes and other page objects: add, select, move, resize.
    case objects
    /// Select the text of PDF pages.
    case text
    /// Translate: draw a rectangle or a circle around text to translate it.
    case lookup
    /// Shapes: whatever you draw becomes a clean line, circle, ellipse, rectangle or triangle.
    case shapes
    /// Laser pen: strokes that disappear by themselves.
    case laser

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .pen: return "Pens and Brushes"
        case .highlighter: return "Highlighter"
        case .eraser: return "Eraser"
        case .lasso: return "Lasso"
        case .objects: return "Text Tool"
        case .text: return "Select Text"
        case .lookup: return "Translate"
        case .shapes: return "Shapes"
        case .laser: return "Laser Pen"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .objects: return "textformat"
        case .text: return "character.textbox"
        case .lookup: return "translate"
        case .shapes: return "square.on.circle"
        case .laser: return "wand.and.rays"
        }
    }

    var tint: Color {
        switch self {
        case .pen: return Vivid.red
        case .highlighter: return Vivid.orange
        case .eraser: return Vivid.pink
        case .lasso: return Vivid.purple
        case .objects: return Vivid.blue
        case .text: return Vivid.indigo
        case .lookup: return Vivid.teal
        case .shapes: return Vivid.green
        case .laser: return Vivid.red
        }
    }

    /// Writing tools whose pen type, colour and thickness can be chosen.
    var isPen: Bool { self == .pen || self == .highlighter || self == .shapes }

    var pageInteraction: PageInteraction {
        switch self {
        case .objects: return .objects
        case .text: return .text
        default: return .ink
        }
    }
}

/// What a pen does to a stroke after it is drawn (PencilKit draws the stroke itself; these
/// effects rebuild it when the pen lifts).
enum PenEffect {
    case none
    case dashed
    case dotted
    case rainbow
    case neon
    case doubleLine
    case gradient
    case glitter
    case straight
}

/// Every pen and brush. All are drawn with native PencilKit inks, so strokes stay editable,
/// erasable and export like any other ink. Some pens add an effect when the pen lifts.
enum PenStyle: String, CaseIterable, Identifiable, Codable {
    case ballpoint
    case gel
    case fountainPen
    case calligraphy
    case rainbow
    case neon
    case dashed
    case glitter
    case doubleLine
    case gradient
    case dotted
    case fineliner
    case feltTip
    case brushPen
    case markerPen
    case pencil
    case sketchPencil
    case crayon
    case watercolor
    case tape
    case marker
    case straightMarker
    case wideMarker
    case softMarker

    var id: String { rawValue }

    /// The pens offered on this iPad.
    static var available: [PenStyle] { allCases }

    static func styles(for kind: InkToolKind) -> [PenStyle] {
        kind == .highlighter ? available.filter(\.isHighlighter) : available.filter { !$0.isHighlighter }
    }

    var isHighlighter: Bool {
        [.marker, .straightMarker, .wideMarker, .softMarker].contains(self)
    }

    var title: LocalizedStringKey {
        switch self {
        case .ballpoint: return "Ballpoint"
        case .gel: return "Gel Pen"
        case .fountainPen: return "Fountain Pen"
        case .calligraphy: return "Calligraphy"
        case .fineliner: return "Fineliner"
        case .feltTip: return "Felt-tip Pen"
        case .brushPen: return "Brush Pen"
        case .markerPen: return "Marker Pen"
        case .pencil: return "Pencil"
        case .sketchPencil: return "Sketch Pencil"
        case .crayon: return "Crayon"
        case .watercolor: return "Watercolor"
        case .dashed: return "Dashed Pen"
        case .dotted: return "Dotted Pen"
        case .rainbow: return "Rainbow Pen"
        case .neon: return "Neon Pen"
        case .doubleLine: return "Double-line Pen"
        case .gradient: return "Gradient Pen"
        case .glitter: return "Glitter Pen"
        case .tape: return "Tape"
        case .marker: return "Highlighter"
        case .straightMarker: return "Straight Highlighter"
        case .wideMarker: return "Wide Highlighter"
        case .softMarker: return "Soft Highlighter"
        }
    }

    var inkType: PKInkingTool.InkType {
        switch self {
        case .ballpoint, .gel, .glitter: return .pen
        case .fountainPen, .calligraphy, .brushPen: return .fountainPen
        case .fineliner, .feltTip, .markerPen, .dashed, .dotted, .rainbow, .neon, .doubleLine, .gradient, .tape, .softMarker:
            return .monoline
        case .pencil, .sketchPencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .marker, .straightMarker, .wideMarker: return .marker
        }
    }

    var effect: PenEffect {
        switch self {
        case .dashed: return .dashed
        case .dotted: return .dotted
        case .rainbow: return .rainbow
        case .neon: return .neon
        case .doubleLine: return .doubleLine
        case .gradient: return .gradient
        case .glitter: return .glitter
        case .straightMarker: return .straight
        default: return .none
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .ballpoint: return 3
        case .gel: return 4.5
        case .fountainPen: return 4
        case .calligraphy: return 12
        case .fineliner: return 2
        case .feltTip: return 5
        case .brushPen: return 9
        case .markerPen: return 8
        case .pencil: return 3
        case .sketchPencil: return 9
        case .crayon: return 10
        case .watercolor: return 20
        case .dashed, .dotted: return 4
        case .rainbow: return 6
        case .neon: return 5
        case .doubleLine: return 5
        case .gradient: return 7
        case .glitter: return 4
        case .tape: return 22
        case .marker, .straightMarker: return 18
        case .wideMarker: return 30
        case .softMarker: return 16
        }
    }

    var defaultOpacity: CGFloat {
        switch self {
        case .sketchPencil: return 0.75
        case .softMarker: return 0.35
        default: return 1
        }
    }

    var validWidthRange: ClosedRange<CGFloat> {
        let range = inkType.validWidthRange
        return range.lowerBound...max(range.upperBound, range.lowerBound + 1)
    }
}

/// Bright colours used across the interface (tool buttons, badges, headers).
enum Vivid {
    static let pink = Color(red: 0.96, green: 0.27, blue: 0.53)
    static let red = Color(red: 0.93, green: 0.30, blue: 0.27)
    static let orange = Color(red: 0.98, green: 0.55, blue: 0.13)
    static let yellow = Color(red: 0.98, green: 0.76, blue: 0.10)
    static let green = Color(red: 0.20, green: 0.74, blue: 0.40)
    static let teal = Color(red: 0.00, green: 0.66, blue: 0.72)
    static let blue = Color(red: 0.13, green: 0.47, blue: 0.96)
    static let indigo = Color(red: 0.36, green: 0.36, blue: 0.90)
    static let purple = Color(red: 0.62, green: 0.32, blue: 0.90)

    static let rainbow: [Color] = [pink, orange, yellow, green, teal, blue, purple]
}

enum EraserMode: String, CaseIterable, Identifiable {
    /// Removes whole strokes.
    case stroke
    /// Erases only the touched part.
    case pixel

    var id: String { rawValue }
}

/// Themed colour sets for pens (like CollaNote's colour packs): bold, unusual and pretty colours
/// beside the plain colour grid.
enum ColorTheme: String, CaseIterable, Identifiable {
    case neon, candy, pastel, ocean, sunset, forest, galaxy, jewel, metallic, earth

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .neon: return "Neon"
        case .candy: return "Candy"
        case .pastel: return "Pastel"
        case .ocean: return "Ocean"
        case .sunset: return "Sunset"
        case .forest: return "Forest"
        case .galaxy: return "Galaxy"
        case .jewel: return "Jewels"
        case .metallic: return "Metallic"
        case .earth: return "Earth"
        }
    }

    var hexes: [String] {
        switch self {
        case .neon: return ["FF2E93", "FF6B00", "FFE600", "39FF14", "00FFC6", "00E5FF", "2979FF", "B026FF", "FF00F5", "FF1744"]
        case .candy: return ["FF5C8A", "FF8FAB", "FFB347", "FFD93D", "7AE582", "4DD4C6", "5BC0FF", "8E7CFF", "D16BFF", "FF6FD8"]
        case .pastel: return ["F8B4C4", "FFC9A9", "FFE5A0", "C8F0B4", "A8E6CF", "A0E7E5", "B4D4FF", "C9B6F2", "E7C6FF", "F5C2E7"]
        case .ocean: return ["03045E", "023E8A", "0077B6", "0096C7", "00B4D8", "48CAE4", "1B9AAA", "06D6A0", "118AB2", "073B4C"]
        case .sunset: return ["3D0C45", "6A0572", "AB2346", "D7263D", "F46036", "FF7B00", "FF9F1C", "FFBF69", "E85D75", "C33C54"]
        case .forest: return ["1B4332", "2D6A4F", "40916C", "52B788", "74C69D", "386641", "6A994E", "A7C957", "606C38", "283618"]
        case .galaxy: return ["10002B", "240046", "3C096C", "5A189A", "7B2CBF", "9D4EDD", "C77DFF", "3F37C9", "4361EE", "F72585"]
        case .jewel: return ["9B111E", "E0115F", "0F52BA", "50C878", "9966CC", "FFC87C", "008080", "E34234", "1C2541", "B76E79"]
        case .metallic: return ["D4AF37", "C0C0C0", "B76E79", "B87333", "CD7F32", "E5E4E2", "8C7853", "71706E", "AA8C66", "4A4A4A"]
        case .earth: return ["6F4E37", "8B5E3C", "A0522D", "C19A6B", "D2B48C", "556B2F", "708238", "BC6C25", "DDA15E", "3E2723"]
        }
    }

    var colors: [UIColor] { hexes.map { UIColor(hex: $0) } }
}

/// A saved pen (type, colour, thickness, opacity) shown on the right edge of the editor.
struct PenPreset: Codable, Hashable, Identifiable {
    var id = UUID()
    var style: PenStyle
    var colorHex: String
    var width: Double
    var opacity: Double

    var color: UIColor { UIColor(hex: colorHex) }
}

/// The current writing tool. A plain value so the toolbar and the canvas cannot disagree.
struct ToolState: Equatable {
    /// The large colour grid in the pen options: rows of hues from light to dark, then greys.
    static let paletteGrid: [UIColor] = {
        let hues: [CGFloat] = [0.0, 0.03, 0.07, 0.11, 0.15, 0.24, 0.33, 0.45, 0.52, 0.58, 0.66, 0.75, 0.83, 0.92]
        var colors: [UIColor] = []
        for (saturation, brightness) in [(0.30, 1.0), (0.55, 0.98), (0.80, 0.92), (0.90, 0.72), (0.90, 0.45)] as [(CGFloat, CGFloat)] {
            for hue in hues {
                colors.append(UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1))
            }
        }
        for white in stride(from: 1.0, through: 0.0, by: -1.0 / 13.0) {
            colors.append(UIColor(white: white, alpha: 1))
        }
        return colors
    }()

    static let presetColors: [UIColor] = [
        UIColor(red: 0.07, green: 0.13, blue: 0.27, alpha: 1),
        .black,
        UIColor(red: 0.80, green: 0.13, blue: 0.16, alpha: 1),
        UIColor(red: 0.05, green: 0.42, blue: 0.85, alpha: 1),
        UIColor(red: 0.10, green: 0.56, blue: 0.30, alpha: 1),
        UIColor(red: 0.93, green: 0.49, blue: 0.05, alpha: 1)
    ]

    static let highlighterColors: [UIColor] = [
        UIColor(red: 1.00, green: 0.90, blue: 0.20, alpha: 1),
        UIColor(red: 0.45, green: 0.93, blue: 0.55, alpha: 1),
        UIColor(red: 0.40, green: 0.85, blue: 1.00, alpha: 1),
        UIColor(red: 1.00, green: 0.60, blue: 0.75, alpha: 1),
        UIColor(red: 1.00, green: 0.70, blue: 0.35, alpha: 1),
        UIColor(red: 0.78, green: 0.65, blue: 1.00, alpha: 1)
    ]

    static let laserColor = UIColor(red: 1.0, green: 0.18, blue: 0.25, alpha: 1)

    var kind: InkToolKind = .pen
    var eraserMode: EraserMode = .stroke
    var eraserWidth: CGFloat = 20
    var penStyle: PenStyle = .ballpoint
    var highlighterStyle: PenStyle = .marker
    var penColor = UIColor(red: 0.07, green: 0.13, blue: 0.27, alpha: 1)
    var highlighterColor = UIColor(red: 1.00, green: 0.90, blue: 0.20, alpha: 1)
    private var widths: [PenStyle: CGFloat] = [:]
    private var opacities: [PenStyle: CGFloat] = [:]

    /// The pen type in use for the active tool (nil for tools that do not write).
    var style: PenStyle? {
        switch kind {
        case .pen, .shapes: return penStyle
        case .highlighter: return highlighterStyle
        default: return nil
        }
    }

    mutating func setStyle(_ style: PenStyle) {
        if style.isHighlighter { highlighterStyle = style } else { penStyle = style }
    }

    /// Colour of the active writing tool (pens and highlighters each remember their own).
    var color: UIColor {
        get { kind == .highlighter ? highlighterColor : penColor }
        set {
            if kind == .highlighter { highlighterColor = newValue } else { penColor = newValue }
        }
    }

    func width(of style: PenStyle) -> CGFloat {
        let value = widths[style] ?? style.defaultWidth
        let range = style.validWidthRange
        return min(max(value, range.lowerBound), range.upperBound)
    }

    func opacity(of style: PenStyle) -> CGFloat {
        opacities[style] ?? style.defaultOpacity
    }

    var width: CGFloat {
        get { style.map { width(of: $0) } ?? 3 }
        set { if let style { widths[style] = newValue } }
    }

    var opacity: CGFloat {
        get { style.map { opacity(of: $0) } ?? 1 }
        set { if let style { opacities[style] = min(max(newValue, 0.1), 1) } }
    }

    /// Valid stroke widths for the active tool (nil for tools that do not draw).
    var widthRange: ClosedRange<CGFloat>? {
        style?.validWidthRange
    }

    /// Colour given to newly inserted text and shapes: the current pen colour.
    var objectColorHex: String {
        penColor.hexString
    }

    mutating func apply(_ preset: PenPreset) {
        setStyle(preset.style)
        kind = preset.style.isHighlighter ? .highlighter : .pen
        color = preset.color
        widths[preset.style] = preset.width
        opacities[preset.style] = preset.opacity
    }

    func makePreset() -> PenPreset? {
        guard let style else { return nil }
        return PenPreset(style: style, colorHex: color.hexString, width: Double(width), opacity: Double(opacity))
    }

    func makeTool() -> PKTool {
        switch kind {
        case .eraser:
            return PKEraserTool(eraserMode == .stroke ? .vector : .bitmap, width: eraserWidth)
        case .lasso:
            return PKLassoTool()
        case .lookup:
            // A thin teal line while marking the text; the mark is removed as soon as it ends.
            return PKInkingTool(.monoline, color: UIColor(red: 0.0, green: 0.66, blue: 0.72, alpha: 1), width: 3)
        case .laser:
            return PKInkingTool(.monoline, color: Self.laserColor, width: 5)
        case .objects, .text:
            // The ink canvas ignores touches in these modes; this tool is never used to draw.
            return PKInkingTool(.pen, color: penColor, width: 3)
        case .pen, .highlighter, .shapes:
            let pen = style ?? .ballpoint
            let base = kind == .shapes ? penColor : color
            var ink = base.withAlphaComponent(opacity(of: pen))
            // Cover tape: covers what is under it; tap it with a finger to reveal (CoverTape).
            if pen == .tape { ink = base.withAlphaComponent(CoverTape.coveredAlpha) }
            return PKInkingTool(pen.inkType, color: ink, width: width(of: pen))
        }
    }
}

/// Saved pens, kept between launches.
@MainActor
@Observable
final class FavoritePens {
    static let shared = FavoritePens()
    private static let key = "favoritePens"

    private(set) var presets: [PenPreset] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([PenPreset].self, from: data) {
            presets = saved
        }
    }

    func add(_ preset: PenPreset) {
        guard !presets.contains(where: { $0.style == preset.style && $0.colorHex == preset.colorHex && $0.width == preset.width }) else { return }
        presets.append(preset)
        if presets.count > 8 { presets.removeFirst() }
        save()
    }

    func remove(_ preset: PenPreset) {
        presets.removeAll { $0.id == preset.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// The buttons that can sit in the editor's tool bar, in the order the person chose.
enum ToolbarItemKind: String, CaseIterable, Identifiable {
    case pen
    case highlighter
    case eraser
    case lasso
    case objects
    case text
    case stickers
    case lookup
    case handToggle
    case image
    case shapes
    case laser
    case record

    var id: String { rawValue }

    static let storageKey = "toolbar.items"
    static let defaultOrder: [ToolbarItemKind] = [
        .pen, .highlighter, .eraser, .lasso, .objects, .text, .stickers, .lookup, .handToggle, .image, .shapes, .laser
    ]

    static func visible(from stored: String) -> [ToolbarItemKind] {
        guard !stored.isEmpty else { return defaultOrder }
        let items = stored.split(separator: ",").compactMap { ToolbarItemKind(rawValue: String($0)) }
        return items.isEmpty ? defaultOrder : items
    }

    static func store(_ items: [ToolbarItemKind]) -> String {
        items.map(\.rawValue).joined(separator: ",")
    }

    var tool: InkToolKind? {
        switch self {
        case .pen: return .pen
        case .highlighter: return .highlighter
        case .eraser: return .eraser
        case .lasso: return .lasso
        case .objects: return .objects
        case .text: return .text
        case .lookup: return .lookup
        case .shapes: return .shapes
        case .laser: return .laser
        default: return nil
        }
    }

    var title: LocalizedStringKey {
        if let tool { return tool.title }
        switch self {
        case .stickers: return "Stickers"
        case .handToggle: return "Hand / Pen"
        case .image: return "Insert Image"
        case .record: return "Record Audio"
        default: return ""
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .pen: return "Pens and brushes for writing and drawing"
        case .highlighter: return "Highlight what matters"
        case .eraser: return "Erase handwriting"
        case .lasso: return "Select and move handwriting"
        case .objects: return "Add and edit text boxes and notes"
        case .text: return "Select the text of a PDF"
        case .stickers: return "Decorate your notes"
        case .lookup: return "Mark text to translate it"
        case .handToggle: return "Draw with your finger or only with Apple Pencil"
        case .image: return "Insert a picture from Photos"
        case .shapes: return "Draw perfect shapes easily"
        case .laser: return "Lines that disappear by themselves"
        case .record: return "Record audio in sync with your writing"
        }
    }

    var symbol: String {
        if let tool { return tool.symbol }
        switch self {
        case .stickers: return "face.smiling"
        case .handToggle: return "hand.point.up.left"
        case .image: return "photo.on.rectangle"
        case .record: return "mic"
        default: return "questionmark"
        }
    }

    var tint: Color {
        if let tool { return tool.tint }
        switch self {
        case .stickers: return Vivid.yellow
        case .handToggle: return Vivid.orange
        case .image: return Vivid.green
        case .record: return Vivid.red
        default: return Vivid.blue
        }
    }
}
