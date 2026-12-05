import PencilKit
import SwiftUI
import UIKit
import Vision

/// Real-time handwriting beautification (like Freenotes): after a short pause, what you just
/// wrote with the pen is read on the device (Apple Vision, any language the iPad reads, English and
/// Arabic also mixed) and replaced by neat handwriting in a handwriting font, sitting on the page's
/// lines. One Undo brings your own handwriting back. Nothing leaves the iPad.
enum InkToText {
    static let enabledKey = "inkToText.enabled"
    static let languageKey = "inkToText.language"
    static let delayKey = "inkToText.delay"
    static let latinFontKey = "beautify.latin"
    static let arabicFontKey = "beautify.arabic"
    static let boldKey = "beautify.bold"
    static let unifyKey = "beautify.unify"
    static let sizeKey = "beautify.size"
    static let spacingKey = "beautify.spacing"
    static let snapKey = "beautify.snap"

    /// How strongly converted text is pulled onto the page's ruled lines.
    enum Snap: String, CaseIterable, Identifiable {
        case strong, standard, weak
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .strong: return "Strong"
            case .standard: return "Standard"
            case .weak: return "Weak"
            }
        }
        /// Largest distance, as a fraction of the line gap, from which text snaps onto a line.
        var reach: Double {
            switch self {
            case .strong: return 0.75
            case .standard: return 0.45
            case .weak: return 0.2
            }
        }
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// "auto" (English and Arabic) or one Vision language code.
    static var language: String { UserDefaults.standard.string(forKey: languageKey) ?? "auto" }

    static var languageCodes: [String] {
        language == "auto" ? ["ar-SA", "en-US"] : [language]
    }

    /// Languages this iPad's text recognition reads, for the language picker.
    static var supportedLanguages: [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }

    static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    /// Seconds without writing before the handwriting is converted.
    static var delay: TimeInterval {
        let value = UserDefaults.standard.double(forKey: delayKey)
        return value > 0 ? min(max(value, 0.5), 4) : 1.5
    }

    static var style: HandwritingStyle {
        let defaults = UserDefaults.standard
        let spacing = defaults.double(forKey: spacingKey)
        return HandwritingStyle(
            latin: defaults.string(forKey: latinFontKey).flatMap(HandwritingFont.init(rawValue:)) ?? .courgette,
            arabic: defaults.string(forKey: arabicFontKey).flatMap(HandwritingFont.init(rawValue:)) ?? .arefruqaa,
            bold: defaults.bool(forKey: boldKey),
            lineSpacing: spacing > 0 ? spacing : 1)
    }

    /// Same size for all converted writing (nil: follow the size of the handwriting).
    static var unifiedSize: Double? {
        let defaults = UserDefaults.standard
        let unify = defaults.object(forKey: unifyKey) == nil ? true : defaults.bool(forKey: unifyKey)
        guard unify else { return nil }
        let size = defaults.double(forKey: sizeKey)
        return size > 0 ? size : 18
    }

    static var snap: Snap {
        UserDefaults.standard.string(forKey: snapKey).flatMap(Snap.init(rawValue:)) ?? .standard
    }

    /// The handwriting as an image Vision reads well: black ink on white, a margin around it.
    static func image(of strokes: [PKStroke]) -> (image: UIImage, bounds: CGRect)? {
        let black = strokes.map { stroke -> PKStroke in
            var copy = stroke
            copy.ink = PKInk(.pen, color: .black)
            return copy
        }
        let drawing = PKDrawing(strokes: black)
        let bounds = drawing.bounds
        guard bounds.width > 4, bounds.height > 4 else { return nil }
        let area = bounds.insetBy(dx: -16, dy: -16)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: area, scale: 3)
        }
        let flattened = UIGraphicsImageRenderer(size: ink.size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: ink.size))
            ink.draw(at: .zero)
        }
        return (flattened, strokes.reduce(CGRect.null) { $0.union($1.renderBounds) })
    }

    /// Reads the handwriting. Debug builds can return a fixed text for UI tests.
    static func read(_ image: UIImage) async -> String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-uiTestInkToTextMock"), arguments.indices.contains(index + 1) {
            return arguments[index + 1]
        }
        #endif
        let text = try? await TextRecognizer.recognize(image, languages: languageCodes)
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Seconds the pen must rest at the end of a stroke before the shape is corrected (Settings).
enum ShapeHold {
    static let durationKey = "shapeHoldDuration"

    static var duration: TimeInterval {
        let value = UserDefaults.standard.double(forKey: durationKey)
        return value > 0 ? min(max(value, 0.3), 3) : 1.0
    }
}

