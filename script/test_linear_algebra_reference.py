#!/usr/bin/env python3
"""Check independent matrix boundary fixtures through the real CLI and MCP.

References are closed-form values in the fixture, and Decimal100 independently
checks AV-VLambda, V^T V and A^T(Ax-b). No QR or eigensolver is reimplemented.
"""
import argparse
from decimal import Decimal, localcontext
import hashlib
import json
import math
from pathlib import Path
import platform
import subprocess
import sys

from release_gate import source_fingerprint
from test_precision_reference import git_metadata

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "Docs/ValidationCases/LinearAlgebraScaling.json"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError("Expected a finite numeric scalar")
    represented = float(value)
    if not math.isfinite(represented):
        raise ValueError("Received a non-finite numeric scalar")
    return Decimal.from_float(represented)


def scalar_equal(actual, expected, comparison):
    a, e = number(actual), expected if isinstance(expected, Decimal) else number(expected)
    # Only the binary64 spacing is read with math.ulp. All subtraction,
    # scaling and relative comparisons use Decimal, including subnormals.
    spacing = number(math.ulp(float(expected))) * comparison["maximumULPs"]
    bound = max(number(comparison["relativeTolerance"]) * abs(e),
                number(comparison["absoluteTolerance"]), spacing)
    return abs(a - e) <= bound


def reference_values(case, expected_key, decimal_key, rational_key):
    if decimal_key in case:
        values = [Decimal(value) for value in case[decimal_key]]
    elif rational_key in case:
        values = [Decimal(numerator) / Decimal(denominator)
                  for numerator, denominator in (value.split("/") for value in case[rational_key])]
    else:
        values = [number(value) for value in case[expected_key]]
    if len(values) != len(case[expected_key]) or not all(value.is_finite() for value in values):
        raise ValueError("Invalid independent scalar reference")
    return values


