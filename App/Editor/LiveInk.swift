import AgentNotesCore
import PencilKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What the pen is for one stroke, fixed when the stroke begins. The live preview and the saved
/// strokes are both built from this and the same samples, so they are identical.
struct BrushSpec {
    let style: PenStyle
    let inkType: PKInkingTool.InkType
    /// Colour including the pen's opacity.
    let color: UIColor
    let width: CGFloat
    let effect: PenEffect
    /// Fixes the glitter sparkles of this stroke.
    let seed: UInt64
    let creationDate: Date

    /// Inks whose thickness follows the pressure of the pen.
    var followsPressure: Bool {
        switch inkType {
        case .monoline, .marker: return false
        default: return true
        }
    }

    /// The brush for the current tool, or nil for tools that do not leave ink of their own.
    static func current(_ tool: ToolState) -> BrushSpec? {
        guard [.pen, .highlighter, .shapes].contains(tool.kind), let style = tool.style else { return nil }
        let base = tool.kind == .shapes ? tool.penColor : tool.color
        let opacity = style == .tape ? CoverTape.coveredAlpha : tool.opacity(of: style)
        let now = Date()
        return BrushSpec(
            style: style, inkType: style.inkType, color: base.withAlphaComponent(opacity),
            width: tool.width(of: style), effect: tool.kind == .shapes ? .none : style.effect,
            seed: UInt64(now.timeIntervalSinceReferenceDate * 1000) & 0xFFFF_FFFF, creationDate: now)
    }
}

/// One point of the pen: page position, time and what the Pencil reports.
struct LiveSample {
    var location: CGPoint
    var time: TimeInterval
    /// 0…1 (0.5 for fingers, which have no pressure).
    var force: CGFloat
    var azimuth: CGFloat
    var altitude: CGFloat

    init(location: CGPoint, time: TimeInterval, force: CGFloat, azimuth: CGFloat, altitude: CGFloat) {
        self.location = location
        self.time = time
        self.force = force
        self.azimuth = azimuth
        self.altitude = altitude
    }

    init(touch: UITouch, in view: UIView) {
        location = touch.location(in: view)
        time = touch.timestamp
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            force = min(max(touch.force / touch.maximumPossibleForce, 0), 1)
        } else {
            force = 0.5
        }
        azimuth = touch.type == .pencil ? touch.azimuthAngle(in: view) : 0
        altitude = touch.type == .pencil ? touch.altitudeAngle : .pi / 2
    }
}

/// Builds PencilKit strokes from pen samples, for the preview and the saved ink alike.
enum LiveInkBuilder {
    static func baseStroke(_ spec: BrushSpec, _ samples: [LiveSample]) -> PKStroke {
        var points = samples
        // A tap (the dot of a letter) leaves a dot.
        if points.count == 1, var dot = points.first {
            dot.location.x += 0.5
            dot.time += 0.001
            points.append(dot)
        }
        let start = points.first?.time ?? 0
        let control = points.map { sample in
            let scale = spec.followsPressure ? 0.55 + 0.9 * sample.force : 1
            return PKStrokePoint(
                location: sample.location, timeOffset: sample.time - start,
                size: CGSize(width: spec.width * scale, height: spec.width * scale),
                opacity: 1, force: sample.force, azimuth: sample.azimuth, altitude: sample.altitude)
        }
        return PKStroke(
            ink: PKInk(spec.inkType, color: spec.color),
            path: PKStrokePath(controlPoints: control, creationDate: spec.creationDate),
            transform: .identity, mask: nil)
    }

    /// The ink a freehand stroke leaves.
    static func strokes(_ spec: BrushSpec, _ samples: [LiveSample]) -> [PKStroke] {
        guard !samples.isEmpty else { return [] }
        let base = baseStroke(spec, samples)
        guard spec.effect != .none else { return [base] }
        return PenEffects.apply(spec.effect, to: base, width: spec.width, seed: spec.seed) ?? [base]
    }

