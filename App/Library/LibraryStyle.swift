import SwiftUI
import UIKit

/// Pictures chosen from Photos as notebook covers, kept beside the library.
enum CoverPhotos {
    static let marker = "photo"

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("CoverPhotos", isDirectory: true)
    }

    static func url(for id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString + ".jpg")
    }

    static func save(_ data: Data, for id: UUID) throws {
        guard let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1400 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try jpeg.write(to: url(for: id), options: .atomic)
    }

    static func image(for id: UUID) -> UIImage? {
        UIImage(contentsOfFile: url(for: id).path)
    }
}

/// The colour of each folder (chosen by the person; a pleasant default otherwise).
enum FolderColors {
    private static let key = "folderColors"

    static let choices: [(raw: String, color: Color)] = [
        ("blue", Vivid.blue), ("sky", Color(red: 0.45, green: 0.78, blue: 0.98)),
        ("pink", Color(red: 0.96, green: 0.55, blue: 0.62)), ("red", Color(red: 0.93, green: 0.33, blue: 0.22)),
        ("yellow", Color(red: 0.98, green: 0.86, blue: 0.20)), ("green", Vivid.green),
        ("purple", Vivid.purple), ("orange", Vivid.orange), ("gray", Color(white: 0.62))
    ]

    static func name(_ raw: String) -> LocalizedStringKey {
        switch raw {
        case "blue": return "Blue"
        case "sky": return "Sky"
        case "pink": return "Pink"
        case "red": return "Red"
        case "yellow": return "Yellow"
        case "green": return "Green"
        case "purple": return "Purple"
        case "orange": return "Orange"
        default: return "Gray"
        }
    }

    static func color(for id: String) -> Color {
        let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if let raw = stored[id], let choice = choices.first(where: { $0.raw == raw }) { return choice.color }
        let hash = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return choices[hash % choices.count].color
    }

    static func set(_ raw: String, for id: String) {
        var stored = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        stored[id] = raw
        UserDefaults.standard.set(stored, forKey: key)
    }
}

/// Backgrounds for the library screen, chosen in Settings.
enum LibraryBackground: String, CaseIterable, Identifiable {
    case dawn
    case ocean
    case blossom
    case mint
    case plain

    static let storageKey = "libraryBackground"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .dawn: return "Dawn"
        case .ocean: return "Ocean"
        case .blossom: return "Blossom"
        case .mint: return "Mint"
        case .plain: return "Plain"
        }
    }

    var colors: [Color] {
        switch self {
        case .dawn: return [Color(red: 0.80, green: 0.90, blue: 1.0), Color(red: 0.97, green: 0.90, blue: 0.97), Color(red: 1.0, green: 0.95, blue: 0.86)]
        case .ocean: return [Color(red: 0.70, green: 0.86, blue: 1.0), Color(red: 0.78, green: 0.95, blue: 0.97)]
        case .blossom: return [Color(red: 1.0, green: 0.86, blue: 0.92), Color(red: 0.93, green: 0.88, blue: 1.0)]
        case .mint: return [Color(red: 0.82, green: 0.97, blue: 0.90), Color(red: 0.90, green: 0.96, blue: 1.0)]
        case .plain: return [Color(uiColor: .systemGroupedBackground)]
        }
    }

    static var current: LibraryBackground {
        UserDefaults.standard.string(forKey: storageKey).flatMap(LibraryBackground.init(rawValue:)) ?? .dawn
    }
}

/// The soft background behind the library (dark mode keeps it dark).
struct LibraryBackdrop: View {
    @AppStorage(LibraryBackground.storageKey) private var raw = LibraryBackground.dawn.rawValue
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let style = LibraryBackground(rawValue: raw) ?? .dawn
        Group {
            if colorScheme == .dark || style == .plain {
                Color(uiColor: .systemGroupedBackground)
            } else {
                LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .ignoresSafeArea()
    }
}

/// A coloured folder like a real paper folder.
struct FolderIcon: View {
    let color: Color

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.55))
                .frame(height: 58)
                .offset(y: -8)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color.opacity(0.55))
                .frame(width: 30, height: 12)
                .offset(x: -18, y: -62)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.85), color], startPoint: .top, endPoint: .bottom))
                .frame(height: 54)
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.25)).frame(height: 1).padding(.top, 6).padding(.horizontal, 6)
                }
        }
        .frame(width: 76, height: 72)
        .shadow(color: color.opacity(0.35), radius: 6, y: 4)
    }
}
