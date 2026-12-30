# Function identity in native formulas and interchange

## Observed defect

The Build 46 shared evaluator correctly evaluates
`[sqrt(4),builtin(sqrt,4)]` as the exact list `[5, 2]` when the document
defines `sqrt(t)=t+1`. The presentation parser and markup exporters previously
selected radical notation from the function name alone. Consequently a user
call could be displayed as a square root or exported as the standard MathML
root operation even though it calculates a different value.

The same unchanged Build 46 binary also returned `[5,5,5,2]` for
`[sqrt(4),\sqrt{4},√4,builtin(sqrt,4)]` under that definition. The literal
radicals should produce `2`, giving `[5,2,2,2]`; this second observation
demonstrates the input-normalization defect through the actual CLI.

The actual pre-fix CLI request, response, binary version and SHA256 are in
`Docs/Evidence/Build46-FunctionOverridePresentation-before.json`. That receipt
distinguishes the Build 46 implementation commit from its later documentation
checkpoint. Its evaluator result is actual execution; its presentation finding
is source inspection, not a claimed macOS visual acceptance.

## Dispatch contract

`MathEngine.customFunctionNames` is the existing authority for user and
installed native functions. It is separate from `functionNames`: adding an
override for `sqrt` does not change a set that already contains all builtins.
The parser, structural editor, clipboard, native typesetters and format adapters
now carry this identity metadata independently of the set of parseable names.

| Input or representation | Meaning with `sqrt(t)=t+1` |
| --- | --- |
| `sqrt(4)` or `\operatorname{sqrt}(4)` | The named user call, value `5`; display its function name. |
| `builtin(sqrt,4)` | The explicit standard call, value `2`; preserve the `builtin` identity in source and interchange. |
| `\sqrt{4}` or `√4` | Mathematical radical notation, value `2`; parsing qualifies it as `builtin(sqrt,4)` in this context. |
| Content MathML `<apply><ci>sqrt</ci>…</apply>` | A named function call resolved in the receiving document. |
| Content MathML `<apply><root/>…</apply>` or presentation `<msqrt>` | The standard root operation; it cannot invoke a same-named user function. |

The same distinction applies to indexed roots, matrix notation, absolute-value
bars and the standard functions represented by the existing MathML importer.
The implementation does not prohibit overrides or alter calculation dispatch.
When no override exists, existing ordinary TeX/Unicode AST behavior is retained.
The default markup purpose is `interchange`: explicit `builtin(...)` calls are
kept explicit in copied/exported LaTeX and Content MathML instead of silently
converting them into an ordinary named call. Standard root notation alone
cannot preserve the `nthroot` alias or an explicit binding in a document with
no current override, so interchange retains the full AST identity.

SwiftMath uses the separate `presentation` purpose. Explicit standard roots
and matrices display as mathematical notation, without a low-level `builtin`
label. PDF and the native fallback apply the same rule. For
`builtin(sqrt,sqrt(4))`, only the outer call is forced to standard radical
notation; the inner user call retains its name and the original document
context. Visual formatting does not remove an override from child expressions.

## Editing and document scope

`FormulaTree` records whether a displayed root or matrix came from an explicit
builtin call, and retains the original indexed-root function name. Editing an
argument or a matrix cell preserves that identity. Inserting a root or matrix
template into a document that overrides its function creates an explicit
standard operation. Ordinary user calls keep their named wrapper while their
arguments remain structurally editable.

Formula-editor refresh keys include the custom-function set. A context change
refreshes presentation without changing saved source or registering an undo
operation. Refresh is deferred during input-method composition or an unresolved
external-source conflict. Mathematical-note attachment caches include the same
metadata, even when the parsed AST and note text are unchanged.

Enabled function declarations participate in the workspace's call scope.
A disabled declaration reserves its own name while that declaration is
displayed, without shadowing another active expression. PDF, LaTeX and complete
MathML document export use the appropriate context for each source expression;
installed native modules also supply their actual custom-function identities.

The existing bounded MathML parser still performs XML structure, namespace and
entity checks. This change does not introduce an evaluator or a second formula
language inside the UI.

## Verification and remaining native checks

Portable regressions are in `BuiltinNotationContextTests`,
`FormulaFunctionContextTests` and `MathMarkupFunctionContextTests`. They compare
shared-parser ASTs and independently known values, including `[5,2]`, cube-root
`2`, standard matrix values, and named user functions with deliberately different
results. They cover forward-reserved function bodies, native module overrides,
copy/import in both formats, explicit builtin calls, nested piecewise calls,
and disabled declaration scope.

On macOS, `nativeFormulaTypesetterUsesFunctionIdentityWithAnUnchangedAST`
executes SwiftMath with the same AST and distinct identity metadata.
`testPDFUsesNamedCallForNativeOverrideRatherThanRadicalGeometry` checks actual
selectable PDF text and rejects source fallback as a successful typeset result.
Existing native composition, structure-navigation and document-undo tests remain
required. The coordinated Build 47 Linux run passed all 16 new portable XCTest
methods within 74 targeted and 717 full-suite XCTest; the full run also passed
49 Swift Testing cases. The new macOS PDF and SwiftMath tests still require
actual native execution. Physical keyboard, VoiceOver and visual acceptance
remain separate from these results; the atomic-editor accessibility selection
does not yet establish complete structured-selection behavior.
