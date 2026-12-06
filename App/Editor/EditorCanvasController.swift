import AgentNotesCore
import PencilKit
import UIKit

/// The scrolling, zooming stack of pages.
///
/// Layout: `scrollView` zooms `contentView`; `contentView` holds one `PageView` per page,
/// laid out vertically in unscaled points. Only pages near the viewport carry a PencilKit
/// canvas and a rendered background; the rest are placeholders.
final class EditorCanvasController: UIViewController, UIScrollViewDelegate, PKCanvasViewDelegate,
    UIPencilInteractionDelegate {
    private let model: EditorModel
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private var pageViews: [PageView] = []

    private var appliedLayoutVersion = -1
    private var lastBoundsSize = CGSize.zero
    private var isRebuilding = false
    /// While true, the page width tracks the view width (e.g. when a side panel opens or the iPad rotates).
    private var followsFitZoom = true
    private var currentTool: PKTool = PKInkingTool(.pen, color: .black, width: 3)
    private var interaction: PageInteraction = .ink
    private var isRulerActive = false
    /// Circle, protractor or set square floating over the pages.
    private var guideView: GuideView?
    private let hoverRing = CAShapeLayer()
    private var hasAppliedOpenTarget = false

    private static let margin: CGFloat = 24
    private static let pageSpacing: CGFloat = 20

    // One undo history for the whole document rather than the window's shared one.
    private let editorUndoManager = UndoManager()
    override var undoManager: UndoManager? { editorUndoManager }

    var allowsFingerDrawing = false {
        didSet {
            liveRecognizer.acceptsFinger = allowsFingerDrawing
            guard oldValue != allowsFingerDrawing else { return }
            applyDrawingPolicy()
        }
    }

    init(model: EditorModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.backdropUIColor

        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.backgroundColor = .clear
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        applyDrawingPolicy()

        // Apple Pencil double-tap (2nd generation and Pro) and squeeze (Pro).
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        view.addInteraction(pencil)

        // Apple Pencil hover (supported iPads): a ring shows where and how wide the pen will draw.
        hoverRing.fillColor = UIColor.clear.cgColor
        hoverRing.lineWidth = 1.5
        hoverRing.isHidden = true
        view.layer.addSublayer(hoverRing)
        view.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover)))
        setUpLiveInk()
        setUpCoverTape()
        setUpSelection()
        view.addSubview(pageProbe)

        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
                     .NSUndoManagerDidCloseUndoGroup] {
            center.addObserver(self, selector: #selector(undoStateChanged), name: name, object: editorUndoManager)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scrollView.bounds.size
        guard size.width > 0, size.height > 0 else { return }

        if appliedLayoutVersion != model.layoutVersion {
            rebuild()
        } else if size != lastBoundsSize {
            // A panel opened/closed or the device rotated: keep the same content at the top.
            let anchor = captureAnchor()
            lastBoundsSize = size
            applyZoomLimits()
            if followsFitZoom {
                scrollView.zoomScale = fitZoom
            }
            centerContent()
            restore(anchor)
            updateVisiblePages()
        }
    }

    // MARK: Public API (used by EditorModel and the SwiftUI wrapper)

    func reloadIfNeeded() {
        guard isViewLoaded, scrollView.bounds.width > 0, appliedLayoutVersion != model.layoutVersion else { return }
        rebuild()
    }

    func apply(tool: PKTool) {
        currentTool = tool
        cancelLiveSession()
        if model.tool.kind != .lasso { clearSelection() }
        applyInkOwnership()
        for pageView in pageViews {
            pageView.canvas?.tool = tool
        }
    }

    func scrollToPage(id: UUID, animated: Bool) {
        guard let pageView = pageViews.first(where: { $0.pageID == id }) else { return }
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let y = min(max(0, (pageView.frame.minY - Self.margin / 2) * scrollView.zoomScale), maxY)
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: animated)
    }

    // MARK: Page objects

    /// Ink, object or text-selection mode for every page.
    func setInteraction(_ mode: PageInteraction) {
        guard interaction != mode else { return }
        interaction = mode
        clearSelection()
        for pageView in pageViews {
            pageView.setInteraction(mode)
        }
        applyDrawingPolicy()
        applyRuler()
        guideView?.isHidden = mode != .ink
        cancelLiveSession()
        applyInkOwnership()
    }

    /// Shows the chosen drawing guide (ruler, circle, set square or protractor).
    func setGuide(_ guide: DrawingGuide?, style: GuideStyle) {
        let template = guide
        if guideView?.kind != template {
            guideView?.removeFromSuperview()
            guideView = nil
            if let template {
                let guideView = GuideView(kind: template)
                guideView.center = CGPoint(x: view.bounds.midX, y: max(view.bounds.midY * 0.75, 160))
                view.addSubview(guideView)
                self.guideView = guideView
            }
        }
        guideView?.apply(style)
        guideView?.isHidden = interaction != .ink
    }

    /// Highlights `query` on a PDF page (search in this notebook).
    func highlight(_ query: String, onPage pageID: UUID) {
        scrollToPage(id: pageID, animated: true)
        updateVisiblePages()
        pageViews.first { $0.pageID == pageID }?.textLayer?.highlight(query)
    }

    /// Where an area of a page is on screen, in this view's coordinates.
    func screenRect(of area: CGRect, onPage pageID: UUID) -> CGRect? {
        guard let pageView = pageViews.first(where: { $0.pageID == pageID }) else { return nil }
        return pageView.convert(area, to: view)
    }

    /// An invisible marker over the current page, for UI tests that must touch page content.
    private let pageProbe: UIView = {
        let probe = UIView()
        probe.isUserInteractionEnabled = false
        probe.backgroundColor = .clear
        probe.isAccessibilityElement = true
        probe.accessibilityIdentifier = "editor.page"
        probe.accessibilityLabel = "Page"
        return probe
    }()

    private func updatePageProbe() {
        let index = model.currentPageIndex
        guard pageViews.indices.contains(index) else { return }
        let pageView = pageViews[index]
        pageProbe.frame = pageView.convert(pageView.bounds, to: view)
    }

    // MARK: Live ink state (see the extension at the end of this file)

    private let liveRecognizer = LiveInkRecognizer(target: nil, action: nil)
    private var liveSession: LiveInkSession?
    /// Shows the ink of the active stroke when this app draws it (effect pens, corrected shapes).
    private lazy var previewCanvas: PKCanvasView = {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.isScrollEnabled = false
        canvas.isUserInteractionEnabled = false
        canvas.drawingGestureRecognizer.isEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        return canvas
    }()
    /// The page canvas that received the strokes; the preview is cleared once it has drawn them.
    private weak var handoffCanvas: PKCanvasView?
    private var defaultPanTouchTypes: [NSNumber] = []
    /// The Translate tool's dashed selection outline while it is being drawn.
    private var marquee: (pageView: PageView, layer: CAShapeLayer, points: [CGPoint])?
    /// The lasso being drawn (Lasso tool).
    private var lassoDraft: (pageView: PageView, layer: CAShapeLayer, points: [CGPoint])?
    /// What the lasso selected: ink and page objects (text boxes, beautified handwriting…) together.
    private var inkSelection: InkSelection?
    private let selectionOverlay = SelectionOverlayView()
    private let selectionMenu = SelectionMenuView()
    /// Letters of beautified handwriting (text boxes in a handwriting font) the eraser has passed
    /// over: per text box, where its letters are and which ones are erased.
    private var textErase: TextErase?
    /// Handwriting waiting to be converted to text (Settings ▸ Handwriting to text).
    private var inkToTextPending: (pageID: UUID, dates: [Date])?
    private var inkToTextTimer: Timer?
    /// A PencilKit stroke cancelled for a shape correction, if PencilKit still delivers it.
    private var suppressedStrokeDeadline: Date?
    #if DEBUG
    /// For UI tests: what the last stroke did ("effect neon strokes 4 live 31 match yes …").
    private let inkProbe: UIView = {
        let probe = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        probe.isUserInteractionEnabled = false
        probe.isAccessibilityElement = true
        probe.accessibilityIdentifier = "editor.inkProbe"
        probe.accessibilityLabel = "none"
        return probe
    }()
    #endif

    /// The ruler is shown on the current page only (each page has its own canvas).
    private func applyRuler() {
        let current = model.currentPageIndex
        for (index, pageView) in pageViews.enumerated() {
            pageView.canvas?.isRulerActive = isRulerActive && interaction == .ink && index == current
        }
    }

    /// Opening from a search result: jump to that page once, and highlight the query on it.
    private func applyOpenTargetIfNeeded() {
        guard !hasAppliedOpenTarget, let target = model.openTarget else { return }
        hasAppliedOpenTarget = true
        // Outside the layout pass: changing the scroll position and drawing from inside
        // viewDidLayoutSubviews kept the app from ever settling.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scrollToPage(id: target.pageID, animated: false)
            self.updateVisiblePages()
            self.pageViews.first { $0.pageID == target.pageID }?.textLayer?.highlight(target.highlightQuery)
        }
    }

    func refreshObjects(pageID: UUID) {
        pageViews.first { $0.pageID == pageID }?.objectsView?.setLayer(model.objects(for: pageID))
        refreshObjectSelection()
    }

    func refreshObjectSelection() {
        let selection = model.selection
        for pageView in pageViews {
            pageView.objectsView?.selectedID = selection?.pageID == pageView.pageID ? selection?.objectID : nil
        }
    }

    func registerUndo(_ action: @escaping () -> Void) {
        editorUndoManager.registerUndo(withTarget: self) { _ in action() }
        undoStateChanged()
    }

    /// Centre of the part of a page that is currently on screen, in page coordinates.
    func visibleCenter(ofPage pageID: UUID) -> PagePoint? {
        let zoom = scrollView.zoomScale
        guard zoom > 0, let pageView = pageViews.first(where: { $0.pageID == pageID }) else { return nil }
        let visible = CGRect(
            x: scrollView.contentOffset.x / zoom,
            y: scrollView.contentOffset.y / zoom,
            width: scrollView.bounds.width / zoom,
            height: scrollView.bounds.height / zoom)
        let onPage = visible.intersection(pageView.frame)
        guard !onPage.isNull, !onPage.isEmpty else { return nil }
        return PagePoint(
            x: Double(onPage.midX - pageView.frame.minX),
            y: Double(onPage.midY - pageView.frame.minY))
    }

    /// Objects are drawn by an ordinary view that an ancestor transform scales, so its backing
    /// store is re-rendered at the zoomed resolution to keep text sharp.
    private var objectRenderScale: CGFloat {
        let screenScale = view.window?.screen.scale ?? traitCollection.displayScale
        return max(screenScale, 1) * min(max(scrollView.zoomScale, 1), 4)
    }

    func undo() {
        if editorUndoManager.canUndo { editorUndoManager.undo() }
        undoStateChanged()
    }

    func redo() {
        if editorUndoManager.canRedo { editorUndoManager.redo() }
        undoStateChanged()
    }

    func clearUndoHistory() {
        editorUndoManager.removeAllActions()
        undoStateChanged()
    }

    // MARK: Layout

    private var unscaledContentSize: CGSize {
        scrollView.zoomScale > 0
            ? CGSize(
                width: scrollView.contentSize.width / scrollView.zoomScale,
                height: scrollView.contentSize.height / scrollView.zoomScale)
            : scrollView.contentSize
    }

    private var fitZoom: CGFloat {
        let width = unscaledContentSize.width
        guard width > 0, scrollView.bounds.width > 0 else { return 1 }
        return scrollView.bounds.width / width
    }

    private func applyZoomLimits() {
        let fit = fitZoom
        scrollView.minimumZoomScale = fit * 0.5
        scrollView.maximumZoomScale = max(fit * 6, 4)
    }

    /// Reconciles the page views with the manifest. Existing pages keep their view (and ink).
    private func rebuild() {
        isRebuilding = true
        defer { isRebuilding = false }
        clearSelection()

        let anchor = captureAnchor()
        let previousZoom = scrollView.zoomScale
        // Frames below are in unscaled points, so lay out at zoom 1.
        scrollView.minimumZoomScale = min(scrollView.minimumZoomScale, 1)
        scrollView.maximumZoomScale = max(scrollView.maximumZoomScale, 1)
        scrollView.zoomScale = 1

        let pages = model.manifest.pages
        var reusable = Dictionary(uniqueKeysWithValues: pageViews.map { ($0.pageID, $0) })
        let widest = CGFloat(pages.map(\.size.width).max() ?? AppConfig.defaultPageSize.width)
        let totalWidth = widest + Self.margin * 2

        var newViews: [PageView] = []
        newViews.reserveCapacity(pages.count)
        var y = Self.margin
        for page in pages {
            let pdfPage = model.pdfPage(for: page)
            let backgroundImage = page.backgroundAsset.flatMap { model.asset(named: $0) }
            let pageView: PageView
            if let existing = reusable.removeValue(forKey: page.id) {
                pageView = existing
                pageView.update(page: page, pdfPage: pdfPage, backgroundImage: backgroundImage)
            } else {
                pageView = PageView(page: page, pdfPage: pdfPage, backgroundImage: backgroundImage)
                contentView.addSubview(pageView)
            }
            let size = page.size.cgSize
            pageView.frame = CGRect(x: (totalWidth - size.width) / 2, y: y, width: size.width, height: size.height)
            newViews.append(pageView)
            y += size.height + Self.pageSpacing
        }
        for removed in reusable.values {
            removed.unload()
            removed.removeFromSuperview()
        }
        pageViews = newViews

        let contentSize = CGSize(width: totalWidth, height: y - Self.pageSpacing + Self.margin)
        contentView.frame = CGRect(origin: .zero, size: contentSize)
        scrollView.contentSize = contentSize

        appliedLayoutVersion = model.layoutVersion
        lastBoundsSize = scrollView.bounds.size
        applyZoomLimits()
        scrollView.zoomScale = followsFitZoom
            ? fitZoom
            : min(max(previousZoom, scrollView.minimumZoomScale), scrollView.maximumZoomScale)
        centerContent()
        restore(anchor)
        updateVisiblePages()
        // The first build can come from either layout or a SwiftUI update, so this lives here.
        applyOpenTargetIfNeeded()
    }

    /// Centers the pages horizontally when they are narrower than the viewport.
    private func centerContent() {
        let inset = max(0, (scrollView.bounds.width - scrollView.contentSize.width) / 2)
        scrollView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
    }

    /// The page at the top of the viewport and how far into it we are (unscaled points).
    private func captureAnchor() -> (pageID: UUID, offset: CGFloat)? {
        guard scrollView.zoomScale > 0 else { return nil }
        let y = max(0, scrollView.contentOffset.y) / scrollView.zoomScale
        guard let pageView = pageViews.first(where: { $0.frame.maxY > y }) else { return nil }
        return (pageView.pageID, y - pageView.frame.minY)
    }

    private func restore(_ anchor: (pageID: UUID, offset: CGFloat)?) {
        guard let anchor, let pageView = pageViews.first(where: { $0.pageID == anchor.pageID }) else {
            // Nothing to return to (first layout): start at the top. Setting the zoom scale keeps
            // the viewport centre fixed, which would otherwise leave a long document scrolled down.
            scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: 0)
            return
        }
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let y = min(max(0, (pageView.frame.minY + anchor.offset) * scrollView.zoomScale), maxY)
        // Narrower than the viewport: centered by the inset. Wider (zoomed in): keep the horizontal position.
        let inset = scrollView.contentInset.left
        let maxX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
        let x = inset > 0 ? -inset : min(max(0, scrollView.contentOffset.x), maxX)
        scrollView.contentOffset = CGPoint(x: x, y: y)
    }

    // MARK: Lazy page loading

    private func updateVisiblePages() {
        let zoom = scrollView.zoomScale
        guard zoom > 0, !pageViews.isEmpty else { return }
        let visible = CGRect(
            x: scrollView.contentOffset.x / zoom,
            y: scrollView.contentOffset.y / zoom,
            width: scrollView.bounds.width / zoom,
            height: scrollView.bounds.height / zoom)
        let loadRect = visible.insetBy(dx: -visible.width, dy: -visible.height)
        let keepRect = visible.insetBy(dx: -visible.width, dy: -visible.height * 3)

        for pageView in pageViews {
            if pageView.frame.intersects(loadRect) {
                if !pageView.isLoaded { load(pageView) }
            } else if pageView.isLoaded, !pageView.hasSessionEdits, !pageView.frame.intersects(keepRect) {
                pageView.unload()
            }
        }

        defer { updatePageProbe() }
        let centerY = visible.midY
        let index = pageViews.firstIndex { $0.frame.maxY + Self.pageSpacing / 2 > centerY } ?? pageViews.count - 1
        if model.currentPageIndex != index {
            model.currentPageIndex = index
            if isRulerActive { applyRuler() }
        }
    }

    private func load(_ pageView: PageView) {
        let drawing: PKDrawing
        let isEditable: Bool
        switch model.loadInk(for: pageView.pageID) {
        case .drawing(let loaded):
            drawing = loaded
            isEditable = true
        case .unreadable:
            drawing = PKDrawing()
            isEditable = false
        }
        let pageID = pageView.pageID
        let objectsView = PageObjectsView(
            layer: model.objects(for: pageID),
            pageSize: pageView.page.size,
            assetProvider: { [weak model = self.model] name in model?.asset(named: name) })
        objectsView.onSelect = { [weak self] id in
            self?.model.select(id.map { ObjectSelection(pageID: pageID, objectID: $0) })
        }
        objectsView.onCommit = { [weak self] layer in
            self?.model.commitObjects(layer, pageID: pageID)
        }
        objectsView.onEditText = { [weak self] id in
            self?.model.beginEditingText(ObjectSelection(pageID: pageID, objectID: id))
        }
        let selection = model.selection
        objectsView.selectedID = selection?.pageID == pageID ? selection?.objectID : nil
        objectsView.setRenderScale(objectRenderScale)

        pageView.load(
            drawing: drawing, isEditable: isEditable, objectsView: objectsView, interaction: interaction,
            tool: currentTool, policy: drawingPolicy, delegate: self)

        applyInkOwnership()
        pageView.onListenTap = { [weak self] date in
            self?.model.playAudio(writtenAt: date)
        }
        pageView.onReadTap = { [weak self] point in
            self?.model.openLink(at: PagePoint(x: Double(point.x), y: Double(point.y)), pageID: pageID)
        }

        if let textLayer = pageView.textLayer {
            textLayer.onSelectionChange = { [weak self] text in
                self?.model.setTextSelection(text.map { TextSelection(pageID: pageID, text: $0) })
            }
            if let target = model.openTarget, target.pageID == pageID, hasAppliedOpenTarget {
                textLayer.highlight(target.highlightQuery)
            }
        }
    }

    private var drawingPolicy: PKCanvasViewDrawingPolicy {
        allowsFingerDrawing ? .anyInput : .pencilOnly
    }

    private func applyDrawingPolicy() {
        // Finger drawing on: one finger draws, so scrolling needs two (only while drawing).
        scrollView.panGestureRecognizer.minimumNumberOfTouches = allowsFingerDrawing && interaction == .ink ? 2 : 1
        for pageView in pageViews {
            pageView.canvas?.drawingPolicy = drawingPolicy
        }
    }

    @objc private func undoStateChanged() {
        if model.canUndo != editorUndoManager.canUndo { model.canUndo = editorUndoManager.canUndo }
        if model.canRedo != editorUndoManager.canRedo { model.canRedo = editorUndoManager.canRedo }
    }

    // MARK: UIScrollViewDelegate

    // PKCanvasViewDelegate inherits UIScrollViewDelegate, so each page canvas (itself a scroll view)
    // also calls these. Only the outer scroll view is handled.

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        scrollView === self.scrollView ? contentView : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView, !isRebuilding else { return }
        centerContent()
        updatePageProbe()
        placeSelectionMenu()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scrollView === self.scrollView else { return }
        followsFitZoom = abs(scale - fitZoom) < 0.02
        updateVisiblePages()
        let renderScale = objectRenderScale
        for pageView in pageViews {
            pageView.objectsView?.setRenderScale(renderScale)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView, !isRebuilding else { return }
        updateVisiblePages()
        placeSelectionMenu()
    }

    // MARK: Apple Pencil

    private func performPreferredTapAction() {
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser:
            model.toggleEraser()
        case .switchPrevious:
            model.switchToPreviousTool()
        default:
            // "Show color palette", "Show ink attributes" and "Ignore": this app has no floating
            // palette yet, so these do nothing rather than something unexpected.
            break
        }
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        performPreferredTapAction()
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        performPreferredTapAction()
    }

    /// Squeeze (Apple Pencil Pro): back to the previous tool, so pen and eraser are one squeeze apart.
    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        model.switchToPreviousTool()
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        guard let inking = currentTool as? PKInkingTool, interaction == .ink,
              recognizer.state == .began || recognizer.state == .changed else {
            hoverRing.isHidden = true
            return
        }
        let diameter = max(inking.width * scrollView.zoomScale, 6)
        let center = recognizer.location(in: view)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverRing.path = UIBezierPath(ovalIn: CGRect(
            x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)).cgPath
        hoverRing.strokeColor = inking.color.withAlphaComponent(0.8).cgColor
        hoverRing.isHidden = false
        CATransaction.commit()
    }

    // MARK: PKCanvasViewDelegate

    /// Eraser option "switch back": after erasing, return to the pen used before.
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if model.tool.kind == .eraser, UserDefaults.standard.bool(forKey: EditorPrefs.eraserSwitchesBack) {
            model.switchToPreviousTool()
        }
    }

    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
        // The page now shows the strokes the preview was showing: remove the preview in the same
        // frame, so nothing blinks or doubles.
        if canvasView === handoffCanvas { clearPreview() }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let pageView = canvasView.superview as? PageView, !pageView.isApplyingDrawing else { return }
        pageView.hasSessionEdits = true
        let drawing = canvasView.drawing

        // PencilKit's own stroke was cancelled for a shape correction; if it is delivered anyway,
        // drop it (the corrected shape is saved instead).
        if let deadline = suppressedStrokeDeadline, Date() < deadline,
           drawing.strokes.count == pageView.strokeCount + 1 {
            suppressedStrokeDeadline = nil
            var without = drawing
            without.strokes.removeLast()
            let restored = without
            DispatchQueue.main.async { [weak pageView] in
                guard let pageView, pageView.canvas === canvasView else { return }
                pageView.replaceDrawing(restored)
            }
            return
        }

        // Exactly one new stroke drawn with a pen, pencil or highlighter: erase, snap or smooth.
        let addedOneStroke = drawing.strokes.count == pageView.strokeCount + 1
        pageView.strokeCount = drawing.strokes.count

        // Handwriting to text: remember what was just written with the pen.
        if addedOneStroke, InkToText.isEnabled, model.tool.kind == .pen,
           model.tool.style?.effect == PenEffect.none, model.tool.style != .tape,
           let last = drawing.strokes.last, CoverTape.state(of: last) == nil {
            noteHandwriting(last, pageID: pageView.pageID)
        }

        // Circle to Translate: the circle is not ink. Remove it and read what it surrounds.
        if addedOneStroke, model.tool.kind == .lookup, let circle = drawing.strokes.last {
            var withoutCircle = drawing
            withoutCircle.strokes.removeLast()
            let restored = withoutCircle
            let area = circle.renderBounds
            let pageID = pageView.pageID
            DispatchQueue.main.async { [weak self, weak pageView] in
                guard let self, let pageView, pageView.canvas === canvasView else { return }
                pageView.replaceDrawing(restored)
                self.model.inkChanged(pageID: pageID, drawing: restored)
                self.undoStateChanged()
                self.model.translateArea(area, pageID: pageID, screenRect: self.screenRect(of: area, onPage: pageID))
            }
            return
        }

        // Laser pen: the line shows for a moment and goes away; it is never saved.
        if addedOneStroke, model.tool.kind == .laser {
            let laserStroke = drawing.strokes.last
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak pageView] in
                guard let pageView, let canvas = pageView.canvas, canvas === canvasView else { return }
                var current = canvas.drawing
                if let laserStroke, let index = current.strokes.lastIndex(where: {
                    $0.renderBounds == laserStroke.renderBounds && $0.path.creationDate == laserStroke.path.creationDate
                }) {
                    current.strokes.remove(at: index)
                    pageView.replaceDrawing(current)
                }
            }
            return
        }

        // Shapes tool, and pens with an effect (dashed, rainbow…): rebuild the stroke.
        if addedOneStroke, currentTool is PKInkingTool, let stroke = drawing.strokes.last {
            var replacement: [PKStroke]?
            if model.tool.kind == .shapes {
                replacement = PenEffects.snapToShape(stroke).map { [$0] }
            } else if let style = model.tool.style, style.effect != .none {
                replacement = PenEffects.apply(style.effect, to: stroke)
            }
            if let replacement {
                var rebuilt = drawing
                rebuilt.strokes.removeLast()
                rebuilt.strokes.append(contentsOf: replacement)
                let result = rebuilt
                let pageID = pageView.pageID
                DispatchQueue.main.async { [weak self, weak pageView] in
                    guard let self, let pageView, pageView.canvas === canvasView else { return }
                    pageView.replaceDrawing(result)
                    self.model.inkChanged(pageID: pageID, drawing: result)
                    self.undoStateChanged()
                }
                return
            }
        }

        // Drawn along a ruler, circle, protractor or set square: lay the stroke onto its edge.
        if addedOneStroke, currentTool is PKInkingTool, let guideView, !guideView.isHidden,
           let stroke = drawing.strokes.last, let snapped = guideView.snapped(stroke, in: canvasView) {
            var onEdge = drawing
            onEdge.strokes[onEdge.strokes.count - 1] = snapped
            let result = onEdge
            let pageID = pageView.pageID
            DispatchQueue.main.async { [weak self, weak pageView] in
                guard let self, let pageView, pageView.canvas === canvasView else { return }
                pageView.replaceDrawing(result)
                self.model.inkChanged(pageID: pageID, drawing: result)
                self.undoStateChanged()
            }
            return
        }

        if addedOneStroke, currentTool is PKInkingTool, let result = InkRefiner.scribbleErase(in: drawing) {
            let pageID = pageView.pageID
            DispatchQueue.main.async { [weak self, weak pageView] in
                guard let self, let pageView, pageView.canvas === canvasView else { return }
                pageView.replaceDrawing(result.drawing)
                self.model.inkChanged(pageID: pageID, drawing: result.drawing)
                self.model.showNotice(String(localized: "Erased \(result.erased) strokes"))
                self.undoStateChanged()
            }
            return
        }
        if addedOneStroke, currentTool is PKInkingTool, let refined = InkRefiner.refineLastStroke(of: drawing) {
            // Replaced on the next run-loop turn: assigning the drawing from inside this callback
            // is not safe. The unrefined stroke is never saved.
            let pageID = pageView.pageID
            DispatchQueue.main.async { [weak self, weak pageView] in
                guard let self, let pageView, pageView.canvas === canvasView else { return }
                pageView.replaceDrawing(refined)
                self.model.inkChanged(pageID: pageID, drawing: refined)
                self.undoStateChanged()
            }
            return
        }
        model.inkChanged(pageID: pageView.pageID, drawing: drawing)
        undoStateChanged()
    }
}

