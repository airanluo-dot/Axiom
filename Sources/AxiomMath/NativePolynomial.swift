import Foundation
import CNativeMath

enum NativePolynomial {
    struct Factorization {
        struct Factor {
            let coefficients: [Rational]
            let multiplicity: Int
        }
        let content: Rational
        let factors: [Factor]
    }

    static func factor(_ coefficients: [Rational]) throws -> Factorization {
        try Task.checkCancellation()
        guard !coefficients.isEmpty, coefficients.count <= 65 else {
            throw MathError.resourceLimit("Native polynomial factorization exceeds degree 64")
        }
        let input = coefficients.map(\.description).joined(separator: ";")
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = input.utf8CString.withUnsafeBufferPointer {
            axiom_polynomial_factor($0.baseAddress, $0.count - 1, &output, &length)
        }
        guard status == AXIOM_NATIVE_SUCCESS else {
            if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
                throw MathError.resourceLimit("Native polynomial factorization exceeds the degree or coefficient budget")
            }
            throw MathError.nonConvergence("Native polynomial factorization failed (status \(status.rawValue))")
        }
        guard let output else { throw MathError.nonConvergence("Native polynomial factorization returned no result") }
        defer { axiom_native_free(output) }
        guard (1...262144).contains(length) else { throw MathError.nonConvergence("Invalid native factorization result length") }
        let text = String(cString: output)
        guard text.utf8.count == length else { throw MathError.nonConvergence("Invalid native factorization encoding") }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first else { throw MathError.nonConvergence("Missing native factorization content") }
        let content = try factorCoefficient(first)
        let inputDegree = coefficients.lastIndex(where: { !$0.isZero }) ?? 0
        var totalDegree = 0
        var factors: [Factorization.Factor] = []
        var distinct: Set<[Rational]> = []
        for line in lines.dropFirst() {
            try Task.checkCancellation()
            let fields = line.split(separator: "|", omittingEmptySubsequences: false)
            guard fields.count == 2, let multiplicity = Int(fields[0]), (1...64).contains(multiplicity) else {
                throw MathError.nonConvergence("Invalid native polynomial multiplicity")
            }
            let values = try fields[1].split(separator: ";", omittingEmptySubsequences: false).map(factorCoefficient)
            guard (2...65).contains(values.count), values.allSatisfy(\.isInteger), values.last! > 0,
                  distinct.insert(values).inserted else { throw MathError.nonConvergence("Invalid native polynomial factor") }
            totalDegree += (values.count - 1) * multiplicity
            guard totalDegree <= inputDegree else { throw MathError.nonConvergence("Native factor degrees exceed the input") }
            factors.append(.init(coefficients: values, multiplicity: multiplicity))
        }
        guard totalDegree == inputDegree, inputDegree == 0 || !content.isZero else {
            throw MathError.nonConvergence("Native factorization is incomplete")
        }
        try Task.checkCancellation()
        return Factorization(content: content, factors: factors)
    }

    private static func factorCoefficient(_ source: Substring) throws -> Rational {
        let parts = source.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { throw MathError.nonConvergence("Invalid native factor coefficient") }
        let numerator = try BigInteger(String(parts[0]))
        let value = parts.count == 1 ? Rational(numerator) : try Rational(numerator, BigInteger(String(parts[1])))
        guard value.description == String(source) else { throw MathError.nonConvergence("Noncanonical native factor coefficient") }
        return value
    }

    static func power(_ coefficients: [Rational], exponent: Int) throws -> [Rational] {
        try Task.checkCancellation()
        guard (0...64).contains(exponent) else { throw MathError.resourceLimit("Native polynomial exponent exceeds 64") }
        let input = coefficients.map(\.description).joined(separator: ";")
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = input.utf8CString.withUnsafeBufferPointer {
            axiom_polynomial_power($0.baseAddress, $0.count - 1, UInt32(exponent), &output, &length)
        }
        guard status == AXIOM_NATIVE_SUCCESS else {
            if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
                throw MathError.resourceLimit("Native polynomial expansion exceeds the degree or coefficient budget")
            }
            throw MathError.nonConvergence("Native polynomial expansion failed (status \(status.rawValue))")
        }
        guard let output else { throw MathError.nonConvergence("Native polynomial expansion returned no coefficients") }
        defer { axiom_native_free(output) }
        let values = try String(cString: output).split(separator: ";", omittingEmptySubsequences: false).map { source -> Rational in
            let parts = source.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 1 || parts.count == 2 else { throw MathError.nonConvergence("Invalid native polynomial coefficient") }
            let numerator = try BigInteger(String(parts[0]))
            return parts.count == 1 ? Rational(numerator) : try Rational(numerator, BigInteger(String(parts[1])))
        }
        try Task.checkCancellation()
        return values
    }
}
