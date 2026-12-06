import Foundation

/// One point of a pen stroke: position in page coordinates and seconds since the stroke began.
public struct InkSample: Hashable, Sendable {
    public var location: PagePoint
    public var time: Double

    public init(x: Double, y: Double, time: Double) {
        self.location = PagePoint(x: x, y: y)
        self.time = time
    }
}

/// An ideal shape that replaces a hand-drawn stroke.
public enum RecognizedShape: Equatable, Sendable {
    case line(from: PagePoint, to: PagePoint)
    /// Axis-aligned. A circle is an ellipse with equal radii.
    case ellipse(center: PagePoint, radiusX: Double, radiusY: Double)
    /// Axis-aligned.
    case rectangle(PageRect)
    /// Three corners in drawing order.
    case triangle(PagePoint, PagePoint, PagePoint)
    /// A smooth curve (part of a circle) from `from` to `to`. `bulge` is how far the middle of
    /// the curve stands off the straight line between the ends, as a fraction of that line's
    /// length (positive: to the left when going from `from` to `to`; 0.5 is a half circle).
    case arc(from: PagePoint, to: PagePoint, bulge: Double)

    /// The middle of the shape (a line's or curve's start: it pivots around where it began).
    public var center: PagePoint {
        switch self {
        case .line(let from, _): return from
        case .arc(let from, _, _): return from
        case .ellipse(let center, _, _): return center
        case .rectangle(let rect): return PagePoint(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
        case .triangle(let a, let b, let c): return PagePoint(x: (a.x + b.x + c.x) / 3, y: (a.y + b.y + c.y) / 3)
        }
    }

    /// A short name for logs and tests ("line", "circle", "ellipse", "rectangle", "triangle").
    public var name: String {
        switch self {
        case .line: return "line"
        case .ellipse(_, let rx, let ry): return abs(rx - ry) < 0.5 ? "circle" : "ellipse"
        case .rectangle: return "rectangle"
        case .triangle: return "triangle"
        case .arc: return "arc"
        }
    }

    /// Points along the shape, in drawing order, for building a new stroke. Corners of a
    /// rectangle are repeated so a smoothing stroke renderer keeps them sharp.
    public func outline(pointsPerSide: Int = 12) -> [PagePoint] {
        switch self {
        case .line(let from, let to):
            return (0...pointsPerSide).map { step in
                let t = Double(step) / Double(pointsPerSide)
                return PagePoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            }
        case .ellipse(let center, let rx, let ry):
            let count = pointsPerSide * 4
            return (0...count).map { step in
                let angle = Double(step) / Double(count) * 2 * .pi - .pi / 2
                return PagePoint(x: center.x + rx * cos(angle), y: center.y + ry * sin(angle))
            }
        case .rectangle(let rect):
            return Self.polygon([
                PagePoint(x: rect.x, y: rect.y), PagePoint(x: rect.maxX, y: rect.y),
                PagePoint(x: rect.maxX, y: rect.maxY), PagePoint(x: rect.x, y: rect.maxY)
            ], pointsPerSide: pointsPerSide)
        case .triangle(let a, let b, let c):
            return Self.polygon([a, b, c], pointsPerSide: pointsPerSide)
        case .arc(let from, let to, let bulge):
            return Self.arcPoints(from: from, to: to, bulge: bulge, count: pointsPerSide * 3)
        }
    }

    /// Points along a circular arc from `from` to `to` whose middle stands `bulge` × the chord
    /// off the chord (to the left of the direction of travel when positive).
    static func arcPoints(from: PagePoint, to: PagePoint, bulge: Double, count: Int) -> [PagePoint] {
        let dx = to.x - from.x, dy = to.y - from.y
        let chord = (dx * dx + dy * dy).squareRoot()
        guard chord > 0.5, abs(bulge) > 0.01 else {
            return RecognizedShape.line(from: from, to: to).outline(pointsPerSide: count)
        }
        // Central angle from chord c and sagitta s: θ = 4·atan(2s/c).
        let theta = 4 * atan(2 * bulge)
        let radius = chord / (2 * sin(abs(theta) / 2))
        // The centre lies on the chord's perpendicular, on the side away from the bulge when the
        // arc is less than a half circle.
        let mid = PagePoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        // Left normal of the direction of travel (y grows downward on the page, so "left" is (dy, -dx)).
        let nx = dy / chord, ny = -dx / chord
        let sagitta = bulge * chord
        let offset = radius - abs(sagitta)
        let side: Double = bulge > 0 ? -1 : 1
        let center = PagePoint(x: mid.x + nx * offset * side, y: mid.y + ny * offset * side)
        let start = atan2(from.y - center.y, from.x - center.x)
        // Go the way that passes the bulge's middle.
        let apex = PagePoint(x: mid.x + nx * sagitta, y: mid.y + ny * sagitta)
        func point(_ angle: Double) -> PagePoint {
            PagePoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
        let forward = InkGeometry.distance(point(start + abs(theta) / 2), apex)
        let backward = InkGeometry.distance(point(start - abs(theta) / 2), apex)
        let sweep = forward <= backward ? abs(theta) : -abs(theta)
        return (0...count).map { step in point(start + sweep * Double(step) / Double(count)) }
    }

    private static func polygon(_ corners: [PagePoint], pointsPerSide: Int) -> [PagePoint] {
        let closed = corners + [corners[0]]
        var points: [PagePoint] = []
        for (a, b) in zip(closed, closed.dropFirst()) {
            points += [a, a]
            for step in 1..<pointsPerSide {
                let t = Double(step) / Double(pointsPerSide)
                points.append(PagePoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        points += [closed[0], closed[0], closed[0]]
        return points
    }
}

public enum InkGeometry {
    // MARK: Hold detection

    /// Seconds the pen must stay still at the end of a stroke to count as "hold to snap".
    public static let holdDuration = 0.45
    /// How far (points) the pen may drift while holding.
    public static let holdRadius = 4.0

    /// If the stroke ends with the pen held still, returns the stroke without the held part.
    /// Returns nil when there was no hold.
    public static func strokeEndingInHold(_ samples: [InkSample]) -> [InkSample]? {
        guard samples.count >= 3, let last = samples.last else { return nil }
        var index = samples.count - 1
        while index > 0, distance(samples[index - 1].location, last.location) <= holdRadius {
            index -= 1
        }
        guard last.time - samples[index].time >= holdDuration else { return nil }
        let kept = Array(samples[...index])
        return kept.count >= 2 ? kept : nil
    }

    // MARK: Shape recognition

    /// Recognizes a straight line, an ellipse/circle, a rectangle or a triangle. Returns nil when
    /// the stroke is none of these (handwriting must never be turned into a shape by accident).
    /// `minimumSize` (points) rejects small marks such as dots and letters.
    public static func recognizeShape(_ points: [PagePoint], minimumSize: Double = 12) -> RecognizedShape? {
        guard points.count >= 2, let first = points.first, let last = points.last else { return nil }
        let length = pathLength(points)
        guard length >= minimumSize else { return nil }

        // Line: every point lies close to the segment between the ends.
        let chord = distance(first, last)
        if chord >= minimumSize, chord / length > 0.92 {
            let deviation = points.map { distanceFromSegment($0, first, last) }.max() ?? 0
            if deviation <= max(4, chord * 0.06) {
                return .line(from: first, to: last)
            }
        }

        // Open curve (mind-map branches): the stroke follows part of a circle.
        if chord > max(16, length * 0.18) {
            return arcFit(points, chord: chord, length: length, minimumSize: minimumSize)
        }

        // Closed shapes: the ends meet and the stroke goes around once.
        guard points.count >= 8 else { return nil }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        let width = maxX - minX
        let height = maxY - minY
        guard max(width, height) >= minimumSize, min(width, height) >= 12 else { return nil }
        // One loop only: an ellipse's perimeter is between 2(w+h)·0.78 and 2(w+h).
        guard length <= 2 * (width + height) * 1.35 else { return nil }

        let small = min(width, height)
        let edgeError = points.map { point in
            min(abs(point.x - minX), abs(point.x - maxX), abs(point.y - minY), abs(point.y - maxY))
        }.reduce(0, +) / Double(points.count) / small

        let center = PagePoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        let rx = width / 2
        let ry = height / 2
        let ellipseError = points.map { point in
            abs(((point.x - center.x) / rx * (point.x - center.x) / rx
                + (point.y - center.y) / ry * (point.y - center.y) / ry).squareRoot() - 1)
        }.reduce(0, +) / Double(points.count)

        // A rectangle needs points near all four corners; an ellipse never reaches its corners.
        let cornerReach = [
            PagePoint(x: minX, y: minY), PagePoint(x: maxX, y: minY),
            PagePoint(x: maxX, y: maxY), PagePoint(x: minX, y: maxY)
        ].map { corner in points.map { distance($0, corner) }.min() ?? .infinity }
        // (A circle's points stay 0.41·r from its box corners, so 0.15 of the short side is safe.)
        let reachesCorners = cornerReach.allSatisfy { $0 <= small * 0.15 }

        if reachesCorners, edgeError < 0.07, edgeError < ellipseError {
            return .rectangle(PageRect(x: minX, y: minY, width: width, height: height))
        }
        if let triangle = triangleFit(points, small: small, boxArea: width * height),
           triangle.error < 0.06, triangle.error < ellipseError * 0.6 {
            return .triangle(triangle.a, triangle.b, triangle.c)
        }
        if ellipseError < 0.13 {
            // Nearly round: make it a true circle.
            let ratio = rx / ry
            if ratio > 0.85, ratio < 1 / 0.85 {
                let radius = (rx + ry) / 2
                return .ellipse(center: center, radiusX: radius, radiusY: radius)
            }
            return .ellipse(center: center, radiusX: rx, radiusY: ry)
        }
        return nil
    }

    /// A curve when the stroke stays close to one circle through its ends and its farthest point
    /// from the chord. S-shapes, zigzags and handwriting do not fit one circle and give nil.
    static func arcFit(_ points: [PagePoint], chord: Double, length: Double, minimumSize: Double) -> RecognizedShape? {
        guard points.count >= 8, chord >= minimumSize, let first = points.first, let last = points.last else { return nil }
        let dx = last.x - first.x, dy = last.y - first.y
        let nx = dy / chord, ny = -dx / chord
        // Signed distance from the chord (same side convention as `RecognizedShape.arc`).
        let offsets = points.map { ($0.x - first.x) * nx + ($0.y - first.y) * ny }
        guard let deepest = offsets.max(by: { abs($0) < abs($1) }) else { return nil }
        // Every point bulges the same way (no S-curve).
        let sameSide = offsets.filter { $0 * deepest < -max(3, chord * 0.04) }.isEmpty
        guard sameSide, abs(deepest) >= max(6, chord * 0.1) else { return nil }
        let bulge = deepest / chord
        guard abs(bulge) <= 0.75 else { return nil }
        let ideal = RecognizedShape.arc(from: first, to: last, bulge: bulge)
        let outline = ideal.outline(pointsPerSide: 20)
        // The stroke stays near the ideal curve, and covers about its length (one pass).
        let idealLength = pathLength(outline)
        guard length <= idealLength * 1.25, length >= idealLength * 0.8 else { return nil }
        let error = points.map { point in outline.map { distance($0, point) }.min() ?? .infinity }
            .reduce(0, +) / Double(points.count)
        return error <= max(3.5, chord * 0.045) ? ideal : nil
    }

    /// The best triangle through three far-apart points of the stroke, and how far (as a fraction
    /// of the shape's short side) the stroke strays from its sides on average.
    static func triangleFit(_ points: [PagePoint], small: Double, boxArea: Double)
        -> (a: PagePoint, b: PagePoint, c: PagePoint, error: Double)? {
        let center = PagePoint(
            x: points.map(\.x).reduce(0, +) / Double(points.count),
            y: points.map(\.y).reduce(0, +) / Double(points.count))
        guard let a = points.max(by: { distance($0, center) < distance($1, center) }),
              let b = points.max(by: { distance($0, a) < distance($1, a) }),
              let c = points.max(by: { distanceFromSegment($0, a, b) < distanceFromSegment($1, a, b) }) else { return nil }
        let area = abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
        // A triangle fills between a quarter and a half of its bounding box.
        guard area >= boxArea * 0.3 else { return nil }
        let error = points.map { point in
            min(distanceFromSegment(point, a, b), distanceFromSegment(point, b, c), distanceFromSegment(point, c, a))
        }.reduce(0, +) / Double(points.count) / small
        // Keep the corners in drawing order.
        let ordered = [a, b, c].sorted { lhs, rhs in
            (points.firstIndex(of: lhs) ?? 0) < (points.firstIndex(of: rhs) ?? 0)
        }
        return (ordered[0], ordered[1], ordered[2], error)
    }

    // MARK: Adjusting a corrected shape while the pen is still down

    /// The outline of `shape` after the pen moved from `grab` (where it rested when the shape was
    /// corrected) to `current` without lifting: a line's end follows the pen; other shapes grow,
    /// shrink and turn around their centre (a circle only grows or shrinks).
    public static func adjustedOutline(_ shape: RecognizedShape, grab: PagePoint, current: PagePoint) -> [PagePoint] {
        if case .line(let from, _) = shape {
            return RecognizedShape.line(from: from, to: current).outline()
        }
        if case .arc(let from, _, let bulge) = shape {
            // The curve's end follows the pen and keeps its roundness.
            return RecognizedShape.arc(from: from, to: current, bulge: bulge).outline()
        }
        let center = shape.center
        let gx = grab.x - center.x, gy = grab.y - center.y
        let vx = current.x - center.x, vy = current.y - center.y
        let grabLength = (gx * gx + gy * gy).squareRoot()
        let currentLength = (vx * vx + vy * vy).squareRoot()
        guard grabLength > 1, currentLength > 1 else { return shape.outline() }
        let scale = min(max(currentLength / grabLength, 0.2), 6)
        var angle = atan2(vy, vx) - atan2(gy, gx)
        if case .ellipse(_, let rx, let ry) = shape, abs(rx - ry) < 0.5 { angle = 0 }
        let cosine = cos(angle), sine = sin(angle)
        return shape.outline().map { point in
            let dx = (point.x - center.x) * scale
            let dy = (point.y - center.y) * scale
            return PagePoint(x: center.x + dx * cosine - dy * sine, y: center.y + dx * sine + dy * cosine)
        }
    }

    // MARK: Lasso selection

    /// Whether `point` lies inside the closed polygon `polygon` (even-odd rule).
    public static func polygon(_ polygon: [PagePoint], contains point: PagePoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > point.y) != (b.y > point.y),
               point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// A stroke counts as lassoed when most of it (more than half its points) is inside.
    public static func lassoContains(_ polygon: [PagePoint], stroke: [PagePoint]) -> Bool {
        guard !stroke.isEmpty else { return false }
        let inside = stroke.filter { self.polygon(polygon, contains: $0) }.count
        return Double(inside) / Double(stroke.count) > 0.5
    }

    // MARK: Scribble to erase

    /// True for a fast back-and-forth zigzag (the "scribble out" gesture). Ordinary writing moves
    /// forward with only small backward loops, so it does not qualify: a reversal only counts
    /// when the pen travels back at least `backtrack` of the scribble's width.
    public static func isScribble(_ points: [PagePoint], minimumReversals: Int = 4, backtrack: Double = 0.35) -> Bool {
        guard points.count >= 8 else { return false }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return false }
        let width = maxX - minX
        let height = maxY - minY
        // Measure along the longer side of the scribble.
        let horizontal = width >= height
        let span = max(width, height)
        guard span >= 20 else { return false }
        let along = horizontal ? xs : ys

        // Count changes of direction along that side, ignoring wiggles smaller than the threshold.
        let threshold = span * backtrack
        var reversals = 0
        var direction = 0 // 0 unknown, 1 increasing, -1 decreasing
        var high = along[0]
        var low = along[0]
        for value in along.dropFirst() {
            switch direction {
            case 0:
                high = max(high, value)
                low = min(low, value)
                if value - low >= threshold {
                    direction = 1
                    high = value
                } else if high - value >= threshold {
                    direction = -1
                    low = value
                }
            case 1:
                if value > high {
                    high = value
                } else if high - value >= threshold {
                    reversals += 1
                    direction = -1
                    low = value
                }
            default:
                if value < low {
                    low = value
                } else if value - low >= threshold {
                    reversals += 1
                    direction = 1
                    high = value
                }
            }
        }
        return reversals >= minimumReversals && pathLength(points) >= span * 2.5
    }

    // MARK: Smoothing

    /// Smooths a stroke's path. `strength` is 0 (unchanged) to 1 (strong). The ends stay where
    /// they are and the number of points does not change, so per-point pressure and timing can
    /// be kept by the caller.
    public static func smooth(_ points: [PagePoint], strength: Double) -> [PagePoint] {
        let strength = min(max(strength, 0), 1)
        guard strength > 0, points.count > 2 else { return points }
        let radius = 1 + Int((strength * 3).rounded())
        let passes = 1 + Int((strength * 2).rounded())
        var current = points
        for _ in 0..<passes {
            var next = current
            for index in 1..<(current.count - 1) {
                // Shrink the window near the ends so they are not pulled inward.
                let reach = min(radius, index, current.count - 1 - index)
                var sumX = 0.0
                var sumY = 0.0
                var weightSum = 0.0
                for offset in -reach...reach {
                    let weight = Double(reach + 1 - abs(offset))
                    sumX += current[index + offset].x * weight
                    sumY += current[index + offset].y * weight
                    weightSum += weight
                }
                next[index] = PagePoint(x: sumX / weightSum, y: sumY / weightSum)
            }
            current = next
        }
        return current
    }

    // MARK: Helpers

    public static func distance(_ a: PagePoint, _ b: PagePoint) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    public static func pathLength(_ points: [PagePoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    static func distanceFromSegment(_ p: PagePoint, _ a: PagePoint, _ b: PagePoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(p, a) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1)
        return distance(p, PagePoint(x: a.x + t * dx, y: a.y + t * dy))
    }
}
