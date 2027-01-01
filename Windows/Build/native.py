"""Build Axiom's shared math bridge as an x64 UCRT DLL for Swift on Windows."""
from concurrent.futures import ThreadPoolExecutor
import ctypes as C
import hashlib, json, os, re, shutil, subprocess, tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT/'.windows'
REPORTS = WORK/'reports'
DEPS = WORK/'ucrt'
NATIVE = WORK/'native'
BUILD = WORK/'math-build'
DOWNLOADS = WORK/'downloads/math'
LOCK = json.loads((ROOT/'Windows/Build/Native.lock.json').read_bytes())
BRIDGE = ROOT/'Sources/CNativeMath'
SYM = next(x for x in json.loads((ROOT/'ThirdParty/native-math.lock.json').read_bytes())['libraries']
           if x['name'] == 'symengine')


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def run(*args, env=None, cwd=ROOT):
    cmd = list(map(str, args))
    print('>', subprocess.list2cmdline(cmd), flush=True)
    subprocess.run(cmd, check=True, cwd=cwd, env=env)


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def download(item):
    name = item.get('archive') or item['url'].split('/')[-1]
    target = DOWNLOADS/name
    if not target.is_file() or digest(target) != item['sha256']:
        url = item.get('url') or item['source']
        run('curl.exe','-fLsS','--retry','3','--max-time','240','-o',target,url)
    require(digest(target) == item['sha256'], 'Bad package hash: ' + name)
    return target


def unpack(path):
    tmp = BUILD/(path.name+'.tar')
    run(os.environ['AXIOM_ZSTD'],'-q','-d','-f',path,'-o',tmp)
    with tarfile.open(tmp) as tar:
        for item in tar:
            name = item.name.removeprefix('./')
            if not item.isfile() or not name.startswith('ucrt64/'):
                continue
            rel = name[len('ucrt64/'):]
            if not (rel.startswith(('include/', 'share/licenses/')) or
                    (rel.startswith('lib/') and rel.endswith('.dll.a')) or
                    (rel.startswith('bin/') and rel.endswith('.dll'))):
                continue
            out = DEPS/rel
            require(out.resolve().is_relative_to(DEPS.resolve()), 'Invalid member path')
            out.parent.mkdir(parents=True, exist_ok=True)
            with tar.extractfile(item) as inp, out.open('wb') as stream:
                shutil.copyfileobj(inp, stream)
    tmp.unlink()


def setup():
    for d in [DEPS, NATIVE, BUILD, DOWNLOADS, REPORTS]:
        d.mkdir(parents=True,exist_ok=True)
    with ThreadPoolExecutor(5) as pool:
        inputs = list(pool.map(download, LOCK['packages']+[SYM]))
    for path in inputs[:-1]:
        unpack(path)
    for dll in (DEPS/'bin').glob('*.dll'):
        shutil.copyfile(dll,NATIVE/dll.name)
    require((NATIVE/'libflint-24.dll').is_file(),'Missing FLINT image')
    source = BUILD/('symengine-'+SYM['version'])
    if not (source/'CMakeLists.txt').exists():
        with tarfile.open(inputs[-1]) as tar:
            tar.extractall(BUILD,filter='data')
    return source


def verify(symbols):
    with os.add_dll_directory(str(NATIVE)):
        bridge=C.CDLL(str(NATIVE/'AxiomNative.dll'))
        for name in symbols:
            getattr(bridge,name)
        complex_backend=bridge.axiom_complex_backend
        complex_backend.restype=C.c_char_p
        backend=complex_backend().decode()
        require('GNU MPC 1.4.1' in backend,'Unexpected complex backend: '+backend)
        version=bridge.axiom_bigint_backend_version
        version.restype=C.c_char_p
        observed=version().decode()
        require('6.3.0' in observed,'GMP backend identity')
        for n in (0, 2**63-1, -(2**63), -(2**40)+7):
            v=C.c_void_p()
            p=C.c_void_p()
            size=C.c_size_t()
            require(bridge.axiom_bigint_create_i64(C.c_int64(n),C.byref(v))==0 and v.value,'Integer creation')
            try:
                require(bridge.axiom_bigint_copy_decimal(v,C.byref(p),C.byref(size))==0,'Decimal conversion')
                got=C.string_at(p,size.value).decode()
                require(got==str(n),f'LLP64 boundary changed {n} to {got}')
            finally:
                bridge.axiom_native_free(p)
                bridge.axiom_bigint_destroy(v)
    report=dict(gmp=observed,complex=backend,exportCount=len(symbols),exports=symbols,
                runtime={p.name:digest(p) for p in NATIVE.glob('*.dll')},integerBoundaryChecks=4,passed=True)
    (REPORTS/'math.json').write_text(json.dumps(report,indent=2)+'\n')
    print('Executed DLL',observed,len(symbols),flush=True)


