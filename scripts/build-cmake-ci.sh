#!/usr/bin/env bash
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
#
# BUILD ONE CMAKE PORT (kind=cmake in its recipe) FOR LINUX, macOS OR WINDOWS, ON A GITHUB RUNNER (or by hand on a machine that has the tools).
#   scripts/build-cmake-ci.sh <port> linux|macos|windows
# The pinned archives (each checked against its sha256 in ports/<port>/SOURCE, unpacked into one tree), the patch series, one cmake build of the recipe's targets with nothing fetched at
# configure time (no git, no network), then the artefacts and the files a modified copyleft build needs beside them, then the checks on the artefact on its own OS.
# Linux: g++ with libstdc++ and libgcc linked statically, and a glibc floor check (FEATHERS_PORTS_GLIBC_FLOOR, 2.35 = Ubuntu 22.04). macOS: arm64 and x86-64 in one universal bundle, signed
# ad hoc and nothing more, deployment target 11.0. Windows: x64, the C runtime linked statically. Nothing is signed or notarised on macOS or Windows.
# Output: dist-ci/<os>-<port>.tar holding <port>/ (the .clap, the .vst3 in "VST3 (draft)/", LICENSE-*, NOTICE, SOURCE-OFFER, BUILD-RECIPE, SOURCE, patches/, licenses/).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
port="${1:?usage: build-cmake-ci.sh <port> linux|macos|windows}"; os="${2:?linux, macos or windows}"
recipe="$here/ports/$port/recipe"
[ -f "$recipe" ] || { echo "no recipe: $recipe" >&2; exit 2; }
# shellcheck disable=SC1090
. "$recipe"
[ "${kind:-}" = cmake ] || { echo "$port is not a cmake port" >&2; exit 2; }
grep -q '^published=yes$' "$recipe" || { echo "$port is not published" >&2; exit 2; }
PY="${PYTHON:-python3}"
case "$os" in linux|macos|windows) ;; *) echo "unknown os: $os" >&2; exit 2 ;; esac

mkdir -p "$here/src-cache" "$here/work" "$here/dist-ci"
tree="$here/work/tree-ci-$port"
rm -rf "$tree"; mkdir -p "$tree"
sources_note=""
while read -r url sha rev sub cname; do
	archive="$here/src-cache/$cname"
	if [ ! -f "$archive" ]; then curl -fsSL -o "$archive.part" "$url" && mv "$archive.part" "$archive"; fi
	if command -v sha256sum >/dev/null; then got="$(sha256sum "$archive" | cut -d' ' -f1)"; else got="$(shasum -a 256 "$archive" | cut -d' ' -f1)"; fi
	[ "$got" = "$sha" ] || { echo "source sha256 mismatch for $url: $got, pinned $sha" >&2; rm -f "$archive"; exit 1; }
	part="$here/work/part-ci-$port"; rm -rf "$part"
	"$PY" -I "$here/scripts/extract-tar.py" "$archive" "$part"
	inner="$(echo "$part"/*/)"; inner="${inner%/}"
	[ -d "$inner" ] || { echo "unexpected archive layout: $archive" >&2; exit 1; }
	if [ "$sub" = "." ]; then
		cp -a "$inner"/. "$tree"/
	else
		rm -rf "${tree:?}/$sub"; mkdir -p "$(dirname "$tree/$sub")"; mv "$inner" "$tree/$sub"
	fi
	rm -rf "$part"
	sources_note="$sources_note
  $url (sha256 $sha) at $sub"
done < <(grep -v '^#' "$here/ports/$port/SOURCE")

# THE VERSION LINES the project's version script reads when it finds no git (its own release pipeline writes the same three lines)
{ echo "# written by scripts/build-cmake-ci.sh: the lines the project's release pipeline writes, so no git is needed"; for l in $version_info; do echo "$l"; done; } > "$tree/VERSION_GIT_INFO"

