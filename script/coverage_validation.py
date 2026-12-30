"""Preserve the original full scope and validate coverage state consistency."""
import hashlib
import json

BASELINE_COMMIT = 'a13a8a105b863f65ab48b220f55c552b7e15feb4'
BASELINE_COUNT = 358
BASELINE_SOURCE_SHA256 = 'c316961c1098904c3e06bb2f591894efa441cf6f5a54bd8898e2d2d826eb92bc'
# The exact Build39 id/requirement pairs, sorted by id and encoded as compact
# UTF-8 JSON with sorted object keys. This also works in a shallow CI checkout.
BASELINE_REQUIREMENTS_SHA256 = '781f662944d43901a613b226b0fd7031283da763b501fbdda01a01a9d0326bb1'
STATES = {
    'implementation': frozenset({'not_complete', 'partial', 'complete'}),
    'automatedVerification': frozenset({'not_run', 'partial_pass', 'passed', 'failed'}),
    'acceptance': frozenset({'pending', 'passed', 'failed'}),
}


class CoverageValidationError(ValueError):
    def __init__(self, code, message):
        self.code = code
        super().__init__(message)


def _requirements(document, name):
    if not isinstance(document, dict) or not isinstance(document.get('requirements'), list):
        raise CoverageValidationError('invalid_requirements', f'{name} must contain a requirements array')
    result = {}
    for row in document['requirements']:
        if not isinstance(row, dict) or any(
            not isinstance(row.get(key), str) or not row[key].strip()
            for key in ('id', 'requirement')
        ):
            raise CoverageValidationError('invalid_requirement', f'{name} requires nonempty string id and requirement')
        identifier = row['id']
        if identifier in result:
            raise CoverageValidationError('duplicate_id', f'{name} repeats requirement {identifier}')
        result[identifier] = row
    return result


def validate_coverage(coverage, baseline):
    """Validate metadata only; this never certifies functional acceptance.

    New IDs are allowed, but every original ID must keep its exact requirement.
    Manual/physical acceptance can coexist with not_run or partial_pass automated
    coverage. An actual automated failure cannot coexist with passed acceptance.
    """
    if not isinstance(baseline, dict) or (
        baseline.get('schemaVersion') != 1
        or baseline.get('sourceCommit') != BASELINE_COMMIT
        or baseline.get('sourcePath') != 'Docs/Coverage.json'
        or baseline.get('sourceSHA256') != BASELINE_SOURCE_SHA256
        or baseline.get('originalRequirementCount') != BASELINE_COUNT
    ):
        raise CoverageValidationError('invalid_baseline', 'Coverage baseline must identify the original Build39 scope')
    original = _requirements(baseline, 'Coverage baseline')
    if len(original) != BASELINE_COUNT:
        raise CoverageValidationError('invalid_baseline', f'Coverage baseline must retain all {BASELINE_COUNT} original requirements')
    original_pairs = [{'id': identifier, 'requirement': original[identifier]['requirement']}
                      for identifier in sorted(original)]
    canonical = json.dumps(original_pairs, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')
    if hashlib.sha256(canonical).hexdigest() != BASELINE_REQUIREMENTS_SHA256:
        raise CoverageValidationError('invalid_baseline', 'Coverage baseline differs from the original Build39 requirement identities or meanings')
    current = _requirements(coverage, 'Coverage')
    missing = sorted(original.keys() - current.keys())
    if missing:
        raise CoverageValidationError('missing_original_requirement', 'Coverage removed original requirements: ' + ', '.join(missing))
    changed = sorted(identifier for identifier, row in original.items()
                     if current[identifier]['requirement'] != row['requirement'])
    if changed:
        raise CoverageValidationError('changed_original_requirement', 'Coverage changed original requirements: ' + ', '.join(changed))
    for identifier, row in current.items():
        for column, allowed in STATES.items():
            value = row.get(column)
            if not isinstance(value, str) or value not in allowed:
                raise CoverageValidationError('invalid_state', f'{identifier} has invalid {column}: {value!r}')
        if not isinstance(row.get('evidence'), list):
            raise CoverageValidationError('invalid_evidence', f'{identifier} evidence must be an array')
        if row['acceptance'] == 'passed':
            if row['automatedVerification'] == 'failed':
                raise CoverageValidationError('accepted_failed_automation',
                                              f'{identifier} has failed automated verification but passed acceptance')
            if not row['evidence']:
                raise CoverageValidationError('accepted_without_evidence', f'{identifier} passed acceptance has no evidence')
