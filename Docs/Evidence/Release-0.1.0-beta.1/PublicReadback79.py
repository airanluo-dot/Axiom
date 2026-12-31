"""Additional public release check. Stream the two public files and verify the zip tree without executing the app."""
from pathlib import Path, PurePosixPath
import hashlib,json,os,plistlib,stat,struct,subprocess,sys,tempfile,unicodedata,urllib.request,urllib.parse,zipfile
from datetime import datetime,timezone
root=Path.cwd()
sys.path.insert(0,str(root/'script'))
from release_gate import source_fingerprint
from distribution import MANIFEST,CHECKSUMS,checksum,names,read_json,require,validate_source,verify_payload
from verify_published_release import validate_public_metadata
from version import version
from document_handlers import validate_handlers

REPO='airanluo-dot/Axiom'

def inspect_archive(path,manifest):
    rows={};length=0;headers={};targets={}
    with zipfile.ZipFile(path)as z:
        contents=[i for i in z.infolist() if i.filename.startswith('Axiom.app/') and i.filename!='Axiom.app/']
        require(contents and len(contents)<50000,'Unexpected ZIP directory')
        require(sum(i.file_size for i in contents)<2048*1024*1024,'Unexpected unpacked size')
        for entry in contents:
            name=unicodedata.normalize('NFC',entry.filename[len('Axiom.app/'):].rstrip('/'))
            require(name not in rows and not PurePosixPath(name).is_absolute() and '..'not in PurePosixPath(name).parts,'Ambiguous zip member')
            mode=entry.external_attr>>16
            if entry.is_dir():
                rows[name]=['directory'];continue
            if stat.S_ISLNK(mode):
                dest=unicodedata.normalize('NFC',z.read(entry).decode())
                target=os.path.normpath(os.path.join(os.path.dirname(name),dest))
                require(not os.path.isabs(target) and '..'not in PurePosixPath(target).parts,'Link escapes app')
                rows[name]=['link',dest];targets[name]=target;continue
            require(stat.S_ISREG(mode),'Unidentified ZIP member: '+name)
            h=hashlib.sha256(); size=0; first=b''
            with z.open(entry)as stream:
                for block in iter(lambda:stream.read(1024**2),b''):
                    if not first:first=block[:32]
                    h.update(block);size+=len(block)
            require(size==entry.file_size,'Truncated zip member')
            length+=size
            rows[name]=['file',size,bool(mode&0o111),h.hexdigest()]
            if name in ('Contents/MacOS/Axiom','Contents/Helpers/axiom','Contents/Helpers/axiom-mcp'):
                require(mode&0o111 and len(first)==32,'Not an executable: '+name)
                magic,cpu,subtype,kind=struct.unpack_from('<IIII',first)
                require(magic==0xfeedfacf and cpu==0x100000c and kind==2,'Unexpected Mach-O type')
                headers[name]=dict(architecture='arm64',fileType='MH_EXECUTE',bytes=size,sha256=h.hexdigest())
        info=plistlib.loads(z.read('Axiom.app/Contents/Info.plist'))
    require(len(headers)==3,'Missing ARM64 helpers')
    require(info.get('CFBundleIdentifier')=='io.github.airanluo-dot.Axiom' and info.get('CFBundleVersion')==str(manifest['build']) and info.get('AxiomReleaseVersion')==manifest['release'] and info.get('AxiomDisplayVersion')==manifest['title'],'Wrong release in Info.plist')
    # Some zip writers only store non-empty directories implicitly.
    for k in list(rows):
        for p in PurePosixPath(k).parents:
            if str(p)!='.':rows.setdefault(str(p),['directory'])
    require(all(t in rows for t in targets.values()),'Broken in-bundle link')
    encoded=json.dumps(rows,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()
    tree={'sha256':hashlib.sha256(encoded).hexdigest(),'entries':len(rows),'fileBytes':length}
    require(manifest['applicationTree']==tree,'ZIP app tree mismatch '+repr(tree))
    return dict(headers=headers,documentHandlerRanks=validate_handlers(info),applicationTree=tree,appIdentifier=info['CFBundleIdentifier'],minimumOS=info['LSMinimumSystemVersion'])

def network_read(asset,dest):
    url=asset['browser_download_url']
    size=asset['size']
    require(0<size<2**31,'Unexpected release size')
    if dest.is_file() and dest.stat().st_size==size and 'sha256:'+checksum(dest)==asset.get('digest'):
        return
    request=urllib.request.Request(url,headers={'User-Agent':'Axiom-Public-Readback','Accept':'application/octet-stream'})
    with tempfile.NamedTemporaryFile(dir=dest.parent,delete=False)as stream,urllib.request.urlopen(request,timeout=240)as response:
        require(response.status==200 and urllib.parse.urlsplit(response.geturl()).scheme=='https','Unexpected response')
        count=0
        for chunk in iter(lambda:response.read(1024**2),b''):
            count+=len(chunk);require(count<=size,'Public asset exceeds its reported size')
            stream.write(chunk)
        require(count==size,'Truncated asset '+asset['name'])
        temporary=stream.name
    os.replace(temporary,dest)

def main():
    v=version()
    tag=v['tag'];head=sys.argv[1];folder=Path(sys.argv[2]);folder.mkdir(parents=True,exist_ok=True)
    ref='refs/tags/'+tag
    refs=subprocess.check_output(['git','ls-remote','--tags','origin',ref,ref+'^{}'],text=True)
    values={line.split()[1]:line.split()[0]for line in refs.splitlines()}
    require(ref in values and values.get(ref+'^{}',values[ref])==head,'No public tag on selected main commit')
    require(subprocess.check_output(['git','rev-parse',head+'^{tree}'],text=True).strip()==subprocess.check_output(['git','rev-parse','HEAD^{tree}'],text=True).strip(),'Current source differs from the published tree')
    meta=json.loads(subprocess.check_output(['gh','api','repos/'+REPO+'/releases/tags/'+tag],text=True))
    assets=meta['assets']
    require(len(assets)==4 and {item['name']for item in assets}==set(names(v))|{CHECKSUMS,MANIFEST},'Missing or unexpected assets')
    require(meta['prerelease'] is True and meta['draft'] is False and meta['name']==v['title'],'Not the public trial')
    for asset in sorted(assets,key=lambda a:a['size']):
        name=asset['name']
        require(asset['browser_download_url']=='https://github.com/'+REPO+'/releases/download/'+tag+'/'+name,'Unexpected link')
        try:
            network_read(asset,folder/name)
        except Exception as e:
            # Never print a temporary signed redirect target.
            print('Public read failed',name,type(e).__name__,getattr(e,'code',None),flush=True)
            return 1
        print(name,(folder/name).stat().st_size,checksum(folder/name),flush=True)
    notes=(root/'Docs/ReleaseNotes'/(tag+'.md')).read_text()
    validate_public_metadata(meta,v,folder,notes)
    manifest=read_json(folder/MANIFEST)
    validate_source(manifest,v,head,source_fingerprint())
    checked=verify_payload(folder,v,manifest)
    dmg,archive=names(v)
    with (folder/dmg).open('rb')as f:
        f.seek(-512,2);require(f.read(4)==b'koly','No Apple disk image trailer')
    inspected=inspect_archive(folder/archive,manifest)
    result={'timestamp':datetime.now(timezone.utc).isoformat(),'release':meta['html_url'],'tag':tag,'commit':head,'title':meta['name'],'prerelease':meta['prerelease'],'build':v['build'],'manifestSHA256':checksum(folder/MANIFEST),'checksumsSHA256':checksum(folder/CHECKSUMS),'files':checked,'zip':inspected,'dmgTrailer':'koly','scope':'Independent web-facing link check plus ZIP and Mach-O header inspection. No local execution on Mac is claimed.','passed':True}
    (folder/'PublicReadback.json').write_text(json.dumps(result,indent=2)+'\n')
    print('Verified:',result['release'])
    return 0

if __name__=='__main__':raise SystemExit(main())