# The tree is its own repository: git apply inside another repository silently SKIPS paths it considers outside the current directory.
git config --global core.autocrlf false >/dev/null 2>&1 || true
( cd "$tree" && git init -q . )
applied=()
for p in "$here"/ports/"$port"/patches/*.patch; do
	[ -f "$p" ] || continue
	( cd "$tree" && git apply --check "$p" && git apply "$p" ) || { echo "patch does not apply: $p" >&2; exit 1; }
	applied+=("$p")
done
echo "patched: ${#applied[@]} patch(es)"
[ "${FEATHERS_PORTS_PREPARE_ONLY:-0}" = 1 ] && { echo "prepared: $tree"; exit 0; }

build="$here/work/bs-$port"
[ "${FEATHERS_PORTS_ASSEMBLE_ONLY:-0}" = 1 ] || rm -rf "$build"
common=(-DCMAKE_BUILD_TYPE=Release -DSURGE_BUILD_TESTRUNNER=OFF -DSURGE_COPY_AFTER_BUILD=OFF -DSURGE_COPY_TO_PRODUCTS=ON -DCMAKE_POLICY_VERSION_MINIMUM=3.5)
case "$os" in
	linux)
		cfg=(-G Ninja "${common[@]}" "-DCMAKE_C_FLAGS=-ffile-prefix-map=$here=/build" "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$here=/build"
			"-DCMAKE_SHARED_LINKER_FLAGS=-static-libstdc++ -static-libgcc" "-DCMAKE_MODULE_LINKER_FLAGS=-static-libstdc++ -static-libgcc") ;;
	macos)
		cfg=(-G Ninja "${common[@]}" "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0) ;;
	windows)
		# C5287 (operands of different enum types) is new in the compiler of the runner and LuaJIT, which the project builds with warnings as errors, trips on it: that one warning is switched off
		export CFLAGS="${CFLAGS:-} /wd5287" CXXFLAGS="${CXXFLAGS:-} /wd5287"
		cfg=(-G "Visual Studio 17 2022" -A x64 "${common[@]}" -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded) ;;
esac
if [ "${FEATHERS_PORTS_ASSEMBLE_ONLY:-0}" != 1 ]; then  # (ASSEMBLE_ONLY: package the build a previous run left in work/, without configuring or building again)
cmake -S "$tree" -B "$build" "${cfg[@]}" > "$here/work/configure-ci-$port.log" 2>&1 || { tail -n 40 "$here/work/configure-ci-$port.log" >&2; exit 1; }
targets=(); for t in $cmake_targets; do targets+=(--target "$t"); done
cmake --build "$build" --config Release "${targets[@]}" --parallel "${FEATHERS_PORTS_JOBS:-4}" 2>&1 | tail -n 25
[ "${PIPESTATUS[0]}" -eq 0 ] || { echo "the build failed" >&2; exit 1; }
fi

# THE ARTEFACTS, from the project's products directory
prod="$build/surge_xt_products"
[ -d "$prod" ] || prod="$(find "$build" -type d -name surge_xt_products | head -1)"
clap_in="$prod/$build_name.clap"; vst3_in="$prod/$build_name.vst3"; fname="${file_name:-$build_name}"
[ -e "$clap_in" ] || { echo "no $clap_in" >&2; ls -la "$prod" >&2 || true; exit 1; }
[ -e "$vst3_in" ] || { echo "no $vst3_in" >&2; ls -la "$prod" >&2 || true; exit 1; }
out="$here/dist-ci/$os/$port"
rm -rf "$out"; mkdir -p "$out/VST3 (draft)"
cp -R "$clap_in" "$out/$fname.clap"
cp -R "$vst3_in" "$out/VST3 (draft)/$fname.vst3"
clap_out="$out/$fname.clap"; vst3_out="$out/VST3 (draft)/$fname.vst3"
if [ "$os" = macos ]; then
	codesign --force --deep --sign - --timestamp=none "$clap_out"; codesign --force --deep --sign - --timestamp=none "$vst3_out"
	codesign --verify --strict "$clap_out"; codesign --verify --strict "$vst3_out"
fi

# THE FILES A MODIFIED COPYLEFT BUILD NEEDS BESIDE IT: the licence texts of the project and of everything bundled, the notice with the date and what changed, the offer of the source
date_now="${FEATHERS_PORTS_DATE:-$(date -u +%F)}"
lic="$out/licenses"; mkdir -p "$lic" "$out/patches"
cp "$here/LICENSE" "$out/LICENSE"
cp "$here/ports/licenses/optin-guest-LICENSE-MIT.txt" "$lic/optin-guest-LICENSE-MIT.txt"
cp "$tree/LICENSE" "$lic/surge-LICENSE-GPL-3.0.txt"
cp "$tree/libs/JUCE/LICENSE.md" "$lic/JUCE-LICENSE.md"
# every licence-named file at the top of each bundled library (the libraries are listed by directory name), and the VST3 SDK's
for d in "$tree"/libs/*/ "$tree"/libs/sst/*/ "$tree"/libs/clap-juce-extensions/clap-libs/*/ "$tree"/libs/LuaJitLib/LuaJIT/ "$tree"/libs/oddsound-mts/MTS-ESP/ "$tree"/libs/eurorack/eurorack/; do
	[ -d "$d" ] || continue
	name="$(basename "$d")"
	for f in "$d"*; do
		[ -f "$f" ] || continue
		case "$(basename "$f" | tr 'A-Z' 'a-z')" in license*|licence*|copying*|copyright*|unlicense*|notice*) cp "$f" "$lic/lib-$name-$(basename "$f")" ;; esac
	done
