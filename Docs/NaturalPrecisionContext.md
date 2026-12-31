# Natural-language precision and document context

This checkpoint follows the existing main history through cloud source
c66511c0c6957e033a28cb459f63a80633290e7e. It changes no product source at the
initial baseline. Native UI behavior and all original acceptance requirements
remain pending.

## Baseline under investigation

The native math panel passes the user's requested decimal places with a
natural-language request in professional mode. The interpreter must preserve
the document's actual definitions when the resulting operation is an integral
or equation solve, and must not pretend that an unsupported numerical operation
has acquired arbitrary decimal precision.

The first two fixed inputs in
[the fixture](ValidationCases/NaturalPrecisionContext.json) preserve the
suspected failure unchanged:

- Document definition `a=2`, request `integrate a*x from 0 to 1`,
  `digits=50`: the exact integral is 1.
- Same document, request `solve x=a for x in [0, 4]`, `digits=50`:
  the unique exact solution is 2.

The seven controls use the same natural requests without an explicit precision
override, the direct shared operations, a genuine 50-place scalar calculation
of 2/3, and both inspectable request previews. Preview must preserve the original
document and the supplied precision; silently removing that setting is not a
passing fix. The complete existing three NaturalContext and six NaturalGrammar
XCTest methods are retained.

The fixed checker uses both actual CLI and MCP processes and saves their
complete raw requests, responses, versions, executable/resource hashes and
source fingerprint in
`artifacts/natural-precision/ReferenceResults.json`. The scalar decimal
reference is independently calculated using Python Decimal from the exact
rational 2/3. Its ordinary integral and equation references follow the stated
elementary identities. Python is only a development verifier.

## Actual failed baseline

The focused Ubuntu run [52933648185](https://github.com/airanluo-dot/Axiom/actions/runs/52933648185)
built actual Build 65 CLI/MCP helpers from source
`78cabcc314c221a90afd0bb8d80406158918e462`. Its product source is unchanged from
`c66511c0c6957e033a28cb459f63a80633290e7e`; the baseline commit adds only this
dedicated fixture, checker, documentation and focused workflow.

Both prerequisite dependency checks and both helper builds succeeded. The
existing three NaturalContext and six NaturalGrammar XCTest methods all
passed. The new fixed reference checks passed **7/9 through CLI and 7/9
through MCP**, with no provenance verification issues. Exactly the original
two precision-enabled cases failed:

- The integral returned `status=undefinedIntegrand`, `converged=false` and
  reported `Undefined variable: a` in both independent components.
- The equation returned `status=undetermined`, `isComplete=false` and no roots.

The same two operations without the precision override, their direct-operation
controls, the true 50-place scalar calculation and both previews passed.
The result is a real product failure, not a native UI test result.

The complete [original responses](Evidence/NaturalPrecision-Before/ReferenceResults.json),
[decoded job log](Evidence/NaturalPrecision-Before/Job.log) and
[source/artifact identity](Evidence/NaturalPrecision-Before/SourceIdentity.json)
are retained before a product repair. Source fingerprint:
`f06ad31d14dbba3d356ea56f0106a7ab4a6a62dea03ae9d7e962a22626d627ef`.
Artifact `18316931402` is 40,280 bytes with GitHub-reported SHA-256
`26217ad5857ba6b471b9f8e6b9151f947c8ea7b318b58773b5ad9a889c877483`.
The artifact ZIP is identified here, not represented as independently downloaded.
The original nine requests and expected mathematical results remain fixed
for the repair. All 358 original requirements and native acceptance remain pending.

## Commands

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'NaturalContextTests|NaturalGrammarTests|NaturalPrecisionContextTests' --xunit-output artifacts/natural-precision/NaturalTests.xml
python3 script/test_natural_precision_reference.py
```

The focused branch workflow is restricted to this branch on Ubuntu and uses
the existing dependency locks/cache and pinned actions. It does not run the
Mac workflow, change public coverage/versions, or publish a release.

## Integration on the computation branch

Both original failures were reproduced on fc76c4f, with 7/9 successful reads
in each adapter. The integral reported an undefined document symbol. The
equation solver fell back to an incomplete search. A shared helper was
deferring scalar definitions solely because a digits preference was present.
That decision now belongs to the high-precision scalar evaluator. Other
operations and the parser's bound resolver use normal workspace definitions.
Previews preserve the supplied precision, definitions and operands. Invalid
precision is rejected before execution, including previews.

[All nine original checks](Evidence/Cloud-NaturalContext65.json) passed
through both helpers in Linux. Additional tests cover both languages, variable
overrides, precision limits, function calls and an unrelated definition that
would overflow if eagerly converted to binary64. The macOS precision explanation
has passed syntax parsing only.


## Independent post-commit verification

The computation-branch fix from
`bea175ace144468caf79644541923420165edfca` is integrated unchanged into the
focused branch. Its original nine-case fixture and checker are byte-identical
to the failed baseline. This independent checkpoint does not add a second
implementation or replace the cloud UI explanation, tests or tool schemas.
The focused gate requires all 14 actual XCTest methods: the original 3 + 6 and
the cloud fix's 5 regressions. It also verifies the stored cloud archive's
hash, all listed artifact bytes, the unchanged before/after inputs and the
actual saved 185 XCTest + 2 Swift Testing XML cases. Those archive checks are
historical evidence readback, distinct from the focused execution.

The post-commit focused run
[52935391649](https://github.com/airanluo-dot/Axiom/actions/runs/52935391649)
completed successfully on source
`ecc0a4c984815a09ba599d9271582ea5a94cbbac`. Both locked-dependency checks and
both actual helper builds passed. The strict XML gate counted **14 passed
XCTest methods**, and the unchanged fixed cases passed **9/9 through CLI and
9/9 through MCP**. There were no verification issues or worktree changes.
The actual source fingerprint is
`7cca58a997376a7d9dedb8d2967f689f47d005e8172e815a6f41dbd085f0706f`.

The two original failures now produce:

- Integral: value 1, `converged=true`, estimated error approximately
  `5.551115123125782e-18`, with the original `isProven=false` and numerical
  caveats retained. This does not claim 50-place quadrature accuracy.
- Equation: exact root `2`, `status=finite`, `isComplete=true` for the requested
  interval, with original-domain validation and the distinction between exact
  roots and binary64 display coordinates retained.

The genuine 50-place scalar control still agrees with independently rounded
Decimal 2/3. Both previews preserve the document and requested digits unchanged.
The native professional-mode caption and machine-readable tool descriptions
explain that the decimal-place preference applies to scalar decimal evaluation;
other operations keep their own exact or numerical methods.

The complete [new responses](Evidence/NaturalPrecision-After/ReferenceResults.json),
[decoded job log](Evidence/NaturalPrecision-After/Job.log),
[source/artifact identity](Evidence/NaturalPrecision-After/SourceIdentity.json) and
[historical archive readback](Evidence/NaturalPrecision-After/CloudEvidenceReadback.json)
are retained separately from the original failed baseline. GitHub artifact
`18316573659` is 39,559 bytes with reported SHA-256
`069f9b6b499230bc078b932554b5e8d9fc223b6b63c43da7fbba533d871a0f1c`.
No macOS UI run is claimed for this precision change; physical interaction and
all 358 original requirements remain pending final acceptance.