/// Settings rows for shape correction and handwriting beautification, used in Settings, the
/// editor settings and the pen panel.
struct WritingAssistSettings: View {
    @AppStorage(SettingsKey.snapShapesOnHold) private var snapShapes = true
    @AppStorage(ShapeHold.durationKey) private var holdDuration = 1.0
    @AppStorage(InkToText.enabledKey) private var beautify = false
    @AppStorage(InkToText.languageKey) private var language = "auto"
    @AppStorage(InkToText.delayKey) private var delay = 1.5
    @AppStorage(InkToText.latinFontKey) private var latinFont = HandwritingFont.courgette.rawValue
    @AppStorage(InkToText.arabicFontKey) private var arabicFont = HandwritingFont.arefruqaa.rawValue
    @AppStorage(InkToText.boldKey) private var bold = false
    @AppStorage(InkToText.unifyKey) private var unify = true
    @AppStorage(InkToText.sizeKey) private var size = 18.0
    @AppStorage(InkToText.spacingKey) private var spacing = 1.0
    @AppStorage(InkToText.snapKey) private var snap = InkToText.Snap.standard.rawValue

    private var style: HandwritingStyle {
        HandwritingStyle(latin: HandwritingFont(rawValue: latinFont) ?? .courgette,
                         arabic: HandwritingFont(rawValue: arabicFont) ?? .arefruqaa,
                         bold: bold, lineSpacing: spacing)
    }

    var body: some View {
        Toggle(isOn: $snapShapes) {
            Label { Text("Hold to draw shapes") } icon: { IconBadge(symbol: "square.on.circle", color: Vivid.green) }
        }
        .accessibilityIdentifier("settings.snapShapes")
        if snapShapes {
            VStack(alignment: .leading, spacing: 6) {
                let seconds = String(format: "%.1f", holdDuration)
                Text("Hold time") + Text(verbatim: ": \(seconds) s")
                Slider(value: $holdDuration, in: 0.3...2.5, step: 0.1) {
                    Text("Hold time")
                }
                .accessibilityIdentifier("settings.holdDuration")
                Text("Keep the pen on the screen this long at the end of a line, circle, rectangle or triangle to make it perfect. Keep pressing and move to resize or turn it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        Toggle(isOn: $beautify) {
            Label { Text("Real-time handwriting beautification") } icon: { IconBadge(symbol: "wand.and.stars", color: Vivid.purple) }
        }
        .accessibilityIdentifier("settings.inkToText")
        if beautify {
            // A preview of the chosen look.
            Text(verbatim: "Anatomy 3 – تثبيت")
                .font(Font(style.font(size: 26) as CTFont))
                .fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 6)
                .accessibilityIdentifier("beautify.preview")
            Picker(selection: $latinFont) {
                ForEach(HandwritingFont.latin) { font in
                    fontName(font).tag(font.rawValue)
                }
            } label: {
                Text("Handwriting")
            }
            Picker(selection: $arabicFont) {
                ForEach(HandwritingFont.arabic) { font in
                    fontName(font).tag(font.rawValue)
                }
            } label: {
                Text("Arabic handwriting")
            }
            Toggle("Dynamic thickness", isOn: $bold)
            Picker(selection: $language) {
                Text("English and Arabic").tag("auto")
                ForEach(InkToText.supportedLanguages, id: \.self) { code in
                    Text(verbatim: InkToText.languageName(code)).tag(code)
                }
            } label: {
                Text("Writing language")
            }
            Toggle("Unify size and line spacing", isOn: $unify)
            if unify {
                Stepper(value: $size, in: 8...48, step: 1) {
                    Text("Size") + Text(verbatim: ": \(Int(size))")
                }
                Stepper(value: $spacing, in: 0.8...2.0, step: 0.1) {
                    Text("Line spacing") + Text(verbatim: ": \(String(format: "%.1f", spacing))")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Snap strength")
                Picker("Snap strength", selection: $snap) {
                    ForEach(InkToText.Snap.allCases) { choice in
                        Text(choice.title).tag(choice.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Text("How strongly the text is pulled onto the lines of the page.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                let seconds = String(format: "%.1f", delay)
                Text("Pause before converting") + Text(verbatim: ": \(seconds) s")
                Slider(value: $delay, in: 0.5...4, step: 0.1) {
                    Text("Pause before converting")
                }
                Text("Write with the pen; when you stop, your writing becomes neat handwriting in the same place. Undo brings your own handwriting back. Works on this iPad with Apple's text recognition: nothing to download.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if language != "en-US", !TextRecognizer.supportsArabic {
                    Text("This iPad's text recognition does not read Arabic; only English will be converted.")
                        .font(.footnote)
                        .foregroundStyle(Vivid.orange)
                }
            }
        }
    }

    @ViewBuilder
    private func fontName(_ font: HandwritingFont) -> some View {
        if font == .typed {
            Text("Typed text")
        } else {
            Text(verbatim: font.displayName)
        }
    }
}
