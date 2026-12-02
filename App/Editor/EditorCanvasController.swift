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
            touchObserver.fingerWrites = allowsFingerDrawing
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
        view.addGestureRecognizer(touchObserver)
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
        touchObserver.isWritingTool = tool is PKInkingTool && model.tool.kind != .laser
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
        for pageView in pageViews {
            pageView.setInteraction(mode)
        }
        applyDrawingPolicy()
        applyRuler()
        guideView?.isHidden = mode != .ink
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

    private let touchObserver = TouchSpeedObserver(target: nil, action: nil)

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

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let pageView = canvasView.superview as? PageView, !pageView.isApplyingDrawing else { return }
        pageView.hasSessionEdits = true
        let drawing = canvasView.drawing

        // Exactly one new stroke drawn with a pen, pencil or highlighter: erase, snap or smooth.
        let addedOneStroke = drawing.strokes.count == pageView.strokeCount + 1
        pageView.strokeCount = drawing.strokes.count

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
