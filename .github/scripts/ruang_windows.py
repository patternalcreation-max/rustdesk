"""Package the x64 runtime without running it or installing any services."""
from pathlib import Path
import re
import shutil
import struct
import subprocess
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED


def check_pe(file):
    data = file.read_bytes()
    offset = struct.unpack_from("<I", data, 60)[0]
    if (data[:2] != b"MZ" or data[offset:offset+6] != b"PE\0\0\x64\x86"
            or data[offset+24:offset+26] != b"\x0b\x02"):
        raise ValueError(f"Expected PE32+ x64: {file}")
    return data


def check_host(dll, sha):
    binary = check_pe(dll)
    for marker in [sha, "ruang_host_build", "ruang_caps_v1", "ruang_caps_v2",
                   "Ruang.Image.Transfer", "readcopy", "imagepaste"]:
        if marker.encode() not in binary:
            raise ValueError(f"Missing Windows host marker {marker}")
    dart = Path("flutter/lib/generated_bridge.dart").read_text(encoding="utf-8")
    required = set(re.findall(r"_lookup<[^;]+?>\(\s*'(\w+)'", dart))
    required -= {"rustdesk_core_main", "handle_applicationShouldOpenUntitledFile",
                 "MacSetPrivacyMode", "XFixesCreateRegion", "XFixesDestroyRegion",
                 "XFixesSetWindowShapeRegion"}
    required.update(["ruang_desktop", "ruang_desktop_free", "rustdesk_core_main_args",
                     "free_c_args", "rustdesk_is_disable_installation", "get_rustdesk_app_name",
                     "session_get_rgba", "hwcodec_log", "hwcodec_av_log_callback"])
    output = subprocess.check_output(["llvm-readobj", "--coff-exports", dll], text=True)
    exports = set(re.findall(r"^\s*Name: (\w+)", output, re.MULTILINE))
    if len(required) < 200 or required - exports:
        raise ValueError(f"Invalid bridge or missing exports: {sorted(required - exports)}")
    print(f"Checked {len(required)} Windows exports")


def build_msi(root, files, output, build):
    # Separate product identity and directory from any installed RustDesk.
    # No service, driver, firewall, startup or executable custom actions in M0.
    wix = ET.Element("Wix", xmlns="http://wixtoolset.org/schemas/v4/wxs")
    package = ET.SubElement(wix, "Package", Name="Ruang M0", Manufacturer="Ruang",
                            Version=f"1.5.{build}", Scope="perMachine",
                            UpgradeCode="9F086DC4-88A2-4313-B0E1-8C48CC230D1E")
    ET.SubElement(package, "MediaTemplate", EmbedCab="yes")
    ET.SubElement(package, "MajorUpgrade", DowngradeErrorMessage="A newer Ruang M0 is installed.")
    program_files = ET.SubElement(package, "StandardDirectory", Id="ProgramFiles64Folder")
    dirs = {root: ET.SubElement(program_files, "Directory", Id="INSTALLFOLDER", Name="Ruang M0")}
    feature = ET.SubElement(package, "Feature", Id="Runtime", Title="Ruang", Level="1")
    for i, file in enumerate(files):
        for folder in reversed(file.relative_to(root).parents):
            path = root / folder
            if path not in dirs:
                dirs[path] = ET.SubElement(dirs[path.parent], "Directory",
                                           Id=f"Dir{len(dirs)}", Name=path.name)
        component = ET.SubElement(dirs[file.parent], "Component", Id=f"C{i}", Guid="*")
        ET.SubElement(component, "File", Id=f"F{i}", Source=str(file.resolve()), KeyPath="yes")
        ET.SubElement(feature, "ComponentRef", Id=f"C{i}")
    with TemporaryDirectory() as scratch:
        tmp = Path(scratch)
        source = tmp / "Ruang.wxs"
        ET.ElementTree(wix).write(source, encoding="utf-8", xml_declaration=True)
        subprocess.run(["wix", "build", source, "-arch", "x64", "-pdbtype", "none",
                        "-intermediateFolder", tmp / "obj", "-out", output], check=True)
        subprocess.run(["wix", "msi", "decompile", output, "-x", tmp / "check",
                        "-out", tmp / "check.wxs"], check=True)
        for i, file in enumerate(files):
            if (tmp / "check/File" / f"F{i}").read_bytes() != file.read_bytes():
                raise ValueError(f"MSI payload mismatch: {file}")


def package_windows(out, sha, build):
    root = Path("flutter/build/windows/x64/runner/Release")
    core = Path("target/release/librustdesk.dll")
    if core.read_bytes() != (root / core.name).read_bytes():
        raise ValueError("Flutter packaged a different host DLL")
    check_host(core, sha)
    exe = check_pe(root / "rustdesk.exe")
    if f"1.5.5+{build}".encode("utf-16le") not in exe:
        raise ValueError("Windows runner build mismatch")
    with (root / "data/app.so").open("rb") as snapshot:
        header = snapshot.read(20)
    if header[:6] != b"\x7fELF\x02\x01" or header[18:] != b"\x3e\x00":
        raise ValueError("Expected a Flutter x86-64 AOT snapshot")
    helper = Path("target/release/deps/dylib_virtual_display.dll")
    check_pe(helper)
    shutil.copyfile(helper, root / helper.name)
    shutil.copyfile("LICENCE", root / "LICENCE")
    (root / "SOURCE.txt").write_text(
        f"Ruang 1.5.5+{build} Windows x64 | unsigned\nRUANG_GIT_SHA={sha}\n"
        f"RUANG_BUILD_NUM={build}\nSee LICENCE and data/flutter_assets/NOTICES.Z.\n",
        encoding="utf-8")
    if not (root / "data/flutter_assets/NOTICES.Z").is_file():
        raise ValueError("Missing Flutter notices")
    files = sorted(f for f in root.rglob("*") if f.is_file())
    name = f"Ruang-Windows-{build}"
    archive = out / f"{name}-x64.zip"
    with ZipFile(archive, "x", compression=ZIP_DEFLATED) as z:
        for file in files:
            z.write(file, f"{name}/{file.relative_to(root).as_posix()}")
    with ZipFile(archive) as z:
        for file in files:
            if z.read(f"{name}/{file.relative_to(root).as_posix()}") != file.read_bytes():
                raise ValueError(f"ZIP payload mismatch: {file}")
    build_msi(root, files, out / f"{name}-x64.msi", build)
    print(f"Matched {len(files)} files in ZIP and MSI against the fresh runtime")
    return [root / "rustdesk.exe", core, helper, root / "data/app.so"]
