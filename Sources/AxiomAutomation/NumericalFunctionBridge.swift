import Foundation
import AxiomMath
import AxiomNumerics

public enum NumericalFunctionBridge {
    private static func arity(_ values: [MathValue], _ count: Int, _ name: String) throws {
        guard values.count == count else { throw MathError.functionArity(name, expected: String(count), actual: values.count) }
    }
    private static func list(_ value: MathValue) throws -> [Double] { try value.requireList().map { try $0.requireReal() } }
    private static func matrix(_ value: MathValue) throws -> Matrix { try Matrix(value.requireList().map { try list($0) }) }
    private static func value(_ matrix: Matrix) -> MathValue { .list(matrix.values.map { .list($0.map(MathValue.real)) }) }
    private static func value(_ number: ComplexScalar) -> MathValue {
        number.imaginary == 0 ? .real(number.real) : .complex(ComplexNumber(real: number.real, imaginary: number.imaginary))
    }
    public static func install(into engine: inout MathEngine) {
        engine.registerFunction(name: "spearman") { args in try arity(args, 2, "spearman"); return .real(try Statistics.spearmanCorrelation(list(args[0]), list(args[1]))) }
        engine.registerFunction(name: "stats") { args in
            try arity(args, 1, "stats"); let s = try Statistics.summary(list(args[0]))
            return .list([s.minimum, s.firstQuartile, s.median, s.thirdQuartile, s.maximum].map(MathValue.real))
        }
        for name in ["det", "trace", "rank", "rref", "inverse", "transpose", "rows", "columns", "eigenvalues", "eigenvectors", "nullspace", "pseudoinverse", "singularvalues"] {
            engine.registerFunction(name: name) { args in
                try arity(args, 1, name); let m = try matrix(args[0])
                switch name {
                case "det": return .real(try m.determinant())
                case "trace":
                    guard m.isSquare else { throw MathError.dimensionMismatch("Trace requires a square matrix") }
                    return .real((0..<m.rowCount).reduce(0) { $0 + m[$1, $1] })
                case "rank": return .integer(Int64(try m.rref().pivotColumns.count))
                case "rref": return value(try m.rref().matrix)
                case "inverse": return value(try m.inverse())
                case "transpose": return value(try m.transposed())
                case "rows": return .list(m.values.map { .list([.list($0.map(MathValue.real))]) })
                case "columns": return .list((0..<m.columnCount).map { column in .list(m.values.map { .list([.real($0[column])]) }) })
                case "eigenvalues": return .list(try m.eigendecomposition().eigenvalues.map { value($0) })
                case "eigenvectors": return .list(try m.eigendecomposition().eigenvectors.map { .list($0.map { value($0) }) })
                case "pseudoinverse": return value(try m.pseudoinverse())
                case "singularvalues": return .list(try m.singularValueDecomposition().singularValues.map(MathValue.real))
                default: return .list(try m.nullspace().map { .list($0.map(MathValue.real)) })
                }
            }
        }
        engine.registerFunction(name: "matmul") { args in try arity(args, 2, "matmul"); return value(try matrix(args[0]).multiplied(by: matrix(args[1]))) }
        engine.registerFunction(name: "matadd") { args in try arity(args, 2, "matadd"); return value(try matrix(args[0]).adding(matrix(args[1]))) }
        engine.registerFunction(name: "identity") { args in
            try arity(args, 1, "identity"); let n = try args[0].requireReal()
            guard n.rounded() == n, n > 0, n <= 1024 else { throw MathError.domain("Identity size must be an integer in 1...1024") }
            return value(try Matrix.identity(Int(n)))
        }
        let distributions = ["normalpdf", "normalcdf", "normalquantile", "tpdf", "tcdf", "tquantile", "chisqpdf", "chisqcdf", "chisqquantile", "binomialpmf", "binomialpdf", "binomialcdf", "binomialquantile", "poissonpmf", "poissonpdf", "poissoncdf", "poissonquantile", "uniformpdf", "uniformcdf", "uniformquantile", "geometricpmf", "geometricpdf", "geometriccdf", "geometricquantile"]
        for name in distributions {
            engine.registerFunction(name: name) { args in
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
            engine.registerFunction(name: name) { args in
                guard args.count == 2 || args.count == 3 else { throw MathError.functionArity(name, expected: "2 or 3 (x/probability, values, optional weights)", actual: args.count) }
                let x = try args[0].requireReal(), values = try list(args[1]), weights = args.count == 3 ? try list(args[2]) : Array(repeating: 1.0, count: values.count)
                let distribution = Distribution.discrete(values: values, weights: weights)
                if name.hasSuffix("cdf") { return .real(try distribution.cdf(x)) }
                if name.hasSuffix("quantile") { return .real(try distribution.quantile(x)) }
                return .real(try distribution.pdf(x))
            }
        }
    }
}

