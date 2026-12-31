#!/usr/bin/env python3
"""Negative proof controls; portable success is never a macOS offline claim."""
import errno
import json
import unittest
import uuid

from run_native_offline import (decoded_probe, local_listener, run_probe,
                                validate_connected, validate_denied)


class OfflineProbeControls(unittest.TestCase):
    def record(self, value, **overrides):
        return {"returncode": 0, "stdout": json.dumps(value), "stderr": "", **overrides}

    def test_real_unconfined_control_exchanges_only_the_original_local_nonce(self):
        nonce = uuid.uuid4().hex
        with local_listener() as (port, state):
            record = run_probe(port, nonce)
            validate_connected(record, nonce)
            self.assertEqual(state["requests"], [{"peer": "127.0.0.1", "payload": nonce + "\n"}])
            self.assertEqual(state["errors"], [])

    def test_a_different_server_response_is_not_a_working_control(self):
        for response in ("different", "", None):
            with self.subTest(response=response), self.assertRaises(RuntimeError):
                validate_connected(self.record({"status": "connected", "stage": "receive",
                                                "echo": response}), "original")

    def test_only_actual_permission_errors_are_denial_candidates(self):
        for code in (errno.EPERM, errno.EACCES):
            for stage in ("socket", "connect", "send", "receive"):
                with self.subTest(code=code, stage=stage):
                    result = validate_denied(self.record({"status": "denied", "stage": stage,
                                                          "errno": code}))
                    self.assertEqual(result["errno"], code)

    def test_refusal_timeout_wrong_address_and_boolean_errno_cannot_pass(self):
        for code in (errno.ECONNREFUSED, errno.ETIMEDOUT, errno.EADDRNOTAVAIL,
                     errno.ECONNRESET, 0, True, "1", None):
            with self.subTest(code=code), self.assertRaises(RuntimeError):
                validate_denied(self.record({"status": "denied", "stage": "connect", "errno": code}))

    def test_successful_connection_never_counts_as_network_denial(self):
        with self.assertRaises(RuntimeError):
            validate_denied(self.record({"status": "connected", "stage": "receive", "echo": "n"}))

    def test_launcher_failure_timeout_and_missing_json_cannot_be_misread(self):
        nominal = {"status": "denied", "stage": "connect", "errno": errno.EPERM}
        for override in ({"returncode": 1}, {"returncode": -5}, {"timedOut": True},
                         {"stdout": ""}, {"stdout": "sandbox-exec: operation not permitted"},
                         {"stdout": "{}\n{}"}, {"stdout": "[]"}):
            with self.subTest(override=override), self.assertRaises(RuntimeError):
                validate_denied(self.record(nominal, **override))

    def test_non_network_stages_do_not_establish_denial(self):
        for stage in ("spawn", "parse", "", None):
            with self.subTest(stage=stage), self.assertRaises(RuntimeError):
                validate_denied(self.record({"status": "denied", "stage": stage, "errno": errno.EPERM}))


if __name__ == "__main__":
    unittest.main(verbosity=2)
