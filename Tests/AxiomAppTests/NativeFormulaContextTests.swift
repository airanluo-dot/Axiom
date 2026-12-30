#if os(macOS)
import AppKit
import Testing
import AxiomMath
@testable import AxiomApp

@Test @MainActor func nativeFormulaTypesetterUsesFunctionIdentityWithAnUnchangedAST() throws {
    let expression = try MathEngine().parse("sqrt(4)")
    let radical = try NativeFormulaTypesetter.image(expression, fontSize: 28, textColor: .black)
    let namedCall = try NativeFormulaTypesetter.image(expression, fontSize: 28, textColor: .black, customFunctions: ["sqrt"])
    // The same AST has a different display when its call resolves to a user
    // function. The named call includes the actual identifier and parentheses.
    #expect(namedCall.size.width > radical.size.width)
    #expect(namedCall.tiffRepresentation != radical.tiffRepresentation)
    #expect(namedCall.accessibilityDescription == radical.accessibilityDescription)
    let explicit = try MathEngine().parse("builtin(sqrt,4)")
    let standard = try NativeFormulaTypesetter.image(explicit, fontSize: 28, textColor: .black, customFunctions: ["sqrt"])
    #expect(standard.size == radical.size)
    #expect(standard.accessibilityDescription?.contains("builtin") == true)
}
#endif
