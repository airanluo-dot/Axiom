#!/usr/bin/env python3
"""Check the actual C99 bridge and, optionally, the built CLI/MCP. Never builds Swift."""
import argparse
import ctypes
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import shlex
import subprocess
import sys

from release_gate import source_fingerprint
from test_precision_reference import git_metadata

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/ComplexHyperbolic.json'
OPERATIONS = ['sinh', 'cosh', 'tanh', 'sech', 'csch', 'coth',
              'asinh', 'acosh', 'atanh', 'asech', 'acsch', 'acoth']


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def component_matches(actual, expected, ulps):
    return (math.isfinite(actual) and
            (actual == 0 if expected == 0 else
             actual != 0 and abs(actual - expected) <= ulps * math.ulp(expected)))


def expected_components(case, real, imaginary):
    return all(component_matches(actual, float(case['expected'][key]), case['ulpTolerance'])
               for key, actual in [('real', real), ('imaginary', imaginary)])


def check_tool(case, value, error):
    if 'expectedError' in case:
        return error is not None and error.get('code') == case['expectedError']
    if error is not None:
        return False
    components = value.get('value', {}).get('complex', {}).get('_0', {})
    return (value.get('exact') is False and 'real' in components and 'imaginary' in components and
            expected_components(case, components['real'], components['imaginary']))


def run_record(command, **kwargs):
    process = subprocess.run(command, capture_output=True, text=True, timeout=120, **kwargs)
    return {'command': [str(item) for item in command], 'exitCode': process.returncode,
            'stdout': process.stdout, 'stderr': process.stderr}


