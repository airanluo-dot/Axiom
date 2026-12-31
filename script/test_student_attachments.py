#!/usr/bin/env python3
"""Exercise attachment transport only. No native execution or workspace creation."""
import base64
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from student_attachments import export_evidence, FORMAT, TEST


def main():
    with TemporaryDirectory() as work:
        root=Path(work)
        data=root/'Attachments'
        data.mkdir()
        # This control is deliberately incomplete. It cannot represent a passed UI test.
        payload=json.dumps({'test':TEST.split('/')[1].removesuffix('()'),'status':'transport-control'}).encode()
        record={'name':'UIResults.json','base64':base64.b64encode(payload).decode(),
                'sha256':hashlib.sha256(payload).hexdigest()}
        entry={'suggestedHumanReadableName':'AxiomStudentEvidence_0_352614E0-44B6-45CB-828E-E28F49291111.json','exportedFileName':'ABC.json'}
        def write(entries, attachments=None):
            meta=[{'testIdentifier':TEST,'attachments':[entry] if attachments is None else attachments}]
            (data/'manifest.json').write_text(json.dumps(meta))
            (data/'ABC.json').write_text(json.dumps({'format':FORMAT,'version':1,'files':entries}))

        failures=[]
        for name,records,attachments in [
            ('bad generated name',[record],[dict(entry,suggestedHumanReadableName='AxiomStudentEvidence_0_ABC.json')]),
            ('prefix collision',[record],[dict(entry,suggestedHumanReadableName='AxiomStudentEvidence-other')]),
            ('wrong filename',[record],[dict(entry,exportedFileName='..')]),
            ('no receipt',[],None),('wrong name',[dict(record,name='Documents/StudentWorkflow.axiom')],None),
            ('traversal',[dict(record,name='../report.json')],None),
            ('digest mismatch',[dict(record,sha256='0'*64)],None),
            ('invalid base64',[dict(record,base64='!!')],None),
            ('duplicate file',[record,record],None),('no attachment',[record],[]),
            ('duplicate attachment',[record],[entry,entry]),
            ('outside export',[record],[dict(entry,exportedFileName='../ABC.json')]),
            ('not a png',[record,dict(record,name='failure.png')],None)]:
            write(records,attachments)
            try: export_evidence(root)
            except ValueError: pass
            else: failures.append(name)
            if (root/'UIResults.json').exists() or (root/'Documents').exists():
                raise ValueError('Invalid input created output files')
        write([record])
        try: export_evidence(root, expected_app=Path('/Axiom.app'))
        except ValueError: pass
        else: failures.append('a control packet passed the native gate')
        result=export_evidence(root)
        if (root/'UIResults.json').read_bytes()!=payload or result['files']['UIResults.json']!=record['sha256']:
            failures.append('raw byte identity')
        try: export_evidence(root)
        except ValueError: pass
        else: failures.append('existing file was not rejected')
        if failures:
            raise ValueError('Failed controls '+str(failures))
        print(json.dumps({'controlsPassed':16,'scope':'transport only','nativeExecution':False}))


if __name__=='__main__':
    main()