// MARK: - Live ink

/// One stroke, from touch-down to lift:
/// 1. `liveBegin`: the brush is fixed (`BrushSpec`); pens with an effect are drawn by this app
///    in `previewCanvas` (PencilKit's drawing gesture is off for them), other pens by PencilKit.
/// 2. `liveMove`: samples are added (coalesced, with pressure and tilt). Only the active stroke is
///    re-built; nothing is saved while the pen moves. Each time the pen comes to rest, a 1-second
///    timer starts; moving more than `restTolerance` restarts it.
/// 3. `holdTimerFired` (pen still down): if the stroke is a clear shape, the corrected shape is
///    shown at once. PencilKit's stroke is cancelled and this app owns the ink from then on.
///    Moving away again returns to the hand-drawn stroke.
/// 4. `liveEnd`: the ink shown is saved as ordinary PencilKit strokes in one undoable step; the
///    preview is removed when the page has rendered them.
extension EditorCanvasController {
    private func setUpLiveInk() {
        defaultPanTouchTypes = scrollView.panGestureRecognizer.allowedTouchTypes
        liveRecognizer.onBegin = { [weak self] touch, event in
            MainActor.assumeIsolated { self?.liveBegin(touch, event) }
        }
        liveRecognizer.onMove = { [weak self] touch, event in
            MainActor.assumeIsolated { self?.liveMove(touch, event) }
        }
        liveRecognizer.onEnd = { [weak self] touch, event in
            MainActor.assumeIsolated { self?.liveEnd(touch, event) }
        }
        liveRecognizer.onCancel = { [weak self] in
            MainActor.assumeIsolated { self?.cancelLiveSession() }
        }
        view.addGestureRecognizer(liveRecognizer)
        #if DEBUG
        view.addSubview(inkProbe)
        #endif
        applyInkOwnership()
    }

