import Foundation

public enum SeriesConvergence: String, Codable, Sendable { case absolute, conditional, divergent, undetermined }
public enum SeriesEvidenceKind: String, Codable, Sendable { case proof, numericalObservation }
public enum SeriesProofRule: String, Codable, Sendable {
    case zero, geometric, pSeries, alternatingSeries, ratioTest, comparison, termTest, telescoping, exponential, unrecognized
}
public enum SeriesStopReason: String, Codable, Sendable {
    case tolerance, termBudget, provedDivergence, undefinedTerm, numericalRange, exactArithmeticBudget
}

public struct SeriesAnalysisOptions: Codable, Sendable, Equatable {
    public var maximumTerms: Int
    public var absoluteTolerance: Double
    public var maximumExactDigits: Int
    public var observationWindow: Int
    public init(maximumTerms: Int = 512, absoluteTolerance: Double = 1e-10,
                maximumExactDigits: Int = 4096, observationWindow: Int = 16) {
        self.maximumTerms = maximumTerms; self.absoluteTolerance = absoluteTolerance
        self.maximumExactDigits = maximumExactDigits; self.observationWindow = observationWindow
    }
    func validate() throws {
        guard (1...10_000).contains(maximumTerms), (16...10_000).contains(maximumExactDigits),
              (2...256).contains(observationWindow), absoluteTolerance.isFinite, absoluteTolerance > 0 else {
            throw MathError.domain("Series options require 1...10000 terms, 16...10000 exact digits, a 2...256 observation window, and finite positive absolute tolerance")
        }
    }
}

public struct SeriesEvidence: Codable, Sendable, Equatable {
    public let kind: SeriesEvidenceKind
    public let rule: SeriesProofRule
    public let message: String
    public let assumptions: [String]
    public let sources: [String]
}

/// A mathematical bound on the omitted tail after the ideal finite partial
/// sum. It does not include rounding in evaluating or adding sampled terms.
/// approximateUpperBound is a display approximation, never a certified bound.
public struct SeriesRemainderBound: Codable, Sendable, Equatable {
    public let upperBound: MathExpression
    public let exactUpperBound: Rational?
    public let approximateUpperBound: Double?
    public let rule: SeriesProofRule
    public let appliesTo: String
}

public struct SeriesAnalysisResult: Codable, Sendable, Equatable {
    public let source: String
    public let index: String
    public let from: Int
    public let options: SeriesAnalysisOptions
    public let convergence: SeriesConvergence
    public let evidence: [SeriesEvidence]
    public let partialSum: MathValue
    public let termsSummed: Int
    /// Original term evaluations, including an unsuccessful final attempt.
    public let evaluations: Int
    public let lastIndex: Int?
    /// A mathematical expression, not a rounded claim of an exact real value.
    public let exactSum: MathExpression?
    public let remainderBound: SeriesRemainderBound?
    /// Heuristic floating-point accumulation error for the finite partial sum.
    /// Does not include error inside a transcendental or external native call.
    public let numericalErrorEstimate: Double?
    /// Magnitude of the sum of the most recent sampled window; never a tail bound.
    public let recentBlockMagnitude: Double?
    public let toleranceCertified: Bool
    public let stopReason: SeriesStopReason
    public let failedIndex: Int?
    public let errorMessage: String?
    public let notes: [String]
}

