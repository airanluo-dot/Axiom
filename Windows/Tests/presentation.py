"""Build and run the actual C++ formula layout and numeric-property regression.

Windows also measures through DirectWrite and writes native rendered PNGs. The
portable run uses deterministic metrics and explicitly labels that limitation.
With --engine every AST comes from the actual shared Swift parse operation.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def number(text):
    return dict(kind='number', value=dict(numerator=str(text), denominator='1'))


def unary(op, value):
    return dict(kind='unary', operation=op, value=value)


def binary(op, left, right):
    return dict(kind='binary', operation=op, left=left, right=right)


def fixtures():
    n = number
    eq = lambda a, b: binary('=', n(a), n(b))
    data = [
        ('Factorial', '5!', unary('!', n(5)), ['5', '!']),
        ('Percent', '50%', unary('%', n(50)), ['50', '%']),
        ('GroupedFactorial', '(2+3)!', unary('!', binary('+', n(2), n(3))), ['(', '2', '+', '3', ')', '!']),
        ('GroupedPercent', '(2+3)%', unary('%', binary('+', n(2), n(3))), ['(', '2', '+', '3', ')', '%']),
        ('TwoPostfixes', '5!%', unary('%', unary('!', n(5))), ['5', '!', '%']),
        ('GroupedLogic', '(1=1 or 2=3) and 3=4', binary('and', binary('or', eq(1, 1), eq(2, 3)), eq(3, 4)),
         ['(', '1', '=', '1', 'or', '2', '=', '3', ')', 'and', '3', '=', '4']),
        ('LogicPrecedence', '1=1 or 2=3 and 3=4', binary('or', eq(1, 1), binary('and', eq(2, 3), eq(3, 4))),
         ['1', '=', '1', 'or', '2', '=', '3', 'and', '3', '=', '4']),
        ('NotGroupedLogic', 'not (1=1 or 2=3)', unary('not', binary('or', eq(1, 1), eq(2, 3))),
         ['not', '(', '1', '=', '1', 'or', '2', '=', '3', ')']),
        ('SubtractGroup', '5-(2+3)', binary('-', n(5), binary('+', n(2), n(3))), ['5', '−', '(', '2', '+', '3', ')']),
        ('NegativeFactorial', '(-5)!', unary('!', unary('-', n(5))), ['(', '−', '5', ')', '!']),
        ('NegativePowerBase', '(-2)^2', binary('^', unary('-', n(2)), n(2)), ['(', '−', '2', ')', '2']),
        ('PowerBeforeSign', '-2^2', unary('-', binary('^', n(2), n(2))), ['−', '2', '2']),
        ('PowerPostfix', '(2^3)!', unary('!', binary('^', n(2), n(3))), ['(', '2', '3', ')', '!']),
    ]
    cases = [dict(name=name, source=source, ast=ast, glyphs=glyphs, parsed=True,
                  inline=name not in ('NegativePowerBase', 'PowerBeforeSign', 'PowerPostfix'))
             for name, source, ast, glyphs in data]
    # Computed/imported ASTs can encode a negative number atomically; this has
    # the same power-base fence requirement as the parser's unary minus node.
    cases.extend([
        dict(name='AtomicNegativePower', source='atomic rational -1 raised to 2', parsed=False, inline=False,
             ast=binary('^', n(-1), n(2)), glyphs=['(', '-1', ')', '2']),
        dict(name='AtomicNegativeRealPower', source='atomic real -1.5 raised to 2', parsed=False, inline=False,
             ast=binary('^', dict(kind='real', value=-1.5), n(2)), glyphs=['(', '-1.5', ')', '2']),
    ])
    return cases


def run(args):
    output = args.out.resolve()
    output.mkdir(parents=True, exist_ok=True)
    dependency = ROOT/'.windows/dependencies/json.hpp'
    lock = json.loads((ROOT/'Windows/Build/Desktop.lock.json').read_text())['libraries'][0]
    if not dependency.is_file() or hashlib.sha256(dependency.read_bytes()).hexdigest() != lock['sha256']:
        raise RuntimeError('Run Windows/Build/Desktop.ps1 first, or restore its locked json.hpp dependency')
    data = fixtures()
    parser_log = []
    if args.engine:
        for fixture in data:
            if not fixture['parsed']:
                continue
            command = [str(args.engine.resolve()), 'request', '-']
            raw = subprocess.run(command, input=json.dumps(dict(operation='parse', arguments=dict(expression=fixture['source']))),
                                 text=True, capture_output=True, timeout=30, cwd=ROOT)
            parser_log.append(dict(source=fixture['source'], command=command, exit=raw.returncode,
                                   stdout=raw.stdout, stderr=raw.stderr))
            (output/'Parser.json').write_text(json.dumps(parser_log, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
            if raw.returncode:
                raise RuntimeError('Shared parser failed: '+fixture['source']+' '+raw.stderr)
            fixture['ast'] = json.loads(raw.stdout)
    fixture_file = output/'Fixtures.json'
    fixture_file.write_text(json.dumps(data, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    native = os.name == 'nt'
    exe = output/('presentation.exe' if native else 'presentation')
    source = ROOT/'Windows/Tests/presentation.cpp'
    if native:
        cppwinrt = Path(os.environ['WindowsSdkDir'])/'Include'/os.environ['WindowsSDKVersion'].rstrip('\\/')/'cppwinrt'
        command = ['cl.exe', '/nologo', '/utf-8', '/std:c++20', '/EHsc', '/O2', '/MD', '/W3', '/bigobj',
                   '/DAXIOM_RENDER_LIBRARY', '/D_WIN32_WINNT=0x0A00', '/DNOMINMAX', '/DWIN32_LEAN_AND_MEAN', '/DUNICODE', '/D_UNICODE',
                   '/I'+str(cppwinrt), '/I'+str(dependency.parent), '/I'+str(ROOT/'Windows/Desktop'), str(source),
                   str(ROOT/'Windows/Desktop/Drawing.cpp'), str(ROOT/'Windows/Desktop/Formula.cpp'),
                   '/link', '/OUT:'+str(exe), 'windowscodecs.lib', 'd2d1.lib', 'dwrite.lib', 'user32.lib',
                   'ole32.lib', 'crypt32.lib', 'runtimeobject.lib', 'WindowsApp.lib', '/DYNAMICBASE', '/NXCOMPAT']
    else:
        command = ['g++', '-std=c++20', '-O2', '-Wall', '-Wextra', '-pedantic', '-I'+str(dependency.parent),
                   '-I'+str(ROOT/'Windows/Desktop'), str(source), '-o', str(exe)]
    built = subprocess.run(command, cwd=output, text=True, capture_output=True, timeout=180)
    (output/'Build.log').write_text(built.stdout+built.stderr, encoding='utf-8')
    identity = dict(system=platform.platform(), compilerCommand=command, buildExit=built.returncode,
                    parser='shared Swift executable' if args.engine else 'explicit AST fixtures; shared parser not run',
                    engine=str(args.engine.resolve()) if args.engine else None,
                    engineSHA256=hashlib.sha256(args.engine.read_bytes()).hexdigest() if args.engine else None)
    if built.returncode:
        print(built.stdout+built.stderr)
        raise RuntimeError('Presentation regression did not compile')
    tested = subprocess.run([str(exe), str(fixture_file), str(output)], cwd=output, text=True, capture_output=True, timeout=90)
    (output/'Run.log').write_text(tested.stdout+tested.stderr, encoding='utf-8')
    identity['testExit'] = tested.returncode
    identity['nativeImages'] = [dict(file=path.name, bytes=path.stat().st_size, sha256=hashlib.sha256(path.read_bytes()).hexdigest())
                                for path in sorted(output.glob('*.png'))] if native else []
    (output/'Environment.json').write_text(json.dumps(identity, indent=2)+'\n', encoding='utf-8')
    if (output/'Presentation.json').is_file():
        result = json.loads((output/'Presentation.json').read_text(encoding='utf-8'))
        for check in result['checks']:
            if not check['passed']:
                print('FAIL', check['name'], json.dumps(check['actual'], ensure_ascii=False))
        print(f"{len(result['checks'])} checks; {result['failures']} failures; {result['environment']}")
    else:
        print(tested.stdout+tested.stderr)
    return tested.returncode


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--engine', type=Path)
    parser.add_argument('--out', type=Path, default=ROOT/'.windows/reports/presentation')
    sys.exit(run(parser.parse_args()))
