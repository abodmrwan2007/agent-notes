import XCTest
@testable import AgentNotesCore

/// Hand-drawn strokes are simulated with a fixed, deterministic wobble so results are repeatable.
final class InkGeometryTests: XCTestCase {
    private func wobble(_ index: Int, amplitude: Double) -> Double {
        sin(Double(index) * 1.7) * amplitude * 0.6 + sin(Double(index) * 0.45) * amplitude * 0.4
    }

    private func handLine(from a: PagePoint, to b: PagePoint, count: Int = 40, amplitude: Double = 1.5) -> [PagePoint] {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = (dx * dx + dy * dy).squareRoot()
        return (0..<count).map { index in
            let t = Double(index) / Double(count - 1)
            let off = (index == 0 || index == count - 1) ? 0 : wobble(index, amplitude: amplitude)
            return PagePoint(x: a.x + dx * t - dy / length * off, y: a.y + dy * t + dx / length * off)
        }
    }

    private func handEllipse(cx: Double, cy: Double, rx: Double, ry: Double, count: Int = 60,
                             amplitude: Double = 2, overshoot: Double = 0.05) -> [PagePoint] {
        (0..<count).map { index in
            let angle = Double(index) / Double(count - 1) * (2 * .pi + overshoot) - .pi / 2
            let off = wobble(index, amplitude: amplitude)
            return PagePoint(x: cx + (rx + off) * cos(angle), y: cy + (ry + off) * sin(angle))
        }
    }

    private func handRectangle(x: Double, y: Double, w: Double, h: Double) -> [PagePoint] {
        let corners = [PagePoint(x: x, y: y), PagePoint(x: x + w, y: y), PagePoint(x: x + w, y: y + h),
                       PagePoint(x: x, y: y + h), PagePoint(x: x + 2, y: y + 3)]
        var points: [PagePoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            points += handLine(from: a, to: b, count: 15, amplitude: 1.2).dropLast()
        }
        points.append(corners.last!)
        return points
    }

    // MARK: Recognition

    func testHandDrawnTriangleBecomesATriangle() {
        let a = PagePoint(x: 100, y: 300), b = PagePoint(x: 200, y: 120), c = PagePoint(x: 310, y: 300)
        var points = handLine(from: a, to: b, count: 20).dropLast() + handLine(from: b, to: c, count: 20).dropLast()
        points += handLine(from: c, to: PagePoint(x: 103, y: 297), count: 20)
        guard case .triangle(let p, let q, let r)? = InkGeometry.recognizeShape(Array(points)) else {
            return XCTFail("expected a triangle")
        }
        for (found, expected) in zip([p, q, r], [a, b, c]) {
            XCTAssertLessThan(InkGeometry.distance(found, expected), 8)
        }
    }

    func testCorrectedShapesFollowThePenWhileItIsDown() {
        // A circle grabbed on its edge grows when the pen moves outward.
        let circle = RecognizedShape.ellipse(center: PagePoint(x: 100, y: 100), radiusX: 50, radiusY: 50)
        let bigger = InkGeometry.adjustedOutline(circle, grab: PagePoint(x: 150, y: 100), current: PagePoint(x: 200, y: 100))
        for point in bigger {
            XCTAssertEqual(InkGeometry.distance(point, PagePoint(x: 100, y: 100)), 100, accuracy: 0.01)
        }
        // A rectangle turns with the pen: grabbed at a corner, moved a quarter turn around the centre.
        let box = RecognizedShape.rectangle(PageRect(x: 0, y: 0, width: 100, height: 100))
        let turned = InkGeometry.adjustedOutline(box, grab: PagePoint(x: 100, y: 100), current: PagePoint(x: 0, y: 100))
        XCTAssertTrue(turned.contains { InkGeometry.distance($0, PagePoint(x: 0, y: 100)) < 0.01 })
        XCTAssertTrue(turned.contains { InkGeometry.distance($0, PagePoint(x: 100, y: 0)) < 0.01 })
        // A line's end follows the pen.
        let line = RecognizedShape.line(from: PagePoint(x: 0, y: 0), to: PagePoint(x: 100, y: 0))
        let moved = InkGeometry.adjustedOutline(line, grab: PagePoint(x: 100, y: 0), current: PagePoint(x: 80, y: 60))
        XCTAssertEqual(moved.last.map { InkGeometry.distance($0, PagePoint(x: 80, y: 60)) } ?? 1, 0, accuracy: 0.01)
    }

