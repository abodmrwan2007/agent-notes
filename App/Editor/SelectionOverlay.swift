import UIKit

/// The lasso selection on a page: a moving dashed box with four round corner handles. Drag
/// inside the box to move what is selected; drag a corner to make it bigger or smaller (it keeps
/// its proportions). Lives on top of a page, in page coordinates; touches outside the box pass
/// through to the page.
final class SelectionOverlayView: UIView, UIGestureRecognizerDelegate {
    enum Drag {
        case move
        /// Scaling around the opposite corner.
        case resize(anchor: CGPoint, corner: CGPoint)
    }

    /// The selected area before the current drag.
    var box: CGRect = .zero {
        didSet { layoutBox() }
    }
    /// Called while dragging (ended false) and once at the end (ended true) with the change.
    var onTransform: ((CGAffineTransform, _ ended: Bool, _ kind: Drag) -> Void)?

    private let outline = CAShapeLayer()
    private var handles: [CAShapeLayer] = []
    /// For UI tests: where the selection is.
    private let marker = UIView()
    private var drag: Drag?
    private var shownBox: CGRect = .zero
    private static let handleRadius: CGFloat = 9
    private static let grabReach: CGFloat = 26

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        let purple = UIColor(red: 0.55, green: 0.30, blue: 0.95, alpha: 1)
        outline.fillColor = purple.withAlphaComponent(0.06).cgColor
        outline.strokeColor = purple.cgColor
        outline.lineWidth = 1.5
        outline.lineDashPattern = [7, 5]
        let march = CABasicAnimation(keyPath: "lineDashPhase")
        march.fromValue = 0
        march.toValue = 24
        march.duration = 0.8
        march.repeatCount = .infinity
        outline.add(march, forKey: "march")
        layer.addSublayer(outline)
        for _ in 0..<4 {
            let handle = CAShapeLayer()
            handle.fillColor = UIColor.white.cgColor
            handle.strokeColor = purple.cgColor
            handle.lineWidth = 2
            handle.shadowColor = UIColor.black.cgColor
            handle.shadowOpacity = 0.2
            handle.shadowRadius = 2
            handle.shadowOffset = CGSize(width: 0, height: 1)
            layer.addSublayer(handle)
            handles.append(handle)
        }
        marker.isUserInteractionEnabled = false
        marker.isAccessibilityElement = true
        marker.accessibilityIdentifier = "selection.box"
        marker.accessibilityLabel = "Selection"
        addSubview(marker)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The box as shown, including a drag in progress.
    private func layoutBox(_ shown: CGRect? = nil) {
        let rect = (shown ?? box).insetBy(dx: -6, dy: -6)
        shownBox = rect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.path = UIBezierPath(roundedRect: rect, cornerRadius: 6).cgPath
        for (handle, corner) in zip(handles, corners(of: rect)) {
            let r = Self.handleRadius
            handle.path = UIBezierPath(ovalIn: CGRect(x: corner.x - r, y: corner.y - r, width: r * 2, height: r * 2)).cgPath
        }
        CATransaction.commit()
        marker.frame = rect
    }

    private func corners(of rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }

    /// Whether a touch at `point` belongs to the selection (box or a handle).
    func grabs(_ point: CGPoint) -> Bool {
        shownBox.insetBy(dx: -Self.grabReach, dy: -Self.grabReach).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        grabs(point) ? self : nil
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let location = recognizer.location(in: self)
        let rect = shownBox
        let cornerPoints = corners(of: rect)
        if let index = cornerPoints.indices.min(by: { hypot(cornerPoints[$0].x - location.x, cornerPoints[$0].y - location.y)
                                                      < hypot(cornerPoints[$1].x - location.x, cornerPoints[$1].y - location.y) }),
           hypot(cornerPoints[index].x - location.x, cornerPoints[index].y - location.y) <= Self.grabReach {
            drag = .resize(anchor: cornerPoints[(index + 2) % 4], corner: cornerPoints[index])
            return true
        }
        guard rect.insetBy(dx: -Self.grabReach / 2, dy: -Self.grabReach / 2).contains(location) else { return false }
        drag = .move
        return true
    }

    /// Dragging the selection wins over scrolling the page.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        otherGestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer.view is UIScrollView
    }

    private func transform(for translation: CGPoint) -> CGAffineTransform {
        switch drag ?? .move {
        case .resize(let anchor, let corner):
            let dx = corner.x - anchor.x, dy = corner.y - anchor.y
            let lengthSquared = max(dx * dx + dy * dy, 1)
            let current = CGPoint(x: corner.x + translation.x, y: corner.y + translation.y)
            let projected = ((current.x - anchor.x) * dx + (current.y - anchor.y) * dy) / lengthSquared
            let scale = min(max(projected, 0.15), 8)
            return CGAffineTransform(translationX: anchor.x, y: anchor.y)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -anchor.x, y: -anchor.y)
        case .move:
            return CGAffineTransform(translationX: translation.x, y: translation.y)
        }
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let drag else { return }
        let change = transform(for: recognizer.translation(in: self))
        switch recognizer.state {
        case .changed:
            layoutBox(box.applying(change))
            onTransform?(change, false, drag)
        case .ended:
            self.drag = nil
            onTransform?(change, true, drag)
        case .cancelled, .failed:
            self.drag = nil
            layoutBox()
            onTransform?(.identity, true, drag)
        default:
            break
        }
    }
}

/// The floating menu of a lasso selection (Copy, Cut, Duplicate, Delete, Translate) or, on a tap
/// with the lasso, Paste.
final class SelectionMenuView: UIView {
    struct Item {
        let id: String
        let title: String
        let symbol: String
        let isDestructive: Bool
        let action: () -> Void
    }

    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.97)
        layer.cornerRadius = 18
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        stack.axis = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ items: [Item]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: item.symbol,
                                          withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
            configuration.title = item.title
            configuration.imagePlacement = .top
            configuration.imagePadding = 3
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
                return attributes
            }
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
            configuration.baseForegroundColor = item.isDestructive ? .systemRed : UIColor(red: 0.45, green: 0.25, blue: 0.85, alpha: 1)
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in item.action() })
            button.accessibilityIdentifier = "selection.\(item.id)"
            stack.addArrangedSubview(button)
        }
        let size = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        bounds.size = size
    }

    /// Above `rect` (view coordinates), or below it when there is no room above.
    func place(near rect: CGRect, in container: CGRect) {
        let size = bounds.size
        var y = rect.minY - size.height - 14
        if y < container.minY + 8 { y = rect.maxY + 14 }
        y = min(max(y, container.minY + 8), container.maxY - size.height - 8)
        let x = min(max(rect.midX - size.width / 2, container.minX + 8), container.maxX - size.width - 8)
        frame.origin = CGPoint(x: x, y: y)
    }
}
