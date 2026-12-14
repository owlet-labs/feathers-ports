# To publish the ports (for the maintainer who runs it; nothing has been uploaded, pushed or created yet)

Everything below can be followed cold, from a checkout of this repository whose `dist/release-2026-12-10/` holds the three assets (the folder is not part of the repository: it is built, see "Rebuild").
Nothing in the repository is pushed anywhere until step 3, and that step needs a GitHub account allowed to create repositories under `owlet-labs`.

## What is published

13 plugins, each as `<Name>-feathers.clap` (the same string is the display name and the file name, with a hyphen where the plugin's name has a space), all keeping the original CLAP id and every parameter id:
the eleven of the tract-plugin-pack project (Gated, HD26, Lincoln, Miff, Nap, Satch, Six Pack, Tinylimit, Warp Zone, Wavetable Filter, Minitosis), Diopser and Spectral Compressor of nih-plug (all GPL-3.0-or-later). A recipe whose first line is `published=yes` is in the release tooling, the source bundle and `tests/test-dist.sh`;
Two recipes are not marked and stay out: Crossover (no editor) and **Six Sines** (AGPL-3.0-or-later; built and verified, kept, but an *instrument*: hosted only from Feathers 0.4.0 (in the Rack's chain) and not yet auditioned there, so it stays out of this release;
`tests/test-dist.sh` and `scripts/check-hostable.py` enforce that every published port declares the audio-effect feature). **One source asset covers all thirteen** (the pack's and nih-plug's pinned archives, our patches, recipes and scripts, vendored crates):
one offer text and one MANIFEST.

## The one constant

`ports/SOURCE-HOME` holds the public home of the source: `https://github.com/owlet-labs/feathers-ports`. Every built port's `SOURCE-OFFER.txt` and the INDEX are written against it; if another name is chosen, edit that line
and rebuild (Rebuild, below). The repository name in the commands below is the same name.

## What the repository holds, and what it does not

Pushed (no binaries): `README.md` (what this is; which plugins and licences; "modified builds, not affiliated with or endorsed by the original authors"; what "-feathers" means; install by hand; what Feathers build is needed;
Linux x86-64 only), `LICENSE` (GPL-3.0-or-later), this file, `scripts/`, `tests/test-dist.sh`, `ports/` (recipes, patch series, `SOURCE` pins with sha256, `licenses/`, `SOURCE-HOME`).
Not pushed (ignored): `dist/`, `work/`, `src-cache/`, `vendor/`, `scratch/`, `set-aside-from-dot-clap/`. The repository's history is ONE commit (the earlier history was scanned for personal names, addresses, paths and
tokens before it was squashed).

## Release assets, 2026-12-10 (`dist/release-2026-12-10/`)

| asset | what | size |
|---|---|---|
| `feathers-ports-linux-x86_64-2026-12-10.zip` | the twelve ports' folders: the `-feathers.clap`, `LICENSE`, `MODIFIED-NOTICE.txt`, `SOURCE-OFFER.txt`, `licenses/` (every crate and font linked in), and a `README.txt` (= INDEX.txt) | 34.4 MB (36057218 bytes) |
| `feathers-ports-source-2026-12-10.tar.gz` | the complete corresponding source: the pack at its pin (`fa2f090`), the author's nih-plug fork at its pin (`6d31da0`) and nih-plug itself as the pinned archives, our patch series and recipes, our MIT crate (inside series 0002), the scripts and lock, the vendored source of every crate, `MANIFEST.txt` with the sha256 of every member | 230.3 MB (241531033 bytes) |
| `INDEX.txt` | the plugins, a licence per plugin, how to install by hand, which Feathers build is needed; also the release notes | 0.0 MB (3592 bytes) |
| `SHA256SUMS.txt` | sums of the three files above | 0.0 MB (291 bytes) |

`SHA256SUMS.txt` as built:
```
44faaf6cbda87b0654e72168bd28b3e8e763a1552ebd283a17e6d77d317b6a7e  feathers-ports-linux-x86_64-2026-12-10.zip
c8e1f8d9544117d38b9ad32e1532a1b4f5ad2d15305f2a7bd6c96336ad3b9198  feathers-ports-source-2026-12-10.tar.gz
8c51226472819a03b433c1e57cde9c20b2867f0df12315d978c5a8c867d9e7a0  INDEX.txt
```
The release limit is 2 GiB per asset; nothing is near it. `INDEX.txt` is also the zip's `README.txt` and the release notes: a table of file, licence, upstream plugin and what level 1 covers, per plugin.

## Checklist (run from the repository root)

0. Prerequisites: `gh auth status` shows an account that may create repositories under `owlet-labs`; `sha256sum` is available.
1. **Check the files**: `cd dist/release-2026-12-10 && sha256sum -c SHA256SUMS.txt` prints OK three times; `cd ../.. && git status --short` prints nothing and `git log --oneline | wc -l` prints 1.
2. **Dry look at the tree**: `git ls-files | wc -l`, and `git ls-files | grep -E '^(dist|work|vendor|scratch|src-cache)/'` prints nothing.
3. **Create the repository and push the tree** (public, empty):
   ```
   gh repo create owlet-labs/feathers-ports --public --description "Feathers builds of open-source CLAP plugins: modified, not the authors' builds, not endorsed by them"
   git remote add origin https://github.com/owlet-labs/feathers-ports.git
   git push -u origin main
   ```
4. **Create the release as a DRAFT** (not visible until step 6):
   ```
   gh release create 2026-12-10 --repo owlet-labs/feathers-ports --draft --title "Feathers builds, 2026-12-10" --notes-file dist/release-2026-12-10/INDEX.txt \
     dist/release-2026-12-10/feathers-ports-linux-x86_64-2026-12-10.zip dist/release-2026-12-10/feathers-ports-source-2026-12-10.tar.gz dist/release-2026-12-10/INDEX.txt dist/release-2026-12-10/SHA256SUMS.txt
   ```
   Then `gh release view 2026-12-10 --repo owlet-labs/feathers-ports --json assets --jq '.assets[]|.name+" "+(.size|tostring)'` must list the four assets with the sizes of the table (SHA256SUMS.txt, INDEX.txt as built).
5. **Verify as a stranger**: `mkdir /tmp/ports-check && gh release download 2026-12-10 --repo owlet-labs/feathers-ports --dir /tmp/ports-check`, then in it `sha256sum -c SHA256SUMS.txt` (OK three times, and the sums equal the ones printed above), unzip the zip,
   open one folder's `SOURCE-OFFER.txt` and check it names `feathers-ports-source-2026-12-10.tar.gz` and the home URL, open `HD26-feathers/MODIFIED-NOTICE.txt` and check it names the author, the modification and the GPL-3.0-or-later licence,
   unpack the source tarball and `sha256sum -c --quiet MANIFEST.txt` in it (it lists every other member). A full rebuild from the bundle is optional: copy `upstream/*` to `src-cache/` and run `scripts/build-port.sh lincoln`
   (needs the Rust toolchain the recipe names and gcc-14; no network).
6. **Publish**: `gh release edit 2026-12-10 --repo owlet-labs/feathers-ports --draft=false`. Open the release page once and check the four assets and the notes render.

## Rebuild (only if anything changed since the build above)

`export FEATHERS_PORTS_DATE=<date>`, then `scripts/build-port.sh <port>` for each cargo port (gated hd26 lincoln miff nap satch six-pack tinylimit warp-zone wavetable-filter minitosis diopser spectral-compressor; 1 to 3 minutes each after the first)
then `python3 scripts/make-source-bundle.py --date <date>` and `python3 scripts/make-release.py --date <date>`.
`tests/test-dist.sh` runs inside `make-release.py` and must print `ok` for every port (compliance and hostability) and every `ok  refused:` line.
The twelve `.clap` files of 2026-12-10 are byte-identical to the 2026-12-08 ones (checked by sha256 after the rebuild): only the notices and offers carry the new date.

## Rollback

Draft stage: `gh release delete 2026-12-10 --repo owlet-labs/feathers-ports --cleanup-tag --yes` (nothing was visible). After publishing: the same command removes the release (the binaries and the source together, which is what the licences need:
never delete the source first); people who downloaded keep what they have. For a corrected build make a new dated release; do not replace an asset in place. To undo the repository: `gh repo delete owlet-labs/feathers-ports --yes` (needs the `delete_repo` scope).

## macOS and Windows: built by `ports-build.yml` and load-checked on CI runners, not run in a DAW by us

The Linux zip is built on one machine. The macOS (universal) and Windows x86-64 zips are the artefacts of a `ports-build` run (`scripts/build-port-ci.sh`, `--locked` against the same lock), and `make-release.py --ci-dir DIR --ci-run URL --ci-commit SHA` adds them to a release, verified against that run's `SHA256SUMS-ci.txt` and recorded in `INDEX.txt`; `installers-test.yml` runs both installers against them on CI before anything is published. What follows is the original proposal, kept for its reasoning. It said: Linux x86-64, built and run only on this machine; the `env.sh`-style assumptions (gcc-14 as compiler and linker) are Linux. A macOS or Windows build needs a workflow in the ports repository on GitHub runners, which is **proposed here and does not exist**:
- a job per OS (`macos-14` for arm64 plus x86-64 by `--target`, `windows-latest`) that checks out the repository, installs the toolchain the pack pins (`rust-toolchain.toml`: channel `stable`), downloads the pinned archives into `src-cache/` (the script already checks their sha256), and runs the same `scripts/build-port.sh`, with the CLAP bundle layout the pack's own `xtask bundle` makes on those systems (a `.clap` bundle directory on macOS, a DLL named `.clap` on Windows);
- `compliance.py` already asks `cargo metadata --filter-platform` for one triple, so it needs the target passed for each; the notices differ per OS (the macOS and Windows dependency sets are not the Linux one);
- a source bundle that is the same for every OS, and one release holding every OS's zip.
No signing is proposed, so expect: **macOS** Gatekeeper puts a quarantine attribute on a browser-downloaded bundle and refuses an unsigned or un-notarised one at first load ("cannot be opened because the developer cannot be verified" or "is damaged"); the workaround is `xattr -dr com.apple.quarantine <plugin>.clap` or the System Settings "Open Anyway", and an arm64 bundle must carry at least an ad-hoc signature (`codesign --force --sign - <plugin>.clap`) to load at all.
**Windows** SmartScreen warns about a downloaded executable or installer; a `.clap` DLL that a host loads is not an app launch, but a zip downloaded in a browser carries the Mark of the Web into its files (Properties shows "This file came from another computer", Unblock), and Smart App Control, where it is on, may refuse an unsigned DLL. These are the expectations from the platforms' documented behaviour, not something tried here.
