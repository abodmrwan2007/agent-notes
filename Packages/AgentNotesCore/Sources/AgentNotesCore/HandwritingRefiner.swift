import Foundation

/// "Refine my handwriting": tidies a word or line just written while keeping the writer's own
/// strokes (like Smart Script on iPadOS): the slant of the line is straightened, the size made
/// even, the writing set on the page's ruled line and the strokes gently smoothed. Every stroke
/// keeps its points in the same order, so the result is still the writer's handwriting, in any
/// language, and nothing has to be recognised.
public enum HandwritingRefiner {
    public struct Options: Sendable {
        /// Y of the page's ruled lines, top to bottom (empty: no lines).
        public var ruleYs: [Double]
        /// Snap onto a ruled line within this fraction of the line gap (0: never).
        public var snapReach: Double
        /// Height of the letters' body (x-height) to scale to; nil keeps the size.
        public var targetBodyHeight: Double?
        /// 0 (none) to 1 (strong).
        public var smoothing: Double
        public var straighten: Bool

        public init(ruleYs: [Double] = [], snapReach: Double = 0.45, targetBodyHeight: Double? = nil,
                    smoothing: Double = 0.35, straighten: Bool = true) {
            self.ruleYs = ruleYs
            self.snapReach = snapReach
            self.targetBodyHeight = targetBodyHeight
            self.smoothing = smoothing
            self.straighten = straighten
        }
    }

    /// The refined strokes (same count and point counts as `strokes`).
    public static func refine(_ strokes: [[PagePoint]], options: Options) -> [[PagePoint]] {
        var result = strokes.map { stroke in
            stroke.count > 4 && options.smoothing > 0 ? InkGeometry.smooth(stroke, strength: options.smoothing) : stroke
        }
        let all = result.flatMap { $0 }
        guard all.count >= 2, let minX = all.map(\.x).min(), let maxX = all.map(\.x).max() else { return result }

        // 1. The slant of the writing: a line through the bottom of the letters.
        var angle = 0.0
        let baselinePoints = lowerEnvelope(all, minX: minX, maxX: maxX)
        if options.straighten, baselinePoints.count >= 3, maxX - minX >= 30 {
            angle = atan(slope(of: baselinePoints))
            angle = min(max(angle, -0.35), 0.35)
        }
        let pivotX = minX
        let pivotY = baselinePoints.first?.y ?? all.map(\.y).max() ?? 0
        if angle != 0 {
            let cosine = cos(-angle), sine = sin(-angle)
            result = result.map { stroke in
                stroke.map { point in
                    let dx = point.x - pivotX, dy = point.y - pivotY
                    return PagePoint(x: pivotX + dx * cosine - dy * sine, y: pivotY + dx * sine + dy * cosine)
                }
            }
        }

        // 2. Even size: the body of the letters (most of the ink) scaled to the target height.
        let ys = result.flatMap { $0 }.map(\.y).sorted()
        let baseline = percentile(ys, 0.82)
        let body = max(percentile(ys, 0.82) - percentile(ys, 0.2), 1)
        if let target = options.targetBodyHeight, target > 0 {
            let scale = min(max(target / body, 0.6), 1.8)
            if abs(scale - 1) > 0.03 {
                result = result.map { stroke in
                    stroke.map { PagePoint(x: pivotX + ($0.x - pivotX) * scale, y: baseline + ($0.y - baseline) * scale) }
                }
            }
        }

        // 3. Onto the ruled line.
        let rules = options.ruleYs.sorted()
        let gaps = zip(rules, rules.dropFirst()).map { $1 - $0 }.filter { $0 > 4 }
        if options.snapReach > 0, let gap = gaps.min(),
           let nearest = rules.min(by: { abs($0 - baseline) < abs($1 - baseline) }),
           abs(nearest - baseline) <= gap * options.snapReach {
            let dy = nearest - baseline
            result = result.map { stroke in stroke.map { PagePoint(x: $0.x, y: $0.y + dy) } }
        }
        return result
    }

    /// Refines writing that may cover several lines: each line on its own.
    public static func refineLines(_ strokes: [[PagePoint]], options: Options) -> [[PagePoint]] {
        var result = strokes
        for line in lines(strokes) {
            let refined = refine(line.map { strokes[$0] }, options: options)
            for (index, stroke) in zip(line, refined) { result[index] = stroke }
        }
        return result
    }

    /// Groups strokes into lines of writing (indices into `strokes`, top line first). Small marks
    /// (dots, accents, Arabic dots) join the line they are nearest to.
    public static func lines(_ strokes: [[PagePoint]]) -> [[Int]] {
        struct Box { var index: Int; var minY: Double; var maxY: Double; var mid: Double { (minY + maxY) / 2 } }
        let boxes = strokes.enumerated().compactMap { index, stroke -> Box? in
            guard let minY = stroke.map(\.y).min(), let maxY = stroke.map(\.y).max() else { return nil }
            return Box(index: index, minY: minY, maxY: maxY)
        }
        let heights = boxes.map { $0.maxY - $0.minY }.filter { $0 > 3 }.sorted()
        let typical = max(percentile(heights, 0.6), 10)
        // In writing order, each stroke joins the line whose latest stroke is level with it, so a
        // line that drifts up or down stays one line.
        let big = boxes.filter { $0.maxY - $0.minY >= typical * 0.35 }
        var lineGroups: [(last: Double, sum: Double, members: [Int])] = []
        for box in big {
            if let nearest = lineGroups.indices.min(by: { abs(lineGroups[$0].last - box.mid) < abs(lineGroups[$1].last - box.mid) }),
               abs(lineGroups[nearest].last - box.mid) < typical * 0.8 {
                lineGroups[nearest].last = box.mid
                lineGroups[nearest].sum += box.mid
                lineGroups[nearest].members.append(box.index)
            } else {
                lineGroups.append((box.mid, box.mid, [box.index]))
            }
        }
        var groups = lineGroups.map { (mid: $0.sum / Double($0.members.count), members: $0.members) }
            .sorted { $0.mid < $1.mid }
        if groups.isEmpty { return boxes.isEmpty ? [] : [boxes.map(\.index)] }
        let bigIndices = Set(big.map(\.index))
        for box in boxes where !bigIndices.contains(box.index) {
            // A mark above a line (i-dot) belongs to the line below it, so look a little lower.
            let target = box.mid + typical * 0.3
            let nearest = groups.indices.min { abs(groups[$0].mid - target) < abs(groups[$1].mid - target) }!
            groups[nearest].members.append(box.index)
        }
        return groups.map { $0.members.sorted() }
    }

