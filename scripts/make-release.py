#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""ASSEMBLE ONE DATED RELEASE of the published ports (every recipe marked published=yes: the pack's plugins, Diopser and Spectral Compressor): dist/release-DATE/ holds
  feathers-ports-linux-x86_64-DATE.zip      every published port's folder (the <Name>-feathers.clap and its licence, notice and source-offer files)
  feathers-ports-macos-universal-DATE.zip   with --ci-dir: the macOS and Windows zips of a ports-build run (verified against that run's SHA256SUMS-ci.txt, renamed, not altered)
  feathers-ports-windows-x86_64-DATE.zip
  feathers-ports-source-DATE.tar.gz         the complete corresponding source (scripts/make-source-bundle.py)
  INDEX.txt                                 the plugins, a licence per plugin, how to install, which Feathers build is needed (also README.txt in the zip)
  SHA256SUMS.txt                            over every file above

  scripts/make-release.py [--date YYYY-MM-DD] [--ci-dir DIR --ci-run URL --ci-commit SHA]     (needs one build-port.sh run per published port with the same FEATHERS_PORTS_DATE, then make-source-bundle.py)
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


sys.path.insert(0, str(here / "scripts"))
from release_index import make_index  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--date", default=os.environ.get("FEATHERS_PORTS_DATE") or time.strftime("%Y-%m-%d", time.gmtime()))
    ap.add_argument("--ci-dir", help="the downloaded artefact of a ports-build run (its two zips and SHA256SUMS-ci.txt): adds the macOS and Windows zips")
    ap.add_argument("--ci-run", help="the URL of that run (recorded in INDEX.txt)")
    ap.add_argument("--ci-commit", help="the commit that run built (recorded in INDEX.txt)")
    a = ap.parse_args()
    if a.ci_dir and not (a.ci_run and a.ci_commit):
        raise SystemExit("--ci-dir needs --ci-run and --ci-commit: the index states where those binaries came from")
    # THE LINUX BUILDS COME FROM THE CI RUN TOO (ubuntu-22.04, glibc floor 2.35): when --ci-dir holds the Linux zip, unpack it over dist/ (each port's folder) so that the checks below and the
    # Linux zip made from dist/ are of the CI-built files. Without it, dist/ is what a local build-port.sh run left (the earlier way).
    if a.ci_dir:
        lz = sorted(Path(a.ci_dir).glob(f"feathers-ports-{a.date}-linux-x86_64.zip"))
        if lz:
            sums_l = {}
            for line in (Path(a.ci_dir) / "SHA256SUMS-ci.txt").read_text().splitlines():
                h, _, n = line.partition("  ")
                sums_l[n.strip().lstrip("./")] = h
            if sha(lz[0]) != sums_l.get(lz[0].name):
                raise SystemExit(f"{lz[0].name}: sha256 differs from the run's SHA256SUMS-ci.txt")
            with zipfile.ZipFile(lz[0]) as zf:
                tops = sorted({n.split("/")[0] for n in zf.namelist() if "/" in n})
                for t in tops:
                    shutil.rmtree(here / "dist" / t, ignore_errors=True)
                zf.extractall(here / "dist")
                for info in zf.infolist():  # zipfile drops the executable bit; a plugin file is opened by dlopen and needs none, but keep the .clap as built
                    mode = info.external_attr >> 16
                    if mode:
                        os.chmod(here / "dist" / info.filename, mode)
            print(f"linux: the CI zip {lz[0].name} unpacked over dist/ ({len(tops)} folders)")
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
    ci = None
    ci_zips = []
    if a.ci_dir:
        cdir = Path(a.ci_dir)
        sums = {}
        for line in (cdir / "SHA256SUMS-ci.txt").read_text().splitlines():
            h, _, n = line.partition("  ")
            sums[n.strip().lstrip("./")] = h
        for osname, tag in (("macos", "macos-universal"), ("windows", "windows-x86_64")):
            found = sorted(cdir.glob(f"feathers-ports-{a.date}-{tag}.zip"))
            if len(found) != 1:
                raise SystemExit(f"{cdir} holds no feathers-ports-{a.date}-{tag}.zip (was the run made with date={a.date}?)")
            z = found[0]
            if sha(z) != sums.get(z.name):
                raise SystemExit(f"{z.name}: sha256 differs from the run's SHA256SUMS-ci.txt")
            ci_zips.append((z, f"feathers-ports-{tag}-{a.date}.zip"))
        ci = {"run": a.ci_run, "commit": a.ci_commit, "sums": {new: sums[z.name] for z, new in ci_zips}}
    systems = ["linux"] + (["macos", "windows"] if ci else [])
    index = make_index(a.date, systems, ci)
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
    # THE INSTALLERS READ INDEX.txt: a row is found by the file's real name, and its id is what stands inside "[clap id ...]" (nothing else inside the brackets). Checked here against the folders just zipped.
    have = {f.name for d in ports for f in d.iterdir() if f.name.endswith("-feathers.clap")}
    seen = set()
    for line in index.splitlines():
        m = re.match(r"^\s+(\S+-feathers\.clap)\s", line)
        if not m:
            continue
        seen.add(m.group(1))
        if not re.search(r"\[clap id [A-Za-z0-9._-]+\]", line):
            raise SystemExit(f"INDEX.txt row is not readable by the installers (the bracket must be exactly [clap id X]): {line}")
    if seen != have:
        raise SystemExit(f"INDEX.txt rows and the plugin files differ: rows only {sorted(seen - have)}, files only {sorted(have - seen)}")
    shutil.copy(bundle, out / bundle.name)
    (out / "INDEX.txt").write_text(index)
    for z, new in ci_zips:
        shutil.copy(z, out / new)
    if ci:
        # THE BUNDLE MUST HOLD EVERY CRATE EVERY SYSTEM IN THIS RELEASE LINKS: checked against the bundle's own MANIFEST.txt, the artefact that is published
        import tarfile
        with tarfile.open(bundle) as tf:
            mf = [m for m in tf.getmembers() if m.name.endswith("/MANIFEST.txt")][0]
            manifest = out / "MANIFEST.check.txt"
            manifest.write_bytes(tf.extractfile(mf).read())
        rc = subprocess.call([sys.executable, "-I", str(here / "scripts/check-source-complete.py"), "--manifest", str(manifest)])
        manifest.unlink()
        if rc != 0:
            shutil.rmtree(out, ignore_errors=True)
            raise SystemExit("the source bundle is missing crates that a published binary links: not assembling")
    assets = [zname] + [out / new for _, new in ci_zips] + [out / bundle.name, out / "INDEX.txt"]
    (out / "SHA256SUMS.txt").write_text("".join(f"{sha(p)}  {p.name}\n" for p in assets))
    for p in sorted(out.iterdir()):
        print(f"{p.stat().st_size:>12}  {p.name}")


main()