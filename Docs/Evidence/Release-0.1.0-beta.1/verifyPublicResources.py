"""Read-only audit of the downloaded GitHub release and its bundled editable example."""
from pathlib import Path as P
from zipfile import ZipFile,ZIP_DEFLATED
from tempfile import TemporaryDirectory
import sys,json,subprocess,hashlib,plistlib
sys.path.insert(0,str(P.cwd()/'script'))
from installed_docs import materialize
from version import version
from document_handlers import validate_handlers
from test_student_workflow import BOUNDS,EXPRESSIONS,check_plot,check_intersections
from ReadOriginalMacDocuments import request,call
def sha(raw):return hashlib.sha256(raw).hexdigest()
def load(p):return json.loads(p.read_bytes())
def git(*a):return subprocess.check_output(['git',*a],text=True).strip()
folder=P(sys.argv[1]);helpers=P(sys.argv[2]).resolve()
m=load(folder/'BuildManifest.json');download=load(folder/'PublicReadback.json')
tag=git('rev-parse',m['target']+'^{commit}')
assert tag==m['commit']==download['commit']==git('rev-parse','HEAD')
archive=next(folder.glob('Axiom-*.zip'))
report=dict(release=download['release'],sourceCommit=tag,sourceFingerprint=m['sourceFingerprint'],archiveSHA256=sha(archive.read_bytes()),checkerSHA256=sha(P(__file__).read_bytes()),helperSHA256={name:sha((helpers/name).read_bytes()) for name in ['axiom','axiom-mcp']},scope='The app payload was downloaded anonymously from GitHub. Mach-O headers, CRCs and original app resources are read directly on Linux. The embedded example was additionally opened and plotted with native Linux helpers built from the released tree. The separate workflow ran the packaged ARM64 programs on macOS.')
assert next(a['sha256']for a in m['files']if a['name']==archive.name)==report['archiveSHA256']
with ZipFile(archive)as z:
 assert z.testzip() is None
 members=z.namelist();assert len(set(members))==len(members)
 assert all(n.startswith('Axiom.app/')for n in members)
 report['archiveMembers']=len(members)
 report['documentTypes']=validate_handlers(plistlib.loads(z.read('Axiom.app/Contents/Info.plist')))
 prefix='Axiom.app/Contents/Resources/'
 bundle=prefix+'Axiom_AxiomVersion.bundle/Contents/Resources/Version.json'
 assert z.read(bundle)==P('Sources/AxiomVersion/Resources/Version.json').read_bytes()
 expected=materialize();assert set(expected)==set(m['offlineGuides']['files'])
 assert all(z.read(prefix+k)==data and sha(data)==m['offlineGuides']['files'][k]for k,data in expected.items())
 report['offlineFiles']=len(expected)
 for r in m['nativeDependencies']['libraries']:
  assert sha(z.read('Axiom.app/'+r['path']))==r['sha256']
 report['bundledLibraries']=[r['path'] for r in m['nativeDependencies']['libraries']]
 resources=m['offlineFormulaModel']['bundledFiles']
 for r in resources:
  data=z.read(prefix+'FormulaRecognition/'+r['path'])
  assert sha(data)==r['sha256']and len(data)==r['bytes']
 report['formulaFiles']=len(resources)
 item='Examples/ParabolaAndLine.axiom';sample=z.read(prefix+item)
 assert sample==P(item).read_bytes()
 doc=json.loads(sample);assert [b['source']for b in doc['blocks']]==EXPRESSIONS
 report.update(example=item,exampleSHA256=sha(sample),expressions=EXPRESSIONS)
assert json.loads(subprocess.check_output([helpers/'axiom','--version']))['build']==str(m['build'])
received={};records={}
with TemporaryDirectory()as temp,ZipFile(folder/'ExampleReadback.zip','w',ZIP_DEFLATED,compresslevel=9)as z:
 work=P(temp)
 p=work/'学生文档 重新打开.axiom';p.write_bytes(sample)
 for protocol in ['CLI','MCP']:
  x=call(helpers,protocol,[request('example','document.open',path=str(p))],work,z,'document')['example']
  assert x==doc
  jobs=[request('compare','analyze',path=str(p),blockID=x['blocks'][0]['id'])]
  for i,b in enumerate(x['blocks']):jobs.append(request('plot'+str(i),'plot2d',expression=b['source'],document=x,bounds=BOUNDS,samples=64))
  r=call(helpers,protocol,jobs,work,z,'plots')
  received[protocol]=r
  checked=check_intersections(r['compare'])
  assert r['compare']['selection']['comparisonIDs']==[x['blocks'][1]['id']]
  records[protocol]=dict(points=checked['points'],curves=[check_plot(r['plot'+str(i)],i)for i in range(2)],originalFileUnchanged=p.read_bytes()==sample)
  assert records[protocol]['originalFileUnchanged']
 z.write(P(__file__),P(__file__).name);z.write(P(__file__).parent/'ReadOriginalMacDocuments.py','ReadOriginalMacDocuments.py')
assert received['CLI']==received['MCP']
report.update(checks=records,transcriptsSHA256=sha((folder/'ExampleReadback.zip').read_bytes()),crossProtocolEqual=True,passed=True)
(folder/'PublicResources.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(report['offlineFiles'],report['formulaFiles'],report['bundledLibraries'],[(q['x'],q['y'])for q in records['CLI']['points']],[s['pointCount']for s in records['CLI']['curves']])