    /// The lowest ink (largest y) in vertical slices across the writing, ignoring the deepest
    /// tails (descenders): one point per slice.
    static func lowerEnvelope(_ points: [PagePoint], minX: Double, maxX: Double) -> [PagePoint] {
        let width = max(maxX - minX, 1)
        let count = max(4, min(24, Int(width / 18)))
        var slices = Array(repeating: [Double](), count: count)
        for point in points {
            let index = min(Int((point.x - minX) / width * Double(count)), count - 1)
            slices[index].append(point.y)
        }
        return slices.enumerated().compactMap { index, ys in
            guard ys.count >= 2 else { return nil }
            let x = minX + (Double(index) + 0.5) / Double(count) * width
            return PagePoint(x: x, y: percentile(ys.sorted(), 0.85))
        }
    }

    static func slope(of points: [PagePoint]) -> Double {
        let n = Double(points.count)
        let meanX = points.map(\.x).reduce(0, +) / n
        let meanY = points.map(\.y).reduce(0, +) / n
        let covariance = points.map { ($0.x - meanX) * ($0.y - meanY) }.reduce(0, +)
        let variance = points.map { ($0.x - meanX) * ($0.x - meanX) }.reduce(0, +)
        return variance > 0 ? covariance / variance : 0
    }

    static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let index = min(max(Int((Double(sorted.count - 1) * fraction).rounded()), 0), sorted.count - 1)
        return sorted[index]
    }
}

/// Fixes letters and digits that handwriting recognition confuses (b/6, O/0, l/1, S/5, B/8),
/// using the rest of the word: in a word of letters they are letters, in a number they are
/// digits. Medical and chemical forms such as B12, T3, H2O, CO2, 5mg and 3D stay as written.
public enum HandwritingDisambiguator {
    private static let digitToLetter: [Character: (lower: Character, upper: Character)] = [
        "0": ("o", "O"), "1": ("l", "I"), "5": ("s", "S"), "6": ("b", "b"), "8": ("B", "B")
    ]
    private static let letterToDigit: [Character: Character] = [
        "o": "0", "O": "0", "l": "1", "I": "1", "|": "1", "s": "5", "S": "5", "b": "6", "B": "8"
    ]

    public static func clean(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            line.split(separator: " ", omittingEmptySubsequences: false).map { cleanToken(String($0)) }
                .joined(separator: " ")
        }.joined(separator: "\n")
    }

    static func cleanToken(_ token: String) -> String {
        // Keep punctuation at the edges as it is.
        let core = token.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        guard !core.isEmpty, let range = token.range(of: core) else { return token }
        let isLatinLetter: (Character) -> Bool = { $0.isASCII && $0.isLetter }
        let letters = core.filter(isLatinLetter).count
        let digits = core.filter { $0.isASCII && $0.isNumber }.count
        guard letters > 0, digits > 0 else { return token }
        if keepsAsWritten(core) { return token }

        // Only look-alike letters next to digits ("2O", "l0", "1O0"): it is a number.
        let onlyLookAlikes = core.filter(isLatinLetter).allSatisfy { letterToDigit[$0] != nil }
        let asLetters = !onlyLookAlikes && letters >= digits
        var fixed = ""
        let characters = Array(core)
        for (index, character) in characters.enumerated() {
            if asLetters, let letter = digitToLetter[character] {
                // Upper case when the neighbours are upper case (e.g. "1NSULIN" → "INSULIN").
                let neighbours = [index > 0 ? characters[index - 1] : nil, index + 1 < characters.count ? characters[index + 1] : nil]
                    .compactMap { $0 }.filter(isLatinLetter)
                let upper = !neighbours.isEmpty && neighbours.allSatisfy(\.isUppercase)
                fixed.append(upper ? letter.upper : letter.lower)
            } else if !asLetters, let digit = letterToDigit[character] {
                fixed.append(digit)
            } else {
                fixed.append(character)
            }
        }
        return token.replacingCharacters(in: range, with: fixed)
    }

    /// Mixed forms that are meant: a letter then a number (B12, T3), chemistry (H2O, CO2, CaCl2),
    /// a number with a unit or suffix (5mg, 10cm, 3D, 2nd).
    static func keepsAsWritten(_ token: String) -> Bool {
        let units = "mg|mcg|ug|g|kg|ml|mL|L|l|dl|dL|cm|mm|m|km|nm|s|ms|h|hr|hrs|min|d|D|st|nd|rd|th|x|mmol|mol|IU|U|bpm|kcal|cal|Hz|kHz|V|mV|Pa|kPa|K|C|F|mmHg"
        let patterns = [
            "^[A-Za-z][0-9]+$",
            "^([A-Z][a-z]?([1-9][0-9]*)?)+$",
            "^[0-9]+(\\.[0-9]+)?(\(units))$"
        ]
        return patterns.contains { token.range(of: $0, options: .regularExpression) != nil }
    }
}
