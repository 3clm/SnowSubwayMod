"""Build and package SnowSubwayMod IPA.

Requires macOS + Xcode command line tools for compilation/signing. The
--selftest mode runs anywhere (pure Python) to validate the Mach-O injector.

Examples:
    python3 scripts/build_ipa.py --ipa SubwaySurfers.ipa --mode sideloadly
    python3 scripts/build_ipa.py --ipa SubwaySurfers.ipa --mode trollstore
    python3 scripts/build_ipa.py --ipa SubwaySurfers.ipa --mode codesign \
        --identity "Apple Development: snow (TEAMID123)" --provision snow.mobileprovision
    python3 scripts/build_ipa.py --selftest
"""

import argparse
import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from macho import (HEADER_64, LC_CODE_SIGNATURE, LC_LOAD_DYLIB, LC_SEGMENT_64,
                   LC_SYMTAB, MachOError, MachOFile, NLIST_64, SECTION_64,
                   SEGMENT_64, SYMTAB)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DYLIB_PATH = "@executable_path/Frameworks/libsnow.dylib"
SOURCES = [
    "src/snow_il2cpp.c",
    "src/snow_hooks.c",
    "src/snow_packs.m",
    "src/snow_gui.m",
    "src/snow_tweak.m",
]


def run(cmd, cwd=None):
    print("[snow] $", " ".join(cmd))
    subprocess.run(cmd, cwd=cwd, check=True)


def compile_dylib(out_path):
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"],
                                  text=True).strip()
    cmd = [
        "xcrun", "-sdk", "iphoneos", "clang",
        "-arch", "arm64",
        "-isysroot", sdk,
        "-miphoneos-version-min=13.0",
        "-dynamiclib", "-O2", "-fobjc-arc", "-fobjc-runtime=ios-13.0",
        "-Wall",
        "-framework", "UIKit",
        "-framework", "Foundation",
        "-framework", "QuartzCore",
        "-ldl",
        "-o", out_path,
    ] + [os.path.join(ROOT, s) for s in SOURCES]
    if os.path.isfile(os.path.join(ROOT, "src", "snow_symbols.h")):
        print("[snow] using pinned symbol offsets from src/snow_symbols.h")
        cmd.insert(2, "-I" + os.path.join(ROOT, "src"))
    run(cmd)


def sign_binary(path, args):
    if args.mode == "unsigned":
        return
    if args.mode in ("ldid", "trollstore", "sideloadly"):
        tool = shutil.which("ldid")
        if not tool:
            raise RuntimeError("ldid not found in PATH (install with: brew install ldid)")
        ent = args.entitlements or os.path.join(ROOT, "SnowSubwayMod.plist")
        run([tool, f"-S{ent}" if os.path.isfile(ent) else "-S", path])
    else:
        tool = shutil.which("codesign")
        if not tool:
            raise RuntimeError("codesign not found (requires Xcode)")
        if not args.identity:
            raise RuntimeError("--identity is required for --mode codesign")
        cmd = [tool, "-f", "-s", args.identity]
        if args.entitlements and os.path.isfile(args.entitlements):
            cmd += ["--entitlements", args.entitlements]
        if args.provision:
            cmd += ["--provision", args.provision]
        cmd.append(path)
        run(cmd)


def find_app(temp_dir):
    for name in os.listdir(os.path.join(temp_dir, "Payload")):
        if name.endswith(".app"):
            return os.path.join(temp_dir, "Payload", name)
    raise RuntimeError("no .app bundle found in Payload/")


def zip_ipa(app_dir, out_path):
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED,
                         compresslevel=6) as z:
        for base, dirs, files in os.walk(app_dir):
            dirs.sort()
            for fn in sorted(files):
                full = os.path.join(base, fn)
                rel = os.path.relpath(full, os.path.dirname(app_dir)).replace("\\", "/")
                info = zipfile.ZipInfo(rel)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = (0o100755 << 16) if os.access(full, os.X_OK) else (0o100644 << 16)
                with open(full, "rb") as f:
                    z.writestr(info, f.read())
    print(f"[snow] wrote {out_path}")


def build_from_ipa(args):
    if not os.path.isfile(args.ipa):
        raise FileNotFoundError(args.ipa)
    with tempfile.TemporaryDirectory(prefix="snow_ipa_") as temp:
        with zipfile.ZipFile(args.ipa, "r") as z:
            z.extractall(temp)
        app = find_app(temp)
        with open(os.path.join(app, "Info.plist"), "rb") as f:
            info = plistlib.load(f)
        exe_name = info["CFBundleExecutable"]
        main_bin = os.path.join(app, exe_name)

        frameworks = os.path.join(app, "Frameworks")
        os.makedirs(frameworks, exist_ok=True)
        dylib_dst = os.path.join(frameworks, "libsnow.dylib")
        if args.dylib:
            shutil.copy2(args.dylib, dylib_dst)
        else:
            compile_dylib(dylib_dst)

        packs = os.path.join(ROOT, "packs", "snow_packs.json")
        if os.path.isfile(packs):
            shutil.copy2(packs, os.path.join(app, "snow_packs.json"))

        mf = MachOFile.from_path(main_bin)
        mf.inject_dylib(DYLIB_PATH)
        mf.write(main_bin)
        print(f"[snow] injected {DYLIB_PATH} into {exe_name}")

        sign_binary(dylib_dst, args)
        sign_binary(main_bin, args)
        zip_ipa(app, args.output)


