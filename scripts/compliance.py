#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""ASSEMBLE THE LICENCE FILES THAT GO BESIDE A PORT'S .clap, from the patched source tree that was built, and check them.

  compliance.py assemble --tree T --package P --out DIR --ports-dir D --cargo-env K=V ... --upstream NAME --build-name NAME --clap-id ID --rev R --url U --sha S [--note TEXT] [--sources-note TEXT] --patches a b c
  compliance.py check DIR [--gated] [--vizia]     fails (exit 1) naming what is missing

What a modified GPL-3.0 binary needs beside it (GPL-3 section 5 and 6, the notice duties of the permissive licences it links):
  LICENSE                    the GPL-3 text of the plugin
  MODIFIED-NOTICE.txt        that it is modified, what changed, and the DATE (5a)
  SOURCE-OFFER.txt           where the complete corresponding source is (6d), and the build identity
  licenses/cargo/<crate>/    the licence and notice files of every crate linked into the binary, from cargo metadata --locked (the way the pack's own packager does it)
  licenses/INDEX.txt         every crate with its licence expression and source
  licenses/DejaVu.txt, licenses/fonts/...   the licence of every font that is embedded (never modified)
  licenses/third-party/...   a plugin's own third-party notices (Gated's Apache-2.0 pattern bank)