def native_checks(cases, receipt, directory):
    darwin = platform.system() == 'Darwin'
    binary = directory / ('libAxiomComplexTests.dylib' if darwin else 'libAxiomComplexTests.so')
    # A scalar-ABI probe of the unmodified platform functions records the first
    # numerical layer independently from Axiom's range-reduction adapters. This
    # is developer diagnostics only; it is not compiled into any product target.
    probe = directory / 'PlatformComplexProbe.c'
    probe.write_text('''#include <complex.h>
#include <string.h>
void axiom_platform_complex_probe(int operation, double x, double y,
                                 double *real, double *imaginary) {
    const double components[2] = {x, y};
    double complex z, result;
    _Static_assert(sizeof(z) == sizeof(components), "C complex representation");
    memcpy(&z, components, sizeof(z));
    switch (operation) {
    case 0: result = csinh(z); break;
    case 1: result = ccosh(z); break;
    case 2: result = ctanh(z); break;
    case 6: result = casinh(z); break;
    case 7: result = cacosh(z); break;
    default: result = catanh(z); break;
    }
    *real = creal(result); *imaginary = cimag(result);
}
''')
    compiler = shlex.split(os.environ.get('CC', 'clang' if darwin else 'cc'))
    command = compiler + ['-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC',
                          '-dynamiclib' if darwin else '-shared',
                          str(ROOT / 'Sources/CNativeMath/Complex.c'),
                          str(probe),
                          '-I' + str(ROOT / 'Sources/CNativeMath/include'), '-o', str(binary)]
    if not darwin:
        command += ['-lm']
    receipt['nativeBuild'] = run_record(command, cwd=ROOT)
    if receipt['nativeBuild']['exitCode']:
        raise RuntimeError('The actual C complex bridge did not compile')
    receipt['compiler'] = run_record(compiler + ['--version'], cwd=ROOT)
    receipt['nativeBinarySHA256'] = digest(binary)
    receipt['nativeSourceSHA256'] = digest(ROOT / 'Sources/CNativeMath/Complex.c')
    receipt['nativeHeaderSHA256'] = digest(ROOT / 'Sources/CNativeMath/include/AxiomComplex.h')
    receipt['platformProbeSourceSHA256'] = digest(probe)
    receipt['nativeUndefinedSymbols'] = run_record(['nm', '-u', str(binary)], cwd=ROOT)
    receipt['nativeLinkage'] = run_record(['otool', '-L', str(binary)] if darwin else ['ldd', str(binary)], cwd=ROOT)
    symbols = receipt['nativeUndefinedSymbols']['stdout']
    if receipt['nativeUndefinedSymbols']['exitCode'] or receipt['nativeLinkage']['exitCode']:
        raise RuntimeError('Could not inspect actual native linkage')
    if any(name not in symbols for name in ['csinh', 'ccosh', 'ctanh', 'casinh', 'cacosh', 'catanh']):
        raise RuntimeError('The actual native binary is missing a required platform complex call')
    library = ctypes.CDLL(str(binary))
    library.axiom_complex_backend.restype = ctypes.c_char_p
    receipt['nativeBackend'] = library.axiom_complex_backend().decode()
    call = library.axiom_complex_hyperbolic
    address = ctypes.POINTER(ctypes.c_double)
    call.argtypes = [ctypes.c_int, ctypes.c_double, ctypes.c_double, address, address]
    call.restype = ctypes.c_int
    direct = library.axiom_platform_complex_probe
    direct.argtypes, direct.restype = call.argtypes, None
    rows = []
    for case in cases:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        status = call(OPERATIONS.index(case['function']), float(case['input']['real']),
                      float(case['input']['imaginary']), ctypes.byref(real), ctypes.byref(imaginary))
        if 'expectedError' in case:
            expected_status = {'division_by_zero': 2, 'domain_error': 2, 'unsupported_operation': 3}[case['expectedError']]
            passed = status == expected_status and real.value == 0 and imaginary.value == 0
        else:
            passed = status == 0 and expected_components(case, real.value, imaginary.value)
        row = {'id': case['id'], 'input': case['input'], 'status': status,
               'real': real.value, 'imaginary': imaginary.value,
               'realHex': real.value.hex(), 'imaginaryHex': imaginary.value.hex(), 'passed': passed}
        if case['function'] in ['sinh', 'cosh', 'tanh', 'asinh', 'acosh', 'atanh'] and 'expected' in case:
            direct_real, direct_imaginary = ctypes.c_double(), ctypes.c_double()
            direct(OPERATIONS.index(case['function']), float(case['input']['real']),
                   float(case['input']['imaginary']), ctypes.byref(direct_real), ctypes.byref(direct_imaginary))
            row['unmodifiedPlatform'] = {
                'realHex': direct_real.value.hex(), 'imaginaryHex': direct_imaginary.value.hex(),
                'matchesReference': expected_components(case, direct_real.value, direct_imaginary.value)}
        rows.append(row)
    controls = []
    for operation, x, y in [(1, math.inf, 1), (1, 1, math.nan), (1, -math.inf, 0), (999, 1, 1)]:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        status = call(operation, x, y, ctypes.byref(real), ctypes.byref(imaginary))
        controls.append({'operation': operation, 'input': [str(x), str(y)], 'status': status,
                         'passed': status == (7 if operation == 999 else 2) and real.value == 0 and imaginary.value == 0})
    for missing in ['real', 'imaginary', 'same-address']:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        first = None if missing == 'real' else ctypes.byref(real)
        second = None if missing == 'imaginary' else ctypes.byref(real if missing == 'same-address' else imaginary)
        status = call(1, 1, 1, first, second)
        controls.append({'outputControl': missing, 'status': status, 'passed': status == 1})
    for operation in [0, 2, 6, 8]:
        real, imaginary = ctypes.c_double(), ctypes.c_double()
        status = call(operation, -0.0, -0.0, ctypes.byref(real), ctypes.byref(imaginary))
        controls.append({'signedZeroOperation': OPERATIONS[operation], 'status': status,
                         'real': str(real.value), 'imaginary': str(imaginary.value),
                         'passed': status == 0 and real.value == 0 and imaginary.value == 0 and
                         math.copysign(1, real.value) == -1 and math.copysign(1, imaginary.value) == -1})
    receipt['nativeResults'] = rows
    receipt['nativeControls'] = controls
    receipt['nativeCaseCount'] = len(rows)
    receipt['nativeControlCount'] = len(controls)
    receipt['nativePassed'] = sum(row['passed'] for row in rows)
    receipt['nativeControlsPassed'] = sum(row['passed'] for row in controls)
    return all(row['passed'] for row in rows + controls)


