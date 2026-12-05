import CoreText
import SwiftUI
import UIKit

/// Handwriting fonts bundled with the app (SIL Open Font License, see third_party/fonts) for
/// "real-time handwriting beautification": your writing is replaced by neat handwriting.
enum HandwritingFont: String, CaseIterable, Identifiable {
    case typed
    case courgette
    case caveat
    case kalam
    case patrickhand
    case dancingscript
    case arefruqaa
    case amiri
    case lateef
    case reemkufi

    var id: String { rawValue }

    var isArabic: Bool { [.arefruqaa, .amiri, .lateef, .reemkufi].contains(self) }

    static let latin: [HandwritingFont] = [.courgette, .caveat, .kalam, .patrickhand, .dancingscript, .typed]
    static let arabic: [HandwritingFont] = [.arefruqaa, .amiri, .lateef, .reemkufi, .typed]

    /// Font names are proper names and stay the same in every language.
    var displayName: String {
        switch self {
        case .typed: return ""
        case .courgette: return "Courgette"
        case .caveat: return "Caveat"
        case .kalam: return "Kalam"
        case .patrickhand: return "Patrick Hand"
        case .dancingscript: return "Dancing Script"
        case .arefruqaa: return "Aref Ruqaa"
        case .amiri: return "Amiri"
        case .lateef: return "Lateef"
        case .reemkufi: return "Reem Kufi"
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
        return UIFont(name: name, size: size)
    }
}

/// How converted handwriting looks: stored in a text box's `textStyle`.
struct HandwritingStyle: Equatable {
    var latin: HandwritingFont = .courgette
    var arabic: HandwritingFont = .arefruqaa
    /// "Dynamic thickness": a little heavier, like pressing harder.
    var bold = false
    var lineSpacing: Double = 1

    var encoded: String {
        "latin=\(latin.rawValue);arabic=\(arabic.rawValue);bold=\(bold ? 1 : 0);spacing=\(lineSpacing)"
    }

    init(latin: HandwritingFont = .courgette, arabic: HandwritingFont = .arefruqaa, bold: Bool = false, lineSpacing: Double = 1) {
        self.latin = latin
        self.arabic = arabic
        self.bold = bold
        self.lineSpacing = lineSpacing
    }

    init?(encoded: String?) {
        guard let encoded, !encoded.isEmpty else { return nil }
        for part in encoded.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "latin": latin = HandwritingFont(rawValue: pair[1]) ?? .courgette
            case "arabic": arabic = HandwritingFont(rawValue: pair[1]) ?? .arefruqaa
            case "bold": bold = pair[1] == "1"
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
}
