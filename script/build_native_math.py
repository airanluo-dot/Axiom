#!/usr/bin/env python3
"""Build the locked native arithmetic libraries; no Python is used at runtime."""
import argparse
import hashlib
import json
import os
import pathlib
import platform
import shutil
import shlex
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREFIX = ROOT / ".native-math"
LOCK = ROOT / "ThirdParty/native-math.lock.json"


def run(arguments, *, cwd=None, env=None, log=None):
    if log is None:
        subprocess.run([str(value) for value in arguments], cwd=cwd, env=env, check=True)
    else:
        with log.open("a") as stream:
            subprocess.run([str(value) for value in arguments], cwd=cwd, env=env,
                           stdout=stream, stderr=subprocess.STDOUT, check=True)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest() if hasattr(hashlib, "file_digest") else hashlib.sha256(stream.read()).hexdigest()


def compiler_identity(command):
    arguments = shlex.split(command)
    return {"command": command, "path": shutil.which(arguments[0]),
            "version": subprocess.check_output(arguments + ["--version"], text=True).strip()}


def download_archive(library, archive):
    """Try the locked HTTPS locations; only a matching digest enters the cache."""
    temporary = archive.with_suffix(archive.suffix + ".partial")
    attempts = []
    for url in [library["source"], *library.get("mirrors", [])]:
        temporary.unlink(missing_ok=True)
        print("Downloading " + library["archive"] + " from " + url, flush=True)
        try:
            result = subprocess.run([
                "curl", "--fail", "--location", "--silent", "--show-error",
                "--proto", "=https", "--proto-redir", "=https", "--max-redirs", "5",
                "--connect-timeout", "10", "--max-time", "90", "--retry", "0",
                "--output", str(temporary), "--write-out", "%{url_effective}", url,
            ], capture_output=True, text=True, timeout=100)
        except subprocess.TimeoutExpired:
            temporary.unlink(missing_ok=True)
            attempts.append({"url": url, "result": "process-timeout", "seconds": 100})
            print("Download exceeded the process time limit; trying the next locked source.", file=sys.stderr)
            continue
        if result.returncode != 0:
            temporary.unlink(missing_ok=True)
            detail = result.stderr.strip()[-2000:]
            attempts.append({"url": url, "result": "transfer-failed", "exitCode": result.returncode, "detail": detail})
            print("Download failed (curl " + str(result.returncode) + "): " + detail, file=sys.stderr)
            continue
        actual_hash = digest(temporary)
        if actual_hash != library["sha256"]:
            temporary.unlink(missing_ok=True)
            # A checksum mismatch is not treated as an availability problem.
            raise SystemExit("Source checksum mismatch at " + url + ": expected "
                             + library["sha256"] + ", received " + actual_hash)
        temporary.replace(archive)
        attempts.append({"url": url, "result": "verified", "effectiveURL": result.stdout.strip()})
        return {"archive": library["archive"], "sha256": actual_hash, "kind": "download",
                "selectedURL": url, "effectiveURL": result.stdout.strip(), "attempts": attempts}
    raise SystemExit("All locked HTTPS sources failed for " + library["archive"] + ": " + json.dumps(attempts))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-cache", type=pathlib.Path, help="Directory containing the exact locked source archives")
    parser.add_argument("--jobs", type=int, default=min(os.cpu_count() or 2, 8))
    parser.add_argument("--check", action="store_true", help="Run upstream GMP/MPFR and the used FLINT polynomial-module tests")
    parser.add_argument("--without-symengine", action="store_true", help="Skip SymEngine for low-level bridge development")
    options = parser.parse_args()
    if platform.system() not in ("Darwin", "Linux"):
        raise SystemExit("Native library build supports macOS and Linux.")
    if platform.system() == "Darwin" and platform.machine() != "arm64":
        raise SystemExit("Axiom's macOS native libraries must be built on Apple Silicon.")
    libraries = json.loads(LOCK.read_text())["libraries"]
    if options.without_symengine:
        libraries = [library for library in libraries if library["name"] != "symengine"]
    checked_libraries = [library["name"] for library in libraries if library["name"] in ("gmp", "mpfr", "flint")]
    for name in ("cache", "src", "build", "logs", "lib", "include", "licenses"):
        (PREFIX / name).mkdir(parents=True, exist_ok=True)
    identity = {
        "lockSHA256": digest(LOCK), "system": platform.system(),
        "architecture": platform.machine(), "libraries": [item["name"] for item in libraries],
        "prefix": str(PREFIX),
        "deploymentTarget": "27.0" if platform.system() == "Darwin" else None,
        "buildScriptSHA256": digest(pathlib.Path(__file__)),
        "cCompiler": compiler_identity(os.environ.get("CC", "clang" if platform.system() == "Darwin" else "cc")),
        "cxxCompiler": compiler_identity(os.environ.get("CXX", "clang++" if platform.system() == "Darwin" else "c++")),
        "sdkVersion": subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-version"], text=True).strip() if platform.system() == "Darwin" else None,
    }
    receipt_path = PREFIX / "BuildReceipt.json"
    if receipt_path.exists():
        receipt = json.loads(receipt_path.read_text())
        if receipt.get("identity") == identity and all(
            (PREFIX / item["path"]).is_file() and digest(PREFIX / item["path"]) == item["sha256"]
            for item in receipt.get("artifacts", [])
        ) and receipt.get("artifacts") and (not options.check or all(
            receipt.get("upstreamTests", {}).get(name) == "passed" for name in checked_libraries
        )):
            print("Locked native math dependencies already built and verified.")
            return
    environment = dict(os.environ)
    if platform.system() == "Darwin":
        environment["MACOSX_DEPLOYMENT_TARGET"] = "27.0"
        environment.setdefault("CC", "clang")
        environment.setdefault("CXX", "clang++")
        environment["CFLAGS"] = "-O2 -fPIC -arch arm64 -mmacosx-version-min=27.0"
        environment["CXXFLAGS"] = environment["CFLAGS"]
        environment["LDFLAGS"] = "-arch arm64 -mmacosx-version-min=27.0"
    else:
        environment["CFLAGS"] = "-O2 -fPIC"
        environment["CXXFLAGS"] = "-O2 -fPIC"
    environment["CPPFLAGS"] = "-I" + str(PREFIX / "include")
    environment["LDFLAGS"] = environment.get("LDFLAGS", "") + " -L" + str(PREFIX / "lib") + " -Wl,-rpath," + str(PREFIX / "lib")
    loader_variable = "DYLD_LIBRARY_PATH" if platform.system() == "Darwin" else "LD_LIBRARY_PATH"
    environment[loader_variable] = str(PREFIX / "lib") + (":" + environment[loader_variable] if environment.get(loader_variable) else "")
    # A changed compiler/SDK or restored cache from another checkout must not
    # leave CMake's first-configure compiler choice or absolute install names.
    # These are generated dependency directories, never user source files.
    shutil.rmtree(PREFIX / "build")
    (PREFIX / "build").mkdir()
    acquisitions = []
    for library in libraries:
        name = library["name"]
        archive = PREFIX / "cache" / library["archive"]
        acquisition = {"archive": library["archive"], "sha256": library["sha256"],
                       "kind": "existing-cache", "path": str(archive), "selectedURL": None}
        if not archive.exists() and options.source_cache:
            cached = options.source_cache / library["archive"]
            if cached.exists():
                shutil.copyfile(cached, archive)
                acquisition = {"archive": library["archive"], "sha256": library["sha256"],
                               "kind": "provided-source-cache", "path": str(cached.resolve()), "selectedURL": None}
        if not archive.exists():
            acquisition = download_archive(library, archive)
        if digest(archive) != library["sha256"]:
            raise SystemExit("Source checksum mismatch: " + library["archive"])
        acquisitions.append(acquisition)
        source = PREFIX / "src" / (name + "-" + library["version"])
        if source.exists():
            shutil.rmtree(source)
        run(["tar", "xf", archive, "-C", PREFIX / "src"])
        build = PREFIX / "build" / name
        build.mkdir(exist_ok=True)
        log = PREFIX / "logs" / (name + ".log")
        log.write_text("Locked source: " + library["source"] + "\nSHA256: " + library["sha256"]
                       + "\nSource acquisition: " + json.dumps(acquisition) + "\n")
        print("Building " + name + " " + library["version"] + " (" + str(log) + ")", flush=True)
        if name in ("gmp", "mpfr"):
            arguments = [source / "configure", "--prefix=" + str(PREFIX), "--enable-shared", "--disable-static", "--with-pic"]
            if name == "mpfr":
                arguments += ["--with-gmp=" + str(PREFIX), "--enable-thread-safe"]
            run(arguments, cwd=build, env=environment, log=log)
            run(["make", "-j", options.jobs], cwd=build, env=environment, log=log)
            if options.check:
                run(["make", "-j", options.jobs, "check"], cwd=build, env=environment, log=log)
            run(["make", "install"], cwd=build, env=environment, log=log)
            for candidate in ("COPYING", "COPYING.LESSER", "COPYING.LESSERv3", "COPYINGv2", "COPYINGv3"):
                if (source / candidate).is_file():
                    shutil.copyfile(source / candidate, PREFIX / "licenses" / (name + "-" + candidate + ".txt"))
        elif name == "flint":
            arguments = [source / "configure", "--prefix=" + str(PREFIX),
                         "--with-gmp=" + str(PREFIX), "--with-mpfr=" + str(PREFIX),
                         "--enable-shared", "--disable-static", "--enable-thread-safe",
                         "--enable-reentrant", "--disable-gmp-internals", "--disable-debug"]
            run(arguments, cwd=build, env=environment, log=log)
            run(["make", "-j", options.jobs], cwd=build, env=environment, log=log)
            if options.check:
                run(["make", "-j", options.jobs, "check", "MOD=fmpq_poly fmpz_poly_factor"],
                    cwd=build, env=environment, log=log)
            run(["make", "install"], cwd=build, env=environment, log=log)
            for candidate in ("COPYING", "COPYING.LESSER"):
                shutil.copyfile(source / candidate, PREFIX / "licenses" / (name + "-" + candidate + ".txt"))
        elif name == "symengine":
            arguments = ["cmake", "-S", source, "-B", build,
                         "-DCMAKE_INSTALL_PREFIX=" + str(PREFIX), "-DCMAKE_PREFIX_PATH=" + str(PREFIX),
                         "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF", "-DCMAKE_POSITION_INDEPENDENT_CODE=ON",
                         "-DBUILD_TESTS=OFF", "-DBUILD_BENCHMARKS=OFF", "-DINTEGER_CLASS=gmp", "-DWITH_MPFR=ON",
                         "-DWITH_SYMENGINE_THREAD_SAFE=ON", "-DWITH_SYMENGINE_RCP=ON", "-DWITH_LLVM=OFF",
                         "-DWITH_FLINT=OFF", "-DWITH_ARB=OFF", "-DWITH_MPC=OFF"]
            if platform.system() == "Darwin":
                arguments += ["-DCMAKE_OSX_ARCHITECTURES=arm64", "-DCMAKE_OSX_DEPLOYMENT_TARGET=27.0"]
            run(arguments, env=environment, log=log)
            run(["cmake", "--build", build, "--parallel", options.jobs], env=environment, log=log)
            run(["cmake", "--install", build], env=environment, log=log)
            shutil.copyfile(source / "LICENSE", PREFIX / "licenses" / "symengine-LICENSE.txt")
        else:
            raise SystemExit("No native build recipe for locked library: " + name)
    artifacts = []
    for folder in ("lib", "include"):
        for path in sorted((PREFIX / folder).rglob("*")):
            if path.is_file() and not path.is_symlink() and (folder == "include" or ".so" in path.name or path.suffix in (".a", ".dylib")):
                artifacts.append({"path": str(path.relative_to(PREFIX)), "sha256": digest(path)})
    receipt = {"identity": identity, "prefix": str(PREFIX), "sources": libraries, "sourceAcquisition": acquisitions,
               "upstreamTests": {library["name"]: ("not-run (BUILD_TESTS=OFF)" if library["name"] == "symengine" else "passed" if options.check else "not-run") for library in libraries},
               "upstreamTestScopes": {"gmp": "upstream make check", "mpfr": "upstream make check",
                                      "flint": "only fmpq_poly and fmpz_poly_factor modules", "symengine": "BUILD_TESTS=OFF; Axiom uses independent ABI references"},
               "artifacts": artifacts}
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    print("Native math dependencies built; receipt: " + str(receipt_path))


if __name__ == "__main__":
    main()
