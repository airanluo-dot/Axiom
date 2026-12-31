import Foundation
import AxiomNumerics

public enum InferenceDistributionKind: String, Codable, Sendable {
    case standardNormal, studentT, chiSquared
}

public struct InferenceDensityPoint: Codable, Sendable, Equatable {
    public let x: Double
    public let density: Double
}

public enum InferenceTailSide: String, Codable, Sendable { case left, right }

/// An unbounded endpoint is encoded as null, never as a non-JSON infinity.
/// Probabilities are computed by the shared distribution kernel, not by
/// integration of the sampled display polyline.
public struct InferenceTailRegion: Codable, Sendable, Equatable {
    public let side: InferenceTailSide
    public let threshold: Double
    public let lower: Double?
    public let upper: Double?
    public let probability: Double
    public let visibleProbability: Double
    public let clippedProbability: Double
    public let points: [InferenceDensityPoint]
}

public struct InferenceDiagram: Codable, Sendable, Equatable {
    public let operation: String
    public let distribution: InferenceDistributionKind
    public let degreesOfFreedom: Double?
    public let alternative: TestAlternative
    public let statistic: Double
    public let pValue: Double
    public let recomputedPValue: Double
    public let xMinimum: Double
    public let xMaximum: Double
    public let yMaximum: Double
    public let density: [InferenceDensityPoint]
    public let tails: [InferenceTailRegion]
    public let thresholds: [Double]
    public let statisticVisible: Bool
    public let omittedLeftProbability: Double
    public let omittedRightProbability: Double
    public let warnings: [String]

    public var distributionDescription: String {
        switch distribution {
        case .standardNormal: return "Standard normal N(0, 1)"
        case .studentT: return "Student t (df = \(degreesOfFreedom.map(InferenceDiagrams.label) ?? "unknown"))"
        case .chiSquared: return "Chi-square (df = \(degreesOfFreedom.map(InferenceDiagrams.label) ?? "unknown"))"
        }
    }

    /// The same complete description is available to assistive technology and
    /// SVG readers even when a tail is too small to resolve in screen pixels.
    public var accessibilityDescription: String {
        let regions = tails.map { tail in
            let sign = tail.side == .left ? "≤" : "≥"
            return "X \(sign) \(InferenceDiagrams.label(tail.threshold)): probability \(InferenceDiagrams.label(tail.probability)), visible \(InferenceDiagrams.label(tail.visibleProbability)), outside viewport \(InferenceDiagrams.label(tail.clippedProbability))"
        }.joined(separator: "; ")
        let window = "Viewport [\(InferenceDiagrams.label(xMinimum)), \(InferenceDiagrams.label(xMaximum))]. Omitted left probability \(InferenceDiagrams.label(omittedLeftProbability)); omitted right probability \(InferenceDiagrams.label(omittedRightProbability))."
        return "\(distributionDescription). Statistic \(InferenceDiagrams.label(statistic)); p-value \(InferenceDiagrams.label(pValue)). \(regions). \(window) " + warnings.joined(separator: " ")
    }
}

