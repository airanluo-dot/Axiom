from pathlib import Path as P
import json,zipfile,hashlib,sys,subprocess
def digest(b):return hashlib.sha256(b).hexdigest()
def load(p):return json.loads(p.read_bytes())
def check(folder):
    original=load(folder/'evidence-meta.json')
    subset=load(folder/'selection-meta.json')
    out=folder/'selection.zip'
    assert 'sha256:'+digest(out.read_bytes())==subset['digest']and out.stat().st_size==subset['size_in_bytes']
    with zipfile.ZipFile(out)as package:
        assert package.testzip()is None
        assert sorted(package.namelist())==['Receipt.json','UI.zip']
        doc=json.loads(package.read('Receipt.json'))
        assert doc['verified']and len(doc['packets'])==3
        plan=doc['original']
        for k in ['size_in_bytes','name','digest','id']:assert plan[k]==original[k]
        for k in ['head_sha','id']:assert plan['workflow_run'][k]==original['workflow_run'][k]
        assert plan['fingerprint']==load(folder/'PackageReport.json')['sourceFingerprint']
        assert doc['sourceCommit']==load(folder/'PackageReport.json')['merge']
        assert original['name'].endswith(doc['sourceCommit'])
        raw=package.read('UI.zip')
        assert len(raw)==doc['subsetBytes'] and digest(raw)==doc['subsetSHA256']
        result=folder/'selected-members.zip'
        if result.exists():assert result.read_bytes()==raw
        else:result.write_bytes(raw)
        (folder/'SelectedMembers.json').write_bytes(package.read('Receipt.json'))
    with zipfile.ZipFile(result) as selected:
        assert selected.testzip()is None
        assert sorted(doc['files'])==sorted(selected.namelist())
        for name,meta in doc['files'].items():
            raw=selected.read(name)
            assert len(raw)==meta['bytes']and digest(raw)==meta['sha256']
    return {'originalSHA256':plan['digest'][7:],'originalSize':plan['size_in_bytes'],'originalID':plan['id'],'selectionRun':subset['workflow_run']['id'],'selectionArtifact':subset['id'],'selectionSHA256':subset['digest'][7:],'sourceSubsetSHA256':doc['subsetSHA256'],'verifiedOriginalMembers':len(doc['files']),'originalPackets':doc['packets'],'scope':'The read-only GitHub task used the original archive digest and verified all three actual XCTest attachment packets. The local check independently verified selected bytes, not the unselected original data.'}
if __name__=='__main__':
    p=P('/workspace/scratch')/sys.argv[1]
    report=check(p);(p/'VerifiedSelection.json').write_text(json.dumps(report,indent=2)+'\n');print(report['verifiedOriginalMembers'],report['originalID'],report['sourceSubsetSHA256'])
