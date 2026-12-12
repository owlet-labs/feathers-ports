#!/usr/bin/env python3
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""PROVE THAT THE SOURCE BUNDLE HOLDS EVERY CRATE EACH PUBLISHED BINARY LINKS, ON EVERY OPERATING SYSTEM IT IS PUBLISHED FOR.

  scripts/check-source-complete.py [--manifest MANIFEST.txt | --vendor-dir vendor] [--set nih-plug|tract-pack ...] [--target TRIPLE ...]

For each source set it takes the patched tree the last build left under work/ and asks cargo, from the tree's own Cargo.lock (--locked) and nothing else, which packages are linked
for each target triple (cargo metadata --filter-platform: the packages the lock resolves for that target, a superset of what the linker takes). Every package that is not a workspace
member must then be present in what the bundle ships:
  - tract-pack: vendor/tract-pack/crates/<name>-<version>/ (cargo vendor --versioned-dirs takes the whole lock, every target),
  - nih-plug:   vendor/nih-plug/cargo-home/registry/cache/*/<name>-<version>.crate for a registry crate, and vendor/nih-plug/cargo-home/git/checkouts/<repo>-*/<rev7>/ for a git one
                (a cargo home filled by cargo fetch --locked; a fetch for one target alone leaves the other targets' crates out, which is what this check found).
It reads either the bundle's own MANIFEST.txt (the artefact that is published: use this for the release) or the vendor directory on disk (before the bundle is made). A missing package
is printed and the exit status is 1. It needs network only for cargo's own metadata step (a scratch CARGO_HOME under work/); it reads nothing the build did not already pin.
"""
import argparse, json, os, re, subprocess, sys
from pathlib import Path

here = Path(__file__).resolve().parent.parent
TARGETS = ["x86_64-unknown-linux-gnu", "aarch64-apple-darwin", "x86_64-apple-darwin", "x86_64-pc-windows-msvc"]
SETS = {"nih-plug": ("work/tree-diopser", "nightly-2026-11-01"), "tract-pack": ("work/tree-hd26", "stable")}


def tree_of(setname):
    d = here / SETS[setname][0]
    subs = [p for p in d.iterdir() if (p / "Cargo.lock").is_file()]
    if len(subs) != 1:
        sys.exit(f"{d}: expected one patched tree with a Cargo.lock, found {len(subs)} (run build-port.sh for a {setname} port first)")
    return subs[0]


def cargo_bin(toolchain):
    return Path(os.environ.get("FEATHERS_PORTS_TOOLCHAIN_BIN") or Path.home() / ".local/rustup/toolchains" / f"{toolchain}-x86_64-unknown-linux-gnu/bin") / "cargo"


def linked(setname, target):
    tree = tree_of(setname)
    cargo = cargo_bin(SETS[setname][1])
    scratch = here / "work" / "cargo-check"
    env = {"PATH": f"{cargo.parent}:/usr/bin:/bin", "HOME": str(here / "work" / "home"), "CARGO_HOME": str(scratch), "CARGO_TERM_COLOR": "never"}
    r = subprocess.run([str(cargo), "metadata", "--format-version", "1", "--locked", "--filter-platform", target], cwd=tree, env=env, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"cargo metadata failed for {setname} {target}:\n{r.stderr[-1500:]}")
    meta = json.loads(r.stdout)
    members = set(meta["workspace_members"])
    ids = {n["id"] for n in meta["resolve"]["nodes"]}
    out = []
    for p in meta["packages"]:
        if p["id"] in members or p["source"] is None or p["id"] not in ids:
            continue
        out.append((p["name"], p["version"], p["source"]))
    return sorted(set(out))


def shipped(args):
    """The set of relative paths the bundle holds under vendor/."""
    if args.manifest:
        return {line.split("  ", 1)[1].strip() for line in Path(args.manifest).read_text().splitlines() if "  " in line}
    out = set()
    root = Path(args.vendor_dir)
    for p in root.rglob("*"):
        if p.is_file():
            out.add("vendor/" + p.relative_to(root).as_posix())
    return out


def present(setname, name, version, source, files, dirs):
    if setname == "tract-pack":
        return f"vendor/tract-pack/crates/{name}-{version}/" in dirs
    if source.startswith("registry+"):
        return any(f.startswith("vendor/nih-plug/cargo-home/registry/cache/") and f.endswith(f"/{name}-{version}.crate") for f in files)
    m = re.match(r"git\+(.+?)(?:\?[^#]*)?#([0-9a-f]{40})$", source)
    if m:
        repo = m.group(1).rstrip("/").rsplit("/", 1)[-1].removesuffix(".git")
        rev7 = m.group(2)[:7]
        return any(re.match(rf"vendor/nih-plug/cargo-home/git/checkouts/{re.escape(repo)}-[0-9a-f]+/{rev7}/", f) for f in files)
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest")
    ap.add_argument("--vendor-dir", default=str(here / "vendor"))
    ap.add_argument("--set", action="append", choices=list(SETS))
    ap.add_argument("--target", action="append")
    a = ap.parse_args()
    files = shipped(a)
    dirs = {f.rsplit("/", 1)[0] + "/" for f in files if "/" in f}
    bad = 0
    print(f"{'set':11} {'target':26} {'linked':>6} {'missing':>7}")
    for setname in a.set or list(SETS):
        for target in a.target or TARGETS:
            pk = linked(setname, target)
            miss = [x for x in pk if not present(setname, x[0], x[1], x[2], files, dirs)]
            print(f"{setname:11} {target:26} {len(pk):6d} {len(miss):7d}")
            for n, v, s in miss[:40]:
                print(f"    MISSING {n} {v}  ({s.split('#')[0][:70]})")
            if len(miss) > 40:
                print(f"    ... and {len(miss) - 40} more")
            bad += len(miss)
    print("COMPLETE" if bad == 0 else f"INCOMPLETE: {bad} package(s) linked for a published target are not in the bundle")
    sys.exit(1 if bad else 0)


main()
