"""Replay the immutable Build 84 review function against the verified Build 85 MSI.

This is a bounded diagnostic on a disposable hosted Windows runner. It does not
build or change the application, change security policy, or collect memory dumps.
"""
import argparse
import ast
import base64
import ctypes
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import threading
import time
import traceback
import types

ROOT = Path(__file__).resolve().parents[2]
ORIGINAL = 'a00e5bd0ab1fe519a715456177d13bf3c46e41b1'
CANDIDATE = '10c6e06f08e0a13b44e702c32a72dfeb7b549093'
CANDIDATE_TREE = '6fbb1cb2efbc8173f79afe0e4de8898d651a2825'
MSI_SHA256 = '768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140'
ORIGINAL_BLOB = '2c239d810af346aca0ccc6b43eeb7ff6e83f1b94'
STROKES_SHA256 = '1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as source:
        for chunk in iter(lambda: source.read(1024*1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def save(path, value):
    Path(path).write_text(json.dumps(value, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, timeout=30)


def original_function():
    source = git('show', ORIGINAL+':Windows/Tests/recognition.py')
    blob = git('rev-parse', ORIGINAL+':Windows/Tests/recognition.py').decode().strip()
    if blob != ORIGINAL_BLOB:
        raise ValueError('The original review source blob changed')
    module = ast.parse(source, filename='Build84/Windows/Tests/recognition.py')
    nodes = [node for node in module.body if isinstance(node, ast.FunctionDef) and node.name == 'review']
    if len(nodes) != 1:
        raise ValueError('Expected the original review function exactly once')
    node = nodes[0]
    code = compile(ast.Module(body=[node], type_ignores=[]), 'Build84/Windows/Tests/recognition.py', 'exec')
    return code, ast.get_source_segment(source.decode('utf-8'), node), dict(
        commit=ORIGINAL, fileBlob=blob, fileSHA256=sha(source))


class FileTime(ctypes.Structure):
    _fields_ = [('low', ctypes.c_uint32), ('high', ctypes.c_uint32)]
    def milliseconds(self):
        return ((self.high << 32) | self.low)/10000


class MemoryStatus(ctypes.Structure):
    _fields_ = [('length', ctypes.c_uint32), ('load', ctypes.c_uint32),
                ('totalPhysical', ctypes.c_uint64), ('availablePhysical', ctypes.c_uint64),
                ('totalPageFile', ctypes.c_uint64), ('availablePageFile', ctypes.c_uint64),
                ('totalVirtual', ctypes.c_uint64), ('availableVirtual', ctypes.c_uint64),
                ('availableExtendedVirtual', ctypes.c_uint64)]


class ProcessMemory(ctypes.Structure):
    _fields_ = [('cb', ctypes.c_uint32), ('pageFaultCount', ctypes.c_uint32)] + [
        (name, ctypes.c_size_t) for name in ('peakWorkingSet', 'workingSet', 'peakPagedPool', 'pagedPool',
        'peakNonPagedPool', 'nonPagedPool', 'pageFile', 'peakPageFile', 'privateUsage')]


class WinMetrics:
    def __init__(self):
        self.dll = ctypes.WinDLL('kernel32', use_last_error=True)
        self.dll.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MemoryStatus)]
        self.dll.GlobalMemoryStatusEx.restype = ctypes.c_int
        self.dll.GetProcessTimes.argtypes = [ctypes.c_void_p]+[ctypes.POINTER(FileTime)]*4
        self.dll.GetProcessTimes.restype = ctypes.c_int
        self.dll.K32GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(ProcessMemory), ctypes.c_uint32]
        self.dll.K32GetProcessMemoryInfo.restype = ctypes.c_int
        self.dll.PeekNamedPipe.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint32,
            ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32), ctypes.c_void_p]
        self.dll.PeekNamedPipe.restype = ctypes.c_int

    def peek(self, pipe):
        import msvcrt
        buffer = ctypes.create_string_buffer(4096)
        copied, available = ctypes.c_uint32(), ctypes.c_uint32()
        ok = self.dll.PeekNamedPipe(msvcrt.get_osfhandle(pipe.fileno()), buffer, len(buffer),
            ctypes.byref(copied), ctypes.byref(available), None)
        if not ok:
            return dict(win32Error=ctypes.get_last_error())
        return dict(availableBytes=available.value, peekedBytes=copied.value,
                    prefixBase64=base64.b64encode(buffer.raw[:copied.value]).decode('ascii'), consumedBytes=0)

    def sample(self, process, stderr_pipe):
        result = dict(pid=process.pid, exitCode=process.poll())
        host = MemoryStatus(); host.length = ctypes.sizeof(host)
        if self.dll.GlobalMemoryStatusEx(ctypes.byref(host)):
            result['host'] = dict(memoryLoadPercent=host.load, totalPhysicalBytes=host.totalPhysical,
                availablePhysicalBytes=host.availablePhysical, availablePageFileBytes=host.availablePageFile)
        else:
            result['hostError'] = ctypes.get_last_error()
        handle = int(process._handle)  # Owned Popen handle, never another user's process.
        creation, exit_time, kernel, user = FileTime(), FileTime(), FileTime(), FileTime()
        if self.dll.GetProcessTimes(handle, ctypes.byref(creation), ctypes.byref(exit_time), ctypes.byref(kernel), ctypes.byref(user)):
            result['cpu'] = dict(kernelMilliseconds=kernel.milliseconds(), userMilliseconds=user.milliseconds())
        else:
            result['cpuError'] = ctypes.get_last_error()
        if result['exitCode'] is None:
            memory = ProcessMemory(); memory.cb = ctypes.sizeof(memory)
            if self.dll.K32GetProcessMemoryInfo(handle, ctypes.byref(memory), memory.cb):
                result['process'] = dict(workingSetBytes=memory.workingSet, peakWorkingSetBytes=memory.peakWorkingSet,
                    privateBytes=memory.privateUsage, pageFaultCount=memory.pageFaultCount)
            else:
                result['processMemoryError'] = ctypes.get_last_error()
        if stderr_pipe is not None:
            # There is no stderr reader while sampling. Never peek stdout:
            # its synchronous readline can be pending on another thread.
            result['stderrPipe'] = self.peek(stderr_pipe)
        return result


