#!/usr/bin/env python3
"""Verify the retained, unmodified macOS raster artifact offline and copy it to CI evidence."""
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from check_native_raster_xunit import inspect

ROOT = Path(__file__).resolve().parents[1]
RUN = 52917415544
ARTIFACT = 18309832266
EXPECTED_SHA256 = "2a8abd186672ded8875e8623d70d9debe9d4a7b8dd5b3b540639a068ffe231b2"
HEAD = "bb3dc585614c22c0341169167431c915c8ed932b"
PREFIX = "artifacts/native-raster-focus/"


def require(value, message):
    if not value:
        raise ValueError(message)


def main():
    source = ROOT/"Docs/Evidence/NativeRaster-bb3dc585.zip"
    raw = source.read_bytes()
    checksum = hashlib.sha256(raw).hexdigest()
    metadata = json.loads(source.with_name(source.stem+"-Results.json").read_text())
    require(len(raw) == 33651 and checksum == EXPECTED_SHA256 and
            metadata['artifact']['digest'] == 'sha256:'+checksum, "Original archive bytes changed")
    require(metadata['run'] == RUN and metadata['artifact']['id'] == ARTIFACT and
            metadata['conclusion'] == 'success' and metadata['artifact']['workflow_run']['head_sha'] == HEAD,
            "Unexpected recorded run")
    with ZipFile(source) as archive:
        result = json.loads(archive.read(PREFIX+'Results.json'))
        require(result == metadata['result'] and result['passed'] and result['sourceCommit'] == HEAD,
                'The recorded result differs from the raw archive')
        hosts = [json.loads(archive.read(path)) for path in archive.namelist()
                 if path.startswith('artifacts/native-test-host/') and path.endswith('/Results.json')]
        require(len(hosts) == 1 and hosts[0]['identifiedHostActuallyUsed'] and
                hosts[0]['sourceCommit'] == HEAD and hosts[0]['exitCode'] == 0, 'No successful identified host')
        with TemporaryDirectory() as work:
            xml = Path(work)/'raster.xml'
            xml.write_bytes(archive.read(PREFIX+'raster-tests-swift-testing.xml'))
            gate = inspect(xml)
        require(gate['passed'] and gate['sha256'] == metadata['completedCaseGate']['sha256'],
                'Completed isolated test evidence changed')
        require(len(result['filesSHA256']) == 4, 'Missing an original output')
        for name, expected in result['filesSHA256'].items():
            require(hashlib.sha256(archive.read(PREFIX+'output/'+name)).hexdigest() == expected,
                    'Mismatched raster output '+name)
        drawing = json.loads(archive.read(PREFIX+'fixtures/handwriting-fraction.strokes.json'))
        samples = {(s['id'], i, p['x'], p['y']) for s in drawing['strokes'] for i,p in enumerate(s['points'])}
        points = json.loads(archive.read(PREFIX+'output/handwriting-raster-isolated.pixel-registration.json'))
        registered = {(p['strokeID'],p['pointIndex'],p['x'],p['y']) for p in points if p['originalLocationHasInk']}
        require(len(points) == len(samples) == 27 and samples == registered, 'Original samples and raster registration differ')
    output = ROOT/'artifacts/matrix-boundary'/source.name
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(raw)
    print(json.dumps({'sourceRun':RUN,'sourceCommit':HEAD,'artifact':ARTIFACT,'bytes':len(raw),
        'sha256':checksum,'verifiedOriginalLocations':len(registered),'nativeExecutionNow':False,'passed':True}))


if __name__ == '__main__':
    main()