    /// True when this app, not PencilKit, draws what the pen leaves (pens with an effect, and the
    /// Translate tool's dashed outline).
    private var engineOwnsInk: Bool {
        guard interaction == .ink, !model.isReadingMode else { return false }
        // The translate outline and the lasso are drawn by this app, not PencilKit.
        if model.tool.kind == .lookup || model.tool.kind == .lasso { return true }
        guard [.pen, .highlighter].contains(model.tool.kind),
              let style = model.tool.style else { return false }
        return style.effect != .none
    }

    /// One owner for the visible ink: PencilKit's drawing gesture is off while an effect pen is
    /// chosen, and the Pencil then cannot scroll the page (fingers still scroll and zoom).
    private func applyInkOwnership() {
        // Before the view is loaded the scroll view's own touch types are not known yet.
        guard isViewLoaded, !defaultPanTouchTypes.isEmpty else { return }
        let engine = engineOwnsInk
        for pageView in pageViews {
            pageView.canvas?.drawingGestureRecognizer.isEnabled = !engine
        }
        scrollView.panGestureRecognizer.allowedTouchTypes = engine
            ? [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            : defaultPanTouchTypes
    }

    private var writesWithCurrentTool: Bool {
        interaction == .ink && !model.isReadingMode && BrushSpec.current(model.tool) != nil
    }

    private func liveBegin(_ touch: UITouch, _ event: UIEvent) {
        // Buttons of the selection menu are not the page.
        if let touched = touch.view, touched.isDescendant(of: selectionMenu) { return }
        cancelLiveSession()
        // Still writing: the handwriting is converted only after a pause.
        inkToTextTimer?.invalidate()
        if model.tool.kind == .lookup, interaction == .ink, !model.isReadingMode {
            beginMarquee(touch)
            return
        }
        if model.tool.kind == .lasso, interaction == .ink, !model.isReadingMode {
            beginLasso(touch)
            return
        }
        if model.tool.kind == .eraser, interaction == .ink, !model.isReadingMode {
            eraseTextBoxes(under: touch)
            return
        }
        guard writesWithCurrentTool, let spec = BrushSpec.current(model.tool) else { return }
        let point = touch.location(in: contentView)
        guard let pageView = pageViews.first(where: { $0.frame.contains(point) }),
              let canvas = pageView.canvas, canvas.isUserInteractionEnabled else { return }
        let screenPoint = touch.location(in: view)
        let session = LiveInkSession(
            pageView: pageView, canvas: canvas, spec: spec,
            owner: engineOwnsInk ? .engine : .pencilKit, screenPoint: screenPoint, time: touch.timestamp)
        session.samples.append(LiveSample(touch: touch, in: canvas))
        liveSession = session
        if session.owner == .engine { showPreview(for: session) }
        restartHoldTimer(session)
    }

    private func liveMove(_ touch: UITouch, _ event: UIEvent) {
        if let current = marquee {
            for sample in event.coalescedTouches(for: touch) ?? [touch] {
                marquee?.points.append(sample.location(in: current.pageView))
            }
            updateMarquee()
            return
        }
        if let draft = lassoDraft {
            for sample in event.coalescedTouches(for: touch) ?? [touch] {
                lassoDraft?.points.append(sample.location(in: draft.pageView))
            }
            updateLassoPath()
            return
        }
        if model.tool.kind == .eraser {
            eraseTextBoxes(under: touch)
            return
        }
        guard let session = liveSession, let canvas = session.canvas else { return }
        for sample in event.coalescedTouches(for: touch) ?? [touch] {
            session.samples.append(LiveSample(touch: sample, in: canvas))
        }
        let screenPoint = touch.location(in: view)

        // Writing sound follows the speed of the pen.
        let elapsed = max(touch.timestamp - session.lastTime, 0.001)
        let speed = hypot(screenPoint.x - session.lastScreenPoint.x, screenPoint.y - session.lastScreenPoint.y) / CGFloat(elapsed)
        session.lastScreenPoint = screenPoint
        session.lastTime = touch.timestamp
        WritingSound.shared.update(speed: speed)

        if session.shape != nil {
            // The shape stays: moving the pen now resizes or turns it (see `inkStrokes`).
        } else if hypot(screenPoint.x - session.restPoint.x, screenPoint.y - session.restPoint.y) > LiveInkTiming.restTolerance {
            session.restPoint = screenPoint
            restartHoldTimer(session)
        }
        if session.owner == .engine { showPreview(for: session) }
    }

    private func liveEnd(_ touch: UITouch, _ event: UIEvent) {
        WritingSound.shared.penLifted()
        if inkToTextPending != nil { restartInkToTextTimer() }
        if let current = marquee {
            let point = touch.location(in: current.pageView)
            marquee?.points.append(point)
            finishMarquee()
            return
        }
        if let draft = lassoDraft {
            lassoDraft?.points.append(touch.location(in: draft.pageView))
            finishLasso()
            return
        }
        if model.tool.kind == .eraser {
            eraseTextBoxes(under: touch)
            commitErasedTextBoxes()
            return
        }
        guard let session = liveSession, let canvas = session.canvas else { return }
        session.holdTimer?.invalidate()
        liveSession = nil
        // Keep the last point of the stroke.
        if let last = session.samples.last?.location, touch.location(in: canvas) != last {
            session.samples.append(LiveSample(touch: touch, in: canvas))
        }
        guard session.owner == .engine, let pageView = session.pageView else {
            recordProbe("pencilkit freehand")
            // A finger tap may be on cover tape.
            if touch.type == .direct, let pageView = session.pageView, let first = session.samples.first?.location,
               session.samples.allSatisfy({ hypot($0.location.x - first.x, $0.location.y - first.y) < 12 }) {
                requestCoverToggle(at: touch.location(in: pageView), pageView: pageView)
            }
            return
        }
        // Show exactly what will be saved, then save it.
        showPreview(for: session)
        let strokes = session.previewStrokes
        commitLiveStrokes(strokes, on: pageView)
        let rebuilt = session.inkStrokes
        let match = strokes.count == rebuilt.count
            && zip(strokes, rebuilt).allSatisfy { $0.renderBounds == $1.renderBounds }
        if let shape = session.shape {
            recordProbe("shape \(shape.name) shownWhileDown \(session.shapeShownWhileDown ? "yes" : "no") strokes \(strokes.count)")
        } else {
            let kind = session.spec.effect == .none ? "freehand" : "effect \(session.spec.style.rawValue)"
            recordProbe("\(kind) strokes \(strokes.count) live \(session.previewUpdates) match \(match ? "yes" : "no")")
        }
    }

    /// Ends the current stroke without leaving ink (touch cancelled, tool or page changed).
    private func cancelLiveSession() {
        marquee?.layer.removeFromSuperlayer()
        marquee = nil
        lassoDraft?.layer.removeFromSuperlayer()
        lassoDraft = nil
        commitErasedTextBoxes()
        guard let session = liveSession else { return }
        session.holdTimer?.invalidate()
        liveSession = nil
        WritingSound.shared.penLifted()
        if session.owner == .engine { clearPreview() }
    }

    // MARK: Translate tool outline

    /// A dashed, moving outline like a selection, never ink: a rectangle from where the pen
    /// started, or the path drawn around the text.
    private func beginMarquee(_ touch: UITouch) {
        let point = touch.location(in: contentView)
        guard let pageView = pageViews.first(where: { $0.frame.contains(point) }) else { return }
        let teal = UIColor(red: 0.0, green: 0.62, blue: 0.70, alpha: 1)
        let width = 1.5 / max(scrollView.zoomScale, 0.1)
        let layer = CAShapeLayer()
        layer.fillColor = teal.withAlphaComponent(0.08).cgColor
        layer.strokeColor = teal.cgColor
        layer.lineWidth = width
        layer.lineJoin = .round
        layer.lineDashPattern = [NSNumber(value: Double(width * 6)), NSNumber(value: Double(width * 4))]
        let march = CABasicAnimation(keyPath: "lineDashPhase")
        march.fromValue = 0
        march.toValue = width * 20
        march.duration = 0.8
        march.repeatCount = .infinity
        layer.add(march, forKey: "march")
        pageView.layer.addSublayer(layer)
        marquee = (pageView, layer, [touch.location(in: pageView)])
        updateMarquee()
    }

    private var marqueeIsRectangle: Bool {
        (UserDefaults.standard.string(forKey: EditorPrefs.translateMode) ?? "rect") == "rect"
    }

    private func marqueeArea() -> CGRect? {
        guard let points = marquee?.points, let first = points.first, let last = points.last else { return nil }
        if marqueeIsRectangle {
            return CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                          width: abs(last.x - first.x), height: abs(last.y - first.y))
        }
        return points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    private func updateMarquee() {
        guard let current = marquee, let first = current.points.first else { return }
        let path: UIBezierPath
        if marqueeIsRectangle, let area = marqueeArea() {
            path = UIBezierPath(rect: area)
        } else {
            path = UIBezierPath()
            path.move(to: first)
            for point in current.points.dropFirst() { path.addLine(to: point) }
            path.close()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        current.layer.path = path.cgPath
        CATransaction.commit()
    }

    private func finishMarquee() {
        updateMarquee()
        guard let current = marquee else { return }
        let area = marqueeArea()
        marquee = nil
        // Leave the outline a moment while the text is being read, then let it go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { current.layer.removeFromSuperlayer() }
        guard let area, area.width > 8, area.height > 8 else { return }
        let pageID = current.pageView.pageID
        recordProbe("lookup outline")
        model.translateArea(area, pageID: pageID, screenRect: screenRect(of: area, onPage: pageID))
    }

    // MARK: Handwriting to text

    private func noteHandwriting(_ stroke: PKStroke, pageID: UUID) {
        if inkToTextPending?.pageID != pageID { inkToTextPending = (pageID, []) }
        inkToTextPending?.dates.append(stroke.path.creationDate)
        restartInkToTextTimer()
    }

    private func restartInkToTextTimer() {
        inkToTextTimer?.invalidate()
        let timer = Timer(timeInterval: InkToText.delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.convertPendingHandwriting() }
        }
        RunLoop.main.add(timer, forMode: .common)
        inkToTextTimer = timer
    }

    /// Replaces what was written since the last pause by typed text, as one undoable step.
    private func convertPendingHandwriting() {
        guard let pending = inkToTextPending else { return }
        if liveSession != nil {
            restartInkToTextTimer()
            return
        }
        inkToTextPending = nil
        guard InkToText.isEnabled, let pageView = pageViews.first(where: { $0.pageID == pending.pageID }),
              let canvas = pageView.canvas else { return }
        let dates = Set(pending.dates)
        let strokes = canvas.drawing.strokes.filter { dates.contains($0.path.creationDate) }
        if InkToText.mode == .refine {
            refineHandwriting(strokes, pageID: pending.pageID, canvas: canvas)
            return
        }
        guard !strokes.isEmpty, let rendered = InkToText.image(of: strokes) else { return }
        let colorHex = (strokes.first?.ink.color ?? model.tool.penColor).hexString
        Task { @MainActor [weak self, weak canvas] in
            let text = await InkToText.read(rendered.image)
            guard let self, let canvas else { return }
            guard let text else {
                self.recordProbe("inkToText none")
                return
            }
            // Only if the handwriting is still there as it was.
            let current = canvas.drawing
            let remaining = current.strokes.filter { !dates.contains($0.path.creationDate) }
            guard remaining.count == current.strokes.count - strokes.count else { return }
            var after = current
            after.strokes = remaining
            self.setPageDrawing(after, pageID: pending.pageID, undoTo: current)
            if let merged = self.model.insertRecognizedText(text, near: rendered.bounds, pageID: pending.pageID) {
                self.recordProbe("inkToText inserted \(merged)")
            } else {
                self.model.placeRecognizedText(text, in: rendered.bounds, pageID: pending.pageID, colorHex: colorHex)
                self.recordProbe("inkToText \(text)")
            }
        }
    }

    /// "Refine my handwriting": the writer's own strokes, each line straightened onto the ruled
    /// line, made an even size and smoothed, as one undoable step. Nothing is recognised, so it
    /// works for every language and for drawings in the middle of text.
    private func refineHandwriting(_ strokes: [PKStroke], pageID: UUID, canvas: PKCanvasView) {
        guard !strokes.isEmpty else { return }
        let pagePoints = strokes.map { stroke in
            stroke.path.map { point -> PagePoint in
                let location = point.location.applying(stroke.transform)
                return PagePoint(x: Double(location.x), y: Double(location.y))
            }
        }
        let options = HandwritingRefiner.Options(
            ruleYs: model.ruledLineYs(pageID: pageID),
            snapReach: InkToText.snap.reach,
            // Letters' body is about half the chosen text size.
            targetBodyHeight: InkToText.unifiedSize.map { $0 * 0.5 },
            smoothing: 0.35,
            // A space between words is about one letter body wide at the normal setting.
            wordSpacing: InkToText.wordSpacing * 1.1)
        let refined = HandwritingRefiner.refineLines(pagePoints, options: options)
        var replacements: [Date: PKStroke] = [:]
        var largestMove = 0.0
        for (index, stroke) in strokes.enumerated() {
            let controlPoints = zip(stroke.path, zip(refined[index], pagePoints[index])).map { old, pair -> PKStrokePoint in
                largestMove = max(largestMove, hypot(pair.0.x - pair.1.x, pair.0.y - pair.1.y))
                return PKStrokePoint(location: CGPoint(x: pair.0.x, y: pair.0.y), timeOffset: old.timeOffset,
                                     size: old.size, opacity: old.opacity, force: old.force,
                                     azimuth: old.azimuth, altitude: old.altitude)
            }
            let path = PKStrokePath(controlPoints: controlPoints, creationDate: stroke.path.creationDate)
            replacements[stroke.path.creationDate] = PKStroke(ink: stroke.ink, path: path, transform: .identity, mask: nil)
        }
        let current = canvas.drawing
        var after = current
        after.strokes = current.strokes.map { replacements[$0.path.creationDate] ?? $0 }
        setPageDrawing(after, pageID: pageID, undoTo: current)
        recordProbe("refine \(replacements.count) strokes moved \(Int(largestMove.rounded()))")
    }

    // MARK: Hold to correct the shape

    private func restartHoldTimer(_ session: LiveInkSession) {
        session.holdTimer?.invalidate()
        guard InkRefiner.snapsShapes else { return }
        let id = session.id
        let timer = Timer(timeInterval: LiveInkTiming.holdDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.holdTimerFired(sessionID: id) }
        }
        // Common modes: the timer fires while touches are being tracked, with no new pen events.
        RunLoop.main.add(timer, forMode: .common)
        session.holdTimer = timer
    }