"""
import argparse, json, os, re, subprocess, sys
from pathlib import Path

NOTICE_PREFIX = ("license", "licence", "copying", "copyright", "notice", "unlicense")


def metadata(tree, env, target="x86_64-unknown-linux-gnu"):
    return json.loads(subprocess.check_output(
        ["cargo", "metadata", "--locked", "--format-version", "1", "--filter-platform", target],
        cwd=tree, env=env, text=True, encoding="utf-8"))


def reachable(meta, crate):
    pk = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    start = [i for i in meta["workspace_members"] if pk[i]["name"] == crate]
    if not start:
        raise SystemExit(f"no workspace package named {crate}")
    seen, todo = set(), list(start)
    while todo:
        i = todo.pop()
        if i in seen:
            continue
        seen.add(i)
        todo += [d["pkg"] for d in nodes[i]["deps"] if any(k["kind"] is None for k in d["dep_kinds"])]
    return pk, seen, set(meta["workspace_members"]), start


def notice_files(d):
    return sorted(p for p in d.iterdir() if p.is_file() and p.name.lower().startswith(NOTICE_PREFIX))


def embedded_font_licences(manifest_dir):
    found = []
    for sub in ("assets", "fonts", "resources", "res"):
        base = manifest_dir / sub
        if base.is_dir():
            found += [p for p in base.rglob("*") if p.is_file() and re.match(r"(licen[cs]e|ofl|copying)", p.name, re.I)]
    return sorted(found)


def assemble(a):
    tree, out, ports = Path(a.tree), Path(a.out), Path(a.ports_dir)
    env = dict(kv.split("=", 1) for kv in a.cargo_env)
    meta = metadata(tree, env, a.target)
    pk, seen, ws, start = reachable(meta, a.package)
    plugin = pk[start[0]]
    plugin_dir = Path(plugin["manifest_path"]).parent
    (out / "licenses").mkdir(parents=True, exist_ok=True)
    put = {}  # relative path -> source file
    put_text = {}  # relative path -> generated text

    # 1. THE PLUGIN'S OWN GPL-3 TEXT: its crate's COPYING/LICENSE, else the workspace root's.
    gpl = None
    for d in (plugin_dir, Path(meta["workspace_root"]), tree):
        for p in (notice_files(d) if d.is_dir() else []):
            if "GNU GENERAL PUBLIC LICENSE" in p.read_text(errors="replace")[:400].upper():
                gpl = p
                break
        if gpl:
            break
    if gpl is None:
        raise SystemExit("no GPL-3 text found for " + a.package)
    put["LICENSE"] = gpl

    # 2. EVERY CRATE LINKED IN. A workspace member is the plugin's own source (under the GPL text above); anything else, a path dependency like the nih-plug fork included, brings its own notice.
    upstream_dirs = [tree / "licenses" / "cargo-upstream", ports / "licenses" / "upstream"]
    index = []
    missing = []
    for i in sorted(seen, key=lambda x: (pk[x]["name"], pk[x]["version"])):
        p = pk[i]
        name, ver = p["name"], p["version"]
        if i in ws:
            index.append(f"{name} {ver}\t{p.get('license') or 'the plugin pack (see LICENSE)'}\tworkspace member (source in the source bundle)")
            continue
        mdir = Path(p["manifest_path"]).parent
        files = set(notice_files(mdir))
        if p["license_file"]:
            files.add(mdir / p["license_file"])
        if not files and p["source"] is None:
            files |= set(notice_files(mdir.parent))  # a crate inside a repository whose licence is at the root (nih_plug_derive)
        if not files and (p["source"] or "").startswith("git+"):
            # a crate of a git dependency: the repository's own notice, the nearest one above the crate (the checkout)
            for up in list(mdir.parents)[:4]:
                files |= set(notice_files(up))
                if files or up.name == "checkouts":
                    break
        if not files:
            fallback = "objc2" if p["repository"] == "https://github.com/madsmtm/objc2" else name
            for ud in upstream_dirs:
                if ud.is_dir():
                    files |= set(ud.glob(fallback + ".*"))
        if not files:
            missing.append(f"{name} {ver} ({p['license']}; {p['repository']})")
            continue
        for f in sorted(files):
            put[f"licenses/cargo/{name}-{ver}/{f.name}"] = f
        for f in embedded_font_licences(mdir):
            put[f"licenses/fonts/{name}-{ver}/{f.relative_to(mdir).as_posix().replace('/', '_')}"] = f
        src = (p["source"] or "path").split("+")[0]
        index.append(f"{name} {ver}\t{p.get('license') or 'see files'}\t{src}")

    if missing:
        raise SystemExit("missing licence notices (add each under ports/licenses/upstream/<name>.txt after reading its repository):\n  " + "\n  ".join(missing))

    # 3. FONTS AND THIRD-PARTY NOTICES OF THE PLUGIN PACK ITSELF (DejaVu in its CPU-drawn editors; Gated's Apache-2.0 pattern bank).
    for rel in ("licenses/DejaVu.txt", "licenses/README.md"):
        if (tree / rel).is_file():
            put[rel] = tree / rel
    own = plugin_dir
    if (own / "THIRD_PARTY_NOTICES.md").is_file():
        put["licenses/third-party/THIRD_PARTY_NOTICES.md"] = own / "THIRD_PARTY_NOTICES.md"
        for f in sorted((own / "licenses").glob("*")) if (own / "licenses").is_dir() else []:
            put[f"licenses/third-party/licenses/{f.name}"] = f
    # the MIT crate of ours, vendored by the series
    mit = ports / "licenses" / "optin-guest-LICENSE-MIT.txt"
    for i in seen:
        if pk[i]["name"] == "optin-guest":
            put["licenses/optin-guest/LICENSE-MIT"] = mit

    # A CRATE UNDER THE MPL-2.0 (file-level copyleft): used unmodified; its notice names where its source is (crates.io and its repository, at the version linked), and the source bundle holds the vendored copy.
    mpl = [pk[i] for i in sorted(seen, key=lambda x: pk[x]["name"]) if "MPL" in (pk[i].get("license") or "")]
    if mpl:
        put_text["licenses/MPL-SOURCE.txt"] = "Crates linked into this build under the Mozilla Public License 2.0. They are used UNMODIFIED, exactly as published; their source is available from:\n\n" + "\n".join(
            f"  {p['name']} {p['version']}: https://crates.io/crates/{p['name']}/{p['version']} (source archive https://static.crates.io/crates/{p['name']}/{p['name']}-{p['version']}.crate), repository {p['repository']}; "
            f"licence text: licenses/cargo/{p['name']}-{p['version']}/; a copy of the source is also in the source bundle named in SOURCE-OFFER.txt, under vendor/" for p in mpl) + "\n"
    for rel, text in put_text.items():
        (out / rel).write_text(text)
    for rel, src in put.items():
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(Path(src).read_bytes())
    (out / "licenses" / "INDEX.txt").write_text(
        "Every crate linked into this build (cargo metadata --locked, normal dependencies of " + a.package + ", " + a.target + "): name version <TAB> licence expression <TAB> source\n"
        + "\n".join(index) + "\n")

    # 4. THE NOTICE (a date, and what changed) AND THE SOURCE OFFER.
    notes = "\n".join(
        [
            a.build_name, "",
            f"THIS IS A MODIFIED BUILD of {a.upstream}, {a.note}.",
            "It is not the author's build and not endorsed by the author. It keeps the plugin's CLAP id (" + a.clap_id + ") and every parameter id, so patches and automation made",
            "with the original load in it.",
            "",
            f"Modified: {a.date} (the date of this build; the changes are the patch files named below, last changed {a.series_date}).",
            f"Built from the upstream source at commit {a.rev} with these changes:",
        ] + [f"  - {p}" for p in a.patches] + ([""] + [a.sources_note.strip()] if a.sources_note else []) + [
            "",
            "Licence: GNU General Public License version 3 or (at your option) any later version, no warranty (LICENSE). The licences of the parts linked in are under licenses/ (INDEX.txt lists them).",
            "The patches are under the licence of the file they change; the vendored crate optin-guest is MIT (licenses/optin-guest/LICENSE-MIT).",
        ])
    (out / "MODIFIED-NOTICE.txt").write_text(notes + "\n")
    home = (ports / "SOURCE-HOME").read_text().strip() if (ports / "SOURCE-HOME").is_file() else "(not set)"
    (out / "SOURCE-OFFER.txt").write_text(
        f"""SOURCE OFFER for {a.build_name}