done
cp "$tree/libs/JUCE/modules/juce_audio_processors/format_types/VST3_SDK/LICENSE.txt" "$lic/VST3-SDK-LICENSE.txt"
# JUCE's own bundled libraries, Surge's eurorack code (stmlib), the fonts, SQLite
cp "$tree/libs/JUCE/modules/juce_core/zip/zlib/README" "$lic/JUCE-bundled-zlib-README.txt"
cp "$tree/libs/JUCE/modules/juce_graphics/image_formats/pnglib/LICENSE" "$lic/JUCE-bundled-libpng-LICENSE.txt"
cp "$tree/libs/JUCE/modules/juce_graphics/image_formats/jpglib/README" "$lic/JUCE-bundled-libjpeg-README.txt"
cp "$tree/libs/eurorack/eurorack/stmlib/LICENSE" "$lic/lib-eurorack-stmlib-LICENSE"
cp "$tree/libs/eurorack/eurorack/README.md" "$lic/lib-eurorack-README.md"
for f in "$tree"/resources/fonts/README*; do cp "$f" "$lic/font-$(basename "$f")"; done
head -n 14 "$tree/libs/sqlite-3.23.3/sqlite3.c" > "$lic/lib-sqlite-public-domain-notice.txt"
for f in "$tree"/libs/sst/sst-plugininfra/libs/*/LICENSE* "$tree"/libs/sst/sst-plugininfra/libs/*/*/LICENSE*; do [ -f "$f" ] && cp "$f" "$lic/lib-plugininfra-$(basename "$(dirname "$f")")-$(basename "$f")"; done
if [ -d "$tree/resources/fonts" ]; then
	find "$tree/resources/fonts" -type f \( -iname 'license*' -o -iname 'ofl*' -o -iname 'copying*' \) | while read -r f; do cp "$f" "$lic/font-$(basename "$(dirname "$f")")-$(basename "$f")"; done
