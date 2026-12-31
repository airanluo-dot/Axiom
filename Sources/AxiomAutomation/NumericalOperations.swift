import Foundation
import AxiomMath
import AxiomNumerics

extension AutomationService {
    func matrixOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        if a["expression"] != nil { return try matrixExpressionOperation(a) }
        let op = try a.string("op", default: "rref")
        if op == "identity" { return try .from(Matrix.identity(a.integer("size", range: 1...1024))) }
        let m = try Matrix(a.matrix())
        let tolerance = try a.number("tolerance", default: 1e-12)
        switch op {
        case "determinant", "det": return .number(try m.determinant(tolerance: tolerance))
        case "inverse": return try .from(m.inverse(tolerance: tolerance))
        case "transpose": return try .from(m.transposed())
        case "rref": return try .from(m.rref(tolerance: tolerance))
        case "rank": return .number(Double(try m.rank(tolerance: tolerance)))
        case "solve": return try .from(m.solve(a.numbers("rhs"), tolerance: tolerance))
        case "nullspace": return try .from(m.nullspace(tolerance: tolerance))
        case "leftnullspace": return try .from(m.transposed().nullspace(tolerance: tolerance))
        case "rowspace": return try .from(m.rowSpace(tolerance: tolerance))
        case "columnspace": return try .from(m.columnSpace(tolerance: tolerance))
        case "rows": return try .from(m.values.map { try Matrix([$0]) })
        case "columns": return try .from(m.transposed().values.map { try Matrix($0.map { [$0] }) })
        case "eigen": return try .from(m.eigendecomposition(tolerance: tolerance))
        case "eigenSymmetric":
            let iterations = a["maxIterations"] == nil ? nil : try a.integer("maxIterations", range: 1...100_000)
            return try .from(m.eigendecompositionSymmetric(tolerance: tolerance, maxIterations: iterations))
        case "svd": return try .from(m.singularValueDecomposition())
        case "pseudoinverse": return try .from(m.pseudoinverse(tolerance: tolerance))
        case "leastSquares": return try .from(m.leastSquares(a.numbers("rhs"), tolerance: tolerance))
        case "add": return try .from(m.adding(Matrix(a.matrix("other"))))
        case "subtract": return try .from(m.subtracting(Matrix(a.matrix("other"))))
        case "multiply": return try .from(m.multiplied(by: Matrix(a.matrix("other"))))
        case "scale": return try .from(m.scaled(by: a.number("scalar")))
        case "power":
            var n = try a.integer("exponent", range: -1000...1000)
            guard m.isSquare else { throw AutomationError.invalidArgument("Matrix powers require square matrices") }
            var base = n < 0 ? try m.inverse(tolerance: tolerance) : m
            var result = try Matrix.identity(m.rowCount); n = abs(n)
            while n > 0 { if n % 2 == 1 { result = try result.multiplied(by: base) }; n /= 2; if n > 0 { base = try base.multiplied(by: base) } }
            return try .from(result)
        case "trace": return .number(try m.trace())
        default: throw AutomationError.invalidArgument("Unknown matrix op: \(op)")
        }
    }
    func statisticsOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let op = try a.string("op", default: "summary")
        if ["summary", "summaryX", "summaryY"].contains(where: { a[$0] != nil }), !["ztest", "ttest", "twoSampleT", "twoSampleZ"].contains(op) {
            throw AutomationError.invalidArgument("Sufficient summaries are supported for one- and two-sample mean tests; paired tests require original paired data")
        }
        if ["ztest", "ttest"].contains(op), a["summaryX"] != nil || a["summaryY"] != nil {
            throw AutomationError.invalidArgument("A one-sample test uses summary, not summaryX/summaryY")
        }
        if ["twoSampleT", "twoSampleZ"].contains(op), a["summary"] != nil {
            throw AutomationError.invalidArgument("A two-sample test uses summaryX/summaryY")
        }
        let alternative = TestAlternative(rawValue: try a.string("alternative", default: "twoSided"))
        guard let alternative else { throw AutomationError.invalidArgument("alternative must be twoSided, less or greater") }
        let confidence = try a.number("confidence", default: 0.95)
        switch op {
        case "summary": return try .from(Statistics.summary(a.numbers("data")))
        case "quantile": return .number(try Statistics.quantile(a.numbers("data"), probability: a.number("probability")))
        case "correlation": return .number(try Statistics.correlation(a.numbers("x"), a.numbers("y")))
        case "covariance": return .number(try Statistics.covariance(a.numbers("x"), a.numbers("y"), sample: a["sample"]?.boolValue ?? true))
        case "spearman": return .number(try Statistics.spearmanCorrelation(a.numbers("x"), a.numbers("y")))
        case "histogram":
            if a["bins"] != nil {
                guard a["binWidth"] == nil, a["alignment"] == nil, a["scale"] == nil else { throw AutomationError.invalidArgument("Legacy bins count cannot be combined with binWidth, alignment or scale") }
                return try .from(StatisticalPlots.histogram(a.numbers("data"), binCount: a.integer("bins", range: 1...100000)))
            }
            guard let alignment = StatisticalBinAlignment(rawValue: try a.string("alignment", default: "center")),
                  let scale = HistogramScale(rawValue: try a.string("scale", default: "count")) else { throw AutomationError.invalidArgument("Invalid histogram alignment or scale") }
            return try .from(StatisticalPlots.histogram(a.numbers("data"), binWidth: a.number("binWidth", default: 1), alignment: alignment, scale: scale))
        case "dotplot":
            guard let alignment = StatisticalBinAlignment(rawValue: try a.string("alignment", default: "center")),
                  let position = DotPlotPosition(rawValue: try a.string("position", default: "exact")) else { throw AutomationError.invalidArgument("Invalid dot-plot alignment or position") }
            return try .from(StatisticalPlots.dotplot(a.numbers("data"), binWidth: a.number("binWidth", default: 1), alignment: alignment, position: position))
        case "boxplot": return try .from(StatisticalPlots.boxplot(a.numbers("data"), excludeOutliers: a["excludeOutliers"]?.boolValue ?? true, verticalOffset: a.number("verticalOffset", default: 1), boxHeight: a.number("boxHeight", default: 1)))
        case "ztest":
            let sample = try statisticalMeanInput(a, dataKey: "data", summaryKey: "summary", knownDeviationKey: "sigma")
            return try .from(Statistics.zTest(count: sample.count, mean: sample.mean, populationMean: a.number("null", default: 0), populationStandardDeviation: sample.deviation, alternative: alternative, confidence: confidence))
        case "ttest":
            let sample = try statisticalMeanInput(a, dataKey: "data", summaryKey: "summary")
            return try .from(Statistics.tTest(count: sample.count, mean: sample.mean, sampleStandardDeviation: sample.deviation, populationMean: a.number("null", default: 0), alternative: alternative, confidence: confidence))
        case "twoSampleT":
            let first = try statisticalMeanInput(a, dataKey: "x", summaryKey: "summaryX"), second = try statisticalMeanInput(a, dataKey: "y", summaryKey: "summaryY")
            return try .from(Statistics.twoSampleTTest(firstCount: first.count, firstMean: first.mean, firstSampleSD: first.deviation, secondCount: second.count, secondMean: second.mean, secondSampleSD: second.deviation, nullDifference: a.number("null", default: 0), equalVariances: a["equalVariances"]?.boolValue ?? false, alternative: alternative, confidence: confidence))
        case "pairedT": return try .from(Statistics.pairedTTest(a.numbers("x"), a.numbers("y"), nullDifference: a.number("null", default: 0), alternative: alternative, confidence: confidence))
        case "regressionT": return try .from(Statistics.regressionSlopeTest(x: a.numbers("x"), y: a.numbers("y"), nullSlope: a.number("null", default: 0), alternative: alternative, confidence: confidence))
        case "twoSampleZ":
            let first = try statisticalMeanInput(a, dataKey: "x", summaryKey: "summaryX", knownDeviationKey: "sigmaX"), second = try statisticalMeanInput(a, dataKey: "y", summaryKey: "summaryY", knownDeviationKey: "sigmaY")
            return try .from(Statistics.twoSampleZTest(firstCount: first.count, firstMean: first.mean, firstPopulationSD: first.deviation, secondCount: second.count, secondMean: second.mean, secondPopulationSD: second.deviation, nullDifference: a.number("null", default: 0), alternative: alternative, confidence: confidence))
        case "proportionZ": return try .from(Statistics.proportionZTest(successes: a.integer("successes", range: 0...1_000_000), trials: a.integer("trials", range: 1...1_000_000), nullProportion: a.number("null"), alternative: alternative, confidence: confidence))
        case "twoProportionZ": return try .from(Statistics.twoProportionScoreTest(firstSuccesses: a.integer("successesX", range: 0...1_000_000), firstTrials: a.integer("trialsX", range: 1...1_000_000), secondSuccesses: a.integer("successesY", range: 0...1_000_000), secondTrials: a.integer("trialsY", range: 1...1_000_000), nullDifference: a.number("null", default: 0), alternative: alternative, confidence: confidence))
        case "proportionInterval": return try .from(Statistics.proportionInterval(successes: a.integer("successes", range: 0...1_000_000), trials: a.integer("trials", range: 1...1_000_000), confidence: confidence))
        case "chiSquareIndependence": return try .from(Statistics.chiSquareIndependence(a.matrix()))
        case "chiSquareGoodnessOfFit":
            let data = try a.numbers("data"), expected = a["expected"] == nil ? Array(repeating: data.reduce(0, +) / Double(data.count), count: data.count) : try a.numbers("expected")
            return try .from(Statistics.chiSquareGoodnessOfFit(observed: data, expected: expected, estimatedParameters: a.integer("estimatedParameters", default: 0, range: 0...1000)))
        default: throw AutomationError.invalidArgument("Unknown statistics op: \(op)")
        }
    }
    func distribution(_ a: [String: JSONValue]) throws -> Distribution {
        switch try a.string("name") {
        case "normal", "normaldist": return .normal(mean: try a.number("mean", default: 0), standardDeviation: try a.number("sd", default: 1))
        case "t", "tdist": return .studentTLocationScale(degreesOfFreedom: try a.number("df"), location: try a.number("shift", default: 0), scale: try a.number("scale", default: 1))
        case "chiSquare", "chisqdist": return .chiSquared(degreesOfFreedom: try a.number("df"))
        case "uniform", "uniformdist": return .uniform(minimum: try a.number("minimum", default: 0), maximum: try a.number("maximum", default: 1))
        case "binomial", "binomialdist": return .binomial(trials: try a.integer("trials", range: 0...10_000_000), probability: try a.number("probability"))
        case "poisson", "poissondist": return .poisson(rate: try a.number("rate"))
        case "geometric", "geodist": return .geometric(probability: try a.number("probability"))
        case "exponential": return .exponential(rate: try a.number("rate"))
        case "gamma": return .gamma(shape: try a.number("shape"), scale: try a.number("scale"))
        case "beta": return .beta(alpha: try a.number("alpha"), beta: try a.number("beta"))
        case "f": return .f(numeratorDF: try a.number("df1"), denominatorDF: try a.number("df2"))
        case "discrete", "discretedist":
            let values = try a.numbers("values")
            return .discrete(values: values, weights: a["weights"] == nil ? Array(repeating: 1, count: values.count) : try a.numbers("weights"))
        default: throw AutomationError.invalidArgument("Unknown probability distribution")
        }
    }
    func distributionOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let distribution = try distribution(a)
        switch try a.string("op", default: "pdf") {
        case "pdf": return .number(try distribution.pdfRounded(a.number("x")))
        case "pmf": return .number(try distribution.pdf(a.number("x")))
        case "summary": return try .from(distribution.summary())
        case "cdf": return .number(try distribution.cdf(a.number("x")))
        case "quantile", "inversecdf": return .number(try distribution.quantile(a.number("p")))
        case "probability": return .number(try distribution.probability(from: a.number("lower"), through: a.number("upper")))
        case "sample":
            guard a["seed"] == nil || a["randomSeed"] == nil else { throw AutomationError.invalidArgument("Use randomSeed or legacy seed, not both") }
            let seed = try a["seed"].map(Self.simulationSeed) ?? engine(a).randomSeed
            return try .from(distribution.sample(count: a.integer("count", default: 100, range: 0...100_000), seed: seed))
        default: throw AutomationError.invalidArgument("Distribution op must be pdf, pmf, cdf, quantile, probability, summary or sample")
        }
    }
    func regressionOperation(_ a: [String: JSONValue]) throws -> JSONValue {
        let x = try a.numbers("x"), y = try a.numbers("y")
        switch try a.string("op", default: "linear") {
        case "linear": return try .from(Statistics.linearRegression(x: x, y: y))
        case "linearInference": return try .from(Statistics.linearRegressionAnalysis(x: x, y: y))
        case "polynomial": return try .from(Statistics.polynomialRegression(x: x, y: y, degree: a.integer("degree", default: 2, range: 0...30)))
        case "custom":
            let engine = try engine(a), expression = try engine.parse(a.string("expression"))
            guard let inputs = a["parameters"]?.arrayValue, !inputs.isEmpty, inputs.allSatisfy({ $0.stringValue != nil }) else { throw AutomationError.invalidArgument("parameters must name the model parameters") }
            let names = try inputs.map { try MathEngine.validatedIdentifier($0.stringValue!) }
            let initial = try a.numbers("initial")
            guard names.count == initial.count, Set(names).count == names.count, !names.contains("x") else { throw AutomationError.invalidArgument("Initial parameters must match unique parameter names; x is the independent coordinate") }
            return try .from(Statistics.nonlinearRegression(x: x, y: y, initialParameters: initial) { value, parameters in
                var bindings = Dictionary(uniqueKeysWithValues: zip(names, parameters)); bindings["x"] = value
                return try engine.evaluateReal(expression, variables: bindings)
            })
        default: throw AutomationError.invalidArgument("Unknown regression op")
        }
    }
}
