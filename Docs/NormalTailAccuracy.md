# Normal-tail probability and inverse-CDF continuation

This isolated branch starts from the remote main Build 58 checkpoint
`1d0745ae81c70933db1561661dfa92bdc8ed5745`. It does not change that checkpoint's
version, dependency lock, coverage, workflows or release state.

## Actual pre-change execution

The available root-worktree executables already report **Build 59**, not Build
58. Both real CLI and MCP were queried before this normal-tail implementation
changed. `Evidence/NormalTail-Build59-Before.json` retains 21 exact requests,
raw process output, every interface reply, reference values, executable and
resource hashes, checkout HEAD and source fingerprints. Inputs were stable
during those observations. The root checkout had its separately recorded
uncommitted Build 59 metadata/integration changes.

- Actual inspected source commit: `94c93720ca92d29098ac535e813375109b251133`.
- Source fingerprint: `0d602130d2553051e9965bd1de61a62c7683efa836a9271d7ed5c47a183c7d96`.
- `axiom` SHA256: `47e495459fb92d27ad40fe67b23f42aae2025be43b73dc8dfe435a8bb87906a6`.
- `axiom-mcp` SHA256: `7d06df80f47ed9974f07101db2ad6419d0d29cefee4b4ec86b58503315067adf`.
- Environment: shared Linux x86_64. No Darwin inference is made.

| Input | Actual CLI and MCP | Independent reference |
| --- | --- | --- |
| Normal CDF at `-10` | `7.619853024160593e-24` | Nonzero as required; the ordinary existing erfc path is retained |
| Normal quantile at `nextDown(1)` | `8.160707840858464` | `8.2095361516013868556307687786659849...` |
| Normal quantile at binary64 `1e-320` | `-38.26913499029723` | `-38.269125343032651018181006359642...` |
| Normal quantile at the least positive binary64 value | `-38.475365730408214` | `-38.467405617144346250784362168461...` |
| Normal CDF at `-38.48` | `0` | Real probability `3.04231505250480925257...e-324`, which rounds to `5e-324` |
| Right-sided z test at `z=38.48` | `pValue=0` | Correctly rounded probability `5e-324` |
| Two-sided z test at `z=38.49` | `pValue=0` | Correctly rounded probability `5e-324`, although the single tail alone rounds to zero |

Additional cases preserve both quantiles adjacent to probability `0.5`, other
subnormal probabilities, the already nonzero `z=±10` tests, and probabilities
which genuinely round to zero. These references use mpmath 1.3.0 at 400 decimal
digits, with the exact binary64 request values as inputs. `erfc`, `sqrt` and
`erfinv` are test-only references; no Python runtime enters the application.

The first collector reused an object-only MCP decoder for scalar distribution
results and incorrectly reported wrapper mismatches. Its full receipt is
preserved in `Evidence/NormalTail-Build59-BaselineDecoderFirstAttempt.json.gz`.
The baseline receipt rechecks the same unmodified raw replies with the required
`structuredContent.result` scalar wrapper and has `verificationIssues=[]`.
This correction does not turn any mathematical failure into a passing result.

## Implemented native boundary

The existing normal CDF and survival functions already call platform `erfc`,
and inference already uses a small symmetric tail rather than `1-cdf`.
Those ordinary paths should not be rewritten. The confirmed defects occur
when a rounded CDF is used as an inverse comparator, and when halving or doubling
an already rounded subnormal probability loses a representable result.

`Sources/CNativeMath/Normal.cpp` adds two narrow C ABI functions. The probability
function computes an outward MPFR interval for `erfc`, keeping the original
binary64 x, mean and deviation until final projection. Division by the positive
square-root interval is sign-aware; the decreasing erfc reverses its argument
endpoints. The probability's factor of one half, or its two-sided multiplier,
is applied before the final projection. Two nearest-even binary64 endpoint
projections must agree. The ordinary platform erfc path in `Distribution.cdf`
and `survival` stays unchanged for normal-sized results.

The quantile function calls **the existing FLINT/Arb
`arb_hypgeom_erfcinv`**, rather than implementing another inverse solver. For
`p > 1/2` it uses the exact small complement; otherwise it uses p directly, so
the tiny argument is never formed by subtracting it from one. The signed
standard quantile, scale and mean remain in one rigorous ball. Only after that
affine transformation is the ball converted outward to MPFR endpoints and
checked for a single binary64 projection. This also fixes finite affine
cancellation cases whose intermediate `sd*z` overflowed in the old code.

