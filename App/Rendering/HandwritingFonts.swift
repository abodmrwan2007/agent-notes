import CoreText
import SwiftUI
import UIKit

/// Handwriting fonts bundled with the app (SIL Open Font License, see third_party/fonts) for
/// "real-time handwriting beautification": your writing is replaced by neat handwriting.
enum HandwritingFont: String, CaseIterable, Identifiable {
    case typed
    // Latin: real pen handwriting, from neat print to joined-up script.
    case caveat
    case kalam
    case patrickhand
    case indieflower
    case shadowsintolight
    case gloriahallelujah
    case architectsdaughter
    case coveredbyyourgrace
    case reeniebeanie
    case nothingyoucoulddo
    case homemadeapple
    case cedarvillecursive
    case zeyada
    case dancingscript
    case courgette
    // Arabic: Ruqaa (everyday handwriting) and hand-drawn styles.
    case arefruqaa
    case marhey
    case blaka
    case vibes
    case alkalami

    var id: String { rawValue }

    var isArabic: Bool { [.arefruqaa, .marhey, .blaka, .vibes, .alkalami].contains(self) }

    static let latin: [HandwritingFont] = [
        .caveat, .kalam, .patrickhand, .indieflower, .shadowsintolight, .gloriahallelujah,
        .architectsdaughter, .coveredbyyourgrace, .reeniebeanie, .nothingyoucoulddo, .homemadeapple,
        .cedarvillecursive, .zeyada, .dancingscript, .courgette, .typed
    ]
    static let arabic: [HandwritingFont] = [.arefruqaa, .marhey, .alkalami, .vibes, .blaka, .typed]

    static let defaultLatin: HandwritingFont = .caveat
    static let defaultArabic: HandwritingFont = .arefruqaa

    /// Font names are proper names and stay the same in every language.
    var displayName: String {
        switch self {
        case .typed: return ""
        case .caveat: return "Caveat"
        case .kalam: return "Kalam"
        case .patrickhand: return "Patrick Hand"
        case .indieflower: return "Indie Flower"
        case .shadowsintolight: return "Shadows Into Light"
        case .gloriahallelujah: return "Gloria Hallelujah"
        case .architectsdaughter: return "Architects Daughter"
        case .coveredbyyourgrace: return "Covered By Your Grace"
        case .reeniebeanie: return "Reenie Beanie"
        case .nothingyoucoulddo: return "Nothing You Could Do"
        case .homemadeapple: return "Homemade Apple"
        case .cedarvillecursive: return "Cedarville Cursive"
        case .zeyada: return "Zeyada"
        case .dancingscript: return "Dancing Script"
        case .courgette: return "Courgette"
        case .arefruqaa: return "Aref Ruqaa"
        case .marhey: return "Marhey"
        case .blaka: return "Blaka"
        case .vibes: return "Vibes"
        case .alkalami: return "Alkalami"
        }
    }

    /// A sample to preview the font with.
    var sample: String { isArabic ? "خط يدك أجمل" : "Neat handwriting 123" }

    /// Some script fonts are drawn small for their point size; scale them to match the others.
    var sizeFactor: CGFloat {
        switch self {
        case .reeniebeanie, .zeyada, .cedarvillecursive, .nothingyoucoulddo, .caveat: return 1.2
        case .homemadeapple: return 0.9
        default: return 1
        }
    }

    /// PostScript names of the bundled fonts, registered once (thread-safe lazy static).
    private static let postScriptNames: [HandwritingFont: String] = {
        var names: [HandwritingFont: String] = [:]
        for font in allCases where font != .typed {
            guard let asset = NSDataAsset(name: "font-\(font.rawValue)"),
                  let provider = CGDataProvider(data: asset.data as CFData),
                  let cgFont = CGFont(provider), let name = cgFont.postScriptName as String? else { continue }
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterGraphicsFont(cgFont, &error)
            names[font] = name
        }
        return names
    }()

    func uiFont(size: CGFloat) -> UIFont? {
        guard self != .typed, let name = Self.postScriptNames[self] else { return nil }
        return UIFont(name: name, size: size * sizeFactor)
    }
}