    private func holdTimerFired(sessionID: UUID) {
        guard let session = liveSession, session.id == sessionID, session.shape == nil,
              InkRefiner.snapsShapes, session.spec.effect != .straight else { return }
        let points = session.samples.map { PagePoint(x: Double($0.location.x), y: Double($0.location.y)) }
        guard let shape = InkGeometry.recognizeShape(points, minimumSize: LiveInkTiming.minimumShapeSize) else { return }
        if session.owner == .pencilKit, let canvas = session.canvas {
            // Take the stroke over from PencilKit: cancelling its gesture removes its live stroke.
            suppressedStrokeDeadline = Date().addingTimeInterval(1)
            canvas.drawingGestureRecognizer.isEnabled = false
            canvas.drawingGestureRecognizer.isEnabled = !engineOwnsInk
            session.owner = .engine
        }
        session.shape = shape
        session.shapeGrab = session.samples.last?.location ?? .zero
        session.shapeShownWhileDown = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showPreview(for: session)
    }

    // MARK: Preview and saving

    private func showPreview(for session: LiveInkSession) {
        guard let pageView = session.pageView, let canvas = session.canvas else { return }
        if previewCanvas.superview !== pageView {
            previewCanvas.removeFromSuperview()
            pageView.insertSubview(previewCanvas, aboveSubview: canvas)
        }
        previewCanvas.frame = pageView.bounds
        previewCanvas.contentSize = pageView.bounds.size
        handoffCanvas = nil
        let strokes = session.inkStrokes
        session.previewStrokes = strokes
        session.previewUpdates += 1
        previewCanvas.drawing = PKDrawing(strokes: strokes)
    }