Both functions report their working precision and use a finite sequence of
128, 256, 512, 1024, 2048 and 4096 bits. Unresolved projection returns
`INDETERMINATE`; it does not manufacture a result or loop indefinitely. MPFR
flags are saved/restored; default precision, exponent limits and rounding mode
are not changed. The exact median retains the mean's signed zero. Correctly
rounded signed underflow/overflow from the quantile bridge remains explicit;
`Distribution.quantile` retains its existing rejection of nonfinite results.
The two-sided inference fallback is finite-only, preserving the prior
`statistic=±infinity` endpoint semantics.

`StatisticalValueBridge` also uses the existing `Rational.roundedBinary64` only
for an exact inverse-CDF probability. Its original decimal input
`0.9999999999999999` otherwise became 1 in the shared approximate conversion
before the new native code could see it. Exact source probabilities are checked
against `[0,1]` first. A strict interior exact probability which projects to 0
or 1 reports the current binary64 input-precision limitation; it is not called
an infinite mathematical endpoint. Other parameters, types and the shared
`requireReal` conversion are unchanged. Broader exact-input conversion and
domain issues remain outside this increment.

## Mature implementation and provenance

No new library or dependency build was added. The existing locked MPFR 4.2.2,
FLINT 3.6.0 and GMP 6.3.0 libraries provide the called functions. Their fixed
archives, checksums, sources and licenses remain in
`ThirdParty/native-math.lock.json` and the unified build receipt.

| Actual function | Fixed local source/declaration | Contract used |
| --- | --- | --- |
| `mpfr_erfc`, `mpfr_get_d` | `.native-math/include/mpfr.h` and the locked MPFR 4.2.2 source | Directed complementary error function and explicit nearest-even binary64 projection |
| `arb_hypgeom_erfcinv` | `.native-math/src/flint-3.6.0/src/arb_hypgeom.h` and `src/arb_hypgeom/erfinv.c` | Mature rigorous inverse complementary error function |
| `arb_get_interval_mpfr` | `.native-math/include/flint/arb.h` | Outward endpoints containing the complete Arb ball |

Official primary documentation:

