#!/usr/bin/env python3
"""Exercise the UI runner's timeout handling with real, owned child processes."""
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import unittest

from native_ui_process import wait_for_command


class OwnedProcessTests(unittest.TestCase):
    def test_normal_exit_is_unchanged(self):
        command = {}
        with subprocess.Popen([sys.executable, '-c', 'raise SystemExit(7)']) as child:
            code = wait_for_command(child, command, 10, xcresult=True)
        self.assertEqual(code, 7)
        self.assertEqual(command, {'timeoutSeconds': 10})

    def run_expired(self, handler, *, xcresult=True):
        program = """
from pathlib import Path
import signal, sys
def finish(signum, frame):
    Path(sys.argv[1]).write_text('finalized')
    raise SystemExit(0)
signal.signal(signal.SIGINT, %s)
print('ready', flush=True)
signal.pause()
""" % handler
        record = {}
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'output.txt'
            with subprocess.Popen([sys.executable, '-c', program, str(path)],
                                  stdout=subprocess.PIPE, text=True) as child:
                try:
                    self.assertEqual(child.stdout.readline(), 'ready\n')
                    code = wait_for_command(child, record, 0.05, xcresult=xcresult,
                                            grace=2 if handler == 'finish' else 0.1)
                    self.assertEqual(child.poll(), code)
                finally:
                    if child.poll() is None:
                        child.kill()
            self.assertTrue(record['timedOut'])
            return code, record, path.read_text() if path.exists() else None

    def test_interrupt_allows_cleanup_but_zero_exit_still_records_timeout(self):
        code, record, output = self.run_expired('finish')
        self.assertEqual(code, 0)
        self.assertEqual(output, 'finalized')
        self.assertNotIn('forcedTermination', record)

    def test_interrupt_ignored_then_child_is_reaped(self):
        code, record, output = self.run_expired('signal.SIG_IGN')
        self.assertEqual(code, -signal.SIGKILL)
        self.assertTrue(record['forcedTermination'])
        self.assertIsNone(output)

    def test_non_xcode_commands_have_no_extra_grace_period(self):
        code, record, output = self.run_expired('finish', xcresult=False)
        self.assertEqual(code, -signal.SIGKILL)
        self.assertTrue(record['forcedTermination'])
        self.assertNotIn('interruptGraceSeconds', record)
        self.assertIsNone(output)


if __name__ == '__main__':
    unittest.main()