    private func clearPreview() {
        handoffCanvas = nil
        previewCanvas.drawing = PKDrawing()
        previewCanvas.removeFromSuperview()
    }

    /// Adds strokes to a page as one undoable step and hands the preview over to the page.
    private func commitLiveStrokes(_ strokes: [PKStroke], on pageView: PageView) {
        guard let canvas = pageView.canvas, !strokes.isEmpty else {
            clearPreview()
            return
        }
        let before = canvas.drawing
        var after = before
        after.strokes.append(contentsOf: strokes)
        pageView.hasSessionEdits = true
        handoffCanvas = canvas
        setPageDrawing(after, pageID: pageView.pageID, undoTo: before)
        // In case the page reports nothing (for example when it is scrolled away).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak canvas] in
            guard let self, canvas != nil, self.handoffCanvas === canvas else { return }
            self.clearPreview()
        }
    }

    /// Sets a page's ink, saves it (debounced) and registers the opposite change for Undo/Redo.
    private func setPageDrawing(_ drawing: PKDrawing, pageID: UUID, undoTo previous: PKDrawing) {
        if let pageView = pageViews.first(where: { $0.pageID == pageID }), pageView.canvas != nil {
            pageView.replaceDrawing(drawing)
        }
        model.inkChanged(pageID: pageID, drawing: drawing)
        editorUndoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.clearPreview()
                target.setPageDrawing(previous, pageID: pageID, undoTo: drawing)
            }
        }
        undoStateChanged()
    }

    private func recordProbe(_ text: String) {
        #if DEBUG
        let strokes = liveSessionPageStrokeCount
        inkProbe.accessibilityLabel = text + " page \(strokes)"
        #endif
    }

    private var liveSessionPageStrokeCount: Int {
        pageViews.indices.contains(model.currentPageIndex)
            ? pageViews[model.currentPageIndex].canvas?.drawing.strokes.count ?? 0
            : 0
    }
}

