"""Build the native per-user Windows Installer database and embedded cabinet.

Uses Windows Installer and the CPython 3.12 build-host bindings only. There is
no custom installer executable, script action, downloaded payload, or service.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'script'))
from version import version
from release_history import canonical_tag

UPGRADE_CODE = '{9B21D719-5F22-4F62-9446-7A0EDCDF8D5B}'
NAMESPACE = uuid.UUID(UPGRADE_CODE)


def identifier(key):
    return '{' + str(uuid.uuid5(NAMESPACE, key)).upper() + '}'


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def short_name(item, index):
    # Stable unique short names, even for the App SDK language and data files.
    ext = re.sub('[^A-Za-z0-9]', '', Path(item).suffix.upper())[:3]
    return f'A{index:07X}' + ('.'+ext if ext else '') + '|' + item


def payload(folder):
    if not folder.is_dir():
        raise ValueError(f'No staged program in {folder}')
    files = {}
    for file in sorted(folder.rglob('*')):
        if file.is_symlink():
            raise ValueError('No links in the installer')
        if file.is_dir() or file.suffix.lower() in ('.pdb', '.ilk', '.lib', '.exp', '.obj', '.map', '.iobj', '.ipdb'):
            continue
        rel = file.relative_to(folder).as_posix()
        # WinUI restores optional control projections transitively. The
        # desktop uses neither a web view nor a browser engine.
        if rel.lower().startswith('microsoft.web.webview2.'):
            continue
        if '|' in rel or not rel.isascii() or len(rel)>184 or rel.lower() in files:
            raise ValueError(f'Invalid or duplicate installer path {rel}')
        files[rel.lower()] = dict(path=rel, size=file.stat().st_size, sha256=digest(file))
    for needed in ('Axiom.exe','Axiom.pri','Microsoft.UI.Xaml.dll','bin/axiom.exe','bin/axiom-mcp.exe',
                   'bin/AxiomNative.dll','bin/AxiomRender.dll','bin/libmpc-3.dll','bin/vision/AxiomVision.dll','bin/vision/encoder.onnx','bin/vision/decoder.onnx',
                   'bin/vision/tokens.txt','bin/vision/onnxruntime.dll','Examples/Intersections.axiom','Assets/Axiom.ico'):
        if needed.lower() not in files:
            raise ValueError('Missing '+needed)
    return list(files.values())


def ui(m, db):
    m.add_data(db,'TextStyle',[
        ('Normal','Segoe UI',9,None,None),('Heading','Segoe UI',16,None,1),
        ('Small','Segoe UI',8,None,None)])
    m.add_data(db,'InstallUISequence',[
        ('FindRelatedProducts',None,25),('LaunchConditions',None,100),
        ('CostInitialize',None,800),('FileCost',None,900),('CostFinalize',None,1000),
        ('Welcome','NOT Installed',1100),('Maintenance','Installed AND NOT REMOVE AND NOT REINSTALL',1120),
        ('Progress',None,1200),('ExecuteAction',None,1300),('Complete',None,-1),
        ('Failure',None,-3),('Cancelled',None,-2)])
    def heading(dialog, title, text):
        dialog.text('Heading',18,17,337,32,3,'{\\Heading}'+title)
        dialog.text('Explanation',19,61,330,80,3,text)
        dialog.line('Divider',0,153,370,1)
    dlg=m.Dialog(db,'Welcome',50,50,370,196,3,'[ProductName]','Install','Install','Cancel')
    heading(dlg,'Install Axiom for Windows',
            'Install [ProductName] for your Windows account. Includes the offline calculation engine, '
            'desktop app, CLI and MCP. No sign-in is required.\n\n[INSTALLDIR]')
    dlg.pushbutton('Install',208,165,71,20,3,'&Install','Cancel').event('EndDialog','Return')
    dlg.pushbutton('Cancel',285,165,67,20,3,'Cancel','Install').event('EndDialog','Exit')
    dlg=m.Dialog(db,'Maintenance',50,50,370,196,3,'[ProductName]','Cancel','Cancel','Cancel')
    heading(dlg,'Manage Axiom','Axiom is installed. You can repair the program or remove it. Your saved workspaces will be kept.')
    remove=dlg.pushbutton('Remove',18,165,71,20,3,'&Remove','Repair')
    remove.event('Remove','ALL',ordering=1)
    remove.event('EndDialog','Return',ordering=2)
    repair=dlg.pushbutton('Repair',208,165,71,20,3,'Re&pair','Cancel')
    repair.event('ReinstallMode','amus',ordering=1)
    repair.event('Reinstall','ALL',ordering=2)
    repair.event('EndDialog','Return',ordering=3)
    dlg.pushbutton('Cancel',285,165,67,20,3,'Cancel','Remove').event('EndDialog','Exit')
    dlg=m.Dialog(db,'Progress',50,50,370,160,1,'[ProductName]','Message',None,None)
    dlg.text('Message',18,20,330,32,3,'{\\Heading}Axiom')
    dlg.text('Wait',18,64,330,28,3,'Updating program files. Please wait...')
    progress=dlg.control('ProgressBar','ProgressBar',18,100,334,12,1,None,None,None,None)
    progress.mapping('SetProgress','Progress')
    for name,title,body in [
        ('Complete','Setup complete','You can find installed apps in the Windows Start menu.'),
        ('Failure','Setup failed','Windows Installer could not complete setup. Check the installation log for details.'),
        ('Cancelled','Setup cancelled','Setup was interrupted before it could finish.')]:
        dlg=m.Dialog(db,name,50,50,370,196,3,'[ProductName]','Close','Close','Close')
        heading(dlg,title,body)
        dlg.pushbutton('Close',282,165,70,20,3,'&Close','Close').event('EndDialog','Return')


def build(folder,out,report):
    import msilib as m
    from msilib import schema, sequence
    if not m.AMD64 or sys.version_info[:2]!=(3,12):
        raise ValueError('Build with the x64 Windows CPython 3.12 toolchain')
    v=version()
    v['tag']=canonical_tag(v,platform='windows')
    if v['build']>65535 or max(v['major'],v['minor'])>255:
        raise ValueError('Version is outside the MSI range')
    files=payload(folder)
    title=f"{v['title']} (Build {v['build']}, x64)"
    version_msi=f"{v['major']}.{v['minor']}.{v['build']}"
    product=identifier('Axiom.Windows.x64/'+v['semver']+'/'+str(v['build']))
    name=f"Axiom-{v['semver']}-Windows-x64-{v['build']}.msi"
    out.mkdir(parents=True,exist_ok=True)
    dest=out/name
    if dest.exists():
        raise FileExistsError(f'Staging output exists: {dest}')
    db=m.init_database(str(dest),schema,title,product,version_msi,'Axiom contributors')
    summary=db.GetSummaryInformation(6)
    summary.SetProperty(m.PID_TEMPLATE,'x64;1033')
    summary.SetProperty(m.PID_PAGECOUNT,500)
    # Compressed long file names, standard user permissions.
    summary.SetProperty(m.PID_WORDCOUNT,2|8)
    summary.SetProperty(m.PID_APPNAME,'Axiom Windows build')
    summary.Persist()
    del summary
    m.add_data(db,'Property',[
        ('UpgradeCode',UPGRADE_CODE),('DefaultUIFont','Normal'),('INSTALLLEVEL','1'),
        ('SecureCustomProperties','OLDERAXIOM;NEWERAXIOM'),
        ('ARPNOMODIFY','1'),('ARPPRODUCTICON','Axiom.ico'),
        ('ARPURLINFOABOUT','https://github.com/airanluo-dot/Axiom'),
        ('ARPCONTACT','Axiom contributors')])
    m.add_data(db,'Icon',[('Axiom.ico',m.Binary(str(folder/'Assets/Axiom.ico')))])
    m.add_data(db,'LaunchCondition',[
        ('Installed OR VersionNT64','Axiom requires Windows with x64 application support.'),
        ('Installed OR NOT NEWERAXIOM','A newer build of Axiom is already installed.')])
    m.add_data(db,'Upgrade',[
        (UPGRADE_CODE,None,version_msi,None,1,None,'OLDERAXIOM'),
        (UPGRADE_CODE,version_msi,None,None,2|256,None,'NEWERAXIOM')])
    # A major upgrade removes the previous version inside the transaction,
    # before copying new files. Windows Installer rolls back failed changes.
    execute=[(action,condition,({'FindRelatedProducts':25,'RemoveExistingProducts':1510}.get(action,n)))
             for action,condition,n in sequence.InstallExecuteSequence]
    m.add_data(db,'InstallExecuteSequence',execute)
    m.add_data(db,'AdminExecuteSequence',sequence.AdminExecuteSequence)
    m.add_data(db,'AdvtExecuteSequence',sequence.AdvtExecuteSequence)
    ui(m,db)
    dirs=[('TARGETDIR',None,'SourceDir'),('LocalAppDataFolder','TARGETDIR','.'),
          ('Applications','LocalAppDataFolder','Programs'),('INSTALLDIR','Applications','Axiom'),
          ('ProgramMenuFolder','TARGETDIR','.')]
    directory_ids={Path('.'): 'INSTALLDIR'}
    def directory(rel):
        if rel not in directory_ids:
            parent=directory(rel.parent)
            key='D%d'%len(dirs)
            dirs.append((key,parent,short_name(rel.name,len(dirs))))
            directory_ids[rel]=key
        return directory_ids[rel]
    cab=m.CAB('Axiom.cab')
    components=[]
    rows=[]
    application=None
    for i,record in enumerate(files,1):
        rel=Path(record['path'])
        key=f'F{i}'
        component=f'C{i}'
        if rel.as_posix()=='Axiom.exe':
            application=key
        components.append((component,identifier('file/'+rel.as_posix().lower()),directory(rel.parent),256,None,key))
        idx,key=cab.append(str(folder/rel),rel.name,key)
        rows.append((key,component,short_name(rel.name,i),record['size'],None,None,512,idx))
    if not application:
        raise ValueError('Missing Axiom.exe')
    m.add_data(db,'Directory',dirs)
    m.add_data(db,'Feature',[('Desktop',None,'Axiom','Native Windows x64 desktop',1,1,'INSTALLDIR',0)])
    components.append(('Integration',identifier('user/registration'),'INSTALLDIR',256|4,None,'UserMarker'))
    m.add_data(db,'Component',components)
    m.add_data(db,'FeatureComponents',[('Desktop',c[0])for c in components])
    m.add_data(db,'File',rows)
    app=f'[#{application}]'
    cls=r'Software\Classes'
    prog=cls+r'\Axiom.Workspace'
    reg=[('UserMarker',r'Software\Axiom\Windows','InstallDir','[INSTALLDIR]'),
         ('DocumentType',prog,None,'Axiom math workspace'),
         ('Icon',prog+r'\DefaultIcon',None,'"'+app+'",0'),
         ('Command',prog+r'\shell\open\command',None,'"'+app+'" "%1"'),
         ('OpenWith',cls+r'\.axiom\OpenWithProgids','Axiom.Workspace',''),
         ('Application',cls+r'\Applications\Axiom.exe\shell\open\command',None,'"'+app+'" "%1"'),
         ('Supported',cls+r'\Applications\Axiom.exe\SupportedTypes','.axiom',''),
         ('AppPath',r'Software\Microsoft\Windows\CurrentVersion\App Paths\Axiom.exe',None,app)]
    m.add_data(db,'Registry',[(k,1,path,n,v,'Integration')for k,path,n,v in reg])
    m.add_data(db,'Shortcut',[('Start','ProgramMenuFolder','Axiom','Integration',app,None,
                                'Axiom math workspace',None,'Axiom.ico',0,1,'INSTALLDIR')])
    cab.commit(db)
    db.Commit()
    del db
    metadata={'version':v,'productCode':product,'upgradeCode':UPGRADE_CODE,'productVersion':version_msi,
              'name':name,'fileSize':dest.stat().st_size,'sha256':digest(dest),'files':files,
              'commit':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
              'tree':subprocess.check_output(['git','rev-parse','HEAD^{tree}'],text=True).strip()}
    (out/'SHA256SUMS.txt').write_bytes(f"{metadata['sha256']}  {name}\n".encode())
    report.write_text(json.dumps(metadata,indent=2)+'\n',encoding='utf-8')
    print(name,metadata['fileSize'],metadata['sha256'],len(files),'files')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--folder',type=Path,default=ROOT/'.windows/desktop/Release')
    parser.add_argument('--out',type=Path,default=ROOT/'.windows/distribution')
    parser.add_argument('--report',type=Path,default=ROOT/'.windows/reports/installer.json')
    args=parser.parse_args()
    build(args.folder.resolve(),args.out.resolve(),args.report.resolve())