extension MathEngine {
    /// Analyzes real infinite series. Structural proofs and finite observations
    /// remain distinct; an unrecognized expression always stays undetermined.
    /// Cancellation propagates, while term/domain/representation failures are
    /// returned with the exact failed index and the unskipped finite prefix.
    public func analyzeSeries(_ source: String, index: String = "n", from: Int = 1,
                              options: SeriesAnalysisOptions = .init()) throws -> SeriesAnalysisResult {
        try Task.checkCancellation(); try options.validate()
        guard (-1_000_000_000...1_000_000_000).contains(from) else { throw MathError.domain("The first series index must be in -1000000000...1000000000") }
        let variable = try Self.validatedIdentifier(index), expression = try parse(source)
        var recognizer = SeriesRecognizer(engine: self, index: variable, from: from, digitBudget: options.maximumExactDigits)
        var notes = Set<String>()
        let structure: SeriesStructure?
        do { structure = try recognizer.recognize(expression) }
        catch is CancellationError { throw CancellationError() }
        catch { structure = nil; notes.insert("Structural analysis exceeded its exact arithmetic budget or could not validate a factor; finite sampling does not replace a proof.") }
        notes.formUnion(recognizer.assumptions)
        let proof = try structure?.proof(from: from)
        let convergence = proof?.convergence ?? .undetermined
        var evidence = proof.map { [$0.evidence] } ?? []
        var exact: Rational? = 0, sum = 0.0, compensation = 0.0, absoluteSum = 0.0
        var terms = 0, evaluations = 0, lastIndex: Int?, failedIndex: Int?, errorMessage: String?
        var recent: [Double?] = [], remainder: SeriesRemainderBound?, certified = false
        var stop: SeriesStopReason = .termBudget
        let tolerance = try seriesBinaryRational(options.absoluteTolerance)
        let countLimit = convergence == .divergent ? min(options.maximumTerms, 16) : options.maximumTerms
        for position in 0..<countLimit {
            try Task.checkCancellation()
            let n = from + position
            evaluations += 1
            let value: MathValue
            do { value = try evaluate(expression, bindings: [variable: .integer(Int64(n))]) }
            catch is CancellationError { throw CancellationError() }
            catch {
                failedIndex = n; errorMessage = error.localizedDescription
                if case MathError.resourceLimit = error { stop = .exactArithmeticBudget }
                else { stop = structure == nil ? .undefinedTerm : .numericalRange }
                if structure != nil { notes.insert("The structural mathematical conclusion is independent of the kernel's reported evaluation/representation limit; no failed term was skipped.") }
                break
            }
            if case .exact(let term) = value, let previous = exact {
                // Bound work before forming the cross products of denominators.
                let projected = max(previous.numerator.decimalDigitCount + term.denominator.decimalDigitCount,
                                    term.numerator.decimalDigitCount + previous.denominator.decimalDigitCount)
                if max(term.numerator.decimalDigitCount, term.denominator.decimalDigitCount) > options.maximumExactDigits
                    || projected > 2 * options.maximumExactDigits + 2 {
                    stop = .exactArithmeticBudget; failedIndex = n; errorMessage = "The next exact term exceeds the configured digit budget"; break
                }
                let updated = previous + term
                if max(updated.numerator.decimalDigitCount, updated.denominator.decimalDigitCount) > options.maximumExactDigits {
                    stop = .exactArithmeticBudget; failedIndex = n; errorMessage = "The next exact partial sum exceeds the configured digit budget"; break
                }
                exact = updated
            } else {
                let term: Double
                do { term = try value.requireReal() }
                catch {
                    stop = .undefinedTerm; failedIndex = n; errorMessage = error.localizedDescription; break
                }
                let exactUnderflow: Bool
                if case .exact(let rational) = value { exactUnderflow = term == 0 && !rational.isZero }
                else { exactUnderflow = false }
                if term == 0, structure?.coefficient.isZero == false || exactUnderflow {
                    stop = .numericalRange; failedIndex = n
                    errorMessage = "A structurally nonzero term rounded to zero; it was not silently omitted"
                    break
                }
                if let previous = exact {
                    let numeric = try previous.binary64()
                    guard numeric.isFinite, numeric != 0 || previous.isZero else {
                        stop = .numericalRange; failedIndex = n; errorMessage = "The exact prefix cannot be represented in binary64 for mixed numerical summation"; break
                    }
                    sum = numeric; absoluteSum = abs(numeric); exact = nil
                    notes.insert("The partial sum includes binary64 terms. The accumulation estimate omits errors inside term evaluation and is not a mathematical error bound.")
                }
                let corrected = term - compensation, next = sum + corrected
                let nextCompensation = (next - sum) - corrected
                guard next.isFinite, nextCompensation.isFinite else {
                    stop = .numericalRange; failedIndex = n; errorMessage = "A finite partial sum exceeded binary64; later terms were not used to cancel an infinity"; break
                }
                sum = next; compensation = nextCompensation; absoluteSum += abs(term)
            }
            terms += 1; lastIndex = n
            let numeric: Double?
            if let number = try value.projectedReal(), number.isFinite {
                if case .exact(let term) = value, number == 0 && !term.isZero { numeric = nil }
                else { numeric = number }
            } else { numeric = nil }
            recent.append(numeric)
            if recent.count > options.observationWindow { recent.removeFirst() }
            if let structure, convergence == .absolute || convergence == .conditional {
                do {
                    if let bound = try structure.bound(after: n) {
                        let boundValue: MathValue?
                        do { boundValue = try evaluate(bound.expression) }
                        catch is CancellationError { throw CancellationError() }
                        catch { boundValue = nil }
                        let rational: Rational?
                        if let boundValue, case .exact(let value) = boundValue { rational = value } else { rational = nil }
                        let approximation: Double?
                        if let boundValue, let value = try boundValue.projectedReal(), value.isFinite, value > 0 || rational?.isZero == true { approximation = value }
                        else { approximation = nil }
                        remainder = .init(upperBound: bound.expression, exactUpperBound: rational,
                            approximateUpperBound: approximation, rule: bound.rule,
                            appliesTo: "Absolute omitted tail after the ideal finite partial sum; excludes numerical evaluation and addition error")
                        if exact != nil, let rational, rational >= 0, rational <= tolerance {
                            certified = true; stop = .tolerance; break
                        }
                    }
                } catch is CancellationError { throw CancellationError() }
                catch { notes.insert("A symbolic remainder estimate could not be evaluated within the arithmetic budget.") }
            }
        }
        try Task.checkCancellation()
        if failedIndex == nil, !certified, convergence == .divergent { stop = .provedDivergence }
        var recentMagnitude: Double?
        if !recent.isEmpty, recent.allSatisfy({ $0 != nil }) {
            var window = 0.0, correction = 0.0
            for value in recent.compactMap({ $0 }) { let adjusted = value - correction, next = window + adjusted; correction = (next - window) - adjusted; window = next }
            if window.isFinite { recentMagnitude = abs(window) }
        }
        let errorEstimate: Double?
        if exact == nil, absoluteSum.isFinite {
            let estimate = (2 + Double(terms) * Double.ulpOfOne) * Double.ulpOfOne * absoluteSum
            errorEstimate = estimate.isFinite ? estimate : nil
        } else { errorEstimate = nil }
        if convergence == .undetermined {
            evidence.append(.init(kind: .numericalObservation, rule: .unrecognized,
                message: "\(terms) terms were actually summed. Finite samples, small successive terms, or stable partial sums do not establish infinite-series convergence.",
                assumptions: ["No supported structural proof matched this original expression"],
                sources: [SeriesReferences.integral]))
        }
        if exact != nil { notes.insert("The finite partial sum retains exact rational arithmetic. A numerical display of a symbolic remainder bound is still only an approximation.") }
        if recent.contains(where: { $0 == nil }) { notes.insert("Some exact sampled terms are outside binary64's display range; the recent-window observation is unavailable.") }
        return .init(source: source, index: variable, from: from, options: options, convergence: convergence, evidence: evidence,
            partialSum: exact.map(MathValue.exact) ?? .real(sum), termsSummed: terms, evaluations: evaluations, lastIndex: lastIndex,
            exactSum: proof?.exactSum, remainderBound: remainder, numericalErrorEstimate: errorEstimate,
            recentBlockMagnitude: recentMagnitude, toleranceCertified: certified, stopReason: stop,
            failedIndex: failedIndex, errorMessage: errorMessage, notes: notes.sorted())
    }
}

