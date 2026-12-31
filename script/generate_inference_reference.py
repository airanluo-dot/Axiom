#!/usr/bin/env python3
"""Build independent test-only inference references with mpmath 1.3.0."""
from fractions import Fraction as Q
from functools import lru_cache
import json
import math
from pathlib import Path
import mpmath as mp

OUTPUT = Path(__file__).resolve().parents[1]/'Docs/ValidationCases/Inference.json'


def number(x):
    value = Q(x)
    return mp.mpf(value.numerator)/value.denominator


def nearest(x):
    return float(mp.nstr(x, 170))


def encoded(x):
    return nearest(x).hex()


def student_two(t, df):
    t, df = abs(t), mp.mpf(df)
    if df == 1:
        return 2*mp.atan2(1,t)/mp.pi
    if df == 2:
        length = mp.sqrt(t*t+2)
        return 2/(length*(length+t))
    return mp.betainc(df/2, mp.mpf('0.5'), 0, df/(df+t*t), regularized=True)


def tails(family, score, df):
    # Test probability fields are evaluated at the publicly reported score
    # and degrees of freedom. Their independent values are checked separately.
    t = number(nearest(score))
    if family == 'chiSquared':
        a = number(nearest(df))/2
        if t >= 4*(1075+2*a):
            return mp.mpf(1),mp.mpf(0),None
        return (mp.gammainc(a,0,t/2,regularized=True),mp.gammainc(a,t/2,mp.inf,regularized=True),None)
    if family == 'standardNormal':
        two = mp.erfc(abs(t)/mp.sqrt(2)) if abs(t) < 60 else mp.mpf(0)
    else:
        two = student_two(t, number(nearest(df)))
    small = two/2
    return (small,1-small,two) if t < 0 else (1-small,small,two)


@lru_cache(None)
def critical(confidence, degrees):
    c = number(confidence)
    if degrees is None:
        return mp.sqrt(2)*mp.erfinv(c)
    if degrees == 1:
        return mp.tan(c*mp.pi/2)
    if degrees == 2:
        return c*mp.sqrt(2/(1-c*c))
    # Monotone bisection against the independent incomplete beta, at more
    # precision than required by the endpoint tolerances.
    with mp.workdps(90):
        df = number(degrees)
        low, high = mp.mpf(0), mp.mpf(1)
        while student_two(high,df) > 1-c: high *= 2
        for _ in range(175):
            mid = (low+high)/2
            if student_two(mid,df) > 1-c: low = mid
            else: high = mid
        return (low+high)/2


def wilson(k,n,c):
    z = critical(c,None)
    p = mp.mpf(k)/n
    center = (p+z*z/(2*n))/(1+z*z/n)
    radius = z*mp.sqrt(p*(1-p)/n + z*z/(4*n*n))/(1+z*z/n)
    return (center-radius if k else 0, center+radius if k<n else 1)


def likelihood_variance(k,n,j,m,d):
    # Optimize the original two-binomial log likelihood in extended precision,
    # independent of the product's rational polynomial for its derivative.
    if d == 0:
        p = mp.mpf(k+j)/(n+m)
        return p*(1-p)*(mp.mpf(1)/n+mp.mpf(1)/m)
    if d < 0: return likelihood_variance(j,m,k,n,-d)
    def gradient(p, count, size):
        if p == 0: return -size if count == 0 else mp.inf
        if p == 1: return size if count == size else -mp.inf
        return count/p - (size-count)/(1-p)
    def slope(u): return gradient(u+d,k,n) + gradient(u,j,m)
    lo, hi = mp.mpf(0), 1-d
    if slope(lo) <= 0: u=lo
    elif slope(hi) >= 0: u=hi
    else:
        for _ in range(235):
            u = (lo+hi)/2
            if slope(u) > 0: lo = u
            else: hi = u
    return (u+d)*(1-u-d)/n + u*(1-u)/m


