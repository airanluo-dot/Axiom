# Native equation results when learning steps are unavailable

The learning-mode math panel enables derivations by default. Previously this
changed every `solve` request into `explain.solve`, so an equation supported by
the shared solver could display only an unsupported-derivation error.

`NativeMathToolRequests.execute` now retains a successful derivation unchanged.
Only `MathError.unsupported` from an `explain.solve` request permits a second
request to the same shared dispatcher using `solve`. The original argument
dictionary, including the document snapshot, variable and interval, is retained.
The actual result and actual executed operation are returned to the panel.

The absence of a verified derivation is separate presentation metadata. Both
the ordinary result view and the JSON view show a visible notice with the
original unsupported reason. The solver's JSON is unchanged: no `steps`, proof,
completeness flag or transcript is manufactured. Existing domain exclusions,
approximate candidates and completeness notes remain available for review.

Domain and resource errors, cancellation and other error types propagate. An
unsupported error from another operation does not become a solve request. A
failure in the fallback solver also remains an error. Cancellation is checked
before execution, before fallback and before returning a result.

## Verification scope

`Tests/AxiomAppTests/NativeLearningSolveTests.swift` contains portable adapter
regressions using the actual shared engine for `sin(t)=a` in a document where
`a=0`, over `[2,4]`, and a supported quadratic derivation. These compare the
entire result to direct dispatcher output, check the numerical root near pi,
preserve incomplete-solution metadata and retain genuine derivation steps.
Injected typed faults separately check that domain/resource/cancellation errors
do not trigger fallback and that a failed fallback is never converted to a
successful result.

All six adapter regression methods passed in the coordinated Build 46 targeted
run and final 682 XCTest + 49 Swift Testing suite. Actual CLI/MCP checks separately
confirmed seven derivations and the typed unsupported-derivation error; the
transport does not silently introduce the UI fallback. See
`Evidence/Build46-ReferenceResults.json`. Native CI for the new panel is pending.
These adapter tests do not establish physical math-panel, keyboard or VoiceOver
acceptance.
