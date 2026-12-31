# Normal-tail probability and inverse-CDF continuation

This isolated branch starts from published main Build 58 commit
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

## Narrow implementation scope

The existing normal CDF and survival functions already call platform `erfc`,
and inference already uses a small symmetric tail rather than `1-cdf`.
Those ordinary paths should not be rewritten. The confirmed defects occur
when a rounded CDF is used as an inverse comparator, and when halving or doubling
an already rounded subnormal probability loses a representable result.

The planned increment reuses the existing MPFR dependency for explicitly bounded
normal probability comparisons and final projection. It preserves scale factors
until the final binary64 rounding, uses per-call precision, and leaves the
process-global precision and exponent range alone. Endpoint errors, parameter
validation, original statistical semantics, signed zero and actual underflow
remain explicit. No new library, dependency build, shared cache change, or Swift
compilation was performed for this baseline.