fi
for p in "${applied[@]}"; do cp "$p" "$out/patches/"; done
( cd "$lic" && echo "The licence texts of everything built into this plugin (one file each; lib-<name>-... is a bundled library, font-... a font):" && echo && ls | sort ) > "$here/work/lic-index-$port.txt"; mv "$here/work/lic-index-$port.txt" "$lic/INDEX.txt"
cp "$here/ports/$port/SOURCE" "$out/SOURCE"
{
	echo "$build_name"
	echo
	echo "THIS IS A MODIFIED BUILD of $upstream_name, $notice_origin."
	echo "It is not the authors' build and not endorsed by them."
	echo
	echo "LICENCE OF THIS BINARY: $licence (the GNU General Public License, version 3 ONLY, not \"or later\"; text in LICENSE)."
	echo "JUCE offers its code under its own end-user licence or under the GPL-3.0; this build uses the GPL-3.0 option and does not rely on the other. The VST3 SDK it bundles is offered under"
	echo "a proprietary licence or under the GPL-3.0; this build uses the GPL-3.0 option (licenses/VST3-SDK-LICENSE.txt, licenses/JUCE-LICENSE.md)."
	echo "The patches of this series are under the licence of the file they change (GPL-3.0 for the Surge files; MIT for the vendored guest headers, licenses/optin-guest-LICENSE-MIT.txt)."
	echo
	echo "Modified: $date_now. WHAT WAS CHANGED: the build is named $build_name; the CLAP id $upstream_clap_id and the VST3 class ids are unchanged, so this build REPLACES the original in the same format"
	echo "(a project or preset made with the original opens with this one; the two cannot be installed side by side in the same format). The effect shows and assigns host modulation on its knobs"
	echo "through the Feathers opt-in extension when the host offers it, and is unchanged otherwise. The patch series is in patches/. The VST3 in \"VST3 (draft)\" uses a draft binding of that extension."
	echo
	echo "CORRESPONDING SOURCE: the pinned upstream archives listed in SOURCE (the project at its release tag and its submodules at the commits that tag pins), plus patches/. The"
	echo "scripts/build-cmake-ci.sh and ports/$port/ files of https://github.com/owlet-labs/feathers-ports rebuild this file from them; $sources_note"
	echo
	echo "NO WARRANTY. Not made by, endorsed by or affiliated with the authors of $upstream_name."
} > "$out/MODIFIED-NOTICE.txt"
bundle="feathers-ports-source-$date_now.tar.gz"
{
	echo "SOURCE OFFER for $build_name"
	echo
	echo "The complete corresponding source of this build (GNU GPL-3.0 section 6) is the file"
	echo
	echo "    $bundle"
	echo
	echo "among the release assets of the same dated release as this build, at https://github.com/owlet-labs/feathers-ports (for as long as this build is offered; the release also holds SHA256SUMS.txt)."
	echo "It holds, with sha256 sums in its MANIFEST.txt, the upstream source archives listed in SOURCE, the patch series and recipe in ports/$port/, and the build scripts (scripts/build-cmake-ci.sh, scripts/extract-tar.py)."
	echo "To rebuild: unpack it, put the archives of upstream/ into src-cache/ under the names SOURCE gives, and run scripts/build-cmake-ci.sh $port $os (cmake, a C++17 compiler; see BUILD-RECIPE.txt)."
} > "$out/SOURCE-OFFER.txt"
{
	echo "packaged: $date_now on $os"
	echo "tools used:"
	cmake --version | head -1
	case "$os" in
		linux) ninja --version | sed 's/^/ninja /'; "${CXX:-c++}" --version | head -1; ld --version | head -1 ;;
		macos) ninja --version | sed 's/^/ninja /'; "${CXX:-c++}" --version | head -1; sw_vers | tr '\n' ' '; echo ;;
		windows) cmake --version >/dev/null; echo "MSVC (Visual Studio 17 2022 generator, x64, static C runtime)" ;;
	esac
	echo "configure: cmake -S <tree> -B <build> ${cfg[*]}; build: cmake --build <build> --config Release --target $cmake_targets"
} > "$out/BUILD-RECIPE.txt"
for f in LICENSE MODIFIED-NOTICE.txt licenses/INDEX.txt SOURCE-OFFER.txt BUILD-RECIPE.txt SOURCE licenses/JUCE-bundled-zlib-README.txt licenses/JUCE-bundled-libpng-LICENSE.txt licenses/lib-eurorack-stmlib-LICENSE licenses/optin-guest-LICENSE-MIT.txt licenses/surge-LICENSE-GPL-3.0.txt licenses/JUCE-LICENSE.md licenses/VST3-SDK-LICENSE.txt; do
	[ -s "$out/$f" ] || { echo "compliance: $f is missing or empty" >&2; exit 1; }
done
grep -q 'LICENCE OF THIS BINARY: GPL-3.0-only' "$out/MODIFIED-NOTICE.txt" || { echo "MODIFIED-NOTICE.txt does not state the licence" >&2; exit 1; }
n_lic="$(ls "$lic" | wc -l)"; echo "licence files: $n_lic"

# CHECKS ON THE ARTEFACT, ON ITS OWN OS
case "$os" in
	linux)
		bin="$(find "$clap_out" -type f | head -1)"; vbin="$(find "$vst3_out" -type f -name '*.so' | head -1)"
		"$here/scripts/check-glibc-floor.sh" "${FEATHERS_PORTS_GLIBC_FLOOR:-2.35}" "$bin" "$vbin" ;;
	macos)
		for b in "$clap_out" "$vst3_out"; do
			exe="$b/Contents/MacOS/$(ls "$b/Contents/MacOS" | head -1)"
			lipo -info "$exe"
			bad="$(otool -L "$exe" | grep -E '^[[:space:]]' | awk '{print $1}' | grep -v -E "^(/usr/lib/|/System/Library/|@rpath/)" || true)"
			[ -z "$bad" ] || { echo "links outside the system: $bad" >&2; exit 1; }
		done ;;
	windows)
		"$PY" -I "$here/scripts/pe-imports.py" "$clap_out"
		"$PY" -I "$here/scripts/pe-imports.py" "$(find "$vst3_out" -type f -name '*.vst3' | head -1)" ;;
esac
"$PY" -I "$here/scripts/check-hostable.py" "$clap_out"
tar -C "$here/dist-ci/$os" -cf "$here/dist-ci/$os-$port.tar" "$port"
ls -la "$out"
