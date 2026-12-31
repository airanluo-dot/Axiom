#!/usr/bin/env python3
"""Test diagnostic callback ordering only; no Axiom helper or mathematical test executes."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch

import test_polynomial_factor_reference as transport


class OriginalTransportRecordTests(unittest.TestCase):
    requests = [{'id': 'transport-control', 'request': {'operation': 'factor', 'arguments': {'expression': 'x'}}}]

    def test_incomplete_cli_records_survive_before_reply_validation(self):
        record = {'command': ['synthetic', 'serve'], 'stdin': 'original input\n',
                  'stdout': '', 'stderr': 'original diagnostic\n', 'exitCode': -5}
        observed = []
        def decode(actual, protocol):
            self.assertIs(actual, record)
            self.assertEqual(observed, [record])
            return [], ['Actual process exited']
        with patch.object(transport, 'run', return_value=record), patch.object(transport, 'decoded_lines', side_effect=decode):
            with self.assertRaisesRegex(ValueError, 'Incomplete CLI'):
                transport.invoke(Path('/synthetic'), 'CLI', self.requests, on_record=observed.append)
        self.assertIs(observed[0], record)

    def test_incomplete_mcp_records_survive_before_reply_validation(self):
        record = {'command': ['synthetic-mcp'], 'stdin': 'original JSON-RPC input\n',
                  'stdout': '', 'stderr': '', 'timeoutSeconds': 180}
        observed = []
        def decode(actual, protocol):
            self.assertIs(actual, record)
            self.assertEqual(observed, [record])
            return [], ['Original timeout']
        with patch.object(transport, 'run', return_value=record), patch.object(transport, 'decoded_lines', side_effect=decode):
            with self.assertRaisesRegex(ValueError, 'Incomplete or duplicate MCP'):
                transport.invoke(Path('/synthetic'), 'MCP', self.requests, on_record=observed.append)
        self.assertEqual(observed[0]['timeoutSeconds'], 180)

    def test_decoder_exception_cannot_discard_the_original_record(self):
        record = {'stdout': '{malformed', 'stderr': '', 'exitCode': 0}
        observed = []
        with patch.object(transport, 'run', return_value=record), patch.object(transport, 'decoded_lines', side_effect=ValueError('decoder failure')):
            with self.assertRaisesRegex(ValueError, 'decoder failure'):
                transport.invoke(Path('/synthetic'), 'CLI', self.requests, on_record=observed.append)
        self.assertEqual(observed, [record])

    def test_failed_evidence_write_is_not_ignored(self):
        record = {'stdout': '', 'stderr': '', 'exitCode': 0}
        def rejected(_):
            raise OSError('evidence write rejected')
        with patch.object(transport, 'run', return_value=record), patch.object(transport, 'decoded_lines') as decoder:
            with self.assertRaisesRegex(OSError, 'evidence write rejected'):
                transport.invoke(Path('/synthetic'), 'CLI', self.requests, on_record=rejected)
        decoder.assert_not_called()

    def test_existing_callers_need_not_supply_an_observer(self):
        record = {'stdout': '', 'stderr': '', 'exitCode': 0}
        with patch.object(transport, 'run', return_value=record), patch.object(transport, 'decoded_lines', return_value=([], [])):
            with self.assertRaisesRegex(ValueError, 'Incomplete CLI'):
                transport.invoke(Path('/synthetic'), 'CLI', self.requests)


if __name__ == '__main__':
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(OriginalTransportRecordTests))
    print(json.dumps({'scope': 'synthetic transport-observation controls only', 'productExecuted': False,
                      'controls': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
                      'passed': result.wasSuccessful()}))
    raise SystemExit(0 if result.wasSuccessful() else 1)
