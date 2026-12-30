import XCTest
@testable import AxiomMath

final class ListSemanticsTests: XCTestCase {
    func testFrequencyExpansionValidatesCountsAndPreservesValues() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("repeat([1,5],[3,2])").description, "[1, 1, 1, 5, 5]")
        XCTAssertEqual(try engine.evaluate("repeat([1/3,5],[2,0])").description, "[1/3, 1/3]")
        XCTAssertEqual(try engine.evaluate("repeat([],[])").description, "[]")
        XCTAssertEqual(try engine.evaluate("repeat(7,3)").description, "[7, 7, 7]")
        XCTAssertThrowsError(try engine.evaluate("repeat([1,5],[2])"))
        XCTAssertThrowsError(try engine.evaluate("repeat([1],[-1])"))
        XCTAssertThrowsError(try engine.evaluate("repeat([1],[1/2])"))
        XCTAssertThrowsError(try engine.evaluate("repeat([1,2],[60000,60000])"))
    }

    func testSteppedEllipsesAreExactAndExplicitNestedListsStayNested() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("[1,3...11]").description, "[1, 3, 5, 7, 9, 11]")
        XCTAssertEqual(try engine.evaluate("[5,3…-1]").description, "[5, 3, 1, -1]")
        XCTAssertEqual(try engine.evaluate("[0,0.1...0.3]").description, "[0, 1/10, 1/5, 3/10]")
        XCTAssertEqual(try engine.evaluate("[1,3,5...10]").description, "[1, 3, 5, 7, 9]")
        XCTAssertEqual(try engine.evaluate("[10^400,10^400+2...10^400+6]-10^400").description, "[0, 2, 4, 6]")
        XCTAssertEqual(try engine.evaluate("[range(1,3)]").description, "[[1, 2, 3]]")
        XCTAssertEqual(try engine.evaluate("[[1...3],[4...5]]").description, "[[1, 2, 3], [4, 5]]")
        XCTAssertThrowsError(try engine.evaluate("[1,1...3]"))
        XCTAssertThrowsError(try engine.evaluate("[1,3,6...11]"))
        XCTAssertThrowsError(try engine.evaluate("[1...100001]"))
    }

    func testOpenTailListSlicesUseOneBasedIndices() throws {
        var engine = MathEngine()
        engine.setVariable(name: "L", value: try engine.evaluate("[10,20,30,40,50]"))
        XCTAssertEqual(try engine.evaluate("L[3…]").description, "[30, 40, 50]")
        XCTAssertEqual(try engine.evaluate("L[1+2...]").description, "[30, 40, 50]")
        XCTAssertEqual(try engine.evaluate("L[8...]").description, "[]")
        XCTAssertEqual(try engine.evaluate("slice(L,2,4)").description, "[20, 30, 40]")
        XCTAssertEqual(try engine.evaluate("L[2...4]").description, "[20, 30, 40]")
        XCTAssertThrowsError(try engine.evaluate("L[0... ]"))
        XCTAssertThrowsError(try engine.evaluate("slice(L,2,6)"))
    }

    func testComprehensionsUseCartesianProductsAndLexicalBindings() throws {
        var engine = MathEngine()
        engine.setVariable(name: "k", value: .integer(99))
        XCTAssertEqual(try engine.evaluate("2*k for k=[1,2,3]").description, "[2, 4, 6]")
        XCTAssertEqual(try engine.evaluate("1+2*k for k=[1,2,3]").description, "[3, 5, 7]")
        XCTAssertEqual(try engine.evaluate("[a,b] for a=[1,2],b=[10,20]").description, "[[1, 10], [1, 20], [2, 10], [2, 20]]")
        XCTAssertEqual(try engine.evaluate("for(k^2,k,[1,2,3])").description, "[1, 4, 9]")
        XCTAssertEqual(try engine.evaluate("k for k=[]").description, "[]")
        XCTAssertEqual(try engine.evaluate("k").description, "99")
        XCTAssertEqual(try engine.parse("a+b+c for a=L,b=M").symbols, Set(["c", "L", "M"]))
        XCTAssertThrowsError(try engine.evaluate("k for k=[1,2],k=[3,4]"))
        XCTAssertThrowsError(try engine.evaluate("k for k=3"))
        XCTAssertThrowsError(try engine.evaluate("a+b for a=[1...1000],b=[1...1000]"))
        let substituted = engine.substitute(try engine.parse("k+a for k=L"), bindings: ["k": .number(100), "a": .number(2), "L": .list([.number(1), .number(3)])])
        XCTAssertEqual(try engine.evaluate(substituted).description, "[3, 5]")
    }

    func testInfixWithUsesTheSameGlobalOverrideSemanticsAsFunctionalWith() throws {
        var engine = MathEngine()
        engine.setVariable(name: "x", value: .integer(9))
        try engine.define(name: "f", parameters: ["t"], expression: "x+t")
        XCTAssertEqual(try engine.evaluate("f(1) with x=3").description, "4")
        XCTAssertEqual(try engine.evaluate("x+y with x=2,y=5").description, "7")
        XCTAssertEqual(try engine.evaluate("with(f(1),x,4)").description, "5")
        XCTAssertEqual(try engine.evaluate("f(1)").description, "10")
        XCTAssertEqual(try engine.parse("x+y with x=a,y=b").symbols, Set(["a", "b"]))
    }

    func testMultiArgumentScalarFunctionsBroadcastWithShapeChecks() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("round([1.005,2.675],2)").description, "[101/100, 67/25]")
        XCTAssertEqual(try engine.evaluate("mod([10,-10],[3,3])").description, "[1, 2]")
        XCTAssertEqual(try engine.evaluate("nCr(5,[0,1,2,3])").description, "[1, 5, 10, 10]")
        XCTAssertEqual(try engine.evaluate("round([[1.005,2.675],[0.125,0.375]],2)").description, "[[101/100, 67/25], [13/100, 19/50]]")
        let roots = try engine.evaluate("nthroot([8,27],3)").requireList()
        XCTAssertEqual(try roots[0].requireReal(), 2, accuracy: 1e-12)
        XCTAssertEqual(try roots[1].requireReal(), 3, accuracy: 1e-12)
        XCTAssertEqual(try engine.evaluate("round([],2)").description, "[]")
        XCTAssertThrowsError(try engine.evaluate("mod([1,2],[2,3,4])"))
        XCTAssertThrowsError(try engine.evaluate("round([],2,3)"))
    }

    func testNativeBroadcastMetadataPreservesDataListArguments() throws {
        var engine = MathEngine()
        engine.registerFunction(name: "offsetByData", broadcast: .arguments([0])) { values in
            guard values.count == 2 else { throw MathError.domain("Two arguments required") }
            let total = try values[1].requireList().reduce(0.0) { try $0 + $1.requireReal() }
            return .real(try values[0].requireReal() + total)
        }
        let result = try engine.evaluate("offsetByData([1,2],[10,20])").requireList()
        XCTAssertEqual(try result.map { try $0.requireReal() }, [31, 32])
        engine.registerFunction(name: "pairProduct", broadcast: .all) { values in
            guard values.count == 2 else { throw MathError.domain("Two arguments required") }
            return .real(try values[0].requireReal() * values[1].requireReal())
        }
        XCTAssertEqual(try engine.evaluate("pairProduct([2,3],4)").requireList().map { try $0.requireReal() }, [8, 12])
    }

    func testGroupedSubscriptsDoNotTurnCompositeSlotsIntoDifferentExpressions() throws {
        var engine = MathEngine()
        engine.setVariable(name: "alpha_12", value: .integer(7))
        XCTAssertEqual(try engine.evaluate("{α}_{12}").description, "7")
        XCTAssertEqual(try engine.parse("{x}_{n}").symbols, Set(["x_n"]))
        for source in ["{x+1}_{n}", "{x}_{n+1}", "{x}_{}"] {
            XCTAssertThrowsError(try engine.parse(source)) { error in
                XCTAssertNotNil((error as? MathError)?.sourceSpan, source)
            }
        }
    }
}