def tool_checks(cases, receipt, binary_dir):
    cases = [case for case in cases if 'expression' in case]
    cli_binary, mcp_binary = binary_dir / 'axiom', binary_dir / 'axiom-mcp'
    receipt['cliBinarySHA256'], receipt['mcpBinarySHA256'] = digest(cli_binary), digest(mcp_binary)
    receipt['version'] = json.loads(subprocess.check_output([str(cli_binary), '--version'], text=True))
    requests = [{'operation': 'evaluate', 'arguments': {'expression': case['expression']}} for case in cases]
    receipt['cliRequests'] = requests
    cli = run_record([str(cli_binary), 'serve'], cwd=ROOT,
                     input=''.join(json.dumps(request) + '\n' for request in requests))
    receipt['cliTranscript'] = cli
    if cli['exitCode'] or cli['stderr'].strip():
        raise RuntimeError('Actual CLI returned an unsuccessful or noisy transcript')
    cli_replies = [json.loads(line) for line in cli['stdout'].splitlines()]
    if len(cli_replies) != len(cases):
        raise RuntimeError('Actual CLI returned an incomplete transcript')
    messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
        'protocolVersion': '2025-11-25', 'capabilities': {},
        'clientInfo': {'name': 'axiom-complex-reference', 'version': '1'}}},
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
    messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call',
                  'params': {'name': 'evaluate', 'arguments': request['arguments']}}
                 for case, request in zip(cases, requests)]
    receipt['mcpRequests'] = messages
    mcp = run_record([str(mcp_binary)], cwd=ROOT, input=''.join(json.dumps(message) + '\n' for message in messages))
    receipt['mcpTranscript'] = mcp
    if mcp['exitCode'] or mcp['stderr'].strip():
        raise RuntimeError('Actual MCP returned an unsuccessful or noisy transcript')
    replies = [json.loads(line) for line in mcp['stdout'].splitlines()]
    by_id = {reply['id']: reply for reply in replies}
    if len(by_id) != len(cases) + 1 or len(replies) != len(by_id):
        raise RuntimeError('Actual MCP returned an incomplete or duplicated transcript')
    if by_id['initialize']['result']['protocolVersion'] != '2025-11-25':
        raise RuntimeError('Actual MCP initialization returned another protocol')
    rows = []
    for case, cli_reply in zip(cases, cli_replies):
        tool = by_id[case['id']].get('result', {})
        structured = tool.get('structuredContent', {})
        mcp_error = structured.get('error', {}) if tool.get('isError', True) else None
        mcp_value = {} if mcp_error is not None else structured
        blocks = [block['text'] for block in tool.get('content', []) if block.get('type') == 'text']
        text_matches = len(blocks) == 1 and json.loads(blocks[0]) == (mcp_error if mcp_error is not None else mcp_value)
        rows.append({'id': case['id'], 'cli': cli_reply, 'mcp': by_id[case['id']],
                     'cliPassed': check_tool(case, cli_reply.get('result', {}), None if cli_reply.get('ok') else cli_reply.get('error', {})),
                     'mcpPassed': check_tool(case, mcp_value, mcp_error) and text_matches})
    receipt['machineCaseCount'] = len(rows)
    receipt['machineResults'] = rows
    receipt['cliPassed'], receipt['mcpPassed'] = sum(row['cliPassed'] for row in rows), sum(row['mcpPassed'] for row in rows)
    return all(row['cliPassed'] and row['mcpPassed'] for row in rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-only', action='store_true', help='Do not execute CLI/MCP; report native evidence only')
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug', help='Already built CLI and MCP directory')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex/ComplexHyperbolicResults.json')
    args = parser.parse_args()
    directory = ROOT / 'artifacts/complex'
    directory.mkdir(parents=True, exist_ok=True)
    fingerprint = source_fingerprint()
    fixture = json.loads(FIXTURE.read_text())
    cases = fixture['cases']
    if fixture['schemaVersion'] != 1 or len({case['id'] for case in cases}) != len(cases):
        raise RuntimeError('Invalid independent complex fixture')
    receipt = {'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'sourceFingerprint': fingerprint, 'platform': platform.platform(), 'nativeOnly': args.native_only,
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE)}
    passed = False
    try:
        native_passed = native_checks(cases, receipt, directory)
        machine_passed = True if args.native_only else tool_checks(cases, receipt, args.binary_dir.resolve())
        passed = native_passed and machine_passed
    except Exception as error:
        receipt['executionError'] = f'{type(error).__name__}: {error}'
    if source_fingerprint() != fingerprint:
        passed = False
        receipt['sourceChangedDuringRun'] = True
    receipt['passed'] = passed
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')
    print(f'Complex reference: native {receipt.get("nativePassed", 0)}/{len(cases)}, '
          f'ABI controls {receipt.get("nativeControlsPassed", 0)}/{receipt.get("nativeControlCount", 0)}, '
          + ('CLI/MCP not run.' if args.native_only else
             f'CLI {receipt.get("cliPassed", 0)}/{receipt.get("machineCaseCount", 0)}, '
             f'MCP {receipt.get("mcpPassed", 0)}/{receipt.get("machineCaseCount", 0)}.'))
    if not passed:
        print('Failed; inspect the preserved receipt: ' + str(args.output), file=sys.stderr)
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main())
