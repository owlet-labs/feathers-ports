#!/usr/bin/env bash
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
#
# BUILD ONE CMAKE PORT: the pinned upstream sources, the patch series, one CMake target, in a clean environment.
#   scripts/build-port-cmake.sh <port> [--baseline]      e.g. scripts/build-port-cmake.sh six-sines
# FEATHERS_PORTS_ASSEMBLE_ONLY=1 re-prepares the tree and re-assembles dist/<port>/ (licences, notice, source offer) around the artefact the last full run left in work/build-<port>/,
# without configuring or building again (the date of the release is then FEATHERS_PORTS_DATE; the artefact's own build date is written into BUILD-RECIPE.txt).
# --baseline applies only patches/0001 (the CLAP-only build and the name: without it the project builds a standalone, a VST3 and an installer, and copies the plugin into
# ~/.clap) and so builds the upstream plugin otherwise as it is, for comparison.
#
# The environment is empty (env -i): a scratch HOME under work/, no tokens, no user config. COPY_AFTER_BUILD is OFF: the project's own default copies every build into the
# user's ~/.clap, which a build script must never do. The tools are /usr/bin/cmake (4.4.5 where this was built; FEATHERS_PORTS_CMAKE names another), ninja and g++-14; the
# versions actually used are written beside the result (BUILD-RECIPE.txt).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
port="${1:?usage: build-port-cmake.sh <port> [--baseline]}"
baseline=0; sfx=""
[ "${2:-}" = "--baseline" ] && { baseline=1; sfx="-baseline"; }
recipe="$here/ports/$port/recipe"
[ -f "$recipe" ] || { echo "no recipe: $recipe" >&2; exit 2; }
# shellcheck disable=SC1090
. "$recipe"
[ "${kind:-}" = cmake ] || { echo "$port is not a cmake port" >&2; exit 2; }
CMAKE="${FEATHERS_PORTS_CMAKE:-/usr/bin/cmake}"; NINJA="${FEATHERS_PORTS_NINJA:-$(command -v ninja)}"
export_cc="${FEATHERS_PORTS_CC:-gcc-14}"; export_cxx="${FEATHERS_PORTS_CXX:-g++-14}"
for t in "$CMAKE" "$NINJA" "$(command -v "$export_cc")" "$(command -v "$export_cxx")"; do [ -x "$t" ] || { echo "missing tool: $t" >&2; exit 2; }; done
mkdir -p "$here/src-cache" "$here/work/home" "$here/dist"
tree="$here/work/tree-$port${sfx}"
rm -rf "$tree"; mkdir -p "$tree"

# SOURCE: one line per archive, "url sha256 commit subdir cachename"; the first (subdir .) is the tree, the others are unpacked into it at their subdir (replacing the empty
# directory a git archive leaves for a submodule).
sources_note=""
while read -r url sha rev sub cname; do
	archive="$here/src-cache/$cname"
	if [ ! -f "$archive" ]; then curl -fsSL -o "$archive.part" "$url" && mv "$archive.part" "$archive"; fi
	got="$(sha256sum "$archive" | cut -d' ' -f1)"
	[ "$got" = "$sha" ] || { echo "source sha256 mismatch for $url: $got, pinned $sha" >&2; rm -f "$archive"; exit 1; }
	part="$here/work/part-$port${sfx}"; rm -rf "$part"
	python3 -I "$here/scripts/extract-tar.py" "$archive" "$part"
	inner="$(echo "$part"/*/)"; inner="${inner%/}"
	[ -d "$inner" ] || { echo "unexpected archive layout: $archive" >&2; exit 1; }
	if [ "$sub" = "." ]; then
		cp -a "$inner"/. "$tree"/
	else
		rm -rf "${tree:?}/$sub"; mkdir -p "$(dirname "$tree/$sub")"; mv "$inner" "$tree/$sub"
	fi
	rm -rf "$part"
	sources_note="$sources_note
  $url (sha256 $sha) at ${sub}"
done < <(grep -v '^#' "$here/ports/$port/SOURCE")

# BUILD_VERSION: what the project's version script reads when there is no git
printf '%s\n' $build_version > "$tree/BUILD_VERSION"