enum SeriesReferences {
    static let geometric = "https://openstax.org/books/calculus-volume-2/pages/5-2-infinite-series"
    static let integral = "https://openstax.org/books/calculus-volume-2/pages/5-3-the-divergence-and-integral-tests"
    static let alternating = "https://openstax.org/books/calculus-volume-2/pages/5-5-alternating-series"
    static let ratio = "https://openstax.org/books/calculus-volume-2/pages/5-6-ratio-and-root-tests"
    static let exponential = "https://ocw.mit.edu/courses/res-18-001-calculus-fall-2023/mitres_18_001_f17_full_book.pdf#page=456"
    static let zeta = "https://dlmf.nist.gov/25.6"
}

func seriesMagnitude(_ value: Rational) -> Rational { value < 0 ? -value : value }

/// Exact value of a supplied finite binary64 binding or tolerance. Builtin
/// transcendental constants are not passed through this conversion as proofs.
func seriesBinaryRational(_ value: Double) throws -> Rational {
    guard value.isFinite else { throw MathError.domain("A finite series constant is required") }
    if value == 0 { return 0 }
    let bits = value.bitPattern, exponentBits = Int((bits >> 52) & 0x7ff)
    let fraction = bits & 0x000f_ffff_ffff_ffff
    let significand = exponentBits == 0 ? fraction : fraction | 0x0010_0000_0000_0000
    let exponent = exponentBits == 0 ? -1074 : exponentBits - 1023 - 52
    var numerator = BigInteger(Int64(significand)), denominator = BigInteger.one
    if exponent >= 0 { numerator = try numerator * BigInteger(2).power(exponent) }
    else { denominator = try BigInteger(2).power(-exponent) }
    if value.sign == .minus { numerator = -numerator }
    return try Rational(numerator, denominator)
}
