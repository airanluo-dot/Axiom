# Axiom product goals and Beta 1 delivery

Original complete scope dated 2026-12-30, reaffirmed by the current user's
2026-12-31 delivery instruction. Repository
https://github.com/airanluo-dot/Axiom, existing `main` history. First delivery:
**Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`, GitHub prerelease.

The complete goals below belong to this single delivery. All 358 original
requirements need genuine final acceptance, including the native tests and
physical Mac checks. A useful development build or trial designation cannot
waive these prerequisites. No tag, installer release or publication is authorized
while the complete gate fails. See [release checks](ReleaseValidation.md).

## Product

An independent professional mathematics platform for students, teachers,
researchers and AI Agents. Cover the public mathematical capabilities of Desmos
Graphing, 3D, Scientific, Four-Function, Matrix, Geometry and Notebook; improve
native input, computation, file ownership, extensibility and automation. Use
public documentation for requirements, never proprietary code, assets or APIs.

## Non-negotiable platform

100% native macOS 27, Apple Silicon. Swift/SwiftUI/AppKit/Core Graphics/Metal/
Accelerate/Vision/Core ML as appropriate; compatible licensed C/C++ libraries
may be integrated through native interfaces. No Electron, Tauri, WebView,
WKWebView or cross-platform UI. Core functionality is offline and account-free.
Follow macOS HIG and system Liquid Glass, native multiwindow, Retina, keyboard,
trackpad, dark/light appearance, VoiceOver and audio graph exploration.

## Full mathematical scope

1. Scientific: arithmetic, exact fractions, radicals, powers, logarithms,
   trigonometry, complex numbers, real high precision, units/angles, functions,
   lists, sequences and recursion.
2. 2D: explicit/implicit/polar/parametric/piecewise relations, inequalities,
   domain restrictions, asymptotes, zeros, extrema, intersections, movable
   points, tracing, sliders, animation, dynamic geometry and styles.
3. 3D: curves, surfaces, parametric/implicit surfaces, spatial inequalities,
   vectors, tangent planes, sections, solids of revolution, coordinate systems
   and interactive camera.
4. Geometry: points, lines, circles, conics, polygons, constructions, constraints,
   transformations, measurement, angles, areas and dynamic proof assistance.
5. Algebra/calculus: equations and systems, factor/expand/simplify, exact and
   numerical solutions, limits, derivatives, integrals, series, differential
   equations. Preserve domains and reject extraneous solutions.
6. Linear algebra: matrix arithmetic/determinants/inverses/echelon forms,
   eigenvalues/eigenvectors and vector spaces.
7. Statistics: tables/lists/plots, regression and custom models, distributions,
   hypothesis tests, confidence intervals and random simulation.
8. Workspace: dependency graph, variable links, actions/timers, editable notes,
   text, formulas, images, tables and graphs, full undo/redo and expression
   management. Public function lists require individual coverage/acceptance.

## Input and learning

Native WYSIWYG math editor with ordinary text-like navigation of fractions,
radicals, subscripts, powers, matrices and cases. Keyboard shortcuts, LaTeX,
Unicode, natural language, images and handwriting recognition with correction.
Automatic equation classification and visible domain/solution/intersection/
extrema information. Learning/professional modes; Chinese/English terminology,
verified derivations, explanations, error locations and precision controls.
Optional compatible localhost AI services such as LM Studio may explain verified
results; model guesses must never replace the calculation engine.

## Files and extensions

Local, readable, editable, migratable, long-lived documents with a complete
versioned schema. Appropriate import/export for Markdown, LaTeX, MathML, JSON,
CSV, TSV, SVG, PDF and PNG; distinguish editable math from rendered results.
Finder, drag/drop, batch import, full text search, autosave and external-change
detection. Third-party apps and Agents can read/modify standard files. Native
extension interfaces for functions, algorithms, plotting, importers and tools.

## Agent parity

All operations available from UI and local CLI, structured API, MCP and
applicable macOS App Intents. Agents create/edit documents, calculate, solve,
plot, format formulas, change graph properties, manage files, import/export and
batch work with structured results. Publish schemas, API docs and AGENTS.md.
Every entry point shares the same real engine and document model.

## Versions, verification and delivery

SemVer numeric ordering. Beta numbers increment without reusing tags; Stable
follows the same version's Betas. A new target version starts at Beta 1.
Version metadata has one source; numeric platform version/build fields remain
legal. Build numbers increase; no automatic downgrade. Beta channel accepts
Beta/Stable, Stable defaults to Stable only. Notes compare Beta-to-Beta and
Stable-to-Stable. Release actual native installation artifacts, SHA256, source,
build instructions and accurate notes only after complete original-scope,
native and physical acceptance. Record known limitations and measured signature
and ticket status without treating them as permission to omit requirements.
Preserve every original requirement and its genuine source-specific evidence.
Never publish empty releases or present placeholders, simulated user data,
unperformed tests, signing or notarization as real results.

## Official requirement references

- https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions
- https://help.desmos.com/hc/en-us/articles/4404851938445-Matrix-Calculator
- https://help.desmos.com/hc/en-us/articles/45626526486413-Getting-Started-Desmos-Notebook
- https://developer.apple.com/design/human-interface-guidelines/
- https://semver.org/

