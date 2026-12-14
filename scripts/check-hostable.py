#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""IS THIS PLUGIN FILE HOSTABLE IN FEATHERS' PLUGIN DEVICE? The scanner's own rule (src/hosting/plugin_directory.cpp): a plugin is supported when its descriptor lists the
feature "audio-effect" (CLAP_PLUGIN_FEATURE_AUDIO_EFFECT); an instrument or a note effect is listed as unsupported ("the Plugin device has no note input yet").

  scripts/check-hostable.py FILE.clap...      prints  id | features | supported=1/0  per plugin of each file; exit 1 if any is not supported

Each file is opened in its own process (a plugin's static initialisers do not meet another's), with an empty environment and no home directory content.
"""
import ctypes, os, subprocess, sys


class Version(ctypes.Structure):
    _fields_ = [("major", ctypes.c_uint32), ("minor", ctypes.c_uint32), ("revision", ctypes.c_uint32)]


class Descriptor(ctypes.Structure):  # clap_plugin_descriptor_t
    _fields_ = [("clap_version", Version), ("id", ctypes.c_char_p), ("name", ctypes.c_char_p), ("vendor", ctypes.c_char_p), ("url", ctypes.c_char_p),
                ("manual_url", ctypes.c_char_p), ("support_url", ctypes.c_char_p), ("version", ctypes.c_char_p), ("description", ctypes.c_char_p),
                ("features", ctypes.POINTER(ctypes.c_char_p))]


class Factory(ctypes.Structure):  # clap_plugin_factory_t
    _fields_ = [("get_plugin_count", ctypes.CFUNCTYPE(ctypes.c_uint32, ctypes.c_void_p)),
                ("get_plugin_descriptor", ctypes.CFUNCTYPE(ctypes.POINTER(Descriptor), ctypes.c_void_p, ctypes.c_uint32)),
                ("create_plugin", ctypes.c_void_p)]


class Entry(ctypes.Structure):  # clap_plugin_entry_t
    _fields_ = [("clap_version", Version), ("init", ctypes.CFUNCTYPE(ctypes.c_bool, ctypes.c_char_p)), ("deinit", ctypes.CFUNCTYPE(None)),
                ("get_factory", ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_char_p))]


def library_of(path):
    """The file a host would load: a macOS .clap is a bundle directory (Contents/MacOS/<executable>); elsewhere it is the file itself."""
    if os.path.isdir(path):
        macos = os.path.join(path, "Contents", "MacOS")
        names = sorted(os.listdir(macos))
        return os.path.join(macos, names[0])
    return path


def child(path):
    lib = ctypes.CDLL(library_of(path), mode=ctypes.RTLD_LOCAL)
    entry = Entry.in_dll(lib, "clap_entry")
    if not entry.init(path.encode()):
        print("init failed")
        sys.exit(3)
    fac = ctypes.cast(entry.get_factory(b"clap.plugin-factory"), ctypes.POINTER(Factory)).contents
    bad = 0
    for i in range(fac.get_plugin_count(ctypes.addressof(fac))):
        d = fac.get_plugin_descriptor(ctypes.addressof(fac), i).contents
        feats, k = [], 0
        while d.features and d.features[k]:
            feats.append(d.features[k].decode())
            k += 1
        ok = "audio-effect" in feats
        bad += not ok
        print(f"{d.id.decode()} | {' '.join(feats)} | supported={int(ok)}")
    sys.exit(1 if bad else 0)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--child":
        child(sys.argv[2])
    rc = 0
    for f in sys.argv[1:]:
        # Linux keeps its empty environment; Windows needs SystemRoot to load a DLL at all, macOS needs nothing it does not have in /usr/bin.
        env = {"HOME": "/nonexistent", "PATH": "/usr/bin:/bin"}
        if sys.platform == "win32":
            env = {k: v for k, v in os.environ.items() if k.upper() in ("SYSTEMROOT", "PATH", "TEMP", "TMP")}
        r = subprocess.run([sys.executable, "-I", __file__, "--child", f], capture_output=True, text=True, env=env)
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            rc = 1
            sys.stderr.write(f"not hostable: {f} (exit {r.returncode}) {r.stderr[-200:]}\n")
    sys.exit(rc)


main()