/// Cover tape for studying (like Freenotes): the Tape pen covers words; a finger tap on a strip
/// reveals what is under it (the strip turns faint) and another tap covers it again.
enum CoverTape {
    static let coveredAlpha: CGFloat = 0.97
    static let revealedAlpha: CGFloat = 0.14

    enum State { case covered, revealed }

    @MainActor static var lastTap: (date: Date, point: CGPoint)?

    /// Tape strips are monoline strokes at the tape's own opacity (PencilKit's stored point size
    /// does not tell the tape's width, so it is not used).
    static func state(of stroke: PKStroke) -> State? {
        guard stroke.ink.inkType == .monoline else { return nil }
        let alpha = stroke.ink.color.alphaComponent
        if abs(alpha - coveredAlpha) < 0.006 { return .covered }
        if abs(alpha - revealedAlpha) < 0.006 { return .revealed }
        return nil
    }

    static func hits(_ stroke: PKStroke, at point: CGPoint) -> Bool {
        guard stroke.renderBounds.insetBy(dx: -8, dy: -8).contains(point) else { return false }
        let radius = max((stroke.path.first?.size.width ?? 20) / 2, 11) + 6
        return stroke.path.interpolatedPoints(by: .distance(3)).contains { sample in
            let location = sample.location.applying(stroke.transform)
            return hypot(location.x - point.x, location.y - point.y) <= radius
        }
    }
}

private final class AlongsideOtherGestures: NSObject, UIGestureRecognizerDelegate {
    static let shared = AlongsideOtherGestures()
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

extension EditorCanvasController {
    fileprivate func setUpCoverTape() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCoverTape))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tap.cancelsTouchesInView = false
        tap.delegate = AlongsideOtherGestures.shared
        view.addGestureRecognizer(tap)
    }

    @objc private func handleCoverTape(_ recognizer: UITapGestureRecognizer) {
        if !selectionMenu.isHidden, selectionMenu.frame.contains(recognizer.location(in: view)) { return }
        guard let pageView = pageViews.first(where: { $0.bounds.contains(recognizer.location(in: $0)) }) else { return }
        requestCoverToggle(at: recognizer.location(in: pageView), pageView: pageView)
    }

    /// Both the tap recogniser and the live-ink touch handler report finger taps; one toggle each.
    fileprivate func requestCoverToggle(at point: CGPoint, pageView: PageView) {
        let now = Date()
        if let last = CoverTape.lastTap, now.timeIntervalSince(last.date) < 0.4,
           hypot(last.point.x - point.x, last.point.y - point.y) < 20 { return }
        CoverTape.lastTap = (now, point)
        guard let canvas = pageView.canvas else { return }
        // A moment later, so a dot the tap may draw (finger drawing on) has been added and can go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak pageView, weak canvas] in
            guard let self, let pageView, let canvas else { return }
            self.toggleCoverTape(at: point, tappedAt: now, pageView: pageView, canvas: canvas)
        }
    }

    private func toggleCoverTape(at point: CGPoint, tappedAt: Date, pageView: PageView, canvas: PKCanvasView) {
        let drawing = canvas.drawing
        guard let index = drawing.strokes.indices.reversed().first(where: { index in
            let stroke = drawing.strokes[index]
            // Not a dot the same tap may just have drawn (finger drawing on).
            return stroke.path.creationDate < tappedAt.addingTimeInterval(-0.6)
                && CoverTape.state(of: stroke) != nil && CoverTape.hits(stroke, at: point)
        }), let state = CoverTape.state(of: drawing.strokes[index]) else {
            #if DEBUG
            let strips = drawing.strokes.filter { CoverTape.state(of: $0) != nil }.count
            // Only when there is tape on the page, so other probes are kept.
            guard strips > 1 else { return }
            let last = drawing.strokes.last.map { "alpha \(String(format: "%.2f", $0.ink.color.alphaComponent)) width \(Int($0.path.first?.size.width ?? 0)) bounds \(NSCoder.string(for: $0.renderBounds))" } ?? ""
            recordProbe("tape miss strips \(strips) at \(Int(point.x)),\(Int(point.y)) last \(last)")
            #endif
            return
        }

        var after = drawing
        var strip = after.strokes[index]
        let alpha = state == .covered ? CoverTape.revealedAlpha : CoverTape.coveredAlpha
        strip.ink = PKInk(strip.ink.inkType, color: strip.ink.color.withAlphaComponent(alpha))
        after.strokes[index] = strip
        // A dot left by this tap with finger drawing on is removed with it.
        after.strokes.removeAll { stroke in
            stroke.path.creationDate >= tappedAt.addingTimeInterval(-0.6)
                && stroke.renderBounds.width < 24 && stroke.renderBounds.height < 24
                && stroke.renderBounds.insetBy(dx: -12, dy: -12).contains(point)
        }
        // Revealing is for studying, not an edit: saved, but not an Undo step.
        pageView.replaceDrawing(after)
        model.inkChanged(pageID: pageView.pageID, drawing: after)
        UISelectionFeedbackGenerator().selectionChanged()
        recordProbe(state == .covered ? "tape revealed" : "tape covered")
    }
}

/// One pass of the eraser over beautified text on a page.
struct TextErase {
    let pageID: UUID
    /// The page's objects when the eraser came down.
    let original: PageObjectLayer
    /// Where each letter of a text box is drawn (filled in when the eraser reaches the box).
    var letters: [UUID: [(range: NSRange, rect: CGRect)]] = [:]
    /// UTF-16 offsets of the erased letters, per text box.
    var erased: [UUID: Set<Int>] = [:]

    init(pageID: UUID, original: PageObjectLayer) {
        self.pageID = pageID
        self.original = original
    }

    /// The objects with the erased letters taken out (a box left with no letters goes).
    var result: PageObjectLayer {
        var layer = original
        for (id, offsets) in erased where !offsets.isEmpty {
            guard let text = original.object(id: id)?.text else { continue }
            let units = Array(text.utf16).enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
            var remaining = String(decoding: units, as: UTF16.self)
            while remaining.contains("  ") { remaining = remaining.replacingOccurrences(of: "  ", with: " ") }
            remaining = remaining.trimmingCharacters(in: .whitespaces)
            if remaining.isEmpty {
                _ = layer.remove(id)
            } else {
                _ = layer.update(id) { $0.text = remaining }
            }
        }
        return layer
    }
}

// MARK: - Lasso selection