The complete corresponding source of this build (GPL-3 section 6) is the file

    {a.bundle}

among the release assets of the same dated release as this build, at {home} (for as long as this build is offered; the release also holds SHA256SUMS.txt). It holds, with sha256 sums in its MANIFEST.txt:
  - the upstream source archive(s) at the pinned commit(s): {a.url} (sha256 {a.sha}){(' ' + a.sources_note.strip()) if a.sources_note else ''}
  - the patch series and recipes in this repository's ports/ directory (the modifications named in MODIFIED-NOTICE.txt)
  - the vendored MIT crate (optin-guest), the build scripts (scripts/build-port.sh, scripts/compliance.py, scripts/extract-tar.py) and the lock that pins the toolchain and the crates
  - the source of every crate this build links, as pinned by the upstream Cargo.lock (the vendored copy, licenses of each under licenses/cargo/)
To rebuild: unpack it and run scripts/build-port.sh {a.port}. Built with: {a.rustc}.
""")


REQUIRED = ["LICENSE", "MODIFIED-NOTICE.txt", "SOURCE-OFFER.txt", "licenses/INDEX.txt"]


def check(a):
    d = Path(a.dir)
    bad = [r for r in REQUIRED if not (d / r).is_file() or (d / r).stat().st_size == 0]
    if (d / "LICENSE").is_file() and "GNU GENERAL PUBLIC LICENSE" not in (d / "LICENSE").read_text(errors="replace").upper():
        bad.append("LICENSE (not the GPL text)")
    n = (d / "MODIFIED-NOTICE.txt")
    if n.is_file() and not re.search(r"Modified: \d{4}-\d{2}-\d{2}", n.read_text()):
        bad.append("MODIFIED-NOTICE.txt has no 'Modified: YYYY-MM-DD'")
    s = (d / "SOURCE-OFFER.txt")
    if s.is_file() and not re.search(r"feathers-ports-source-\S+\.tar\.gz", s.read_text()):
        bad.append("SOURCE-OFFER.txt names no source bundle")
    cargo = d / "licenses" / "cargo"
    if not cargo.is_dir() or sum(1 for _ in cargo.rglob("*") if _.is_file()) < 20:
        bad.append("licenses/cargo (fewer than 20 notice files)")
    idx = d / "licenses" / "INDEX.txt"
    if idx.is_file() and cargo.is_dir():
        for line in idx.read_text().splitlines()[1:]:
            name, ver = line.split("\t")[0].split(" ")[:2]
            if "workspace member" in line:
                continue
            if not (cargo / f"{name}-{ver}").is_dir():
                bad.append(f"licenses/cargo/{name}-{ver} missing")
    if a.gated and not (d / "licenses/third-party/licenses/Apache-2.0.txt").is_file():
        bad.append("Gated's Apache-2.0 text")
    if a.dejavu and not (d / "licenses/DejaVu.txt").is_file():
        bad.append("licenses/DejaVu.txt")
    if a.vizia and not any(f.is_file() for f in (d / "licenses/fonts").rglob("*")):
        bad.append("licenses/fonts (the embedded Noto Sans OFL text)")
    if idx.is_file() and "MPL" in idx.read_text() and not (d / "licenses/MPL-SOURCE.txt").is_file():
        bad.append("licenses/MPL-SOURCE.txt (a crate under the MPL is linked: its notice must say where its source is)")
    claps = list(d.glob("*.clap"))
    if not claps:
        bad.append("no .clap in " + str(d))
    if bad:
        print("NOT COMPLIANT: " + str(d) + "\n  missing: " + "\n  missing: ".join(bad), file=sys.stderr)
        sys.exit(1)
    print("ok  " + str(d))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("assemble")
    for k in ("tree", "package", "out", "ports-dir", "upstream", "build-name", "clap-id", "rev", "url", "sha", "date", "series-date", "rustc", "port", "bundle", "note"):
        s.add_argument("--" + k, required=True)
    s.add_argument("--sources-note", default="")
    s.add_argument("--target", default="x86_64-unknown-linux-gnu")  # the platform whose dependency set is listed (the notices differ per OS)
    s.add_argument("--cargo-env", nargs="+", required=True)
    s.add_argument("--patches", nargs="*", default=[])
    c = sub.add_parser("check")
    c.add_argument("dir")
    c.add_argument("--gated", action="store_true")
    c.add_argument("--dejavu", action="store_true")
    c.add_argument("--vizia", action="store_true")
    a = ap.parse_args()
    {"assemble": assemble, "check": check}[a.cmd](a)


main()