def synthetic_macho():
    """Create a minimal valid thin arm64 Mach-O with __TEXT, __LINKEDIT, symtab."""
    text_vm = 0x100000000
    header_size = HEADER_64.size
    seg_size = SEGMENT_64.size
    sec_size = SECTION_64.size
    first_section_off = 0x4000
    text_code_size = 0x100
    text_size = first_section_off + text_code_size

    sym_name = "_il2cpp_domain_get\0"
    strtab = sym_name
    nsyms = 1
    symoff = text_size
    stroff = symoff + nsyms * NLIST_64.size
    linkedit_off = symoff
    linkedit_size = 0x1000

    def seg_cmd(name, vmaddr, vmsize, fileoff, filesize, nsects):
        return SEGMENT_64.pack(LC_SEGMENT_64, seg_size + nsects * sec_size,
                               name.encode(), vmaddr, vmsize, fileoff, filesize,
                               5, 5, nsects, 0)

    def sec_cmd(sectname, segname, addr, size, offset):
        return SECTION_64.pack(sectname.encode(), segname.encode(), addr, size,
                               offset, 0, 0, 0, 0, 0, 0, 0)

    text = seg_cmd("__TEXT", text_vm, text_size, 0, text_size, 1) + \
        sec_cmd("__text", "__TEXT", text_vm + first_section_off, text_code_size, first_section_off)
    linkedit = seg_cmd("__LINKEDIT", text_vm + linkedit_off, linkedit_size,
                       linkedit_off, linkedit_size, 0)
    symtab = struct.pack("<II", LC_SYMTAB, 24) + SYMTAB.pack(symoff, nsyms, stroff, len(strtab))
    codesig = struct.pack("<II", LC_CODE_SIGNATURE, 16) + struct.pack("<II", linkedit_off, 0x100)

    cmds = text + linkedit + symtab + codesig
    ncmds = 4
    buf = bytearray(HEADER_64.pack(0xFEEDFACF, 0x0100000C, 0, 2, ncmds,
                                   len(cmds), 0, 0) + cmds)
    buf += b"\0" * (first_section_off - len(buf))
    buf += b"\x90" * 0x100
    buf += NLIST_64.pack(0, 0x0E, 1, 0, text_vm + 0x1234)  # N_SECT | N_EXT
    buf += strtab.encode()
    buf += b"\0" * (linkedit_off + linkedit_size - len(buf))
    return bytes(buf)


def selftest():
    data = synthetic_macho()
    mf = MachOFile(data)
    assert mf.slice.find_symbol("il2cpp_domain_get").value == 0x100001234
    assert len(mf.slice.commands) == 4
    assert not mf.fat

    mf.inject_dylib(DYLIB_PATH)
    cmds = mf.slice.commands
    assert len(cmds) == 4, f"expected 4 commands, got {len(cmds)}"
    assert all(c.cmd != LC_CODE_SIGNATURE for c in cmds), "code signature not stripped"
    load = [c for c in cmds if c.cmd == LC_LOAD_DYLIB]
    assert len(load) == 1, "expected one LC_LOAD_DYLIB"
    assert DYLIB_PATH.encode() in load[0].raw
    assert mf.slice.find_symbol("il2cpp_domain_get").value == 0x100001234
    assert HEADER_64.size + mf.slice.sizeofcmds <= mf.slice.first_section_off

    # fat wrapper round-trip
    off = 0x1000
    fat_hdr = struct.pack(">II", 0xCAFEBABE, 1)
    fat_arch = struct.pack(">IIIII", 0x0100000C, 0, off, len(mf.data), 12)
    fat = bytearray(fat_hdr + fat_arch + b"\0" * (off - len(fat_hdr) - len(fat_arch)) + mf.data)
    fat_mf = MachOFile(fat)
    assert fat_mf.fat
    assert fat_mf.slice.offset == off
    assert fat_mf.slice.find_symbol("il2cpp_domain_get").value == 0x100001234
    fat_mf.inject_dylib("@executable_path/Frameworks/libsnow2.dylib")
    assert sum(1 for c in fat_mf.slice.commands if c.cmd == LC_LOAD_DYLIB) == 2

    print("[snow] selftest passed: Mach-O parse, symbol lookup, injection, signature strip, fat slice")


def main():
    ap = argparse.ArgumentParser(description="Build SnowSubwayMod IPA")
    ap.add_argument("--ipa", help="input Subway Surfers IPA")
    ap.add_argument("--dylib", help="prebuilt libsnow.dylib (otherwise compile with Xcode)")
    ap.add_argument("--output", default="SnowSubwayMod.ipa", help="output IPA")
    ap.add_argument("--mode", choices=["unsigned", "sideloadly", "trollstore", "ldid", "codesign"],
                    default="unsigned")
    ap.add_argument("--identity", help="codesign identity")
    ap.add_argument("--provision", help="path to .mobileprovision")
    ap.add_argument("--entitlements", help="path to entitlements plist")
    ap.add_argument("--selftest", action="store_true", help="verify Mach-O injector without Xcode")
    args = ap.parse_args()

    if args.selftest:
        selftest()
        return 0
    if not args.ipa:
        ap.error("--ipa is required unless --selftest is used")
    try:
        build_from_ipa(args)
    except (MachOError, RuntimeError, FileNotFoundError, subprocess.CalledProcessError) as e:
        print(f"[snow] error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
