#!/usr/bin/env python3
"""Publish one already tested Windows MSI. Never rebuild, replace or repair a release.

The reviewed selector is .github/windows-release.json. Its runId, commit, build,
tag, name, msiSha256 and expectedJobs identify the immutable test result. The
diagnosticRunId, compatibilityRunId and optional armCompatibilityRunId select
supplementary evidence, not a new MSI. Their control commits must precede this
publication control commit.
Without --publish this script only prepares and verifies the local assets.
"""
import argparse
import ast
import base64
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import time
from urllib.request import Request, urlopen
import zipfile

ROOT = Path(__file__).resolve().parents[2]
REPO = 'airanluo-dot/Axiom'
BRANCH = 'codex/windows-11-x64-20270101'
MAC_TAG = 'v0.1.0-beta.1'
MAC_COMMIT = '8b0f7b661115c3edeaa414a35258e39d5206b66d'
JOB_NAMES = {
    'engine': 'engine',
    'mac-reader': 'Open and edit Windows documents with the published Mac Build 79',
    'windows11': 'Verify the same x64 MSI on Windows 11 Arm using Windows emulation',
}
ARTIFACT_NAMES = {'package': 'Axiom-win-msi-', 'x64': 'Axiom-win-engine-',
                  'mac': 'Axiom-win-mac79-', 'arm': 'Axiom-win-11-'}
SUPPLEMENTAL = {
    'diagnostic': {
        'selector': 'diagnosticRunId', 'workflow': '.github/workflows/windows-review-diagnostic.yml',
        'jobs': {'original-review': 'original-review'},
    },
    'compatibility': {
        'selector': 'compatibilityRunId', 'workflow': '.github/workflows/windows-compatibility.yml',
        'jobs': {'x64-return': 'Native x64 readback of Mac Build 79 return',
                 'arm-ui-return': 'Windows 11 Arm desktop and Mac return'},
    },
    'arm-compatibility': {
        'selector': 'armCompatibilityRunId', 'workflow': '.github/workflows/windows-arm-compatibility.yml',
        'jobs': {'arm-ui-return': 'Windows 11 Arm desktop and Mac return'},
    },
}
HISTORICAL_FAILURES = {
    'Build84-InstalledReview': {'runID': 53067073946, 'jobID': 164325577818,
                               'commit': 'a00e5bd0ab1fe519a715456177d13bf3c46e41b1'},
    'Build85-FirstTransportControls': {'runID': 53271734826, 'jobID': 164973709192,
                                     'commit': 'e590258c1d62683ca818882531143bf70fd15595'},
}
HISTORICAL_REPORTS = ('ReviewComparison.json', 'ReviewFollowup.json',
                      'LocalControls.json', 'WindowsTransportFirst.json')
SOURCE_METADATA = ('Windows/Build/Source.lock.json', 'Windows/Build/Native.lock.json',
                   'Windows/Build/native.py', 'ThirdParty/native-math.lock.json',
                   'Windows/Licenses/ReadMe.txt')
