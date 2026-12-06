import XCTest
@testable import AgentNotesCore

final class HandwritingRefinerTests: XCTestCase {
    /// A word written on a slope: loops along a sloped baseline, plus two separate dots.
    private func slopedWord(angle: Double, height: Double = 20, start: PagePoint = PagePoint(x: 100, y: 300)) -> [[PagePoint]] {
        let slope = tan(angle)
        let body = (0..<120).map { index -> PagePoint in
            let x = start.x + Double(index) * 2
            let wave = (1 - cos(Double(index) * 0.5)) / 2 * height
            return PagePoint(x: x, y: start.y + (x - start.x) * slope - wave)
        }
        let dot1 = [PagePoint(x: 150, y: start.y + 50 * slope - height * 1.6), PagePoint(x: 151, y: start.y + 51 * slope - height * 1.6)]
        let dot2 = [PagePoint(x: 250, y: start.y + 150 * slope - height * 1.6), PagePoint(x: 251, y: start.y + 151 * slope - height * 1.6)]
        return [body, dot1, dot2]
    }

    func testStraightensASlopedLine() {
        let refined = HandwritingRefiner.refine(slopedWord(angle: 0.15), options: .init(snapReach: 0, smoothing: 0))
        let bottom = HandwritingRefiner.lowerEnvelope(refined[0], minX: refined[0].map(\.x).min()!, maxX: refined[0].map(\.x).max()!)
        XCTAssertLessThan(abs(HandwritingRefiner.slope(of: bottom)), 0.03, "the line is still sloped")
    }

    func testKeepsEveryStrokeAndPoint() {
        let word = slopedWord(angle: 0.1)
        let refined = HandwritingRefiner.refine(word, options: .init(ruleYs: [280, 308, 336], targetBodyHeight: 14))
        XCTAssertEqual(refined.count, word.count)
        XCTAssertEqual(refined.map(\.count), word.map(\.count))
    }

    func testSnapsOntoTheNearestRuledLine() {
        let word = slopedWord(angle: 0, start: PagePoint(x: 100, y: 304))
        let refined = HandwritingRefiner.refine(word, options: .init(ruleYs: [280, 308, 336], snapReach: 0.45, smoothing: 0))
        let ys = refined.flatMap { $0 }.map(\.y).sorted()
        XCTAssertEqual(HandwritingRefiner.percentile(ys, 0.82), 308, accuracy: 0.6)
    }

    func testFarFromLinesDoesNotSnapWithWeakReach() {
        let word = slopedWord(angle: 0, start: PagePoint(x: 100, y: 294))
        let refined = HandwritingRefiner.refine(word, options: .init(ruleYs: [280, 308, 336], snapReach: 0.2, smoothing: 0, straighten: false))
        XCTAssertEqual(refined.flatMap { $0 }.map(\.y).max()!, word.flatMap { $0 }.map(\.y).max()!, accuracy: 0.01)
    }

    func testSplitsTwoLinesAndKeepsDotsWithTheirLine() {
        let top = slopedWord(angle: 0, start: PagePoint(x: 100, y: 300))
        let bottom = slopedWord(angle: 0.1, start: PagePoint(x: 100, y: 360))
        let groups = HandwritingRefiner.lines(top + bottom)
        XCTAssertEqual(groups, [[0, 1, 2], [3, 4, 5]])
        let refined = HandwritingRefiner.refineLines(top + bottom, options: .init(snapReach: 0, smoothing: 0))
        XCTAssertEqual(refined.count, 6)
        // The second line was straightened on its own; the first line stayed where it was.
        XCTAssertEqual(refined[0].map(\.y).max()!, top[0].map(\.y).max()!, accuracy: 3)
    }

