#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""MAKE THE COMPLETE CORRESPONDING SOURCE OF THE PORTS IN dist/ (GPL-3 section 6): one tarball per release, dist/feathers-ports-source-DATE.tar.gz.

  scripts/make-source-bundle.py [--date YYYY-MM-DD]      (FEATHERS_PORTS_DATE sets the default; each build-port.sh run names this file in its SOURCE-OFFER.txt)

It holds: every upstream archive named by a ports/*/SOURCE (the pack's, the nih-plug fork's and the 19 of Six Sines: ONE source asset for every published port, so a single offer and one MANIFEST cover them all) (the pinned commits, sha256 checked against the pin), ports/ (series, recipes, patches, licence fallbacks, SOURCE-HOME),
scripts/, README.md and LICENSE, and for each source set the vendored source of every crate its Cargo.lock names (cargo vendor --locked in the patched tree the last build left under work/),
so that nothing needed to rebuild comes from a server that may have changed. MANIFEST.txt lists the sha256 of every member. Needs one build of a port of each set to have run first.
"""
import argparse, hashlib, io, os, re, subprocess, sys, tarfile, tempfile, time
from pathlib import Path

here = Path(__file__).resolve().parent.parent


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ONLY RECIPES MARKED published=yes ARE PUBLISHED (Crossover stays local); the bundle holds the source set of each published port.
def published_sets():
    sets = set()
    for r in sorted((here / "ports").glob("*/recipe")):
        text = r.read_text()
        if re.search(r"^published=yes$", text, re.M):
            m = re.search(r"^source_dir=(\S+)", text, re.M)
            sets.add(m.group(1) if m else "nih-plug")
    return sets


def sources():
    """(source set, url, sha256, cache file) for every SOURCE line of the published sets."""
    out = []
    for src in sorted(p for s in published_sets() for p in (here / "ports").glob(s + "/SOURCE")):
        for line in src.read_text().splitlines():
            if not line.strip() or line.startswith("#"):
                continue
            f = line.split()
            url, digest, rev = f[0], f[1], f[2]
            cname = f[4] if len(f) > 4 else f"nih-plug-{rev}.tar.gz"
            out.append((src.parent.name, url, digest, here / "src-cache" / cname))
    return out


def recipes():
    sets = {}
    for r in sorted((here / "ports").glob("*/recipe")):
        text = r.read_text()
        m = re.search(r"^source_dir=(\S+)", text, re.M)
        sets.setdefault(m.group(1) if m else "nih-plug", []).append(r.parent.name)
    return {k: v for k, v in sets.items() if k in published_sets()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--date", default=os.environ.get("FEATHERS_PORTS_DATE") or time.strftime("%Y-%m-%d", time.gmtime()))
    a = ap.parse_args()
    name = f"feathers-ports-source-{a.date}"
    dist = here / "dist"
    dist.mkdir(exist_ok=True)
    out = dist / (name + ".tar.gz")
    members = {}  # arcname -> Path or bytes

    for setname, url, digest, cache in sources():
        if not cache.is_file():
            raise SystemExit(f"missing archive {cache} (run a build of a {setname} port first)")
        if sha(cache) != digest:
            raise SystemExit(f"{cache}: sha256 is not the pin {digest}")
        members[f"{name}/upstream/{cache.name}"] = cache
    local = {r.parent.name for r in (here / "ports").glob("*/recipe") if not re.search(r"^published=yes$", r.read_text(), re.M)}
    unused_sets = {p.parent.name for p in (here / "ports").glob("*/SOURCE")} - published_sets()
    for sub in ("ports", "scripts", "tests", ".github"):  # .github: the workflow that builds the macOS and Windows binaries is part of their build instructions
        for p in sorted((here / sub).rglob("*")):
            if sub == "ports" and (p.relative_to(here / sub).parts[0] in local | unused_sets):
                continue
            if p.is_file() and "__pycache__" not in p.parts:
                members[f"{name}/{sub}/{p.relative_to(here / sub).as_posix()}"] = p
    for f in ("README.md", "LICENSE"):
        if (here / f).is_file():
            members[f"{name}/{f}"] = here / f

    # the vendored crates build-port.sh built from (vendor/<set>/): the bundle ships exactly these, so a rebuild sees the same files
    for setname in recipes():
        rp = here / "ports" / setname / "recipe"
        if rp.is_file() and re.search(r"^kind=cmake$", rp.read_text(), re.M):
            continue  # a CMake port builds from the pinned archives alone: no vendored crates
        vend = here / "vendor" / setname
        if not ((vend / "cargo-config.toml").is_file() or (vend / "cargo-home.done").is_file()):
            raise SystemExit(f"no vendor/{setname}/ (run build-port.sh for a {setname} port first)")
        for p in sorted(vend.rglob("*")):
            if p.is_file():
                members[f"{name}/vendor/{setname}/{p.relative_to(vend).as_posix()}"] = p
    manifest = io.StringIO()
    for arc in sorted(members):
        v = members[arc]
        data = v if isinstance(v, bytes) else None
        digest = hashlib.sha256(data).hexdigest() if data is not None else sha(v)
        manifest.write(f"{digest}  {arc[len(name) + 1:]}\n")
    members[f"{name}/MANIFEST.txt"] = manifest.getvalue().encode()
    with tarfile.open(out, "w:gz") as tf:
        for arc in sorted(members):
            v = members[arc]
            if isinstance(v, bytes):
                ti = tarfile.TarInfo(arc)
                ti.size, ti.mtime, ti.mode = len(v), 0, 0o644
                tf.addfile(ti, io.BytesIO(v))
            else:
                ti = tf.gettarinfo(str(v), arc)
                ti.uid = ti.gid = 0
                ti.uname = ti.gname = ""
                ti.mtime = 0
                with open(v, "rb") as f:
                    tf.addfile(ti, f)
    print(f"wrote {out} ({out.stat().st_size} bytes, {len(members)} files, sha256 {sha(out)})")


main()