TERMINAL = {'success', 'failure', 'cancelled', 'skipped', 'timed_out',
            'action_required', 'neutral', 'stale', 'startup_failure'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def load(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def save(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def regular(path):
    path = Path(path)
    require(path.is_file() and not path.is_symlink(), 'Missing regular file: ' + str(path))
    return path


def safe_name(name):
    require(isinstance(name, str) and name not in ('', '.', '..')
            and re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]*', name),
            'Invalid asset name: ' + str(name))
    return name


class Publisher:
    def __init__(self, candidate, output):
        self.output = output
        self.receipts = output / 'receipts'
        self.receipts.mkdir(parents=True, exist_ok=True)
        self.record = {'startedAt': datetime.now(timezone.utc).isoformat(), 'repository': REPO,
                       'candidatePath': str(candidate.relative_to(ROOT)), 'published': False,
                       'publicDownloadsVerified': False, 'phase': 'read candidate'}
        self.candidate = load(regular(candidate))
        self.record['candidate'] = self.candidate
        save(self.receipts / 'Publication.json', self.record)
        self.validate_candidate()
        self.commit = self.candidate['commit']
        self.tag = self.candidate['tag']
        self.run_id = self.candidate['runId']
        self.dist = output / 'distribution'
        require(not self.dist.exists(), 'Use a fresh publication output directory')
        self.dist.mkdir(parents=True)
        self.inputs = {}
        self.artifacts = {}
        self.supplements = {}
        self.optional_evidence = {}
        self.job_log_paths = set()

    def stage(self, name, **values):
        self.record.update(phase=name, **values)
        save(self.receipts / 'Publication.json', self.record)
        print(name, flush=True)

    def command(self, arguments, *, destination=None, timeout=120, check=True):
        arguments = list(map(str, arguments))
        before = time.monotonic()
        if destination is None:
            result = subprocess.run(arguments, cwd=ROOT, capture_output=True, timeout=timeout)
        else:
            destination.parent.mkdir(parents=True, exist_ok=True)
            with destination.open('xb') as stream:
                result = subprocess.run(arguments, cwd=ROOT, stdout=stream,
                                        stderr=subprocess.PIPE, timeout=timeout)
        stderr = result.stderr.decode('utf-8', errors='replace')
        with (self.receipts / 'Commands.ndjson').open('a', encoding='utf-8') as stream:
            stream.write(json.dumps({'argv': arguments, 'seconds': round(time.monotonic()-before, 3),
                                    'exitCode': result.returncode, 'stderr': stderr}, ensure_ascii=False)+'\n')
        if check and result.returncode:
            raise RuntimeError(f'Command failed ({result.returncode}): {arguments!r}\n{stderr[-5000:]}')
        return result

    def api(self, endpoint, *, optional=False):
        result = self.command(['gh', 'api', '--method', 'GET', endpoint], check=False)
        if result.returncode:
            if optional and '(HTTP 404)' in result.stderr.decode(errors='replace'):
                return None
            raise RuntimeError('GitHub read failed: ' + endpoint + '\n' +
                               result.stderr.decode(errors='replace')[-3000:])
        return json.loads(result.stdout)

    def collection(self, endpoint, field=None):
        result = []
        for page in range(1, 101):
            separator = '&' if '?' in endpoint else '?'
            payload = self.api(f'{endpoint}{separator}per_page=100&page={page}')
            entries = payload[field] if field else payload
            require(isinstance(entries, list), 'Unexpected paginated GitHub response')
            result.extend(entries)
            if len(entries) < 100:
                return result
        raise ValueError('GitHub collection exceeded the explicit page limit')

    def source(self, path):
        return self.command(['git', 'show', f'{self.commit}:{path}']).stdout

    def validate_candidate(self):
        c = self.candidate
        require(isinstance(c, dict) and set(c) == {
            'schemaVersion', 'runId', 'commit', 'build', 'tag', 'name', 'msiSha256', 'expectedJobs',
            'diagnosticRunId', 'compatibilityRunId', 'armCompatibilityRunId'
        }, 'Candidate fields differ from the reviewed publication contract')
        ids = [c[key] for key in ('runId', 'diagnosticRunId', 'compatibilityRunId')]
        if c['armCompatibilityRunId'] is not None:
            ids.append(c['armCompatibilityRunId'])
        require(c['schemaVersion'] == 1 and all(type(value) is int and value > 0 for value in ids)
                and len(set(ids)) == len(ids),
                'Invalid candidate schema or run ID')
        require(type(c['build']) is int and 79 < c['build'] <= 65535, 'Invalid Windows build number')
        require(re.fullmatch(r'[0-9a-f]{40}', c['commit'] or '') is not None, 'Invalid tested commit')
        require(re.fullmatch(r'[0-9a-f]{64}', c['msiSha256'] or '') is not None, 'Invalid MSI SHA256')
        match = re.fullmatch(r'windows-v(\d+)\.(\d+)\.(\d+)-beta\.([1-9]\d*)', c['tag'] or '')
        require(match is not None, 'Only a separate Windows Beta tag may be published here')
        major, minor, patch, beta = map(int, match.groups())
        self.semver = f'{major}.{minor}.{patch}-beta.{beta}'
        self.version_fields = {'major': major, 'minor': minor, 'patch': patch,
                               'prerelease': ['beta', str(beta)], 'build': c['build']}
        require(c['name'] == f'Axiom {major}.{minor}.{patch} Beta {beta} for Windows (Build {c["build"]})',
                'Unexpected Windows release title')
        expected = c['expectedJobs']
        require(isinstance(expected, dict) and set(expected) == set(JOB_NAMES)
                and expected['engine'] == 'success' and all(x in TERMINAL for x in expected.values()),
                'Expected jobs must specify actual terminal results and successful native x64')

    def tag_target(self, tag, *, optional=False):
        ref = self.api(f'repos/{REPO}/git/ref/tags/{tag}', optional=optional)
        if ref is None:
            return None
        obj = ref['object']
        for _ in range(5):
            if obj['type'] == 'commit':
                return obj['sha']
            require(obj['type'] == 'tag', 'Unexpected Git tag object type')
            obj = self.api(f'repos/{REPO}/git/tags/{obj["sha"]}')['object']
        raise ValueError('Git tag indirection is too deep')

    def reject_existing(self):
        require(self.tag_target(self.tag, optional=True) is None,
                'Tag already exists. It will not be moved or replaced.')
        releases = self.collection(f'repos/{REPO}/releases')
        require(all(x.get('tag_name') != self.tag for x in releases),
                'A draft or public release already exists. It will not be edited or overwritten.')
        return releases

    def mac_snapshot(self):
        release = self.api(f'repos/{REPO}/releases/tags/{MAC_TAG}')
        require(self.tag_target(MAC_TAG) == MAC_COMMIT, 'The immutable Mac tag changed')
        baseline = json.loads(self.source('Docs/Evidence/Release-0.1.0-beta.1/PublishedMetadata.json'))
        require(release['id'] == baseline['id'] and not release['draft']
                and release['prerelease'] is True, 'Unexpected protected Mac release')
        fields = ('name', 'size', 'digest', 'state', 'browser_download_url')
        actual = {a['name']: {k: a.get(k) for k in fields} for a in release['assets']}
        expected = {a['name']: {k: a.get(k) for k in fields} for a in baseline['assets']}
        require(actual == expected and len(actual) == 4, 'The protected Mac assets differ from their archived hashes')
        return {'tag': MAC_TAG, 'commit': MAC_COMMIT, 'releaseID': release['id'],
                'name': release['name'], 'body': release.get('body'), 'draft': release['draft'],
                'prerelease': release['prerelease'], 'publishedAt': release['published_at'],
                'assets': sorted([{'id': a['id'], 'updatedAt': a['updated_at'],
                                  **{k: a.get(k) for k in fields}} for a in release['assets']],
                                 key=lambda x: x['name'])}

    def validate_history(self, releases):
        history = []
        for release in releases:
            if release.get('draft'):
                continue
            manifests = [a for a in release['assets'] if a['name'] == 'BuildManifest.json']
            if not re.fullmatch(r'(?:windows-)?v\d+\.\d+\.\d+(?:-beta\.\d+)?', release['tag_name']):
                continue
            require(len(manifests) == 1, 'Cannot establish the build of existing release ' + release['tag_name'])
            destination = self.output / 'history' / str(release['id'])
            self.command(['gh', 'release', 'download', release['tag_name'], '--repo', REPO,
                          '--pattern', 'BuildManifest.json', '--dir', destination], timeout=180)
            path = regular(destination / 'BuildManifest.json')
            expected = manifests[0].get('digest')
            if expected is not None:
                require(expected == 'sha256:' + digest(path), 'Existing release manifest digest differs')
            manifest = load(path)
            build = manifest.get('build')
            require(type(build) is int and build < self.candidate['build'],
                    'Candidate build does not exceed every published build')
            history.append({'tag': release['tag_name'], 'build': build, 'manifestSHA256': digest(path)})
        save(self.receipts / 'ReleaseHistory.json', history)

    def identify(self):
        self.stage('identify tested source and workflow')
        require(os.environ.get('GITHUB_REPOSITORY', REPO) == REPO, 'Wrong repository')
        require(os.environ.get('GITHUB_REF', 'refs/heads/' + BRANCH) == 'refs/heads/' + BRANCH,
                'Publication must run on the existing Windows branch')
        self.publication_commit = self.command(['git', 'rev-parse', 'HEAD']).stdout.decode().strip()
        self.command(['git', 'merge-base', '--is-ancestor', self.commit, self.publication_commit])
        self.tree = self.command(['git', 'rev-parse', self.commit + '^{tree}']).stdout.decode().strip()
        version = json.loads(self.source('Sources/AxiomVersion/Resources/Version.json'))
        require(all(version.get(k) == v for k, v in self.version_fields.items()),
                'Tested source version differs from the reviewed candidate')
        self.run = self.api(f'repos/{REPO}/actions/runs/{self.run_id}')
        require(self.run['status'] == 'completed' and self.run['head_sha'] == self.commit
                and self.run['head_branch'] == BRANCH and self.run['repository']['full_name'] == REPO
                and self.run['path'] == '.github/workflows/windows.yml',
                'Run is incomplete or belongs to a different source, branch or workflow')
        jobs = self.collection(f'repos/{REPO}/actions/runs/{self.run_id}/jobs?filter=latest', 'jobs')
        self.jobs = {}
        for key, name in JOB_NAMES.items():
            matches = [j for j in jobs if j['name'] == name]
            require(len(matches) == 1, 'Missing or ambiguous workflow job ' + key)
            job = matches[0]
            require(job['status'] == 'completed' and job['head_sha'] == self.commit
                    and job['conclusion'] == self.candidate['expectedJobs'][key],
                    'Actual job conclusion differs from reviewed candidate: ' + key)
            self.jobs[key] = job
        self.identify_supplements()
        save(self.receipts / 'Candidate.json', self.candidate)
        save(self.receipts / 'WorkflowRun.json', self.run)
        save(self.receipts / 'Jobs.json', self.jobs)
        save(self.receipts / 'SourceIdentity.json',
             {'testedCommit': self.commit, 'testedTree': self.tree,
              'publicationControlCommit': self.publication_commit, 'version': version})
        releases = self.reject_existing()
        self.validate_history(releases)
        self.mac_before = self.mac_snapshot()
        save(self.receipts / 'MacReleaseBefore.json', self.mac_before)

    def identify_supplements(self):
        for key, spec in SUPPLEMENTAL.items():
            run_id = self.candidate[spec['selector']]
            if run_id is None:
                continue
            try:
                self.supplements[key] = self.identify_supplement(key, spec, run_id)
                if key == 'arm-compatibility':
                    self.optional_evidence['arm-compatibility-run'] = {
                        'available': True, 'runID': run_id, 'observedAt': self.supplements[key]['observedAt'],
                    }
            except Exception as error:
                if key != 'arm-compatibility':
                    raise
                self.supplements.pop(key, None)
                self.optional_evidence['arm-compatibility-run'] = {
                    'available': False, 'runID': run_id, 'reason': str(error),
                    'observedAt': datetime.now(timezone.utc).isoformat(),
                }
        save(self.receipts / 'SupplementalRuns.json', self.supplements)

    def identify_supplement(self, key, spec, run_id):
        run = self.api(f'repos/{REPO}/actions/runs/{run_id}')
        require(run['head_branch'] == BRANCH and run['repository']['full_name'] == REPO
                and run['head_repository']['full_name'] == REPO and run['path'] == spec['workflow'],
                'Supplement belongs to a different repository, branch or workflow: ' + key)
        self.command(['git', 'merge-base', '--is-ancestor', self.commit, run['head_sha']])
        self.command(['git', 'merge-base', '--is-ancestor', run['head_sha'], self.publication_commit])
        jobs = self.collection(f'repos/{REPO}/actions/runs/{run_id}/jobs?filter=latest', 'jobs')
        selected = {}
        for job_key, name in spec['jobs'].items():
            matches = [j for j in jobs if j['name'] == name]
            require(len(matches) == 1 and matches[0]['head_sha'] == run['head_sha'],
                    'Missing, ambiguous or unrelated supplemental job: ' + name)
            selected[job_key] = matches[0]
        if key == 'diagnostic':
            require(run['status'] == 'completed' and selected['original-review']['status'] == 'completed',
                    'Wait for the selected review diagnostic to finish and retain its real result')
        elif key == 'compatibility':
            native = selected['x64-return']
            require(native['status'] == 'completed' and native['conclusion'] == 'success',
                    'The supplemental native x64 Mac return readback must complete successfully')
        return {'observedAt': datetime.now(timezone.utc).isoformat(), 'run': run, 'jobs': selected}

    def extract(self, archive, destination):
        destination.mkdir(parents=True, exist_ok=False)
        names = set()
        with zipfile.ZipFile(archive) as package:
            for entry in package.infolist():
                path = PurePosixPath(entry.filename)
                require(not path.is_absolute() and '..' not in path.parts and '\\' not in entry.filename
                        and not stat.S_ISLNK(entry.external_attr >> 16), 'Unsafe artifact ZIP member')
                key = entry.filename.casefold().rstrip('/')
                require(key and key not in names, 'Duplicate artifact ZIP member')
                names.add(key)
            package.extractall(destination)

    def download_inputs(self):
        self.stage('download the exact run artifacts and original job logs')
        artifacts = self.collection(f'repos/{REPO}/actions/runs/{self.run_id}/artifacts', 'artifacts')
        for key, prefix in ARTIFACT_NAMES.items():
            name = prefix + self.commit
            required = key in ('package', 'x64') or self.jobs['mac-reader' if key == 'mac' else 'windows11']['conclusion'] == 'success'
            if key == 'arm':
                self.download_optional_arm(key, name, self.run, artifacts)
            else:
                self.download_artifact(key, name, self.run, artifacts, required=required)
        # The MSI download can take several minutes. Observe supplemental jobs
        # again now, so a newly completed Arm result is included when available.
        self.identify_supplements()
        for key, supplement in self.supplements.items():
            run = supplement['run']
            try:
                artifacts = self.collection(f'repos/{REPO}/actions/runs/{run["id"]}/artifacts', 'artifacts')
            except Exception as error:
                if key != 'arm-compatibility':
                    raise
                self.optional_evidence['compatibility-arm'] = {
                    'available': False, 'runID': run['id'], 'reason': str(error),
                }
                continue
            if key == 'diagnostic':
                self.download_artifact('review-diagnostic', f'Axiom-Windows-Review-Diagnostic-{run["id"]}',
                                       run, artifacts, required=True)
            elif key == 'compatibility':
                for architecture in ('x64', 'arm'):
                    name = f'Axiom-win-compatibility-{architecture}-{run["head_sha"]}'
                    if architecture == 'arm':
                        self.download_optional_arm('compatibility-arm-initial', name, run, artifacts)
                    else:
                        self.download_artifact('compatibility-x64', name, run, artifacts, required=True)
            else:
                self.download_optional_arm('compatibility-arm', 'Axiom-win-compatibility-arm-' + run['head_sha'],
                                           run, artifacts)
        save(self.receipts / 'ArtifactMetadata.json', self.artifacts)
        for key, job in self.jobs.items():
            result = self.download_job_log(key, job, optional=key == 'windows11')
            if key == 'windows11':
                self.optional_evidence['arm-job-log'] = result
        for key, supplement in self.supplements.items():
            supplement['logs'] = {name: self.download_job_log(key + '-' + name, job,
                                                             optional=key in ('compatibility', 'arm-compatibility')
                                                             and name == 'arm-ui-return')
                                  for name, job in supplement['jobs'].items()}
        save(self.receipts / 'SupplementalRuns.json', self.supplements)
        save(self.receipts / 'OptionalEvidence.json', self.optional_evidence)
        self.collect_historical_evidence()

    def download_optional_arm(self, key, name, run, artifacts):
        require(key in ('arm', 'compatibility-arm-initial', 'compatibility-arm'),
                'Only Arm artifacts have optional download handling')
        record = {'requestedName': name, 'runID': run['id'], 'headCommit': run['head_sha'], 'available': False}
        try:
            self.download_artifact(key, name, run, artifacts, required=False)
            record['available'] = key in self.inputs
            if not record['available']:
                record['reason'] = 'No artifact was available at the recorded observation'
        except Exception as error:
            record['reason'] = str(error)
            self.inputs.pop(key, None)
            self.artifacts.pop(key, None)
            # These are fresh publisher-owned paths only. A partial or
            # unverified ZIP must not become accepted evidence or a screenshot.
            destination = self.output / 'inputs' / key
            archive = self.output / 'downloads' / (key + '.zip')
            for path in (destination, archive):
                try:
                    if path.is_dir():
                        shutil.rmtree(path)
                    elif path.exists():
                        path.unlink()
                except OSError as cleanup_error:
                    record.setdefault('discardErrors', []).append(str(cleanup_error))
        self.optional_evidence[key] = record

    def download_artifact(self, key, name, run, artifacts, *, required):
        matches = [a for a in artifacts if a['name'] == name]
        require(len(matches) <= 1, 'Ambiguous artifact: ' + name)
        if not matches:
            require(not required, 'Missing artifact: ' + name)
            return
        artifact = matches[0]
        require(not artifact['expired'], 'Artifact expired: ' + name)
        owner = artifact.get('workflow_run', {})
        require(owner.get('head_sha', run['head_sha']) == run['head_sha']
                and owner.get('id', run['id']) == run['id']
                and owner.get('head_branch', BRANCH) == BRANCH, 'Artifact belongs to another run')
        archive = self.output / 'downloads' / (key + '.zip')
        self.command(['gh', 'api', '--method', 'GET',
                      f'repos/{REPO}/actions/artifacts/{artifact["id"]}/zip'],
                     destination=archive, timeout=900)
        actual = digest(archive)
        require(archive.stat().st_size == artifact['size_in_bytes'], 'Artifact archive size differs: ' + name)
        if artifact.get('digest') is not None:
            require(artifact['digest'] == 'sha256:' + actual, 'Artifact archive SHA256 differs: ' + name)
        self.artifacts[key] = {**artifact, 'downloadedSHA256': actual, 'downloadedBytes': archive.stat().st_size}
        destination = self.output / 'inputs' / key
        self.extract(archive, destination)
        self.inputs[key] = destination

    def download_job_log(self, key, job, *, optional=False):
        if job['status'] != 'completed':
            return {'available': False, 'reason': 'Job was ' + job['status'] + ' at the recorded observation'}
        if not job.get('runner_id') or job.get('conclusion') == 'skipped':
            return {'available': False, 'reason': 'Job did not run on an assigned runner'}
        path = self.receipts / 'JobLogs' / (key + '.log')
        try:
            # Preserve raw job bytes in a file. They are never rendered in a
            # terminal; current gh otherwise rejects ANSI sequences in logs.
            self.command(['gh', 'api', '--allow-escape-sequences', '--method', 'GET',
                          f'repos/{REPO}/actions/jobs/{job["id"]}/logs'],
                         destination=path, timeout=180)
            require(path.stat().st_size > 0, 'Empty job log response')
        except Exception as error:
            if not optional:
                raise
            record = {'available': False, 'reason': str(error), 'jobID': job['id']}
            try:
                if path.exists():
                    path.unlink()
            except OSError as cleanup_error:
                record['discardError'] = str(cleanup_error)
            return record
        self.job_log_paths.add(path)
        return {'available': True, 'source': 'JobLogs/' + path.name, 'sha256': digest(path)}

    def collect_historical_evidence(self):
        self.stage('retain historical failures and the reviewed diagnostic comparisons')
        folder = self.output / 'inputs/historical'
        folder.mkdir(parents=True, exist_ok=False)
        self.inputs['historical'] = folder
        self.history_evidence = {'repositoryReports': [], 'workflowFailures': {}}
        for name in HISTORICAL_REPORTS:
            relative = 'Windows/Docs/Evidence/Build85/' + name
            original = regular(ROOT / relative)
            raw = original.read_bytes()
            json.loads(raw)
            committed = self.command(['git', 'show', self.publication_commit + ':' + relative]).stdout
            require(raw.replace(b'\r\n', b'\n') == committed.replace(b'\r\n', b'\n'),
                    'Historical comparison changed after the publication control commit: ' + name)
            destination = folder / 'Repository' / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(original, destination)
            self.history_evidence['repositoryReports'].append({
                'repositoryPath': relative, 'publicationControlCommit': self.publication_commit,
                'sourceURL': f'https://github.com/{REPO}/blob/{self.publication_commit}/{relative}',
                'archivedPath': destination.relative_to(folder).as_posix(), 'bytes': len(raw),
                'sha256': hashlib.sha256(raw).hexdigest(),
                'gitContentSHA256': hashlib.sha256(committed).hexdigest(),
                'checkoutLineEndingsDiffer': raw != committed,
            })
        for key, expected in HISTORICAL_FAILURES.items():
            directory = folder / key
            directory.mkdir()
            record = {**expected, 'identityVerified': False, 'logAvailable': False,
                      'sourceURL': f'https://github.com/{REPO}/actions/runs/{expected["runID"]}/job/{expected["jobID"]}',
                      'observedAt': datetime.now(timezone.utc).isoformat()}
            temporary = directory / 'job.log.download'
            try:
                run = self.api(f'repos/{REPO}/actions/runs/{expected["runID"]}')
                job = self.api(f'repos/{REPO}/actions/jobs/{expected["jobID"]}')
                save(directory / 'WorkflowRun.json', run)
                save(directory / 'Job.json', job)
                require(run['id'] == expected['runID'] and run['head_sha'] == expected['commit']
                        and run['repository']['full_name'] == REPO and run['head_branch'] == BRANCH
                        and run['path'] == '.github/workflows/windows.yml'
                        and run['status'] == 'completed' and run['conclusion'] == 'failure'
                        and job['id'] == expected['jobID'] and job['run_id'] == expected['runID']
                        and job['head_sha'] == expected['commit'] and job['name'] == 'engine'
                        and job['status'] == 'completed' and job['conclusion'] == 'failure',
                        'Historical run/job identity or recorded failure conclusion differs')
                self.command(['git', 'merge-base', '--is-ancestor', expected['commit'], self.commit])
                record.update(identityVerified=True, runConclusion=run['conclusion'], jobConclusion=job['conclusion'])
                result = self.command(['gh', 'api', '--allow-escape-sequences', '--method', 'GET',
                                       f'repos/{REPO}/actions/jobs/{expected["jobID"]}/logs'],
                                      destination=temporary, timeout=180, check=False)
                require(result.returncode == 0 and temporary.stat().st_size > 0,
                        'Historical log could not be retrieved: ' + result.stderr.decode('utf-8', errors='replace')[-3000:])
                destination = directory / 'job.log'
                temporary.rename(destination)
                record.update(logAvailable=True, archivedPath=destination.relative_to(folder).as_posix(),
                              bytes=destination.stat().st_size, sha256=digest(destination))
            except Exception as error:
                # Historical availability must never turn a verified current
                # x64 result into a new build or silently substitute an excerpt.
                record['unavailableReason'] = str(error)
                if temporary.exists():
                    temporary.unlink()
            record['metadata'] = {
                path.name: {'sha256': digest(path), 'bytes': path.stat().st_size}
                for path in directory.glob('*.json')
            }
            self.history_evidence['workflowFailures'][key] = record
        save(folder / 'Sources.json', self.history_evidence)
        save(self.receipts / 'HistoricalEvidence.json', self.history_evidence)

    def identity(self, report, description, *, tree=False):
        require(report.get('commit') == self.commit, description + ' refers to a different commit')
        if tree:
            require(report.get('tree') == self.tree, description + ' refers to a different tree')

    def check_sources(self, archive):
        sources = json.loads(self.source('Windows/Build/Source.lock.json'))['packages']
        native = json.loads(self.source('Windows/Build/Native.lock.json'))['packages']
        require(sorted(p for v in sources.values() for p in v['packages']) == sorted(v['name'] for v in native),
                'Source-to-binary mapping differs')
        symengine = next(v for v in json.loads(self.source('ThirdParty/native-math.lock.json'))['libraries']
                         if v['name'] == 'symengine')
        wanted = list(sources.values()) + [symengine]
        records = []
        with zipfile.ZipFile(archive) as package:
            expected = {'Sources/' + x['archive'] for x in wanted} | set(SOURCE_METADATA)
            require(len(package.namelist()) == len(expected) and set(package.namelist()) == expected,
                    'Corresponding source archive contains unexpected or missing members')
            for path in SOURCE_METADATA:
                archived, committed = package.read(path), self.source(path)
                # Windows Git may check these known text files out with CRLF.
                # Keep their original bytes and record both hashes; only the
                # standard checkout newline conversion may differ.
                archived.decode('utf-8'); committed.decode('utf-8')
                require(archived.replace(b'\r\n', b'\n') == committed.replace(b'\r\n', b'\n'),
                        'Source archive does not match tested source: ' + path)
                records.append({'path': path, 'sha256': hashlib.sha256(archived).hexdigest(),
                                'gitContentSHA256': hashlib.sha256(committed).hexdigest(),
                                'checkoutLineEndingsDiffer': archived != committed, 'bytes': len(archived)})
            for item in wanted:
                path = 'Sources/' + item['archive']
                with package.open(path) as stream:
                    actual = hashlib.file_digest(stream, 'sha256').hexdigest()
                require(actual == item['sha256'], 'Corresponding library source SHA256 differs: ' + path)
                if 'bytes' in item:
                    require(package.getinfo(path).file_size == item['bytes'], 'Corresponding source size differs')
                records.append({'path': path, 'sha256': actual, 'bytes': package.getinfo(path).file_size})
        return records

    def check_review(self, folder):
        report = load(regular(folder / 'installed/vision/Recognition.json'))
        self.identity(report, 'Installed recognition')
        require(report.get('passed') is True and report.get('installed') is True and not report.get('failures')
                and report.get('checks') and all(x.get('passed') is True for x in report['checks']),
                'Installed recognition did not pass')
        review = report.get('review', {})
        require(review.get('originalValue') == '2/3' and review.get('value') == '1/2'
                and all(review.get(k) is True for k in ('reopenedExact', 'originalStrokesPreserved', 'correctionPreserved')),
                'Original/corrected/reopened recognition evidence is incomplete')
        document = regular(folder / 'installed/Interop/InkEdited.axiom')
        require(digest(document) == review.get('documentSHA256'), 'Reviewed document digest differs')
        blocks = load(document)['blocks']
        require(len(blocks) == 1 and blocks[0]['kind'] == 'expression', 'Unexpected corrected document structure')
        block = blocks[0]
        evidence = json.loads(base64.b64decode(block['asset']['data'], validate=True))
        original = evidence['sourceResult']
        raw = original['text']
        at = raw.rfind('3')
        require(at >= 0 and original['sourceDrawing'] == json.loads(self.source('Docs/ValidationCases/HandwritingFraction.strokes.json'))
                and evidence['reviewedSource'] == raw[:at] + '4' + raw[at+1:]
                and block['source'] == evidence['reviewedSource'] == review['corrected']
                and raw == review['observed'], 'Original pen samples or explicit correction were lost')
        trace = load(regular(folder / 'installed/vision/review/trace.json'))
        require(trace.get('passed') is True and trace.get('exitCode') == 0
                and not trace.get('timeout') and trace.get('commands'), 'Installed review transport did not exit normally')
        return {'checks': len(report['checks']), **review}

    def check_install(self, folder, *, arm=False):
        report = load(regular(folder / 'installation.json'))
        self.identity(report, 'Installation', tree=True)
        require(report.get('sha256') == self.candidate['msiSha256'] and report.get('payload') == 'x64'
                and report.get('verifiedFiles') == len(self.installer['files'])
                and all(report.get(k) is True for k in
                        ('passed', 'installed', 'launched', 'uiPassed', 'uninstalled', 'documentsPreserved')),
                'The exact installer did not complete its installed-app lifecycle')
        architecture = str(report.get('osArchitecture', '')).lower()
        require(architecture == ('arm64' if arm else 'x64'), 'Unexpected actual Windows host architecture')
        if arm:
            require('Windows 11' in report['platform'], 'Arm host is not Windows 11')
        engine = load(regular(folder / 'installed/EngineResults.json'))
        studio = load(regular(folder / 'installed/StudioResults.json'))
        self.identity(engine, 'Installed engine'); self.identity(studio, 'Installed studio')
        require(engine.get('passed') is True and studio.get('passed') is True
                and not engine.get('issues'), 'Installed shared engine did not pass')
        for name, sha in engine['binaries'].items():
            require(self.payload['bin/' + name + '.exe']['sha256'] == sha, 'Installed helper identity differs')
        require(studio.get('sha256') == self.payload['bin/axiom.exe']['sha256'], 'Studio binary identity differs')
        ui = load(regular(folder / 'installed/ui/UI.json'))
        require(ui.get('passed') is True and not ui.get('issues') and ui.get('events'), 'Installed window interactions failed')
        exports = load(regular(folder / 'installed/exports/Exports.json'))
        require(any(x.get('pages', 0) > 1 for x in exports) and any(x['name'].endswith('.png') for x in exports),
                'Missing real multipage PDF or PNG export')
        for item in exports:
            path = folder / 'installed/exports' / safe_name(item['name'])
            # Student.pdf is validated by the producing test but not retained.
            if path.exists():
                require(digest(path) == item['sha256'] and path.stat().st_size == item['bytes'],
                        'Retained export file digest differs')
        review = self.check_review(folder)
        offline_scope = {
            'method': 'Dedicated outbound Windows Firewall rules for the three installed executable paths',
            'status': report.get('offline', {}).get('status', 'not-tested'),
            'coveredChecks': ['installed studio session', 'installed formula recognition and review',
                              'installed PNG/PDF export', 'installed window and UI interaction',
                              'installed Mac document readback when provided'],
            'relocationException': 'engine.py copies bin to a temporary Chinese path before testing CLI/MCP; '
                                   'that relocated copy is outside the installed-path firewall rules.',
            'scope': 'Per-program rules, not whole-machine network disconnection.',
        }
        return {'installation': report, 'recognition': review, 'uiEvents': len(ui['events']),
                'exports': exports, 'offlineVerificationScope': offline_scope}

    def check_readback(self, incoming, output, *, build, binaries=None):
        report = load(regular(output / 'Readback.json'))
        require(report.get('passed') is True and str(report['version']['build']) == str(build)
                and report.get('documents'), 'Cross-platform document readback did not pass')
        if binaries:
            require(report['binaries'] == binaries, 'Cross-platform readback used different helper binaries')
        names = [safe_name(item['name']) for item in report['documents']]
        require(len(names) == len(set(names))
                and set(names) == {path.name for path in incoming.glob('*.axiom')}
                == {path.name for path in output.glob('*.axiom')},
                'Cross-platform readback omitted or added a document')
        for item in report['documents']:
            name = safe_name(item['name'])
            require(item.get('cli') is True and item.get('mcp') is True
                    and digest(regular(incoming / name)) == item['input']
                    and digest(regular(output / name)) == item['output'],
                    'Cross-platform document bytes differ from their readback receipt: ' + name)
            original, edited = load(incoming / name), load(output / name)
            require(original['revision'] == item['revision'] and edited['revision'] == item['editedRevision']
                    and len({item['revision'], item['savedRevision'], item['editedRevision']}) == 3
                    and edited['title'] == original['title'] + ' · ' + str(build)
                    and {**edited, 'revision': original['revision'], 'title': original['title']} == original,
                    'Cross-platform save/edit changed fields beyond the recorded title and revisions: ' + name)
            if name == 'InkEdited.axiom':
                block = edited['blocks'][0]
                evidence_bytes = base64.b64decode(block['asset']['data'], validate=True)
                evidence = json.loads(evidence_bytes)
                recognized = evidence['sourceResult']
                observed = recognized['text']; at = observed.rfind('3')
                receipt = item.get('recognition', {})
                require(at >= 0 and evidence['reviewedSource'] == observed[:at] + '4' + observed[at+1:]
                        and block['source'] == evidence['reviewedSource'] == receipt.get('corrected')
                        and observed == receipt.get('observed') and receipt.get('value') == '1/2'
                        and receipt.get('evidenceSHA256') == hashlib.sha256(evidence_bytes).hexdigest()
                        and recognized['sourceDrawing'] == json.loads(self.source('Docs/ValidationCases/HandwritingFraction.strokes.json')),
                        'Cross-platform ink evidence or its explicit correction differs')
        require(any(x['name'] == 'InkEdited.axiom' and x.get('recognition', {}).get('originalDrawingPreserved') is True
                    for x in report['documents']), 'Cross-platform pen provenance was not checked')
        return report

    def check_review_diagnostic(self):
        supplement = self.supplements['diagnostic']
        job = supplement['jobs']['original-review']
        folder = self.inputs['review-diagnostic']
        report = load(regular(folder / 'Diagnostic.json'))
        require(report.get('candidateCommit') == self.commit and report.get('candidateTree') == self.tree
                and report.get('msiSHA256') == self.candidate['msiSha256']
                and report.get('diagnosticCommit') == supplement['run']['head_sha'],
                'Supplemental review diagnostic refers to another MSI or source')
        original_commit = 'a00e5bd0ab1fe519a715456177d13bf3c46e41b1'
        original_path = original_commit + ':Windows/Tests/recognition.py'
        original = self.command(['git', 'show', original_path]).stdout
        blob = self.command(['git', 'rev-parse', original_path]).stdout.decode().strip()
        require(report['source'] == {'commit': original_commit, 'fileBlob': blob,
                                    'fileSHA256': hashlib.sha256(original).hexdigest()},
                'Diagnostic did not use the immutable Build 84 review source')
        functions = [node for node in ast.parse(original).body
                     if isinstance(node, ast.FunctionDef) and node.name == 'review']
        require(len(functions) == 1 and regular(folder / 'Original-review.py').read_text(encoding='utf-8')
                == ast.get_source_segment(original.decode('utf-8'), functions[0]) + '\n',
                'Archived diagnostic review function differs from Build 84')
        require(regular(folder / 'Original-pen-samples.json').read_bytes()
                == self.command(['git', 'show', original_commit + ':Docs/ValidationCases/HandwritingFraction.strokes.json']).stdout,
                'Archived diagnostic pen samples differ')
        cases = []
        for index, label in enumerate(('legacy-1', 'legacy-2', 'current')):
            directory = folder / label
            trace_dir = directory / 'vision/review' if label == 'current' else directory
            if not (directory / 'result.json').is_file() or not (trace_dir / 'trace.json').is_file():
                cases.append({'name': label, 'verifiedPassed': False, 'reason': 'No complete case receipt'})
                continue
            result = load(directory / 'result.json')
            trace = load(trace_dir / 'trace.json')
            require(index < len(report['cases']) and result == report['cases'][index],
                    'Diagnostic case receipt differs from its summary: ' + label)
            stderr_file = trace_dir / ('stderr.log' if label == 'current' else 'stderr-after-session.log')
            stderr_bytes = stderr_file.stat().st_size if stderr_file.is_file() else None
            commands = trace.get('commands', [])
            passed = (result.get('passed') is True and trace.get('passed') is True
                      and trace.get('exitCode') == 0 and not trace.get('timeout')
                      and not trace.get('watchdog') and not trace.get('cleanupErrors')
                      and not trace.get('metricsErrors'))
            if passed:
                require(trace.get('sessionTimeoutSeconds') == 200 and commands and stderr_bytes is not None,
                        'Diagnostic timeout or raw transport evidence differs: ' + label)
                if label != 'current':
                    require(len(commands) == 8 and trace.get('stderrMode') == 'PIPE never consumed during the original review',
                            'Legacy diagnostic changed its eight requests or stderr handling')
                replies = []
                for command in commands:
                    raw = (base64.b64decode(command['rawResponseBase64'], validate=True)
                           if 'rawResponseBase64' in command else command['rawResponse'].encode('utf-8'))
                    require(len(raw) == command['responseBytes'] and isinstance(json.loads(raw), dict),
                            'Successful diagnostic lacks a complete raw JSON response')
                    replies.append(raw)
                require(b''.join(replies) == regular(trace_dir / 'stdout.ndjson').read_bytes(),
                        'Diagnostic stdout differs from the command receipts')
                regular(trace_dir / 'stdin.ndjson'); regular(trace_dir / 'metrics.ndjson')
                require(digest(regular(directory / 'Interop/InkEdited.axiom')) == result['review']['documentSHA256']
                        and result['review']['value'] == '1/2', 'Diagnostic saved review document differs')
                if trace.get('stderrBytes') is not None:
                    require(trace['stderrBytes'] == stderr_bytes, 'Diagnostic stderr byte count differs')
            cases.append({'name': label, 'verifiedPassed': passed, 'result': result,
                          'trace': str(trace_dir.relative_to(folder) / 'trace.json'),
                          'elapsedMilliseconds': trace.get('elapsedMilliseconds'),
                          'exitCode': trace.get('exitCode'), 'commandCount': len(commands),
                          'stderrBytes': stderr_bytes, 'stderrMode': trace.get('stderrMode'),
                          'timeout': trace.get('timeout'), 'watchdog': trace.get('watchdog')})
        verified = job['conclusion'] == 'success' and report.get('passed') is True and all(c['verifiedPassed'] for c in cases)
        if job['conclusion'] == 'success':
            require(verified and len(report['cases']) == 3
                    and report.get('installed') is True and report.get('uninstalled') is True
                    and report.get('verifiedFiles') == len(self.installer['files'])
                    and report.get('packageBytes') == self.installer['fileSize']
                    and report.get('binarySHA256') == self.payload['bin/axiom.exe']['sha256']
                    and str(report.get('architecture', '')).lower() in ('amd64', 'x86_64'),
                    'Successful diagnostic lacks complete same-MSI execution evidence')
        return {'runID': supplement['run']['id'], 'url': supplement['run']['html_url'],
                'conclusion': job['conclusion'], 'verifiedPassed': verified, 'report': report, 'cases': cases,
                'historicalBuild84CauseConfirmed': False,
                'scope': 'Original Build 84 review function on the same Build 85 MSI in a fresh native x64 runner. '
                         'Successful replay does not reproduce the lost failing process or establish its historical cause.'}

    def check_initial_arm_failure(self):
        summary = self.checks['arm']
        summary['backgroundPassed'] = False
        if 'arm' not in self.inputs:
            summary['evidenceStatus'] = 'No original Arm artifact was available'
            summary['acquisition'] = self.optional_evidence.get('arm')
            return
        folder = self.inputs['arm']
        try:
            report = load(regular(folder / 'installation.json'))
            summary['installation'] = report
            self.identity(report, 'Initial Arm installation', tree=True)
            require(report.get('sha256') == self.candidate['msiSha256'] and report.get('payload') == 'x64'
                    and str(report.get('osArchitecture', '')).lower() == 'arm64'
                    and report.get('installed') is True and report.get('verifiedFiles') == len(self.installer['files']),
                    'Initial Arm report lacks verified same-MSI installation')
            engine = load(regular(folder / 'installed/EngineResults.json'))
            studio = load(regular(folder / 'installed/StudioResults.json'))
            self.identity(engine, 'Initial Arm engine'); self.identity(studio, 'Initial Arm studio')
            require(engine.get('passed') is True and not engine.get('issues') and studio.get('passed') is True
                    and studio.get('sha256') == self.payload['bin/axiom.exe']['sha256']
                    and all(sha == self.payload['bin/' + name + '.exe']['sha256']
                            for name, sha in engine['binaries'].items()), 'Initial Arm background execution did not pass')
            review = self.check_review(folder)
            exports = load(regular(folder / 'installed/exports/Exports.json'))
            require(exports and any(item.get('pages', 0) > 1 for item in exports), 'Initial Arm PDF evidence is incomplete')
            for item in exports:
                path = folder / 'installed/exports' / safe_name(item['name'])
                if path.exists():
                    require(digest(path) == item['sha256'] and path.stat().st_size == item['bytes'],
                            'Initial Arm retained export bytes differ')
            summary.update(backgroundPassed=True, recognition=review, exports=exports,
                           backgroundScope='Installed shared-engine, studio, recognition and exports only; '
                                           'these receipts do not establish complete window interaction and Mac return.')
        except Exception as error:
            summary['evidenceValidationError'] = str(error)
        summary['screenshotUse'] = 'Original Arm screenshots are retained solely as failure evidence, not product screenshots.'

    def check_compatibility_sources(self, folder, control, *, arm_only=False):
        report = load(regular(folder / 'TestSources.json'))
        control_tree = self.command(['git', 'rev-parse', control + '^{tree}']).stdout.decode().strip()
        require(report.get('schemaVersion') == 1 and report.get('testedCommit') == self.commit
                and report.get('testedTree') == self.tree and report.get('controlCommit') == control
                and report.get('controlTree') == control_tree, 'Supplemental test source identity differs')
        paths = set()
        for item in report['files']:
            relative = PurePosixPath(item['path'])
            require(not relative.is_absolute() and '..' not in relative.parts and '\\' not in item['path'],
                    'Unsafe supplemental test source path')
            role = item['role']
            require(role in ('tested source', 'compatibility control'), 'Unknown supplemental source role')
            commit, prefix = (self.commit, 'tested') if role == 'tested source' else (control, 'control')
            key = (prefix, item['path'])
            require(key not in paths and item['commit'] == commit, 'Duplicate or unrelated supplemental source')
            paths.add(key)
            path = regular(folder / 'source' / prefix / relative)
            raw = path.read_bytes()
            committed = self.command(['git', 'show', commit + ':' + item['path']]).stdout
            require(hashlib.sha256(raw).hexdigest() == item['sha256'] and len(raw) == item['bytes'],
                    'Retained supplemental test source digest differs')
            if prefix == 'tested':
                require(raw == committed, 'Original compatibility test Git blob was modified')
            else:
                raw.decode('utf-8'); committed.decode('utf-8')
                require(raw.replace(b'\r\n', b'\n') == committed.replace(b'\r\n', b'\n')
                        and item.get('gitSHA256') == hashlib.sha256(committed).hexdigest(),
                        'Supplemental control script differs beyond checkout line endings')
        required = {('tested', 'Windows/Tests/' + name) for name in
                    ('Window.ps1', 'Interaction.ps1', 'WindowCapture.ps1', 'interop.py')}
        required |= {('control', '.github/scripts/' + name) for name in
                     ('VerifiedWindowCapture.ps1', 'InitializeHostedArmDesktop.ps1',
                      'run_windows_compatibility.ps1', 'prepare_windows_compatibility.py')}
        required.add(('control', '.github/workflows/windows-compatibility.yml'))
        if arm_only:
            required.add(('control', '.github/workflows/windows-arm-compatibility.yml'))
        require(required <= paths, 'Missing original compatibility tests or identified capture helper')
        return report

    def check_compatibility_captures(self, folder, desktop_path):
        captures = {}
        normalize = lambda path: str(path).replace('\\', '/').casefold()
        for directory in ('installed', 'installed/ui'):
            records = load(regular(folder / directory / 'Captures.json'))
            require(isinstance(records, list) and records, 'Missing accepted supplemental window captures')
            for record in records:
                name = safe_name(record['image'])
                require(name == record['name'] + '.png', 'Supplemental screenshot name differs')
                relative = directory + '/' + name
                image = regular(folder / relative)
                raw = image.read_bytes()
                require(relative not in captures and raw[:8] == b'\x89PNG\r\n\x1a\n'
                        and digest(image) == record['sha256'] and len(raw) == record['bytes']
                        and int.from_bytes(raw[16:20], 'big') == record['width'] > 0
                        and int.from_bytes(raw[20:24], 'big') == record['height'] > 0,
                        'Supplemental screenshot bytes or dimensions differ')
                target = record['window']
                require(target['pid'] > 0 and target['hwnd'] != 0
                        and normalize(target['path']) == normalize(desktop_path)
                        and all(record[side]['pid'] == target['pid'] and record[side]['hwnd'] != 0
                                and normalize(record[side]['path']) == normalize(desktop_path)
                                for side in ('foregroundBefore', 'foregroundAfter')),
                        'Supplemental screenshot was not captured with the installed app in the foreground')
                captures[relative] = record
            regular(folder / directory / 'foreground.ndjson')
        require({'installed/Intersections.png', 'installed/Dark.png', 'installed/Narrow.png',
                 'installed/ui/InkEditedReopened.png'} <= set(captures),
                'Supplemental Arm window evidence lacks the expected real installed views')
        return captures

    def check_compatibility(self, architecture, *, initial=False):
        mode = 'x64-return' if architecture == 'x64' else 'arm-ui-return'
        arm_only = architecture == 'arm' and not initial and self.candidate.get('armCompatibilityRunId') is not None
        supplement_key = 'arm-compatibility' if arm_only else 'compatibility'
        if supplement_key not in self.supplements:
            run_id = self.candidate['armCompatibilityRunId']
            return {'status': 'unavailable', 'conclusion': None, 'runID': run_id,
                    'url': f'https://github.com/{REPO}/actions/runs/{run_id}', 'verifiedPassed': False,
                    'evidenceStatus': 'Supplemental Arm-only run metadata could not be verified',
                    'acquisition': self.optional_evidence.get('arm-compatibility-run')}
        supplement = self.supplements[supplement_key]
        job = supplement['jobs'][mode]
        result = {'status': job['status'], 'conclusion': job['conclusion'], 'jobID': job['id'],
                  'runID': supplement['run']['id'], 'url': supplement['run']['html_url'],
                  'verifiedPassed': False}
        key = ('compatibility-arm' if arm_only else 'compatibility-arm-initial') if architecture == 'arm' else 'compatibility-x64'
        result['artifactKey'] = key
        if key not in self.inputs:
            result['evidenceStatus'] = 'No supplemental artifact was available at the recorded observation'
            result['acquisition'] = self.optional_evidence.get(key)
            return result
        folder = self.inputs[key]
        try:
            report = load(regular(folder / 'Compatibility.json'))
            result['report'] = report
            require(report.get('schemaVersion') == 1 and report.get('mode') == mode
                    and report.get('sourceRunId') == self.run_id and report.get('testedCommit') == self.commit
                    and report.get('testedTree') == self.tree
                    and report.get('controlCommit') == supplement['run']['head_sha']
                    and report.get('msi') == {'name': self.installer['name'],
                                            'sha256': self.candidate['msiSha256'], 'bytes': self.installer['fileSize']},
                    'Compatibility supplement refers to another MSI, test run or source')
            if job['status'] != 'completed' or job['conclusion'] != 'success':
                result['evidenceStatus'] = 'The supplemental job has not completed successfully; full verification is not claimed'
                return result
            require(load(regular(folder / 'installer.json')) == self.installer,
                    'Supplemental MSI payload manifest differs')
            source = self.check_compatibility_sources(folder, supplement['run']['head_sha'], arm_only=arm_only)
            require(report.get('controlTree') == source['controlTree']
                    and report.get('verifiedFiles') == len(self.installer['files'])
                    and all(report.get(name) is True for name in
                            ('installed', 'readbackPassed', 'uninstalled', 'documentsPreserved', 'passed')),
                    'Supplemental installation and readback did not complete')
            environment = report['environment']
            require(str(environment['osArchitecture']).lower() == ('x64' if architecture == 'x64' else 'arm64'),
                    'Supplemental actual host architecture differs')
            for name in ('Axiom.exe', 'bin/axiom.exe', 'bin/axiom-mcp.exe'):
                actual = report['installedBinaries'][name]
                require(actual['sha256'] == self.payload[name]['sha256'] and actual['bytes'] == self.payload[name]['size'],
                        'Supplemental installed binary differs from the same MSI')
            require('mac' in self.inputs and self.checks['mac']['conclusion'] == 'success',
                    'Supplemental return has no successful original Mac peer')
            original_mac = {p.relative_to(self.inputs['mac']).as_posix(): p
                            for p in self.inputs['mac'].rglob('*') if p.is_file()}
            copied_mac = {p.relative_to(folder / 'mac-return').as_posix(): p
                          for p in (folder / 'mac-return').rglob('*') if p.is_file()}
            require(set(original_mac) == set(copied_mac)
                    and all(digest(regular(path)) == digest(regular(copied_mac[name]))
                            for name, path in original_mac.items()), 'Supplemental job used different original Mac return files')
            binary_hashes = {name: self.payload['bin/' + name + '.exe']['sha256'] for name in ('axiom', 'axiom-mcp')}
            result['readback'] = self.check_readback(self.inputs['mac'], folder / 'windows-return',
                                                    build=self.candidate['build'], binaries=binary_hashes)
            # interop.py records its Python host, not the PE architecture of the
            # launched helpers. The exact helper hashes above establish x64.
            if architecture == 'x64':
                require(str(result['readback']['architecture']).lower() in ('amd64', 'x86_64'),
                        'Native x64 readback reported an unexpected Python host architecture')
            if architecture == 'arm':
                require('Windows 11' in environment['platform']
                        and report.get('windowPassed') is True and report.get('uiPassed') is True,
                        'Supplemental Arm window interaction did not pass')
                ui = load(regular(folder / 'installed/ui/UI.json'))
                require(ui.get('passed') is True and not ui.get('issues') and ui.get('events'),
                        'Supplemental Arm UI receipt is incomplete')
                require(digest(regular(folder / 'seed/InkEdited.axiom'))
                        == digest(regular(self.inputs['x64'] / 'installed/Interop/InkEdited.axiom')),
                        'Supplemental Arm UI opened a different reviewed-ink document')
                result['captures'] = self.check_compatibility_captures(folder, report['installedBinaries']['Axiom.exe']['path'])
                result['uiEvents'] = len(ui['events'])
            else:
                require(report.get('windowPassed') is None and report.get('uiPassed') is None,
                        'Native x64 return supplement unexpectedly claims another window test')
            result.update(verifiedPassed=True, testSources=source,
                          scope='Same installed MSI; native x64 Mac return only' if architecture == 'x64'
                          else 'Same x64 MSI on Windows 11 Arm emulation; desktop setup, real UI and Mac return only')
        except Exception as error:
            if architecture == 'x64':
                raise
            result['evidenceValidationError'] = str(error)
        return result

    def validate_inputs(self):
        self.stage('verify installer, source archives, installed windows and document evidence')
        package, x64 = self.inputs['package'], self.inputs['x64']
        self.installer = load(regular(package / 'reports/installer.json'))
        self.identity(self.installer, 'Installer', tree=True)
        require(load(regular(x64 / 'installer.json')) == self.installer, 'Artifact installer manifests differ')
        version = self.installer['version']
        require(all(version.get(k) == v for k, v in self.version_fields.items())
                and version['tag'] == self.tag and version['semver'] == self.semver,
                'MSI version differs from tested source')
        msi_name = f'Axiom-{self.semver}-Windows-x64-{self.candidate["build"]}.msi'
        require(self.installer['name'] == msi_name and self.installer['sha256'] == self.candidate['msiSha256'],
                'Wrong MSI selected')
        distribution = package / 'distribution'
        msi = regular(distribution / msi_name)
        require(digest(msi) == self.candidate['msiSha256'] and msi.stat().st_size == self.installer['fileSize'],
                'Downloaded MSI differs from the reviewed and installed bytes')
        source_name = msi_name[:-4] + '-MathSources.zip'
        sources = regular(distribution / source_name)
        require({p.name for p in distribution.iterdir()} == {msi_name, source_name, 'SHA256SUMS.txt'},
                'Unexpected distribution files')
        checksums = regular(distribution / 'SHA256SUMS.txt').read_text(encoding='utf-8-sig').splitlines()
        require(set(checksums) == {digest(msi) + '  ' + msi_name, digest(sources) + '  ' + source_name},
                'Original distribution checksums differ')
        self.source_archives = self.check_sources(sources)
        self.payload = {p['path']: p for p in self.installer['files']}
        require(len(self.payload) == len(self.installer['files']) and
                all(re.fullmatch('[0-9a-f]{64}', p['sha256']) for p in self.payload.values()),
                'Invalid installed file manifest')
        host = load(regular(x64 / 'host.json')); self.identity(host, 'Native x64 host', tree=True)
        require(str(host.get('architecture', '')).lower() == 'amd64' and host.get('interactive') is True,
                'Missing actual interactive native x64 host evidence')
        desktop = load(regular(x64 / 'desktop.json')); self.identity(desktop, 'Desktop build')
        require(desktop['hash'] == self.payload['Axiom.exe']['sha256'], 'Installed desktop differs from compiled window')
        recognition = load(regular(x64 / 'vision/Recognition.json')); self.identity(recognition, 'Uninstalled recognition')
        require(recognition.get('passed') is True and not recognition.get('failures'), 'Pre-install recognition failed')
        references = load(regular(x64 / 'reference/Results.json')); self.identity(references, 'Mathematical references')
        require(references.get('failed') == [] and references.get('results') and references.get('native')
                and references.get('nativeLibrarySHA256') == self.payload['bin/AxiomNative.dll']['sha256'],
                'Mathematical regression or its actual native library identity failed')
        self.checks = {'x64': {'host': host, **self.check_install(x64)},
                       'mac': {'conclusion': self.jobs['mac-reader']['conclusion']},
                       'arm': {'conclusion': self.jobs['windows11']['conclusion'], 'verifiedPassed': False}}
        review_traces = {}
        for label, relative in (
            ('legacyPipeProbe', 'installed/diagnostic-vision/review-probe/trace.json'),
            ('fileStderrControl', 'installed/vision/review/trace.json'),
        ):
            trace = load(regular(x64 / relative))
            first = trace['commands'][0]
            response = json.loads(first['rawResponse']) if first.get('rawResponse') else {}
            formula = response.get('result', {}).get('formula', {})
            review_traces[label] = {
                'source': relative, 'passed': trace.get('passed'), 'exitCode': trace.get('exitCode'),
                'elapsedMilliseconds': trace.get('elapsedMilliseconds'),
                'stderrBytes': trace.get('stderrBytes'), 'stderrResume': trace.get('stderrResume'),
                'recognizeMilliseconds': first.get('elapsedMilliseconds'),
                'modelLoadMilliseconds': formula.get('modelLoadMilliseconds'),
                'encoderMilliseconds': formula.get('encoderMilliseconds'),
            }
        self.checks['reviewDiagnostics'] = {
            'historicalBuild84CauseConfirmed': False,
            'scope': 'Passing this run does not identify the cause of the uninstrumented Build 84 timeout. '
                     'The original failure had no per-command response, stderr or process-state capture.',
            'traces': review_traces,
        }
        if self.jobs['mac-reader']['conclusion'] == 'success':
            mac = self.check_readback(x64 / 'installed/Interop', self.inputs['mac'], build=79)
            require(str(mac['architecture']).lower() == 'arm64', 'Mac peer was not the published ARM64 program')
            self.checks['mac']['readback'] = mac
        if self.jobs['windows11']['conclusion'] == 'success' and 'arm' in self.inputs:
            try:
                arm = self.inputs['arm']
                self.checks['arm'].update(self.check_install(arm, arm=True))
                if self.jobs['mac-reader']['conclusion'] == 'success':
                    require(self.checks['arm']['installation'].get('macReadback') is True,
                            'Windows did not reopen the actual Mac return documents')
                    binary_hashes = {name: self.payload['bin/' + name + '.exe']['sha256'] for name in ('axiom', 'axiom-mcp')}
                    self.checks['arm']['readback'] = self.check_readback(
                        self.inputs['mac'], arm / 'installed/windows-return', build=self.candidate['build'],
                        binaries=binary_hashes)
                self.checks['arm']['verifiedPassed'] = True
            except Exception as error:
                self.checks['arm']['evidenceValidationError'] = str(error)
        if not self.checks['arm']['verifiedPassed']:
            self.check_initial_arm_failure()
        self.checks['reviewDiagnostics']['supplementalReplay'] = self.check_review_diagnostic()
        compatibility = self.supplements['compatibility']
        self.checks['compatibility'] = {
            'runID': compatibility['run']['id'], 'url': compatibility['run']['html_url'],
            'observedAt': compatibility['observedAt'],
            'x64': self.check_compatibility('x64'), 'initialArm': self.check_compatibility('arm', initial=True),
            'arm': self.check_compatibility('arm'),
        }
        require(self.checks['compatibility']['x64']['verifiedPassed'],
                'Native x64 return of the actual Mac documents is not verified')
        save(self.receipts / 'VerifiedEvidence.json', self.checks)
        shutil.copyfile(msi, self.dist / msi_name)
        shutil.copyfile(sources, self.dist / source_name)

    def assemble(self):
        self.stage('assemble the installation guide, real screenshots and evidence archive')
        guide = regular(ROOT / 'Windows/Docs/Installation.md')
        require(guide.stat().st_size > 100, 'Missing reviewed installation instructions')
        shutil.copyfile(guide, self.dist / 'Axiom-Windows-Installation.md')
        screenshots = [
            ('installed/Intersections.png', 'Windows-x64-Light.png'),
            ('installed/Dark.png', 'Windows-x64-Dark.png'),
            ('installed/Narrow.png', 'Windows-x64-Narrow.png'),
            ('installed/ui/Exact.png', 'Windows-x64-Exact.png'),
            ('installed/ui/Waves.png', 'Windows-x64-3D.png'),
        ]
        reviewed = self.inputs['x64'] / 'installed/ui/InkEditedReopened.png'
        if reviewed.exists():
            screenshots.append(('installed/ui/InkEditedReopened.png', 'Windows-x64-InkEditedReopened.png'))
        self.screenshots = []
        for relative, name in screenshots:
            original = regular(self.inputs['x64'] / relative)
            require(original.read_bytes()[:8] == b'\x89PNG\r\n\x1a\n', 'Invalid installed-window screenshot')
            shutil.copyfile(original, self.dist / name)
            self.screenshots.append({'name': name, 'artifact': self.artifacts['x64']['name'],
                                     'source': relative, 'sha256': digest(original), 'environment': 'native x64'})
        supplemental_arm = self.checks['compatibility']['arm']
        if supplemental_arm['verifiedPassed']:
            arm_evidence_key = supplemental_arm['artifactKey']
            for relative, name in (
                ('installed/Intersections.png', 'Windows11-Arm-x64-Emulation.png'),
                ('installed/Dark.png', 'Windows11-Arm-x64-Emulation-Dark.png'),
                ('installed/Narrow.png', 'Windows11-Arm-x64-Emulation-Narrow.png'),
                ('installed/ui/InkEditedReopened.png', 'Windows11-Arm-x64-Emulation-InkEditedReopened.png'),
            ):
                original = regular(self.inputs[arm_evidence_key] / relative)
                accepted = supplemental_arm['captures'][relative]
                require(digest(original) == accepted['sha256'], 'Accepted Arm supplemental screenshot changed')
                shutil.copyfile(original, self.dist / name)
                self.screenshots.append({'name': name, 'artifact': self.artifacts[arm_evidence_key]['name'],
                                         'source': relative, 'sha256': digest(original),
                                         'environment': 'Windows 11 Arm, x64 emulation',
                                         'capture': accepted})
        elif self.checks['arm']['verifiedPassed']:
            original = regular(self.inputs['arm'] / 'installed/Intersections.png')
            name = 'Windows11-Arm-x64-Emulation.png'
            shutil.copyfile(original, self.dist / name)
            self.screenshots.append({'name': name, 'artifact': self.artifacts['arm']['name'],
                                     'source': 'installed/Intersections.png', 'sha256': digest(original),
                                     'environment': 'Windows 11 Arm, x64 emulation'})
        save(self.receipts / 'Screenshots.json', self.screenshots)
        evidence_path = self.dist / 'Axiom-Windows-Evidence.zip'
        evidence_files = {}
        with zipfile.ZipFile(evidence_path, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for key, label in (('x64', 'Windows-x64'), ('mac', 'Mac-Build79'), ('arm', 'Windows11-Arm-Initial'),
                               ('review-diagnostic', 'Review-Diagnostic'),
                               ('compatibility-x64', 'Windows-x64-MacReturn'),
                               ('compatibility-arm-initial', 'Windows11-Arm-Compatibility-Initial'),
                               ('compatibility-arm', 'Windows11-Arm-Supplement'),
                               ('historical', 'Historical')):
                if key not in self.inputs:
                    continue
                for path in sorted(self.inputs[key].rglob('*')):
                    if not path.is_file():
                        continue
                    regular(path)
                    name = label + '/' + path.relative_to(self.inputs[key]).as_posix()
                    archive.write(path, name)
                    evidence_files[name] = digest(path)
            for name in ('Candidate.json', 'WorkflowRun.json', 'Jobs.json', 'SourceIdentity.json',
                         'ArtifactMetadata.json', 'MacReleaseBefore.json', 'ReleaseHistory.json',
                         'VerifiedEvidence.json', 'Screenshots.json', 'SupplementalRuns.json', 'HistoricalEvidence.json',
                         'OptionalEvidence.json'):
                path = regular(self.receipts / name)
                archive.write(path, 'Publication/' + name)
                evidence_files['Publication/' + name] = digest(path)
            for path in sorted(self.job_log_paths):
                archive.write(path, 'Publication/JobLogs/' + path.name)
                evidence_files['Publication/JobLogs/' + path.name] = digest(path)
            archive.writestr('SHA256.json', json.dumps(evidence_files, sort_keys=True, indent=2)+'\n')
        with zipfile.ZipFile(evidence_path) as archive:
            for name, expected in evidence_files.items():
                with archive.open(name) as stream:
                    require(hashlib.file_digest(stream, 'sha256').hexdigest() == expected, 'Evidence archive verification failed')
        payloads = self.file_records()
        self.manifest = {
            'schemaVersion': 1, 'platform': 'windows', 'architecture': 'x64', 'channel': 'beta',
            'prerelease': True, 'makeLatest': False,
            'tag': self.tag, 'title': self.candidate['name'], 'release': self.semver,
            'build': self.candidate['build'], 'commit': self.commit, 'tree': self.tree,
            'publicationControlCommit': self.publication_commit,
            'testRun': {'id': self.run_id, 'url': self.run['html_url'], 'attempt': self.run['run_attempt'],
                        'conclusion': self.run['conclusion']},
            'jobs': {key: {k: job.get(k) for k in ('id', 'name', 'html_url', 'conclusion', 'runner_name', 'labels')}
                     for key, job in self.jobs.items()},
            'supplementalRuns': {
                key: {'run': {field: value['run'].get(field) for field in
                               ('id', 'html_url', 'head_sha', 'path', 'status', 'conclusion', 'run_attempt')},
                      'observedAt': value['observedAt'],
                      'jobs': {name: {field: job.get(field) for field in
                                      ('id', 'name', 'html_url', 'status', 'conclusion', 'runner_name', 'labels')}
                               for name, job in value['jobs'].items()}, 'logs': value['logs']}
                for key, value in self.supplements.items()},
            'installer': self.installer, 'validation': self.checks, 'screenshots': self.screenshots,
            'historicalEvidence': self.history_evidence,
            'optionalEvidence': self.optional_evidence,
            'nativeLibrarySources': self.source_archives, 'files': payloads,
            'scope': 'The MSI is copied byte for byte from the completed native x64 test run. '
                     'Windows 11 Arm results describe emulation only. No Razer Blade or other physical Windows 11 x64 test is claimed.',
        }
        save(self.dist / 'BuildManifest.json', self.manifest)
        records = self.file_records()
        (self.dist / 'SHA256SUMS.txt').write_text(
            ''.join(x['sha256'] + '  ' + x['name'] + '\n' for x in records), encoding='utf-8')
        self.assets = self.file_records()
        save(self.receipts / 'PreparedAssets.json', self.assets)
        self.notes = self.release_notes()
        (self.receipts / 'ReleaseNotes.md').write_text(self.notes, encoding='utf-8')
        self.stage('prepared and verified', assets=self.assets)

    def file_records(self):
        return [{'name': safe_name(p.name), 'bytes': regular(p).stat().st_size, 'sha256': digest(p)}
                for p in sorted(self.dist.iterdir())]

    def release_notes(self):
        x64 = self.checks['x64']['installation']
        base = f'https://github.com/{REPO}/releases/download/{self.tag}/'
        lines = [f'# {self.candidate["name"]}', '',
                 '这是原生 Windows x64 预发行版。MSI 包含 WinUI 3 桌面、共享数学内核、CLI/MCP 和本地公式识别模型。',
                 f'安装包直接来自已完成的[验证运行]({self.run["html_url"]})，发布时没有重新构建或修改 MSI。',
                 f'标签指向实际测试提交 [{self.commit[:12]}](https://github.com/{REPO}/commit/{self.commit})。',
                 '', '## 下载', '']
        lines.extend(f'- [{a["name"]}]({base}{a["name"]}) — {a["bytes"]:,} bytes' for a in self.assets)
        lines += ['', 'MSI SHA256：', '', self.candidate['msiSha256'], '',
                  '## 本次实际验证', '',
                  f'- 原生 x64：{x64["platform"]}，版本 {x64["version"]}，OS 架构 {x64["osArchitecture"]}。'
                  f'实际安装后核对 {x64["verifiedFiles"]} 个文件，窗口、编辑保存重开、PNG/多页 PDF 和卸载通过。',
                  '- 原笔迹识别为 2/3；明确确认将分母改为 4 后得到精确 1/2，保存重开仍保留原笔迹、原始结果和校正记录。']
        lines.append('- Build 84 的历史 review 超时没有留下失败进程的逐命令证据，本轮没有重现；'
                     '当前通过不等于已证实该次失败的具体根因，也不能据此认定是 stderr 背压。'
                     '本轮的命令、原始 JSON、耗时、退出码与 stderr 均随证据交付。')
        diagnostic = self.checks['reviewDiagnostics']['supplementalReplay']
        if diagnostic['verifiedPassed']:
            timings = ' / '.join(f'{case["elapsedMilliseconds"] / 1000:.3f}' for case in diagnostic['cases'])
            stderr = ' / '.join(str(case['stderrBytes']) for case in diagnostic['cases'])
            lines.append(f'- [补充 review 诊断]({diagnostic["url"]})：用同一 MSI 在新的 x64 宿主保留原 Build 84 '
                         f'函数、八条请求和 200 秒保护运行两次，再运行当前流程；三组分别用时 {timings} 秒，'
                         f'stderr 为 {stderr} bytes，均正常退出。诊断没有使用已丢失的 Build 84 失败进程。')
        else:
            lines.append(f'- [补充 review 诊断]({diagnostic["url"]})实际结论为 {diagnostic["conclusion"]}；'
                         '请阅读独立的原始诊断报告，本次不据此推断历史失败根因。')
        unavailable = [key for key, value in self.history_evidence['workflowFailures'].items()
                       if not value['logAvailable']]
        lines.append('- 历史证据：四份仓库诊断记录与历史运行的来源、摘要和获取结果保存在 Evidence ZIP 的 Historical 目录。' +
                     ('Build 84 原始 review 失败及首次 Build 85 通道检查失败的完整 job 日志已核对来源后归档。'
                      if not unavailable else '以下历史日志未能完整获取：' + '、'.join(unavailable) +
                      '；具体原因保存在 Historical/Sources.json，没有用摘录替代原日志。'))
        offline = x64.get('offline', {})
        lines.append('- 安装后的联网隔离：' + (
            '安装目录下的窗口、桌面会话、识别与导出在三个程序出站阻断规则启用期间完成；'
            '重定位到临时中文目录的 CLI/MCP 测试另记，不受这些路径规则覆盖。临时规则已清除。'
            if offline.get('status') == 'enforced' and offline.get('checksPassed') is True
            and offline.get('cleanup') == 'removed'
            else '该运行未建立有效的程序联网隔离证据；请阅读随附原始记录和安装说明。'))
        mac = self.checks['mac']
        if mac['conclusion'] == 'success':
            read = mac['readback']
            lines.append(f'- Mac：已发布的 Build 79 在 {read["system"]} / {read["architecture"]} 上用 CLI 和 MCP '
                         f'读写 {len(read["documents"])} 份 Windows 保存的文档。')
        else:
            lines.append(f'- Mac 文档接收作业实际结论：{mac["conclusion"]}；本次不宣称 Mac 互通通过。')
        compatibility = self.checks['compatibility']
        native_return = compatibility['x64']
        lines.append(f'- [Mac → 原生 Windows x64 回程]({compatibility["url"]})：同一 MSI 安装后的实际 CLI/MCP '
                     f'在 {native_return["report"]["environment"]["platform"]} '
                     f'{native_return["report"]["environment"]["version"]} 上读取、保存、编辑并重开 '
                     f'{len(native_return["readback"]["documents"])} 份本次 Mac 回写原件，输入与输出摘要、'
                     '原笔迹和校正记录均核对通过；随后卸载并保留文档。')
        arm = self.checks['arm']
        if arm['verifiedPassed']:
            installed = arm['installation']
            lines.append(f'- Windows 11 Arm：{installed["platform"]} {installed["version"]}，'
                         f'{installed["osArchitecture"]} 宿主通过 x64 兼容运行测试同一 MSI。此项不是原生 x64 实机验证。')
            if 'readback' in arm:
                lines.append(f'- Mac → Windows 回写：同一 x64 安装包重新读取并保存 '
                             f'{len(arm["readback"]["documents"])} 份 Mac 回写件，原笔迹和校正记录保留。')
        else:
            lines.append(f'- 首次 Windows 11 Arm 作业实际结论：{arm["conclusion"]}。' +
                         ('同一 MSI 的后台共享引擎、桌面会话、识别与导出检查通过，完整窗口与 Mac 回程未通过本次证据核验；'
                          if arm.get('backgroundPassed') else '尚未获得完整可验证的兼容证据；') +
                         '原始失败证据及其获取状态列在 Evidence ZIP 中，该批截图不作为产品截图发布。')
        arm_return = compatibility['arm']
        if self.candidate.get('armCompatibilityRunId') is not None:
            initial = compatibility['initialArm']
            conclusion = initial['conclusion'] if initial['conclusion'] is not None else '尚无终态'
            lines.append(f'- [较早的 Arm 兼容补作业]({initial["url"]})实际状态为 {initial["status"]} / {conclusion}。'
                         '其原始失败报告及获取状态独立保留；后续复验不会改写这次结果。')
        if arm_return['verifiedPassed']:
            environment = arm_return['report']['environment']
            lines.append(f'- [补充 Windows 11 Arm 复验]({arm_return["url"]})：{environment["platform"]} '
                         f'{environment["version"]} / {environment["osArchitecture"]} 上通过 x64 兼容运行同一 MSI，'
                         f'完成桌面初始化、真实窗口交互及 {len(arm_return["readback"]["documents"])} 份 Mac 回程文档读写。'
                         '单独提供的 Arm 原图有截图前后的窗口进程与前台归属记录；此项不是原生 x64 实机验证。')
        else:
            conclusion = arm_return['conclusion'] if arm_return['conclusion'] is not None else '尚无终态'
            lines.append(f'- [补充 Windows 11 Arm 复验]({arm_return["url"]})在发布准备时的实际状态为 '
                         f'{arm_return["status"]} / {conclusion}；完整 UI 与 Mac 回程尚未得到完整成功证据。'
                         '该结果不改变首次 Arm 失败记录，也不替代原生 x64 验证。')
        lines += ['', '## 签名与已知边界', '',
                  f'- MSI Authenticode：{x64["msiSignature"]["status"]}；'
                  f'Axiom.exe Authenticode：{x64["desktopSignature"]["status"]}。签名详细结果在 BuildManifest.json。',
                  '- 尚未在用户的雷蛇灵刃 Windows 11 x64 实机验证；CI 宿主与设备体验要分别看待。',
                  '- PDF 按页保存为无损位图，公式和正文不能直接选择；可编辑原稿请保留 .axiom。',
                  '- 数学识别须由用户核对。现有固定样本的结果不代表整体识别准确率；普通文字识别受 Windows 语言包影响。',
                  '- 原图是安装后窗口的真实捕获，全部原图、输入文档、逐命令响应和失败/诊断记录在 Evidence ZIP 中。',
                  f'- [安装、卸载、校验和完整已知问题]({base}Axiom-Windows-Installation.md)。',
                  '', f'现有 Mac [{MAC_TAG}](https://github.com/{REPO}/releases/tag/{MAC_TAG}) 的标签和四个文件保持独立。',
                  '此发布标记为预发行版，并使用 latest=false。', '']
        return '\n'.join(lines)

    def publish(self):
        self.stage('final immutable-release checks')
        self.reject_existing()
        require(self.mac_snapshot() == self.mac_before, 'Mac release changed while preparing Windows assets')
        require(self.file_records() == self.assets, 'Prepared assets changed before publication')
        self.stage('create the new Windows tag once', tagCreationAttempted=True)
        # Creating a ref is atomic and fails if somebody created the name after
        # the read-only check. Never update a ref or retry an uncertain write.
        tag_result = self.command(['gh', 'api', '--method', 'POST', f'repos/{REPO}/git/refs',
                                   '-f', 'ref=refs/tags/' + self.tag, '-f', 'sha=' + self.commit])
        save(self.receipts / 'CreatedTag.json', json.loads(tag_result.stdout))
        require(self.tag_target(self.tag) == self.commit, 'New Windows tag does not point to tested source')
        require(self.api(f'repos/{REPO}/releases/tags/{self.tag}', optional=True) is None,
                'A release appeared during tag creation. It will not be changed.')
        self.stage('create the new Windows release once', tagCreated=True, publicationAttempted=True)
        # No update, delete, upload --clobber, edit or force-push command exists.
        self.command(['gh', 'release', 'create', self.tag,
                      *[self.dist / x['name'] for x in self.assets],
                      '--repo', REPO, '--title', self.candidate['name'],
                      '--notes-file', self.receipts / 'ReleaseNotes.md',
                      '--target', self.commit, '--verify-tag', '--prerelease', '--latest=false'], timeout=1200)
        self.stage('verify public release identity', published=True)
        release = self.api(f'repos/{REPO}/releases/tags/{self.tag}')
        require(self.tag_target(self.tag) == self.commit and release['tag_name'] == self.tag
                and release['name'] == self.candidate['name'] and release['draft'] is False
                and release['prerelease'] is True and release.get('body', '').replace('\r\n', '\n').strip() == self.notes.strip(),
                'Published release identity or notes differ')
        expected = {x['name']: x for x in self.assets}
        require(len(release['assets']) == len(expected) and {x['name'] for x in release['assets']} == set(expected),
                'Published asset list is incomplete or unexpected')
        save(self.receipts / 'PublishedMetadata.json', release)
        self.stage('anonymously download every public asset and hash its full contents')
        downloads = []
        save(self.receipts / 'PublicDownloads.json', {'passed': False, 'files': downloads})
        for asset in release['assets']:
            item = expected[asset['name']]
            url = f'https://github.com/{REPO}/releases/download/{self.tag}/{item["name"]}'
            require(asset['browser_download_url'] == url and asset['state'] == 'uploaded'
                    and asset['size'] == item['bytes'], 'Published asset metadata differs')
            if asset.get('digest') is not None:
                require(asset['digest'] == 'sha256:' + item['sha256'], 'Published API digest differs')
            destination = self.output / 'public' / item['name']
            destination.parent.mkdir(parents=True, exist_ok=True)
            before = time.monotonic()
            request = Request(url, headers={'User-Agent': 'Axiom-public-Windows-download-check'})
            # No token, authorization header, gh download or authenticated cookie.
            with urlopen(request, timeout=180) as response, destination.open('xb') as stream:
                require(response.status == 200 and response.geturl().startswith('https://'),
                        'Anonymous HTTPS download is unavailable')
                while data := response.read(1024*1024):
                    require(time.monotonic()-before < 900, 'Public download exceeded its deadline')
                    stream.write(data)
            actual = digest(destination)
            require(actual == item['sha256'] and destination.stat().st_size == item['bytes'],
                    'Full public download differs from the tested asset: ' + item['name'])
            downloads.append({**item, 'url': url, 'assetID': asset['id'], 'anonymous': True,
                              'verifiedSHA256': actual, 'seconds': round(time.monotonic()-before, 3)})
            save(self.receipts / 'PublicDownloads.json', {'passed': False, 'files': downloads})
        after = self.mac_snapshot()
        save(self.receipts / 'MacReleaseAfter.json', after)
        require(after == self.mac_before, 'Protected Mac tag or asset identity changed during publication')
        save(self.receipts / 'PublicDownloads.json',
             {'passed': True, 'release': release['html_url'], 'commit': self.commit, 'files': downloads,
              'macReleaseUnchanged': True})
        self.stage('published and verified', publicDownloadsVerified=True, macReleaseUnchanged=True,
                   release=release['html_url'], finishedAt=datetime.now(timezone.utc).isoformat())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate', type=Path, default=ROOT / '.github/windows-release.json')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/windows-publish')
    parser.add_argument('--publish', action='store_true', help='Create one new release after all read-only checks')
    args = parser.parse_args()
    publication = None
    try:
        publication = Publisher(args.candidate.resolve(), args.output.resolve())
        publication.identify()
        publication.download_inputs()
        publication.validate_inputs()
        publication.assemble()
        if args.publish:
            publication.publish()
        else:
            print('Prepared only. No GitHub release or tag was created.', flush=True)
    except Exception as error:
        receipt = args.output.resolve() / 'receipts/Failure.json'
        save(receipt, {'error': str(error), 'at': datetime.now(timezone.utc).isoformat(),
                       'publication': publication.record if publication is not None else None,
                       'action': 'Stopped. Never retry by deleting, replacing, editing or force-moving an existing release/tag.'})
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
