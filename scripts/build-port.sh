#!/usr/bin/env bash
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
#
# BUILD ONE PORT: the pinned upstream source, the patch series, one plugin, in a clean environment.
#   scripts/build-port.sh <port> [--baseline]      e.g. scripts/build-port.sh diopser
# --baseline applies no patch and builds the upstream plugin as it is (for comparing sizes and behaviour).
# The environment is empty (env -i): a scratch HOME and CARGO_HOME under work/, no tokens, no user config. Dependencies come from crates.io and the git
# revisions pinned in the upstream Cargo.lock, built with --locked.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
port="${1:?usage: build-port.sh <port> [--baseline]}"
baseline=0; sfx=""; sfxp=""
[ "${2:-}" = "--baseline" ] && { baseline=1; sfx="-baseline"; sfxp="baseline-"; }
recipe="$here/ports/$port/recipe"
[ -f "$recipe" ] || { echo "no recipe: $recipe" >&2; exit 2; }
# shellcheck disable=SC1090
. "$recipe"
# A recipe may name another source set (source_dir=<ports/dir>, with its SOURCE and series/), a toolchain (toolchain=stable) and a shared target directory (target_group).
source_dir="${source_dir:-nih-plug}"; toolchain="${toolchain:-nightly-2026-11-01}"
TOOLCHAIN_BIN="${FEATHERS_PORTS_TOOLCHAIN_BIN:-$HOME/.local/rustup/toolchains/$toolchain-x86_64-unknown-linux-gnu/bin}"
[ -x "$TOOLCHAIN_BIN/cargo" ] || { echo "no cargo in $TOOLCHAIN_BIN (set FEATHERS_PORTS_TOOLCHAIN_BIN)" >&2; exit 2; }