# The tree is its own repository: git apply inside another repository silently SKIPS paths it considers outside the current directory.
( cd "$tree" && git init -q . )
applied=()
for p in "$here"/ports/"$port"/patches/*.patch; do
	[ -f "$p" ] || continue
	if [ "$baseline" -eq 1 ] && [[ "${p##*/}" != 0001-* ]]; then continue; fi
	( cd "$tree" && git apply --check "$p" && git apply "$p" ) || { echo "patch does not apply: $p" >&2; exit 1; }
	applied+=("$p")
done
echo "patched: ${#applied[@]} patch(es)"
[ "${FEATHERS_PORTS_PREPARE_ONLY:-0}" = 1 ] && { echo "prepared: $tree"; exit 0; }

build="$here/work/build-$port${sfx}"
env_run() { env -i PATH="$(dirname "$CMAKE"):$(dirname "$NINJA"):/usr/bin:/bin" HOME="$here/work/home" CC="$export_cc" CXX="$export_cxx" CMAKE_BUILD_PARALLEL_LEVEL="${FEATHERS_PORTS_JOBS:-4}" "$@"; }
if [ "${FEATHERS_PORTS_ASSEMBLE_ONLY:-0}" = 1 ]; then
	[ -f "$build/$artefact" ] || { echo "assemble-only: no built artefact at $build/$artefact" >&2; exit 1; }
else
rm -rf "$build"
env_run "$CMAKE" -S "$tree" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCOPY_AFTER_BUILD=OFF -DCMAKE_MAKE_PROGRAM="$NINJA" \
	"-DCMAKE_C_FLAGS=-ffile-prefix-map=$here=/build" "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$here=/build" > "$here/work/configure-$port${sfx}.log" 2>&1 || { tail -n 30 "$here/work/configure-$port${sfx}.log" >&2; exit 1; }
env_run "$CMAKE" --build "$build" --target "$cmake_target" 2>&1 | tail -n 15
fi