    func testEvensOutTheSpaceBetweenWords() {
        func bar(_ x: Double) -> [PagePoint] { (0...10).map { PagePoint(x: x, y: 280 + Double($0) * 2) } }
        // Three words of two letters each; the gaps between words are 10 and 40.
        let strokes = [bar(100), bar(104), bar(114), bar(118), bar(158), bar(162)]
        let refined = HandwritingRefiner.refine(strokes, options: .init(snapReach: 0, smoothing: 0, straighten: false, wordSpacing: 1.5))
        let xs = refined.map { $0[0].x }
        XCTAssertEqual(xs[0], 100, accuracy: 0.01, "the first word moved")
        XCTAssertEqual(xs[1] - xs[0], 4, accuracy: 0.01, "letters inside a word moved apart")
        let firstGap = xs[2] - xs[1], secondGap = xs[4] - xs[3]
        XCTAssertEqual(firstGap, secondGap, accuracy: 0.01)
        XCTAssertGreaterThan(firstGap, 10)
        XCTAssertLessThan(secondGap, 40)
    }

    func testEvensOutTheSize() {
        let big = slopedWord(angle: 0, height: 40)
        let refined = HandwritingRefiner.refine(big, options: .init(snapReach: 0, targetBodyHeight: 20, smoothing: 0))
        let ys = refined.flatMap { $0 }.map(\.y).sorted()
        let body = HandwritingRefiner.percentile(ys, 0.82) - HandwritingRefiner.percentile(ys, 0.2)
        XCTAssertEqual(body, 20, accuracy: 2)
    }
}

final class HandwritingDisambiguatorTests: XCTestCase {
    func testLettersInWordsDigitsInNumbers() {
        XCTAssertEqual(HandwritingDisambiguator.clean("6one"), "bone")
        XCTAssertEqual(HandwritingDisambiguator.clean("acidophi11s"), "acidophills")
        XCTAssertEqual(HandwritingDisambiguator.clean("1O0"), "100")
        XCTAssertEqual(HandwritingDisambiguator.clean("2O%"), "20%")
        XCTAssertEqual(HandwritingDisambiguator.clean("1NSULIN"), "INSULIN")
    }

    func testMedicalAndChemicalFormsStay() {
        XCTAssertEqual(HandwritingDisambiguator.clean("S0ME"), "SOME")
        for kept in ["B12", "T3", "T4", "H2O", "CO2", "CaCl2", "C6H12O6", "5mg", "10cm", "3D", "2nd", "120mmHg", "GH", "3", "Anatomy"] {
            XCTAssertEqual(HandwritingDisambiguator.clean(kept), kept)
        }
    }

    func testFourReadAsY() {
        XCTAssertEqual(HandwritingDisambiguator.clean("1y"), "14")
        XCTAssertEqual(HandwritingDisambiguator.clean("y0"), "40")
        XCTAssertEqual(HandwritingDisambiguator.clean("3 y 5"), "3 4 5")
        XCTAssertEqual(HandwritingDisambiguator.clean("y"), "4")
        XCTAssertEqual(HandwritingDisambiguator.clean("x + y = 7"), "x + y = 7")
        XCTAssertEqual(HandwritingDisambiguator.clean("yes 5g"), "yes 5g")
    }

    func testMisreadMedicalTermsArePutRight() {
        let vocabulary: Set<String> = ["tachycardia", "myocardium", "insulin", "thrombosis"]
        let known: (String) -> Bool = { ["the", "heart", "normal"].contains($0.lowercased()) }
        XCTAssertEqual(TermCorrector.correct("the tachycardla", vocabulary: vocabulary, isKnown: known), "the tachycardia")
        XCTAssertEqual(TermCorrector.correct("Myocardiun, insulln", vocabulary: vocabulary, isKnown: known), "Myocardium, insulin")
        XCTAssertEqual(TermCorrector.correct("THROMBOSlS", vocabulary: vocabulary, isKnown: known), "THROMBOSIS")
        // Known words, short words and far-off words stay.
        XCTAssertEqual(TermCorrector.correct("normal heart cat zebra", vocabulary: vocabulary, isKnown: known), "normal heart cat zebra")
    }

    func testArabicIsUntouched() {
        XCTAssertEqual(HandwritingDisambiguator.clean("تثبيت 3 الصمام"), "تثبيت 3 الصمام")
    }

    func testPunctuationAndLinesKept() {
        XCTAssertEqual(HandwritingDisambiguator.clean("(6one),\nAnatomy 3"), "(bone),\nAnatomy 3")
    }
}
