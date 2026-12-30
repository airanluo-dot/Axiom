import XCTest
@testable import AxiomMath

final class MathEngineTests: XCTestCase {
    func testExactFractionsAndLargeIntegerCancellation() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("1/3+1/6").description, "1/2")
        XCTAssertEqual(try engine.evaluate("0.1+0.2").description, "3/10")
        XCTAssertEqual(try engine.evaluate("(10^80+7)-10^80").description, "7")
        XCTAssertEqual(try engine.evaluate("nCr(100,50)").description, "100891344545564193334812497256")
        XCTAssertEqual(try engine.evaluate("sqrt(81/100)").description, "9/10")
        XCTAssertThrowsError(try engine.evaluateReal("1e-400"))
        XCTAssertEqual(try engine.evaluateReal("sqrt(2e-400)"), sqrt(2) * 1e-200, accuracy: 1e-212)
        XCTAssertEqual(try engine.evaluateReal("ln(1e-400)"), -400 * log(10), accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluate("sign(-1e-400)").description, "-1")
    }

    func testSignedBigIntegerDivisionAndSquareRoots() throws {
        let division = try BigInteger(-17).quotientAndRemainder(dividingBy: BigInteger(5))
        XCTAssertEqual(division.quotient, BigInteger(-3)); XCTAssertEqual(division.remainder, BigInteger(-2))
        let n = try BigInteger("1234567890123456789012345678901234567890")
        let d = try BigInteger("9876543210987654321")
        let qr = try n.quotientAndRemainder(dividingBy: d)
        XCTAssertEqual(qr.quotient * d + qr.remainder, n)
        XCTAssertTrue(qr.remainder >= .zero && qr.remainder < d)
        let square = try BigInteger(10).power(100)
        let root = try square.squareRoot()
        XCTAssertEqual(root.root, try BigInteger(10).power(50)); XCTAssertTrue(root.remainder.isZero)
        XCTAssertThrowsError(try BigInteger(-1).squareRoot())
    }

    func testRationalDecodingValidatesDenominatorAndNormalizes() throws {
        let bad = Data(#"{"numerator":"1","denominator":"0"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Rational.self, from: bad))
        let rational = try JSONDecoder().decode(Rational.self, from: Data(#"{"numerator":"4","denominator":"-8"}"#.utf8))
        XCTAssertEqual(rational.description, "-1/2")
        XCTAssertEqual(try Rational(BigInteger(-1), BigInteger(8)).decimalString(places: 2), "-0.13")
    }

    func testExponentUnaryPrecedenceAndImplicitMultiplication() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("-2^2").description, "-4")
        XCTAssertEqual(try engine.evaluate("(-2)^2").description, "4")
        XCTAssertEqual(try engine.evaluate("2^3^2").description, "512")
        XCTAssertEqual(try engine.evaluateReal("2x+3(x-1)", variables: ["x": 2]), 7)
        XCTAssertEqual(try engine.evaluateReal("x(x+1)", variables: ["x": 2]), 6)
        XCTAssertEqual(try engine.evaluateReal("(x+1)(x-1)", variables: ["x": 3]), 8)
        XCTAssertEqual(try engine.evaluateReal("2|x-1|", variables: ["x": -2]), 6)
    }

    func testUnicodeAndLaTeXInputs() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate(#"\frac{1}{3}+\frac{1}{6}"#).description, "1/2")
        XCTAssertEqual(try engine.evaluate(#"\sqrt{\frac{9}{16}}"#).description, "3/4")
        XCTAssertEqual(try engine.evaluate("√9 + 2³").description, "11")
        XCTAssertEqual(try engine.evaluateReal(#"\sin^{2}(\pi/2)"#), 1, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal(#"\sin^{-1}(1)"#), .pi / 2, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal(#"\log_{2}(8)"#), 3, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluate(#"\begin{bmatrix}1&2\\3&4\end{bmatrix}"#).description, "matrix([[1, 2], [3, 4]])")
        XCTAssertEqual(try engine.evaluateReal(#"\begin{cases}x^2&x<0\\x&\text{otherwise}\end{cases}"#, variables: ["x": -3]), 9)
    }

    func testDiagnosticsUseOriginalUTF8SourceOffsets() throws {
        let source = "π + @"
        XCTAssertThrowsError(try MathEngine().parse(source)) { error in
            guard let mathError = error as? MathError, let span = mathError.sourceSpan else { return XCTFail("Expected source diagnostic") }
            XCTAssertEqual(span.start, 5); XCTAssertEqual(span.end, 6)
        }
        XCTAssertThrowsError(try MathEngine().parse("(x+1"))
        XCTAssertThrowsError(try MathEngine().parse("1+"))
    }

    func testUnicodeBindingsFunctionsAndCalculusUseOneIdentifierSpelling() throws {
        var engine = MathEngine()
        engine.constants["θ"] = .integer(2)
        XCTAssertEqual(try engine.evaluate("theta+θ").description, "4")
        XCTAssertEqual(try engine.evaluate("θ", bindings: ["theta": .integer(3)]).description, "3")
        engine.setVariable(name: "theta", value: .integer(4))
        XCTAssertEqual(try engine.evaluate("θ").description, "4")
        XCTAssertEqual(try engine.evaluateReal(#"\alpha+α"#, variables: ["α": 3]), 6)
        try engine.define(name: "φ", parameters: ["θ"], expression: "θ^2")
        XCTAssertEqual(try engine.evaluate("φ(3)").description, "9")
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("θ^3", variable: "θ"), variables: ["θ": 2]), 12)
        XCTAssertEqual(try engine.solve("θ^2-4=0", variable: "θ").roots, [-2, 2])
        XCTAssertEqual(try engine.highPrecision("θ", digits: 20, definitions: ["θ": "sqrt(2)"]).decimal, "1.41421356237309504880")
        XCTAssertEqual(MathEngine.canonicalIdentifier(#"a_{12}"#), "a_12")
        XCTAssertThrowsError(try engine.parse(#"a_{}"#))
        XCTAssertThrowsError(try engine.parse(#"a_{n+1}"#))
        XCTAssertThrowsError(try engine.define(name: "bad name", parameters: ["x"], expression: "x"))
        XCTAssertThrowsError(try engine.define(name: "f", parameters: ["θ", "theta"], expression: "theta"))
        engine.removeVariable(name: "θ")
        XCTAssertThrowsError(try engine.evaluate("theta"))
    }

    func testComplexPrincipalValuesAndDivision() throws {
        let engine = MathEngine()
        let root = try engine.evaluate("sqrt(-4)")
        XCTAssertEqual(root.complexValue?.real, 0)
        XCTAssertEqual(root.complexValue?.imaginary, 2)
        let quotient = try engine.evaluate("(1+i)/(1-i)").complexValue
        XCTAssertEqual(quotient?.real, 0); XCTAssertEqual(quotient?.imaginary, 1)
        XCTAssertEqual(try engine.evaluate("ln(-1)").complexValue?.imaginary, .pi)
        XCTAssertThrowsError(try engine.evaluateReal("sqrt(-1)"))
        XCTAssertThrowsError(try engine.evaluate("1/0"))
        XCTAssertThrowsError(try engine.evaluate("0^0"))
        let largeDivision = try ComplexNumber(real: 1e308, imaginary: -0.5e308).divided(by: ComplexNumber(real: 0.5, imaginary: 0.5))
        XCTAssertEqual(largeDivision.real, 0.5e308, accuracy: 1e294)
        XCTAssertEqual(largeDivision.imaginary, -1.5e308, accuracy: 1e294)
        let large = ComplexNumber(real: 1.7e308, imaginary: 1.7e308)
        XCTAssertEqual(try large.logarithm().real, log(1.7e308) + log(2) / 2, accuracy: 1e-12)
        XCTAssertTrue(large.squareRoot().isFinite)
        let subnormal = try ComplexNumber(real: Double.leastNonzeroMagnitude).divided(by: ComplexNumber(real: 1e-308, imaginary: 1e-308))
        XCTAssertGreaterThan(subnormal.real, 0)
        XCTAssertEqual(subnormal.real, Double.leastNonzeroMagnitude / 1e-308 / 2, accuracy: 1e-30)
    }

    func testDegreesAndRadianConversions() throws {
        let engine = MathEngine(angleMode: .degrees)
        XCTAssertEqual(try engine.evaluateReal("sin(30)"), 0.5, accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("asin(0.5)"), 30, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluateReal("radians(180)"), .pi, accuracy: 1e-14)
        XCTAssertThrowsError(try engine.evaluate("tan(90)"))
        let derivative = try engine.derivative("sin(x)")
        XCTAssertEqual(try engine.evaluateReal(derivative, variables: ["x": 0]), .pi / 180, accuracy: 1e-14)
    }

    func testListsSequencesAndStatisticalConventions() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("[1...5]").description, "[1, 2, 3, 4, 5]")
        XCTAssertEqual(try engine.evaluate("[1,2,3]*2").description, "[2, 4, 6]")
        XCTAssertEqual(try engine.evaluate("sum(k^2,k,1,10)").description, "385")
        XCTAssertEqual(try engine.evaluate("sequence(k^2,k,1,3)").description, "[1, 4, 9]")
        XCTAssertEqual(try engine.evaluate("mean([1,2,3,4])").description, "5/2")
        XCTAssertEqual(try engine.evaluateReal("stdevp([1,2,3])"), sqrt(2.0 / 3), accuracy: 1e-14)
        XCTAssertEqual(try engine.evaluateReal("stdev([1,2,3])"), 1, accuracy: 1e-14)
        XCTAssertThrowsError(try engine.evaluate("stdev([1])"))
        XCTAssertEqual(try engine.evaluate("[10,20,30][[true,false,true]]").description, "[10, 30]")
        XCTAssertThrowsError(try engine.evaluate("[1,2][0]"))
    }

    func testPiecewiseAndDomainRestrictionsAreLazy() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("{x=0:0,1/x}", variables: ["x": 0]).description, "0")
        XCTAssertEqual(try engine.evaluate("if(false,1/0,5)").description, "5")
        XCTAssertEqual(try engine.evaluateReal("x^2 {0<x<3}", variables: ["x": 2]), 4)
        XCTAssertThrowsError(try engine.evaluate("x^2 {0<x<3}", variables: ["x": -1]))
        XCTAssertEqual(try engine.evaluate("false and 1/0=2"), .boolean(false))
    }

    func testUserFunctionsRecursionAndTypedBindings() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["n"], expression: "{n<=1:1,n*f(n-1)}")
        XCTAssertEqual(try engine.evaluate("f(10)").description, "3628800")
        engine.constants["a"] = .exact(try Rational(BigInteger(1), BigInteger(3)))
        engine.constants["L"] = .list([.integer(1), .integer(2)])
        XCTAssertEqual(try engine.evaluate("a+a").description, "2/3")
        XCTAssertEqual(try engine.evaluate("L+1").description, "[2, 3]")
        engine.registerFunction(name: "doubleIt") { values in
            guard values.count == 1 else { throw MathError.domain("One input required") }
            return .real(try values[0].requireReal() * 2)
        }
        XCTAssertEqual(try engine.evaluateReal("doubleIt(7)"), 14)
        try engine.define(name: "loop", parameters: ["x"], expression: "loop(x)")
        XCTAssertThrowsError(try engine.evaluate("loop(1)"))
    }

    func testForwardReferencesAndMutualRecursionUseReservedSignatures() throws {
        var engine = MathEngine()
        try engine.defineAll([
            UserFunctionSource(name: "f", parameters: ["x"], expression: "k(x)+1"),
            UserFunctionSource(name: "k", parameters: ["x"], expression: "2*x")
        ])
        XCTAssertEqual(try engine.evaluate("f(3)").description, "7")
        XCTAssertEqual(try engine.evaluate("2(3+1)").description, "8")
        try engine.defineFunctions([
            UserFunctionSource(name: "f", parameters: ["n"], expression: "{n<=0:0,k(n-1)+1}"),
            UserFunctionSource(name: "k", parameters: ["n"], expression: "{n<=0:0,f(n-1)+1}")
        ])
        XCTAssertEqual(try engine.evaluate("f(8)").description, "8")
        XCTAssertEqual(try engine.highPrecision("f(8)", digits: 20).decimal, "8.00000000000000000000")
    }

    func testUserFunctionsHaveLexicalGlobalsWithoutCallerParameterLeakage() throws {
        var engine = MathEngine()
        engine.setVariable(name: "x", value: .integer(2))
        try engine.defineAll([
            UserFunctionSource(name: "f", parameters: ["x"], expression: "g(1)"),
            UserFunctionSource(name: "g", parameters: ["t"], expression: "x+t"),
            UserFunctionSource(name: "q", parameters: ["x"], expression: "integral(g(t)+x*t,t,0,1)")
        ])
        XCTAssertEqual(try engine.evaluate("f(10)").description, "3")
        XCTAssertEqual(try engine.evaluate("f(10)", bindings: ["x": .integer(7)]).description, "8")
        XCTAssertEqual(try engine.highPrecision("f(10)", digits: 20).decimal, "3.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("f(10)", digits: 20, bindings: ["x": "7"]).decimal, "8.00000000000000000000")
        XCTAssertEqual(try engine.highPrecision("f(10)", digits: 20, definitions: ["x": "sqrt(2)"]).decimal, "2.41421356237309504880")
        XCTAssertEqual(try engine.evaluate("with(f(10),x,7)").description, "8")
        XCTAssertEqual(try engine.evaluate("f(10)").description, "3")
        XCTAssertEqual(try engine.evaluateReal("q(10)"), 7.5, accuracy: 1e-10)
        XCTAssertEqual(try engine.evaluateReal("integral(g(x),x,0,1)"), 2.5, accuracy: 1e-10)
        XCTAssertEqual(try engine.evaluateReal("f'(10)"), 0)
        XCTAssertEqual(try engine.evaluateReal("g'(10)"), 1)
    }

    func testSymbolicSimplificationPreservesExcludedDomains() throws {
        let engine = MathEngine()
        let cancellation = try engine.simplify("x/x")
        XCTAssertThrowsError(try engine.evaluate(cancellation, variables: ["x": 0]))
        let product = try engine.simplify("0*(1/x)")
        XCTAssertThrowsError(try engine.evaluate(product, variables: ["x": 0]))
        let zerothPower = try engine.simplify("x^0")
        XCTAssertThrowsError(try engine.evaluate(zerothPower, variables: ["x": 0]))
        XCTAssertEqual(try engine.evaluateReal(engine.expand("(x+1)^3"), variables: ["x": 2]), 27)
        XCTAssertEqual(try engine.evaluateReal(engine.factor("x^2-2*x-35"), variables: ["x": 4]), -27)
        XCTAssertThrowsError(try engine.evaluate(engine.factor("1/(1/x)"), variables: ["x": 0]))
    }

    func testSymbolicDerivativesAgainstKnownValues() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("x^3+sin(x)"), variables: ["x": 0]), 1, accuracy: 1e-13)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("x^1"), variables: ["x": 0]), 1)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("ln(x)/x"), variables: ["x": 1]), 1, accuracy: 1e-13)
        XCTAssertEqual(try engine.evaluateReal(engine.derivative("exp(x^2)"), variables: ["x": 1]), 2 * exp(1), accuracy: 1e-12)
        XCTAssertThrowsError(try engine.evaluate(engine.derivative("abs(x)"), variables: ["x": 0]))
        XCTAssertThrowsError(try engine.evaluate(engine.derivative("{x<=0:x^2,x}"), variables: ["x": 0]))
    }

    func testAntiderivativeAndTaylor() throws {
        let engine = MathEngine()
        let integral = try engine.integrateSymbolically("x*x+2*x+1")
        let derivative = try engine.derivative(integral)
        XCTAssertEqual(try engine.evaluateReal(derivative, variables: ["x": 3]), 16, accuracy: 1e-12)
        let series = try engine.series("exp(x)", order: 5)
        XCTAssertEqual(try engine.evaluateReal(series, variables: ["x": 0.1]), 1.1051709166666667, accuracy: 1e-14)
        XCTAssertThrowsError(try engine.integrateSymbolically("sin(x^2)"))
    }

    func testEquationRootDomainValidationAndIdentity() throws {
        let engine = MathEngine()
        let rational = try engine.solve("(x^2-1)/(x-1)=0")
        XCTAssertEqual(rational.roots.count, 1); XCTAssertEqual(rational.roots[0], -1, accuracy: 1e-12)
        XCTAssertTrue(rational.excludedPoints.contains(1))
        let identity = try engine.solve("(x^2-1)/(x-1)=x+1")
        XCTAssertEqual(identity.status, .identity); XCTAssertTrue(identity.excludedPoints.contains(1))
        let nested = try engine.solve("1/(1/x)=x")
        XCTAssertEqual(nested.status, .identity); XCTAssertTrue(nested.excludedPoints.contains(0))
        let noReal = try engine.solve("x^2+1=0")
        XCTAssertEqual(noReal.status, .none); XCTAssertTrue(noReal.isComplete)
        let radical = try engine.solve("sqrt(x)=x-2", interval: 0...10)
        XCTAssertEqual(radical.roots.count, 1); XCTAssertEqual(radical.roots[0], 4, accuracy: 1e-7)
        XCTAssertTrue(try engine.solve("1/x=0", interval: -1...1).roots.isEmpty)
        let irrationalExclusions = try engine.solve("(x^2-2)^2/(x^2-2)=0", interval: -3...3)
        XCTAssertEqual(irrationalExclusions.status, .none)
        XCTAssertTrue(irrationalExclusions.roots.isEmpty)
        XCTAssertEqual(try engine.solve("(x-1e-12)/x=0", interval: -1...1).roots.first!, 1e-12, accuracy: 1e-24)
        XCTAssertEqual(try engine.solve("x^0=1").status, .identity)
        XCTAssertEqual(try engine.solve("(0/x)^0=1").status, .none)
        XCTAssertEqual(try engine.solve("sin(x)^2+cos(x)^2=1").status, .identity)
        XCTAssertEqual(try engine.solve("sin(x)=sin(x)+1e-300").status, .none)
        XCTAssertEqual(try engine.solve("{x<0:0,x}=0", interval: -1...1).status, .undetermined)
    }

    func testRepeatedRootsAndNearZeroNonRoot() throws {
        let engine = MathEngine()
        let repeated = try engine.solve("(x^2-2)^2=0", interval: -3...3)
        XCTAssertEqual(repeated.roots.count, 2)
        XCTAssertEqual(repeated.roots[0], -sqrt(2), accuracy: 1e-8)
        XCTAssertEqual(repeated.roots[1], sqrt(2), accuracy: 1e-8)
        XCTAssertTrue(try engine.solve("x^4+1e-30=0", interval: -1...1).roots.isEmpty)
        XCTAssertEqual(try engine.solve("x^2-1e-24=0", interval: -1...1).roots.count, 2)
        let conditioned = try engine.solve("x^2+1e16*x+1=0", interval: -2e16...1)
        XCTAssertEqual(conditioned.roots.count, 2)
        XCTAssertEqual(conditioned.roots.last!, -1e-16, accuracy: 1e-30)
        let tiny = try engine.solve("x^2-1e-400=0", interval: -1...1)
        XCTAssertEqual(tiny.roots.count, 2)
        XCTAssertEqual(tiny.roots[0], -1e-200, accuracy: 1e-212)
        XCTAssertEqual(tiny.roots[1], 1e-200, accuracy: 1e-212)
        XCTAssertThrowsError(try engine.solve("x^2-1e-1000=0", interval: -1...1))
    }

    func testDefiniteQuadratureAndSingularities() throws {
        let engine = MathEngine()
        let integral = try engine.integrateNumerically("sin(x)", lower: 0, upper: .pi)
        XCTAssertTrue(integral.converged); XCTAssertEqual(integral.value, 2, accuracy: 1e-9)
        XCTAssertEqual(try engine.integrateNumerically("x^2", lower: 1, upper: 0).value, -1.0 / 3, accuracy: 1e-12)
        XCTAssertThrowsError(try engine.integrateNumerically("1/x", lower: -1, upper: 1))
        // Every node of the original dyadic grid landed at an integrand zero.
        XCTAssertEqual(try engine.integrateNumerically("sin(128*pi*x)^2", lower: 0, upper: 1).value, 0.5, accuracy: 1e-9)
    }

    func testLimitsAndODEAgainstAnalyticSolutions() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.limit("sin(x)/x", approaching: 0).value, 1, accuracy: 1e-8)
        XCTAssertThrowsError(try engine.limit("sign(x)", approaching: 0))
        XCTAssertThrowsError(try engine.limit("1/x", approaching: 0))
        XCTAssertThrowsError(try engine.limit("sin(pi/x)", approaching: 0))
        XCTAssertEqual(try engine.limit("sqrt(x)", approaching: 0, side: .right).value, 0, accuracy: 1e-8)
        let trajectory = try engine.solveODE("y", initialX: 0, initialY: 1, endX: 1, steps: 100)
        XCTAssertEqual(trajectory.last!.y, exp(1), accuracy: 3e-10)
    }

    func testHighPrecisionComputesBeyondBinary64() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.highPrecision("pi", digits: 50).decimal, "3.14159265358979323846264338327950288419716939937511")
        XCTAssertEqual(try engine.highPrecision("sqrt(2)", digits: 50).decimal, "1.41421356237309504880168872420969807856967187537695")
        XCTAssertEqual(try engine.highPrecision("e", digits: 50).decimal, "2.71828182845904523536028747135266249775724709369996")
        XCTAssertEqual(try engine.highPrecision("ln(2)", digits: 50).decimal, "0.69314718055994530941723212145817656807550013436026")
        XCTAssertEqual(try engine.highPrecision("(10^40+1)-10^40", digits: 30).decimal, "1.000000000000000000000000000000")
        XCTAssertEqual(try engine.highPrecision("sin(pi/6)", digits: 40).decimal, "0.5000000000000000000000000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("tan(pi/2)", digits: 50))
        XCTAssertThrowsError(try engine.highPrecision("gamma(0.5)", digits: 50))
    }

    func testHighPrecisionResolvesDefinitionSourcesWithoutBinary64Rounding() throws {
        var engine = MathEngine()
        engine.constants["a"] = .real(sqrt(2))
        let result = try engine.highPrecision("a", digits: 50, definitions: ["a": "sqrt(2)"])
        XCTAssertEqual(result.decimal, "1.41421356237309504880168872420969807856967187537695")
        XCTAssertFalse(result.notes.contains { $0.contains("binary64") })
        try engine.define(name: "f", parameters: ["x"], expression: "a+x")
        let scoped = try engine.highPrecision("f(3)", digits: 20, definitions: ["x": "2", "a": "x^2"])
        XCTAssertEqual(scoped.decimal, "7.00000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("a", definitions: ["a": "b+1", "b": "a+1"]))
        XCTAssertEqual(try engine.highPrecision("1+1", digits: 20, definitions: ["unused": "("]).decimal, "2.00000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("unused", definitions: ["unused": "("])) { error in
            XCTAssertTrue(error.localizedDescription.contains("Definition unused"))
        }
    }

    func testHighPrecisionAdaptsToMagnitudeAndChecksAllRequestedPlaces() throws {
        let engine = MathEngine()
        // Independent reference: Python decimal.exp at 550 significant digits,
        // rounded to 30 fractional places. The complete integer part matters.
        let reference = "197007111401704699388887935224332312531693798532384578995280299138506385078244119347497807656302688993096381798752022693598298173054461289923262783660152825232320535169584566756192271567602788071422466826314006855168508653497941660316045367817938092905299728580132869945856470286534375900456564355589156220422320260518826112288638358372248724725214506150418881937494100871264232248436315760560377439930623959705844189509050047074217568.226757808330810207066881891197"
        let result = try engine.highPrecision("exp(1000)", digits: 30)
        XCTAssertEqual(result.decimal, reference)
        XCTAssertGreaterThan(result.workingDigits, 460)
        XCTAssertEqual(try engine.highPrecision("exp(-1000)*exp(1000)", digits: 30).decimal, "1.000000000000000000000000000000")
        XCTAssertEqual(try engine.highPrecision("(1e-400+1e-401)*1e400", digits: 30).decimal, "1.100000000000000000000000000000")
    }

    func testASTRoundTripKeepsPiecewiseAndExactValues() throws {
        let engine = MathEngine(), expression = try engine.parse("{x<0:-x,x/3}")
        let copy = try JSONDecoder().decode(MathExpression.self, from: JSONEncoder().encode(expression))
        XCTAssertEqual(copy, expression)
        XCTAssertEqual(try engine.evaluate(copy, bindings: ["x": .integer(1)]).description, "1/3")
    }
}
