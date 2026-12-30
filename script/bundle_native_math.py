#!/usr/bin/env python3
"""Embed relocatable native math libraries and their corresponding sources."""
import hashlib
import json
import os
import pathlib
import platform
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREFIX = ROOT / ".native-math"


def output(arguments):
    return subprocess.check_output([str(value) for value in arguments], text=True)


def run(arguments):
    subprocess.run([str(value) for value in arguments], check=True)


def dependencies(path):
    return [line.strip().split(" (", 1)[0] for line in output(["otool", "-L", path]).splitlines()[1:]]


def main():
    if len(sys.argv) != 2 or platform.system() != "Darwin":
        raise SystemExit("Usage on macOS: python3 script/bundle_native_math.py path/to/Axiom.app")
    bundle = pathlib.Path(sys.argv[1]).resolve()
    contents = bundle / "Contents"
    executables = [contents / "MacOS/Axiom", contents / "Helpers/axiom", contents / "Helpers/axiom-mcp"]
    if not all(path.is_file() for path in executables):
        raise SystemExit("The complete native App, CLI and MCP bundle must exist first.")
    lock = json.loads((ROOT / "ThirdParty/native-math.lock.json").read_text())
    frameworks = contents / "Frameworks"
    third_party = contents / "Resources/ThirdParty"
    frameworks.mkdir(exist_ok=True)
    (third_party / "Sources").mkdir(parents=True, exist_ok=True)
    shutil.copytree(ROOT / "ThirdParty/Licenses", third_party / "Licenses", dirs_exist_ok=True)
    shutil.copyfile(ROOT / "ThirdParty/native-math.lock.json", third_party / "native-math.lock.json")
    shutil.copyfile(ROOT / "ThirdParty/NativeMathDistribution.md", third_party / "NativeMathDistribution.md")
    shutil.copyfile(PREFIX / "BuildReceipt.json", third_party / "BuildReceipt.json")
    shipped = []
    for library in lock["libraries"]:
        archive = PREFIX / "cache" / library["archive"]
        if hashlib.sha256(archive.read_bytes()).hexdigest() != library["sha256"]:
            raise SystemExit("Source archive differs from the dependency lock: " + str(archive))
        shutil.copyfile(archive, third_party / "Sources" / archive.name)
        if library["linkage"] == "shared":
            original = (PREFIX / "lib" / ("lib" + library["name"] + ".dylib")).resolve()
            destination = frameworks / original.name
            shutil.copyfile(original, destination)
            destination.chmod(0o755)
            shipped.append(destination)
    aliases = {}
    for library in lock["libraries"]:
        if library["linkage"] == "shared":
            for original in (PREFIX / "lib").glob("lib" + library["name"] + "*.dylib"):
                aliases[str(original)] = original.resolve().name
                aliases[original.name] = original.resolve().name
    for path in executables + shipped:
        architectures = output(["lipo", "-archs", path]).strip().split()
        if architectures != ["arm64"]:
            raise SystemExit("Expected an ARM64 native artifact: " + str(path) + " (" + ", ".join(architectures) + ")")
        for dependency in dependencies(path):
            name = aliases.get(dependency) or aliases.get(pathlib.Path(dependency).name)
            if name:
                run(["install_name_tool", "-change", dependency, "@rpath/" + name, path])
        if path in shipped:
            run(["install_name_tool", "-id", "@rpath/" + path.name, path])
        load_commands = output(["otool", "-l", path])
        target_rpath = "@loader_path" if path in shipped else "@executable_path/../Frameworks"
        if "path " + target_rpath + " (offset" not in load_commands:
            run(["install_name_tool", "-add_rpath", target_rpath, path])
        # Remove the build-tree search path so copied App/CLI/MCP cannot fall
        # back to libraries left in the developer's checkout.
        build_rpath = str(PREFIX / "lib")
        if "path " + build_rpath + " (offset" in load_commands:
            run(["install_name_tool", "-delete_rpath", build_rpath, path])
        if any(str(PREFIX) in dependency for dependency in dependencies(path)):
            raise SystemExit("Unrelocated native dependency in " + str(path))
    identity = os.environ.get("AXIOM_SIGNING_IDENTITY", "-")
    for path in shipped:
        arguments = ["codesign", "--force", "--sign", identity]
        if identity != "-":
            arguments += ["--options", "runtime", "--timestamp"]
        run(arguments + [path])
    receipt = {
        "architecture": platform.machine(),
        "libraries": [{"path": str(path.relative_to(bundle)), "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                       "dependencies": dependencies(path)} for path in shipped],
        "executables": [{"path": str(path.relative_to(bundle)), "dependencies": dependencies(path)} for path in executables],
        "signingIdentityKind": "ad-hoc" if identity == "-" else "configured-identity",
        "sourceArchives": [{"path": "Contents/Resources/ThirdParty/Sources/" + library["archive"], "sha256": library["sha256"]} for library in lock["libraries"]]
    }
    (third_party / "BundledMathReceipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print("Bundled native math libraries, verified corresponding sources, licenses and relocation receipt.")


if __name__ == "__main__":
    main()