class Sampler:
    def __init__(self, process, folder, state, *, stderr_pipe=None):
        self.process, self.stderr_pipe, self.state = process, stderr_pipe, state
        self.api, self.started = WinMetrics(), time.perf_counter()
        self.lock, self.stopped = threading.Lock(), threading.Event()
        self.stream = (folder/'metrics.ndjson').open('wb', buffering=0)
        self.errors = []
        self.thread = threading.Thread(target=self.loop, daemon=True)
        self.thread.start()

    def snapshot(self, reason='periodic'):
        result = self.api.sample(self.process, self.stderr_pipe)
        result.update(milliseconds=round((time.perf_counter()-self.started)*1000, 3), reason=reason, state=self.state())
        with self.lock:
            self.stream.write((json.dumps(result, ensure_ascii=False)+'\n').encode('utf-8'))
        return result

    def loop(self):
        while not self.stopped.is_set():
            try:
                self.snapshot()
            except Exception as error:
                self.errors.append(repr(error))
                break
            self.stopped.wait(1)

    def close(self):
        self.stopped.set(); self.thread.join(timeout=2)
        if self.thread.is_alive():
            self.errors.append('metrics reader did not stop in two seconds')
            return
        try:
            self.snapshot('process-finished')
        except Exception as error:
            self.errors.append(repr(error))
        self.stream.close()