public enum InferenceDiagrams {
    /// Builds a finite rendering of the actual null distribution. `samples`
    /// controls the density grid; mode, statistic and visible tail boundaries
    /// are added exactly. Symmetric tests have two separately closed regions.
    public static func make(test: HypothesisTestResult, operation: String, samples: Int = 401) throws -> InferenceDiagram {
        guard (101...8193).contains(samples) else {
            throw AutomationError.invalidArgument("Inference density samples must be between 101 and 8193.")
        }
        guard test.statistic.isFinite, test.pValue.isFinite, (0...1).contains(test.pValue) else {
            throw AutomationError.invalidArgument("An inference diagram needs a finite statistic and a p-value between zero and one.")
        }
        try Task.checkCancellation()
        let kind = try distributionKind(operation)
        let distribution = try nullDistribution(kind, test: test)
        var warnings: [String] = []
        let bounds = try viewport(kind, distribution: distribution, test: test, warnings: &warnings)
        let minimum = bounds.0, maximum = bounds.1
        guard minimum.isFinite, maximum.isFinite, minimum < maximum, (maximum - minimum).isFinite else {
            throw AutomationError.notSupported("This null distribution has no representable finite plotting window.")
        }

        let boundaries: [(InferenceTailSide, Double)]
        switch test.alternative {
        case .less: boundaries = [(.left, test.statistic)]
        case .greater: boundaries = [(.right, test.statistic)]
        case .twoSided: boundaries = [(.left, -abs(test.statistic)), (.right, abs(test.statistic))]
        }
        let thresholds = Array(Set(boundaries.map { $0.1 })).sorted()
        var positions = Set<Double>()
        for index in 0..<samples {
            if index % 64 == 0 { try Task.checkCancellation() }
            let fraction = Double(index) / Double(samples - 1)
            let x: Double
            if kind == .chiSquared {
                if let df = test.degreesOfFreedom, df < 2 {
                    // Log spacing resolves the steep but finite curve near the
                    // explicit cutoff; there is no invented point at x = 0.
                    x = exp(log(minimum) * (1 - fraction) + log(maximum) * fraction)
                } else if minimum == 0, maximum < 100 {
                    x = maximum * fraction * fraction
                } else { x = minimum * (1 - fraction) + maximum * fraction }
            } else {
                // More points near the mode without discarding visible tails.
                x = maximum * sinh(3 * (2 * fraction - 1)) / sinh(3)
            }
            positions.insert(min(maximum, max(minimum, x)))
        }
        positions.insert(minimum); positions.insert(maximum)
        for threshold in thresholds where threshold >= minimum && threshold <= maximum { positions.insert(threshold) }
        let statisticVisible = test.statistic >= minimum && test.statistic <= maximum
        if statisticVisible { positions.insert(test.statistic) }
        let mode = kind == .chiSquared ? max(0, (test.degreesOfFreedom ?? 2) - 2) : 0
        if mode >= minimum && mode <= maximum { positions.insert(mode) }
        var density: [InferenceDensityPoint] = []
        for (index, x) in positions.sorted().enumerated() {
            if index % 64 == 0 { try Task.checkCancellation() }
            density.append(InferenceDensityPoint(x: x, density: try distribution.pdf(x)))
        }
        guard let peak = density.map(\.density).max(), peak.isFinite, peak > 0 else {
            throw AutomationError.notSupported("The null density is not representable in this binary64 plotting window.")
        }
        let yMaximum = peak <= Double.greatestFiniteMagnitude / 1.08 ? peak * 1.08 : peak
        let tails = try boundaries.map { side, threshold in
            try tailRegion(side: side, threshold: threshold, distribution: distribution, density: density, minimum: minimum, maximum: maximum)
        }
        let recomputed = try Statistics.pValue(test.statistic, distribution: distribution, alternative: test.alternative)
        if test.alternative == .twoSided && tails.contains(where: { !$0.probability.isNormal }) &&
            tails.reduce(0, { $0 + $1.probability }) != recomputed {
            warnings.append("Individual tails round at the binary64 underflow boundary. The two-sided probability was calculated before rounding each tail.")
        }
        guard consistent(test.pValue, recomputed) else {
            throw AutomationError.invalidArgument("The supplied test p-value does not match the requested null distribution, degrees of freedom and alternative.")
        }
        let omittedLeft = try distribution.cdf(minimum)
        let omittedRight = try distribution.survival(maximum)
        if !statisticVisible {
            warnings.append("The actual statistic lies outside the finite viewport; its value and all tail probabilities are retained.")
        }
        if tails.contains(where: { $0.points.count < 2 && $0.probability > 0 }) {
            warnings.append("A nonzero tail lies outside the viewport or has no drawable width; its probability is not zero.")
        }
        if test.pValue == 0, test.statistic != 0 {
            warnings.append("The probability kernel returned zero in binary64; the finite plot does not establish an exactly zero mathematical tail probability.")
        }
        warnings.append("The curve is a finite density sample. Shaded pixels do not determine the p-value; a very small tail may be visually unresolved.")
        return InferenceDiagram(operation: operation, distribution: kind, degreesOfFreedom: test.degreesOfFreedom,
                                alternative: test.alternative, statistic: test.statistic, pValue: test.pValue,
                                recomputedPValue: recomputed, xMinimum: minimum, xMaximum: maximum, yMaximum: yMaximum,
                                density: density, tails: tails, thresholds: thresholds, statisticVisible: statisticVisible,
                                omittedLeftProbability: omittedLeft, omittedRightProbability: omittedRight, warnings: warnings)
    }

