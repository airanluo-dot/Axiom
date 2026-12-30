# Observed implementation limits

This supplements the complete requirements in `Coverage.json`; it is not an
exhaustive scope list or permission to omit unfinished first-Beta capabilities.

## Exact roots of reducible higher-degree polynomials

Observed on 2026-12-31 through the actual Build 42 Linux debug CLI while checking
the native bundle verifier's mathematical assertions:

```sh
.build/debug/axiom request '{"operation":"solve","arguments":{"expression":"(3*x+1)^3=0"}}'
```

The real response reported `status="finite"`, the numerical coordinate
`-0.3333333333333333`, `exactRoots=[]` and `isComplete=false`, with method
`rational polynomial isolation with original-domain validation`. It explicitly
said higher-degree roots are approximate unless an exact root is supplied.
The same input passed to `factor` produced an exact rational factorization.

Thus this is an honestly reported incomplete solve, **not** completion of exact
algebraic solving. Future work must connect verified rational factor/root
information to the higher-degree solver while preserving the original domain,
repeated roots, resource bounds and completeness semantics. Do not change its
flag to true merely because numerical sampling finds the expected coordinate.

The packaging smoke check uses `(3*x+1)^2=0`, which actually returns exact root
`-1/3` with `isComplete=true` and still invokes the native polynomial-power path.
This keeps deployment verification within an existing verified operation without
hiding the cubic limitation or changing the solver implementation.
