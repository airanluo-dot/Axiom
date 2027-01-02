"""Instrumented NDJSON exchanges with the real desktop helper.

stderr normally goes directly to disk, like studio.py and the native window.
The optional delayed pipe reader is a diagnostic experiment, never the normal
transport: it can establish whether an unread stderr pipe stops a live child.
"""
import ctypes
import json
import os
from pathlib import Path
import platform
import subprocess
import threading
import time


def installed_environment():
    env = dict(os.environ)
    if os.name == 'nt':
        system = Path(os.environ['SYSTEMROOT'])
        env['PATH'] = os.pathsep.join((str(system/'System32'), str(system)))
    return env


class StudioExchangeError(RuntimeError):
    pass


class StudioChannel:
    def __init__(self, arguments, folder, report, *, timeout=200,
                 inherited_environment=False, pause_stderr_seconds=None):
        self.folder = Path(folder)
        self.report = Path(report)
        self.report.mkdir(parents=True, exist_ok=True)
        self.env = dict(os.environ) if inherited_environment else installed_environment()
        self.started = time.perf_counter()
        self.lock = threading.RLock()
        self.release_stderr = threading.Event()
        self.current = None
        self.timed_out = False
        self.trace = dict(argv=[str(x) for x in arguments], cwd=str(folder),
                          platform=platform.platform(), python=platform.python_version(),
                          path=self.env.get('PATH'), systemRoot=os.environ.get('SYSTEMROOT'),
                          environment='inherited' if inherited_environment else 'installed-minimal-path',
                          stderrMode='delayed-pipe-reader' if pause_stderr_seconds is not None else 'file',
                          sessionTimeoutSeconds=timeout, commands=[], passed=False)
        self.stderr_file = (self.report/'stderr.log').open('wb', buffering=0)
        self.request_file = (self.report/'stdin.ndjson').open('wb', buffering=0)
        self.response_file = (self.report/'stdout.ndjson').open('wb', buffering=0)
        try:
            self.app = subprocess.Popen(arguments, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE if pause_stderr_seconds is not None else self.stderr_file,
                                        cwd=folder, env=self.env)
        except BaseException:
            self.stderr_file.close(); self.request_file.close(); self.response_file.close()
            raise
        self.trace['pid'] = self.app.pid
        self.reader = None
        if pause_stderr_seconds is not None:
            self.reader = threading.Thread(target=self._drain_stderr, args=(pause_stderr_seconds,), daemon=True)
            self.reader.start()
        self.guard = threading.Timer(timeout, self._timeout)
        self.guard.daemon = True
        self.guard.start()
        self._store()

    def milliseconds(self):
        return round((time.perf_counter()-self.started)*1000, 3)

    def _store(self):
        with self.lock:
            (self.report/'trace.json').write_text(json.dumps(self.trace, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')

    def _timeout(self):
        with self.lock:
            self.timed_out = True
            self.trace['timeout'] = dict(milliseconds=self.milliseconds(),
                                         phase=self.current.get('phase') if self.current else 'between-commands',
                                         command=self.current.get('op') if self.current else None,
                                         processExitBeforeKill=self.app.poll())
            self._store()
        self.app.kill()

    def _pipe_available(self):
        if os.name == 'nt':
            import msvcrt
            available = ctypes.c_ulong()
            peek = ctypes.WinDLL('kernel32', use_last_error=True).PeekNamedPipe
            peek.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong,
                             ctypes.c_void_p, ctypes.POINTER(ctypes.c_ulong), ctypes.c_void_p]
            peek.restype = ctypes.c_int
            if peek(msvcrt.get_osfhandle(self.app.stderr.fileno()), None, 0, None, ctypes.byref(available), None):
                return available.value
            return {'win32Error': ctypes.get_last_error()}
        try:
            import array
            import fcntl
            import termios
            count = array.array('i', [0])
            fcntl.ioctl(self.app.stderr.fileno(), termios.FIONREAD, count)
            return count[0]
        except (ImportError, OSError):
            return None

    def _drain_stderr(self, delay):
        released_early = self.release_stderr.wait(delay)
        with self.lock:
            self.trace['stderrResume'] = dict(milliseconds=self.milliseconds(),
                                             requestedDelaySeconds=delay, releasedForShutdown=released_early,
                                             bufferedBytes=self._pipe_available(), processExit=self.app.poll(),
                                             command=self.current.get('op') if self.current else None,
                                             phase=self.current.get('phase') if self.current else None)
            self._store()
        try:
            while True:
                chunk = os.read(self.app.stderr.fileno(), 65536)
                if not chunk:
                    break
                self.stderr_file.write(chunk)
        except OSError as error:
            with self.lock:
                self.trace['stderrReadError'] = repr(error)
                self._store()

    def _phase(self, event, phase):
        with self.lock:
            event['phase'] = phase
            event['transitions'].append(dict(phase=phase, milliseconds=self.milliseconds()))
            self._store()

    def command(self, op, ok=True, **arguments):
        before = time.perf_counter()
        request = (json.dumps(dict(op=op, **arguments), ensure_ascii=False)+'\n').encode('utf-8')
        event = dict(index=len(self.trace['commands'])+1, op=op, arguments=arguments, expectedOK=ok,
                     startedMilliseconds=self.milliseconds(), requestBytes=len(request),
                     stderrBytesBefore=os.fstat(self.stderr_file.fileno()).st_size, transitions=[])
        with self.lock:
            self.current = event
            self.trace['commands'].append(event)
        self.request_file.write(request)
        raw = b''
        try:
            self._phase(event, 'writing-request')
            self.app.stdin.write(request)
            self._phase(event, 'flushing-request')
            self.app.stdin.flush()
            self._phase(event, 'waiting-for-response')
            raw = self.app.stdout.readline()
            self.response_file.write(raw)
            with self.lock:
                event['responseBytes'] = len(raw)
                event['rawResponse'] = raw.decode('utf-8', errors='backslashreplace')
                event['exitCode'] = self.app.poll()
            if self.timed_out:
                event['classification'] = 'timeout.'+self.trace['timeout']['phase']
                raise StudioExchangeError(f"{op}: {event['classification']}; exit={self.app.poll()}")
            if not raw:
                try:
                    self.app.wait(timeout=0.2)
                except subprocess.TimeoutExpired:
                    pass
                event['exitCode'] = self.app.poll()
                event['classification'] = 'process-exit' if self.app.poll() is not None else 'stdout-closed-process-running'
                raise StudioExchangeError(f"{op}: {event['classification']}; exit={self.app.poll()}")
            self._phase(event, 'decoding-response')
            try:
                response = json.loads(raw)
            except (json.JSONDecodeError, UnicodeDecodeError) as error:
                event['classification'] = 'invalid-json'
                raise StudioExchangeError(f'{op}: invalid JSON in {len(raw)} bytes: {error}') from error
            if not raw.endswith(b'\n') or not isinstance(response, dict) or not isinstance(response.get('ok'), bool):
                event['classification'] = 'invalid-protocol'
                raise StudioExchangeError(f'{op}: incomplete NDJSON framing or missing boolean ok')
            if response['ok'] is not ok:
                event['classification'] = 'unexpected-result'
                raise StudioExchangeError(f"{op}: {response.get('error', 'Unexpected success')}")
            event['classification'] = 'response'
            return response
        except (BrokenPipeError, OSError) as error:
            event['exitCode'] = self.app.poll()
            event['classification'] = ('timeout.'+self.trace['timeout']['phase']) if self.timed_out else 'pipe-io-error'
            raise StudioExchangeError(f"{op}: {event['classification']}; exit={self.app.poll()}: {error}") from error
        finally:
            with self.lock:
                event['elapsedMilliseconds'] = round((time.perf_counter()-before)*1000, 3)
                event['stderrBytesAfter'] = os.fstat(self.stderr_file.fileno()).st_size
            self._phase(event, 'complete')
            with self.lock:
                self.current = None
            print('studio review', event['index'], op, event.get('classification', 'exception'),
                  str(event['elapsedMilliseconds'])+' ms', 'exit='+str(event.get('exitCode')), flush=True)

    def __enter__(self):
        return self

    def __exit__(self, exception_type, exception, traceback):
        self.guard.cancel()
        self.release_stderr.set()
        shutdown_error = None
        try:
            try:
                self.app.stdin.close()
            except (BrokenPipeError, OSError) as error:
                self.trace['closeInputError'] = repr(error)
            try:
                self.app.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.trace['shutdownTimeout'] = True
                self.app.kill()
                self.app.wait(timeout=10)
                shutdown_error = StudioExchangeError('studio did not exit after stdin closed')
            if self.reader:
                self.reader.join(timeout=10)
                if self.reader.is_alive():
                    shutdown_error = StudioExchangeError('stderr reader did not reach EOF')
            self.trace['exitCode'] = self.app.returncode
            self.trace['stderrBytes'] = (self.report/'stderr.log').stat().st_size
            self.trace['elapsedMilliseconds'] = self.milliseconds()
            if exception:
                self.trace['failure'] = repr(exception)
            if self.app.returncode and exception is None:
                shutdown_error = StudioExchangeError(f'studio exited with {self.app.returncode}')
            if shutdown_error:
                self.trace['shutdownError'] = str(shutdown_error)
            self.trace['passed'] = exception is None and shutdown_error is None and not self.timed_out
            self._store()
        finally:
            self.app.stdout.close()
            if self.app.stderr:
                self.app.stderr.close()
            self.stderr_file.close(); self.request_file.close(); self.response_file.close()
        if shutdown_error and exception is None:
            raise shutdown_error
        return False