    /// SVG uses the same points, independent tail polygons and metadata as the
    /// native Canvas. It never recomputes inference from sampled screen areas.
    public static func svg(diagram: InferenceDiagram, width: Int = 1200, height: Int = 700) throws -> String {
        guard (320...4096).contains(width), (240...4096).contains(height) else {
            throw AutomationError.invalidArgument("Inference SVG dimensions must be 320...4096 by 240...4096.")
        }
        try validateRendering(diagram)
        try Task.checkCancellation()
        let left = 62.0, right = Double(width) - 24, top = 76.0, bottom = Double(height) - 90
        let span = diagram.xMaximum - diagram.xMinimum
        func px(_ x: Double) -> Double { left + (x - diagram.xMinimum) / span * (right - left) }
        func py(_ y: Double) -> Double { bottom - y / diagram.yMaximum * (bottom - top) }
        func coordinate(_ point: InferenceDensityPoint) -> String { "\(px(point.x)),\(py(point.density))" }
        func text(_ value: String, x: Double, y: Double, size: Int = 12, anchor: String = "start", fit: Double? = nil) -> String {
            let fitting: String
            if let fit, Double(value.count * size) * 0.58 > fit {
                fitting = " textLength=\"\(fit)\" lengthAdjust=\"spacingAndGlyphs\""
            } else { fitting = "" }
            return "<text x=\"\(x)\" y=\"\(y)\" font-size=\"\(size)\" text-anchor=\"\(anchor)\"\(fitting)>\(MathMarkup.escapeXML(value))</text>"
        }
        var output = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" role=\"img\" aria-labelledby=\"inference-title inference-description\">"
        output += "<title id=\"inference-title\">Null distribution: \(MathMarkup.escapeXML(diagram.distributionDescription))</title>"
        output += "<desc id=\"inference-description\">\(MathMarkup.escapeXML(diagram.accessibilityDescription))</desc>"
        output += "<rect width=\"100%\" height=\"100%\" fill=\"white\"/><g font-family=\"system-ui, sans-serif\" fill=\"#17212B\">"
        output += text(diagram.distributionDescription, x: left, y: 27, size: 18, fit: right - left)
        output += text("Statistic = \(label(diagram.statistic))    p = \(label(diagram.pValue))", x: left, y: 49, size: 14, fit: right - left)
        output += text("Null probability density; orange regions contribute to p", x: left, y: 66, size: 11, fit: right - left)
        output += "<path d=\"M\(left),\(top) V\(bottom) H\(right)\" fill=\"none\" stroke=\"#64748B\" stroke-width=\"1\"/>"
        for tail in diagram.tails where tail.points.count >= 2 {
            try Task.checkCancellation()
            let first = tail.points[0], last = tail.points[tail.points.count - 1]
            let polyline = tail.points.map(coordinate).joined(separator: " L")
            let path = "M\(px(first.x)),\(bottom) L\(polyline) L\(px(last.x)),\(bottom) Z"
            output += "<path class=\"inference-tail \(tail.side.rawValue)\" data-probability=\"\(tail.probability)\" data-threshold=\"\(tail.threshold)\" d=\"\(path)\" fill=\"#E87917\" fill-opacity=\"0.30\"><title>\(MathMarkup.escapeXML(tail.side.rawValue)) tail probability \(tail.probability); outside viewport \(tail.clippedProbability)</title></path>"
        }
        let curve = diagram.density.map(coordinate).joined(separator: " L")
        output += "<path class=\"inference-density\" d=\"M\(curve)\" stroke=\"#176DB6\" stroke-width=\"2.2\" fill=\"none\"/>"
        for threshold in diagram.thresholds where threshold >= diagram.xMinimum && threshold <= diagram.xMaximum {
            output += "<path class=\"inference-threshold\" data-threshold=\"\(threshold)\" d=\"M\(px(threshold)),\(top) V\(bottom)\" stroke=\"#B45309\" stroke-dasharray=\"4 4\" fill=\"none\"/>"
        }
        if diagram.statisticVisible {
            output += "<path class=\"inference-statistic\" data-statistic=\"\(diagram.statistic)\" d=\"M\(px(diagram.statistic)),\(top) V\(bottom)\" stroke=\"#17212B\" stroke-width=\"1.5\" fill=\"none\"/>"
        } else {
            let isLeft = diagram.statistic < diagram.xMinimum
            let x = isLeft ? left : right
            let textX = isLeft ? left + 5 : right - 5
            let arrow = isLeft ? "←" : "→"
            output += text("\(arrow) statistic \(label(diagram.statistic))", x: textX, y: top + 15, size: 11, anchor: isLeft ? "start" : "end", fit: right - left)
            output += "<path class=\"inference-offscreen\" d=\"M\(x),\(top + 20) V\(bottom)\" stroke=\"#17212B\" stroke-dasharray=\"2 4\" fill=\"none\"/>"
        }
        for index in 0...4 {
            let fraction = Double(index) / 4
            let x = diagram.xMinimum * (1 - fraction) + diagram.xMaximum * fraction
            output += text(label(x), x: px(x), y: bottom + 18, size: 11, anchor: "middle")
        }
        output += text("0", x: left - 8, y: bottom + 4, size: 11, anchor: "end")
        output += text(label(diagram.yMaximum), x: left - 8, y: top + 4, size: 10, anchor: "end")
        let omitted = "Probability outside viewport: left \(label(diagram.omittedLeftProbability)); right \(label(diagram.omittedRightProbability))"
        output += text(omitted, x: left, y: Double(height) - 45, size: 11, fit: right - left)
        let rendering = diagram.warnings.joined(separator: " ")
        output += text(rendering, x: left, y: Double(height) - 25, size: 10, fit: right - left)
        output += "</g></svg>"
        return output
    }