class InputLog:
    def __init__(self, owner): self.owner = owner
    def write(self, data):
        p = self.owner
        request = json.loads(data)
        with p.lock:
            p.current = dict(index=len(p.record['commands'])+1, op=request.get('op'),
                             requestBytes=len(data), requestRaw=data.decode('utf-8'),
                             startedMilliseconds=p.milliseconds(), transitions=[])
            p.record['commands'].append(p.current)
        p.sent.write(data)
        p.phase('writing-request')
        answer = p.real.stdin.write(data)  # The exact original bytes, unchanged.
        p.phase('request-write-returned')
        return answer
    def flush(self):
        self.owner.phase('flushing-request')
        result = self.owner.real.stdin.flush()
        self.owner.phase('request-flushed')
        return result
    def close(self):
        return self.owner.real.stdin.close()


class OutputLog:
    def __init__(self, owner): self.owner = owner
    def readline(self):
        p = self.owner
        p.phase('waiting-for-response')
        raw = p.real.stdout.readline()  # No added timeout, decoding or retries.
        p.received.write(raw)
        with p.lock:
            p.current.update(responseBytes=len(raw), rawResponseBase64=base64.b64encode(raw).decode('ascii'),
                rawResponse=raw.decode('utf-8', errors='backslashreplace'), exitCode=p.real.poll(),
                elapsedMilliseconds=round(p.milliseconds()-p.current['startedMilliseconds'], 3))
            try:
                data = json.loads(raw)
                p.current['responseOK'] = data.get('ok') if isinstance(data, dict) else None
            except (ValueError, UnicodeDecodeError) as error:
                p.current['decodeObservation'] = repr(error)
        p.phase('response-returned')
        return raw


class RecordedLegacyProcess:
    def __init__(self, folder, *args, **kwargs):
        self.folder, self.started = folder, time.perf_counter()
        self.lock, self.current = threading.RLock(), None
        self.record = dict(argv=[str(x) for x in args[0]], cwd=str(kwargs.get('cwd')), path=os.environ.get('PATH'),
            environment='inherited unchanged', stderrMode='PIPE never consumed during the original review',
            sessionTimeoutSeconds=200, commands=[], passed=False)
        self.sent = (folder/'stdin.ndjson').open('wb', buffering=0)
        self.received = (folder/'stdout.ndjson').open('wb', buffering=0)
        self.real = None
        self.monitor = None
        try:
            self.real = subprocess.Popen(*args, **kwargs)
            self.record['pid'] = self.real.pid
            self.stdin, self.stdout = InputLog(self), OutputLog(self)
            self.monitor = Sampler(self.real, folder, self.state, stderr_pipe=self.real.stderr)
            self.store()
        except BaseException:
            # A constructor failure occurs before the immutable function can
            # arm its watchdog or enter its context manager.
            self.record['failure'] = traceback.format_exc()
            failures = self.record.setdefault('cleanupErrors', [])
            if self.real is not None:
                try: self.real.kill()
                except OSError as error: failures.append(repr(error))
                try: self.real.wait(timeout=10)
                except Exception as error: failures.append(repr(error))
            if self.monitor is not None:
                try: self.monitor.close()
                except Exception as error: failures.append(repr(error))
            streams = [self.sent, self.received]
            if self.real is not None:
                streams.extend((self.real.stdin, self.real.stdout, self.real.stderr))
            for stream in streams:
                try: stream.close()
                except OSError as error: failures.append(repr(error))
            try: self.store()
            except Exception: pass  # Preserve the construction failure.
            raise

    def milliseconds(self): return round((time.perf_counter()-self.started)*1000, 3)
    def state(self):
        with self.lock:
            return {k:self.current.get(k) for k in ('index','op','phase')} if self.current else {}
    def store(self):
        with self.lock: save(self.folder/'trace.json', self.record)
    def phase(self, name):
        with self.lock:
            self.current['phase'] = name
            self.current['transitions'].append(dict(phase=name, milliseconds=self.milliseconds()))
            self.store()
    def kill(self):
        # This is the original threading.Timer(200, app.kill) callback.
        try:
            try:
                self.record['watchdog'] = self.monitor.snapshot('original-200-second-guard-before-kill')
            except Exception as error:
                self.record['watchdogObservationError'] = repr(error)
            self.store()
        finally:
            self.real.kill()
    def wait(self, timeout=None):
        code = self.real.wait(timeout=timeout)
        self.record['exitCode'] = code; self.store()
        return code
    def __enter__(self): return self
    def __exit__(self, kind, exception, tb):
        failures = []
        if exception is not None:
            self.record['failure'] = ''.join(traceback.format_exception(kind, exception, tb))
        # The original function has already closed stdin and waited at most
        # ten seconds. Preserve that first exception if further cleanup fails.
        if self.real.poll() is None:
            try:
                self.record['cleanupBeforeKill'] = self.monitor.snapshot('bounded-cleanup-before-kill')
            except Exception as error:
                failures.append(repr(error))
            try: self.real.kill()
            except OSError as error: failures.append(repr(error))
            try: self.real.wait(timeout=10)
            except Exception as error: failures.append(repr(error))
        try: self.monitor.close()
        except Exception as error: failures.append(repr(error))
        failures.extend(self.monitor.errors)
        # Read stderr only now, after all original review commands finished or
        # the watchdog terminated the process. Pre-kill non-consuming snapshots
        # preserve bytes that Windows may discard with an unfinished WriteFile.
        def drain():
            try:
                with (self.folder/'stderr-after-session.log').open('wb', buffering=0) as output:
                    while True:
                        chunk = os.read(self.real.stderr.fileno(), 65536)
                        if not chunk: break
                        output.write(chunk)
            except OSError as error:
                failures.append(repr(error))
        reader = threading.Thread(target=drain, daemon=True); reader.start(); reader.join(timeout=2)
        if reader.is_alive(): failures.append('post-session stderr drain exceeded two seconds')
        self.record.update(exitCode=self.real.poll(), elapsedMilliseconds=self.milliseconds(),
                           cleanupErrors=failures, passed=exception is None and self.real.poll()==0 and not failures)
        try: self.store()
        except Exception as error: failures.append(repr(error))
        for stream in (self.real.stdin, self.real.stdout, self.real.stderr, self.sent, self.received):
            try: stream.close()
            except OSError as error: failures.append(repr(error))
        self.record['cleanupErrors'] = failures
        if failures: self.record['passed'] = False
        try: self.store()
        except Exception as error: failures.append(repr(error))
        if failures and exception is None:
            raise RuntimeError('Legacy diagnostic cleanup failed: '+repr(failures))
        return False