    /// The ink of a corrected shape (its outline, possibly resized or turned), in the same pen.
    static func shapeStrokes(_ spec: BrushSpec, _ outline: [PagePoint], _ samples: [LiveSample]) -> [PKStroke] {
        let shaped = PenEffects.stroke(along: outline, like: baseStroke(spec, samples))
        guard spec.effect != .none, spec.effect != .straight else { return [shaped] }
        return PenEffects.apply(spec.effect, to: shaped, width: spec.width, seed: spec.seed) ?? [shaped]
    }
}

/// Watches the pen on the editor without taking part in the touch: it never recognizes, never
/// cancels and never delays touches, so PencilKit, scrolling and zooming work as before.
final class LiveInkRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var acceptsFinger = false
    var onBegin: ((UITouch, UIEvent) -> Void)?
    var onMove: ((UITouch, UIEvent) -> Void)?
    var onEnd: ((UITouch, UIEvent) -> Void)?
    var onCancel: (() -> Void)?
    private weak var tracked: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    private func counts(_ touch: UITouch) -> Bool {
        touch.type == .pencil || (acceptsFinger && touch.type == .direct)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil {
            // A second finger (pinch or two-finger scroll) ends the stroke without ink.
            if touches.contains(where: counts) {
                tracked = nil
                onCancel?()
            }
            return
        }
        guard let touch = touches.first(where: counts) else { return }
        tracked = touch
        onBegin?(touch, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        onMove?(touch, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = tracked, touches.contains(touch) {
            tracked = nil
            onEnd?(touch, event)
        }
        if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true {
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = tracked, touches.contains(touch) {
            tracked = nil
            onCancel?()
        }
        state = .failed
    }

    override func reset() {
        tracked = nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// The stroke being drawn right now.
final class LiveInkSession {
    enum Owner {
        /// PencilKit draws the ink; the session only watches for a held pen.
        case pencilKit
        /// This app draws the ink (effect pens, or after a shape correction).
        case engine
    }

    let id = UUID()
    weak var pageView: PageView?
    weak var canvas: PKCanvasView?
    let spec: BrushSpec
    var owner: Owner
    var samples: [LiveSample] = []
    /// The corrected shape shown while the pen is still down.
    var shape: RecognizedShape?
    /// Screen point where the pen last came to rest (the hold timer counts from there).
    var restPoint: CGPoint
    /// Where the pen rested (page) when the shape appeared: moving from there resizes or turns it.
    var shapeGrab: CGPoint = .zero
    var lastScreenPoint: CGPoint
    var lastTime: TimeInterval
    var holdTimer: Timer?
    var previewUpdates = 0
    var shapeShownWhileDown = false
    /// Strokes on screen in the preview right now.
    var previewStrokes: [PKStroke] = []

    init(pageView: PageView, canvas: PKCanvasView, spec: BrushSpec, owner: Owner, screenPoint: CGPoint, time: TimeInterval) {
        self.pageView = pageView
        self.canvas = canvas
        self.spec = spec
        self.owner = owner
        self.restPoint = screenPoint
        self.lastScreenPoint = screenPoint
        self.lastTime = time
    }

    /// The ink to show (and, when the pen lifts, to save).
    var inkStrokes: [PKStroke] {
        if let shape {
            let current = samples.last?.location ?? shapeGrab
            let outline = InkGeometry.adjustedOutline(
                shape, grab: PagePoint(x: Double(shapeGrab.x), y: Double(shapeGrab.y)),
                current: PagePoint(x: Double(current.x), y: Double(current.y)))
            return LiveInkBuilder.shapeStrokes(spec, outline, samples)
        }
        return LiveInkBuilder.strokes(spec, samples)
    }
}

/// Seconds the pen must rest at the end of a stroke before the shape is corrected.
enum LiveInkTiming {
    static var holdDuration: TimeInterval { ShapeHold.duration }
    /// How far (screen points) the hand may tremble while resting.
    static let restTolerance: CGFloat = 6
    /// Shapes smaller than this (page points) are never corrected: dots, letters, short dashes.
    static let minimumShapeSize = 24.0
}
