import AgentNotesCore
import PencilKit
import UIKit

/// Rebuilds a finished stroke for pens with an effect (dashed, dotted, rainbow…). PencilKit draws
/// the plain stroke while writing; when the pen lifts, the stroke is replaced by the effect's
/// strokes. They are ordinary PencilKit strokes afterwards: erasable, movable, exported.
enum PenEffects {
    /// Builds the strokes a pen with an effect leaves on the page. Used both for the live preview
    /// while the pen is down and for the saved result, so the two are the same strokes.
    /// Everything depends only on the path so far, measured along the paper, `width` (the pen's
    /// thickness) and `seed` (fixed per stroke): adding points never changes what is already drawn.
    static func apply(_ effect: PenEffect, to stroke: PKStroke, width: CGFloat? = nil, seed: UInt64? = nil) -> [PKStroke]? {
        let points = Array(stroke.path)
        guard points.count >= 2 else { return nil }
        let width = width ?? (points.map(\.size.width).max() ?? 4)
        let seed = seed ?? UInt64(abs(stroke.path.creationDate.timeIntervalSinceReferenceDate * 1000))
        let base = stroke.ink.color
        var result: [PKStroke]
        switch effect {
        case .none:
            return nil
        case .straight:
            guard let first = points.first, let last = points.last else { return nil }
            result = [make(like: stroke, points: [first, interpolate(first, last, 0.5), last])]
        case .dashed:
            let dash = max(width * 2.5, 8)
            let gap = max(width * 1.6, 6)
            result = pieces(of: points, on: dash, off: gap).map { make(like: stroke, points: $0) }
        case .dotted:
            let spacing = max(width * 2.2, 6)
            result = samples(of: points, every: spacing).map { point in
                make(like: stroke, points: [point, moved(point, dx: 0.6, dy: 0)], widthScale: 1.25)
            }
        case .rainbow:
            // One hue step per fixed distance on the paper, whatever the speed of the hand.
            let step = max(width * 3, 14)
            result = pieces(of: points, on: step, off: 0).enumerated().map { index, part in
                let hue = CGFloat(index % 12) / 12
                return make(like: stroke, points: part, color: UIColor(hue: hue, saturation: 0.85, brightness: 0.95, alpha: base.alphaComponent))
            }
        case .gradient:
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            let step = max(width * 3, 12)
            result = pieces(of: points, on: step, off: 0).enumerated().map { index, part in
                // Goes from the ink colour to a neighbouring hue and back every 40 steps.
                let phase = CGFloat(index % 40) / 40
                let shift = (phase < 0.5 ? phase : 1 - phase) * 0.7
                let color = UIColor(
                    hue: (hue + shift).truncatingRemainder(dividingBy: 1),
                    saturation: max(saturation, 0.6), brightness: max(brightness, 0.75), alpha: alpha)
                return make(like: stroke, points: part, color: color)
            }
        case .neon:
            // A soft halo in the ink colour, a brighter body and a light core.
            result = [
                make(like: stroke, points: points, color: base.withAlphaComponent(0.18 * base.alphaComponent), widthScale: 4.2),
                make(like: stroke, points: points, color: base.withAlphaComponent(0.35 * base.alphaComponent), widthScale: 2.6),
                make(like: stroke, points: points, color: base.withAlphaComponent(0.9 * base.alphaComponent), widthScale: 1.3),
                make(like: stroke, points: points, color: base.blended(with: .white, amount: 0.8).withAlphaComponent(base.alphaComponent), widthScale: 0.5)
            ]
        case .doubleLine:
            result = [
                make(like: stroke, points: points, color: base, widthScale: 1.9),
                make(like: stroke, points: points, color: .white, widthScale: 0.9)
            ]
        case .glitter:
            result = [stroke]
            for (index, point) in samples(of: points, every: max(width * 1.4, 4)).enumerated() {
                // Each sparkle's position depends only on its place along the stroke.
                var generator = SeededRandom(seed: seed &+ UInt64(index) &* 2_654_435_761)
                for _ in 0..<2 {
                    let dot = moved(
                        point,
                        dx: CGFloat(generator.next(in: -1...1)) * width * 1.8,
                        dy: CGFloat(generator.next(in: -1...1)) * width * 1.8)
                    let end = moved(dot, dx: 0.5, dy: 0)
                    // Gold and light flecks of the ink, visible on white paper.
                    let gold = UIColor(red: 0.98, green: 0.78, blue: 0.22, alpha: 1)
                    let sparkle = generator.next(in: 0...1) > 0.5 ? gold : base.blended(with: .white, amount: 0.45)
                    let size = CGFloat(generator.next(in: 0.55...0.9))
                    result.append(make(like: stroke, points: [dot, end], color: sparkle, widthScale: size))
                }
            }
        }
        // Very short marks (dots, taps) still leave ink.
        return result.isEmpty ? [stroke] : result
    }