def replay_legacy(binary, drawing, destination, code):
    destination.mkdir(parents=True, exist_ok=True)
    processes = []
    def start(*args, **kwargs):
        process = RecordedLegacyProcess(destination, *args, **kwargs)
        processes.append(process)
        return process
    scope = dict(subprocess=types.SimpleNamespace(Popen=start, PIPE=subprocess.PIPE), threading=threading,
                 json=json, base64=base64, sha=sha)
    exec(code, scope)
    result = dict(mode='original Build 84 function, original eight requests, original 200-second guard', passed=False)
    try:
        with tempfile.TemporaryDirectory(prefix='Axiom Vision ') as folder:
            result['review'] = scope['review'](binary, Path(folder), drawing, destination/'vision')
        if len(processes)!=1 or len(processes[0].record['commands'])!=8:
            raise ValueError('The original eight-request sequence changed')
        if not processes[0].record['passed'] or processes[0].record.get('exitCode')!=0:
            raise RuntimeError('The original review process did not finish cleanly')
        result['passed'] = True
    except Exception:
        result['failure'] = traceback.format_exc()
    save(destination/'result.json', result)
    print(destination.name, 'passed' if result['passed'] else 'FAILED', flush=True)
    return result


def replay_current(binary, drawing, destination):
    sys.path.insert(0, str(ROOT/'Windows/Tests'))
    import recognition
    from studio_channel import StudioChannel
    destination.mkdir(parents=True, exist_ok=True)
    class SampledChannel(StudioChannel):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, **kwargs)
            try:
                self.metrics = Sampler(self.app, self.report, self.metric_state)
            except BaseException:
                failure = sys.exc_info()
                try: super().__exit__(*failure)
                except BaseException: pass  # Preserve the constructor error.
                raise
        def metric_state(self):
            with self.lock:
                return {key:self.current.get(key) for key in ('index','op','phase')} if self.current else {}
        def __exit__(self, kind, error, tb):
            completed = False
            try:
                result = super().__exit__(kind, error, tb)
                completed = True
                return result
            finally:
                try: self.metrics.close()
                except Exception as cleanup_error: self.metrics.errors.append(repr(cleanup_error))
                self.trace['metricsErrors'] = self.metrics.errors
                if self.metrics.errors: self.trace['passed'] = False
                try: self._store()
                except Exception as cleanup_error: self.metrics.errors.append(repr(cleanup_error))
                if self.metrics.errors and error is None and completed:
                    raise RuntimeError('Current transport metrics failed: '+repr(self.metrics.errors))
    original_channel = recognition.StudioChannel
    recognition.StudioChannel = SampledChannel
    result = dict(mode='current minimal PATH and file stderr; nine requests including original-value verification', passed=False)
    try:
        with tempfile.TemporaryDirectory(prefix='Axiom Vision ') as folder:
            result['review'] = recognition.review(binary, Path(folder), drawing, destination/'vision')
        result['passed'] = True
    except Exception:
        result['failure'] = traceback.format_exc()
    finally:
        recognition.StudioChannel = original_channel
    save(destination/'result.json', result)
    print(destination.name, 'passed' if result['passed'] else 'FAILED', flush=True)
    return result


