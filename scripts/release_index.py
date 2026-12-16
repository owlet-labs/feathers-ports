# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
"""THE RELEASE'S INDEX TEXT (INDEX.txt, and the README.txt of the Linux zip): the plugins with a licence each, how to install by hand on each system, what was and was not run, and where
each binary came from. One writer for make-release.py (the release) and assemble-mirror.py (the CI test of the installers), so the table the installers read is the table people read."""
import re
from pathlib import Path

here = Path(__file__).resolve().parent.parent

# what each port's level 1 covers (the nih-plug set's sliders, the pack's rotary dials)
COVERS = {"diopser": "sliders", "spectral-compressor": "sliders", "surge-xt-effects": "rotary knobs"}
# the formats each port is built in (CLAP everywhere; Surge XT Effects also as a VST3, labelled a draft: the host side of that binding is a draft)
FORMATS = {"surge-xt-effects": "CLAP and VST3 (draft binding)"}
SYSTEMS = {
    "linux": "Linux x86-64",
    "macos": "macOS (universal: Apple silicon and Intel)",
    "windows": "Windows x86-64",
}


def recipe_var(text, key, default=""):
    m = re.search(r'^' + key + r'="?([^"\n]*)"?$', text, re.M)
    return m.group(1) if m else default


def published_ports():
    out = []
    for r in sorted((here / "ports").glob("*/recipe")):
        text = r.read_text()
        if re.search(r"^published=yes$", text, re.M):
            out.append((r.parent.name, text))
    return out


def make_index(date, systems, ci=None):
    """systems: the keys of SYSTEMS this release holds a zip for. ci: {"run": url, "commit": sha, "sums": {zipname: sha256}} for the macOS and Windows zips, or None."""
    ports = published_ports()
    rows = []
    others = []  # ports whose licence is not the pack's GPL-3.0-or-later
    for name, rt in ports:
        build = recipe_var(rt, "build_name")
        lic = recipe_var(rt, "licence", "GPL-3.0-or-later")
        up = recipe_var(rt, "upstream_name")
        ids = recipe_var(rt, "upstream_clap_id")
        if lic != "GPL-3.0-or-later":
            others.append((build, lic))
        fmt = FORMATS.get(name, "CLAP")
        # THE ROW'S FIRST COLUMN IS THE FILE'S REAL NAME (hyphens, never a space) and the bracket is exactly "[clap id X]": the installers find the row by the file name and read the id between the
        # brackets. The format note goes after the bracket, outside it.
        fname = recipe_var(rt, "file_name", build)
        note = f" {fmt}" if name in FORMATS else ""
        rows.append(f"  {fname + '.clap':<40} {lic:<20} {up:<22} {COVERS.get(name, 'rotary dials')}   [clap id {ids}]{note}")
    nl = chr(10)
    names = ", ".join(SYSTEMS[s] for s in systems)
    licence_line = "Every plugin is GPL-3.0-or-later. "
    if others:
        licence_line = ("Every plugin is GPL-3.0-or-later except " + ", ".join(f"{b} ({l})" for b, l in others)
                        + ": that one is GPL version 3 ONLY, because the JUCE library and the VST3 SDK it is built with are taken under their GPL version 3 option. ")
    prov = ""
    if ci:
        prov = f"""
WHERE THE MACOS AND WINDOWS ZIPS CAME FROM: built by GitHub-hosted runners (Ubuntu 22.04, macOS 15, Windows Server 2022) in run {ci['run']} of the workflow ports-build at commit {ci['commit']},
from the same pinned sources and patch series, with cargo --locked (the Rust plugins) or cmake (Surge XT Effects). The zips here are that run's artefacts, renamed and not altered; their sha256 as the run
produced them:
{nl.join('  ' + v + '  ' + k for k, v in sorted(ci['sums'].items()))}
"""
    return f"""FEATHERS BUILDS, {date}: {len(ports)} CLAP plugins for {names}
https://github.com/owlet-labs/feathers-ports

MODIFIED builds of other people's plugins. They are not the authors' builds, not affiliated with and not endorsed by the original authors, who are credited in each
folder's notice. "-feathers" in a name means: the plugin with a small change, so that a host which offers the Feathers opt-in (level 1, parameter modulation display)
can show how far its modulation reaches on the controls and take an assignment there. In any other host the plugins behave as the originals.

LICENCE PER PLUGIN (also in each folder's NOTICE or MODIFIED-NOTICE, with the licence texts and those of everything linked in):
  file                                     licence              upstream plugin        level 1 on
{nl.join(rows)}
{licence_line}The patches are under the licence of the file they change. No warranty.

WHAT WAS RUN: every build, on every system, was built and load-checked on a continuous-integration runner (each is opened by a CLAP host, its descriptor and parameters read, and its
dependencies checked; on Linux also its glibc floor, 2.35). The Linux builds of the earlier release were also run in Feathers on one machine; none of these has been run in a DAW by us.
{prov}
TO INSTALL BY HAND: copy the plugin into your user CLAP folder and rescan in your host.
  Linux    the .clap file into ~/.clap
  macOS    the .clap bundle (a folder) into ~/Library/Audio/Plug-Ins/CLAP. The builds are signed ad hoc, not notarised. A browser download is quarantined by macOS: run
           xattr -dr com.apple.quarantine on the .clap, or allow it in System Settings, Privacy & Security. A download by curl is not quarantined.
  Windows  the .clap file into %LOCALAPPDATA%\\Programs\\Common\\CLAP. The builds are not code-signed. A browser download carries the Mark of the Web, so SmartScreen or Smart App
           Control may warn or block it; Unblock-File on the file removes the mark. If Smart App Control stays on and blocks it, the plugin will not load.
Or run the installer: curl -fsSL https://labs.owletrecords.com/ports/install.sh | bash   (macOS, Linux)   or   irm https://labs.owletrecords.com/ports/install.ps1 | iex   (Windows).
These builds KEEP the original plugin's CLAP id (and, for Surge XT Effects, its VST3 class id) and every parameter id, so presets, projects and automation made with the original open in them.
FOR THE SAME REASON A PORT AND ITS ORIGINAL CANNOT BE INSTALLED SIDE BY SIDE IN THE SAME FORMAT: a host sees two plugins with one id and lists one of them. For each plugin above that holds for its CLAP;
for Surge XT Effects it holds for its VST3 as well. Take one or the other out of the plugin folder (a different format of the original does no harm).

NEEDS, to be hosted in Feathers: a Feathers build with the entry-only export set and the scan and frame-teardown fixes, which is NOT the released v0.3.0. With v0.3.0 a plugin
built with a shared libstdc++ can crash the scan. All of these are audio effects, which is what Feathers' Plugin device hosts. Other hosts: untested here.

SOURCE: every folder's SOURCE-OFFER.txt names the one source asset, feathers-ports-source-{date}.tar.gz (the upstream archives at their pinned commits, our patches, recipes and
scripts, the build workflow, the vendored crates of every system above; MANIFEST.txt lists the sha256 of every member). Check the downloads with SHA256SUMS.txt.
"""
