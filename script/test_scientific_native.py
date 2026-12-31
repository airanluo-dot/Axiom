#!/usr/bin/env python3
"""Exercise the real scientific C interfaces in the library built by test_native_math.py."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes as c
from datetime import datetime, timezone
from fractions import Fraction
import json
from pathlib import Path
import platform

from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from test_scientific_functions_reference import FIXTURE
from version import ROOT


def loaded_images(library, prefix, suffix):
    class Info(c.Structure):
        _fields_ = [('filename', c.c_char_p), ('base', c.c_void_p),
                    ('symbol', c.c_char_p), ('address', c.c_void_p)]
    dladdr = c.CDLL(None).dladdr
    dladdr.argtypes = [c.c_void_p, c.POINTER(Info)]
    dladdr.restype = c.c_int
    images = {}
    for name, dependency in [('arb_sin_cos_pi_fmpq','flint'), ('arb_log1p','flint'),
                             ('arb_get_interval_mpfr','flint'), ('mpfr_get_d','mpfr'),
                             ('__gmpq_canonicalize','gmp')]:
        info = Info()
        if not dladdr(c.cast(getattr(library,name), c.c_void_p), c.byref(info)) or not info.filename:
            raise RuntimeError('Cannot identify the loaded symbol '+name)
        path = Path(info.filename.decode()).resolve()
        if path != (prefix/'lib'/('lib'+dependency+suffix)).resolve():
            raise RuntimeError('Unexpected loaded image for '+name+': '+str(path))
        images[name] = {'path':str(path), 'sha256':digest(path)}
    return images


def invoke(library, case):
    item = case['native']
    op, x = item['operation'], Fraction(item['input'])
    parameter = item.get('parameter','')
    degrees = case['arguments'].get('angleMode') == 'degrees'
    # Use the same distinct mathematical domains as the product. A unary
    # log, inverse sine/cosine or square root uses the general MPFR bridge.
    if op in ('acsc','asec'):
        x = 1/x
        op = 'asin' if op == 'acsc' else 'acos'
    projection = None
    if op == 'ln':
        projection = 'log'
    elif op == 'log' and parameter in ('2','10'):
        projection = 'log'+parameter
    elif op == 'root' and parameter == '2':
        projection = 'sqrt'
    elif op in ('asin','acos'):
        projection = op
    value, bits = c.c_double(123), c.c_uint32(999)
    if projection:
        first, second = str(x.numerator).encode(), str(x.denominator).encode()
        status = library.axiom_rational_project_binary64(projection.encode(), first, len(first),
            second, len(second), degrees, 1048576, c.byref(value), c.byref(bits))
    else:
        first, second = str(x).encode(), parameter.encode()
        status = library.axiom_scientific_binary64(op.encode(), first, len(first), second, len(second),
                                                  degrees, c.byref(value), c.byref(bits))
    target = case['expected']
    if 'error' in target:
        passed = status == 2 and value.value == 0
    else:
        passed = status == 0 and value.value.hex() == target['realHex']
    return {'id':case['id'], 'projection':projection, 'input':item, 'degrees':degrees,
            'expected':target, 'actualHex':value.value.hex(), 'status':status,
            'workingPrecision':bits.value, 'passed':passed}


def main():
    suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', type=Path, default=ROOT/'artifacts/native-math'/('libAxiomNativeTests'+suffix))
    parser.add_argument('--native-prefix', type=Path, default=ROOT/'.native-math')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/scientific-functions/NativeResults.json')
    args = parser.parse_args()
    path = args.library.resolve()
    receipt = {'schemaVersion':1, 'sourceCommit':git_metadata('rev-parse','HEAD'),
               'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
               'startedAt':datetime.now(timezone.utc).isoformat(), 'system':platform.system(),
               'architecture':platform.machine(), 'library':str(path), 'fixtureSHA256':digest(FIXTURE),
               'results':[], 'boundaries':[], 'concurrentCalls':[], 'verificationIssues':[],
               'scope':'Direct C ABI and linked images only. No Swift, UI or complete scientific acceptance.'}
    try:
        receipt['librarySHA256'] = digest(path)
        library = c.CDLL(str(path))
        receipt['loadedImages'] = loaded_images(library, args.native_prefix, suffix)
        common = [c.c_char_p,c.c_char_p,c.c_size_t,c.c_char_p,c.c_size_t,c.c_int32]
        outputs = [c.POINTER(c.c_double), c.POINTER(c.c_uint32)]
        call = library.axiom_scientific_binary64
        call.argtypes = common + outputs
        library.axiom_rational_project_binary64.argtypes = common + [c.c_uint32] + outputs
        cases = [row for row in json.loads(FIXTURE.read_text())['cases'] if 'native' in row]
        if not cases:
            raise ValueError('Missing fixed native references')
        receipt['results'] = [invoke(library,row) for row in cases]
        # Also call the C entry directly at the exact rational represented
        # by each real argument and at the two components of each q*pi+r.
        turns = ROOT/'Docs/ValidationCases/Radians.json'
        receipt['radiansSHA256'] = digest(turns)
        receipt['radianResults'] = []
        for row in json.loads(turns.read_text())['cases']:
            target = row['expected']
            name = ('sin','cos','tan','csc','sec','cot')[int(row['requirement'][3:])-1]
            multiple = Fraction(target['piMultiple'])
            operation = 'pi:'+name if multiple else name
            item = dict(id=row['id'], arguments=row['request']['arguments'], expected=target,
                        native={'operation': operation, 'input': target['radianOffset'],
                                'parameter': str(multiple) if multiple else ''})
            receipt['radianResults'].append(invoke(library, item))
        for identifier, op, text, parameter, expected in [
            ('missing-pi-coefficient', b'pi:sin', b'1', b'', 1),
            ('invalid-pi-operation', b'pi:root', b'1', b'2', 1),
            ('invalid-pi-coefficient', b'pi:tan', b'1', b'1/0', 1),
            ('unexpected-trig-parameter', b'cos', b'1', b'2', 1),
            ('empty', b'sin', b'', b'', 1), ('negative-denominator', b'sin', b'3/-2', b'', 1),
            ('zero-denominator', b'sin', b'1/0', b'', 1), ('embedded-nul', b'exp', b'3\0', b'', 1),
            ('no-degree', b'root', b'5', b'', 1), ('invalid-degree', b'root', b'1', b'1/2', 2),
            ('excess-degree', b'root', b'2', b'100001', 3), ('negative-even', b'root', b'-8', b'4', 2),
            ('unexpected-base', b'exp', b'1', b'2', 1), ('unknown', b'undefined', b'1', b'', 7),
            ('gamma-pole', b'gamma', b'-2', b'', 2), ('overflow', b'exp', b'1000', b'', 3),
            ('underflow', b'sech', b'1000', b'', 3), ('oversize', b'sin', b'1'*200003, b'', 3)]:
            value, bits = c.c_double(123), c.c_uint32(999)
            status = call(op,text,len(text),parameter,len(parameter),0,c.byref(value),c.byref(bits))
            receipt['boundaries'].append({'id':identifier, 'expectedStatus':expected, 'status':status,
                'actualHex':value.value.hex(), 'passed':status == expected and value.value == 0})
        with ThreadPoolExecutor(max_workers=4) as pool:
            for item in pool.map(lambda row: invoke(library,row), cases):
                receipt['concurrentCalls'].append({k:item[k] for k in ['id','passed','status','actualHex']})
        if digest(path) != receipt['librarySHA256'] or digest(turns) != receipt['radiansSHA256']:
            raise ValueError('Native test library changed during verification')
    except (ValueError, RuntimeError, KeyError, OSError, AttributeError) as exc:
        receipt['verificationIssues'].append(str(exc))
    keys = ('results','radianResults','boundaries','concurrentCalls')
    receipt['passed'] = not receipt['verificationIssues'] and all(
        receipt[key] and all(r['passed'] for r in receipt[key]) for key in keys)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2)+'\n')
    print(json.dumps({'passed':receipt['passed'], 'verificationIssues':receipt['verificationIssues'],
                      **{key:sum(r['passed'] for r in receipt[key]) for key in keys}}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
