import NaturalLanguage
import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

/// The result of the Translate tool, shown beside the marked text: the text that was read, its
/// translation (Apple's on-device translation, iPadOS 18), and quick actions.
struct TranslationBubble: View {
    let request: TranslationRequest
    let onClose: () -> Void
    let onInsert: (String) -> Void
    let onMore: (String) -> Void

    @AppStorage(EditorPrefs.translateFrom) private var from = ""
    @AppStorage(EditorPrefs.translateTo) private var to = "ar"
    @AppStorage(EditorPrefs.translateSpeak) private var speak = "off"
    @AppStorage(EditorPrefs.translateSeconds) private var seconds = 7.0
    @State private var translated: String?
    @State private var failed = false
    @State private var showsDictionary = false
    @State private var showsSystemTranslation = false
    @State private var copied = false

    private var sourceCode: String {
        if !from.isEmpty { return from }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(request.text)
        return recognizer.dominantLanguage?.rawValue ?? "en"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(verbatim: (TranslationLanguage.named(sourceCode)?.flag ?? "🌐") + "  →  " + (TranslationLanguage.named(to)?.flag ?? "🌐"))
                    .font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("translate.close")
            }
            Text(verbatim: request.text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .accessibilityIdentifier("translate.source")
            Divider()
            Group {
                if let translated {
                    Text(verbatim: translated)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("translate.result")
                } else if failed || !Self.canTranslateInPlace {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("This iPad shows translations in Apple's translation window.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button {
                            showsSystemTranslation = true
                        } label: {
                            Label("Translate", systemImage: "translate")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Vivid.teal)
                        .accessibilityIdentifier("translate.system")
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Translating…").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Listen", symbol: "speaker.wave.2.fill", tint: Vivid.orange, id: "translate.listen") {
                        SpeechReader.shared.speak(translated ?? request.text, language: translated == nil ? sourceCode : to)
                    }
                    chip(copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", tint: Vivid.teal, id: "translate.copy") {
                        UIPasteboard.general.string = translated ?? request.text
                        copied = true
                    }
                    chip("Dictionary", symbol: "character.book.closed.fill", tint: Vivid.indigo, id: "translate.dictionary") {
                        showsDictionary = true
                    }
                    chip("Search the Web", symbol: "globe", tint: Vivid.blue, id: "translate.web") {
                        if let url = EditorScreen.webSearchURL(request.text) { UIApplication.shared.open(url) }
                    }
                    chip("Put on Page", symbol: "text.badge.plus", tint: Vivid.green, id: "translate.insert") {
                        onInsert(translated.map { request.text + "\n" + $0 } ?? request.text)
                    }
                    chip("More", symbol: "ellipsis.circle.fill", tint: Vivid.purple, id: "translate.more") {
                        onMore(request.text)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Vivid.teal.opacity(0.5), lineWidth: 1.5))
        .accessibilityIdentifier("translate.bubble")
        .modifier(LiveTranslation(text: request.text, from: from, to: to) { result in
            translated = result
            if speak == "target" { SpeechReader.shared.speak(result, language: to) }
        } onFailure: {
            failed = true
        })
        .modifier(SystemTranslationSheet(isPresented: $showsSystemTranslation, text: request.text))
        .sheet(isPresented: $showsDictionary) {
            DictionaryView(term: request.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        .task(id: request.id) {
            if speak == "source" { SpeechReader.shared.speak(request.text, language: sourceCode) }
            guard seconds < 16 else { return }
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled, !showsDictionary, !showsSystemTranslation { onClose() }
        }
    }

    static var canTranslateInPlace: Bool {
        #if DEBUG
        // UI tests: the simulator would stop at iPadOS's language download prompt.
        if ProcessInfo.processInfo.arguments.contains("-uiTestNoTranslation") { return false }
        #endif
        #if canImport(Translation)
        if #available(iOS 18.0, *) { return true }
        #endif
        return false
    }

    private func chip(_ title: LocalizedStringKey, symbol: String, tint: Color, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(tint.gradient))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(id)
    }
}

/// Runs the translation in place where iPadOS supports it (18 and later).
private struct LiveTranslation: ViewModifier {
    let text: String
    let from: String
    let to: String
    let onResult: (String) -> Void
    let onFailure: () -> Void

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *), TranslationBubble.canTranslateInPlace {
            content.modifier(SessionTranslation(text: text, from: from, to: to, onResult: onResult, onFailure: onFailure))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(Translation)
@available(iOS 18.0, *)
private struct SessionTranslation: ViewModifier {
    let text: String
    let from: String
    let to: String
    let onResult: (String) -> Void
    let onFailure: () -> Void

    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .translationTask(configuration) { session in
                do {
                    let response = try await session.translate(text)
                    await MainActor.run { onResult(response.targetText) }
                } catch {
                    await MainActor.run { onFailure() }
                }
            }
            .onAppear {
                configuration = TranslationSession.Configuration(
                    source: from.isEmpty ? nil : Locale.Language(identifier: from),
                    target: Locale.Language(identifier: to))
            }
    }
}
#endif

/// Apple's translation window (iPadOS 17.4 and later), for iPads without in-place translation.
private struct SystemTranslationSheet: ViewModifier {
    @Binding var isPresented: Bool
    let text: String

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: $isPresented, text: text)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
