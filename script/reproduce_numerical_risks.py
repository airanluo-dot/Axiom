#!/usr/bin/env python3
"""Record real interface results for two independently identified numerical risks.

This is a source-specific reproduction, not a full test suite or native result.
Expected values never enter product requests.
"""
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import subprocess
import sys

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

BASE = "96335ec31ce591e10ecea9202fe3fff6de7fe828"
OUTPUT = ROOT / "artifacts/numerical-risk-reproduction/Results.json"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def typed_real(output):
    value = output["value"]
    if "real" in value:
        return float(value["real"]["_0"])
    value = value["exact"]["_0"]
    return float(Q(int(value["numerator"]), int(value["denominator"])))


def matrix_product(a, b):
    return [[sum(Q(x) * Q(y) for x, y in zip(row, column))
             for column in zip(*b)] for row in a]


def check(identifier, output):
    t, h = math.ldexp(1.0, -1022), math.ldexp(1.0, 1023)
    a = [[t, h], [t, 0]]
    if identifier in ("large-radian-real", "large-radian-exact"):
        actual = typed_real(output)
        expected = math.sin(3537118876014220)
        require(math.isfinite(actual) and actual != 0, "A known nonzero large-radian sine was lost")
        require(abs(Q(actual) - Q(expected)) <= 2 * Q(math.ulp(expected)),
                "The large-radian sine differs from the independent host libm reference")
        return {"actual": actual, "reference": expected,
                "referenceMethod": "Python math.sin at the exact binary64 integer; cross-checked against the separate exact-input product path"}
    if identifier == "inverse-extreme-units":
        actual = output["values"]
        expected = [[0, math.ldexp(1.0, 1022)],
                    [math.ldexp(1.0, -1023), -math.ldexp(1.0, -1023)]]
        require(actual == expected, "Representable inverse coordinates differ from exact powers of two")
        identity = [[Q(1), Q(0)], [Q(0), Q(1)]]
        require(matrix_product(a, actual) == identity and matrix_product(actual, a) == identity,
                "Inverse fails original exact-bit matrix products")
        return {"actual": actual, "reference": expected, "referenceMethod": "Exact binary64 powers and Fraction products in both orders"}
    require(identifier == "solve-extreme-units", "Unknown reproduction case")
    expected = [math.ldexp(1.0, 1022), -math.ldexp(1.0, -1023)]
    require(output["kind"] == "unique" and output["rank"] == 2, "Unexpected numerical solution kind")
    actual = output["particular"]
    require(actual == expected, "Representable solution coordinates differ from exact powers of two")
    residuals = [sum(Q(x) * Q(y) for x, y in zip(row, actual)) - Q(rhs)
                 for row, rhs in zip(a, [0, 1])]
    require(all(x == 0 for x in residuals) and output["maximumResidual"] == 0,
            "Original system has a nonzero exact-bit residual")
    return {"actual": actual, "reference": expected, "referenceMethod": "Exact original equations with Fraction.from_float"}


