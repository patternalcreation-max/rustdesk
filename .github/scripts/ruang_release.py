"""Build one unsigned Ruang target from a fresh, disposable checkout."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

SUBMODULE = "4aa4ed26519b15ede45ca3fa5b955c687b4cd3ae"
VCPKG = "9e593bb18ea69cc5095e012465dcd675a822ed0d"
SDK = {"windows": "3.44.0", "ios": "3.24.5"}
FLUTTER = Path("flutter")


def output(*cmd):
    return subprocess.check_output(cmd, encoding="utf-8").strip()


def run(*cmd, cwd=None):
    print("+", *cmd, flush=True)
    subprocess.run(cmd, cwd=cwd, check=True)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def identity():
    sha = os.environ["RUANG_GIT_SHA"]
    build = os.environ["RUANG_BUILD_NUM"]
    if not re.fullmatch("[1-9][0-9]{1,4}", build) or not 87 <= int(build) <= 65535:
        raise ValueError("Use a decimal build number between 87 and 65535")
    if sha != output("git", "rev-parse", "HEAD") or output("git", "status", "--porcelain"):
        raise ValueError("A clean checkout of RUANG_GIT_SHA is required")
    if output("git", "-C", "libs/hbb_common", "rev-parse", "HEAD") != SUBMODULE:
        raise ValueError("Wrong hbb_common revision")
    if output("git", "-C", os.environ["VCPKG_ROOT"], "rev-parse", "HEAD") != VCPKG:
        raise ValueError("Wrong vcpkg revision")
    return sha, build


def build_windows(flutter, build):
    features = "flutter,hwcodec,vram"
    run("cargo", "build", "--release", "--locked", "-p", "dylib_virtual_display")
    run("cargo", "test", "--release", "--locked", "--lib", "--features", features,
        "--", "ruang", "--test-threads=1")
    run("cargo", "build", "--release", "--locked", "--lib", "--features", features)
    # Flutter's CMake project looks for the DLL relative to the checkout.
    target = Path(os.environ.get("CARGO_TARGET_DIR", "target"))
    if target.resolve() != Path("target").resolve():
        for file in ("release/librustdesk.dll", "release/deps/dylib_virtual_display.dll"):
            dest = Path("target") / file
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(target / file, dest)
    run(flutter, "--no-version-check", "build", "windows", "--release", "--no-pub",
        f"--build-number={build}", f"--dart-define=RUANG_BUILD_NUM={build}", cwd=FLUTTER)


def check_ipa(ipa, sha, build):
    root = "Payload/Runner.app/"
    with ZipFile(ipa) as z:
        if z.testzip() or any("RuangClipboard.framework" in n for n in z.namelist()):
            raise ValueError("Invalid IPA or legacy clipboard framework")
        plist = plistlib.loads(z.read(root + "Info.plist"))
        expected = {"CFBundleIdentifier": "id.patternalcreation.ruang",
                    "CFBundleShortVersionString": "1.5.5", "CFBundleVersion": build,
                    "MinimumOSVersion": "15.0", "RUANG_GIT_SHA": sha, "RUANG_BUILD_NUM": build}
        for key, value in expected.items():
            if plist.get(key) != value:
                raise ValueError(f"IPA mismatch for {key}")
        runner = z.read(root + "Runner")
        for marker in [b"RuangClipboard", b"readPng:", b"copyLocalText:"]:
            if marker not in runner:
                raise ValueError(f"Missing clipboard registration {marker}")
        for name in ["Runner", "Frameworks/App.framework/App", "Frameworks/Flutter.framework/Flutter"]:
            if z.read(root + name) != (FLUTTER / "build/ios/iphoneos/Runner.app" / name).read_bytes():
                raise ValueError(f"IPA payload mismatch: {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=SDK)
    parser.add_argument("--offline", action="store_true", help="Use cached pub and Cargo dependencies")
    args = parser.parse_args()
    sha, build = identity()
    target = args.target
    windows = target == "windows"
    if sys.platform != ("win32" if windows else "darwin"):
        raise ValueError("Run on the native build platform")
    out = Path("out") / f"{build}-{sha}" / target
    if out.exists() or (FLUTTER / "build").exists():
        raise ValueError("Use a fresh staging directory")
    flutter = shutil.which("flutter")
    sdk = json.loads(output(flutter, "--no-version-check", "--version", "--machine"))
    versions = {"flutter": sdk["frameworkVersion"], "dart": sdk["dartSdkVersion"],
                "engine": sdk["engineRevision"], "rust": output("rustc", "--version"),
                "cargo": output("cargo", "--version"), "vcpkg": VCPKG}
    if versions["flutter"] != SDK[target] or not versions["rust"].startswith("rustc 1.92.0 "):
        raise ValueError(f"Unexpected toolchain: {versions}")
    if windows:
        versions["wix"] = output("wix", "--version")
        if not versions["wix"].startswith("4.0.5+"):
            raise ValueError("Expected WiX 4.0.5")
        bash = Path(shutil.which("git")).parents[1] / "bin/bash.exe"
        if not bash.is_file():
            bash = shutil.which("bash")
        run(bash, ".github/patches/apply_flutter_3.44_source_patches.sh")
    else:
        versions["xcode"] = output("xcodebuild", "-version")
        versions["cocoapods"] = output("pod", "--version")
        expected = os.environ.get("RUANG_XCODE_VERSION", "16.4")
        if expected not in ("16.2", "16.4") or not versions["xcode"].startswith(f"Xcode {expected}\n"):
            raise ValueError(f"Unexpected Xcode version: {versions['xcode']}")
    inputs = ["Cargo.lock", "flutter/pubspec.lock", "src/bridge_generated.rs",
              "src/bridge_generated.io.rs", "flutter/lib/generated_bridge.dart",
              "flutter/lib/generated_bridge.freezed.dart"]
    if not windows:
        inputs += ["flutter/ios/Runner/bridge_generated.h", "flutter/ios/Podfile.lock"]
    if args.offline:
        os.environ["CARGO_NET_OFFLINE"] = "true"
    run(flutter, "--no-version-check", "pub", "get", "--enforce-lockfile",
        *(["--offline"] if args.offline else []), cwd=FLUTTER)
    tests = ["test/adaptive_display_test.dart"]
    tests.extend(p.relative_to(FLUTTER).as_posix() for p in sorted(FLUTTER.glob("test/ruang*_test.dart")))
    run(flutter, "--no-version-check", "test", "--no-pub", f"--dart-define=RUANG_BUILD_NUM={build}", "-r", "expanded", *tests, cwd=FLUTTER)
    out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp) / target
        stage.mkdir()
        if windows:
            from ruang_windows import package_windows
            build_windows(flutter, build)
            binaries = package_windows(stage, sha, build)
        else:
            run("bash", ".github/scripts/ruang_ios.sh")
            ipa = FLUTTER / f"Ruang-iPad-{build}-unsigned.ipa"
            check_ipa(ipa, sha, build)
            shutil.copyfile(ipa, stage / ipa.name)
            app = FLUTTER / "build/ios/iphoneos/Runner.app"
            binaries = [app / "Runner", app / "Frameworks/App.framework/App",
                        app / "Frameworks/Flutter.framework/Flutter"]
        manifest = {"RUANG_GIT_SHA": sha, "RUANG_BUILD_NUM": int(build), "target": target,
                    "hbb_common": SUBMODULE, "tools": versions, "flutter_tests": tests,
                    "inputs_sha256": {name: digest(Path(name)) for name in inputs},
                    "binaries_sha256": {file.name: digest(file) for file in binaries}}
        (stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        sums = "".join(f"{digest(file)}  {file.name}\n" for file in sorted(stage.iterdir()))
        (stage / "SHA256SUMS.txt").write_text(sums, encoding="ascii")
        print(sums)
        stage.rename(out)
    print("Verified", out)


if __name__ == "__main__":
    main()
