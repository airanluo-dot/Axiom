#!/usr/bin/env python3
"""Read immutable original tone receipts; never builds or reruns old products."""
import base64
from hashlib import sha256
import io
import json
import os
from pathlib import Path
import urllib.request
import zipfile

HISTORY = [
    ('baseline-7e074dc', 18316177437, 'aa4c5b4e630492785b4ec49dc3934ef3f7572b67c0352f76c3999644f6383668',
     '7e074dc5e31e1b023dc884fcd1393f77586fafe1'),
    ('shared-497c670', 18315623405, '02af0bac417752913cfdfe3143fedcb321b3b7a10dfc2e09cdb4f33d6d0fc538',
     '497c6702ec2ed8fc04e3ecda60a2075189ab935b'),
]


class ArtifactRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        redirected = super().redirect_request(req, fp, code, msg, headers, newurl)
        if redirected is not None:
            redirected.remove_header('Authorization')
        return redirected


def main():
    token = os.environ['GITHUB_TOKEN']
    output = Path('artifacts/tone/history'); output.mkdir(parents=True, exist_ok=True)
    opener = urllib.request.build_opener(ArtifactRedirect())
    for index, (name, artifact, expected, source) in enumerate(HISTORY):
        request = urllib.request.Request(
            f'https://api.github.com/repos/airanluo-dot/Axiom/actions/artifacts/{artifact}/zip',
            headers={'Authorization': 'Bearer ' + token, 'Accept': 'application/vnd.github+json',
                     'X-GitHub-Api-Version': '2022-11-28'})
        with opener.open(request, timeout=60) as response:
            data = response.read(4_000_001)
        if len(data) > 4_000_000 or sha256(data).hexdigest() != expected:
            raise ValueError('The immutable original artifact identity differs: ' + name)
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            members = [item for item in archive.infolist() if item.filename == 'ReferenceResults.json']
            if len(members) != 1 or members[0].file_size > 2_000_000:
                raise ValueError('The exact original reference receipt is missing or too large')
            raw = archive.read(members[0])
        receipt = json.loads(raw)
        if receipt.get('sourceCommit') != source or receipt.get('caseCount') != 39 or len(receipt.get('results', [])) != 39:
            raise ValueError('The original receipt source or fixed request count differs')
        (output / (name + '-ReferenceResults.json')).write_bytes(raw)
        (output / (name + '.zip')).write_bytes(data)
        print(json.dumps({'history': name, 'sourceCommit': source, 'artifact': artifact,
                          'archiveSHA256': expected, 'receiptSHA256': sha256(raw).hexdigest(),
                          'caseCount': receipt['caseCount'], 'cliPassed': receipt['cliPassed'],
                          'mcpPassed': receipt['mcpPassed'], 'verificationIssues': receipt['verificationIssues']}))
        encoded = base64.b64encode(raw).decode('ascii')
        print(f'AXIOM_TONE_RECEIPT_{index}_BEGIN')
        for offset in range(0, len(encoded), 120):
            print(encoded[offset:offset+120])
        print(f'AXIOM_TONE_RECEIPT_{index}_END')


if __name__ == '__main__':
    main()