    /// The shapes tool: the stroke becomes the recognised shape, or a straight line.
    static func snapToShape(_ stroke: PKStroke) -> PKStroke? {
        let points = Array(stroke.path)
        guard points.count >= 2, let first = points.first, let last = points.last else { return nil }
        let locations = points.map { PagePoint(x: Double($0.location.x), y: Double($0.location.y)) }
        if let shape = InkGeometry.recognizeShape(locations) {
            return Self.stroke(for: shape, like: stroke)
        }
        return make(like: stroke, points: [first, interpolate(first, last, 0.5), last])
    }

    /// A stroke along an ideal shape, with the pen, colour and typical pressure of `stroke`.
    static func stroke(for shape: RecognizedShape, like stroke: PKStroke) -> PKStroke {
        Self.stroke(along: shape.outline(), like: stroke)
    }

    /// A stroke along given points, with the pen, colour and typical pressure of `stroke`.
    static func stroke(along outline: [PagePoint], like stroke: PKStroke) -> PKStroke {
        let points = Array(stroke.path)
        let typical = points.isEmpty ? nil : points[points.count / 2]
        let newPoints = outline.enumerated().map { index, point in
            PKStrokePoint(
                location: CGPoint(x: point.x, y: point.y),
                timeOffset: Double(index) * 0.01,
                size: typical?.size ?? CGSize(width: 3, height: 3), opacity: typical?.opacity ?? 1,
                force: typical?.force ?? 1, azimuth: typical?.azimuth ?? 0, altitude: typical?.altitude ?? .pi / 2)
        }
        return make(like: stroke, points: newPoints)
    }

    // MARK: Helpers

    private static func make(
        like stroke: PKStroke, points: [PKStrokePoint], color: UIColor? = nil, widthScale: CGFloat = 1
    ) -> PKStroke {
        let scaled = points.enumerated().map { index, point in
            PKStrokePoint(
                location: point.location, timeOffset: Double(index) * 0.01,
                size: CGSize(width: point.size.width * widthScale, height: point.size.height * widthScale),
                opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude)
        }
        let ink = color.map { PKInk(stroke.ink.inkType, color: $0) } ?? stroke.ink
        return PKStroke(
            ink: ink,
            path: PKStrokePath(controlPoints: scaled, creationDate: stroke.path.creationDate),
            transform: stroke.transform, mask: nil)
    }

    private static func moved(_ point: PKStrokePoint, dx: CGFloat, dy: CGFloat) -> PKStrokePoint {
        PKStrokePoint(
            location: CGPoint(x: point.location.x + dx, y: point.location.y + dy), timeOffset: point.timeOffset,
            size: point.size, opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude)
    }

    private static func interpolate(_ a: PKStrokePoint, _ b: PKStrokePoint, _ t: CGFloat) -> PKStrokePoint {
        PKStrokePoint(
            location: CGPoint(x: a.location.x + (b.location.x - a.location.x) * t,
                              y: a.location.y + (b.location.y - a.location.y) * t),
            timeOffset: a.timeOffset + (b.timeOffset - a.timeOffset) * Double(t),
            size: a.size, opacity: a.opacity, force: a.force, azimuth: a.azimuth, altitude: a.altitude)
    }

    /// Points spaced evenly along the stroke.
    private static func samples(of points: [PKStrokePoint], every spacing: CGFloat) -> [PKStrokePoint] {
        var result = [points[0]]
        var carried: CGFloat = 0
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let length = hypot(b.location.x - a.location.x, b.location.y - a.location.y)
            guard length > 0 else { continue }
            var position = spacing - carried
            while position <= length {
                result.append(interpolate(a, b, position / length))
                position += spacing
            }
            carried = length - (position - spacing)
        }
        return result
    }

    /// The stroke cut into pieces of length `on`, separated by gaps of length `off`.
    private static func pieces(of points: [PKStrokePoint], on: CGFloat, off: CGFloat) -> [[PKStrokePoint]] {
        let step: CGFloat = 1.5
        let dense = samples(of: points, every: step)
        var result: [[PKStrokePoint]] = []
        var current: [PKStrokePoint] = []
        var travelled: CGFloat = 0
        let period = on + off
        for point in dense {
            let phase = travelled.truncatingRemainder(dividingBy: period)
            if phase < on {
                current.append(point)
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
            if off == 0, current.count > 1, phase + step >= on {
                result.append(current)
                current = [point]
            }
            travelled += step
        }
        if current.count > 1 { result.append(current) }
        return result.filter { $0.count >= 2 }
    }
}

extension UIColor {
    var alphaComponent: CGFloat {
        var white: CGFloat = 0, alpha: CGFloat = 0
        getWhite(&white, alpha: &alpha)
        return alpha
    }

    func blended(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount, blue: b1 + (b2 - b1) * amount, alpha: a1)
    }
}

/// Small deterministic random numbers, so the same stroke always sparkles the same way.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let unit = Double(state >> 11) / Double(1 << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}