def check(case, output, error, fixture):
    issues, diagnostics = [], {}
    if "expectedError" in case:
        if error is None or error.get("code") != case["expectedError"]:
            issues.append("Expected error code " + case["expectedError"])
        elif case.get("expectedMessageContains", "").lower() not in error.get("message", "").lower():
            issues.append("Error message does not identify the required failure")
        return not issues, issues, diagnostics
    if error is not None:
        return False, ["Unexpected error: " + json.dumps(error)], diagnostics

    try:
        comparison = fixture["comparison"]
        matrix = [[number(value) for value in row] for row in case["request"]["arguments"]["values"]]
        rows, columns = len(matrix), len(matrix[0])
        if "expectedEigenvalues" in case:
            eigenvalues = output["eigenvalues"]
            if len(eigenvalues) != rows:
                raise ValueError("Incorrect eigenvalue count")
            expected = reference_values(case, "expectedEigenvalues", "referenceEigenvalueDecimal", "referenceEigenvalueRational")
            if any(not scalar_equal(a, e, comparison) for a, e in zip(eigenvalues, expected)):
                issues.append("Eigenvalues disagree with the independent reference")
            eigenvalues = [number(value) for value in eigenvalues]
            if eigenvalues != sorted(eigenvalues):
                issues.append("Eigenvalues are not in ascending order")
            if case.get("requireNonzeroEigenvalues") and any(value == 0 for value in eigenvalues):
                issues.append("A required nonzero eigenvalue was lost")
            if case.get("requireExactZeroEigenvalues") and any(value != 0 for value in eigenvalues):
                issues.append("The zero matrix must retain exact zero eigenvalues")
            vectors = [[number(value) for value in row] for row in output["eigenvectors"]["values"]]
            if len(vectors) != rows or any(len(row) != rows for row in vectors):
                raise ValueError("Incorrect eigenvector dimensions")
            orthogonality = max(abs(sum(vectors[k][i] * vectors[k][j] for k in range(rows))
                                    - Decimal(int(i == j))) for i in range(rows) for j in range(rows))
            if orthogonality > number(fixture["eigenvectorChecks"]["maximumOrthogonalityError"]):
                issues.append("V^T V does not satisfy the independent orthogonality bound")
            scale = max(abs(value) for row in matrix for value in row)
            scaled = [[value / scale for value in row] for row in matrix] if scale else matrix
            norm = max(sum(abs(value) for value in row) for row in scaled)
            residual, relative_residual = Decimal(0), Decimal(0)
            for j in range(rows):
                eigenvalue = eigenvalues[j] / scale if scale else eigenvalues[j]
                column_error = max(abs(sum(scaled[i][k] * vectors[k][j] for k in range(rows))
                                       - eigenvalue * vectors[i][j]) for i in range(rows))
                vector_norm = max(abs(vectors[i][j]) for i in range(rows))
                denominator = (norm + abs(eigenvalue)) * vector_norm
                residual = max(residual, column_error)
                relative_residual = max(relative_residual, column_error / denominator if denominator else column_error)
            if residual > number(fixture["eigenvectorChecks"]["maximumNormalizedResidual"]):
                issues.append("AV-VLambda exceeds the independently recomputed scaled residual bound")
            reported_relative = number(output["maximumRelativeResidual"])
            reported_absolute = number(output["maximumResidual"])
            if reported_relative < 0 or reported_absolute < 0:
                issues.append("Residual metadata must be nonnegative")
            metadata_roundoff = number(64 * math.ulp(1.0)) * rows
            if abs(reported_relative - relative_residual) > metadata_roundoff:
                issues.append("Reported relative residual disagrees with the independent residual")
            reported_scaled = reported_absolute / scale if scale else reported_absolute
            if abs(reported_scaled - residual) > metadata_roundoff:
                issues.append("Reported absolute residual disagrees with the independent scaled residual")
            diagonal = all(matrix[i][j] == 0 for i in range(rows) for j in range(rows) if i != j)
            if diagonal:
                if "diagonal" not in output.get("method", "").lower() or output.get("iterations") != 0:
                    issues.append("The exact diagonal path must identify its method and report zero iterations")
            elif "maxIterations" in case["request"]["arguments"]:
                if "Jacobi" not in output.get("method", "") or output.get("iterations") != case["expectedIterations"]:
                    issues.append("The explicit iteration budget must select Jacobi and report the actual rotation count")
            elif platform.system() == "Darwin":
                if "DSYEV" not in output.get("method", "") or output.get("iterations") is not None:
                    issues.append("The default native symmetric operation must report DSYEV without a fabricated iteration count")
            diagnostics.update(orthogonalityError=str(orthogonality), normalizedResidual=str(residual),
                               relativeResidual=str(relative_residual))
        else:
            if not isinstance(output, list) or len(output) != columns:
                raise ValueError("Incorrect least-squares result dimensions")
            expected = reference_values(case, "expectedSolution", "referenceSolutionDecimal", "referenceSolutionRational")
            if any(not scalar_equal(a, e, comparison) for a, e in zip(output, expected)):
                issues.append("Least-squares coefficients disagree with the independent reference")
            solution = [number(value) for value in output]
            rhs = [number(value) for value in case["request"]["arguments"]["rhs"]]
            residual = [sum(matrix[i][j] * solution[j] for j in range(columns)) - rhs[i] for i in range(rows)]
            # Normal-equation stationarity is a verification identity only;
            # neither the implementation nor the reference solution uses it
            # as a floating-point solution algorithm.
            gradients = [sum(matrix[i][j] * residual[i] for i in range(rows)) for j in range(columns)]
            matrix_norm = max(sum(abs(value) for value in row) for row in matrix)
            model_scale = matrix_norm * max(map(abs, solution)) + max(map(abs, rhs))
            stationarity = Decimal(0)
            for j in range(columns):
                denominator = sum(abs(matrix[i][j]) for i in range(rows)) * model_scale
                value = abs(gradients[j]) / denominator if denominator else abs(gradients[j])
                stationarity = max(stationarity, value)
            if stationarity > number(comparison["relativeTolerance"]):
                issues.append("A^T(Ax-b) exceeds the independent scaled stationarity bound")
            diagnostics.update(stationarityResidual=str(stationarity))
    except (KeyError, TypeError, ValueError, ArithmeticError) as exception:
        issues.append("Invalid numerical output: " + str(exception))
    return not issues, issues, diagnostics


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-build", action="store_true", help="Use existing binaries; do not invoke Swift")
    parser.add_argument("--binary-dir", type=Path, help="Existing directory containing axiom and axiom-mcp")
    parser.add_argument("--output", type=Path, default=ROOT / "artifacts/linear-algebra/ScalingReferenceResults.json")
    args = parser.parse_args()
    fingerprint, fixture_hash = source_fingerprint(), digest(FIXTURE)
    if not args.skip_build and args.binary_dir is None:
        for product in ("axiom", "axiom-mcp"):
            subprocess.run(["swift", "build", "--jobs", "2", "--product", product], cwd=ROOT, check=True)
        default_binary = Path(subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=ROOT, text=True).strip())
    else:
        default_binary = ROOT / ".build/debug"
    binary = (args.binary_dir or default_binary).resolve()
    if not all((binary / product).is_file() for product in ("axiom", "axiom-mcp")):
        raise RuntimeError("Build both products first, or specify --binary-dir for existing binaries")
    binary_hashes = {product: digest(binary / product) for product in ("axiom", "axiom-mcp")}
    fixture = json.loads(FIXTURE.read_text())
    if fixture["schemaVersion"] != 1:
        raise RuntimeError("Unexpected matrix reference schema")
    cases = fixture["cases"]
    if not cases or len({case["id"] for case in cases}) != len(cases):
        raise RuntimeError("Missing or duplicate matrix reference cases")
    cli = subprocess.run([str(binary / "axiom"), "serve"], cwd=ROOT,
                         input="".join(json.dumps(case["request"]) + "\n" for case in cases),
                         text=True, capture_output=True, timeout=60, check=True)
    cli_replies = [json.loads(line) for line in cli.stdout.splitlines()]
    if len(cli_replies) != len(cases) or cli.stderr.strip():
        raise RuntimeError("Incomplete or noisy CLI matrix transcript")
    messages = [
        {"jsonrpc": "2.0", "id": "initialize", "method": "initialize",
         "params": {"protocolVersion": "2025-11-25", "capabilities": {},
                    "clientInfo": {"name": "axiom-linear-algebra-reference", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"}]
    messages += [{"jsonrpc": "2.0", "id": case["id"], "method": "tools/call",
                  "params": {"name": case["request"]["operation"], "arguments": case["request"]["arguments"]}}
                 for case in cases]
    mcp = subprocess.run([str(binary / "axiom-mcp")], cwd=ROOT,
                         input="".join(json.dumps(message) + "\n" for message in messages),
                         text=True, capture_output=True, timeout=60, check=True)
    replies = [json.loads(line) for line in mcp.stdout.splitlines()]
    by_id = {reply["id"]: reply for reply in replies}
    if len(replies) != len(cases) + 1 or len(by_id) != len(replies) or mcp.stderr.strip():
        raise RuntimeError("Incomplete or noisy MCP matrix transcript")
    if by_id["initialize"]["result"]["protocolVersion"] != "2025-11-25":
        raise RuntimeError("Unexpected MCP protocol version")
    results = []
    with localcontext() as context:
        context.prec = 100
        for case, cli_reply in zip(cases, cli_replies):
            cli_output = cli_reply.get("result") if cli_reply.get("ok") else None
            cli_error = None if cli_reply.get("ok") else cli_reply.get("error", {})
            cli_passed, cli_issues, cli_diagnostics = check(case, cli_output, cli_error, fixture)
            tool = by_id[case["id"]].get("result", {})
            structured = tool.get("structuredContent", {})
            mcp_error = structured.get("error", {}) if tool.get("isError", True) else None
            mcp_output = None if mcp_error is not None else structured.get("result") if set(structured) == {"result"} else structured
            mcp_passed, mcp_issues, mcp_diagnostics = check(case, mcp_output, mcp_error, fixture)
            text_blocks = [item["text"] for item in tool.get("content", []) if item.get("type") == "text"]
            text_matches = len(text_blocks) == 1 and json.loads(text_blocks[0]) == (mcp_error if mcp_error is not None else mcp_output)
            if not text_matches:
                mcp_issues.append("MCP text does not match its unwrapped structured result")
            results.append({"id": case["id"], "request": case["request"],
                            "cliPassed": cli_passed, "mcpPassed": mcp_passed and text_matches,
                            "cliIssues": cli_issues, "mcpIssues": mcp_issues,
                            "cliDiagnostics": cli_diagnostics, "mcpDiagnostics": mcp_diagnostics,
                            "cli": cli_reply, "mcpStructured": structured})
    failed = [result["id"] for result in results if not result["cliPassed"] or not result["mcpPassed"]]
    if source_fingerprint() != fingerprint or digest(FIXTURE) != fixture_hash:
        raise RuntimeError("Source or fixture changed during matrix verification; rerun against a stable checkout")
    if any(digest(binary / product) != value for product, value in binary_hashes.items()):
        raise RuntimeError("A binary changed during matrix verification")
    receipt = {"sourceCommit": git_metadata("rev-parse", "HEAD").strip(), "sourceFingerprint": fingerprint,
               "worktreeChanges": git_metadata("status", "--porcelain").splitlines(),
               "version": json.loads(subprocess.check_output([str(binary / "axiom"), "--version"], text=True)),
               "system": platform.system(), "architecture": platform.machine(),
               "binaryDirectory": str(binary), "binarySHA256": binary_hashes, "fixture": str(FIXTURE.relative_to(ROOT)),
               "fixtureSHA256": fixture_hash, "reference": "Independent closed forms and Decimal100 residual/orthogonality identities",
               "caseCount": len(cases), "cliPassed": sum(result["cliPassed"] for result in results),
               "mcpPassed": sum(result["mcpPassed"] for result in results), "failedCases": failed, "results": results}
    output = args.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, indent=2) + "\n")
    if failed:
        print("Linear-algebra reference failures: " + ", ".join(failed), file=sys.stderr)
        return 1
    print(f"{len(cases)} independent matrix cases passed through CLI and MCP; Decimal100 residuals and protocol shapes agree.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
