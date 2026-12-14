#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""LIST THE DLLS A WINDOWS .clap IMPORTS (standard library only), AND FAIL ON ONE THAT IS NOT A SYSTEM LIBRARY.
  pe-imports.py FILE
A plugin built with the C runtime linked statically needs nothing a user must install: every import is a DLL that ships with Windows. The list below is
deliberately plain; a name it does not know is printed and fails the run, so a person reads it and either adds it (it is a system DLL) or fixes the build."""
import struct, sys

SYSTEM = {n + ".dll" for n in (
    "kernel32 user32 gdi32 advapi32 shell32 ole32 oleaut32 shlwapi comdlg32 comctl32 ws2_32 winmm imm32 dwmapi uxtheme version bcrypt ncrypt ntdll "
    "opengl32 crypt32 secur32 userenv setupapi propsys shcore dxgi d3d11 d3d12 d3dcompiler_47 dwrite d2d1 wininet winhttp netapi32 iphlpapi rpcrt4 "
    "cfgmgr32 powrprof dbghelp normaliz msimg32 uiautomationcore msvcrt ucrtbase user kernelbase win32u gdiplus mswsock dnsapi wldap32 xinput1_4 "
    "bcryptprimitives dinput8 hid avrt mf mfplat mfreadwrite windowscodecs dcomp dxcore").split()}


def imports(path):
    d = open(path, "rb").read()
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    if d[pe:pe + 4] != b"PE\0\0":
        raise SystemExit("not a PE file: " + path)
    nsec, = struct.unpack_from("<H", d, pe + 6)
    optsz, = struct.unpack_from("<H", d, pe + 20)
    opt = pe + 24
    magic, = struct.unpack_from("<H", d, opt)
    dd = opt + (112 if magic == 0x20B else 96)
    rva, size = struct.unpack_from("<II", d, dd + 8)  # the import directory is entry 1
    secs = []
    for i in range(nsec):
        o = opt + optsz + 40 * i
        vsize, va, rawsize, raw = struct.unpack_from("<IIII", d, o + 8)
        secs.append((va, max(vsize, rawsize), raw))

    def off(r):
        for va, n, raw in secs:
            if va <= r < va + n:
                return r - va + raw
        raise SystemExit("bad rva")
    names = []
    if rva:
        p = off(rva)
        while True:
            oft, ts, fc, name, ft = struct.unpack_from("<IIIII", d, p)
            if not name:
                break
            q = off(name)
            names.append(d[q:d.index(b"\0", q)].decode("ascii").lower())
            p += 20
    return names


def main():
    names = imports(sys.argv[1])
    unknown = [n for n in names if n not in SYSTEM and not n.startswith("api-ms-win-")]
    print("imports:", " ".join(names))
    if unknown:
        print("NOT A KNOWN SYSTEM DLL: " + " ".join(unknown), file=sys.stderr)
        sys.exit(1)


main()
