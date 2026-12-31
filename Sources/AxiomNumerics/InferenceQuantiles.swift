import AxiomMath
import Foundation

extension Distribution {
    /// Invert over the ordered finite binary64 lattice. A rounded CDF may be
    /// constant across many representable coordinates, especially near 1/2,
    /// at the upper endpoint and for subnormal probabilities. Compare the
    /// unrounded probability balls first, then the exact final midpoint.
    func inferenceQuantile(_ p: Double, family: NativeInferenceTails.Family, degrees: Double,
                           location: Double = 0, scale: Double = 1) throws -> Double {
        try Task.checkCancellation()
        if family == .chiSquare && p == 0 { return 0 }
        guard p > 0 && p < 1 else {
            throw NumericsError.invalidArgument("Endpoint quantiles for this distribution are unbounded.")
        }
        if family == .studentT && p == 0.5 { return location }
        if degrees == 1 || degrees == 2 {
            let result = try NativeInferenceTails.closedQuantile(family, probability: p, degrees: degrees,
                                                                  location: location, scale: scale)
            guard result.isFinite else { throw NumericsError.nonFiniteResult }
            return result
        }
        let certified = family == .studentT ? degrees <= 0x1p64 : degrees <= 1024
        let signMask = UInt64(1) << 63
        func key(_ value: Double) -> UInt64 {
            value.sign == .minus ? ~value.bitPattern : (value.bitPattern | signMask)
        }
        func value(_ key: UInt64) -> Double {
            Double(bitPattern: key & signMask == 0 ? ~key : key & ~signMask)
        }
        func order(_ a: Double, _ b: Double) throws -> Int {
            try NativeInferenceTails.quantileOrder(family, probability: p, degrees: degrees,
                                                   location: location, scale: scale, first: a, second: b)
        }
        func below(_ x: Double) throws -> Bool {
            try Task.checkCancellation()
            if certified { return try order(x, x) < 0 }
            // For degrees beyond the bounded native kernel use the existing
            // distribution functions, comparing the smaller tail directly.
            return p > 0.5 ? try survival(x) > 1 - p : try cdf(x) < p
        }

        let maximum = Double.greatestFiniteMagnitude
        let lower = family == .chiSquare ? 0 : (p > 0.5 ? location : -maximum)
        let upper = family == .chiSquare || p > 0.5 ? maximum : location
        if try below(upper) { throw NumericsError.nonFiniteResult }
        if try !below(lower) {
            if certified, try order(lower, lower) == 0 { return lower }
            throw NumericsError.nonFiniteResult
        }
        var lo = key(lower), hi = key(upper)
        // UInt64 bisection halves the remaining representable interval, so
        // no more than 64 steps are needed even across the entire exponent range.
        while hi - lo > 1 {
            let mid = lo + (hi - lo) / 2
            if try below(value(mid)) { lo = mid }
            else { hi = mid }
        }
        if !certified { return value(hi) }
        let comparison = try order(value(lo), value(hi))
        if comparison == 0 { return value(lo).bitPattern & 1 == 0 ? value(lo) : value(hi) }
        return comparison < 0 ? value(hi) : value(lo)
    }
}