def main():
    t, h = math.ldexp(1.0, -1022), math.ldexp(1.0, 1023)
    requests = {
        "large-radian-real": {"operation": "evaluate", "arguments": {
            "expression": "sin(x)", "variables": {"x": 3537118876014220}, "angleMode": "radians"}},
        "large-radian-exact": {"operation": "evaluate", "arguments": {
            "expression": "sin(3537118876014220)", "angleMode": "radians"}},
        "inverse-extreme-units": {"operation": "matrix", "arguments": {
            "op": "inverse", "values": [[t, h], [t, 0]]}},
        "solve-extreme-units": {"operation": "matrix", "arguments": {
            "op": "solve", "values": [[t, h], [t, 0]], "rhs": [0, 1]}}
    }
    binary = ROOT / ".build/debug"
    receipt = {
        "schemaVersion": 1, "startedAt": datetime.now(timezone.utc).isoformat(),
        "sourceCommit": git_metadata("rev-parse", "HEAD"),
        "productBaseCommit": BASE,
        "sourceFingerprint": source_fingerprint(),
        "system": platform.system(), "architecture": platform.machine(),
        "requests": requests, "results": {}, "transcripts": {}, "verificationIssues": [],
        "scope": "Four real CLI/MCP requests, with exact-bit matrix identities and an independent large-radian sine reference. Not full functional, native or physical acceptance."
    }
    try:
        require(not git_metadata("diff", BASE, "--", "Sources", "Package.swift", "ThirdParty"),
                "Product source differs from the recorded reproduction baseline")
        receipt["productSourceTree"] = git_metadata("rev-parse", "HEAD:Sources")
        receipt["binarySHA256"] = {name: digest(binary / name) for name in ("axiom", "axiom-mcp")}
        receipt["adjacentResourceSHA256"] = adjacent_resources(binary)
        call = subprocess.run([str(binary / "axiom"), "--version"], cwd=ROOT,
                              text=True, capture_output=True, timeout=30)
        receipt["versionTranscript"] = {"exitCode": call.returncode, "stdout": call.stdout, "stderr": call.stderr}
        require(call.returncode == 0 and not call.stderr.strip(), "Version process failed")
        actual_version = json.loads(call.stdout)
        require(actual_version["version"] == version()["semver"]
                and actual_version["build"] == str(version()["build"]), "Executable version mismatch")
        for protocol in ("CLI", "MCP"):
            runner = ProtocolRunner(binary, protocol, actual_version)
            records = {}
            try:
                packets = runner.exchange(requests)
                for identifier, packet in packets.items():
                    issues = list(packet["issues"])
                    reference = None
                    try:
                        reference = check(identifier, packet["value"])
                    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as error:
                        issues.append(type(error).__name__ + ": " + str(error))
                    records[identifier] = {**packet, "referenceCheck": reference,
                                           "issues": issues, "passed": not issues}
                if all(key in records for key in ("large-radian-real", "large-radian-exact")):
                    try:
                        left = typed_real(records["large-radian-real"]["value"])
                        right = typed_real(records["large-radian-exact"]["value"])
                        require(abs(Q(left) - Q(right)) <= 2 * Q(math.ulp(right)),
                                "The identical exactly representable integer differs between real and exact input paths")
                    except (KeyError, TypeError, ValueError, ArithmeticError) as error:
                        records["large-radian-real"]["issues"].append(str(error))
                        records["large-radian-real"]["passed"] = False
            except (KeyError, TypeError, ValueError, RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                receipt["verificationIssues"].append(protocol + ": " + type(error).__name__ + ": " + str(error))
            receipt["results"][protocol] = records
            receipt["transcripts"][protocol] = runner.transcripts
        require(receipt["binarySHA256"] == {name: digest(binary / name) for name in ("axiom", "axiom-mcp")},
                "Executable bytes changed")
        require(receipt["adjacentResourceSHA256"] == adjacent_resources(binary), "Installed resources changed")
    except (KeyError, TypeError, ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        receipt["verificationIssues"].append(type(error).__name__ + ": " + str(error))
    receipt["sourceFingerprintAfter"] = source_fingerprint()
    if receipt["sourceFingerprintAfter"] != receipt["sourceFingerprint"]:
        receipt["verificationIssues"].append("Source fingerprint changed")
    receipt["finishedAt"] = datetime.now(timezone.utc).isoformat()
    receipt["caseCountPerProtocol"] = len(requests)
    receipt["passedPerProtocol"] = {name: sum(item["passed"] for item in records.values())
                                   for name, records in receipt["results"].items()}
    receipt["passed"] = (not receipt["verificationIssues"]
                          and set(receipt["passedPerProtocol"]) == {"CLI", "MCP"}
                          and all(n == len(requests) for n in receipt["passedPerProtocol"].values()))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n")
    # Keep the complete original process observations available in the job log
    # when a local executor cannot download and unpack the artifact.
    print(json.dumps(receipt, ensure_ascii=False))
    return 0 if receipt["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
