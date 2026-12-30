# Offline natural-language input

Natural-language input produces an ordinary request for the same mathematical
engine used by formulas, plots, CLI, MCP and App Intents. It retains document
definitions, variables, functions, angle units, seed, explicit precision and
bounds. It never substitutes a model's guessed answer for a calculation.

The native math panel offers both calculation and **natural-language request
preview**. `natural.interpret` returns the operation and complete arguments;
`natural` executes that request. Preview evaluates scalar parameters such as a
symbolic integral bound, but does not perform the requested integral, equation
solve or other main operation. The mathematical source remains editable.

| Instruction | Resulting operation |
| --- | --- |
| `计算1/3+1/6` | Exact evaluation |
| `differentiate t^3 with respect to t` | Symbolic derivative in t |
| `对 t^3 关于 t 求导` | The same derivative |
| `integrate x^2 from 0 to a with respect to x` | Integration with a bound resolved from the document |
| `积分 x^2 从 0 到 2 关于 x` | The same bounded integration path |
| `limit of 1/x as x approaches 0 from right` | One-sided classified limit |
| `求 1/x 在 x 趋于 0 时的右极限` | The same limit |
| `solve t^2-9=0 for t in [0, 4]` | Original-domain equation solving in the specified interval |
| `mean of L` / `求 L 的平均值` | Mean of the actual document list |
| `sample variance of L` | Sample variance |
| `population variance of L` | Population variance |
| `determinant of matrix([[1,2],[3,4]])` | Shared typed matrix operation |
| `convert a from cm to m` | Dimension-checked unit conversion |
| `factor x^2-1` / `因式分解 x^2-1` | Exact polynomial factorization |
| `plot y=x^2` / `绘制 y=x^2` | Shared two-dimensional plot |
| `plot3d x^2+y^2` / `绘制三维 x^2+y^2` | Shared three-dimensional plot |
| `analyze 1/x` / `分析函数 1/x` | Shared function information |

The parser also recognizes the documented calculate/compute/evaluate,
simplify/expand/integrate/solve, median, standard-deviation, inverse, transpose,
rank and nullspace forms. `please` or `请` may precede an instruction.
Explicit variable phrases override the request's variable field. Otherwise
the existing request variable is retained, defaulting to x in operations whose
ordinary API defaults to x. It does not silently infer an ambiguous variable.

Explicit integral bounds use the improper-integration operation, including
finite endpoints, so unresolved singularities or tails remain visible.
Infinity uses explicit endpoint tokens, never nonfinite JSON numbers. Numeric
endpoint and conversion parameters use the same finite binary64 values as the
target numerical operation. Decimal precision for a scalar `calculate` request
uses the actual high-precision engine.

Unsupported wording, unspecified sample-versus-population conventions, invalid
variables and undefined scalar parameters produce a diagnostic. The parser
does not claim unrestricted language understanding. A separately configured
local model may help explain or prepare an expression, which still goes through
the same editable, verifiable mathematical path. Input is bounded to 20000
characters; ordinary operation budgets and cancellation apply to calculations.