def registry_exists(key):
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key): return True
    except FileNotFoundError: return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--package', type=Path, default=ROOT/'.review-diagnostic/package')
    parser.add_argument('--out', type=Path, default=ROOT/'.review-diagnostic/reports')
    parser.add_argument('--check', action='store_true', help='Only verify immutable source and ctypes structure sizes')
    args = parser.parse_args()
    code, original_text, identity = original_function()
    if ctypes.sizeof(FileTime)!=8 or ctypes.sizeof(MemoryStatus)!=64 or ctypes.sizeof(ProcessMemory)!=80:
        raise ValueError('Unexpected Windows x64 metrics structure layout')
    strokes = git('show', ORIGINAL+':Docs/ValidationCases/HandwritingFraction.strokes.json')
    if sha(strokes)!=STROKES_SHA256: raise ValueError('Original pen samples changed')
    if args.check:
        print(json.dumps(dict(original=identity, functionSHA256=sha(original_text.encode()), strokeSHA256=sha(strokes)),indent=2))
        return 0
    if os.name!='nt' or platform.machine().lower() not in ('amd64','x86_64') or \
       os.environ.get('GITHUB_ACTIONS')!='true' or os.environ.get('RUNNER_ENVIRONMENT')!='github-hosted':
        raise RuntimeError('Run only on a disposable GitHub-hosted Windows x64 machine')
    report = args.out.resolve(); report.mkdir(parents=True,exist_ok=True)
    (report/'Original-review.py').write_text(original_text+'\n',encoding='utf-8')
    (report/'Original-pen-samples.json').write_bytes(strokes)
    status = dict(source=identity,candidateCommit=CANDIDATE,candidateTree=CANDIDATE_TREE,msiSHA256=MSI_SHA256,
        diagnosticCommit=git('rev-parse','HEAD').decode().strip(),platform=platform.platform(),architecture=platform.machine(),
        python=platform.python_version(),runner=os.environ.get('RUNNER_NAME'),runnerImage=os.environ.get('ImageOS'),
        runnerImageVersion=os.environ.get('ImageVersion'),installed=False,uninstalled=False,verifiedFiles=0,cases=[],passed=False,
        limitations=['Build 85 binaries and a fresh runner; the failed Build 84 process and its memory are unavailable.',
                     'Legacy function bytes and eight request semantics are unchanged; streams have passive logging wrappers.',
                     'Inherited runner PATH and system load are recorded, not claimed identical to the lost Build 84 environment.',
                     'No security policy or antivirus setting is changed. No memory dump is collected.'])
    def persist(): save(report/'Diagnostic.json',status)
    installed = Path(os.environ['LOCALAPPDATA'])/'Programs/Axiom'
    shortcut = Path(os.environ['APPDATA'])/'Microsoft/Windows/Start Menu/Programs/Axiom.lnk'
    registrations = ['Software\\Axiom\\Windows','Software\\Classes\\Axiom.Workspace',
                     'Software\\Microsoft\\Windows\\CurrentVersion\\App Paths\\Axiom.exe']
    attempted = False; first_error = None; cleanup_error = None; meta = None
    def installer(operation,target,name):
        arguments=[str(Path(os.environ['SYSTEMROOT'])/'System32/msiexec.exe'),operation,str(target),'/qn','/norestart','/L*v',str(report/(name+'.log'))]
        started=time.perf_counter()
        run=subprocess.run(arguments,capture_output=True,timeout=120)
        status.setdefault('installerOperations',[]).append(dict(operation=operation,name=name,exitCode=run.returncode,
            elapsedMilliseconds=round((time.perf_counter()-started)*1000,3)))
        persist()
        return run.returncode
    try:
        persist()
        if installed.exists() or shortcut.exists() or any(registry_exists(key) for key in registrations):
            raise RuntimeError('A preexisting Axiom installation was detected; no changes made')
        meta=json.loads((args.package/'reports/installer.json').read_bytes())
        if meta['commit']!=CANDIDATE or meta['tree']!=CANDIDATE_TREE or meta['sha256']!=MSI_SHA256 or \
           git('rev-parse',CANDIDATE+'^{tree}').decode().strip()!=CANDIDATE_TREE:
            raise ValueError('Candidate source identity mismatch')
        package=(args.package/'distribution'/meta['name']).resolve()
        if not package.is_relative_to(args.package.resolve()) or package.stat().st_size!=meta['fileSize'] or file_sha(package)!=MSI_SHA256:
            raise ValueError('MSI byte identity mismatch')
        status['packageBytes']=package.stat().st_size; attempted=True
        if installer('/i',package,'msi-install')!=0: raise RuntimeError('Windows Installer install failed')
        status['installed']=True; persist()
        for item in meta['files']:
            path=(installed/item['path']).resolve()
            if not path.is_relative_to(installed.resolve()) or path.stat().st_size!=item['size'] or file_sha(path)!=item['sha256']:
                raise ValueError('Installed file identity mismatch: '+item['path'])
            status['verifiedFiles']+=1
        binary=installed/'bin/axiom.exe'
        status['binarySHA256']=file_sha(binary); persist()
        drawing=json.loads(strokes)
        for index in (1,2):
            status['cases'].append(replay_legacy(binary,drawing,report/('legacy-'+str(index)),code)); persist()
        status['cases'].append(replay_current(binary,drawing,report/'current',)); persist()
        if not all(case['passed'] for case in status['cases']):
            raise RuntimeError('At least one real review replay failed; inspect preserved command and metrics evidence')
    except Exception:
        first_error=traceback.format_exc();status['failure']=first_error;persist()
    finally:
        if attempted and meta is not None:
            try:
                exit_code=installer('/x',meta['productCode'],'msi-uninstall')
                remaining=[str(path) for path in (installed/'Axiom.exe',shortcut) if path.exists()]
                remaining += [key for key in registrations if registry_exists(key)]
                status['remainingInstallation']=remaining
                if remaining or exit_code not in ([0] if status['installed'] else [0,1605]):
                    raise RuntimeError('Bounded uninstall did not remove the diagnostic installation')
                status['uninstalled']=True
            except Exception:
                cleanup_error=traceback.format_exc();status['cleanupFailure']=cleanup_error
        status['passed']=first_error is None and cleanup_error is None and status['uninstalled']
        persist()
    print('Review diagnostic', 'passed' if status['passed'] else 'FAILED',flush=True)
    return 0 if status['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