out="$here/dist/$port${sfx}"
rm -rf "$out"; mkdir -p "$out"
if [ "$baseline" -eq 1 ]; then name="$upstream_name"; else name="$build_name"; fi
cp "$build/$artefact" "$out/$name.clap"
if [ "$baseline" -eq 0 ]; then
	# THE FILES A MODIFIED COPYLEFT BUILD NEEDS BESIDE IT. The binary is AGPL-3.0-or-later (JUCE 8 is AGPL-3.0; the project's own source is MIT, which the combined work may
	# be released under); a visible licence line and the texts of everything linked in:
	date_now="${FEATHERS_PORTS_DATE:-$(date -u +%F)}"
	lic="$out/licenses"; mkdir -p "$lic" "$out/patches"
	cp "$here/ports/licenses/AGPL-3.0.txt" "$out/LICENSE-AGPL-3.0.txt"
	cp "$here/LICENSE" "$out/LICENSE-GPL-3.0.txt"
	cp "$here/ports/licenses/optin-guest-LICENSE-MIT.txt" "$lic/optin-guest-LICENSE-MIT.txt"
	cp "$tree/LICENSE.md" "$lic/six-sines-LICENSE-MIT.txt"
	cp "$tree/doc/ack.md" "$lic/six-sines-ack.md"
	cp "$tree/resources/fonts/Manrope/OFL.txt" "$lic/Manrope-OFL.txt"
	cp "$tree/resources/fonts/Anonymous_Pro/OFL.txt" "$lic/AnonymousPro-OFL.txt"
	cp "$tree/libs/JUCE/modules/juce_core/zip/zlib/README" "$lic/JUCE-bundled-zlib-README.txt"
	cp "$tree/libs/JUCE/modules/juce_core/zip/zlib/LICENSE" "$lic/JUCE-bundled-zlib-LICENSE.txt"
	cp "$tree/libs/JUCE/modules/juce_graphics/image_formats/pnglib/LICENSE" "$lic/JUCE-bundled-libpng-LICENSE.txt"
	cp "$tree/libs/JUCE/modules/juce_graphics/image_formats/pnglib/libpng_readme.txt" "$lic/JUCE-bundled-libpng-README.txt"
	cp "$tree/libs/JUCE/modules/juce_graphics/image_formats/jpglib/README" "$lic/JUCE-bundled-libjpeg-README.txt"
	cp "$tree/libs/JUCE/LICENSE.md" "$lic/JUCE-LICENSE.md"
	for p in "${applied[@]}"; do cp "$p" "$out/patches/"; done
	cp "$here/ports/$port/SOURCE" "$out/SOURCE"
	{
		echo "$build_name: $upstream_name, modified"
		echo
		echo "LICENCE OF THIS BINARY: $licence (the GNU Affero General Public License, version 3 or any later version; text in LICENSE-AGPL-3.0.txt, and the GNU GPL 3 in LICENSE-GPL-3.0.txt)."
		echo "$notice_origin."
		echo "The upstream source file headers say: \"This source repo is released under the MIT license, but has GPL3 dependencies, as such the combined work will be released under GPL3.\""
		echo "This build links JUCE 8, which is offered under the AGPL-3.0, so the combined work is distributed under $licence. The patches of this series are under the licence of the file they change"
		echo "(MIT for the sst-jucegui and Six Sines files and for the vendored guest headers under licenses/optin-guest-LICENSE-MIT.txt)."
		echo
		echo "WHAT WAS CHANGED, ${date_now}: the build is CLAP only, named $build_name, and the clap ids ${upstream_clap_id} are unchanged; the plugin's knobs and sliders show and"
		echo "assign host modulation through the Feathers opt-in extension when the host offers it, and are unchanged otherwise. The patch series is in patches/."
		echo "The factory patches (presets) of the upstream project are embedded in the plugin by cmrc (its resource compiler) and are covered by the upstream source's MIT licence."
		echo
		echo "CORRESPONDING SOURCE: the pinned upstream archives listed in SOURCE (the main repository at v1.2.1 and its submodules at the commits it pins), plus patches/. The"
		echo "scripts/build-port-cmake.sh and ports/$port/ files of https://github.com/owlet-labs/feathers-ports rebuild this file from them; $sources_note"
		echo
		echo "NO WARRANTY. Not made by, endorsed by or affiliated with the authors of $upstream_name."
	} > "$out/NOTICE.txt"
	bundle="feathers-ports-source-$date_now.tar.gz"
	{
		echo "SOURCE OFFER for $build_name"
		echo
		echo "The complete corresponding source of this build (GNU AGPL-3.0 section 6; GPL-3.0 section 6) is the file"
		echo
		echo "    $bundle"
		echo
		echo "among the release assets of the same dated release as this build, at https://github.com/owlet-labs/feathers-ports (for as long as this build is offered; the release also holds SHA256SUMS.txt)."
		echo "It holds, with sha256 sums in its MANIFEST.txt:"
		echo "  - the 19 upstream source archives listed in SOURCE (the main repository at its tag and its submodules at the commits it pins), each at its pinned sha256;"
		echo "  - the patch series and recipe in the ports/six-sines/ directory of that bundle (the modifications named in NOTICE.txt), and the vendored MIT guest headers inside patch 0002;"
		echo "  - the build scripts (scripts/build-port-cmake.sh, scripts/extract-tar.py)."
		echo "To rebuild: unpack it, put the archives of upstream/ into src-cache/ under the names SOURCE gives, and run scripts/build-port-cmake.sh $port (cmake, ninja and g++-14; see BUILD-RECIPE.txt)."
	} > "$out/SOURCE-OFFER.txt"
	{
		echo "artefact built: $(date -u -r "$build/$artefact" +%F) (work/build-$port); packaged: $date_now"
		echo "tools used (recorded by scripts/build-port-cmake.sh on ${date_now}):"
		"$CMAKE" --version | head -1; "$NINJA" --version | sed 's/^/ninja /'; "$export_cxx" --version | head -1; "$export_cc" --version | head -1; ld --version | head -1
		echo "configure: cmake -S <tree> -B <build> -G Ninja -DCMAKE_BUILD_TYPE=Release -DCOPY_AFTER_BUILD=OFF; build: cmake --build <build> --target $cmake_target"
	} > "$out/BUILD-RECIPE.txt"
	for f in LICENSE-AGPL-3.0.txt LICENSE-GPL-3.0.txt NOTICE.txt SOURCE-OFFER.txt BUILD-RECIPE.txt SOURCE licenses/Manrope-OFL.txt licenses/AnonymousPro-OFL.txt licenses/JUCE-bundled-zlib-LICENSE.txt \
		licenses/JUCE-bundled-libpng-LICENSE.txt licenses/JUCE-bundled-libjpeg-README.txt licenses/six-sines-LICENSE-MIT.txt licenses/optin-guest-LICENSE-MIT.txt; do
		[ -s "$out/$f" ] || { echo "compliance: $f is missing or empty" >&2; exit 1; }
	done
fi
ls -la "$out"
