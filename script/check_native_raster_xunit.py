#!/usr/bin/env python3
"""Require the completed native raster Swift Testing case, never just host launch.

Observed in Build58-Native-CI.zip:
  artifacts/recognition-check/raster-tests-swift-testing.xml
  SHA256 6c6cd35ada9dacce365acb6dcbcbc7d9b997882d653bad0caa1585e29b20e42c
Empty peer test suites are allowed; exactly one matching testcase must finish.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import tempfile
import xml.etree.ElementTree as ET

EXPECTED_CLASS = "AxiomRecognitionTests"
EXPECTED_NAME = "nativeHandwritingRasterizationRetainsSourceCoordinateOrientation()"


def tag(element):
    return element.tag.rsplit("}", 1)[-1]


def inspect(path):
    result = {
        "schemaVersion": 1,
        "kind": "native-raster-xunit",
        "xmlPath": str(path),
        "sha256": None,
        "expectedCase": {"classname": EXPECTED_CLASS, "name": EXPECTED_NAME},
        "actualCaseCount": 0,
        "cases": [],
        "issues": [],
        "passed": False,
    }
    issues = result["issues"]
    try:
        raw = path.read_bytes()
    except OSError as error:
        issues.append(f"Cannot read XML: {error}")
        return result
    result["sha256"] = hashlib.sha256(raw).hexdigest()
    try:
        root = ET.fromstring(raw)
    except ET.ParseError as error:
        issues.append(f"Invalid XML: {error}")
        return result
    if tag(root) not in ("testsuites", "testsuite"):
        issues.append(f"Unexpected root element: {tag(root)}")
    cases = [element for element in root.iter() if tag(element) == "testcase"]
    result["actualCaseCount"] = len(cases)
    result["cases"] = [
        {key: case.get(key) for key in ("classname", "name", "time")}
        for case in cases
    ]
    if len(cases) != 1:
        issues.append(f"Expected exactly one testcase, found {len(cases)}")
    for case in cases:
        if case.get("classname") != EXPECTED_CLASS or case.get("name") != EXPECTED_NAME:
            issues.append("Unexpected testcase classname or name")
        duration = case.get("time")
        try:
            seconds = float(duration)
            if not math.isfinite(seconds) or seconds < 0:
                raise ValueError("duration must be finite and nonnegative")
        except (TypeError, ValueError, OverflowError):
            issues.append(f"Missing or invalid completed-case time: {duration!r}")
    for element in root.iter():
        name = tag(element)
        if name in ("failure", "error", "skipped"):
            issues.append(f"XML contains {name}")
        if name not in ("testsuite", "testsuites"):
            continue
        for attribute in ("tests", "failures", "errors", "skipped"):
            declared = element.get(attribute)
            if declared is None:
                continue
            try:
                count = int(declared)
                if count < 0:
                    raise ValueError("negative count")
            except ValueError:
                issues.append(f"Invalid {name} {attribute} count: {declared!r}")
                continue
            expected = (
                sum(tag(child) == "testcase" for child in element.iter())
                if attribute == "tests" else 0
            )
            if count != expected:
                issues.append(f"{name} {attribute}={count}, expected {expected}")
    result["passed"] = not issues
    return result


def self_test():
    case = (f'<testcase classname="{EXPECTED_CLASS}" name="{EXPECTED_NAME}" '
            'time="0.871202667"/>')

    def document(body=case, **changes):
        attributes = {"tests": "1", "failures": "0", "errors": "0", "skipped": "0"}
        attributes.update(changes)
        counts = " ".join(f'{key}="{value}"' for key, value in attributes.items())
        return ('<testsuites><testsuite tests="0" failures="0" errors="0" skipped="0"/>'
                f'<testsuite {counts}>{body}</testsuite></testsuites>')

    samples = {
        "completed-with-empty-peer": (document(), True),
        "completed-zero-duration": (document(case.replace("0.871202667", "0")), True),
        "missing-file": (None, False),
        "malformed": ("<testsuites>", False),
        "unexpected-root": (f"<report>{case}</report>", False),
        "zero-cases": (document("", tests="0"), False),
        "wrong-class": (document(case.replace(EXPECTED_CLASS, "OtherTests")), False),
        "wrong-name": (document(case.replace(EXPECTED_NAME, "other()")), False),
        "multiple-cases": (document(case + case, tests="2"), False),
        "missing-time": (document(case.replace(' time="0.871202667"', "")), False),
        "incorrect-summary": (document(tests="0"), False),
        "invalid-summary": (document(tests="invalid"), False),
        "negative-summary": (document(errors="-1"), False),
    }
    for value in ("NaN", "Infinity", "-Infinity", "-1", "invalid", ""):
        samples[f"invalid-time-{value}"] = (
            document(case.replace("0.871202667", value)), False)
    for child, summary in (("skipped", "skipped"), ("failure", "failures"), ("error", "errors")):
        samples[f"child-{child}"] = (
            document(case.replace("/>", f"><{child}/></testcase>")), False)
        samples[f"summary-{child}"] = (document(**{summary: "1"}), False)
    failures = []
    with tempfile.TemporaryDirectory(prefix="axiom-raster-xunit-") as directory:
        for index, (name, (xml, expected)) in enumerate(samples.items()):
            path = Path(directory) / f"{index}.xml"
            if xml is not None:
                path.write_text(xml, encoding="utf-8")
            result = inspect(path)
            if result["passed"] != expected:
                failures.append({"case": name, "expected": expected, "result": result})
    print(json.dumps({
        "mode": "self-test",
        "scope": "Synthetic XML only; no native product or test was run.",
        "checks": len(samples),
        "passed": len(samples) - len(failures),
        "failures": failures,
    }, indent=2))
    return 1 if failures else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xml", nargs="?", type=Path)
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()
    if arguments.self_test:
        if arguments.xml is not None:
            parser.error("--self-test does not accept an XML path")
        return self_test()
    if arguments.xml is None:
        parser.error("an XML path or --self-test is required")
    result = inspect(arguments.xml)
    print(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
