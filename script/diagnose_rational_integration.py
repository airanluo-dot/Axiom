#!/usr/bin/env python3
"""Diagnose incomplete fixed integration batches without supplying any reference answers."""
import argparse
import json
from pathlib import Path
import platform
import shlex
import subprocess

from test_exact_geometry_reference import digest, run, decoded_lines
from test_formula_context_reference import git_metadata
from test_rational_partial_fractions_reference import FIXTURE
from version import ROOT


def replay(binary, protocol, stage, log, directory):
    # Only a fixed executable and an original batch from the same run may
    # enter the debugger. Never execute a command supplied inside a receipt.
    command = [binary / 'axiom', 'serve'] if protocol == 'CLI' else [binary / 'axiom-mcp']
    content = log['stdin']
    requests = [json.loads(line) for line in content.splitlines()]
    operations = {'integrate', 'differentiate', 'evaluate'}
    for item in requests:
        if protocol == 'MCP':
            if item['method'] in ('initialize', 'notifications/initialized'):
                continue
            if item['method'] != 'tools/call' or item['params']['name'] not in operations:
                raise ValueError('Unexpected MCP operation')
        elif item['operation'] not in operations:
            raise ValueError('Unexpected CLI operation')
    replies, issues = decoded_lines(log, protocol)
    expected = len(log['requestIDs']) + int(protocol == 'MCP')
    details = {'stage': stage, 'protocol': protocol, 'exitCode': log.get('exitCode'),
               'expectedReplies': expected, 'decodedReplies': len(replies), 'issues': issues,
               'stdoutCharacters': len(log['stdout']), 'stderrCharacters': len(log['stderr'])}
    if not issues and len(replies) == expected:
        return details
    stage_dir = directory / (protocol + '-' + stage)
    stage_dir.mkdir()
    source = stage_dir / 'batch.jsonl'
    source.write_text(content)
    if protocol == 'CLI':
        # CLI serializes operations. Recover the complete prefix even if the
        # process stopped while writing a JSON record.
        complete = 0
        for line in log['stdout'].splitlines():
            try:
                json.loads(line)
            except ValueError:
                break
            complete += 1
        details['completePrefix'] = complete
        if complete < len(log['requestIDs']):
            details['firstUnansweredID'] = log['requestIDs'][complete]
            isolated = content.splitlines()[complete] + '\n'
            single = run(command, isolated)
            (stage_dir / 'single.json').write_text(json.dumps(single, indent=2) + '\n')
            details['singleExitCode'] = single.get('exitCode')
            details['singleReplyCount'] = len(decoded_lines(single, protocol)[0])
    repeated = run(command, content)
    (stage_dir / 'repeated.json').write_text(json.dumps(repeated, indent=2) + '\n')
    details['repeatExitCode'] = repeated.get('exitCode')
    details['repeatReplyCount'] = len(decoded_lines(repeated, protocol)[0])
    if platform.system() == 'Darwin' and any(isinstance(code, int) and code < 0 for code in
        [details['exitCode'], details['repeatExitCode'], details.get('singleExitCode')]):
        launch = 'process launch -i ' + shlex.quote(str(source)) + ' -o ' + shlex.quote(str(stage_dir / 'stdout')) + ' -e ' + shlex.quote(str(stage_dir / 'stderr'))
        debugger = ['/usr/bin/xcrun', 'lldb', '--batch', '--no-lldbinit',
                    '-o', 'settings set target.disable-aslr false', '-o', launch,
                    '-k', 'thread backtrace all -c 120', '-k', 'image list -o -f', '--', *map(str, command)]
        with (stage_dir / 'lldb.log').open('w') as stream:
            try:
                details['debuggerExitCode'] = subprocess.run(debugger, cwd=ROOT, stdout=stream,
                    stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, timeout=180).returncode
            except subprocess.TimeoutExpired:
                details['debuggerTimedOut'] = True
    return details


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, required=True)
    parser.add_argument('--receipt', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    binary = args.binary_dir.resolve()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    data = json.loads(args.receipt.read_text())
    if (data['sourceCommit'] != git_metadata('rev-parse', 'HEAD') or data['fixtureSHA256'] != digest(FIXTURE)
            or data['binarySHA256'] != {n: digest(binary / n) for n in ('axiom', 'axiom-mcp')}):
        raise ValueError('Receipt and current input identities differ')
    result = {'commit': data['sourceCommit'], 'sourceFingerprint': data['sourceFingerprint'],
              'receiptSHA256': digest(args.receipt), 'originalPassed': data['passed'], 'batches': []}
    for protocol in ('CLI', 'MCP'):
        for stage in ('integrate', 'differentiateReturnedPrimitive', 'evaluateReturnedExpressions'):
            log = data.get('transcripts', {}).get(protocol, {}).get(stage)
            if log is None:
                continue
            details = replay(binary, protocol, stage, log, output)
            result['batches'].append(details)
            print(json.dumps(details), flush=True)
            (output / 'Stages.json').write_text(json.dumps(result, indent=2) + '\n')
    # A diagnostic retry never turns an earlier failed check into success.
    return int(not data['passed'] or len(result['batches']) != 6)


if __name__ == '__main__':
    raise SystemExit(main())