    func testCircleIsNotTakenForATriangle() {
        guard case .ellipse? = InkGeometry.recognizeShape(handEllipse(cx: 200, cy: 200, rx: 90, ry: 90)) else {
            return XCTFail("expected a circle")
        }
    }

    func testSmallMarksAreNeverShapesForTheLiveSnap() {
        // The dots of "تثبيت" and short letter strokes stay handwriting.
        let dot = handEllipse(cx: 50, cy: 50, rx: 3, ry: 3, count: 12, amplitude: 0.3)
        XCTAssertNil(InkGeometry.recognizeShape(dot, minimumSize: 24))
        let shortBar = handLine(from: PagePoint(x: 10, y: 10), to: PagePoint(x: 26, y: 11), count: 8)
        XCTAssertNil(InkGeometry.recognizeShape(shortBar, minimumSize: 24))
        // A real circle still is one.
        XCTAssertNotNil(InkGeometry.recognizeShape(handEllipse(cx: 200, cy: 200, rx: 60, ry: 60), minimumSize: 24))
    }

    func testWobblyLineBecomesAStraightLine() {
        let points = handLine(from: PagePoint(x: 50, y: 80), to: PagePoint(x: 350, y: 140))
        guard case .line(let from, let to)? = InkGeometry.recognizeShape(points) else {
            return XCTFail("not recognized as a line")
        }
        XCTAssertEqual(from, PagePoint(x: 50, y: 80))
        XCTAssertEqual(to, PagePoint(x: 350, y: 140))
    }

    func testRoughCircleBecomesATrueCircle() {
        let points = handEllipse(cx: 200, cy: 200, rx: 80, ry: 76)
        guard case .ellipse(let center, let rx, let ry)? = InkGeometry.recognizeShape(points) else {
            return XCTFail("not recognized as a circle")
        }
        XCTAssertEqual(rx, ry)
        XCTAssertEqual(center.x, 200, accuracy: 5)
        XCTAssertEqual(center.y, 200, accuracy: 5)
        XCTAssertEqual(rx, 78, accuracy: 5)
    }

    func testFlatEllipseStaysAnEllipse() {
        let points = handEllipse(cx: 300, cy: 200, rx: 150, ry: 60)
        guard case .ellipse(_, let rx, let ry)? = InkGeometry.recognizeShape(points) else {
            return XCTFail("not recognized as an ellipse")
        }
        XCTAssertGreaterThan(rx / ry, 2)
    }

    func testRoughRectangleBecomesARectangle() {
        let points = handRectangle(x: 100, y: 100, w: 220, h: 140)
        guard case .rectangle(let rect)? = InkGeometry.recognizeShape(points) else {
            return XCTFail("not recognized as a rectangle")
        }
        XCTAssertEqual(rect.width, 220, accuracy: 6)
        XCTAssertEqual(rect.height, 140, accuracy: 6)
    }

    func testHandwritingIsNotTurnedIntoAShape() {
        // A cursive-like scribble: loops travelling to the right.
        let scribble = (0..<120).map { index -> PagePoint in
            let t = Double(index) / 10
            return PagePoint(x: 50 + t * 25 + 12 * cos(t * 2.4), y: 100 + 14 * sin(t * 2.4))
        }
        XCTAssertNil(InkGeometry.recognizeShape(scribble))
        // An "S": bends both ways, so it is not one curve.
        let s = (0...60).map { index -> PagePoint in
            let t = Double(index) / 60
            return PagePoint(x: 100 + 200 * t, y: 200 + 40 * sin(t * 2 * .pi))
        }
        XCTAssertNil(InkGeometry.recognizeShape(s))
        // A dot.
        XCTAssertNil(InkGeometry.recognizeShape([PagePoint(x: 1, y: 1), PagePoint(x: 2, y: 2)]))
        // Two loops around the same circle: not a single clean shape.
        XCTAssertNil(InkGeometry.recognizeShape(handEllipse(cx: 200, cy: 200, rx: 80, ry: 80, count: 120, overshoot: 2 * .pi)))
    }

    /// A hand-drawn arc of `sweep` radians on a circle, slightly wobbly.
    private func handArc(radius: Double, sweep: Double, count: Int = 50) -> [PagePoint] {
        (0...count).map { index in
            let angle = Double(index) / Double(count) * sweep + .pi
            let wobble = 1.5 * sin(Double(index) * 1.7)
            return PagePoint(x: 300 + (radius + wobble) * cos(angle), y: 300 + (radius + wobble) * sin(angle))
        }
    }

