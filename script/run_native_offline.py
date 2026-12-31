#!/usr/bin/env python3
"""Run a native verification command under a calibrated network-denial policy."""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import errno
import hashlib
import json
from pathlib import Path
import platform
import socket
import subprocess
import sys
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
POLICY = "(version 1)\n(allow default)\n(deny network*)\n"
SANDBOX = Path("/usr/bin/sandbox-exec")
PROBE = r"""
import json, socket, sys
stage = "socket"
try:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as connection:
        connection.settimeout(3)
        stage = "connect"
        connection.connect(("127.0.0.1", int(sys.argv[1])))
        stage = "send"
        connection.sendall(sys.argv[2].encode("ascii") + b"\n")
        stage = "receive"
        received = b""
        while not received.endswith(b"\n"):
            part = connection.recv(4096)
            if not part:
                break
            received += part
        print(json.dumps({"status": "connected", "stage": stage,
                          "echo": received.decode("ascii").rstrip("\n")}))
except OSError as error:
    print(json.dumps({"status": "denied", "stage": stage,
                      "errno": error.errno, "message": str(error)}))
"""


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def decoded_probe(record):
    require(record.get("returncode") == 0, "The probe process did not execute successfully")
    require(not record.get("timedOut"), "A timed-out probe is not a policy check")
    try:
        value = json.loads(record.get("stdout", ""))
    except (TypeError, ValueError) as error:
        raise RuntimeError("The probe did not return one complete JSON object") from error
    require(isinstance(value, dict), "The probe response must be an object")
    return value


def validate_connected(record, nonce):
    value = decoded_probe(record)
    require(value.get("status") == "connected" and value.get("stage") == "receive"
            and value.get("echo") == nonce,
            "The unconfined control did not exchange the original local nonce")
    return value


def validate_denied(record):
    value = decoded_probe(record)
    require(value.get("status") == "denied"
            and value.get("stage") in ("socket", "connect", "send", "receive")
            and type(value.get("errno")) is int
            and value["errno"] in (errno.EPERM, errno.EACCES),
            "A refusal, timeout, failed launcher, or successful connection is not network denial")
    return value


@contextmanager
def local_listener():
    """Ephemeral loopback control, wholly inside the authorized CI machine."""
    stop = threading.Event()
    state = {"requests": [], "errors": []}
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.bind(("127.0.0.1", 0))
    listener.listen(4)
    listener.settimeout(0.2)

    def serve():
        while not stop.is_set():
            try:
                connection, address = listener.accept()
            except socket.timeout:
                continue
            except OSError as error:
                if not stop.is_set():
                    state["errors"].append(str(error))
                return
            try:
                with connection:
                    connection.settimeout(3)
                    received = b""
                    while not received.endswith(b"\n") and len(received) < 4096:
                        part = connection.recv(4096)
                        if not part:
                            break
                        received += part
                    state["requests"].append({"peer": address[0],
                                              "payload": received.decode("ascii")})
                    connection.sendall(received)
            except (OSError, UnicodeError) as error:
                state["errors"].append(str(error))

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    try:
        yield listener.getsockname()[1], state
    finally:
        stop.set()
        thread.join(timeout=4)
        listener.close()
        require(not thread.is_alive(), "The local network control did not terminate")


def run_probe(port, nonce, prefix=()):
    argv = [str(x) for x in prefix] + [sys.executable, "-c", PROBE, str(port), nonce]
    started = time.monotonic()
    try:
        result = subprocess.run(argv, cwd=ROOT, capture_output=True, text=True, timeout=10)
    except subprocess.TimeoutExpired as error:
        def as_text(value):
            return value.decode("utf-8", errors="replace") if isinstance(value, bytes) else (value or "")
        return {"argv": argv, "returncode": None, "timedOut": True,
                "stdout": as_text(error.stdout), "stderr": as_text(error.stderr),
                "elapsedSeconds": time.monotonic() - started}
    return {"argv": argv, "returncode": result.returncode,
            "stdout": result.stdout, "stderr": result.stderr,
            "elapsedSeconds": time.monotonic() - started}