def reference(arguments):
    op = arguments['op']
    confidence = arguments.get('confidence',0.95)
    if op == 'proportionInterval':
        l,h=wilson(arguments['successes'],arguments['trials'],confidence)
        return {'family':'wilson', 'numbers':{'lower':encoded(l),'upper':encoded(h),'confidence':confidence.hex()}}
    null=number(arguments.get('null',0))
    alternative=arguments.get('alternative','twoSided')
    family='standardNormal'
    df=se=estimate=interval=None
    if op in ('proportionZ','twoProportionZ'):
        if op=='proportionZ':
            k,n=arguments['successes'],arguments['trials']
            estimate=mp.mpf(k)/n
            variance=null*(1-null)/n
            interval=wilson(k,n,confidence)
        else:
            k,n,j,m=[arguments[x] for x in ('successesX','trialsX','successesY','trialsY')]
            estimate=number(Q(k,n)-Q(j,m))
            variance=likelihood_variance(k,n,j,m,null)
            a,b=wilson(k,n,confidence)
            f,g=wilson(j,m,confidence)
            p,q=mp.mpf(k)/n,mp.mpf(j)/m
            interval=(max(-1,estimate-mp.hypot(p-a,g-q)),min(1,estimate+mp.hypot(b-p,q-f)))
        se=mp.sqrt(variance)
        score=(estimate-null)/se
    elif op.startswith('chiSquare'):
        family='chiSquared'
        alternative='greater'
        null=None
        if op=='chiSquareIndependence':
            table=[[Q(x) for x in row] for row in arguments['values']]
            rows=list(map(sum,table))
            columns=list(map(sum,zip(*table)))
            obs=[x for row in table for x in row]
            exp=[r*c/sum(rows) for r in rows for c in columns]
            df=(len(rows)-1)*(len(columns)-1)
        else:
            obs=list(map(Q,arguments['data']))
            exp=list(map(Q,arguments['expected'])) if 'expected' in arguments else [sum(obs)/len(obs)]*len(obs)
            df=len(obs)-1-arguments.get('estimatedParameters',0)
        score=number(sum((a-b)**2/b for a,b in zip(obs,exp)))
    else:
        known=op in ('ztest','twoSampleZ')
        if not known: family='studentT'
        def sample(suffix):
            group=arguments.get('summary'+suffix)
            if group:
                return group['count'],Q(group['mean']),Q(group['sd'])**2
            data=list(map(Q,arguments[suffix.lower() if suffix else 'data']))
            if op=='pairedT': data=[Q(a)-Q(b) for a,b in zip(arguments['x'],arguments['y'])]
            n=len(data)
            mean=sum(data)/n
            variance=Q(arguments['sigma'+suffix])**2 if known else sum((x-mean)**2 for x in data)/(n-1)
            return n,mean,variance
        if op in ('twoSampleZ','twoSampleT'):
            n,a,s=sample('X')
            m,b,t=sample('Y')
            estimate=a-b
            if arguments.get('equalVariances'):
                df=n+m-2
                variance=((n-1)*s+(m-1)*t)/df*(Q(1,n)+Q(1,m))
            else:
                variance=s/n+t/m
                if not known: df=number(variance**2/((s/n)**2/(n-1)+(t/m)**2/(m-1)))
        else:
            n,estimate,s=sample('X' if op=='pairedT' else '')
            if not known: df=n-1
            variance=s/n
        se=mp.sqrt(number(variance))
        score=number(estimate-Q(arguments.get('null',0)))/se
        estimate=number(estimate)
        radius=critical(confidence,nearest(df) if df is not None else None)*se
        interval=(estimate-radius,estimate+radius)
    left,right,two=tails(family,score,df)
    p={'less':left,'greater':right,'twoSided':two}[alternative]
    pairs={'statistic':score,'standardError':se,'degreesOfFreedom':df,'estimate':estimate,
           'nullValue':null,'leftPValue':left,'rightPValue':right,'pValue':p}
    if interval:
        pairs.update({'confidenceInterval.lower':interval[0],'confidenceInterval.upper':interval[1],
                      'confidenceInterval.confidence':number(confidence)})
    return {'family':family,'alternative':alternative,
            'numbers':{k:encoded(v) for k,v in pairs.items() if v is not None}}


