#!/usr/bin/env python3
"""Generate development-only independent exact-source projection references."""
from fractions import Fraction as Q
import json
import math
import mpmath as mp
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    assert mp.__version__ == '1.3.0'
    sys.set_int_max_str_digits(100010)
    native, machine = [], []
    q = Q(9999999999999999, 10**16)

    def reference(value, operation='identity', degrees=False):
        if operation == 'identity':
            try: return float(value)
            except OverflowError: return -math.inf if value < 0 else math.inf
        results = []
        for precision in [500, 650]:
            with mp.workdps(precision):
                x = mp.mpf(value.numerator) / value.denominator
                y = {'sqrt': mp.sqrt, 'log': mp.log, 'log2': lambda x: mp.log(x, 2),
                     'log10': mp.log10, 'asin': mp.asin, 'acos': mp.acos,
                     'acosh': mp.acosh, 'atanh': mp.atanh}[operation](x)
                if degrees: y *= 180 / mp.pi
                results.append(float(y))
        assert results[0].hex() == results[1].hex()
        return results[0]

    def c(identifier, value, operation='identity', degrees=False):
        result = reference(value, operation, degrees)
        native.append({'id': identifier, 'operation': operation, 'numerator': str(value.numerator),
                       'denominator': str(value.denominator), 'degrees': degrees, 'expectedHex': result.hex()})
        return result

    near = c('near-one', q)
    c('negative-near-one', -q)
    large = c('finite-large-ratio', Q(10**1000, 9*10**691+1))
    tiny = c('representable-subnormal-ratio', Q(9*10**691+1, 10**1015))
    c('positive-half-minimum', Q(1, 2**1075))
    c('negative-half-minimum', -Q(1, 2**1075))
    c('above-half-minimum', Q(1, 2**1075)+Q(1, 2**2000))
    c('overflow', Q(10**400))
    c('near-unit-5000-digits', Q(10**5000+1, 10**5000+3))
    exact_sqrt = c('sqrt-whole-rational', Q(9007199254740993, 9007199254740994), 'sqrt')
    c('sqrt-extreme-finite', Q(2*10**600), 'sqrt')
    c('sqrt-subnormal-output', Q(2, 10**646), 'sqrt')
    values = {}
    for operation in ['log', 'log2', 'log10', 'acos', 'asin', 'atanh']:
        values[operation] = c('near-one-'+operation, q, operation)
    for operation in ['acos', 'asin']:
        values[operation+'-degrees'] = c('near-one-'+operation+'-degrees', q, operation, True)
        c('negative-half-'+operation+'-degrees', Q(-1, 2), operation, True)
    values['atanh-tiny-gap'] = c('atanh-tiny-gap', 1-Q(1,10**30), 'atanh')
    values['acos-tiny-gap'] = c('acos-tiny-gap', 1-Q(1,10**30), 'acos')
    values['acosh-tiny-gap'] = c('acosh-tiny-gap', 1+Q(1,10**30), 'acosh')
    values['log-large'] = c('log-large', Q(10**1000), 'log')
    values['log-small'] = c('log-small', Q(1,10**1000), 'log')
    values['log-tiny-gap'] = c('log-tiny-gap', 1+Q(1,10**300), 'log')
    c('log-signed-underflow', 1-Q(1,10**400), 'log')
    c('atanh-negative-tiny', -Q(1,10**300), 'atanh')
    c('acos-zero', Q(1), 'acos')
    c('asin-zero', Q(0), 'asin')
    c('atanh-negative-tiny-gap', -1+Q(1,10**300), 'atanh')
    c('acos-negative-tiny-gap', -1+Q(1,10**300), 'acos')
    c('acos-negative-one-degrees', Q(-1), 'acos', True)
    c('asin-negative-tiny-degrees', -Q(1,10**300), 'asin', True)

    def add(identifier, expression, expected, options=None):
        arguments = {'expression': expression}
        if options: arguments.update(options)
        machine.append({'id':identifier, 'request':{'operation':'evaluate','arguments':arguments},
                        'expected':expected})
    def real(value, max_ulps=0): return {'kind':'real','hex':float(value).hex(),'maxULPs':max_ulps}
    def complex_value(real, imaginary, max_ulps=0):
        return {'kind':'complex','realHex':float(real).hex(),'imaginaryHex':float(imaginary).hex(),'maxULPs':max_ulps}
    def error(code, message): return {'kind':'error','code':code,'messageContains':message}
    add('near-one-complex-constructor','complex(0.9999999999999999,0)',complex_value(near,0))
    add('mixed-real-subtraction','0.9999999999999999-cos(0)',real(near-1))
    add('mixed-complex-signed-zero','0.9999999999999999+complex(0,-sin(0))',complex_value(near,-0.0))
    add('explicit-principal-cut','ln(complex(-1,-sin(0)))',complex_value(0,-math.pi))
    add('large-finite-constructor','complex(1e1000/(9e691+1),0)',complex_value(large,0))
    add('subnormal-constructor','complex((9e691+1)/1e1015,0)',complex_value(tiny,0))
    add('old-5000-digit-ratio','complex((10^5000+1)/(10^5000+3),0)',complex_value(1,0))
    add('ordinary-max-digit-ratio','complex((10^99999+1)/(10^99999+3),0)',complex_value(1,0))
    for operation in ['log', 'log2', 'log10', 'acos', 'asin', 'atanh']:
        name = 'ln' if operation=='log' else operation
        add('near-one-'+name,name+'(0.9999999999999999)',real(values[operation]))
    add('acos-degrees','acos(0.9999999999999999)',real(values['acos-degrees']),{'angleMode':'degrees'})
    add('atanh-tiny-gap','atanh(1-1e-30)',real(values['atanh-tiny-gap']))
    add('acos-tiny-gap','acos(1-1e-30)',real(values['acos-tiny-gap']))
    add('acosh-tiny-gap','acosh(1+1e-30)',real(values['acosh-tiny-gap']))
    add('log-large','ln(1e1000)',real(values['log-large']))
    add('log-small','ln(1e-1000)',real(values['log-small']))
    add('log-tiny-gap','ln(1+1e-300)',real(values['log-tiny-gap']))
    add('negative-exact-log-principal','ln(-0.9999999999999999)',complex_value(values['log'],math.pi))
    add('whole-sqrt-rounding','sqrt(9007199254740993/9007199254740994)',real(exact_sqrt))
    add('exact-perfect-square','sqrt(4/9)',{'kind':'exact','value':'2/3'})
    add('exact-arithmetic-retained','0.9999999999999999+1e-16',{'kind':'exact','value':'1'})
    add('exact-comparison-retained','0.9999999999999999<cos(0)',{'kind':'boolean','value':True})
    add('valid-integer-index','at([10,20],1)',{'kind':'exact','value':'10'})
    add('noninteger-index','at([10,20],1+1e-30)',error('domain_error','integer'))
    add('near-one-index','at([10,20],0.9999999999999999)',error('domain_error','integer'))
    add('invalid-combination-count','ncr(2+1e-30,1)',error('domain_error','integer'))
    add('factorial-not-exact-integer','factorial(0.9999999999999999)',real(1,1))
    add('acos-exact-outside-domain','acos(1+1e-30)',error('domain_error','[-1,1]'))
    add('atanh-exact-endpoint','atanh(1)',error('domain_error','strictly'))
    add('acosh-exact-outside-domain','acosh(1-1e-30)',error('domain_error','at least 1'))
    add('genuine-input-underflow','complex(1e-400,0)',error('resource_limit','below binary64'))
    add('genuine-input-overflow','complex(1e400,0)',error('non_real_result','finite real'))
    add('genuine-log-underflow','ln(1+1e-400)',error('resource_limit','nonzero exact logarithm'))
    with mp.workdps(650):
        log_base_q=float(mp.log(10)/mp.log(mp.mpf(q.numerator)/q.denominator))
    add('near-one-log-base','log(10,0.9999999999999999)',real(log_base_q,1))
    add('noninteger-root-degree-principal','nthroot(-8,3+1e-30)',complex_value(1,math.sqrt(3),1))
    add('binomial-interior-probability','binomialdist(1,0.9999999999999999).pmf(0)',real(1-near,1))
    add('uniform-separate-endpoints','uniformdist(0.9999999999999999,1).cdf(0.9999999999999999)',real(0))
    add('binomial-exact-outside-domain','binomialdist(1,1+1e-30)',error('domain_error','exact distribution probability'))
    add('binomial-unrepresentable-interior','binomialdist(1,1-1e-30)',error('resource_limit','interior exact probability'))
    add('uniform-unseparated-exact-endpoints','uniformdist(1-1e-30,1)',error('resource_limit','Distinct exact uniform'))
    machine.append({'id':'linear-solver-display-projection','request':{'operation':'solve','arguments':{'expression':'x=0.9999999999999999','lower':0,'upper':2}},'expected':{'kind':'solution','exactRoots':[str(q)],'rootsHex':[near.hex()],'isComplete':True,'status':'finite'}})
    output = {'schemaVersion':1,'reference':{'library':'mpmath','version':mp.__version__,'decimalDigits':[500,650],
               'identityOracle':'Python Fraction exact rational to IEEE binary64; no Axiom values are read.',
               'sourceInterpretation':'The entire exact decimal/rational source enters the reference. This differs from binary64 input references.',
               'scope':'Fixed conversion, precise near-boundary functions, types, errors, budgets and unchanged exact semantics. Not complete science or Beta acceptance.',
               'runtimeDependency':False},'nativeCases':native,'machineCases':machine}
    destination=ROOT/'Tests/Fixtures/rational-projection-reference.json'
    destination.write_text(json.dumps(output,indent=2)+'\n')
    print(f'{len(native)} native and {len(machine)} machine references; {destination}')


if __name__=='__main__':main()
