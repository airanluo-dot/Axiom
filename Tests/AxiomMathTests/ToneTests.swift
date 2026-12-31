import Foundation
import XCTest
@testable import AxiomMath

final class ToneTests: XCTestCase {
    private func tone(_ source: String, engine: MathEngine = MathEngine()) throws -> MathTone {
        let value = try engine.evaluate(source)
        return try XCTUnwrap(value.toneValue)
    }

    func testDefaultAndExplicitBoundsAreMathematicalDescriptors() throws {
        let low = try tone("tone(20)"), high = try tone("tone(20000)")
        XCTAssertEqual(low.frequency, 20); XCTAssertEqual(low.gain, 1); XCTAssertEqual(low.maximumGain, 10)
        XCTAssertEqual(high.frequency, 20_000); XCTAssertEqual(high.gainSource, try Rational(33, 1000))
        XCTAssertEqual(try tone("tone(66,10)").gain, 10)
        XCTAssertEqual(try tone("tone(1000,33/50)").gainSource, try Rational(33,50))
        XCTAssertEqual(try tone("tone(440,0)").gain, 0)
        XCTAssertFalse(try MathEngine().evaluate("tone(440)").isExact)
        XCTAssertNil(try MathEngine().evaluate("tone(440)").realValue)
        XCTAssertThrowsError(try MathEngine().evaluateReal("tone(440)"))
    }

    func testExactDomainIsDecidedBeforeRoundingEndpoints() throws {
        for expression in ["tone(20-10^-30)", "tone(20000+10^-30)",
                           "tone(440,-10^-30)", "tone(20,10+10^-30)",
                           "tone(1000,33/50+10^-30)"] {
            XCTAssertThrowsError(try MathEngine().evaluate(expression), expression) {
                XCTAssertEqual(($0 as? MathError)?.code, "domain_error")
            }
        }
        let low = try tone("tone(20+10^-30,1)")
        XCTAssertEqual(low.frequency, 20)
        XCTAssertGreaterThan(low.frequencySource, 20)
        XCTAssertNoThrow(try tone("tone(20000-10^-30,0)"))
    }

    func testNonzeroGainCannotSilentlyUnderflowAndInvalidTypesDoNotBecomeNumbers() throws {
        XCTAssertThrowsError(try tone("tone(440,10^-1000)")) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
        for source in ["tone(complex(440,1))", "tone(true)"] {
            XCTAssertThrowsError(try MathEngine().evaluate(source), source) {
                XCTAssertEqual(($0 as? MathError)?.code, "non_real_result")
            }
        }
        for frequency in [Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertThrowsError(try MathTone(frequency: frequency))
        }
        XCTAssertThrowsError(try MathTone(frequency: 440, gain: .infinity))
    }

    func testHugeLegalRatioRetainsTheExistingExactInputBudget() throws {
        let denominator = try BigInteger(10).power(5000)
        let frequency = try Rational(BigInteger(440) * denominator + .one, denominator)
        let value = try MathTone(frequency: .exact(frequency), gain: .exact(1))
        XCTAssertEqual(value.frequency, 440)
        XCTAssertEqual(value.frequencySource, frequency)
    }

    func testListsBroadcastWithoutLosingShapeOrUsingAnUnselectedBranch() throws {
        let engine = MathEngine()
        let values = try engine.evaluate("tone([[40],[400]],1/2)").requireList()
        XCTAssertEqual(values.count, 2)
        XCTAssertEqual(values[0].listValue?.first?.toneValue?.frequency, 40)
        XCTAssertEqual(values[1].listValue?.first?.toneValue?.frequency, 400)
        XCTAssertEqual(try engine.evaluate("tone([],1)"), .list([]))
        XCTAssertThrowsError(try engine.evaluate("tone([40,400],[1,1,1])")) {
            XCTAssertEqual(($0 as? MathError)?.code, "dimension_mismatch")
        }
        XCTAssertEqual(try tone("if(true,tone(400,1/4),tone(1/0))").gain, 0.25)
        XCTAssertEqual(try tone("if(false,tone(0),tone(400,1/4))").frequency, 400)
    }

    func testComponentPlannerUsesTheSameToneInputsAndUserOverride() throws {
        var engine = MathEngine()
        try engine.define(name: "beep", parameters: ["f"], expression: "tone(f,1/4)")
        let plan = try engine.componentPlan("beep([x,2*x])", independentVariables: ["x"])
        XCTAssertEqual(plan.components.count, 2)
        let session = try plan.makeSession()
        let first = try session.evaluate(path: plan.components[0].path, variables: ["x": 400])
        let second = try session.evaluate(path: plan.components[1].path, variables: ["x": 400])
        XCTAssertEqual(first.toneValue?.frequency, 400)
        XCTAssertEqual(second.toneValue?.frequency, 800)
        try engine.define(name: "tone", parameters: ["f"], expression: "f+1")
        XCTAssertEqual(try engine.evaluate("tone(400)"), .integer(401))
        XCTAssertEqual(try tone("builtin(tone,400,1/4)", engine: engine).gain, 0.25)
    }

    func testDescriptorDecodingRevalidatesSourcesAndRecomputesDerivedFields() throws {
        let original = try MathTone(frequency: 440, gain: 0.25)
        var encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        encoded["frequency"] = -100; encoded["gain"] = 500; encoded["maximumGain"] = 500
        let decoded = try JSONDecoder().decode(MathTone.self, from: JSONSerialization.data(withJSONObject: encoded))
        XCTAssertEqual(decoded, original)
        encoded["frequencySource"] = "19"
        XCTAssertThrowsError(try JSONDecoder().decode(MathTone.self, from: JSONSerialization.data(withJSONObject: encoded)))
        encoded["frequencySource"] = "440"; encoded["gainSource"] = "-1/1000000000000000000000000000000"
        XCTAssertThrowsError(try JSONDecoder().decode(MathTone.self, from: JSONSerialization.data(withJSONObject: encoded)))
    }

    func testTypedValueRoundTripContainsNoPlaybackPermission() throws {
        let value = try MathEngine().evaluate("[tone(440,1/4),tone(20000)]")
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: data), value)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("playing")); XCTAssertFalse(text.contains("unmuted"))
        XCTAssertThrowsError(try MathEngine().evaluate("tone(440)+1"))
        XCTAssertThrowsError(try MathEngine().evaluate("matrix([[tone(440)]])"))
    }
}