/// Ink and page objects chosen with the lasso on one page.
struct InkSelection {
    let pageID: UUID
    /// Indices into the page's strokes (valid while the stroke count is `strokeCount`).
    var strokeIndices: [Int]
    var objectIDs: [UUID]
    var box: CGRect
    var strokeCount: Int
    /// The page's ink when the current drag began (each step starts from it, so nothing drifts).
    var dragStart: PKDrawing?
}

/// What was copied with the lasso (kept while the app runs; pasted into any page).
@MainActor
enum InkClipboard {
    static var strokes: [PKStroke] = []
    static var objects: [PageObject] = []
    static var box: CGRect = .zero
    static var documentID: UUID?

    static var isEmpty: Bool { strokes.isEmpty && objects.isEmpty }
}

extension EditorCanvasController {
    fileprivate func setUpSelection() {
        selectionOverlay.onTransform = { [weak self] change, ended, kind in
            self?.transformSelection(change, ended: ended, kind: kind)
        }
        selectionMenu.isHidden = true
        view.addSubview(selectionMenu)
        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            center.addObserver(self, selector: #selector(selectionUndone), name: name, object: editorUndoManager)
        }
    }

    @objc private func selectionUndone() {
        clearSelection()
    }

    // MARK: Drawing the lasso

    fileprivate func beginLasso(_ touch: UITouch) {
        let point = touch.location(in: contentView)
        guard let pageView = pageViews.first(where: { $0.frame.contains(point) }), pageView.canvas != nil else { return }
        let local = touch.location(in: pageView)
        // On the selection: the selection's own drag handles it.
        if let selection = inkSelection, selection.pageID == pageView.pageID, selectionOverlay.grabs(local) { return }
        clearSelection()
        let layer = CAShapeLayer()
        let purple = UIColor(red: 0.55, green: 0.30, blue: 0.95, alpha: 1)
        layer.fillColor = purple.withAlphaComponent(0.07).cgColor
        layer.strokeColor = purple.cgColor
        layer.lineWidth = 1.5
        layer.lineJoin = .round
        layer.lineDashPattern = [6, 4]
        pageView.layer.addSublayer(layer)
        lassoDraft = (pageView, layer, [local])
        updateLassoPath()
    }

    fileprivate func updateLassoPath() {
        guard let draft = lassoDraft, let first = draft.points.first else { return }
        let path = UIBezierPath()
        path.move(to: first)
        for point in draft.points.dropFirst() { path.addLine(to: point) }
        path.close()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        draft.layer.path = path.cgPath
        CATransaction.commit()
    }

    fileprivate func finishLasso() {
        guard let draft = lassoDraft, let first = draft.points.first, let last = draft.points.last,
              let canvas = draft.pageView.canvas else { return }
        lassoDraft = nil
        draft.layer.removeFromSuperlayer()
        let pageView = draft.pageView
        let xs = draft.points.map(\.x), ys = draft.points.map(\.y)
        let extent = max((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
        if extent < 10 {
            // A tap with the lasso: offer Paste there.
            if !InkClipboard.isEmpty { showPasteMenu(at: last, on: pageView) }
            return
        }
        // A loop selects what it surrounds; a straight drag selects the rectangle it spans.
        let length = zip(draft.points, draft.points.dropFirst()).reduce(0.0) { $0 + Double(hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)) }
        let chord = Double(hypot(last.x - first.x, last.y - first.y))
        var polygon = draft.points.map { PagePoint(x: Double($0.x), y: Double($0.y)) }
        if chord > length * 0.6 {
            let rect = CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))
            polygon = [PagePoint(x: rect.minX, y: rect.minY), PagePoint(x: rect.maxX, y: rect.minY),
                       PagePoint(x: rect.maxX, y: rect.maxY), PagePoint(x: rect.minX, y: rect.maxY)]
        }

