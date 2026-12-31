#!/usr/bin/env python3
"""Verify elementary zeros, finite endpoints, extrema and signed limits through both helpers."""
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE=ROOT/'Docs/ValidationCases/ElementaryGraphs.json'


def hx(value):
    if type(value) not in (int,float):
        raise ValueError('Expected a numeric coordinate')
    return float(value).hex() if value else (0.).hex()


def check(case,output,error):
    if error is not None:
        return ['Unexpected error: '+str(error)]
    expected=case['expected']
    issues=[]
    def compare(key,values):
        if values!=expected[key]:
            issues.append(key+' differs. Expected '+str(expected[key])+' received '+str(values))
    try:
        points=[p for p in output['keyPoints'] if p['kind']!='verticalIntercept']
        compare('points',sorted([[hx(p['x']),hx(p['y']),p['kind'],p.get('contactOrder')==2] for p in points]))
        if any(not p['isProven'] or not p.get('exactX') or not p.get('exactY') or not p['method'] for p in points):
            issues.append('Missing proof, analytic location or value')
        if not output['domainConditionsComplete']:
            issues.append('The direct real-elementary domain should be inspectable')
        report=output['elementary']
        compare('vertical',sorted([[hx(p['x']),p.get('leftLimit'),p.get('rightLimit'),p.get('poleOrder')]
                                  for p in report['verticalAsymptotes']]))
        compare('horizontal',sorted([[p['direction'],hx(p['y'])] for p in report['horizontalAsymptotes']]))
        if any(not p['method'] or not p['exactX'] for p in report['verticalAsymptotes']):
            issues.append('Missing exact location for a vertical asymptote')
        if any(not p['exactY'] for p in report['horizontalAsymptotes']):
            issues.append('Missing exact finite end limit')
        if sorted(hx(x) for x in output['excludedCandidates'])!=sorted(p[0] for p in expected['vertical']):
            issues.append('Excluded candidates lost one or more asymptotes')
        for key,locations in [('zeros',[p[0] for p in expected['points'] if p[2]=='zero']),
                              ('stationaryCandidates',[p[0] for p in expected['points'] if p[3]])]:
            solved=output[key]
            if key=='zeros' and not expected['enumerateZeros']:
                if solved['isComplete'] or solved['status']!='undetermined' or solved['roots']:
                    issues.append('The original numerical-only zero search was promoted to a proof')
                continue
            if not solved['isComplete'] or solved['status']!=('finite' if locations else 'none') or (
                sorted(map(hx,solved['roots']))!=sorted(locations) or len(solved['exactRoots'])!=len(locations)):
                issues.append('Inconsistent '+key+' set')
    except (KeyError,TypeError,ValueError,ArithmeticError) as exc:
        issues.append('Invalid graph report: '+str(exc))
    return issues


if __name__=='__main__':
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT/'artifacts/elementary-graphs/ReferenceResults.json'))
