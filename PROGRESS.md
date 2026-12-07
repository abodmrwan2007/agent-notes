# Progress and remaining work

Last updated: 2026-11-22. Update this file at the end of every working session.

## Lasso for ink and text, arcs, colour themes, letter editing, 44 fonts (2026-12-07) — `playground-21`

- Lasso (`EditorCanvasController` "Lasso selection", `SelectionOverlay.swift`): the app draws the
  lasso (PencilKit's lasso is off); a loop selects strokes mostly inside (`InkGeometry.lassoContains`)
  and unlocked objects whose centre is inside (so beautified text is included); a straight drag
  selects a rectangle. Box with marching ants and corner handles: drag to move, corner to scale
  uniformly; menu Copy / Cut / Duplicate / Translate / Delete; a tap with the lasso offers Paste
  (`InkClipboard`, in-memory; images only paste into their own notebook; ink also goes to the
  system pasteboard as a picture). Ink and object changes in one event = one undo step.
- Eraser: removes only the letters of beautified text it touches (TextKit character rects,
  `HandwritingStyle.characterRects`); writing on/beside a beautified line inserts into it
  (`EditorModel.insertRecognizedText`: nearest letter edge; outside the text = new word + space),
  then `TextRecognizer.polish` re-cleans the line (so "6"+"one" → "bone").
- Hold-to-correct arcs: `RecognizedShape.arc(from:to:bulge:)`, `InkGeometry.arcFit` (one bulge
  side, length within 0.8–1.25 of the ideal arc, mean error ≤ max(3.5, 4.5% chord)); while held
  the end follows the pen keeping the bulge. Core tests.
- Colour themes (`ColorTheme`): Neon, Candy, Pastel, Ocean, Sunset, Forest, Galaxy, Jewels,
  Metallic, Earth above the grid.
- Fonts: +17 Latin, +7 Arabic (32 + 12, ~9 MB in Fonts.xcassets; Pangolin dropped for size).
- Word spacing (`beautify.wordSpacing`): kerning on spaces in fonts; refine mode evens word gaps
  (`HandwritingRefiner.spaceWords`, first-written word anchored).
- Recognition: `TermCorrector` (Damerau ≤1, ≤2 for 8+ letters, unique match, unknown words only)
  over ~550 terms; 4↔y, 9↔q/g, 2↔z look-alikes; Vision retried without language correction.

## Refine my own handwriting, 20 handwriting fonts, sharper recognition (2026-12-06) — `playground-20`

- Owner asked to focus on real-time beautification for students and medical students, like Apple
  Pencil's Smart Script, with better b/6 and letter/digit recognition and fonts that look hand-written.
- New mode setting (`beautify.mode`): **Refine my handwriting** (default) keeps the writer's own
  strokes: after the pause, each line (`HandwritingRefiner.lines`, writing order) is deskewed from a
  lower-envelope regression (±20°), its letter body scaled to half the chosen size (0.6–1.8×), its
  baseline snapped to the nearest ruled line by snap strength, and smoothed — one undo step, any
  language, no recognition. **Handwriting font** is the playground-19 conversion.
- Recognition: Vision gets `customWords` (`StudyVocabulary`: ~400 medical/science terms); each line's
  top-3 candidates are scored with confidence + dictionary/vocabulary hits (UITextChecker, en/ar);
  then `HandwritingDisambiguator` fixes look-alikes by word context (6one→bone, 1O0→100, 2O%→20%,
  S0ME→SOME) while keeping B12, T3, H2O, C6H12O6, 5mg, 120mmHg. Core tests for both.
- Fonts: removed Amiri, Lateef, Reem Kufi (looked typed). Now 15 Latin (Caveat default, Kalam, Patrick
  Hand, Indie Flower, Shadows Into Light, Gloria Hallelujah, Architects Daughter, Covered By Your Grace,
  Reenie Beanie, Nothing You Could Do, Homemade Apple [Apache 2.0], Cedarville Cursive, Zeyada, Dancing
  Script, Courgette) and 5 Arabic (Aref Ruqaa, Marhey, Alkalami, Vibes, Blaka); ~2.6 MB. Settings show a
  gallery of previews; "Natural variation" jitters Latin glyph baseline/size (deterministic). Unknown
  stored fonts fall back to the defaults.
- Cover tape (owner asked for Freenotes' cover-and-tap): Tape pen strokes are drawn at alpha 0.97;
  a finger tap on one (tap recogniser + the live-ink handler, deduplicated) sets it to 0.14
  (revealed) and back. Identified by opacity (PencilKit's stored point size is not the tool width).
  Saved, not an undo step; tape is excluded from handwriting refinement.
Verified in CI run 47682408223: all 20 UI tests and core tests pass; screenshots show uphill strokes
straightened onto ruled lines, the font gallery, "6one"→"bone" with B12 kept, and tape covered then
revealed. Not verified: real Pencil handwriting refinement and Vision accuracy on a device.

## Real-time handwriting beautification; shapes adjust while held (2026-12-05) — `playground-19`

- The owner meant Freenotes' "real-time handwriting beautification" (screenshots): writing becomes
  neat handwriting in a handwriting font, on the lines. Built on the handwriting-to-text pipeline:
  Vision reads the pen strokes written since the last pause; a text box with `textStyle`
  (`HandwritingStyle`: Latin font, Arabic font via font cascade, heavier stroke, line spacing) replaces
  them, snapped onto ruled lines (`TemplateGeometry`) by strength; size unified or from the writing.
  Language: "English and Arabic" or any language Vision reports on the device.
- Fonts (SIL OFL 1.1, downloaded from github.com/google/fonts, ~2.2 MB, `App/Resources/Fonts.xcassets`,
  licences in `third_party/fonts`, listed in Acknowledgements): Courgette, Caveat, Kalam, Patrick
  Hand, Dancing Script, Aref Ruqaa, Amiri, Lateef, Reem Kufi. Registered at runtime from data
  assets (works in Swift Playgrounds; build_playground.py copies the catalogue).
- `PageObject.textStyle` is a new optional field; old files decode unchanged; old app versions show
  the text in the system font.
- Shapes: after the correction, moving without lifting resizes/turns the shape (line end follows the
  pen) — `InkGeometry.adjustedOutline`, with core tests. It no longer reverts to freehand.
Verified in CI run 47555278315: all tests pass; screenshots show Courgette + Aref Ruqaa in one line on
a ruled line, and the settings with a live preview. Not verified: reading of real handwriting, and
resizing a shape by hand (XCUITest cannot keep dragging after a hold).

## Hold time, dashed translate outline, handwriting to text (2026-12-05) — `playground-18`

- Shape correction waits the hold time chosen in Settings (`shapeHoldDuration`, 0.3–2.5 s,
  default 1.0).
- Translate tool: the Pencil no longer leaves ink; a moving dashed outline (rectangle from the start
  point, or the freehand path, per the tool's option) is drawn as a layer on the page and removed
  after the text is read.
- Handwriting to text (`App/Editor/InkToText.swift`; off by default): pen strokes (ordinary pens,
  not highlighter or effect pens) written since the last pause are read with Vision in the chosen
  language(s) — English, Arabic, or both mixed — after the pause (0.5–4 s), and replaced by a text
  box in the same place and colour. Removal of the strokes and the new text box are one Undo step.
  On-device only; nothing to download. If Vision on the iPad has no Arabic, Settings says so and
  only English is read.
- Settings rows (`WritingAssistSettings`) appear in Settings, Editor Settings and the pen panel.
Verified in CI run 47516258945 (simulator): all UI tests pass, including hold time 0.5 s, the
translate outline, and handwriting-to-text plumbing (conversion, placement, one-step Undo) with a
fixed Debug recognition result. Not verified: how well Vision reads real Arabic and English
handwriting — needs the owner's handwriting on a device.

## Live pen ink and hold-to-correct with the pen down (2026-12-04) — `playground-17`

Owner's acceptance criteria: the ink shown while writing must be the ink that stays (neon glow
behind the tip, rainbow changing as you write), and a shape must be corrected after a 1-second rest
while the pen is still on the screen.

Stroke path before this change: PencilKit drew a plain line while the pen moved; after the lift
`canvasViewDrawingDidChange` replaced it with `PenEffects` strokes on the next run-loop turn, and the
hold correction was decided after the lift from the stroke's timestamps (`InkRefiner`).

Now (`App/Editor/LiveInk.swift`, "Live ink" extension in `EditorCanvasController.swift`):
- A passive gesture recognizer on the editor reads every pen sample (coalesced touches, pressure,
  tilt) without taking part in the touch. `BrushSpec` (pen, colour+opacity, width, effect, seed) is
  fixed at touch-down; `LiveInkBuilder` turns spec + samples into PencilKit strokes — the same
  function for the live preview and for the saved strokes.
- Effect pens: PencilKit's drawing gesture is off while one is chosen, the Pencil cannot scroll
  (fingers still scroll/zoom). The active stroke is shown in a non-interactive PencilKit canvas inside
  the page (moves with scroll and zoom). On lift the same strokes are added to the page as one undo
  step; the preview is removed in `canvasViewDidFinishRendering` (no blink or double ink).
- `PenEffects` made stable while drawing: rainbow/gradient colour by distance on the paper, dash
  length from the pen width, glitter sparkles seeded by stroke and position; taps leave a dot.
- Hold to correct (option "hold to draw shapes"): a common-mode `Timer` restarts when the pen moves
  more than 6 pt and fires 1.0 s after it rests, with no new events needed. Recognised shapes (line,
  circle, ellipse, axis-aligned rectangle, new triangle; at least 24 pt) replace the ink at once;
  PencilKit's own stroke is cancelled and the app owns the ink. Moving 12 pt away returns to the
  hand-drawn stroke. Lift before 1 s keeps the hand-drawn stroke. The after-lift hold correction was
  removed. Touch cancel, tool or mode change cancel the timer.
- Saving is unchanged: the per-page debounced autosave runs on lift, never on move.
- Pen panel: pen/highlighter/eraser switch and favourite in the header; cards and a large preview
  drawn by `LiveInkBuilder` in the current colour, thickness and opacity.
Verified in CI (simulator, finger drawing, run 47205096756): live neon/rainbow/glitter/dashed/
double-line strokes match the preview ("match yes"), one neon stroke = one undo, a tap with the
dotted pen leaves a dot, held straight stroke corrected while down, 0.5 s hold stays freehand, option
off stays freehand, Arabic RTL and landscape panel. Core tests for triangles and small marks pass.
Not verified (needs Apple Pencil on a device): pressure/tilt look, palm rejection, how the glow looks
while moving fast, circles and rectangles drawn by hand (the simulator only drags straight lines).

## CollaNote-style rebuild of the editor and library (2026-12-02) — `playground-16`

The owner sent CollaNote screenshots (editor, pen picker, eraser, translate, rulers, calculator,
timer, search, bookmarks, contents, toolbar customizer, library, planners) and asked to match its
features and layout, and to drop the side extras (AI assistant, 3D heart, study screens). Original
artwork and code; CollaNote's assets and brand were not copied.
- Editor top bar: back, ≡ menu (rename, page actions, reading mode, side tools, finger drawing,
  customize toolbar), undo/redo, the tool bar, Insert (+, with Add Page), Export, page thumbnails.
- Tool bar (reorder/hide in Customize Toolbar, stored in `toolbar.items`): pens and brushes,
  highlighter, eraser, lasso, text tool, select PDF text, stickers, translate, hand/pen, image,
  shapes, laser pen, record (hidden by default).
- Pens: 20 pens + 4 highlighters (`PenStyle`). Native inks; dashed, dotted, rainbow, neon,
  double-line, gradient, glitter and straight highlighter are rebuilt from the stroke when the pen
  lifts (`PenEffects`). No reed pen: the CI SDK has no reed ink. Pen popover: Basic (pen cards with
  sample strokes, 84-colour grid + custom, thickness, opacity, Add to Favorites) and Advanced
  (stabilizer = existing post-lift smoothing, hold-to-snap, writing sound, scribble to erase).
  Favourite pens float on the right edge of the page.
- Writing sound: filtered noise generated live (no audio files), loudness follows pen speed; off by
  default.
- Left rail: finger drawing, rulers popover (ruler / circle / set square / protractor, rotation,
  colour, clear/frosted; strokes snap to edges after lifting), calculator panel (handwriting +
  scientific, draggable), record, recordings, bookmarks, PDF contents (outline), countdown timer +
  focus timer, search in this notebook (PDF text; handwriting read with Vision on demand), reading
  mode, editor settings.
- Translate tool: drag across (or draw around) text; Vision reads it and the translation shows in a
  bubble beside it (iPadOS 18 `TranslationSession`; older iPadOS gets Apple's translation window),
  with listen, copy, dictionary, web search, put on page. Options: languages, read aloud, how long
  the result stays.
- Library: logo sidebar (Home, Search, Favorites, Recents, Trash, coloured folders, tags, Settings,
  Dark Mode switch), Notes/Flashcards switch, header with add/sort/grid-list, folder cards with
  colours, notes with covers and a star, photo covers, floating new/quick-note/import buttons,
  library backgrounds and appearance in Settings.
- Hidden, code kept: AI assistant, atlas, study home, community. Their UI tests were removed.
Status: CI run 47091655616 built the app; 13 of 14 UI tests passed (test5 failed once on a submenu
timing; it passed in run 47069698084). Screenshots checked: pen popover, pens drawn (rainbow, dashed,
neon, double-line), rulers, calculator, translate bubble, library. Known: the simulator stops at
iPadOS's language download prompt, so UI tests use `-uiTestNoTranslation`; in-place translation itself
is not verified. The Dark Mode switch was not flipped by the test tap (row tapped, not the switch);
check on device. Not seen on a device yet.

## One tool bar, more pens, rulers, Circle to Translate (2026-11-22) — `playground-15`

The owner asked for: a strong, colourful theme everywhere; the tools inside the top bar as one
strip, CollaNote-style (tap the pen again to change pen type and colour, no separate options
strip); more rulers (circle, protractor, set square); circling text to translate, look it up, search
it or link it; more pen types with proper drawings.
- Editor: a single top bar (back, thumbnails, title, undo/redo · tools · record, read, insert, add
  page, page actions, export, panel). The second toolbar strip is gone. Page actions now also hold
  "Draw with finger". The page number is a pill over the bottom corner of the page.
- Pens: five slots (Pen, Fountain Pen, Pencil, Highlighter, Brushes) with nine types — ballpoint,
  fineliner, fountain pen, calligraphy, pencil, crayon, marker, watercolor, brush pen. All are
  native PencilKit inks (some types share an ink and differ in starting width). Tapping the chosen
  pen again opens a popover: pen types (drawn), stroke preview, thickness, 14 colours + custom.
  Eraser options are in a popover too.
- Text selection and object actions moved to a floating bar over the top of the page, shown only
  for those tools; lasso, Circle to Translate and the guides show a short hint there.
- Rulers menu: PencilKit's ruler, plus this app's circle, protractor and set square
  (`App/Editor/DrawingGuides.swift`). They float over the pages in screen space: one finger moves,
  two turn, pinch resizes. A stroke with ≥75% of its points within 24 pt of an edge is laid onto
  that edge when the pen lifts (not live while drawing).
- Circle to Translate (tool after the lasso): the circle stroke is removed, the circled area is
  rendered and read with on-device Vision (handwriting and print), and the text tools sheet opens
  with Translate, Look Up, Read Aloud, Search the Web (opens a Google search only when tapped),
  Search My Notes, Put Link on Page (link placed under the circled area) and Explain.
- Colour: every bar icon has its own colour, rainbow hairline under the top bar, coloured side panel
  tabs and tool badges, coloured Settings rows, gradient library section header, coloured buttons in
  the text tools sheet.
- UI tests measure the text-selection drag from the top bar instead of fixed screen fractions, and
  cover the pen popover, all four guides and Circle to Translate.
Status: CI run 45069334609 (commit 3886f7a) built the app and passed all UI tests. Screenshots
checked: one-bar editor, Brushes popover (types, preview, thickness, colours), circle/protractor/set
square guides, Circle to Translate reading "Cardiology lecture 3" from the PDF heading. Not seen on
a device yet. Ruler snapping and Circle to
Translate need a real Pencil test (the simulator draws with a finger along straight lines only).

## Visual redesign (2026-11-22) — `playground-14`

The owner said the app looked plain and primitive ("make it amazing, like CollaNote"). Visual-only
pass, no behaviour changes, original design (no copied assets):
- Library: accent-tinted background, four gradient quick-action tiles (Quick Note with a random
  cover, Import Files, Study Tools, 3D Heart), "Notebooks" header with count, notebook-shaped
  covers (12 gradients with patterns, binding, elastic band, title label), first-page cards drawn
  as a stack of paper, PDF and favourite badges.
- Sidebar and Study list: coloured icon badges.
- Editor: material top bar with round icons and capsule chips; floating rounded pen toolbar where
  writing tools are drawn as pens that rise when chosen and show the current ink; larger colour
  swatches; thickness slider tinted with the ink; rounded page thumbnails with a numbered pill.
- Text-selection toolbar: Translate is icon-only so Explain stays on screen (the wider buttons had
  pushed it off — caught by the AI UI test).
Sim-verified from CI screenshots (library, editor, PDF selection). Not seen on a device yet.

## CollaNote-style features (2026-11-21/22) — `playground-13`

Gap list from CollaNote's official site and App Store page. Built (CI run 44954722225, app builds,
screenshots inspected):
- Text recognition (Vision) of handwriting or the whole page; recognized the fixture PDF in English
  and Arabic. Text tools sheet: put on page, copy, Apple Translation sheet (iPadOS 17.4+), system
  dictionary, read aloud (AVSpeechSynthesizer). Also from a PDF text selection.
- Document scanner (VisionKit), Remove Background (Vision foreground mask), export pages as PNG,
  print, audio speed 0.5–3×, five new papers (unit-tested), links to pages or websites (PageObject
  `link`, unit-tested; opens in reading mode or via Open Link), lecture transcription (Speech),
  flashcard decks with Leitner spaced review (unit-tested; TSV/CSV import/export; AI cards saved as
  a deck), translator, handwriting calculator (Vision + MathExpression), laser pointer in reading
  mode, Image Playground insertion (Apple Intelligence devices only), version history (copy on close,
  15 kept, restore keeps the current state as a version).
- Sim-verified in screenshots: recognition, flashcards, links, version history, handwriting
  calculator screen, laser. Not tried on a device: scanner, Remove Background, transcription,
  translation sheet, image generation, printing (simulator lacks camera/models).
- Not possible yet: real-time collaboration, community, iCloud sync (need a backend/accounts or
  iCloud entitlements Swift Playgrounds lacks); Word/PowerPoint import (no on-device converter);
  Apple Pencil Pro tool wheel (needs a real Pencil Pro to build and test).

## 3D heart atlas (2026-11-19) — `playground-12`

BodyParts3D meshes (CC BY-SA 2.1 JP per the OBJ headers; site says CC BY 4.0, the stricter is
followed), 20 parts, ~97k triangles, built by `tools/build_heart_model.py` (archives not in the
repo). SceneKit viewer: rotate, zoom, tap to name (EN/AR), show/hide, isolate, see-through walls.

## Honest status

| Item | Status |
| --- | --- |
| Milestone A source code | Written and compiling |
| App build (Xcode 16.4, iPad simulator, Debug) | **Passes in CI**, 0 errors (latest run 43751306864, 2026-11-15) |
| Core unit tests | **All core tests pass** in CI on Linux (Swift 6.0) |
| UI smoke tests on an iPad Pro simulator | **12 tests pass** in CI; 60 screenshots, the new ones inspected by eye |
| Static checks (`python tools/check_strings.py`) | Pass |
| Physical iPad run | Owner ran the Swift Playgrounds build `playground-1` (Milestone A) on their iPad on 2026-11-10 and reported no errors. No detailed per-feature report yet |
| Apple Pencil test | **Never executed** (the simulator has no Pencil; tests draw with a finger) |
| PDF import with a real PDF | Sim-verified with a generated fixture PDF (import path, text layer, rotated page). The file picker itself and real lecture PDFs are untested |

Repository: private, `github.com/abodmrwan2007/agent-notes`. CI: `.github/workflows/ci.yml`
(core tests and static checks on Linux, then build + UI tests on macOS). Documentation-only pushes
skip CI.

## What the simulator run proved (inspected screenshots, 2026-11-10)

- Launch into an empty library; create a ruled notebook; editor opens.
- Finger strokes render; undo and redo work; thumbnails update after autosave.
- Add a second page (grid template); page indicator follows.
- Close to library: cover shows the ink and page count.
- Terminate and relaunch: notebook, both pages and ink are intact.
- Write, wait 2 s, kill the process with the editor open, relaunch: the stroke survived, and the
  library cover is up to date.
- Flattened PDF export completes and the share sheet shows a 127 KB PDF.
- Arabic launch: right-to-left layout, translated labels, localized date.

## Milestone B, part 1: study tools (2026-11-10)

The Study area now has four working tools and a panel with favorites, reorder and remove/restore:

- **Scientific calculator**: `MathExpression` in the core package is a hand-written recursive-descent
  parser and evaluator (no `NSExpression`, no dynamic code). Degrees/radians, exact values at
  multiples of 90 degrees, Arabic-Indic digits, implicit multiplication, typed errors.
- **Graphing calculator**: `GraphSampler` cuts curves at poles (midpoint test) and extends each
  branch by bisection to the window edge or the domain edge.
- **Periodic table**: 118 elements, computed group/period/layout, bilingual names, search, detail.
  **The data set is unreviewed** (typed by hand); the screen states this. Validate against
  IUPAC/PubChem and review the Arabic names before release.
- **Focus timer**: `FocusTimer` is defined by absolute dates, so it stays correct across
  backgrounding and relaunch. Optional phase-end notification, requested only when switched on.

Simulator run proved: calculator results for 2+3×4, sin(30) in degrees, 2^10 and the 1÷0 error;
graph renders sin(x) and 1/x with both branches reaching the window edges and no line through the
pole; periodic table layout in English and Arabic, element detail sheet; timer counts down.

Not exercised by any test: graph pan/pinch, typing a custom formula, panel swipe/reorder gestures,
timer notification, timer behaviour across a real background/relaunch (unit-tested logic only).

Found in screenshots and fixed: 1/x branches stopping short of the window edge; a possible false
line through a pole at some window sizes; a large blank area above the periodic table; the table
opening on its right end in Arabic; axis labels clipped at the plot edge.

## AI study assistant (2026-11-17) — done, Sim-verified with canned answers (`playground-11`)

- Provider: Claude over HTTPS (`api.anthropic.com/v1/messages`, API version `2026-10-21`; no Swift
  SDK exists). Model chosen in Settings ▸ AI Assistant: Opus 5.5 (default), Sonnet 5.5, Haiku 5.5.
  Opus/Sonnet requests carry server-side refusal fallback (`fallbacks: "default"`, beta header).
- Key: the owner's own key, pasted in Settings, kept in the Keychain (this device only). Temporary
  exception recorded as D12 in docs/DECISIONS.md; must move to a server before anyone else uses it.
  Daily request limit (default 20) counted on the device.
- Side panel ▸ AI tab: Summarize, Flashcards & quiz (structured JSON output, flip cards and
  multiple choice), Ask (follow-up conversation), Explain for selected PDF text (sends the page the
  text was selected on). Scope: this page or up to 20 pages. Answer language Arabic (with English
  terms) or English. Pages are sent as JPEG pictures plus extracted/typed text, so handwriting is
  read. Answers can be added to the notebook as new pages (text boxes split across pages).
- Core: `StudyAssistant.swift` (request bodies, prompts, response parsing, study-set decoding, daily
  usage), unit-tested on Linux. App: `App/AI/` (Keychain, service, panel, settings).
- CI run 44100625437: all UI tests pass; screenshots 70–76 inspected. The UI test uses
  `-uiTestAIMock` (Debug only, canned answers). **No real Claude request has been made yet**: that
  needs the owner's key. Answer quality, real latency and cost are unverified.

## Labelled medical diagrams (2026-11-16) — done, Sim-verified (`playground-10`)

- Six original SVG diagrams in `App/Resources/Diagrams.xcassets` (heart interior, respiratory
  system, brain lobes, neuron, eye cross-section, animal cell) plus `diagram-labels.dataset/labels.json`
  (bilingual names, anchor points, side).
- Layout (`DiagramLayout` in AgentNotesCore, unit-tested) keeps labels in their anchor order with
  fixed spacing and inside the artwork height. Rendering (`App/Stickers/MedicalDiagrams.swift`)
  draws leader lines, dots and labels in English, Arabic (RTL) or empty boxes for self-testing.
- Tools ▸ Stickers ▸ Labelled Diagrams (and Insert ▸ Sticker…). Large pictures are shrunk to fit
  the page. Listed in What's New (content version 2).
- CI run 43966048930: all UI tests pass; screenshots 60–68 inspected (all six diagrams, all three
  label modes). Limits: simplified drawings, not to scale, no medical review; not tried on a device.

## Discoverability, Twemoji stickers, sticky-note styles, lecture audio (2026-11-15) — done

Owner feedback: on `playground-8` they saw no new features (they were hidden behind unlabeled
icons) and found the hand-drawn stickers poor. Response:

- **Labelled top-bar buttons** (Record, Read, Insert, Tools) and a **What's New** sheet that opens once
  after an update and lists every feature with exactly where to find it (Settings ▸ What's New).
- **Twemoji stickers**: 46 SVGs (26 medical, 20 study) from jdecked/twemoji v16.0.1, CC BY 4.0,
  downloaded with the owner's approval, vector asset catalog, attribution in the sticker panel and
  Settings ▸ Acknowledgements (`third_party/twemoji/`). The old hand-drawn pictorial stickers were
  removed from the picker; the six banners remain (and now fit on one line).
- **Sticky notes in five styles** (plain, lined, grid, taped, pinned), seven colours, soft shadow.
  Document format **v4** (`noteStyle`).
- **Lecture audio**: Record in the top bar while writing; recordings are saved in the notebook
  (`audio/`, format **v5** `recordings`); Audio tab in the side panel (play, pause, progress, delete);
  "Tap writing to hear it" plays from 3 s before the tapped stroke was written (stroke creation
  dates, `AudioTimeline` unit-tested). Recording stops (and is saved) when the app leaves the
  foreground or audio is interrupted; no background recording yet.

CI run 43751306864: build, 12 UI tests, core tests all pass. Verified in screenshots: What's New,
labelled buttons, Twemoji grid, stickers on the page, pinned sticky note with Arabic text, a 10-second
recording saved and listed, tapping the stroke written during it started playback (progress bar).
The CI Mac has no real microphone, so the recorded audio itself is not checked.

## Side panel, brushes, ruler, reading mode, stickers, lock, covers, colour (2026-11-15) — done

The repository was made **public** on 2026-11-15 at the owner's request, after a scan found no
secrets or personal data in any file or commit; this restored free GitHub Actions minutes (the
private quota had run out). CI run 43706433953: build, 10 UI tests, core tests all pass.

Sim-verified with screenshots 45–52: side panel beside the page (Tools and Stickers tabs; the
compact calculator; "Insert into Page" put "12×3 = 36" on the page as text); stickers inserted
from the panel; watercolor brush; PencilKit ruler on the current page; reading mode hides the
toolbars; coral notebook cover; locking asks the system for the iPad passcode and does not lock when
left unauthenticated; purple interface colour. Layout fixes found in screenshots: the toolbar now
scrolls sideways instead of clipping its first button when the panel is open; calculator keys stay
on one line in the panel.

Lock scope (also stated in code): stops opening, previewing (library cover) and searching a locked
notebook inside the app; not separate encryption.

Reference inventory: docs/REFERENCE_FEATURES.md (CollaNote rows from the owner's screenshots;
Goodnotes / Notability / Freenotes / Notion rows from general knowledge, unverified).

## Milestone B, part 5: scribble erase, Apple Pencil, planner, backgrounds (2026-11-15) — done

CI run 43695433516: build, 8 UI tests, core tests all pass. Planner screenshot (42) inspected.

- **Scribble to erase** (`InkGeometry.isScribble`, `InkRefiner.scribbleErase`): five or more
  back-and-forth passes across ink erase the strokes whose centre lies under the scribble; a notice
  "Erased N strokes" offers Undo. A scribble over empty paper stays ink. The detector counts a
  reversal only when the pen travels back ≥ 35% of the scribble's width, so cursive loops, W/M,
  N/Z shapes and small jitter are not scribbles (unit-tested, and simulated before CI).
  Setting: on by default.
- **Apple Pencil**: double-tap follows the system preference (switch to eraser / previous tool;
  "show palette" does nothing because there is no floating palette yet); squeeze (Pencil Pro,
  iPadOS 17.5+) returns to the previous tool; hover shows a ring at the tip with the pen's width
  and colour.
- **Planner template**: header band, seven day rows, day-name column.
- **Page background image**: page menu "Background Image…" uses a photo as the paper (aspect fill),
  replacing the template; ink and objects do not move. Shown in thumbnails and PDF export.
- Document format **version 3** (`backgroundAsset` page field, `planner` value), empty 2→3 migration.

Verified: Undo after a snapped shape removes the corrected stroke entirely (screenshot from run
43622982759), which is the behaviour scribble-erase relies on.

Not verified (simulator cannot do it): scribble-to-erase in the app (XCUITest can only drag in
straight lines), all Apple Pencil gestures, background images (no test drives the Photos picker).

## Milestone B, part 4: shapes, smoothing, tags, image import (2026-11-14) — done

CI run 43622982759: build, 7 UI tests, core tests all pass. Screenshots 35–41 inspected.

- **Hold to snap** (`InkGeometry`, `InkRefiner`): keep the pen still ≥ 0.45 s at the end of a stroke
  and a recognized line, circle, ellipse or rectangle replaces it, keeping the pen's ink, width
  and pressure. Unit tests cover recognition of wobbly lines, circles, flat ellipses and
  rectangles, and that cursive scribbles, a "U", a dot and a double loop are NOT turned into shapes.
  Rectangles and ellipses are axis-aligned only; no triangles or arrows.
- **Stroke smoothing** with strength 0–1 in Settings (default off). Unit-tested: jitter reduced,
  ends and point count kept, straight lines unchanged.
- Both apply **when the pen is lifted**, not live while writing (PencilKit does not expose the
  stroke in progress). That makes requirement 5.1 ("low-latency smoothing while writing") only
  partially met; live stabilization needs a custom ink engine.
- **Tags** on notebooks: context menu "Tags…", shown on cards, a Tags sidebar section that filters,
  included in library title search. Stored in the SQLite index (migration `v2_tags`; old rows
  decode with no tags). Sim-verified across a relaunch.
- **Images as a notebook**: selecting images in Import creates one notebook, one page per image
  sized to its proportions, image stored in the package as a locked full-page object.
  Sim-verified with a generated two-image fixture (landscape + portrait). The system file picker
  itself is still not driven by a test.

Not verified: the snap/smooth result with a real Apple Pencil and real handwriting; what Undo does
after a snap (PencilKit's own undo registration for the replaced stroke is not inspected; screenshot
38 exists but nothing asserts it); smoothing at all in the simulator.

## Milestone B, part 3: search and PDF text (2026-11-14) — done, Sim-verified

CI run 43618173671: build, 6 UI tests, core tests all pass. Screenshots 29–34 inspected.

- **Search screen** (sidebar): titles, the text layer of imported PDFs, and typed text (text boxes,
  sticky notes). Arabic/English normalization from `SearchNormalizer`; `TextMatcher` maps matches
  back to the original text for excerpts and highlights. PDF text is extracted once per source PDF
  and cached in Caches (`TextIndexService`); search runs off the main thread and is cancelled when
  the query changes.
- **Open a result** at its page with every match highlighted on the PDF text.
- **Select Text tool** in the editor: drag across PDF text, then Copy or "Where Else?" (searches all
  notes for the selection).
- PDF import, search, highlight and selection are now exercised with a real PDF: a Debug-only
  fixture (`UITestFixtures`, launch argument `-uiTestSeedPDF`) with English, Arabic and a page
  rotated 90°.

Simulator run proved: English and Arabic search inside the PDF; highlight sits exactly on the words
on the normal page **and on the 90°-rotated page** (closes the long-standing rotation/crop
alignment risk for search/selection overlays; ink alignment on rotated pages is still unverified);
text selection follows the drag and is copied; "Where Else?" returns results.

Findings worth knowing:
- Arabic search depends on the PDF's own text layer. A PDF generated with the iOS system font
  extracted garbled Arabic (dotless letters, stray symbols); with Geeza Pro the letters were
  correct but the lam-alef ligatures (لأ) and one other ligature still came out as symbols. Real
  lecture PDFs will vary; badly encoded ones need OCR, which does not exist yet.
- Jumping to a result from inside the layout pass kept the app from ever going idle; it now runs
  right after layout.

Not covered: handwriting search (no recognizer), search inside scanned PDFs (no OCR), a persistent
full-text index (search scans cached text; fine for a student library, revisit with SQLite FTS5 for
very large libraries), chapter/heading information in results, highlights for typed-text matches.

## Milestone B, part 2: page objects (2026-11-10) — done, Sim-verified

CI run 42861778463 passed on the first attempt: build, 5 UI tests, core tests. Screenshots 21–28
were inspected.

- Insert menu: text box, sticky note, shapes (rectangle, ellipse, line, arrow), image from Photos.
- Objects tool: tap to select, drag to move, corner handle to resize, double-tap to edit text.
- Object actions: colour, duplicate, bring to front / send to back, rotate 90°, lock, delete.
- Undo/redo covers every object change. Objects appear in thumbnails, library covers and PDF export.
- Document format is **version 2** (`objects/<page-id>.json`, `assets/`); version-1 documents open
  and are upgraded (fixture test).

Simulator run proved: insert a rectangle and drag it; insert a sticky note, type mixed
English/Arabic text into the sheet, rotate it, duplicate it and undo the duplication; objects
survive kill-and-relaunch and show on the library cover.

Not exercised by any test: resize handle, double-tap to edit, lock, front/back, colour change,
delete, image insertion (Photos picker), objects in an exported PDF, behaviour with Apple Pencil.

Known limits by design: rotation in 90° steps only, and the resize handle ignores rotation;
line/arrow always run top-left to bottom-right; no grouping, stickers, tables or formulas;
orphaned image assets are not garbage-collected; image import decodes and downscales on the main
thread.

**Work paused here on 2026-11-10 at the owner's request (weekly usage limit).** Nothing is half
done. Next session starts with the "Next steps" list at the end of this file.

## Bugs found by the simulator run and fixed

1. Library cover and page count were stale after a kill (modification date was only written on an
   orderly close). Now written with every autosave, and stale index rows are refreshed at launch.
2. Empty strip at the bottom of the editor (safe area). Pages now extend under the home indicator.
3. Multi-page documents opened scrolled into the middle of page 1 (setting the zoom scale keeps
   the viewport centre). Now opens at the top.

## Working environment

Authoring machine: Windows 10, no Xcode. Portable Git and GitHub CLI live in
`C:\Users\lenovo\tools` (not installed system-wide; prepend `mingit\cmd` and `gh\bin` to PATH).
All compilation and testing happens in GitHub Actions. An attempt to install Visual Studio Build
Tools + Swift locally was cancelled at the UAC prompt and is no longer needed.

Private-repository macOS minutes are limited and billed at a multiple; a full run takes about
4–5 minutes. Batch changes rather than pushing one-line fixes.

## Loop for every change

```
python tools/check_strings.py
git add -A && git commit -m "..." && git push
gh run watch <id> --exit-status
gh run download <id> --dir <scratch>      # screenshots/ and build-log/
```

Then look at the screenshots. A green run is not enough: two of the three bugs above passed the
assertions and were only visible in the pictures.

## Still unverified (needs a device, or a test that does not exist yet)

| Risk | Where | What to check |
| --- | --- | --- |
| PDF import, rotation/crop drawing | `DocumentStore.importPDF`, `PageRenderer.drawBackground` | Import real PDFs including 90/180/270-rotated and cropped pages; ink alignment on screen and in export. Next step: bundle fixture PDFs and import them through a test launch argument |
| Exported PDF content | `PDFExporter` | Only "share sheet appears with a PDF" is tested. Open the file in an external viewer and compare |
| Ink sharpness when zoomed | `EditorCanvasController` | Canvas is scaled by an ancestor transform; strokes may look soft at high zoom |
| Pencil vs finger | `PageView.load`, `applyDrawingPolicy` | With Pencil-only mode, one finger must scroll; pressure/tilt rendering |
| Undo across far-apart pages | `EditorCanvasController.undoManager` | |
| Native package export/import | `EditorScreen.export`, `DocumentStore.importPackage` | Sharing a directory through the share sheet; re-import |
| Long documents | `EditorCanvasController.rebuild` | 500+ page PDF: memory while scrolling, open time |
| Library actions | `LibraryView` | Folders, move, trash/restore, duplicate, rename, sort and search have no UI test yet |
| Dark mode, rotation, split view | whole app | Not captured yet |

## Known gaps inside Milestone A scope

- Image import, document tabs, covers, chapter outlines, internal links, tags: not started.
- Horizontal page-turn mode and expandable PDF margins: not started (vertical scrolling only).
- Page deletion is not undoable (confirmation dialog instead; undo history is cleared).
- Exported PDF does not carry over the source PDF's hyperlinks or outline.
- Library search covers titles only. Full-text search is Milestone B.
- No app icon artwork (empty AppIcon set).
- Password-protected PDFs are rejected with a message.
- One compiler warning: non-Sendable `NSString` capture in `ThumbnailService.pageThumbnail`.

## Decisions waiting for the owner

1. Exact annual Pro price (provisional USD 19.99/year) before creating App Store products.
2. Confirm the "2 one-time atlas sessions" interpretation before public release.
3. Bundle identifier / Apple developer team (currently placeholder `com.agentnotes.app`).

## Swift Playgrounds variant (for the owner's iPad; no Mac or paid account needed)

- Generated by `python tools/build_playground.py` into `build/playground/` (git-ignored). One module,
  JSON library index instead of GRDB (`playground/LibraryDatabase.swift`), `.lproj` strings.
- CI (run 42819693304): the generated sources compile as one module; Xcode parses the generated
  `Package.swift`. Building through the package manifest itself is attempted as an informational step.
- Releases in the private repository (asset `AgentNotes.swiftpm.zip`): `playground-1` (Milestone A),
  `playground-2` (adds the study tools), `playground-3` (adds page objects), `playground-4` (adds search and PDF text selection), `playground-5` (adds hold-to-snap, smoothing,
  tags, image import), `playground-6` (adds scribble-to-erase, Pencil gestures, planner, backgrounds),
  `playground-7`/`playground-8` (side panel, stickers, brushes, ruler, reading mode, lock, covers, colour),
  `playground-9` (Twemoji stickers, sticky-note styles, labelled buttons, What's New, lecture audio),
  `playground-10` (labelled medical diagrams), `playground-11` (AI study assistant).
- The owner opened `playground-1` on their iPad and reported no errors. Still unknown: whether the
  Arabic strings are picked up from the package resources, and whether `.agentnote` import works
  without a declared type. The owner reported on `playground-8` (features hard to find; stickers poor), addressed in `playground-9`.
- Regenerate and publish a new release after every app change the owner should test.

## Next steps, in order

1. Owner tries `playground-4` on the iPad with real lecture PDFs (Pencil writing, import, search,
   text selection) and reports specifics; fix what fails.
2. Rest of Milestone B: stickers (needs original artwork or the owner's go-ahead for simple
   original ones), horizontal page turning, Insert/Study Tools panel inside the editor, then the
   handwriting-recognition vendor evaluation (needs a real bilingual sample set from the owner)
   and OCR for scanned pages (Apple Vision supports Arabic text recognition on recent iPadOS;
   verify before relying on it).
2. Fixture PDFs (rotated, cropped, long) + a UI test for import, annotation alignment and export.
3. UI tests for library actions, dark mode and landscape.
4. Then Milestone B. See [FEATURE_MATRIX.md](FEATURE_MATRIX.md).