        let drawing = canvas.drawing
        let strokeIndices = drawing.strokes.indices.filter { index in
            let stroke = drawing.strokes[index]
            let points = stroke.path.interpolatedPoints(by: .distance(6)).map { sample -> PagePoint in
                let location = sample.location.applying(stroke.transform)
                return PagePoint(x: Double(location.x), y: Double(location.y))
            }
            return InkGeometry.lassoContains(polygon, stroke: points)
        }
        let layer = model.objects(for: pageView.pageID)
        let objectIDs = layer.objects.filter { !$0.isLocked && InkGeometry.polygon(polygon, contains: $0.frame.center) }.map(\.id)
        guard !strokeIndices.isEmpty || !objectIDs.isEmpty else {
            recordProbe("lasso empty")
            return
        }
        select(strokeIndices: strokeIndices, objectIDs: objectIDs, on: pageView)
        recordProbe("lasso selected \(strokeIndices.count) strokes \(objectIDs.count) objects")
    }

    // MARK: Erasing beautified handwriting

    /// The eraser takes away the letters of beautified handwriting it touches, like ink; write
    /// the letter again and it goes back into the word (see `EditorModel.insertRecognizedText`).
    fileprivate func eraseTextBoxes(under touch: UITouch) {
        let point = touch.location(in: contentView)
        guard let pageView = pageViews.first(where: { $0.frame.contains(point) }) else { return }
        let local = touch.location(in: pageView)
        let pagePoint = PagePoint(x: Double(local.x), y: Double(local.y))
        if textErase?.pageID != pageView.pageID {
            commitErasedTextBoxes()
            textErase = TextErase(pageID: pageView.pageID, original: model.objects(for: pageView.pageID))
        }
        guard var erase = textErase else { return }
        var changed = false
        for object in erase.original.objects where object.textStyle != nil && !object.isLocked {
            guard object.frame.cgRect.insetBy(dx: -4, dy: -4).contains(local), let text = object.text else { continue }
            if object.rotation != 0 {
                // Turned text: the whole box goes.
                if object.contains(pagePoint) {
                    erase.erased[object.id] = Set(0..<(text as NSString).length)
                    changed = true
                }
                continue
            }
            if erase.letters[object.id] == nil {
                let style = HandwritingStyle(encoded: object.textStyle) ?? InkToText.style
                erase.letters[object.id] = style.characterRects(text, size: CGFloat(object.fontSize ?? 18),
                                                                in: object.frame.cgRect.insetBy(dx: 4, dy: 4))
            }
            for letter in erase.letters[object.id] ?? [] where letter.rect.insetBy(dx: -2, dy: -3).contains(local) {
                let before = erase.erased[object.id, default: []].count
                erase.erased[object.id, default: []].formUnion(letter.range.location..<(letter.range.location + letter.range.length))
                changed = changed || erase.erased[object.id, default: []].count != before
            }
        }
        textErase = erase
        // Gone at once on screen; saved when the eraser lifts.
        if changed { pageView.objectsView?.setLayer(erase.result) }
    }

    fileprivate func commitErasedTextBoxes() {
        guard let erase = textErase else { return }
        textErase = nil
        let letters = erase.erased.values.reduce(0) { $0 + $1.count }
        guard letters > 0 else { return }
        model.commitObjects(erase.result, pageID: erase.pageID)
        recordProbe("eraser removed \(letters) letters")
    }

    // MARK: Showing the selection

    private func selectionBox(strokeIndices: [Int], objectIDs: [UUID], drawing: PKDrawing, layer: PageObjectLayer) -> CGRect {
        var box = CGRect.null
        for index in strokeIndices where drawing.strokes.indices.contains(index) {
            box = box.union(drawing.strokes[index].renderBounds)
        }
        for id in objectIDs {
            guard let object = layer.object(id: id) else { continue }
            let frame = object.frame.cgRect
            let turned = frame.applying(CGAffineTransform(translationX: frame.midX, y: frame.midY)
                .rotated(by: CGFloat(object.rotation) * .pi / 180)
                .translatedBy(x: -frame.midX, y: -frame.midY))
            box = box.union(turned)
        }
        return box
    }

    private func select(strokeIndices: [Int], objectIDs: [UUID], on pageView: PageView) {
        guard let canvas = pageView.canvas else { return }
        let drawing = canvas.drawing
        let box = selectionBox(strokeIndices: strokeIndices, objectIDs: objectIDs, drawing: drawing,
                               layer: model.objects(for: pageView.pageID))
        guard !box.isNull else { return }
        inkSelection = InkSelection(pageID: pageView.pageID, strokeIndices: strokeIndices, objectIDs: objectIDs,
                                    box: box, strokeCount: drawing.strokes.count)
        selectionOverlay.frame = pageView.bounds
        selectionOverlay.box = box
        pageView.addSubview(selectionOverlay)
        UISelectionFeedbackGenerator().selectionChanged()
        showSelectionMenu()
    }

    func clearSelection() {
        guard inkSelection != nil || !selectionMenu.isHidden else { return }
        inkSelection = nil
        selectionOverlay.removeFromSuperview()
        selectionMenu.isHidden = true
    }

    /// The selection, if the page still has the strokes it was made from.
    private var validSelection: (selection: InkSelection, pageView: PageView, canvas: PKCanvasView)? {
        guard let selection = inkSelection,
              let pageView = pageViews.first(where: { $0.pageID == selection.pageID }),
              let canvas = pageView.canvas, canvas.drawing.strokes.count == selection.strokeCount else {
            clearSelection()
            return nil
        }
        return (selection, pageView, canvas)
    }

    private func showSelectionMenu() {
        selectionMenu.show([
            .init(id: "copy", title: String(localized: "Copy"), symbol: "doc.on.doc", isDestructive: false) { [weak self] in self?.copySelection() },
            .init(id: "cut", title: String(localized: "Cut"), symbol: "scissors", isDestructive: false) { [weak self] in self?.cutSelection() },
            .init(id: "duplicate", title: String(localized: "Duplicate"), symbol: "plus.square.on.square", isDestructive: false) { [weak self] in self?.duplicateSelection() },
            .init(id: "translate", title: String(localized: "Translate"), symbol: "translate", isDestructive: false) { [weak self] in self?.translateSelection() },
            .init(id: "delete", title: String(localized: "Delete"), symbol: "trash", isDestructive: true) { [weak self] in self?.deleteSelection() }
        ])
        selectionMenu.isHidden = false
        view.bringSubviewToFront(selectionMenu)
        placeSelectionMenu()
    }

    private func showPasteMenu(at point: CGPoint, on pageView: PageView) {
        let pageID = pageView.pageID
        selectionMenu.show([
            .init(id: "paste", title: String(localized: "Paste"), symbol: "doc.on.clipboard", isDestructive: false) { [weak self] in
                self?.selectionMenu.isHidden = true
                self?.paste(at: point, pageID: pageID)
            }
        ])
        selectionMenu.isHidden = false
        view.bringSubviewToFront(selectionMenu)
        selectionMenu.place(near: pageView.convert(CGRect(origin: point, size: .zero), to: view), in: view.bounds)
    }

    fileprivate func placeSelectionMenu() {
        guard let selection = inkSelection, !selectionMenu.isHidden,
              let pageView = pageViews.first(where: { $0.pageID == selection.pageID }) else { return }
        selectionMenu.place(near: pageView.convert(selection.box.insetBy(dx: -6, dy: -6), to: view), in: view.bounds)
    }

    // MARK: Moving and resizing

    private func transformed(_ drawing: PKDrawing, layer: PageObjectLayer, selection: InkSelection,
                             by change: CGAffineTransform) -> (PKDrawing, PageObjectLayer) {
        var drawing = drawing
        for index in selection.strokeIndices where drawing.strokes.indices.contains(index) {
            drawing.strokes[index].transform = drawing.strokes[index].transform.concatenating(change)
        }
        var layer = layer
        let scale = Double(hypot(change.a, change.b))
        for id in selection.objectIDs {
            _ = layer.update(id) { object in
                let frame = object.frame.cgRect.applying(change)
                object.frame = PageRect(x: Double(frame.minX), y: Double(frame.minY),
                                        width: Double(frame.width), height: Double(frame.height))
                if let size = object.fontSize { object.fontSize = size * scale }
                if let width = object.lineWidth { object.lineWidth = width * scale }
            }
        }
        return (drawing, layer)
    }

    private func transformSelection(_ change: CGAffineTransform, ended: Bool, kind: SelectionOverlayView.Drag) {
        guard let valid = validSelection else { return }
        var selection = valid.selection
        let pageView = valid.pageView, canvas = valid.canvas
        if !ended { selectionMenu.isHidden = true }
        if selection.dragStart == nil {
            selection.dragStart = canvas.drawing
            inkSelection = selection
        }
        // Every step starts from the state before the drag; the model's objects only change at the end.
        let savedDrawing = selection.dragStart ?? canvas.drawing
        let savedLayer = model.objects(for: selection.pageID)
        let (drawing, layer) = transformed(savedDrawing, layer: savedLayer, selection: selection, by: change)
        guard ended else {
            pageView.replaceDrawing(drawing)
            pageView.objectsView?.setLayer(layer)
            return
        }
        selection.dragStart = nil
        if change != .identity {
            setPageDrawing(drawing, pageID: selection.pageID, undoTo: savedDrawing)
            if layer != savedLayer { model.commitObjects(layer, pageID: selection.pageID) }
            let isMove: Bool
            if case .move = kind { isMove = true } else { isMove = false }
            recordProbe(isMove ? "selection moved" : "selection resized")
        } else {
            pageView.replaceDrawing(savedDrawing)
            pageView.objectsView?.setLayer(savedLayer)
        }
        var updated = selection
        updated.box = selection.box.applying(change)
        updated.strokeCount = drawing.strokes.count
        inkSelection = updated
        selectionOverlay.box = updated.box
        showSelectionMenu()
    }

    // MARK: Menu actions

    private func copySelection() {
        guard let (selection, _, canvas) = validSelection else { return }
        let drawing = canvas.drawing
        InkClipboard.strokes = selection.strokeIndices.filter { drawing.strokes.indices.contains($0) }.map { drawing.strokes[$0] }
        let layer = model.objects(for: selection.pageID)
        InkClipboard.objects = selection.objectIDs.compactMap { layer.object(id: $0) }
        InkClipboard.box = selection.box
        InkClipboard.documentID = model.documentID
        // Other apps get a picture of the handwriting.
        if !InkClipboard.strokes.isEmpty {
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = PKDrawing(strokes: InkClipboard.strokes).image(from: selection.box.insetBy(dx: -8, dy: -8), scale: 2)
            }
            UIPasteboard.general.image = image
        }
        recordProbe("selection copied \(InkClipboard.strokes.count) strokes \(InkClipboard.objects.count) objects")
    }

    private func deleteSelection(probe: Bool = true) {
        guard let (selection, _, canvas) = validSelection else { return }
        let before = canvas.drawing
        var after = before
        let removed = Set(selection.strokeIndices)
        after.strokes = before.strokes.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        if !removed.isEmpty { setPageDrawing(after, pageID: selection.pageID, undoTo: before) }
        var layer = model.objects(for: selection.pageID)
        for id in selection.objectIDs { _ = layer.remove(id) }
        if !selection.objectIDs.isEmpty { model.commitObjects(layer, pageID: selection.pageID) }
        clearSelection()
        if probe { recordProbe("selection deleted") }
    }

    private func cutSelection() {
        copySelection()
        deleteSelection(probe: false)
        recordProbe("selection cut")
    }

    private func duplicateSelection() {
        guard let (selection, _, _) = validSelection else { return }
        copySelection()
        paste(at: CGPoint(x: selection.box.midX + 28, y: selection.box.midY + 28), pageID: selection.pageID)
    }

    /// Puts the copied ink and objects on a page, centred on `point`, and selects them.
    private func paste(at point: CGPoint, pageID: UUID) {
        guard !InkClipboard.isEmpty, let pageView = pageViews.first(where: { $0.pageID == pageID }),
              let canvas = pageView.canvas else { return }
        let shift = CGAffineTransform(translationX: point.x - InkClipboard.box.midX, y: point.y - InkClipboard.box.midY)
        let before = canvas.drawing
        var after = before
        let firstNew = after.strokes.count
        for (offset, stroke) in InkClipboard.strokes.enumerated() {
            var copy = stroke
            copy.transform = stroke.transform.concatenating(shift)
            // A new stroke of its own (handwriting tools tell strokes apart by this date).
            copy.path = PKStrokePath(controlPoints: Array(stroke.path), creationDate: Date().addingTimeInterval(Double(offset) * 0.001))
            after.strokes.append(copy)
        }
        var layer = model.objects(for: pageID)
        var newIDs: [UUID] = []
        for object in InkClipboard.objects {
            // Pictures live in their own notebook's files.
            if object.kind == .image, InkClipboard.documentID != model.documentID { continue }
            var copy = object
            copy.id = UUID()
            let frame = object.frame.cgRect.applying(shift)
            copy.frame = PageRect(x: Double(frame.minX), y: Double(frame.minY), width: Double(frame.width), height: Double(frame.height))
            layer.add(copy)
            newIDs.append(copy.id)
        }
        if after.strokes.count > firstNew { setPageDrawing(after, pageID: pageID, undoTo: before) }
        if !newIDs.isEmpty { model.commitObjects(layer, pageID: pageID) }
        let newIndices = Array(firstNew..<after.strokes.count)
        clearSelection()
        select(strokeIndices: newIndices, objectIDs: newIDs, on: pageView)
        recordProbe("selection pasted \(newIndices.count) strokes \(newIDs.count) objects")
    }

    private func translateSelection() {
        guard let (selection, _, _) = validSelection else { return }
        let layer = model.objects(for: selection.pageID)
        let texts = selection.objectIDs.compactMap { layer.object(id: $0)?.text }.filter { !$0.isEmpty }
        let screen = screenRect(of: selection.box, onPage: selection.pageID)
        if selection.strokeIndices.isEmpty, !texts.isEmpty {
            // Typed or beautified text: translate it as it is, no reading needed.
            model.translation = TranslationRequest(text: texts.joined(separator: "\n"), pageID: selection.pageID,
                                                   area: selection.box, screenRect: screen)
        } else {
            model.translateArea(selection.box, pageID: selection.pageID, screenRect: screen)
        }
        recordProbe("selection translate")
    }
}
