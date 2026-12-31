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

At this baseline commit, no actual run of these nine new cases has completed.
The suspected failure is not a verified result until the source-specific
focused CI produces its raw transcript. The original requests and expected
mathematical results will be retained when the cause is repaired.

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