def calibrate(receipt):
    nonce = uuid.uuid4().hex
    with local_listener() as (port, state):
        control = {"address": "127.0.0.1", "port": port, "nonce": nonce}
        receipt["networkControl"] = control
        control["unconfined"] = run_probe(port, nonce)
        validate_connected(control["unconfined"], nonce)
        control["confined"] = run_probe(port, nonce, [SANDBOX, "-p", POLICY])
        validate_denied(control["confined"])
        control["listener"] = state
        require(state["errors"] == [], "The local listener reported an unrelated error")
        require(state["requests"] == [{"peer": "127.0.0.1", "payload": nonce + "\n"}],
                "The confined probe reached the local server")
    receipt["networkPolicyCalibrated"] = True


def source_identity():
    from release_gate import source_fingerprint
    commit = subprocess.run(["git", "-c", f"safe.directory={ROOT}", "rev-parse", "HEAD"],
                            cwd=ROOT, check=True, capture_output=True, text=True).stdout.strip()
    return {"sourceCommit": commit, "sourceFingerprint": source_fingerprint()}


def write_raw(path, data):
    path.write_bytes(data)
    return {"path": str(path), "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--timeout", type=float, default=1500)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    receipt = {"schemaVersion": 1, "startedUTC": datetime.now(timezone.utc).isoformat(),
               "environment": {"system": platform.system(), "architecture": platform.machine(),
                               "macOS": platform.mac_ver()[0], "python": sys.version},
               "policy": POLICY, "policySHA256": hashlib.sha256(POLICY.encode()).hexdigest(),
               "networkPolicyCalibrated": False, "commandExecuted": False, "passed": False,
               "physicalMacAcceptance": False,
               "scope": "This command and its directly inherited process sandbox only; "
                        "not physical network-disconnection or every OS service"}
    try:
        require(platform.system() == "Darwin" and platform.machine() == "arm64",
                "Actual Apple Silicon macOS is required; no native command ran")
        require(SANDBOX.is_file(), "This Mac does not provide the required isolation runner")
        require(bool(command), "Supply the existing native verification command after --")
        require(args.timeout > 0 and args.timeout <= 3000, "Invalid native verification timeout")
        receipt.update(source_identity())
        calibrate(receipt)
        argv = [str(SANDBOX), "-p", POLICY] + command
        receipt["command"] = {"argv": argv, "cwd": str(ROOT)}
        receipt["commandExecuted"] = True
        started = time.monotonic()
        try:
            result = subprocess.run(argv, cwd=ROOT, capture_output=True, timeout=args.timeout)
        except subprocess.TimeoutExpired as error:
            receipt["command"].update(timedOut=True, elapsedSeconds=time.monotonic() - started)
            receipt["command"]["stdout"] = write_raw(output.with_suffix(".stdout.log"), error.stdout or b"")
            receipt["command"]["stderr"] = write_raw(output.with_suffix(".stderr.log"), error.stderr or b"")
            raise RuntimeError("The network-denied native verification timed out") from error
        receipt["command"].update(returncode=result.returncode, elapsedSeconds=time.monotonic() - started)
        receipt["command"]["stdout"] = write_raw(output.with_suffix(".stdout.log"), result.stdout)
        receipt["command"]["stderr"] = write_raw(output.with_suffix(".stderr.log"), result.stderr)
        # The child scripts retain their original mathematical/image/byte checks.
        # This wrapper neither changes their inputs nor interprets a failure as a pass.
        require(result.returncode == 0, f"Native verification failed with status {result.returncode}")
        after = source_identity()
        receipt["sourceAfter"] = after
        require(all(receipt[key] == value for key, value in after.items()),
                "Native verification changed its source identity")
        receipt["passed"] = True
    except Exception as error:
        receipt["error"] = f"{type(error).__name__}: {error}"
    finally:
        receipt["finishedUTC"] = datetime.now(timezone.utc).isoformat()
        output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"passed": receipt["passed"],
                      "networkPolicyCalibrated": receipt["networkPolicyCalibrated"],
                      "commandExecuted": receipt["commandExecuted"], "output": str(output),
                      "error": receipt.get("error")}, ensure_ascii=False))
    return 0 if receipt["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