def build():
    source = setup()
    gcc = Path(os.environ['AXIOM_GCC_BIN'])
    env = dict(os.environ)
    env['PATH'] = str(DEPS/'bin')+';'+str(gcc)+';'+env['PATH']
    inc = DEPS/'include'
    lib = DEPS/'lib'
    output = BUILD/'sym'
    outlib = lib/'libsymengine.a'
    if not outlib.exists():
        run('cmake','-S',source,'-B',output,'-G','Ninja',
            '-DCMAKE_POLICY_VERSION_MINIMUM=3.5','-DCMAKE_BUILD_TYPE=Release',
            '-DCMAKE_C_COMPILER='+str(gcc/'gcc.exe'),'-DCMAKE_CXX_COMPILER='+str(gcc/'g++.exe'),
            '-DCMAKE_INSTALL_PREFIX='+str(DEPS),'-DCMAKE_PREFIX_PATH='+str(DEPS),
            '-DGMP_INCLUDE_DIR='+str(inc),'-DMPFR_INCLUDE_DIR='+str(inc),
            '-DGMP_LIBRARY='+str(lib/'libgmp.dll.a'),'-DMPFR_LIBRARY='+str(lib/'libmpfr.dll.a'),
            '-DINTEGER_CLASS=gmp','-DBUILD_SHARED_LIBS=OFF','-DBUILD_TESTS=OFF','-DBUILD_BENCHMARKS=OFF',
            '-DWITH_MPFR=ON','-DWITH_SYMENGINE_THREAD_SAFE=ON','-DWITH_SYMENGINE_RCP=ON',
            '-DWITH_LLVM=OFF','-DWITH_ARB=OFF','-DWITH_MPC=OFF','-DWITH_FLINT=OFF',env=env)
        run('cmake','--build',output,'--parallel','4',env=env)
        run('cmake','--install',output,env=env)
    require(outlib.is_file(),'Missing SymEngine static archive')
    flags=['-O2','-fno-fast-math','-DAXIOM_USE_MPC=1','-I'+str(BRIDGE/'include'),'-I'+str(inc)]
    def compile_one(path):
        is_c = path.suffix=='.c'
        obj=BUILD/(path.name+'.o')
        run(gcc/('gcc.exe' if is_c else 'g++.exe'),'-std=c11' if is_c else '-std=c++17',
            *flags,'-c',path,'-o',obj,env=env)
        return obj
    sources=sorted([*BRIDGE.glob('*.c'),*BRIDGE.glob('*.cpp')])
    with ThreadPoolExecutor(4) as pool:
        objects=list(pool.map(compile_one,sources))
    symbols=sorted({s for h in (BRIDGE/'include').glob('*.h')
                    for s in re.findall(r'\b(axiom_[a-zA-Z0-9_]+)\s*\(',h.read_text())})
    require(len(symbols)>=40,'Missing public C symbols')
    definition=BUILD/'AxiomNative.def'
    definition.write_text('LIBRARY AxiomNative.dll\nEXPORTS\n'+'\n'.join(symbols)+'\n',encoding='ascii')
    dll=NATIVE/'AxiomNative.dll'
    run(gcc/'g++.exe','-shared','-o',dll,definition,*objects,outlib,
        lib/'libflint.dll.a',lib/'libmpc.dll.a',lib/'libmpfr.dll.a',lib/'libgmp.dll.a','-lm',env=env)
    run('lib.exe','/nologo','/machine:x64','/def:'+str(definition),'/out:'+str(NATIVE/'AxiomNative.lib'))
    licenses=NATIVE/'Licenses'
    shutil.copytree(DEPS/'share/licenses',licenses,dirs_exist_ok=True)
    shutil.copyfile(source/'LICENSE',licenses/'SymEngine.txt')
    shutil.copyfile(ROOT/'Windows/Build/Native.lock.json',licenses/'Native.lock.json')
    verify(symbols)


if __name__=='__main__':
    build()
