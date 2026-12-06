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
    case gochihand
    case handlee
    case justanotherhand
    case rocksalt
    case permanentmarker
    case schoolbell
    case sueellenfrancisco
    case waitingforthesunrise
    case annieuseyourtelescope
    case labelleaurore
    case shortstack
    case comingsoon
    case kristi
    case dawningofanewday
    case calligraffitti
    case neucha
    case mali
    // Arabic: Ruqaa (everyday handwriting), Nastaliq and hand-drawn styles.
    case arefruqaa
    case marhey
    case blaka
    case vibes
    case alkalami
    case ruwudu
    case gulzar
    case katibeh
    case rakkas
    case mirza
    case lemonada
    case baloobhaijaan2

    var id: String { rawValue }

    var isArabic: Bool { Self.arabic.contains(self) && self != .typed }

    static let latin: [HandwritingFont] = [
        .caveat, .kalam, .patrickhand, .handlee, .gochihand, .indieflower, .shadowsintolight,
        .gloriahallelujah, .architectsdaughter, .coveredbyyourgrace, .schoolbell, .comingsoon,
        .shortstack, .neucha, .mali, .annieuseyourtelescope, .sueellenfrancisco, .justanotherhand,
        .reeniebeanie, .nothingyoucoulddo, .waitingforthesunrise, .dawningofanewday, .labelleaurore,
        .kristi, .homemadeapple, .calligraffitti, .rocksalt, .permanentmarker, .cedarvillecursive,
        .zeyada, .dancingscript, .courgette, .typed
    ]
    static let arabic: [HandwritingFont] = [
        .arefruqaa, .ruwudu, .gulzar, .marhey, .alkalami, .vibes, .katibeh, .rakkas, .mirza,
        .lemonada, .baloobhaijaan2, .blaka, .typed
    ]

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
        case .gochihand: return "Gochi Hand"
        case .handlee: return "Handlee"
        case .justanotherhand: return "Just Another Hand"
        case .rocksalt: return "Rock Salt"
        case .permanentmarker: return "Permanent Marker"
        case .schoolbell: return "Schoolbell"
        case .sueellenfrancisco: return "Sue Ellen Francisco"
        case .waitingforthesunrise: return "Waiting for the Sunrise"
        case .annieuseyourtelescope: return "Annie Use Your Telescope"
        case .labelleaurore: return "La Belle Aurore"
        case .shortstack: return "Short Stack"
        case .comingsoon: return "Coming Soon"
        case .kristi: return "Kristi"
        case .dawningofanewday: return "Dawning of a New Day"
        case .calligraffitti: return "Calligraffitti"
        case .neucha: return "Neucha"
        case .mali: return "Mali"
        case .ruwudu: return "Ruwudu"
        case .gulzar: return "Gulzar"
        case .katibeh: return "Katibeh"
        case .rakkas: return "Rakkas"
        case .mirza: return "Mirza"
        case .lemonada: return "Lemonada"
        case .baloobhaijaan2: return "Baloo Bhaijaan"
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
        case .reeniebeanie, .zeyada, .cedarvillecursive, .nothingyoucoulddo, .caveat, .justanotherhand,
             .sueellenfrancisco, .waitingforthesunrise, .dawningofanewday, .kristi, .katibeh: return 1.2
        case .homemadeapple, .rocksalt: return 0.85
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
    /// Space between words: 1 is the font's own space; 0.5 to 3.
    var wordSpacing: Double = 1

    var encoded: String {
        "latin=\(latin.rawValue);arabic=\(arabic.rawValue);bold=\(bold ? 1 : 0);spacing=\(lineSpacing);natural=\(natural ? 1 : 0);words=\(wordSpacing)"
    }

    init(latin: HandwritingFont = HandwritingFont.defaultLatin, arabic: HandwritingFont = HandwritingFont.defaultArabic,
         bold: Bool = false, lineSpacing: Double = 1, natural: Bool = false, wordSpacing: Double = 1) {
        self.latin = latin
        self.arabic = arabic
        self.bold = bold
        self.lineSpacing = lineSpacing
        self.natural = natural
        self.wordSpacing = wordSpacing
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
            case "words": wordSpacing = min(max(Double(pair[1]) ?? 1, 0.5), 3)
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
        if abs(wordSpacing - 1) > 0.01 {
            // Wider or narrower spaces between words (about a third of the size is one space).
            let kern = CGFloat(wordSpacing - 1) * size * 0.3
            let nsText = text as NSString
            for index in 0..<nsText.length where nsText.character(at: index) == 0x20 {
                result.addAttribute(.kern, value: kern, range: NSRange(location: index, length: 1))
            }
        }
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

    /// Where each character of `text` is drawn inside `rect` (as `PageRenderer` draws it), for
    /// erasing single letters and writing into a word.
    func characterRects(_ text: String, size: CGFloat, in rect: CGRect) -> [(range: NSRange, rect: CGRect)] {
        let storage = NSTextStorage(attributedString: attributedString(text, size: size, color: .black))
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: rect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var result: [(range: NSRange, rect: CGRect)] = []
        let nsText = text as NSString
        nsText.enumerateSubstrings(in: NSRange(location: 0, length: nsText.length), options: .byComposedCharacterSequences) { _, range, _, _ in
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
            result.append((range, box.offsetBy(dx: rect.minX, dy: rect.minY)))
        }
        return result
    }
}