/// How converted handwriting looks: stored in a text box's `textStyle`.
struct HandwritingStyle: Equatable {
    var latin: HandwritingFont = HandwritingFont.defaultLatin
    var arabic: HandwritingFont = HandwritingFont.defaultArabic
    /// "Dynamic thickness": a little heavier, like pressing harder.
    var bold = false
    var lineSpacing: Double = 1
    /// Natural variation: letters sit a little up or down and vary a little in size, as by hand.
    var natural = false

    var encoded: String {
        "latin=\(latin.rawValue);arabic=\(arabic.rawValue);bold=\(bold ? 1 : 0);spacing=\(lineSpacing);natural=\(natural ? 1 : 0)"
    }

    init(latin: HandwritingFont = HandwritingFont.defaultLatin, arabic: HandwritingFont = HandwritingFont.defaultArabic,
         bold: Bool = false, lineSpacing: Double = 1, natural: Bool = false) {
        self.latin = latin
        self.arabic = arabic
        self.bold = bold
        self.lineSpacing = lineSpacing
        self.natural = natural
    }

    init?(encoded: String?) {
        guard let encoded, !encoded.isEmpty else { return nil }
        for part in encoded.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { continue }
            switch pair[0] {
            // Fonts that are no longer bundled fall back to the defaults.
            case "latin": latin = HandwritingFont(rawValue: pair[1]) ?? HandwritingFont.defaultLatin
            case "arabic": arabic = HandwritingFont(rawValue: pair[1]) ?? HandwritingFont.defaultArabic
            case "bold": bold = pair[1] == "1"
            case "natural": natural = pair[1] == "1"
            case "spacing": lineSpacing = Double(pair[1]) ?? 1
            default: break
            }
        }
    }

    /// The Latin handwriting font, with the Arabic one used for Arabic letters (also when both
    /// scripts are mixed in one line).
    func font(size: CGFloat) -> UIFont {
        let system = UIFont.systemFont(ofSize: size)
        let latinFont = latin.uiFont(size: size)
        let arabicFont = arabic.uiFont(size: size)
        switch (latinFont, arabicFont) {
        case let (latinFont?, arabicFont?):
            let descriptor = latinFont.fontDescriptor.addingAttributes([.cascadeList: [arabicFont.fontDescriptor]])
            return UIFont(descriptor: descriptor, size: size)
        case let (latinFont?, nil):
            return latinFont
        case let (nil, arabicFont?):
            // Typed Latin text with Arabic handwriting: Arabic font first, the system font for the rest.
            let descriptor = arabicFont.fontDescriptor.addingAttributes([.cascadeList: [system.fontDescriptor]])
            return UIFont(descriptor: descriptor, size: size)
        default:
            return system
        }
    }

    func attributes(size: CGFloat, color: UIColor) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .natural
        paragraph.baseWritingDirection = .natural
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineHeightMultiple = CGFloat(lineSpacing)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(size: size), .foregroundColor: color, .paragraphStyle: paragraph
        ]
        if bold {
            attributes[.strokeWidth] = -3.0
            attributes[.strokeColor] = color
        }
        return attributes
    }

    /// The text in this style. With natural variation, Latin letters and digits each sit slightly
    /// higher or lower and are slightly larger or smaller (the same every time it is drawn).
    /// Arabic letters are left alone so they stay joined.
    func attributedString(_ text: String, size: CGFloat, color: UIColor) -> NSAttributedString {
        let base = attributes(size: size, color: color)
        let result = NSMutableAttributedString(string: text, attributes: base)
        guard natural else { return result }
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var location = 0
        for character in text {
            let length = String(character).utf16.count
            defer { location += length }
            guard character.isASCII, character.isLetter || character.isNumber else { continue }
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let first = Double((seed >> 33) & 0xFFFF) / 65535 - 0.5
            let second = Double((seed >> 17) & 0xFFFF) / 65535 - 0.5
            let range = NSRange(location: location, length: length)
            result.addAttribute(.baselineOffset, value: CGFloat(first) * size * 0.07, range: range)
            result.addAttribute(.font, value: font(size: size * (1 + CGFloat(second) * 0.1)), range: range)
        }
        return result
    }
}