def generate(precision):
    mp.mp.dps=precision
    critical.cache_clear()
    rows=[]
    def add(key,ids,op,expected):
        rows.append({'id':key,'requirements':[f'INFER-{i:03}' for i in ids],'request':op,'expected':expected})
    def submit(key,category,args,*,diagram=False,expression=None,error=None,field=None):
        operation='statistics.diagram' if diagram else 'evaluate' if expression else 'statistics'
        request={'operation':operation,'arguments':{'expression':expression} if expression else args}
        if error:
            add(key,[category],request,{'error':error})
            return
        result=reference(args)
        if field:
            add(key,[category],request,{'family':result['family'],'member':field,
                                        'numbers':{field:result['numbers'][field]}})
            return
        ids=[category]
        if diagram: ids.append(9)
        if args['op']=='proportionInterval': ids.extend([17,18])
        else:
            ids.extend([10,11,12,13])
            if 'degreesOfFreedom' in result['numbers']: ids.append(14)
            if 'standardError' in result['numbers']: ids.extend([15,16,17,18,19])
        add(key,ids,request,result)

    def summ(n,mean,sd): return {'count':n,'mean':mean,'sd':sd}
    def mean(op,n,mean,sd,**kwargs):return {'op':op,'summary':summ(n,mean,sd),**kwargs}
    def prop(k,n,**kwargs): return {'op':'proportionZ','successes':k,'trials':n,**kwargs}
    def prop2(k,n,j,m,**kwargs):
        return {'op':'twoProportionZ','successesX':k,'trialsX':n,'successesY':j,'trialsY':m,**kwargs}
    def two(op,x,y,**kwargs): return {'op':op,'summaryX':summ(*x),'summaryY':summ(*y),**kwargs}
    def gof(data,**kw): return {'op':'chiSquareGoodnessOfFit','data':data,**kw}
    def ind(values,**kw): return {'op':'chiSquareIndependence','values':values,**kw}
    def wil(k,n,**kw):return {'op':'proportionInterval','successes':k,'trials':n,**kw}
    tiny=math.ulp(0.0)
    near=math.nextafter(1.0,0.0)
    zcancel={'op':'ztest','data':[1e200,3,-1e200],'sigma':1}
    tp={'op':'ttest','data':[2,4,6,8,10],'null':5}
    t_extreme=mean('ttest',3,0,math.sqrt(3),null=-4.6e161)
    z_extreme=mean('ztest',1,38.49,1)
    s1,s2=(4,14,2),(6,10,5)
    for key,category,args in [
        ('z-ordinary',1,mean('ztest',100,.4,2)), ('z-cancel',1,zcancel),
        ('z-cancel-reordered',1,dict(zcancel,data=[1e200,-1e200,3])),
        ('z-near-rounded-null',1,dict(zcancel,data=[1e16,1e16,1e16+2],null=1e16,sigma=10)),
        ('z-huge-difference',1,mean('ztest',1,1e308,1e308,null=-1e308,confidence=.1)),
        ('z-greater',1,mean('ztest',1,10,1,alternative='greater')),
        ('z-less',1,mean('ztest',1,-10,1,alternative='less')), ('z-joint-tail',1,z_extreme),
        ('z-near-one-confidence',1,mean('ztest',1,0,1,confidence=near)),
        ('two-z-one-summary',2,{'op':'twoSampleZ','x':[1,2,4,7],'sigmaX':3,'summaryY':summ(7,2,4),'null':.5}),
        ('two-z-loss',2,two('twoSampleZ',(1,1e16,2),(1,1,2),null=1e16)),
        ('two-z-subnormal',2,two('twoSampleZ',(2,tiny,tiny),(2,0,tiny))),
        ('t-ordinary',3,tp), ('t-cancel',3,{'op':'ttest','data':[1e100,3,-1e100]}),
        ('t-mean-loss',3,{'op':'ttest','data':[1e16,1e16,1e16+2],'null':1e16}),
        ('t-tiny-joint-tail',3,t_extreme),('t-tiny-single-tail',3,dict(t_extreme,alternative='greater')),
        ('t-cauchy',3,mean('ttest',2,0,math.sqrt(2),null=-1e100,alternative='greater',confidence=near)),
        ('t-welch',4,two('twoSampleT',s1,s2,null=1)), ('t-pooled',4,two('twoSampleT',s1,s2,equalVariances=True)),
        ('t-one-constant',4,two('twoSampleT',(4,1,0),(6,0,2))),
        ('t-subnormal-df',4,two('twoSampleT',(2,tiny,tiny),(2,0,tiny))),
        ('t-paired',4,{'op':'pairedT','x':[2,3,7,6,12],'y':[1,2,4,1,5]}),
        ('proportion',5,prop(13,40,null=.25)),('proportion-null-subnormal',5,prop(0,1000000,null=tiny)),
        ('proportion-null-subnormal-one',5,prop(1,1000000,null=tiny)),
        ('proportion-near-one',5,prop(999999,1000000,null=near,alternative='greater')),
        ('two-proportion-pooled',6,prop2(60,100,35,100)),('two-proportion-score',6,prop2(45,80,50,100,null=.1)),
        ('two-proportion-reversed',6,prop2(50,100,45,80,null=-.1,alternative='less')),
        ('two-proportion-near-one',6,prop2(4,5,1,2,null=near)),
        ('two-proportion-near-minus-one',6,prop2(1,2,4,5,null=-near)),
        ('two-proportion-upper-boundary',6,prop2(1,1,1,1,null=1e-30)),
        ('two-proportion-lower-boundary',6,prop2(0,1,0,1,null=tiny)),
        ('independence',7,ind([[10,20],[20,10]])), ('independence-proportional',7,ind([[11,33],[7,21]])),
        ('independence-tiny',7,ind([[1e-300,2e-300],[2e-300,1e-300]])),
        ('independence-wide',7,ind([[1e-250,0],[0,1e250]])), ('independence-total',7,ind([[1e308]*2]*2)),
        ('gof-ordinary',8,gof([30,20,25,25])),('gof-fitted',8,gof([30,20,25,25],estimatedParameters=1)),
        ('gof-huge',8,gof([1e200,3e200],expected=[2e200,2e200])),
        ('gof-tiny',8,gof([1e-300,3e-300],expected=[2e-300,2e-300])),
        ('gof-overflow-total',8,gof([1e308]*3)),('gof-normalized',8,gof([5,4,1],expected=[2,4,4])),
        ('wilson-zero',16,wil(0,5)),('wilson-all',16,wil(5,5)),('wilson-wide',16,wil(5,10,confidence=near)),
        ('wilson-middle',16,wil(11,42,confidence=.9))]:
        submit(key,category,args)
    for key,category,args in [
        ('diagram-z',1,mean('ztest',1,2,1)), ('diagram-z-joint',1,z_extreme),
        ('diagram-z-rounded-up',1,mean('ztest',1,38.48,1)),
        ('diagram-t',3,tp),('diagram-t-joint',3,t_extreme),
        ('diagram-chi',8,gof([15,10,5])),('diagram-chi-singular',8,gof([10,10]))]:
        submit(key,category,dict(args,samples=101,format='svg'),diagram=True)
    for key,category,args,expr in [
        ('formula-z',1,zcancel,'ztest([1e200,3,-1e200],1)'),
        ('formula-two-z',2,two('twoSampleZ',s1,s2),'ztest(4,14,2,6,10,5)'),
        ('formula-t',3,tp,'ttest([2,4,6,8,10]).null(5)'),
        ('formula-two-t',4,two('twoSampleT',s1,s2,null=1),'ttest(4,14,2,6,10,5).null(1)'),
        ('formula-proportion',5,prop(0,1000000,null=tiny),'zproptest(0,1000000).null(5e-324)'),
        ('formula-two-proportion',6,prop2(45,80,50,100,null=.1),'zproptest(45,80,50,100).null(.1)'),
        ('formula-independence',7,ind([[10,20],[20,10]]),'chisqtest([[10,20],[20,10]])'),
        ('formula-gof',8,gof([1e-300,3e-300]),'chisqgof([1e-300,3e-300])')]:
        submit(key,category,args,expression=expr)
    members=[('p','pValue'),('pleft','leftPValue'),('pright','rightPValue'),
             ('score','statistic'),('dof','degreesOfFreedom'),('stderr','standardError'),
             ('conf(.9).confidence','confidenceInterval.confidence'),
             ('conf(.9).lower','confidenceInterval.lower'),('conf(.9).upper','confidenceInterval.upper'),
             ('estimate','estimate')]
    for category,(name,field) in enumerate(members,10):
        submit('member-'+field,category,dict(tp,confidence=.9),expression='ttest([2,4,6,8,10]).null(5).'+name,field=field)
    submit('formula-joint-tail',10,t_extreme,expression='ttest(3,0,sqrt(3)).null(-4.6e161).p',field='pValue')
    submit('formula-tiny-left',11,gof([1e-300,3e-300]),expression='chisqgof([1e-300,3e-300]).pleft',field='leftPValue')
    for key,category,args in [
        ('sigma-zero',1,mean('ztest',4,0,0)),('confidence-zero',1,mean('ztest',2,1,1,confidence=0)),
        ('interval-unresolved',1,mean('ztest',2,0,1,confidence=1e-30)),
        ('z-summary-and-raw',1,mean('ztest',3,0,1,data=[1,2,3])), ('t-constant',3,{'op':'ttest','data':[1,1,1]}),
        ('t-sigma',3,dict(tp,sigma=4)), ('t-zero-df',3,mean('ttest',1,0,1)),
        ('t-invalid-pool',4,two('twoSampleT',s1,s2,equalVariances='false')),
        ('t-no-variance',4,two('twoSampleT',(4,1,0),(4,1,0))),
        ('paired-no-variance',4,{'op':'pairedT','x':[2,3,4],'y':[1,2,3]}),
        ('invalid-proportion',5,prop(2,1,null=.5)), ('boundary-null',5,prop(0,5,null=0)),
        ('two-proportion-no-variance',6,prop2(0,10,0,20)), ('impossible-difference',6,prop2(1,3,2,5,null=1)),
        ('empty-row',7,ind([[0,0],[1,2]])), ('negative-frequency',7,ind([[-1,2],[3,4]])),
        ('zero-total',8,gof([0,0],expected=[1e-30,1e-30])),
        ('different-totals',8,gof([1e-30,2e-30],expected=[1e-30,1e-30])),
        ('no-dof',8,gof([2,4],estimatedParameters=1)), ('wrong-tail',8,gof([4,5,6],alternative='less')),
        ('invalid-chi-null',8,gof([4,5,6],null=3)), ('invalid-chi-ci',8,gof([4,5,6],confidence=.9)),
        ('wilson-unresolved',16,wil(4,12,confidence=1e-30)), ('wilson-boundary-unresolved',16,wil(0,12,confidence=1e-30))]:
        submit(key,category,args,error='operation_error')
    for key,category,expr,error in [
        ('fractional-trial',5,'zproptest(1+1e-20,4).p','domain_error'),
        ('undefined-dof',14,'ztest(2,0,1).dof','domain_error'),
        ('undefined-stderr',15,'chisqgof([3,4]).stderr','domain_error'),
        ('undefined-interval',16,'chisqgof([3,4]).conf(.9)','unsupported_operation')]:
        submit(key,category,{},expression=expr,error=error)

    native=[]
    for family,tests in [('studentT',[(1,0),(1,1),(1,-1e100),(1,1e308),(2,4.6e161),(2,-4.6e161),
        (3,8e107),(3,1e108),(7.25,.33),(14,-12.25),(1.01,1.7e308),(41,1e8),(10**6,38.49)]),
        ('chiSquared',[(1,0),(1,tiny),(1,1e-300),(1,1400),(1,1e308),(2,4),(7,10),(15,110),(512,512),(1024,2048)])]:
        for df,x in tests:
            for i,p in enumerate(tails(family,number(x),number(df))):
                if p is None:continue
                native.append({'family':family,'df':df,'score':x,'side':i,'hex':encoded(p)})
    return {'schemaVersion':1,'reference':'mpmath 1.3.0, rational binary64 inputs, independent regularized beta/gamma and erfc, '
        'quantile inversion, Wilson/Newcombe intervals and constrained binomial likelihood. '
        'Tail probabilities use the independently rounded public score and degrees of freedom.',
        'cases':rows,'nativeCases':native}


if __name__=='__main__':
    assert mp.__version__=='1.3.0'
    data=generate(420)
    assert data==generate(540)
    assert len(data['cases'])==len({x['id'] for x in data['cases']})
    assert {i for row in data['cases'] for i in row['requirements']}=={f'INFER-{i:03}' for i in range(1,20)}
    OUTPUT.write_text(json.dumps(data,indent=2,allow_nan=False)+'\n')
    print('Cases:',len(data['cases']),'Native:',len(data['nativeCases']))