# SOURCE: one line per archive, "url sha256 commit [subdir cachename]"; the first is the tree, the others are unpacked into it at subdir.
mkdir -p "$here/src-cache" "$here/work/home" "$here/work/cargo" "$here/work/target" "$here/dist"
tree="$here/work/tree-$port${sfx}"
rm -rf "$tree"
src=""; sources_note=""
while read -r url sha rev sub cname; do
	archive="$here/src-cache/${cname:-nih-plug-$rev.tar.gz}"
	if [ ! -f "$archive" ]; then curl -fsSL -o "$archive.part" "$url" && mv "$archive.part" "$archive"; fi
	got="$(sha256sum "$archive" | cut -d' ' -f1)"
	[ "$got" = "$sha" ] || { echo "source sha256 mismatch: $got, pinned $sha" >&2; rm -f "$archive"; exit 1; }
	if [ -z "$src" ]; then
		python3 -I "$here/scripts/extract-tar.py" "$archive" "$tree"
		src="$(echo "$tree"/*/)"; src="${src%/}"
		[ -d "$src" ] || { echo "unexpected archive layout" >&2; exit 1; }
		first_url="$url"; first_sha="$sha"; first_rev="$rev"
	else
		python3 -I "$here/scripts/extract-tar.py" "$archive" "$tree-$sub"
		mv "$tree-$sub"/*/ "$src/$sub" && rmdir "$tree-$sub"
		sources_note="$sources_note
  $url (sha256 $sha) unpacked at $sub/"
	fi
done < <(grep -v '^#' "$here/ports/$source_dir/SOURCE")
url="$first_url"; sha="$first_sha"; rev="$first_rev"

# The tree is its own repository: git apply inside another repository silently SKIPS paths it considers outside the current directory.
( cd "$src" && git init -q . )
applied=()
if [ "$baseline" -eq 0 ]; then
	for p in "$here"/ports/"$source_dir"/series/*.patch "$here"/ports/"$port"/patches/*.patch; do
		[ -f "$p" ] || continue
		( cd "$src" && git apply --check "$p" && git apply "$p" ) || { echo "patch does not apply: $p" >&2; exit 1; }
		applied+=("$p")
	done
	n="$(cd "$src" && git status --porcelain | wc -l)"
	[ "$n" -gt 0 ] || { echo "the patches changed nothing" >&2; exit 1; }
	echo "patched: $n paths changed"
fi

# EVERY BUILD USES THE VENDORED SOURCE OF ITS CRATES (cargo vendor --locked, made once per source set from the first tree built; the source bundle ships it as vendor/<set>/), so the shipped binary and a
# rebuild from the bundle see the same files at the same relative places, and the rebuild needs no network. Paths in the binary are remapped to fixed prefixes (/build, /crates).
vend="$here/vendor/$source_dir"
# A source set whose lock names one package twice from different git revisions (nih-plug: four baseview revisions of the same version) cannot be given to cargo vendor, which refuses it. Such a set
# (ports/<set>/VENDOR-MODE says "cargo-home") ships cargo's own offline cache instead: vendor/<set>/cargo-home, filled once by cargo fetch --locked for EVERY published target (Linux, macOS arm64 and x86-64, Windows: the macOS and Windows builds link crates a Linux-only fetch leaves out, and the bundle must hold them; scripts/check-source-complete.py proves it) and used as CARGO_HOME with --offline.
vmode="crates"; [ -f "$here/ports/$source_dir/VENDOR-MODE" ] && vmode="$(tr -d '[:space:]' < "$here/ports/$source_dir/VENDOR-MODE")"
chome="$here/work/cargo"
# (a --baseline build, for comparison only, is the unpatched upstream tree: it is not vendored and not offline)
if [ "$baseline" -eq 1 ]; then
	rm -f "$here/work/cargo/config.toml"; offline=""; remap=""
elif [ "$vmode" = cargo-home ]; then
	chome="$vend/cargo-home"
	if [ ! -f "$vend/cargo-home.done" ]; then
		rm -rf "$vend"; mkdir -p "$vend/cargo-home"
		( cd "$src" && env -i PATH="$TOOLCHAIN_BIN:/usr/bin:/bin" HOME="$here/work/home" CARGO_HOME="$chome" cargo fetch --locked --target x86_64-unknown-linux-gnu --target aarch64-apple-darwin --target x86_64-apple-darwin --target x86_64-pc-windows-msvc ) || { rm -rf "$vend"; echo "cargo fetch failed" >&2; exit 1; }
		touch "$vend/cargo-home.done"
	fi
	rm -f "$here/work/cargo/config.toml"
	# xcb 0.9's build script writes its bindings only when its XML files are newer than the .rs files it ships; a tar extraction gives every file one mtime, so it would write nothing and the build would fail. Touch the XML.
	find "$chome/registry/src" -path '*/xcb-0.9.0/xml/*.xml' -exec touch {} +
	offline="--offline"; remap="--remap-path-prefix=$chome=/cargo --remap-path-prefix=$here=/build"
else
if [ ! -f "$vend/cargo-config.toml" ]; then
	mkdir -p "$vend"
	( cd "$src" && env -i PATH="$TOOLCHAIN_BIN:/usr/bin:/bin" HOME="$here/work/home" CARGO_HOME="$here/work/cargo" cargo vendor --locked --versioned-dirs "$vend/crates" ) > "$vend/cargo-config.toml" || { rm -rf "$vend"; echo "cargo vendor failed" >&2; exit 1; }
fi
sed 's#^directory = .*#directory = "'"$vend"'/crates"#' "$vend/cargo-config.toml" > "$here/work/cargo/config.toml"
offline="--offline"; remap="--remap-path-prefix=$vend/crates=/crates --remap-path-prefix=$here=/build"
fi
( cd "$src" && env -i PATH="$TOOLCHAIN_BIN:/usr/bin:/bin" HOME="$here/work/home" CARGO_HOME="$chome" \
	CC="${FEATHERS_PORTS_CC:-gcc-14}" CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER="${FEATHERS_PORTS_CC:-gcc-14}" \
	CARGO_TARGET_DIR="$here/work/target-${sfxp}${target_group:-$port}" CARGO_TERM_COLOR=never \
	RUSTFLAGS="$remap" \
	cargo build --release --locked $offline -j "${FEATHERS_PORTS_JOBS:-4}" -p "$package" 2>&1 ) | tail -n 40

out="$here/dist/$port${sfx}"
rm -rf "$out"; mkdir -p "$out"
if [ "$baseline" -eq 1 ]; then name="$upstream_name"; else name="$build_name"; fi
cp "$here/work/target-${sfxp}${target_group:-$port}/release/$lib" "$out/$name.clap"
if [ "$baseline" -eq 0 ]; then
	# THE FILES A MODIFIED GPL BUILD NEEDS BESIDE IT (scripts/compliance.py): the GPL text, a dated notice of what changed, the source offer, and the licence of every crate and font linked in.
	date_now="${FEATHERS_PORTS_DATE:-$(date -u +%F)}"
	series_date="$(cd "$here" && git log -1 --format=%cs -- ports/"$source_dir" ports/"$port" 2>/dev/null || true)"; series_date="${series_date:-$date_now}"
	patch_names=(); for p in "${applied[@]}"; do patch_names+=("${p#$here/}"); done
	rustc_v="$(env -i PATH="$TOOLCHAIN_BIN:/usr/bin:/bin" HOME="$here/work/home" rustc -V)"
	python3 -I "$here/scripts/compliance.py" assemble --tree "$src" --package "$package" --out "$out" --ports-dir "$here/ports" --upstream "$upstream_name" \
		--build-name "$build_name" --clap-id "$upstream_clap_id" --rev "$rev" --url "$url" --sha "$sha" --date "$date_now" --series-date "$series_date" --rustc "$rustc_v" \
		--port "$port" --bundle "feathers-ports-source-$date_now.tar.gz" --sources-note "$sources_note" \
		--note "${notice_origin:-an nih-plug plugin by Robbert van der Helm (GPL-3.0-or-later; nih-plug itself ISC)}" \
		--cargo-env PATH="$TOOLCHAIN_BIN:/usr/bin:/bin" HOME="$here/work/home" CARGO_HOME="$chome" CARGO_TARGET_DIR="$here/work/target-meta" \
		--patches "${patch_names[@]}"
	flags=""; [ "$package" = gated ] && flags="$flags --gated"; [ -f "$src/licenses/DejaVu.txt" ] && flags="$flags --dejavu"; [ "$source_dir" = nih-plug ] && flags="$flags --vizia"
	# shellcheck disable=SC2086
	python3 -I "$here/scripts/compliance.py" check "$out" $flags
fi
ls -la "$out"
