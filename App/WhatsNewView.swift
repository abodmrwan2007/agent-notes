import SwiftUI

/// Shows what the app can do and exactly where to find each feature. Opens once after an update
/// that adds features (when `contentVersion` is raised) and from Settings at any time.
struct WhatsNewView: View {
    /// Raise when this list gains entries the person should be told about.
    static let contentVersion = 13
    static let seenKey = "whatsNewSeen"

    @Environment(\.dismiss) private var dismiss

    private struct Entry: Identifiable {
        let id = UUID()
        let symbol: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
    }

    private let entries: [Entry] = [
        Entry(symbol: "character.cursor.ibeam", title: "Fix a letter, 44 handwriting fonts",
              detail: "Erase one letter of beautified handwriting and write it again: it goes back into the word. Write beside a line and the new word joins it. Settings ▸ Space between words evens the gaps. 32 English and 12 Arabic handwriting fonts, and better reading of medical terms and of 4 and y."),
        Entry(symbol: "lasso", title: "A new lasso, smooth curves and colour themes",
              detail: "The lasso now selects handwriting and text together: drag to move, pull a corner to resize, and Copy, Cut, Duplicate, Translate or Delete; tap the page to paste. The eraser also removes beautified text. Hold the pen at the end of a curve for a smooth arc that follows the pen, for mind maps. New colour themes in the pen colours: Neon, Galaxy, Jewels, Metallic and more."),
        Entry(symbol: "wand.and.stars", title: "Your handwriting, neater as you write",
              detail: "Settings ▸ Real-time handwriting beautification. Refine my handwriting keeps your own writing and straightens it onto the line, evens its size and smooths it, in any language. Or choose Handwriting font: 20 real handwriting fonts in English and Arabic, with better reading of b and 6, O and 0, and medical terms."),
        Entry(symbol: "eye.slash", title: "Cover tape for studying",
              detail: "Pick the Tape pen and cover a word, answer or label. Tap the tape with your finger to see what is under it, and tap again to cover it."),
        Entry(symbol: "paintbrush.pointed.fill", title: "24 pens, rulers and a new editor",
              detail: "Tap a pen twice for 24 pens and brushes (rainbow, neon, dashed, glitter, tape…), a big colour grid, thickness, opacity and favourites. On the left: rulers, calculator, recordings, bookmarks, contents, timer and search."),
        Entry(symbol: "translate", title: "Translate beside your notes",
              detail: "Pick Translate and drag across text: the translation appears right next to it, with listen, dictionary and web search. Writing sound and the stabilizer are in the pen's Advanced tab."),
        Entry(symbol: "folder.fill", title: "A new library",
              detail: "Colourful folders, notes with covers, your own photo as a cover, Flashcards at the top, and Dark Mode in the sidebar."),
        Entry(symbol: "pencil.tip.crop.circle", title: "Tools in one bar, more pens",
              detail: "All writing tools now sit in the top bar. Tap the chosen pen again for its types, colours and thickness: ballpoint, fineliner, fountain pen, calligraphy, pencil, crayon, marker, watercolor and brush pen."),
        Entry(symbol: "character.magnify", title: "Circle to Translate",
              detail: "Pick the circle tool beside the lasso and circle a word or sentence, handwritten or printed: translate it, look it up, search the web or your notes, or put a link to it on the page."),
        Entry(symbol: "angle", title: "Circle, protractor and set square",
              detail: "The ruler button now also offers a circle, a protractor and a set square. Move them with one finger, turn with two, and draw along an edge: the line snaps onto it."),
        Entry(symbol: "paintpalette", title: "A whole new look",
              detail: "Colourful shortcuts at the top of the library, real notebook covers in twelve colours (touch and hold ▸ Cover), and a floating pen toolbar: the chosen pen rises and shows its ink. Quick Note starts a notebook with a fresh cover."),
        Entry(symbol: "light.max", title: "Presenting, handwriting calculator",
              detail: "In reading mode, turn on Laser to point at your notes while presenting. Study ▸ Handwriting Calculator works out sums you write. On iPads with Apple Intelligence, Insert ▸ Generate Image…."),
        Entry(symbol: "rectangle.on.rectangle.angled", title: "Flashcards, links, transcripts, versions",
              detail: "Study ▸ Flashcards: decks with spaced review (Hard, Remembered, Easy); save AI cards as a deck. Insert ▸ Link… to another page or a website. Touch and hold a recording to transcribe it. In the library, touch and hold a notebook ▸ Version History…."),
        Entry(symbol: "text.viewfinder", title: "Handwriting to text, translate, scan",
              detail: "Page actions (•••) ▸ Recognize Handwriting turns your writing into text you can translate, look up, hear or put on the page. Insert ▸ Scan Document, Export ▸ Pages as Images or Print, five new papers, audio speed in Tools ▸ Audio, and Remove Background for pictures."),
        Entry(symbol: "heart.text.square", title: "3D heart atlas",
              detail: "Atlas in the sidebar: turn and zoom a 3D heart, tap a part to see its name in Arabic and English, hide parts or make the walls see-through to look at the valves."),
        Entry(symbol: "sparkles", title: "AI study assistant",
              detail: "Tools ▸ AI: summarize a page or the notebook, make flashcards and a quiz, ask questions, or select PDF text and tap Explain. Add your Claude API key in Settings ▸ AI Assistant first."),
        Entry(symbol: "heart.circle", title: "Labelled medical diagrams",
              detail: "Tools ▸ Stickers ▸ Labelled Diagrams: heart, lungs, brain, neuron, eye and cell, with English, Arabic or blank labels to test yourself."),
        Entry(symbol: "mic", title: "Record lectures",
              detail: "Tap Record at the top while you write. In Tools ▸ Audio, turn on Tap writing to hear it, then tap your notes to hear that moment."),
        Entry(symbol: "sidebar.trailing", title: "Tools beside your page",
              detail: "Open a notebook and tap Tools at the top. The calculator, graphing, periodic table, timer and stickers stay open next to the page."),
        Entry(symbol: "heart.text.square", title: "Medical stickers",
              detail: "Insert ▸ Sticker…, or the Stickers tab in Tools: heart, lungs, brain, stethoscope, DNA and more."),
        Entry(symbol: "note.text", title: "Sticky notes in five styles",
              detail: "Insert ▸ Sticky Note: plain, lined, grid, taped or pinned, in seven colours."),
        Entry(symbol: "text.magnifyingglass", title: "Search everything",
              detail: "Search in the sidebar finds words in titles, PDFs and typed text, in Arabic and English."),
        Entry(symbol: "character.textbox", title: "Select and copy PDF text",
              detail: "Choose the Select Text tool and drag across a PDF, then Copy or Where Else?"),
        Entry(symbol: "paintbrush.pointed", title: "Brushes and ruler",
              detail: "The brush button holds fountain pen, monoline, watercolor and crayon. The ruler button shows a ruler on the page."),
        Entry(symbol: "circle.dashed", title: "Perfect shapes",
              detail: "Draw a line, circle or rectangle and keep the pen still for half a second before lifting it."),
        Entry(symbol: "scribble", title: "Scribble to erase",
              detail: "Scribble back and forth over ink to erase it. Undo brings it back."),
        Entry(symbol: "book", title: "Reading mode",
              detail: "Tap Read at the top to hide the tools while you study."),
        Entry(symbol: "lock", title: "Lock, covers and tags",
              detail: "Touch and hold a notebook in the library for Lock…, Cover and Tags…"),
        Entry(symbol: "graduationcap", title: "Study tools",
              detail: "Study in the sidebar: scientific calculator, graphing, periodic table and focus timer.")
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entries) { entry in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: entry.symbol)
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title)
                            .font(.headline)
                        Text(entry.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                    }
                } footer: {
                    Text("You can open this again from Settings.")
                }
            }
            .navigationTitle("What's New")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("whatsNew.done")
                }
            }
        }
    }
}
