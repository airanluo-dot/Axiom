import XCTest
@testable import AxiomMath

final class ColorPointTests: XCTestCase {
    func testRGBChannelsAreTypedAndDoNotLoseFractionalInputs() throws {
        let engine = MathEngine()
        let value = try engine.evaluate("rgb(86,101,179)")
        let color = try XCTUnwrap(value.colorValue)
        XCTAssertEqual(color.hex, "#5665B3")
        XCTAssertEqual(color.components, [86, 101, 179])
        XCTAssertEqual(color.red, 86.0 / 255, accuracy: 1e-15)
        XCTAssertEqual(color.alpha, 1)
        XCTAssertFalse(color.wasInputClamped)
        XCTAssertFalse(color.wasGamutClipped)
        XCTAssertNil(value.realValue)
        XCTAssertFalse(value.isExact)
        XCTAssertEqual(try engine.evaluateReal("rgb(86,101,179).r"), 86, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluateReal("rgb(1/2,1,2).r"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluateReal("rgb(1,2,3).alpha"), 1)
        for source in ["rgb(1,2,3)+1", "sin(rgb(1,2,3))", "rgb(1,2,3).x", "rgb(1,2)", "rgb([1,2,3])"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
        XCTAssertThrowsError(try engine.highPrecision("rgb(1,2,3)", digits: 50))
    }

    func testHSVPrimariesHuePeriodicityAndClippingHaveExplicitMetadata() throws {
        let radians = MathEngine(), degrees = MathEngine(angleMode: .degrees)
        let expected = ["#FF0000", "#FFFF00", "#00FF00", "#00FFFF", "#0000FF", "#FF00FF"]
        for (index, hex) in expected.enumerated() {
            let source = "hsv(\(index * 60),1,1)"
            XCTAssertEqual(try radians.evaluate(source).colorValue?.hex, hex)
            XCTAssertEqual(try radians.evaluate(source), try degrees.evaluate(source))
        }
        let wrapped = try XCTUnwrap(radians.evaluate("hsv(-120,2,3)").colorValue)
        XCTAssertEqual(wrapped.hex, "#0000FF")
        XCTAssertEqual(wrapped.components, [-120, 2, 3])
        XCTAssertEqual(wrapped.effectiveComponents, [240, 1, 1])
        XCTAssertTrue(wrapped.wasHueWrapped)
        XCTAssertTrue(wrapped.wasInputClamped)
        XCTAssertFalse(wrapped.wasGamutClipped)
        let clipped = try MathColor(space: .rgb, components: [-5, 300, 127.5])
        XCTAssertEqual(clipped.hex, "#00FF80")
        XCTAssertEqual(clipped.effectiveComponents, [0, 255, 127.5])
        XCTAssertTrue(clipped.wasInputClamped)
        XCTAssertThrowsError(try MathColor(space: .hsv, components: [.infinity, 1, 1]))
        XCTAssertThrowsError(try MathColor(space: .rgb, components: [.nan, 0, 0]))
    }

    func testOklabMatchesIndependentForwardMatrixPrimaryFixtures() throws {
        // Fixtures use the published forward linear-sRGB -> Oklab matrices,
        // independently of the inverse matrices implemented by the renderer.
        // https://bottosson.github.io/posts/oklab/ (2021-01-25 matrix revision).
        let fixtures: [([Double], [Double])] = [
            ([0.6279553606145516, 0.2248630610659740, 0.1258462985307351], [1, 0, 0]),
            ([0.8664396115356695, -0.2338875741879082, 0.1794984798967299], [0, 1, 0]),
            ([0.4520137183853429, -0.0324569841687640, -0.3115281476783751], [0, 0, 1]),
            ([0.9679827203267873, -0.0713690803681681, 0.1985697546517951], [1, 1, 0])
        ]
        for (lab, expected) in fixtures {
            let actual = try MathColor(space: .oklab, components: lab)
            for (channel, reference) in zip(actual.extendedSRGB, expected) {
                XCTAssertEqual(channel, reference, accuracy: 2e-6)
            }
        }
        let lab = try MathColor(space: .oklab, components: [0.7, 0.12, -0.16])
        let hue = atan2(-0.16, 0.12) * 180 / Double.pi
        let polar = try MathColor(space: .oklch, components: [0.7, 0.2, hue])
        for (a, b) in zip(lab.extendedSRGB, polar.extendedSRGB) { XCTAssertEqual(a, b, accuracy: 2e-14) }
        let outside = try MathColor(space: .oklab, components: [0.7, 0.4, 0.4])
        XCTAssertTrue(outside.wasGamutClipped)
        XCTAssertFalse(outside.wasInputClamped)
        XCTAssertTrue(outside.extendedSRGB.contains { !(0...1).contains($0) })
        XCTAssertTrue([outside.red, outside.green, outside.blue].allSatisfy { (0...1).contains($0) })
    }

    func testOkhsvAgainstHighPrecisionCubicRootReferenceAndGamutBoundaries() throws {
        // Reference: Ottosson's public Okhsv definition. These values were
        // independently calculated at 70 decimal digits with mpmath: expand
        // each RGB channel at L=1 as a cubic in saturation, solve all cubics,
        // and select the first positive real root. Production uses bisection.
        // https://bottosson.github.io/posts/colorpicker/
        let fixtures: [([Double], [Double])] = [
            ([30, 0.75, 0.8], [0.7887373209939825907, 0.3046276404688589792, 0.2422132948931605356]),
            ([230, 0.52, 0.7], [0.3335763877310325103, 0.5680994447824280599, 0.6788424075345260884]),
            ([305, 0.91, 0.33], [0.2146622195809884656, 0.0529191648337753756, 0.3398444338622384596])
        ]
        for (input, expected) in fixtures {
            let color = try MathColor(space: .okhsv, components: input)
            for (channel, reference) in zip(color.extendedSRGB, expected) { XCTAssertEqual(channel, reference, accuracy: 3e-13) }
        }
        XCTAssertEqual(try MathColor(space: .okhsv, components: [125, 0, 1]).hex, "#FFFFFF")
        XCTAssertEqual(try MathColor(space: .okhsv, components: [125, 1, 0]).hex, "#000000")
        let gray = try MathColor(space: .okhsv, components: [125, 0, 0.5])
        XCTAssertEqual(gray.red, 0.4661807907795906813, accuracy: 2e-14)
        XCTAssertEqual(gray.red, gray.green)
        XCTAssertEqual(gray.green, gray.blue)
        for hue in stride(from: 0, to: 360, by: 15) {
            for saturation in [0.0, 0.5, 1.0] {
                for value in [0.0, 0.5, 1.0] {
                    let color = try MathColor(space: .okhsv, components: [Double(hue), saturation, value])
                    XCTAssertFalse(color.wasGamutClipped, "\(hue), \(saturation), \(value)")
                    if value == 1 { XCTAssertEqual(color.extendedSRGB.max()!, 1, accuracy: 2e-13) }
                    if saturation == 1 { XCTAssertEqual(color.extendedSRGB.min()!, 0, accuracy: 2e-13) }
                }
            }
        }
    }

    func testPointTupleListMatrixAndGroupingRemainDistinct() throws {
        let engine = MathEngine()
        let point = try XCTUnwrap(engine.evaluate("(1/3,2,3)").pointValue)
        XCTAssertTrue(point.isExact)
        XCTAssertEqual(point.coordinates, [.exact(try Rational(1, 3)), .integer(2), .integer(3)])
        XCTAssertEqual(try engine.evaluate("(1+2)"), .integer(3))
        XCTAssertEqual(try engine.evaluate("[1,2,3]").listValue?.count, 3)
        XCTAssertNil(try engine.evaluate("[[1,2],[3,4]]").matrixValue)
        XCTAssertEqual(try engine.evaluate("matrix([[1,2],[3,4]])").matrixValue?.rowCount, 2)
        XCTAssertEqual(try engine.evaluate("(1,2)+(3,4)"), try engine.evaluate("(4,6)"))
        XCTAssertEqual(try engine.evaluate("2*(1/3,4)/2"), try engine.evaluate("(1/3,4)"))
        XCTAssertEqual(try engine.evaluate("(1/3,2).x"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try engine.evaluate("(1,2)=(1,2)"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("(1,2)=(1,2,3)"), .boolean(false))
        for source in ["(1,2,3,4)", "(1,2)+(1,2,3)", "(1,2).z", "(1,2)*(3,4)", "(1,i)"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
        var mutable = engine
        XCTAssertThrowsError(try mutable.define(name: "point", parameters: ["x"], expression: "x+1"))
        let curve = try engine.parse("(cos(t),sin(t))")
        let atZero = try XCTUnwrap(engine.evaluate(curve, bindings: ["t": .integer(0)]).pointValue)
        XCTAssertEqual(try atZero.coordinates.map { try $0.requireReal() }, [1, 0])
        let surface = try engine.parse("(u*cos(v),u*sin(v),u^2)")
        XCTAssertEqual(surface.symbols, Set(["u", "v"]))
        XCTAssertEqual(try engine.parse(surface.description), surface)
    }

    func testColorsBroadcastOverComponentsAndExplicitPointLists() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("rgb((86,101,179))"), try engine.evaluate("rgb(86,101,179)"))
        XCTAssertEqual(try engine.evaluate("hsv((0,1,[0,1/2,1]))").requireList().map { $0.colorValue?.hex }, ["#000000", "#800000", "#FF0000"])
        XCTAssertEqual(try engine.evaluate("rgb([(255,0,0),(0,255,0),(0,0,255)])").requireList().map { $0.colorValue?.hex }, ["#FF0000", "#00FF00", "#0000FF"])
        XCTAssertEqual(try engine.evaluate("[(1,2),(3,4)].y"), .list([.integer(2), .integer(4)]))
        let channels = try engine.evaluate("rgb([10,20,30],0,0).r").requireList()
        XCTAssertEqual(try channels.map { try $0.requireReal() }, [10, 20, 30])
        XCTAssertThrowsError(try engine.evaluate("rgb([1,2],[3],4)"))
        XCTAssertThrowsError(try engine.evaluate("rgb((1,2))"))
        let expression = try engine.parse("rgb((x,y,z)).r")
        XCTAssertEqual(expression.symbols, Set(["x", "y", "z"]))
        XCTAssertEqual(try engine.parse(expression.description), expression)
    }

    func testColorAndPointCodecsValidateSourceAndRecomputeDerivedChannels() throws {
        let engine = MathEngine()
        for source in ["rgb(86,101,179)", "okhsv(230,.52,.7)", "(1/3,2)", "[rgb(1,2,3),(4,5)]"] {
            let value = try engine.evaluate(source)
            XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(value)), value)
            XCTAssertEqual(try engine.evaluate(value.description), value)
        }
        let forged = Data(##"{"space":"rgb","components":[255,0,0],"red":0,"green":1,"blue":0,"hex":"#00FF00"}"##.utf8)
        let decoded = try JSONDecoder().decode(MathColor.self, from: forged)
        XCTAssertEqual(decoded.hex, "#FF0000")
        XCTAssertEqual(decoded.red, 1)
        let invalid = Data(#"{"space":"rgb","components":[1,2]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(MathColor.self, from: invalid))
        let invalidPoint = Data(#"{"coordinates":[]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(MathPoint.self, from: invalidPoint))
        XCTAssertThrowsError(try MathPoint([.integer(1), .color(decoded)]))
    }
}
