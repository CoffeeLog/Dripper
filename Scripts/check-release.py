"""Check the package contract and link for the deployment targets on macOS."""

import json
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]


def output(*args):
    return subprocess.check_output(args, cwd=root, text=True)


manifest = json.loads(output("swift", "package", "dump-package"))
products = manifest["products"]
if len(products) != 1 or products[0]["name"] != "Dripper" or "library" not in products[0]["type"]:
    raise SystemExit("Expected one Dripper library")
if manifest["dependencies"]:
    raise SystemExit("Dripper must remain dependency-free")
if manifest["toolsVersion"]["_version"] != "6.0.0":
    raise SystemExit("Review the Swift 6.0 tools requirement")
platforms = {p["platformName"]: p["version"] for p in manifest["platforms"]}
if platforms != {"ios": "17.0", "macos": "14.0"}:
    raise SystemExit(f"Unexpected deployment targets: {platforms}")

sources = sorted((root / "Sources/Dripper").rglob("*.swift"))
with tempfile.TemporaryDirectory() as scratch:
    for platform, sdk in (("ios", "iphoneos"), ("macos", "macosx")):
        version = platforms[platform]
        target = f"arm64-apple-{platform}{version}"
        library = Path(scratch) / f"{platform}.dylib"
        output("xcrun", "--sdk", sdk, "swiftc", "-target", target, "-swift-version", "6",
               "-parse-as-library", "-module-name", "Dripper", "-O", "-emit-library",
               *sources, "-o", library)
        build = output("xcrun", "vtool", "-show-build", library)
        fields = [line.split() for line in build.splitlines()]
        if ["minos", version] not in fields or ["platform", platform.upper()] not in fields:
            raise SystemExit(f"Unexpected build for {target}: {build}")
        print(f"Linked {target}")
