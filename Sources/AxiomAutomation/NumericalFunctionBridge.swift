import Foundation
import AxiomMath
import AxiomNumerics

public enum NumericalFunctionBridge {
    private static func arity(_ values: [MathValue], _ count: Int, _ name: String) throws {
        guard values.count == count else { throw MathError.functionArity(name, expected: String(count), actual: values.count) }
    }
    private static func list(_ value: MathValue) throws -> [Double] { try value.requireList().map { try $0.requireReal() } }
    private static func realMatrix(_ matrix: MathMatrix) throws -> Matrix {
        var rows: [[Double]] = []
        for row in matrix.values {
            var entries: [Double] = []
            for entry in row {
                if case .complex(let number) = entry, number.imaginary != 0 {
                    throw MathError.unsupported("This numerical matrix backend accepts real entries; complex matrix elimination and decomposition require a complex backend.")
                }
                entries.append(try entry.requireReal())
            }
            rows.append(entries)
        }
        return try Matrix(rows)
    }
    private static func value(_ matrix: Matrix) throws -> MathValue {
        let rows: [[MathValue]] = matrix.values.map { $0.map(MathValue.real) }
        return .matrix(try MathMatrix(rows))
    }
    private static func value(_ number: ComplexScalar) -> MathValue {
        number.imaginary == 0 ? .real(number.real) : .complex(ComplexNumber(real: number.real, imaginary: number.imaginary))
    }
    private static func perform(_ operation: MatrixOperation, matrix input: MathMatrix, tolerance: Double) throws -> MathValue {
        guard tolerance.isFinite, tolerance > 0, tolerance < 1 else {
            throw NumericsError.invalidArgument("Numerical matrix tolerance must be finite and between zero and one.")
        }
        if operation == .inverse, input.values.joined().contains(where: { value in
            if case .complex(let number) = value { return number.imaginary != 0 }
            return false
        }) {
            return .matrix(try NativeComplexMatrixInverse.inverted(input, tolerance: tolerance))
        }
        let matrix = try realMatrix(input)
        switch operation {
        case .determinant:
            return .real(try matrix.determinant(tolerance: tolerance))
        case .inverse:
            return try value(matrix.inverse(tolerance: tolerance))
        case .rref:
            return try value(matrix.rref(tolerance: tolerance).matrix)
        case .rank:
            return .integer(Int64(try matrix.rank(tolerance: tolerance)))
        case .eigenvalues:
            let decomposition = try matrix.eigendecomposition(tolerance: tolerance)
            return .list(decomposition.eigenvalues.map { value($0) })
        case .eigenvectors:
            let decomposition = try matrix.eigendecomposition(tolerance: tolerance)
            var columns: [MathValue] = []
            for column in decomposition.eigenvalues.indices {
                let rows: [[MathValue]] = decomposition.eigenvectors.map { [value($0[column])] }
                columns.append(.matrix(try MathMatrix(rows)))
            }
            return .list(columns)
        case .rowspace:
            let basis = try matrix.rowSpace(tolerance: tolerance)
            return .list(try basis.map { .matrix(try MathMatrix([$0.map(MathValue.real)])) })
        case .nullspace, .leftnullspace, .columnspace:
            let basis: [[Double]]
            if operation == .columnspace { basis = try matrix.columnSpace(tolerance: tolerance) }
            else if operation == .leftnullspace { basis = try matrix.transposed().nullspace(tolerance: tolerance) }
            else { basis = try matrix.nullspace(tolerance: tolerance) }
            var columns: [MathValue] = []
            for vector in basis {
                let rows: [[MathValue]] = vector.map { [.real($0)] }
                columns.append(.matrix(try MathMatrix(rows)))
            }
            return .list(columns)
        case .pseudoinverse:
            return try value(matrix.pseudoinverse(tolerance: tolerance))
        case .singularvalues:
            let decomposition = try matrix.singularValueDecomposition()
            return .list(decomposition.singularValues.map(MathValue.real))
        }
    }
    public static func install(into engine: inout MathEngine) {
        GeometryFunctionBridge.install(into: &engine)
        StatisticalValueBridge.install(into: &engine)
        RegressionFunctionBridge.install(into: &engine)
        // Named matrix functions and exact arithmetic belong to AxiomMath. The
        // composition layer supplies only the approximate decomposition backend,
        // so installing numerical functions never overwrites exact determinants,
        // inverse matrices, or the distinct typed matrix multiplication rules.
        engine.registerMatrixBackend { operation, matrix, tolerance in
            try perform(operation, matrix: matrix, tolerance: tolerance)
        }
        engine.registerFunction(name: "spearman") { args in
            try arity(args, 2, "spearman")
            let x = try ListStatistics.exactValues(args[0].requireList())
            let y = try ListStatistics.exactValues(args[1].requireList())
            return .real(try ListStatistics.correlation(x, y, ranks: true))
        }
        engine.registerFunction(name: "stats") { args in
            // The five-number list has no dependence on whether the total,
            // mean or variance can be represented as a Double.
            try arity(args, 1, "stats")
            let data = try ListStatistics.exactValues(args[0].requireList())
            let summary = try ListStatistics.quantiles(data, probabilities: (0...4).map { try Rational(Int64($0)).divided(by: 4) })
            if args[0].isExact { return .list(summary.map(MathValue.exact)) }
            return .list(try summary.map { .real(try MathValue.exact($0).requireReal()) })
        }
        let distributions = ["normalpdf", "normalcdf", "normalquantile", "tpdf", "tcdf", "tquantile", "chisqpdf", "chisqcdf", "chisqquantile", "binomialpmf", "binomialpdf", "binomialcdf", "binomialquantile", "poissonpmf", "poissonpdf", "poissoncdf", "poissonquantile", "uniformpdf", "uniformcdf", "uniformquantile", "geometricpmf", "geometricpdf", "geometriccdf", "geometricquantile"]
        for name in distributions {
            engine.registerFunction(name: name, broadcast: .all) { args in
                let numbers = try args.map { try $0.requireReal() }
                if name.hasPrefix("normal") || name.hasPrefix("uniform") {
                    guard (1...3).contains(args.count) else { throw MathError.functionArity(name, expected: "1 to 3 (x, location/minimum, scale/maximum)", actual: args.count) }
                } else if name.hasPrefix("t") {
                    guard (2...4).contains(args.count) else { throw MathError.functionArity(name, expected: "2 to 4 (x, degrees of freedom, shift, scale)", actual: args.count) }
                } else { try arity(args, name.hasPrefix("binomial") ? 3 : 2, name) }
                let distribution: Distribution
                if name.hasPrefix("normal") { distribution = .normal(mean: numbers.count > 1 ? numbers[1] : 0, standardDeviation: numbers.count > 2 ? numbers[2] : 1) }
                else if name.hasPrefix("chisq") { distribution = .chiSquared(degreesOfFreedom: numbers[1]) }
                else if name.hasPrefix("binomial") {
                    guard numbers[1].rounded() == numbers[1], numbers[1] >= 0, numbers[1] <= 10_000_000 else { throw MathError.domain("Invalid binomial trial count") }
                    distribution = .binomial(trials: Int(numbers[1]), probability: numbers[2])
                } else if name.hasPrefix("poisson") { distribution = .poisson(rate: numbers[1]) }
                else if name.hasPrefix("uniform") { distribution = .uniform(minimum: numbers.count > 1 ? numbers[1] : 0, maximum: numbers.count > 2 ? numbers[2] : 1) }
                else if name.hasPrefix("geometric") { distribution = .geometric(probability: numbers[1]) }
                else { distribution = .studentTLocationScale(degreesOfFreedom: numbers[1], location: numbers.count > 2 ? numbers[2] : 0, scale: numbers.count > 3 ? numbers[3] : 1) }
                if name.hasSuffix("quantile") { return .real(try distribution.quantile(numbers[0])) }
                if name.hasSuffix("cdf") { return .real(try distribution.cdf(numbers[0])) }
                if name.hasSuffix("pmf") { return .real(try distribution.pdf(numbers[0])) }
                return .real(try distribution.pdfRounded(numbers[0]))
            }
        }
        for name in ["discretepmf", "discretecdf", "discretequantile"] {
            engine.registerFunction(name: name, broadcast: .arguments([0])) { args in
                guard args.count == 2 || args.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3 (x/probability, values, optional weights)", actual: args.count) }
                let law = try MathDistribution(discreteValues: args[1].requireList(),
                    weights: args.count == 3 ? args[2].requireList() : nil)
                let op: DistributionOperation = name.hasSuffix("cdf") ? .cdf : name.hasSuffix("quantile") ? .inverseCDF : .pmf
                return try StatisticalValueBridge.perform(op, distribution: law, arguments: [args[0]])
            }
        }
    }
}