    static func label(_ value: Double) -> String {
        String(format: "%.8g", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func distributionKind(_ operation: String) throws -> InferenceDistributionKind {
        switch operation.lowercased() {
        case "ztest", "twosamplez", "proportionz", "twoproportionz", "zproptest": return .standardNormal
        case "ttest", "twosamplet", "pairedt", "pairedttest", "regressiont": return .studentT
        case "chisquareindependence", "chisquaregoodnessoffit", "chisqtest", "chisqgof": return .chiSquared
        default: throw AutomationError.invalidArgument("\(operation) is not a supported hypothesis-test operation for a null distribution diagram.")
        }
    }

    private static func nullDistribution(_ kind: InferenceDistributionKind, test: HypothesisTestResult) throws -> Distribution {
        switch kind {
        case .standardNormal:
            guard test.degreesOfFreedom == nil else {
                throw AutomationError.invalidArgument("A z-test null distribution has no Student/chi-square degrees of freedom.")
            }
            return .normal(mean: 0, standardDeviation: 1)
        case .studentT, .chiSquared:
            guard let degrees = test.degreesOfFreedom, degrees.isFinite, degrees > 0 else {
                throw AutomationError.invalidArgument("This null distribution requires finite positive degrees of freedom.")
            }
            if kind == .studentT { return .studentT(degreesOfFreedom: degrees) }
            guard test.statistic >= 0, test.alternative == .greater else {
                throw AutomationError.invalidArgument("Chi-square inference diagrams require a nonnegative score and a right-tailed test.")
            }
            return .chiSquared(degreesOfFreedom: degrees)
        }
    }

    private static func viewport(_ kind: InferenceDistributionKind, distribution: Distribution,
                                 test: HypothesisTestResult, warnings: inout [String]) throws -> (Double, Double) {
        if kind != .chiSquared {
            let base: Double = kind == .standardNormal ? 4 : (test.degreesOfFreedom ?? 2) < 2 ? 12 : 6
            let cap: Double = kind == .standardNormal ? 12 : 48
            let magnitude = abs(test.statistic)
            let extent = magnitude <= cap ? max(base, min(cap, magnitude + max(0.5, magnitude * 0.1))) : base
            return (-extent, extent)
        }
        let degrees = test.degreesOfFreedom!
        let deviation = sqrt(degrees) * sqrt(2.0)
        guard deviation.isFinite, degrees < Double.greatestFiniteMagnitude - 8 * deviation else {
            throw AutomationError.notSupported("The chi-square plotting window exceeds the finite numeric range.")
        }
        var minimum = max(0, degrees - 8 * deviation)
        let baseMaximum = max(8, degrees + 8 * deviation)
        var maximum = baseMaximum
        if test.statistic > baseMaximum, test.statistic / baseMaximum <= 3 {
            maximum = test.statistic + deviation
        }
        if degrees < 2 {
            minimum = max(Double.leastNormalMagnitude, degrees * 0.0001)
            let omitted = try distribution.cdf(minimum)
            warnings.append("Chi-square density is unbounded at zero for df < 2. Rendering starts at x = \(label(minimum)), omitting left probability \(label(omitted)); no finite density is fabricated at zero.")
        }
        return (minimum, maximum)
    }

    private static func tailRegion(side: InferenceTailSide, threshold: Double, distribution: Distribution,
                                   density: [InferenceDensityPoint], minimum: Double, maximum: Double) throws -> InferenceTailRegion {
        let probability: Double, visible: Double, clipped: Double
        let points: [InferenceDensityPoint]
        if side == .left {
            probability = try Statistics.pValue(threshold, distribution: distribution, alternative: .less)
            let end = min(threshold, maximum)
            visible = end > minimum ? try distribution.probability(from: minimum, through: end) : 0
            let leftOutside = try distribution.cdf(min(threshold, minimum))
            let rightOutside = threshold > maximum ? try distribution.probability(from: maximum, through: threshold) : 0
            clipped = min(probability, leftOutside + rightOutside)
            points = density.filter { $0.x <= threshold }
        } else {
            probability = try Statistics.pValue(threshold, distribution: distribution, alternative: .greater)
            let start = max(threshold, minimum)
            visible = start < maximum ? try distribution.probability(from: start, through: maximum) : 0
            let rightOutside = try distribution.survival(max(threshold, maximum))
            let leftOutside = threshold < minimum ? try distribution.probability(from: threshold, through: minimum) : 0
            clipped = min(probability, rightOutside + leftOutside)
            points = density.filter { $0.x >= threshold }
        }
        return InferenceTailRegion(side: side, threshold: threshold, lower: side == .left ? nil : threshold,
                                   upper: side == .left ? threshold : nil, probability: probability,
                                   visibleProbability: min(probability, visible), clippedProbability: clipped, points: points)
    }

    private static func consistent(_ supplied: Double, _ computed: Double) -> Bool {
        if supplied == computed { return true }
        guard supplied > 0, computed > 0 else { return false }
        return abs(supplied - computed) / max(supplied, computed) <= 1e-8
    }

    private static func validateRendering(_ diagram: InferenceDiagram) throws {
        let span = diagram.xMaximum - diagram.xMinimum
        guard diagram.xMinimum.isFinite, diagram.xMaximum.isFinite, span.isFinite, span > 0,
              diagram.yMaximum.isFinite, diagram.yMaximum > 0,
              diagram.statistic.isFinite, diagram.pValue.isFinite, (0...1).contains(diagram.pValue),
              diagram.density.count >= 2 else {
            throw AutomationError.invalidArgument("The inference diagram contains invalid rendering bounds or values.")
        }
        func validPoints(_ points: [InferenceDensityPoint]) -> Bool {
            var previous = -Double.infinity
            for point in points {
                guard point.x.isFinite, point.x > previous, point.x >= diagram.xMinimum, point.x <= diagram.xMaximum,
                      point.density.isFinite, point.density >= 0, point.density <= diagram.yMaximum else { return false }
                previous = point.x
            }
            return true
        }
        guard validPoints(diagram.density), diagram.thresholds.allSatisfy(\.isFinite),
              diagram.tails.allSatisfy({ $0.threshold.isFinite && $0.probability.isFinite && (0...1).contains($0.probability) && validPoints($0.points) }) else {
            throw AutomationError.invalidArgument("Inference density points must be finite, ordered and inside the plotting window.")
        }
    }
}
