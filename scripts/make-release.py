#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""ASSEMBLE ONE DATED RELEASE of the published ports (every recipe marked published=yes: the pack's plugins, Diopser and Spectral Compressor): dist/release-DATE/ holds
  feathers-ports-linux-x86_64-DATE.zip      every published port's folder (the <Name>-feathers.clap and its licence, notice and source-offer files)
  feathers-ports-source-DATE.tar.gz         the complete corresponding source (scripts/make-source-bundle.py)
  INDEX.txt                                 the plugins, a licence per plugin, how to install, which Feathers build is needed (also README.txt in the zip)
  SHA256SUMS.txt                            over the three files above

  scripts/make-release.py [--date YYYY-MM-DD]     (needs one build-port.sh run per published port with the same FEATHERS_PORTS_DATE, then make-source-bundle.py)
Refuses to assemble unless tests/test-dist.sh passes. Nothing is uploaded: scripts are in PUBLISH.md for a person to run.
"""
import argparse, hashlib, os, re, shutil, subprocess, sys, time, zipfile
from pathlib import Path

here = Path(__file__).resolve().parent.parent


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


# what each port's level 1 covers (the nih-plug set's sliders, the pack's rotary dials, Six Sines' knobs and sliders)
COVERS = {"diopser": "sliders", "spectral-compressor": "sliders"}


def recipe_var(text, key, default=""):
    m = re.search(r'^' + key + r'="?([^"\n]*)"?$', text, re.M)
    return m.group(1) if m else default


def make_index(date, dirs):
    rows = []
    for d in dirs:
        rt = (here / "ports" / d.name / "recipe").read_text()
        name = recipe_var(rt, "build_name")
        lic = recipe_var(rt, "licence", "GPL-3.0-or-later")
        up = recipe_var(rt, "upstream_name")
        ids = recipe_var(rt, "upstream_clap_id")
        rows.append(f"  {name + '.clap':<40} {lic:<20} {up:<22} {COVERS.get(d.name, 'rotary dials')}   [clap id {ids}]")
    nl = chr(10)
    return f"""FEATHERS BUILDS, {date}: {len(dirs)} CLAP plugins, Linux x86-64 only
https://github.com/owlet-labs/feathers-ports

MODIFIED builds of other people's plugins. They are not the authors' builds, not affiliated with and not endorsed by the original authors, who are credited in each
folder's notice. "-feathers" in a name means: the plugin with a small change, so that a host which offers the Feathers opt-in (level 1, parameter modulation display)
can show how far its modulation reaches on the controls and take an assignment there. In any other host the plugins behave as the originals.

LICENCE PER PLUGIN (also in each folder's NOTICE or MODIFIED-NOTICE, with the licence texts and those of everything linked in):
  file                                     licence              upstream plugin        level 1 on
{nl.join(rows)}
Every plugin is GPL-3.0-or-later. The patches are under the licence of the file they change. No warranty.

TO INSTALL BY HAND: copy the .clap file (one file per plugin) into your CLAP folder (~/.clap on Linux) and rescan in your host.
These builds KEEP the original plugin's CLAP id and parameter ids, so patches and automation made with the original load in them. For the same reason do NOT keep the
official build of the same plugin installed beside them: a host sees two plugins with one id. Take one or the other out of the CLAP folder.

NEEDS, to be hosted in Feathers: a Feathers build with the entry-only export set and the scan and frame-teardown fixes, which is NOT the released v0.3.0. With v0.3.0 a plugin
built with a shared libstdc++ can crash the scan. All of these are audio effects, which is what Feathers' Plugin device hosts. Other hosts: untested here. macOS and Windows: not built, not tested.

SOURCE: every folder's SOURCE-OFFER.txt names the one source asset, feathers-ports-source-{date}.tar.gz (the upstream archives at their pinned commits, our patches, recipes and
scripts, the vendored crates; MANIFEST.txt lists the sha256 of every member). Check the downloads with SHA256SUMS.txt.
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--date", default=os.environ.get("FEATHERS_PORTS_DATE") or time.strftime("%Y-%m-%d", time.gmtime()))
    a = ap.parse_args()
    if subprocess.call([str(here / "tests/test-dist.sh")]) != 0:
        raise SystemExit("tests/test-dist.sh fails: not assembling a release")
    bundle = here / "dist" / f"feathers-ports-source-{a.date}.tar.gz"
    if not bundle.is_file():
        raise SystemExit(f"missing {bundle}: run scripts/make-source-bundle.py --date {a.date}")
    ports = []
    for r in sorted((here / "ports").glob("*/recipe")):
        if re.search(r"^published=yes$", r.read_text(), re.M):
            d = here / "dist" / r.parent.name
            claps = sorted(d.glob("*-feathers.clap"))
            if not claps:
                raise SystemExit(f"{r.parent.name} is not built: {d}")
            offer = (d / "SOURCE-OFFER.txt").read_text()
            if bundle.name not in offer:
                raise SystemExit(f"{d}/SOURCE-OFFER.txt names a different source bundle than {bundle.name}: rebuild every port with FEATHERS_PORTS_DATE={a.date}")
            ports.append(d)
    index = make_index(a.date, ports)
    out = here / "dist" / f"release-{a.date}"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    zname = out / f"feathers-ports-linux-x86_64-{a.date}.zip"
    with zipfile.ZipFile(zname, "w", zipfile.ZIP_DEFLATED) as z:
        for d in ports:
            for p in sorted(d.rglob("*")):
                if p.is_file():
                    zi = zipfile.ZipInfo.from_file(p, f"{d.name}/{p.relative_to(d).as_posix()}")
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    zi.date_time = (1980, 1, 1, 0, 0, 0)
                    z.writestr(zi, p.read_bytes())
        z.writestr("README.txt", index)
    shutil.copy(bundle, out / bundle.name)
    (out / "INDEX.txt").write_text(index)
    (out / "SHA256SUMS.txt").write_text("".join(f"{sha(p)}  {p.name}\n" for p in (zname, out / bundle.name, out / "INDEX.txt")))
    for p in sorted(out.iterdir()):
        print(f"{p.stat().st_size:>12}  {p.name}")


main()
