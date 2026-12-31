"""Wait for one owned subprocess, preserving the real exit status on timeout."""
import signal
import subprocess


def wait_for_command(process, command, timeout, *, xcresult=False, grace=45):
    """Give xcodebuild a chance to close the result bundle before forced cleanup."""
    command['timeoutSeconds'] = timeout
    try:
        return process.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        command['timedOut'] = True
    if xcresult:
        # Interrupt only the xcodebuild child we created. In particular, do
        # not kill a process group, Xcode, Finder, or another user session.
        command['interruptGraceSeconds'] = grace
        process.send_signal(signal.SIGINT)
        try:
            return process.wait(timeout=grace)
        except subprocess.TimeoutExpired:
            pass
    command['forcedTermination'] = True
    process.kill()
    return process.wait()
