#!/usr/bin/env python3
"""Exercise scope/status regressions using in-memory copies; never grant acceptance."""
import argparse
from contextlib import redirect_stdout
from copy import deepcopy
from datetime import datetime, timezone
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
from unittest.mock import patch

from coverage_validation import CoverageValidationError, validate_coverage
import release_gate
from test_precision_reference import git_metadata
from version import ROOT, version


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path,
                        default=ROOT/'artifacts/coverage/CoverageGateResults.json')
    args = parser.parse_args()
    coverage_path = ROOT/'Docs/Coverage.json'
    baseline_path = ROOT/'Docs/CoverageBaseline.json'
    original_bytes = coverage_path.read_bytes()
    coverage = json.loads(original_bytes)
    baseline = json.loads(baseline_path.read_text())
    fingerprint = release_gate.source_fingerprint()
    results = []

    def check(identifier, fixture, expected_error=None, baseline_fixture=None):
        selected_baseline = baseline if baseline_fixture is None else baseline_fixture
        observed_error = None
        message = None
        try:
            validate_coverage(fixture, selected_baseline)
        except CoverageValidationError as error:
            observed_error, message = error.code, str(error)
        if observed_error != expected_error:
            raise AssertionError(f'{identifier}: expected {expected_error}, received {observed_error}: {message}')
        result = {'id': identifier, 'fixtureRows': len(fixture['requirements']),
                  'expected': expected_error or 'valid_metadata',
                  'observed': observed_error or 'valid_metadata', 'passed': True}
        if expected_error:
            result['diagnostic'] = message
            # Execute the actual release entry point with only its Coverage read
            # replaced in memory. No evidence or workspace file is created.
            original_read = Path.read_text

            def read_fixture(path, *arguments, **keywords):
                if path == coverage_path:
                    return json.dumps(fixture)
                if path == baseline_path:
                    return json.dumps(selected_baseline)
                return original_read(path, *arguments, **keywords)

            with patch.object(Path, 'read_text', read_fixture), \
                 patch.object(sys, 'argv', ['release_gate.py']), redirect_stdout(io.StringIO()):
                try:
                    release_gate.main()
                except SystemExit as error:
                    gate_message = str(error)
                else:
                    raise AssertionError(identifier + ': release gate did not reject the invalid metadata')
            expected_message = 'Release blocked: invalid coverage: ' + message
            if gate_message != expected_message:
                raise AssertionError(identifier + ': release gate rejected for an unexpected reason: ' + gate_message)
            result['actualReleaseGateDiagnostic'] = gate_message
        results.append(result)

    check('all_original_requirements_retained', deepcopy(coverage))
    fixture = deepcopy(coverage)
    fixture['requirements'].pop(0)
    check('one_original_requirement_deleted', fixture, 'missing_original_requirement')
    fixture = deepcopy(coverage)
    fixture['requirements'][0]['id'] = 'FIXTURE-REPLACEMENT'
    check('same_count_id_replacement', fixture, 'missing_original_requirement')
    fixture = deepcopy(coverage)
    fixture['requirements'][0]['requirement'] += ' (reduced fixture scope)'
    check('original_requirement_rewritten', fixture, 'changed_original_requirement')
    fixture, baseline_fixture = deepcopy(coverage), deepcopy(baseline)
    fixture['requirements'][0]['id'] = baseline_fixture['requirements'][0]['id'] = 'FIXTURE-REPLACEMENT'
    check('baseline_and_coverage_id_replacement', fixture, 'invalid_baseline', baseline_fixture)
    fixture, baseline_fixture = deepcopy(coverage), deepcopy(baseline)
    fixture['requirements'][0]['requirement'] = baseline_fixture['requirements'][0]['requirement'] = 'Altered fixture meaning'
    check('baseline_and_coverage_meaning_replacement', fixture, 'invalid_baseline', baseline_fixture)
    baseline_fixture = deepcopy(baseline)
    baseline_fixture['sourceSHA256'] = '0' * 64
    check('baseline_source_hash_replacement', deepcopy(coverage), 'invalid_baseline', baseline_fixture)
    fixture = deepcopy(coverage)
    fixture['requirements'].append(deepcopy(fixture['requirements'][0]))
    check('duplicate_identifier', fixture, 'duplicate_id')
    fixture = deepcopy(coverage)
    fixture['requirements'].append({
        'id': 'FIXTURE-ADDITION', 'requirement': 'Additional in-memory requirement',
        'implementation': 'partial', 'automatedVerification': 'not_run',
        'acceptance': 'pending', 'evidence': [],
    })
    check('additional_requirement_allowed', fixture)
    fixture = deepcopy(coverage)
    fixture['requirements'][0].update(implementation='complete',
                                     automatedVerification='failed', acceptance='passed')
    check('failed_automation_cannot_be_accepted', fixture, 'accepted_failed_automation')
    for column in ('implementation', 'automatedVerification', 'acceptance'):
        fixture = deepcopy(coverage)
        fixture['requirements'][0][column] = 'invalid-fixture-state'
        check('invalid_' + column, fixture, 'invalid_state')
    # These are synthetic metadata controls only. They do not write passed rows
    # to Coverage.json or claim that the existing partial evidence is sufficient.
    for state in ('not_run', 'partial_pass'):
        fixture = deepcopy(coverage)
        fixture['requirements'][0].update(implementation='complete',
                                         automatedVerification=state, acceptance='passed')
        if not fixture['requirements'][0]['evidence']:
            raise AssertionError('The in-memory control needs an existing evidence reference')
        check('manual_acceptance_allows_' + state, fixture)
    fixture = deepcopy(coverage)
    fixture['requirements'][0].update(implementation='complete',
                                     automatedVerification='passed', acceptance='passed', evidence=[])
    check('accepted_row_still_needs_evidence', fixture, 'accepted_without_evidence')


    # The first Beta must not bypass the same checks used by every release.
    # These fixtures exist only in memory and never grant real acceptance.
    beta = dict(version(), major=0, minor=1, patch=0, prerelease=['beta', '1'],
                marketing='0.1.0', semver='0.1.0-beta.1', tag='v0.1.0-beta.1',
                title='Axiom 0.1.0 Beta 1', channel='beta')
    if release_gate.release_policy(beta) != 'full-acceptance':
        raise AssertionError('The first Beta bypasses full acceptance')
    results.append({'id': 'beta1_requires_full_acceptance_policy',
                    'expected': 'full-acceptance', 'observed': release_gate.release_policy(beta),
                    'passed': True})

    def check_beta_scope(identifier, fixture, expected_prefix, missing_acceptance=False):
        original_read, original_is_file = Path.read_text, Path.is_file
        def read_fixture(path, *arguments, **keywords):
            if path == coverage_path:
                return json.dumps(fixture)
            return original_read(path, *arguments, **keywords)
        def fixture_is_file(path):
            if missing_acceptance and path == ROOT/'Docs/AcceptanceEvidence.json':
                return False
            return original_is_file(path)
        with patch.object(Path, 'read_text', read_fixture), \
             patch.object(Path, 'is_file', fixture_is_file):
            try:
                release_gate.check_scope(beta, fingerprint, ROOT)
            except ValueError as error:
                diagnostic = str(error)
            else:
                raise AssertionError(identifier + ': first Beta bypassed the acceptance check')
        if not diagnostic.startswith(expected_prefix):
            raise AssertionError(identifier + ': rejected for the wrong reason: ' + diagnostic)
        results.append({'id': identifier, 'fixtureRows': len(fixture['requirements']),
                        'expectedDiagnosticPrefix': expected_prefix, 'diagnostic': diagnostic,
                        'inMemoryFixtureOnly': True, 'passed': True})

    fixture = deepcopy(coverage)
    fixture['requirements'][0].update(implementation='partial', acceptance='pending')
    check_beta_scope('beta1_incomplete_requirement_is_blocked', fixture,
                     'full scope lacks acceptance evidence: ')
    fixture = deepcopy(coverage)
    for row in fixture['requirements']:
        row.update(implementation='complete', automatedVerification='passed', acceptance='passed')
        if not row['evidence']:
            row['evidence'] = ['In-memory negative fixture; not product acceptance evidence']
    check_beta_scope('beta1_requires_native_and_physical_acceptance_record', fixture,
                     'No native/physical acceptance evidence', missing_acceptance=True)
    if len(results) != 19:
        raise AssertionError('Expected the original 16 controls plus 3 first-Beta controls')

    commands = []
    incomplete = [row['id'] for row in coverage['requirements']
                  if row['implementation'] != 'complete' or row['acceptance'] != 'passed' or not row['evidence']]
    actual_scripts = [('check_repository.py', 0)]
    # A future fully accepted checkout must not be forced back to incomplete.
    # Its artifact/physical checks remain the real release workflow's job.
    if incomplete:
        actual_scripts.append(('release_gate.py', 1))
    for script, expected_exit in actual_scripts:
        completed = subprocess.run([sys.executable, '-B', str(ROOT/'script'/script)],
                                   cwd=ROOT, text=True, capture_output=True, timeout=60)
        if completed.returncode != expected_exit:
            raise AssertionError(f'{script}: unexpected exit {completed.returncode}: {completed.stderr}')
        if script == 'release_gate.py' and not completed.stderr.startswith(
            'Release blocked: full scope lacks acceptance evidence: '
        ):
            raise AssertionError('The real repository was not blocked by its existing incomplete acceptance')
        commands.append({'command': 'python3 -B script/' + script,
                         'exitCode': completed.returncode, 'stdout': completed.stdout,
                         'stderr': completed.stderr})
    if coverage_path.read_bytes() != original_bytes:
        raise RuntimeError('Coverage changed during the check; rerun against a stable checkpoint')
    if release_gate.source_fingerprint() != fingerprint:
        raise RuntimeError('Source changed during the check; rerun against a stable checkpoint')
    receipt = {
        'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
        'sourceFingerprint': fingerprint,
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'version': version(), 'baseline': str(baseline_path.relative_to(ROOT)),
        'baselineSourceCommit': baseline['sourceCommit'],
        'baselineSHA256': hashlib.sha256(baseline_path.read_bytes()).hexdigest(),
        'coverageSHA256': hashlib.sha256(original_bytes).hexdigest(),
        'originalRequirementCount': len(baseline['requirements']),
        'actualIncompleteRequirementCount': len(incomplete),
        'caseCount': len(results), 'passed': len(results), 'results': results,
        'originalStrictControlCount': 16, 'betaBypassControlCount': 3,
        'releasePolicy': release_gate.release_policy(version()),
        'actualRepositoryCommands': commands,
        'scope': 'Metadata regression checks only. Synthetic mutations existed only in memory. '
                 'No real coverage row or AcceptanceEvidence file was created or granted acceptance. '
                 'No Swift build, native execution or physical/product acceptance is established.',
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + '\n')
    result_summary = 'actual release still blocked' if incomplete else 'release artifact/physical checks remain separate'
    print(f'{len(results)} focused scope/status checks passed; repository metadata valid; {result_summary}.')
    print('Receipt: ' + str(args.output))
    return 0


if __name__ == '__main__':
    sys.exit(main())
