#!/usr/bin/env python3
"""Check finite graph features at exact rational and quadratic locations, with original exclusions."""
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE=ROOT/'Docs/ValidationCases/GraphContacts.json'
CONTACTS={'stationary','stationaryInflection','boundaryCandidate','localMinimum','localMaximum'}


def check(case,output,error):
    if error is not None:
        return ['Unexpected operation error '+str(error)]
    target=case['expected']
    issues=[]

    def match(formula, observed, label):
        if formula!=observed:
            issues.append(label+' differs. Expected '+str(formula)+' but received '+str(observed))

    try:
        match(target['classification'],output['classification'],'Classification')
        if not target['rational']:return issues
        record=output['rational']
        match(True,output['domainConditionsComplete'],'Exact domain')
        match(target['empty'],record['domainIsEmpty'],'Empty domain')
        match(target['realPoleCount'],record.get('realPoleCount'),'Global pole count')
        match(target['realExclusionCount'],record.get('realExclusionCount'),'Distinct global exclusions')
        match(target['end'],record.get('asymptote',{}).get('kind'),'End behavior')
        match(sorted(float(x).hex() for x in target['holeLocations']),
              sorted(float(h['x']).hex() for h in record['holes']),'Actual holes')
        if not target['empty']:
            match(sorted((p['x']['text'],p['x']['bits'],p['left'],p['right'],p['order']) for p in target['poles']),
                  sorted((p['exactX'],float(p['x']).hex(),p['leftLimit'],p['rightLimit'],p['poleOrder'])
                         for p in record['verticalAsymptotes']),'In-range poles and one-sided limits')
        points=[p for p in output['keyPoints'] if p['kind'] in CONTACTS]
        match(sorted((p['x']['text'],p['x']['bits'],p['y']['text'],p['y']['bits'],p['kind'],p['order'],True)
                     for p in target['contacts']),
              sorted((p.get('exactX',''),float(p['x']).hex(),p.get('exactY',''),float(p['y']).hex(),
                      p['kind'],p.get('contactOrder'),p['isProven']) for p in points),'Stationary and boundary points')
        if not all(p['method'] for p in points):
            issues.append('Missing contact justification')
    except (ArithmeticError,IndexError,TypeError,KeyError,ValueError) as exc:
        issues.append('Missing or invalid feature fields: '+str(exc))
    return issues


if __name__=='__main__':
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__,default_output=ROOT/'artifacts/graph-contacts/ReferenceResults.json'))