- [GNU MPFR 4.2.2 manual](https://www.mpfr.org/mpfr-4.2.2/mpfr.html),
  transcendental, conversion and exception/flag functions.
- [FLINT error functions and inverse error functions](https://flintlib.org/doc/arb_hypgeom/erf.html).
- [FLINT outward ball-to-MPFR interval conversion](https://flintlib.org/doc/arb/arb_get_interval_arf.html).

The installed FLINT receipt's upstream scope is specifically **fmpq_poly and
fmpz_poly_factor**. Those previously passed modules are not Arb verification.
The relevant upstream file `src/arb_hypgeom/test/t-erfinv.c` exercises erfinv
and erfcinv; this isolated task did not run that upstream module suite. The main
thread may run it separately and preserve its actual logs.

## Actual dedicated ABI result

`script/test_normal_tail_native.py` compiles only the new product C++ source into
its own `artifacts/normal-tail-native` verification library. It reads and checks
the unified dependency receipt, source archive hashes and actual loaded symbol
paths, and never writes a build product into `.native-math`.

The Linux x86_64 dedicated ABI execution passed **37/37 probability cases,
23/23 quantiles, 25/25 boundary/environment checks and 60/60 concurrent calls**.
`verificationIssues=[]`. It retained exact binary64 reference bits including
signed zeros, subnormal probabilities, upper endpoint neighbors, affine
cancellation, actual overflow, invalid parameters and the MPFR environment.
All non-median successful cases used 128 bits; the exact median reports 0.

`Evidence/NormalTail-NativeResults.json.gz` records the complete invocation,
loaded symbol paths, flags, working precisions, result bits, source hashes and
dependency identity. The actual loaded versions were MPFR **4.2.2**, FLINT
**3.6.0**, GMP **6.3.0**. `mpfr_erfc`/`mpfr_get_d` resolve to the installed MPFR
image, and `arb_hypgeom_erfcinv`/`arb_get_interval_mpfr` resolve to the installed
FLINT image. The verified product C++ SHA256 is
`51763711b9c300da56d4e5af9c05d2cd889d58ed5f6d5e922d396a6a9e465c36`.

This run was at baseline commit `d884a9473dbe1fd9c379d43973c7892e30d7f566` plus
the recorded uncommitted native/checker files, source fingerprint
`61e991092fd971af89a7c704349ee8787d03d9bb1fbbc29392684e1ad4d932dc`.
The C++ source, header and ABI checker hashes still match that passed run.
The later Swift test additions and the exact-probability domain check were not
part of the native C ABI execution and remain uncompiled here.

The initial ABI compile failed before mathematical calls because the fixed
Arb header exposes its MPFR interop declarations only when `mpfr.h` was already
included. The include order was corrected.
`Evidence/NormalTail-NativeCompileBefore.json.gz` preserves that original error.
No failed mathematical assertion was removed or relaxed.

## Interface references and pending integration

`generate_normal_tail_reference.py` produces fixed mpmath 400-digit references
for exact binary64 request inputs. `NormalTailAccuracy.json` contains 50 actual
CLI/MCP cases and the separate direct native cases. The interface checks retain
the existing ordinary ±10 relative tolerance, while native/subnormal probabilities
and the new quantile projections require the independently rounded binary64
value. Signed zero is checked directly by the native and Swift tests; JSON
clients which parse `-0` as an integer do not establish its binary64 sign.

The full 50-case suite ran only against the **old Build 59 helpers**, before any
normal change was compiled into an application: CLI **21/50**, MCP **21/50**,
`verificationIssues=[]`. The inspected root checkout was then clean at
`4001b16c131cb2df9a13b9b50f40c26fa90b91b0`, fingerprint
`c259e49d13a0d8bbf1667d6a2d5afbb1056283ba5a57c60368d2cfc0859bfc1a`.
`Evidence/NormalTail-Build59-FixedReferenceBefore.json.gz` preserves those full
replies, including the original formula endpoint error and finite affine cases
which previously failed or lost cancellation. They are negative-baseline
results, not post-change passes.

Both the real interface baseline and dedicated ABI checker were run with
`GIT_TEST_ASSUME_DIFFERENT_OWNER=1`; metadata uses a per-command safe-directory
setting for the inspected repository and records the real SHA. No global Git
configuration was changed. Python syntax checks and `git diff --check` passed.
A read-only cross-review checked the MPFR bounds, Arb symmetry and affine map;
its identified infinite-statistic regression was corrected before handoff.

Six new numerical XCTest methods and two formula/structured bridge XCTest
methods are prepared. **No Swift build, post-change actual helper execution,
Darwin execution or native UI acceptance was run in this branch.** After main
integration and the coordinated build, run:

```sh
python3 script/test_normal_tail_native.py
swift test --filter 'NormalTailAccuracyTests|NormalTailBridgeTests|DistributionTailTests|SummaryInferenceTests|TwoProportionInferenceTests'
python3 script/test_normal_tail_reference.py
```

On the authorized Mac use the repository's native Swift test host and rerun the
same real C ABI and actual-helper checks on that source. Packaging and full
product acceptance remain separate requirements. This bounded increment informs
`DIST-001`, `DIST-010`, `DIST-011`, `INFER-001` and the relevant p-value requirements;
it marks none accepted and does not change the original 358-item scope.

## Coordinating integration verification

Actual Linux verification at source `68abc1225b387a9d13805b3c46ac63ed0c1fb338` passed **26 targeted XCTest methods**, **CLI 50/50 and MCP 50/50**, and the independent C ABI's **37 probability cases, 23 quantile cases, 25 boundary/environment checks and 60 concurrent calls**. Binary and library hashes, raw outputs and exact source association are retained in `Evidence/Build60-Normal-Results.json` and `Build60-Normal-Validation.zip`. This improves the unchanged fixed suite from the preserved Build59 result of21/50 per protocol.

The supplementary `script/test_native_flint_functions.py` actually compiled the locked upstream test drivers and ran `arb_hypgeom_erfinv`, which exercises `arb_hypgeom_erfcinv`, plus the exact squarefree/Sturm functions used by conic intersections. The selected test functions passed; this is not the complete Arb/FLINT test suite. Installed library hashes were unchanged, and the installed and upstream-build FLINT images matched. The original dependency build receipt still accurately names only its earlier polynomial-module checks.

The complete integrated Build60 sequence, Darwin compilation, moved app helpers and physical/native UI acceptance remain separate and pending at this module checkpoint.
