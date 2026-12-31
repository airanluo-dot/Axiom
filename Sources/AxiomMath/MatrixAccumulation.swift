import Foundation

/// Dot products and traces are scalar contractions. A rounded product may
/// overflow or disappear even when the complete contraction is representable.
/// Keep ordinary binary64 work local and replay risky real sums using the
/// existing GMP rationals and MPFR final projection.
package enum MatrixAccumulation {
    package static func dot(count: Int, term: (Int) -> (Double, Double)) throws -> Double {
        if let value = try compensated(count: count, term: term) { return value }
        var sum: Rational = 0
        for index in 0..<count {
            if index & 255 == 0 { try Task.checkCancellation() }
            let (a, b) = term(index)
            sum = try sum + Rational(exactBinary64: a) * Rational(exactBinary64: b)
        }
        return try project(sum)
    }

    static func typedDot(count: Int, term: (Int) -> (MathValue, MathValue)) throws -> MathValue {
        var approximate = false, complex = false, hasExact = false
        for i in 0..<count {
            let (a, b) = term(i)
            if case .complex = a { complex = true; break }
            if case .complex = b { complex = true; break }
            if !a.isExact || !b.isExact { approximate = true }
            if a.isExact || b.isExact { hasExact = true }
        }
        if complex || !approximate {
            var result = MathValue.integer(0)
            for index in 0..<count {
                if index & 255 == 0 { try Task.checkCancellation() }
                let (a, b) = term(index)
                result = try arithmetic("+", result, arithmetic("*", a, b))
            }
            return result
        }
        if !hasExact, let value = try compensated(count: count, term: { index in
            let (a, b) = term(index)
            return try (a.requireReal(), b.requireReal())
        }) { return .real(value) }

        // Mixed cells retain the actual rationals until final projection.
        // Converting 10^20+3 before subtracting binary64 10^20 would lose 3.
        func rational(_ value: MathValue) throws -> Rational {
            if case .exact(let q) = value { return q }
            return try Rational(exactBinary64: value.requireReal())
        }
        var sum: Rational = 0
        for index in 0..<count {
            try Task.checkCancellation()
            let (a, b) = term(index)
            let product = try rational(a) * rational(b)
            _ = try checked(.exact(product))
            sum = sum + product
            _ = try checked(.exact(sum))
        }
        return .real(try project(sum))
    }

    package static func project(_ sum: Rational) throws -> Double {
        if sum.isZero { return 0 }
        let value = try sum.binary64()
        guard value.isFinite, value != 0 else {
            throw MathError.unsupported("A nonzero matrix result is outside the representable binary64 range")
        }
        return value
    }

    private static func compensated(count: Int, term: (Int) throws -> (Double, Double)) throws -> Double? {
        var sum = 0.0, correction = 0.0, largest = 0.0
        for index in 0..<count {
            if index & 255 == 0 { try Task.checkCancellation() }
            let (a, b) = try term(index)
            if a == 0 || b == 0 { continue }
            let product = a * b
            guard product.isNormal else { return nil }
            let next = sum + product
            guard next.isFinite else { return nil }
            // Neumaier compensation, including the FMA product residual.
            let additionError = abs(sum) >= abs(product) ? (sum - next) + product : (product - next) + sum
            correction += additionError + (-product).addingProduct(a, b)
            largest = max(largest, abs(product))
            sum = next
        }
        if largest == 0 { return 0 }
        let value = sum + correction
        // If the surviving sum is at the scale of accumulated rounding,
        // replay the complete sum. This is never a zero or rank threshold.
        guard value.isNormal, abs(value) > Double(count) * largest.ulp else { return nil }
        return value
    }
}
