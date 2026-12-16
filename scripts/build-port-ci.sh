#!/usr/bin/env bash
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
#
# BUILD ONE PORT FOR LINUX, macOS OR WINDOWS, ON A GITHUB RUNNER (scripts/build-port.sh is the offline build from the vendored crates; this one fetches the crates from crates.io, --locked).
# Linux: built on the oldest runner (ubuntu-22.04), then FEATHERS_PORTS_GLIBC_FLOOR (2.35) is checked on the result: a plugin built on a newer glibc does not load on an older system.
#   scripts/build-port-ci.sh <port> linux|macos|windows
# The same pinned archives (each checked against its sha256 in ports/<set>/SOURCE) and the same patch series as the Linux build, then cargo with
# --locked from crates.io: THESE BUILDS ARE NOT THE OFFLINE REBUILD THE LINUX RELEASE CAN CLAIM, and the SOURCE-OFFER beside them says what was fetched.
# macOS: arm64 and x86-64 built separately and joined by lipo into ONE universal bundle (a proper <name>.clap directory), signed ad hoc and nothing more.
# Windows: a DLL named .clap, the C runtime linked statically. Nothing is signed or notarised on either; the README says what a user then meets.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
port="${1:?usage: build-port-ci.sh <port> linux|macos|windows}"; os="${2:?linux, macos or windows}"
recipe="$here/ports/$port/recipe"
[ -f "$recipe" ] || { echo "no recipe: $recipe" >&2; exit 2; }
# shellcheck disable=SC1090
. "$recipe"
grep -q '^published=yes$' "$recipe" || { echo "$port is not published" >&2; exit 2; }
[ "${kind:-cargo}" = cargo ] || { echo "$port is not a cargo port" >&2; exit 2; }
source_dir="${source_dir:-nih-plug}"; toolchain="${toolchain:-nightly-2026-11-01}"
PY="${PYTHON:-python3}"
case "$os" in
	linux) targets="x86_64-unknown-linux-gnu" ;;
	macos) targets="aarch64-apple-darwin x86_64-apple-darwin"; export MACOSX_DEPLOYMENT_TARGET=11.0 ;;
	windows) targets="x86_64-pc-windows-msvc" ;;
	*) echo "unknown os: $os" >&2; exit 2 ;;
esac

