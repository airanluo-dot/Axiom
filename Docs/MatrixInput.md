# Matrix shortcuts and row/column comprehensions

The [public matrices guide](https://help.desmos.com/hc/en-us/articles/49219289186317-Matrices)
describes zero-filled grid creation, dimension shortcuts and a separate
row/column comprehension syntax. These are the source and editing conventions
implemented here.

## Entry and editing

- `#24` creates two rows of four explicit zeros. Each dimension is one ASCII
  digit from 1 through 9. Use `matrix(12,4)` for larger dimensions. A TeX-escaped
  hash is also accepted. The normalizer records original UTF-8 source spans
  and limits total shortcut expansion to 100,000 cells.
- In the structured editor, use the matrix command (Command–Option–M) or
  the inline expansion button on a complete `matrix` or `#24` token. The first
  cell is selected. Tab can also expand a dimension shortcut and selects the
  next zero cell for replacement. Arrow keys retain normal caret positioning.
- The bare word `matrix` is an editor shortcut with explicit confirmation.
  It can still name a variable in mathematical source. In machine requests
  use `matrix()` for a two-by-two zero matrix. An unfinished grid containing
  a blank cell still reports an input error.
- A dimension shortcut uses the standard matrix constructor. Bracket
  selection uses standard matrix operations even when an ordinary function
  with a matching name is in scope. Direct function calls retain user
  dispatch. The editable document keeps its original spelling on load.

## Comprehensions

```text
a+b for a=[1…3];b=[1…4]
if(r=c,1,0) for r=[1…3];c=[1…3]
(10*x+y for x=[2,3];y=[4,5,6])[2,1;3,1]
```

The first expression has rows [2,3,4,5], [3,4,5,6] and [4,5,6,7]. The second
constructs the three-by-three identity. The third returns a two-by-two matrix
whose rows are [36,34] and [26,24]. Comma-separated binders retain their flat
Cartesian list behavior. The semicolon must separate exactly two bindings.
Each axis expression is evaluated once in the enclosing scope. A cell can
refer to the row and column names without rebinding globals used by a custom
function. Empty axes, duplicate normalized names, non-list axes, dimensions
above 1,024 or more than 100,000 combinations are rejected before visiting
the cells. Ordinary conditional laziness and domain failures remain in force.

The serialized expression uses `builtin(matrixFor,for(body,r,R,c,C))`.
The nested `for` node retains existing binder metadata for symbol discovery,
substitution and source round trips. The evaluator and component planner
both use the standard matrix constructor on row-major cells. A matrix is
one typed value even when an axis has exactly one entry. A plot still needs
a supported graphical output such as a scalar determinant.

## Evidence

The frozen helpers used for the [45-case negative baseline](Evidence/MatrixInput-Build61-Before.json.gz)
came with commit `e2b3112fe6181ff2296c256c200a914ddcd1ee17`, fingerprint
`4d31694119203cd88b317bdf07d5ffa5441779433339f458e9d6874ad6b3fedf`.
They reported Build 61 and passed 10/45 cases per protocol. The receipt
records their hashes and the separate verifier checkout at `986acd3` plus
the new fixture and script. All failed inputs remain in the
[fixed references](ValidationCases/MatrixInput.json).

[Isolated checks](Evidence/MatrixInput-Isolated.zip) used Swift 6.2 on Linux.
The direct engine matched all 45 expression values or error classifications.
Successful expressions also survived canonical source reevaluation. That
check does not exercise transport or the professional precision wrapper.
64 selected math XCTest methods and three portable editor methods passed.
The original extra checks caught an accidental call to a user-defined
`matrix` in `A[;]` and acceptance of a fractional dimension spelling.
Those failures and the earlier standalone harness errors are archived.

Run the integrated checks after repository dependency preparation.

```sh
swift test --filter 'MatrixInputTests|MatrixShortcutEditingTests|MatrixInputWorkspaceTests|TypedActionTests|ListSemanticsTests|LazyListControlTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_matrix_input_reference.py
```

On macOS, run the complete [identified native host](NativeTestHost.md)
suite, including the AppKit Tab/selection check. Verify actual typing,
IME, grid cell replacement, undo, VoiceOver and saved document handling
on a Mac. Matrix-valued quadrature needs separate error, shape and work
budgets. These input checks do not establish its correctness.
