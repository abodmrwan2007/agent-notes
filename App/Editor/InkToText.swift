import PencilKit
import SwiftUI
import UIKit

/// Handwriting to typed text while you write: after a short pause, what you just wrote with the
/// pen is read on the device (Apple Vision, English and Arabic, also mixed) and replaced by a
/// text box in the same place. One Undo brings the handwriting back. Nothing is downloaded and
/// nothing leaves the iPad.
enum InkToText {
    static let enabledKey = "inkToText.enabled"
    static let languageKey = "inkToText.language"
    static let delayKey = "inkToText.delay"

    enum Language: String, CaseIterable, Identifiable {
        /// English and Arabic, also mixed in one line.
        case automatic
        case english
        case arabic

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .automatic: return "English and Arabic"
            case .english: return "English"
            case .arabic: return "Arabic"
            }
        }

        /// Vision language codes, most likely first.
        var codes: [String] {
            switch self {
            case .automatic: return ["ar-SA", "en-US"]
            case .english: return ["en-US"]
            case .arabic: return ["ar-SA"]
            }
        }
    }

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    static var language: Language {
        UserDefaults.standard.string(forKey: languageKey).flatMap(Language.init(rawValue:)) ?? .automatic
    }

    /// Seconds without writing before the handwriting is converted.
    static var delay: TimeInterval {
        let value = UserDefaults.standard.double(forKey: delayKey)
        return value > 0 ? min(max(value, 0.5), 4) : 1.5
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
        let text = try? await TextRecognizer.recognize(image, languages: language.codes)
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

/// Settings rows for shape correction and handwriting to text, used in Settings and the editor.
struct WritingAssistSettings: View {
    @AppStorage(SettingsKey.snapShapesOnHold) private var snapShapes = true
    @AppStorage(ShapeHold.durationKey) private var holdDuration = 1.0
    @AppStorage(InkToText.enabledKey) private var inkToText = false
    @AppStorage(InkToText.languageKey) private var language = InkToText.Language.automatic.rawValue
    @AppStorage(InkToText.delayKey) private var delay = 1.5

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
                Text("Keep the pen on the screen this long at the end of a line, circle, rectangle or triangle to make it perfect.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        Toggle(isOn: $inkToText) {
            Label { Text("Handwriting to text") } icon: { IconBadge(symbol: "character.cursor.ibeam", color: Vivid.purple) }
        }
        .accessibilityIdentifier("settings.inkToText")
        if inkToText {
            Picker(selection: $language) {
                ForEach(InkToText.Language.allCases) { choice in
                    Text(choice.title).tag(choice.rawValue)
                }
            } label: {
                Text("Language of your handwriting")
            }
            VStack(alignment: .leading, spacing: 6) {
                let seconds = String(format: "%.1f", delay)
                Text("Pause before converting") + Text(verbatim: ": \(seconds) s")
                Slider(value: $delay, in: 0.5...4, step: 0.1) {
                    Text("Pause before converting")
                }
                Text("Write with the pen; when you stop, what you wrote becomes typed text in the same place. Undo brings your handwriting back. Works on this iPad with Apple's text recognition: nothing to download.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if language != InkToText.Language.english.rawValue, !TextRecognizer.supportsArabic {
                    Text("This iPad's text recognition does not read Arabic; only English will be converted.")
                        .font(.footnote)
                        .foregroundStyle(Vivid.orange)
                }
            }
        }
    }
}