    func testQuarterAndHalfCirclesBecomeSmoothCurves() {
        guard case .arc(_, _, let quarter)? = InkGeometry.recognizeShape(handArc(radius: 150, sweep: .pi / 2), minimumSize: 24) else {
            return XCTFail("quarter circle not recognized")
        }
        XCTAssertEqual(abs(quarter), 0.207, accuracy: 0.03)
        guard case .arc(_, _, let half)? = InkGeometry.recognizeShape(handArc(radius: 120, sweep: .pi), minimumSize: 24) else {
            return XCTFail("half circle not recognized")
        }
        XCTAssertEqual(abs(half), 0.5, accuracy: 0.05)
    }

    func testArcOutlinePassesThroughItsEndsAndBulge() {
        let from = PagePoint(x: 100, y: 100), to = PagePoint(x: 300, y: 100)
        for bulge in [0.2, -0.2, 0.5, -0.6] {
            let outline = RecognizedShape.arc(from: from, to: to, bulge: bulge).outline()
            XCTAssertEqual(outline.first!.x, from.x, accuracy: 0.5)
            XCTAssertEqual(outline.first!.y, from.y, accuracy: 0.5)
            XCTAssertEqual(outline.last!.x, to.x, accuracy: 0.5)
            XCTAssertEqual(outline.last!.y, to.y, accuracy: 0.5)
            // The farthest point from the chord is bulge × chord away.
            let deepest = outline.map { abs($0.y - 100) }.max()!
            XCTAssertEqual(deepest, abs(bulge) * 200, accuracy: 2, "bulge \(bulge)")
        }
    }

    func testHeldArcFollowsThePenAndKeepsItsRoundness() {
        let shape = RecognizedShape.arc(from: PagePoint(x: 100, y: 100), to: PagePoint(x: 300, y: 100), bulge: 0.3)
        let moved = InkGeometry.adjustedOutline(shape, grab: PagePoint(x: 300, y: 100), current: PagePoint(x: 100, y: 400))
        XCTAssertEqual(moved.first!.x, 100, accuracy: 0.5)
        XCTAssertEqual(moved.last!.x, 100, accuracy: 0.5)
        XCTAssertEqual(moved.last!.y, 400, accuracy: 0.5)
        let deepest = moved.map { abs($0.x - 100) }.max()!
        XCTAssertEqual(deepest, 0.3 * 300, accuracy: 3)
    }

    func testLassoPicksStrokesMostlyInside() {
        let lasso = [PagePoint(x: 0, y: 0), PagePoint(x: 100, y: 0), PagePoint(x: 100, y: 100), PagePoint(x: 0, y: 100)]
        XCTAssertTrue(InkGeometry.polygon(lasso, contains: PagePoint(x: 50, y: 50)))
        XCTAssertFalse(InkGeometry.polygon(lasso, contains: PagePoint(x: 150, y: 50)))
        let inside = (0...10).map { PagePoint(x: 10 + Double($0) * 5, y: 40) }
        let mostlyOutside = (0...10).map { PagePoint(x: 80 + Double($0) * 10, y: 40) }
        XCTAssertTrue(InkGeometry.lassoContains(lasso, stroke: inside))
        XCTAssertFalse(InkGeometry.lassoContains(lasso, stroke: mostlyOutside))
    }

    func testOutlines() {
        let line = RecognizedShape.line(from: PagePoint(x: 0, y: 0), to: PagePoint(x: 10, y: 20)).outline(pointsPerSide: 4)
        XCTAssertEqual(line.first, PagePoint(x: 0, y: 0))
        XCTAssertEqual(line.last, PagePoint(x: 10, y: 20))

        let circle = RecognizedShape.ellipse(center: PagePoint(x: 50, y: 50), radiusX: 10, radiusY: 10).outline()
        for point in circle {
            XCTAssertEqual(InkGeometry.distance(point, PagePoint(x: 50, y: 50)), 10, accuracy: 1e-9)
        }
        XCTAssertEqual(InkGeometry.distance(circle.first!, circle.last!), 0, accuracy: 1e-9)

        let rect = RecognizedShape.rectangle(PageRect(x: 10, y: 20, width: 30, height: 40)).outline()
        for point in rect {
            let onEdge = abs(point.x - 10) < 1e-9 || abs(point.x - 40) < 1e-9
                || abs(point.y - 20) < 1e-9 || abs(point.y - 60) < 1e-9
            XCTAssertTrue(onEdge)
        }
    }

    // MARK: Hold detection