mkdir -p "$here/src-cache" "$here/work" "$here/dist-ci"
tree="$here/work/tree-ci-$port"
rm -rf "$tree"
src=""; sources_note=""
while read -r url sha rev sub cname; do
	archive="$here/src-cache/${cname:-nih-plug-$rev.tar.gz}"
	if [ ! -f "$archive" ]; then curl -fsSL -o "$archive.part" "$url" && mv "$archive.part" "$archive"; fi
	got="$(sha256sum "$archive" | cut -d' ' -f1)"
	[ "$got" = "$sha" ] || { echo "source sha256 mismatch: $got, pinned $sha" >&2; rm -f "$archive"; exit 1; }
	if [ -z "$src" ]; then
		"$PY" -I "$here/scripts/extract-tar.py" "$archive" "$tree"
		src="$(echo "$tree"/*/)"; src="${src%/}"
		[ -d "$src" ] || { echo "unexpected archive layout" >&2; exit 1; }
		first_url="$url"; first_sha="$sha"; first_rev="$rev"
	else
		"$PY" -I "$here/scripts/extract-tar.py" "$archive" "$tree-$sub"
		mv "$tree-$sub"/*/ "$src/$sub" && rmdir "$tree-$sub"
		sources_note="$sources_note
  $url (sha256 $sha) unpacked at $sub/"
	fi
done < <(grep -v '^#' "$here/ports/$source_dir/SOURCE")
url="$first_url"; sha="$first_sha"; rev="$first_rev"

# The tree is its own repository: git apply inside another repository silently skips paths it considers outside the current directory.
( cd "$src" && git init -q . )
applied=()
for p in "$here"/ports/"$source_dir"/series/*.patch "$here"/ports/"$port"/patches/*.patch; do
	[ -f "$p" ] || continue
	( cd "$src" && git apply --check "$p" && git apply "$p" ) || { echo "patch does not apply: $p" >&2; exit 1; }
	applied+=("$p")
done
n="$(cd "$src" && git status --porcelain | wc -l)"
[ "$n" -gt 0 ] || { echo "the patches changed nothing" >&2; exit 1; }
echo "patched: $n paths changed"

tcargs=(); for t in $targets; do tcargs+=(--target "$t"); done
rustup toolchain install "$toolchain" --profile minimal "${tcargs[@]}"
cargo_home="${CARGO_HOME:-$HOME/.cargo}"
tdir="$here/work/target-ci-${target_group:-$port}"
remap="--remap-path-prefix=$here=/build --remap-path-prefix=$cargo_home=/cargo"
[ "$os" = windows ] && remap="$remap -C target-feature=+crt-static"
base="${lib#lib}"; base="${base%.so}"
for t in $targets; do
	( cd "$src" && CARGO_TARGET_DIR="$tdir" CARGO_TERM_COLOR=never RUSTFLAGS="$remap" \
		cargo +"$toolchain" build --release --locked --target "$t" -j "${FEATHERS_PORTS_JOBS:-3}" -p "$package" 2>&1 ) | tail -n 40
done

out="$here/dist-ci/$os/$port"
rm -rf "$out"; mkdir -p "$out"
if [ "$os" = macos ]; then
	bundle="$out/$build_name.clap"; mkdir -p "$bundle/Contents/MacOS"
	lipo -create -output "$bundle/Contents/MacOS/$build_name" "$tdir/aarch64-apple-darwin/release/lib$base.dylib" "$tdir/x86_64-apple-darwin/release/lib$base.dylib"
	# cargo leaves the BUILD DIRECTORY as the dylib's install name: a path that exists nowhere else. Rewrite it before signing (the signature covers it).
	install_name_tool -id "@rpath/$build_name" "$bundle/Contents/MacOS/$build_name"
	cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$build_name</string>
<key>CFBundleIdentifier</key><string>com.owletrecords.feathers-ports.$port</string>
<key>CFBundleName</key><string>$build_name</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleSignature</key><string>????</string>
<key>CFBundleVersion</key><string>1.0.0</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>LSMinimumSystemVersion</key><string>11.0</string>
</dict></plist>
PLIST
	printf 'BNDL????' > "$bundle/Contents/PkgInfo"
	codesign --force --sign - --timestamp=none "$bundle"        # ad hoc: no identity, no notarisation. An arm64 bundle does not load without it.
	codesign --verify --strict "$bundle"
	artefact="$bundle"; cargo_target="aarch64-apple-darwin"
elif [ "$os" = linux ]; then
	cp "$tdir/x86_64-unknown-linux-gnu/release/lib$base.so" "$out/$build_name.clap"
	artefact="$out/$build_name.clap"; cargo_target="x86_64-unknown-linux-gnu"
else
	cp "$tdir/x86_64-pc-windows-msvc/release/$base.dll" "$out/$build_name.clap"
	artefact="$out/$build_name.clap"; cargo_target="x86_64-pc-windows-msvc"
fi

# THE LICENCE FILES, from the patched tree that was built, for the dependency set of the target the binary was made for (the macOS and Windows sets are not the Linux one).
date_now="${FEATHERS_PORTS_DATE:-$(date -u +%F)}"
series_date="$(cd "$here" && git log -1 --format=%cs -- ports/"$source_dir" ports/"$port" 2>/dev/null || true)"; series_date="${series_date:-$date_now}"
patch_names=(); for p in "${applied[@]}"; do patch_names+=("${p#$here/}"); done
rustc_v="$(rustc +"$toolchain" -V)"
if [ "$os" = windows ]; then
	cenv=(PATH="$(cygpath -wp "$PATH")" HOME="$(cygpath -w "$HOME")" CARGO_HOME="$(cygpath -w "$cargo_home")" CARGO_TARGET_DIR="$(cygpath -w "$tdir")" SYSTEMROOT="$SYSTEMROOT")
else
	cenv=(PATH="$PATH" HOME="$HOME" CARGO_HOME="$cargo_home" CARGO_TARGET_DIR="$tdir")
fi
"$PY" -I "$here/scripts/compliance.py" assemble --tree "$src" --package "$package" --out "$out" --ports-dir "$here/ports" --upstream "$upstream_name" \
	--build-name "$build_name" --clap-id "$upstream_clap_id" --rev "$rev" --url "$url" --sha "$sha" --date "$date_now" --series-date "$series_date" --rustc "$rustc_v" \
	--port "$port" --bundle "feathers-ports-source-$date_now.tar.gz" --sources-note "$sources_note" --target "$cargo_target" \
	--note "${notice_origin:-an nih-plug plugin by Robbert van der Helm (GPL-3.0-or-later; nih-plug itself ISC)}" \
	--cargo-env "${cenv[@]}" --patches "${patch_names[@]}"
flags=""; [ "$package" = gated ] && flags="$flags --gated"; [ -f "$src/licenses/DejaVu.txt" ] && flags="$flags --dejavu"; [ "$source_dir" = nih-plug ] && flags="$flags --vizia"
# shellcheck disable=SC2086
"$PY" -I "$here/scripts/compliance.py" check "$out" $flags

# CHECKS ON THE ARTEFACT, ON ITS OWN OS (the runner is the only machine that can load it): what it links, that it carries what it must, that it loads and says what it is.
if [ "$os" = macos ]; then
	lipo -info "$artefact/Contents/MacOS/$build_name"
	# otool prints one section per architecture (a header line each); the entries are the tab-indented lines, the first of them the library's own install name.
	bad="$(otool -L "$artefact/Contents/MacOS/$build_name" | grep -E '^[[:space:]]' | awk '{print $1}' | grep -v -E "^(/usr/lib/|/System/Library/|@rpath/$build_name\$)" || true)"
	[ -z "$bad" ] || { echo "links outside the system: $bad" >&2; exit 1; }
elif [ "$os" = linux ]; then
	"$here/scripts/check-glibc-floor.sh" "${FEATHERS_PORTS_GLIBC_FLOOR:-2.35}" "$artefact"
else
	"$PY" -I "$here/scripts/pe-imports.py" "$artefact"
fi
"$PY" -I "$here/scripts/check-hostable.py" "$artefact"
# What the zip step takes: tar keeps the executable bit of a bundle, which the artefact upload does not.
tar -C "$here/dist-ci/$os" -cf "$here/dist-ci/$os-$port.tar" "$port"
ls -la "$out"
