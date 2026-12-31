#!/usr/bin/env python3
"""Regenerate the offline real function fixtures. Test dependency: mpmath 1.3.0."""
from fractions import Fraction as Q
import json
import math
from pathlib import Path

import mpmath as mp


OUTPUT = Path(__file__).resolve().parents[1]/'Docs/ValidationCases/ScientificFunctions.json'


def cases(digits):
    mp.mp.dps = digits
    rows = []

    def add(number, label, expression, *, exact=None, real=None, error=None, ulps=0, native=None, **options):
        if exact is not None:
            expected = {'exact': str(exact)}
        elif error is not None:
            expected = {'error': error}
        else:
            # Preserve subnormals by one decimal-to-binary64 conversion.
            expected = {'realHex': float(mp.nstr(real, 220)).hex(), 'maxULPs': ulps}
        requirement = f'FN-{number:03}'
        row = {'id': requirement+'-'+label, 'requirement': requirement,
               'arguments': {'expression': expression, **options}, 'expected': expected}
        if native:
            row['native'] = {'operation': native[0], 'input': str(native[1])}
            if len(native) == 3:
                row['native']['parameter'] = str(native[2])
        rows.append(row)

    def ref(x):
        q = Q(x)
        return mp.mpf(q.numerator)/q.denominator

    for number, name in enumerate(['sin', 'cos', 'tan', 'csc', 'sec', 'cot'], 1):
        op = getattr(mp, name)
        add(number, 'ordinary', name+'(3/7)', real=op(ref('3/7')), native=(name, '3/7'))
        add(number, 'degrees', name+'(-37)', angleMode='degrees', real=op(-37*mp.pi/180), native=(name, -37))
    for number, name, degree, target in [(1,'sin',180,0), (2,'cos',90,0), (3,'tan',45,1),
                                          (4,'csc',-90,-1), (5,'sec',180,-1), (6,'cot',90,0)]:
        add(number, 'degree-boundary', f'{name}({degree})', angleMode='degrees',
            real=target, native=(name, degree))
    for number, name, degree in [(3,'tan',90), (4,'csc',0), (5,'sec',-90), (6,'cot',180)]:
        add(number, 'degree-pole', f'{name}({degree})', angleMode='degrees',
            error='domain_error' if name == 'tan' else 'division_by_zero', native=(name,degree))
    for number, name, angle in [(3,'tan','pi/2'), (4,'csc','pi'), (5,'sec','-pi/2'), (6,'cot','0')]:
        add(number, 'radian-pole', f'{name}({angle})',
            error='domain_error' if name == 'tan' else 'division_by_zero')
    add(1,'huge-degrees','sin(-360*10^400-30)', real=-0.5, angleMode='degrees', native=('sin', -360*10**400-30))
    add(2,'huge-radians','cos(10^40)', real=mp.cos(10**40), native=('cos',10**40))
    add(3,'distant-pole','tan(123456*180+90)', error='domain_error', angleMode='degrees',
        native=('tan',123456*180+90))
    add(3,'degree-near-pole','tan(90+1e-30)', real=-mp.cot(mp.mpf('1e-30')*mp.pi/180), angleMode='degrees',
        native=('tan',90+Q('1e-30')))
    angle = '1.5707963267948966192313216916398'
    add(3,'rational-near-pole','tan('+angle+')', real=mp.tan(ref(angle)), native=('tan',Q(angle)))
    add(4,'tiny','csc(1e-40)', real=mp.csc(ref('1e-40')), native=('csc',Q('1e-40')))
    add(5,'degree-near-pole','sec(90+1e-24)', real=-mp.csc(mp.mpf('1e-24')*mp.pi/180),
        angleMode='degrees', native=('sec',90+Q('1e-24')))
    add(6,'tiny','cot(-1e-40)', real=mp.cot(ref('-1e-40')), native=('cot',Q('-1e-40')))
    add(4,'binary-tiny','csc(x)', variables={'x':1e-40}, real=mp.csc(ref(1e-40)), ulps=2)
    add(5,'binary-near-pole','sec(x)', variables={'x':math.nextafter(math.pi/2, math.inf)},
        real=mp.sec(ref(math.nextafter(math.pi/2, math.inf))), ulps=3)
    add(6,'binary-degrees','cot(x)', variables={'x':90.0}, angleMode='degrees', real=0)
    add(2,'binary-near-pole-degrees','cos(x)', variables={'x':math.nextafter(90.0,math.inf)},
        angleMode='degrees', real=-mp.sin(mp.pi*ref(math.ulp(90.0))/180), ulps=2)

    for number, (name, x) in enumerate([('asin','1/3'),('acos','-1/3'),('atan','-2/7'),
                                        ('acsc','-3'),('asec','3'),('acot','-3')], 7):
        target = mp.atan2(1,ref(x)) if name == 'acot' else getattr(mp, name)(ref(x))
        add(number, 'radians', name+'('+x+')', real=target, native=(name,x))
        add(number, 'degrees-alias', 'arc'+name[1:]+'('+x+')', real=target*180/mp.pi,
            angleMode='degrees', native=(name,x))
    for number,name,offset in [(7,'asin',1),(8,'acos',1),(10,'acsc',-1),(11,'asec',-1)]:
        add(number, 'outside', f'{name}(1{offset:+}e-50)', error='domain_error',
            native=(name,1+offset*Q('1e-50')))
    add(8,'inside','acos(1-1e-40)', real=mp.acos(1-ref('1e-40')), native=('acos',1-Q('1e-40')))
    add(9,'huge','atan(1e400)', real=mp.atan(mp.mpf('1e400')), native=('atan',10**400))
    add(11,'inside','asec(1+1e-40)', real=mp.asec(1+ref('1e-40')), native=('asec',1+Q('1e-40')))
    add(12,'zero','acot(0)', real=mp.pi/2, native=('acot',0))
    for number,name in enumerate(['sinh','cosh','tanh','csch','sech','coth'], 13):
        add(number, 'angle-independent', name+'(-2/3)', real=getattr(mp,name)(ref('-2/3')),
            native=(name,'-2/3'), angleMode='degrees')
    for number,name,x in [(16,'csch',-720),(17,'sech',711),(17,'sech',745)]:
        add(number, 'tail-'+str(abs(x)), f'{name}({x})', real=getattr(mp,name)(x), native=(name,x))
        add(number, 'binary-tail-'+str(abs(x)), f'{name}(x)', variables={'x':x}, real=getattr(mp,name)(x))
    for number,name in [(16,'csch'),(18,'coth')]:
        add(number, 'pole', name+'(0)', error='division_by_zero', native=(name,0))

    add(19,'rational','exp(3/7)',real=mp.exp(ref('3/7')),native=('exp','3/7'))
    add(19,'large','exp(700.1)',real=mp.exp(ref('700.1')),native=('exp',Q('700.1')))
    add(19,'subnormal','exp(-745.11)',real=mp.exp(ref('-745.11')),native=('exp',Q('-745.11')))
    for number,name,base in [(20,'ln',None),(21,'log',10),(21,'log10',10),(22,'log2',2)]:
        for sign in (1,-1):
            x=sign*Q('1e-50')
            val=mp.log1p(ref(x))
            if base: val/=mp.log(base)
            add(number, name+('-above-one' if sign > 0 else '-below-one'), f'{name}(1{sign:+}e-50)',
                real=val, native=('ln',1+x) if base is None else ('log',1+x,base))
    add(20,'tiny','ln(1e-400)', real=-400*mp.log(10), native=('ln',Q('1e-400')))
    add(20,'zero','ln(0)',error='domain_error',native=('ln',0))
    add(21,'common','log(1000)',real=3,native=('log',1000,10))
    add(22,'tex-base',r'\log_{2}(8)',real=3,native=('log',8,2))
    add(22,'tiny-base','log(1e400,1e-400)',real=-1,native=('log',10**400,Q('1e-400')))
    add(22,'unit-base','log(4,1)',error='domain_error',native=('log',4,1))
    add(22,'negative-base','log(4,-2)',error='domain_error',native=('log',4,-2))
    add(22,'near-one-base','log(4,1+1e-50)',real=mp.log(4)/mp.log1p(ref('1e-50')),
        native=('log',4,1+Q('1e-50')))
    add(22,'joint-underflow','log(1+2e-500,1+1e-500)',real=mp.log1p(ref('2e-500'))/mp.log1p(ref('1e-500')),
        native=('log',1+Q('2e-500'),1+Q('1e-500')))

    add(23,'power','derivative(x^3,x,2)',exact=12)
    add(23,'trig','derivative(sin(x),x,0)',real=1)
    add(24,'user-prime',"f'(3)",functions=[{'name':'f','parameters':['x'],'expression':'x^3-2*x+1'}],exact=25)
    add(25,'quadratic','integral(x^2,x,0,1)',real=ref('1/3'),ulps=3)
    add(25,'reversed','integral(2*x,x,3,0)',real=-9,ulps=3)
    add(26,'squares','sum(k^2,k,1,100)',exact=100*101*201//6)
    add(26,'reversed-step','sum(k,k,5,-3,-2)',exact=sum(range(5,-4,-2)))
    add(27,'factorial','product(k,k,1,30)',exact=math.factorial(30))
    add(27,'empty','product(k,k,3,2)',exact=1)
    add(28,'large','lcm(12*10^100,-18*10^100)',exact=math.lcm(12,-18)*10**100)
    add(28,'zero','lcm(9,0,4)',exact=0)
    add(29,'large','gcd(12*10^100,-18*10^100)',exact=math.gcd(12,-18)*10**100)
    add(29,'all-zero','gcd(0,0)',exact=0)
    add(30,'negative','mod(-7/3,2/3)',exact=Q(-7,3)%Q(2,3))
    add(30,'negative-divisor','mod(10^400,-3)',exact=10**400%-3)
    add(30,'zero-divisor','mod(1,0)',error='division_by_zero')
    add(31,'near-integer','ceil(1+1e-100)',exact=2)
    add(31,'negative','ceil(-7/3)',exact=math.ceil(Q(-7,3)))
    add(32,'near-integer','floor(-1-1e-100)',exact=-2)
    add(32,'negative','floor(-7/3)',exact=math.floor(Q(-7,3)))
    add(33,'exact-tie','round(2.675,2)',exact=Q('2.68'))
    add(33,'negative-places','round(-1250,-2)',exact=-1300)
    for i,x in enumerate([2.675,-2.675,2.685,1.225]):
        target=(math.floor(abs(Q(x))*100+Q(1,2))*Q(1 if x>0 else -1,100))
        add(33,'binary-'+str(i),'round(x,2)',variables={'x':x},real=ref(target))
    add(34,'negative-underflow','sign(-1e-400)',exact=-1)
    add(34,'zero','sign(0)',exact=0)
    for label,x,n in [('small','1e-600',3),('large','1e600',3),('negative','-8',3),('inverse','-1/8',-3),
                     ('fraction','81/625',4),('unit','1/3',1)]:
        target={'small':Q('1e-200'),'large':10**200,'negative':-2,'inverse':-2,'fraction':Q(3,5),'unit':Q(1,3)}[label]
        assert Q(target)**n == Q(x)
        if Q(x) < 0:
            # Preserve the existing negative odd-root binary64 type and check every bit.
            add(35,label,f'nthroot({x},{n})',real=ref(target))
        else:
            add(35,label,f'nthroot({x},{n})',exact=target)
    for x,n in [('2e-600',3),('2e600',3),('-2',3),('2',-3),('2e600',-3)]:
        target=mp.root(abs(ref(x)),abs(n))
        if ref(x)<0: target=-target
        if n<0: target=1/target
        add(35,'irrational-'+x+'-deg'+str(n),f'root({x},{n})',real=target,native=('root',Q(x),n))
    add(35,'zero-degree','nthroot(8,0)',error='domain_error',native=('root',8,0))
    add(35,'zero-inverse','root(0,-3)',error='domain_error',native=('root',0,-3))
    add(36,'permutation','nPr(50,7)',exact=math.perm(50,7))
    add(36,'empty','nPr(1,2)',exact=0)
    add(37,'combination','nCr(100,50)',exact=math.comb(100,50))
    add(37,'zero-choice','nCr(20,0)',exact=1)
    for number,expr in [(26,'sum(k,k,1-1e-100,2)'),(27,'product(k,k,-1+1e-80,2)'),
                        (28,'lcm(3-1e-80,6)'),(29,'gcd(5+1e-80,15)'),(33,'round(1.234,2-1e-40)'),
                        (36,'nPr(8,2+1e-70)'),(37,'nCr(8+1e-70,2)')]:
        add(number,'noninteger',expr,error='domain_error')
    add(38,'large','100!',exact=math.factorial(100))
    add(38,'zero','factorial(0)',exact=1)
    add(38,'pole','factorial(-2)',error='domain_error')
    for label,x,argument in [('half','1/2',Q(1,2)),('near-positive','8+1e-40',8+Q('1e-40')),
                             ('near-pole','-1+1e-30',-1+Q('1e-30')),('near-negative','-2-1e-40',-2-Q('1e-40'))]:
        add(38,label,'factorial('+x+')',real=mp.gamma(1+ref(argument)),native=('gamma',1+argument))
    add(39,'exact','abs(-1e-400)',exact=Q('1e-400'))
    add(39,'complex','abs(complex(3,4))',real=5)
    add(40,'perfect','sqrt(81/100)',exact=Q(9,10))
    for label,x in [('tiny','2e-600'),('large','2e600')]:
        add(40,label,'sqrt('+x+')',real=mp.sqrt(ref(x)),native=('root',Q(x),2))
    return rows


if __name__ == '__main__':
    assert mp.__version__ == '1.3.0'
    rows = cases(750)
    assert rows == cases(1000)
    assert len(rows) == len({r['id'] for r in rows})
    assert {r['requirement'] for r in rows} == {f'FN-{i:03}' for i in range(1,41)}
    result = {'schemaVersion':1, 'reference':'mpmath 1.3.0 at 750 and 1000 digits on exact rational inputs. '
        'Binary variables use Fraction.from_float. Exact cases use Fraction, integer identities, elementary '
        'calculus, permutation/combination counts, roots checked by raising back and real-domain predicates.',
        'cases':rows}
    OUTPUT.write_text(json.dumps(result, indent=2, ensure_ascii=False)+'\n')
    print(f'{len(rows)} checks, {sum("native" in r for r in rows)} direct ABI references')
