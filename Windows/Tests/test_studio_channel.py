"""Exercise real child-process failure modes without requiring a model or Windows.

These tests establish transport behavior, not Axiom's recognition accuracy or
the cause of a particular Windows incident. The installed probe supplies that
evidence with the actual helper and offline model.
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest

from studio_channel import StudioChannel, StudioExchangeError, pipe_available


NOISY_CHILD = '''
import json, sys
for line in sys.stdin:
    request = json.loads(line)
    sys.stderr.buffer.write(b"native diagnostic\\n" * 65536)
    sys.stderr.flush()
    print(json.dumps({"ok": True, "result": request["op"]}), flush=True)
'''


class StudioTransportTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='Axiom transport ')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def channel(self, source, **options):
        return StudioChannel([sys.executable, '-u', '-c', source], self.root, self.root/'trace', **options)

    def trace(self):
        return json.loads((self.root/'trace/trace.json').read_bytes())

    def test_legacy_unread_stderr_can_turn_a_live_child_into_json_decode_error(self):
        # Reproduce the old read/wait shape: the child cannot reach stdout
        # while its diagnostic write fills an undrained pipe.
        with subprocess.Popen([sys.executable, '-u', '-c', NOISY_CHILD], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as app:
            app.stdin.write(b'{"op":"probe"}\n')
            app.stdin.flush()
            before_kill = []
            def stop():
                try:
                    before_kill.append(dict(alive=app.poll() is None, bufferedBytes=pipe_available(app.stderr)))
                finally:
                    app.kill()
            guard = threading.Timer(0.4, stop)
            guard.start()
            raw = app.stdout.readline()
            guard.cancel()
            app.wait(timeout=5)
            self.assertEqual(len(before_kill), 1)
            self.assertTrue(before_kill[0]['alive'])
            self.assertGreater(before_kill[0]['bufferedBytes'], 0)
            self.assertEqual(raw, b'')
            with self.assertRaises(json.JSONDecodeError):
                json.loads(raw)
            # Windows can discard the unfinished large WriteFile on process
            # termination. Inspect the live pipe before kill, not its residual
            # bytes after kill (which happened to remain readable on Linux).
            app.stderr.read()

    def test_file_stderr_preserves_every_byte_and_does_not_block_response(self):
        with self.channel(NOISY_CHILD, timeout=5) as app:
            self.assertEqual(app.command('recognize')['result'], 'recognize')
            self.assertEqual(app.command('adopt')['result'], 'adopt')
        trace = self.trace()
        self.assertTrue(trace['passed'])
        self.assertEqual(trace['stderrBytes'], len(b'native diagnostic\n')*65536*2)
        self.assertEqual(trace['exitCode'], 0)
        self.assertEqual(len(trace['commands']), 2)
        self.assertTrue(all(x['classification']=='response' for x in trace['commands']))

    def test_releasing_stderr_resumes_the_same_live_child(self):
        with self.channel(NOISY_CHILD, timeout=5, pause_stderr_seconds=0.4) as app:
            pid = app.app.pid
            self.assertEqual(app.command('recognize')['result'], 'recognize')
            self.assertEqual(app.app.pid, pid)
        trace = self.trace()
        self.assertTrue(trace['passed'])
        self.assertGreater(trace['stderrResume']['bufferedBytes'], 0)
        self.assertIsNone(trace['stderrResume']['processExit'])
        self.assertEqual(trace['stderrResume']['phase'], 'waiting-for-response')
        self.assertGreaterEqual(trace['commands'][0]['elapsedMilliseconds'], 350)

    def test_process_exit_retains_code_and_native_stderr(self):
        with self.assertRaisesRegex(StudioExchangeError, 'process-exit'):
            with self.channel('import sys\nsys.stdin.readline()\nsys.stderr.buffer.write(b"native failure\\n")\nsys.exit(23)') as app:
                app.command('recognize')
        trace = self.trace()
        self.assertEqual(trace['exitCode'], 23)
        self.assertEqual(trace['commands'][0]['rawResponse'], '')
        self.assertEqual((self.root/'trace/stderr.log').read_bytes(), b'native failure\n')

    def test_invalid_json_is_distinct_from_timeout_and_exit(self):
        with self.assertRaisesRegex(StudioExchangeError, 'invalid JSON'):
            with self.channel('import sys\nsys.stdin.readline()\nsys.stdout.buffer.write(b"not-json\\n")\nsys.stdout.flush()') as app:
                app.command('recognize')
        trace = self.trace()
        self.assertEqual(trace['commands'][0]['classification'], 'invalid-json')
        self.assertEqual(trace['commands'][0]['rawResponse'], 'not-json\n')
        self.assertNotIn('timeout', trace)

    def test_response_timeout_is_recorded_before_kill(self):
        with self.assertRaisesRegex(StudioExchangeError, 'timeout.waiting-for-response'):
            with self.channel('import sys,time\nsys.stdin.readline()\ntime.sleep(10)', timeout=0.4) as app:
                app.command('recognize')
        trace = self.trace()
        self.assertEqual(trace['timeout']['phase'], 'waiting-for-response')
        self.assertIsNone(trace['timeout']['processExitBeforeKill'])
        self.assertNotEqual(trace['exitCode'], 0)

    def test_input_backpressure_is_distinct_from_response_timeout(self):
        with self.assertRaisesRegex(StudioExchangeError, 'timeout.(writing|flushing)-request'):
            with self.channel('import time\ntime.sleep(10)', timeout=0.4) as app:
                app.command('recognize', payload='x'*(1024*1024))
        trace = self.trace()
        self.assertIn(trace['timeout']['phase'], ['writing-request', 'flushing-request'])
        self.assertNotEqual(trace['exitCode'], 0)


if __name__ == '__main__':
    unittest.main(verbosity=2)