    func testHoldAtTheEndIsDetectedAndRemoved() {
        var samples = (0..<20).map { InkSample(x: Double($0) * 10, y: 0, time: Double($0) * 0.01) }
        XCTAssertNil(InkGeometry.strokeEndingInHold(samples), "a quick stroke is not a hold")

        // Then the pen rests at the end for 0.6 s, drifting by a point or two.
        for step in 1...30 {
            samples.append(InkSample(x: 190 + Double(step % 2), y: Double(step % 3) * 0.5, time: 0.19 + Double(step) * 0.02))
        }
        let trimmed = InkGeometry.strokeEndingInHold(samples)
        XCTAssertNotNil(trimmed)
        XCTAssertEqual(trimmed?.count, 20)
    }

    func testAShortPauseIsNotAHold() {
        var samples = (0..<20).map { InkSample(x: Double($0) * 10, y: 0, time: Double($0) * 0.01) }
        samples.append(InkSample(x: 190, y: 0, time: 0.4))
        XCTAssertNil(InkGeometry.strokeEndingInHold(samples))
    }

    // MARK: Smoothing

    func testSmoothingReducesJitterButKeepsEndsAndCount() {
        let jittery = (0..<50).map { index in
            PagePoint(x: Double(index) * 4, y: index.isMultiple(of: 2) ? 2 : -2)
        }
        let smoothed = InkGeometry.smooth(jittery, strength: 0.5)
        XCTAssertEqual(smoothed.count, jittery.count)
        XCTAssertEqual(smoothed.first, jittery.first)
        XCTAssertEqual(smoothed.last, jittery.last)
        let before = jittery.dropFirst(5).dropLast(5).map { abs($0.y) }.max() ?? 0
        let after = smoothed.dropFirst(5).dropLast(5).map { abs($0.y) }.max() ?? 0
        XCTAssertLessThan(after, before * 0.5)
    }

    func testSmoothingStrengthZeroIsIdentityAndStraightLinesStayStraight() {
        let line = (0..<20).map { PagePoint(x: Double($0) * 3, y: Double($0) * 2) }
        XCTAssertEqual(InkGeometry.smooth(line, strength: 0), line)
        for (a, b) in zip(InkGeometry.smooth(line, strength: 1), line) {
            XCTAssertEqual(a.x, b.x, accuracy: 1e-9)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-9)
        }
    }

    // MARK: Scribble to erase

    private func zigzag(strokes: Int, width: Double = 120, height: Double = 30, vertical: Bool = false) -> [PagePoint] {
        var points: [PagePoint] = []
        for stroke in 0..<strokes {
            for step in 0..<10 {
                let t = Double(step) / 10
                let along = stroke.isMultiple(of: 2) ? t * width : (1 - t) * width
                let across = (Double(stroke) + t) / Double(strokes) * height
                points.append(vertical ? PagePoint(x: 100 + across, y: 100 + along) : PagePoint(x: 100 + along, y: 100 + across))
            }
        }
        return points
    }

    func testZigzagIsAScribble() {
        XCTAssertTrue(InkGeometry.isScribble(zigzag(strokes: 6)))
        XCTAssertTrue(InkGeometry.isScribble(zigzag(strokes: 8, vertical: true)), "vertical scribbles count too")
        // Starting with a backward move must not confuse the counter.
        XCTAssertTrue(InkGeometry.isScribble(zigzag(strokes: 6).reversed()))
    }

    func testTooFewBackAndForthIsNotAScribble() {
        XCTAssertFalse(InkGeometry.isScribble(zigzag(strokes: 3)), "an N or Z shape is not a scribble")
    }

    func testWritingIsNotAScribble() {
        // Cursive loops moving forward along a line ("eeeeee").
        let cursive = (0..<160).map { index -> PagePoint in
            let t = Double(index) / 10
            return PagePoint(x: 50 + t * 18 - 8 * sin(t * 2.6), y: 100 + 10 * cos(t * 2.6))
        }
        XCTAssertFalse(InkGeometry.isScribble(cursive))
        // A "W" or "M": many vertical turns but the pen keeps moving forward.
        let w = (0..<60).map { index -> PagePoint in
            let t = Double(index) / 59
            return PagePoint(x: 50 + t * 200, y: 100 + 60 * abs(sin(t * .pi * 4)))
        }
        XCTAssertFalse(InkGeometry.isScribble(w))
        XCTAssertFalse(InkGeometry.isScribble((0..<30).map { PagePoint(x: Double($0) * 10, y: 0) }))
        // Tiny jitter is ignored.
        XCTAssertFalse(InkGeometry.isScribble(zigzag(strokes: 8, width: 10, height: 5)))
    }
}
