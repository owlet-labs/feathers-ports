#!/usr/bin/env bash
# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
#
# A PORT ASSEMBLED WITHOUT ITS LICENCE FILES, OR WITHOUT THE SOURCE IT OFFERS, FAILS HERE.
#   tests/test-dist.sh            checks every published port's dist/<port>/ (a "<Name>-feathers.clap"), the source bundle they name, and that the checker itself refuses a broken port
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
say() { echo "$*"; }
bad() { echo "FAIL: $*" >&2; fail=1; }
checker() { python3 -I "$here/scripts/compliance.py" check "$@"; }
# the nih-plug set's plugins draw with vizia (Noto Sans, checked by --vizia), the pack's with DejaVu
flags_for() {
	if ! grep -q '^source_dir=' "$here/ports/$1/recipe" 2>/dev/null; then echo "--vizia"; return; fi
	case "$1" in gated) echo "--gated --dejavu" ;; *) echo "--dejavu" ;; esac
}
# ONLY RECIPES MARKED published=yes ARE PUBLISHED; the others (Crossover) stay local and are not checked here.
published() { grep -q '^published=yes$' "$here/ports/$1/recipe" 2>/dev/null; }

# A CMAKE PORT (Six Sines, AGPL-3.0-or-later) is checked by its own rules: its licence texts and notice, a source offer naming a bundle that exists, and that bundle holding every pinned archive of its SOURCE, its recipe and patches.
is_cmake() { grep -q '^kind=cmake$' "$here/ports/$1/recipe" 2>/dev/null; }
cmake_port_ok() { # dir port: prints one line per problem, returns 1 if any
	local d="$1" port="$2" f bundle listing cname rc=0
	for f in LICENSE-AGPL-3.0.txt LICENSE-GPL-3.0.txt NOTICE.txt SOURCE-OFFER.txt BUILD-RECIPE.txt SOURCE licenses/optin-guest-LICENSE-MIT.txt licenses/six-sines-LICENSE-MIT.txt \
		licenses/JUCE-LICENSE.md licenses/Manrope-OFL.txt licenses/AnonymousPro-OFL.txt licenses/JUCE-bundled-zlib-LICENSE.txt licenses/JUCE-bundled-libpng-LICENSE.txt; do
		[ -s "$d/$f" ] || { echo "missing or empty: $f"; rc=1; }
	done
	[ -n "$(ls "$d"/patches/*.patch 2>/dev/null)" ] || { echo "no patches/"; rc=1; }
	grep -q 'LICENCE OF THIS BINARY: AGPL-3.0-or-later' "$d/NOTICE.txt" 2>/dev/null || { echo "NOTICE.txt does not state the AGPL-3.0-or-later licence"; rc=1; }
	grep -qE 'WHAT WAS CHANGED, [0-9]{4}-[0-9]{2}-[0-9]{2}' "$d/NOTICE.txt" 2>/dev/null || { echo "NOTICE.txt has no dated change statement"; rc=1; }
	grep -q 'GNU AFFERO GENERAL PUBLIC LICENSE' "$d/LICENSE-AGPL-3.0.txt" 2>/dev/null || { echo "LICENSE-AGPL-3.0.txt is not the AGPL"; rc=1; }
	bundle="$(grep -o 'feathers-ports-source-[0-9-]*\.tar\.gz' "$d/SOURCE-OFFER.txt" 2>/dev/null | head -1)"
	if [ -n "$bundle" ] && [ -f "$here/dist/$bundle" ]; then
		listing="$(tar -tzf "$here/dist/$bundle")"
		for f in MANIFEST.txt scripts/build-port-cmake.sh scripts/extract-tar.py "ports/$port/recipe" "ports/$port/SOURCE"; do
			grep -q -- "/$f\$" <<<"$listing" || { echo "$bundle lacks $f"; rc=1; }
		done
		for f in "$here/ports/$port/patches/"*.patch; do grep -q -- "/ports/$port/patches/$(basename "$f")\$" <<<"$listing" || { echo "$bundle lacks patch $(basename "$f")"; rc=1; }; done
		while read -r _ _ _ _ cname; do
			[ -n "$cname" ] || continue
			grep -q -- "/upstream/$cname\$" <<<"$listing" || { echo "$bundle lacks upstream archive $cname"; rc=1; }
		done < <(grep -v '^#' "$here/ports/$port/SOURCE")
	else
		echo "SOURCE-OFFER.txt names no bundle that exists in dist/ ($bundle)"; rc=1
	fi
	return $rc
}

n=0
for d in "$here"/dist/*/; do
	port="$(basename "$d")"
	published "$port" || continue
	ls "$d"*-feathers.clap >/dev/null 2>&1 || continue
	n=$((n + 1))
	# A PUBLISHED PORT MUST BE HOSTABLE BY THE FEATHERS VERSION THE README NAMES: Feathers' Plugin device lists a plugin as supported only when its descriptor has the feature audio-effect (an instrument is not).
	python3 -I "$here/scripts/check-hostable.py" "$d"*-feathers.clap >/dev/null || bad "$port is not hostable in Feathers' Plugin device (no audio-effect feature)"
	if is_cmake "$port"; then
		out="$(cmake_port_ok "$d" "$port")" || bad "$port is not compliant: $out"
		continue
	fi
	# shellcheck disable=SC2046
	checker "$d" $(flags_for "$port") || bad "$port is not compliant"
	# THE OFFER NAMES A BUNDLE THAT EXISTS, AND THE BUNDLE HOLDS WHAT THE PORT WAS BUILT FROM
	bundle="$(grep -o 'feathers-ports-source-[0-9-]*\.tar\.gz' "$d/SOURCE-OFFER.txt" | head -1)"
	if [ -f "$here/dist/$bundle" ]; then
		listing="$(tar -tzf "$here/dist/$bundle")"
		for need in MANIFEST.txt scripts/build-port.sh scripts/compliance.py "ports/$port/recipe" ports/licenses/optin-guest-LICENSE-MIT.txt; do
			grep -q -- "/$need\$" <<<"$listing" || bad "$bundle lacks $need (for $port)"
		done
		grep -q '/upstream/.*\.tar\.gz$' <<<"$listing" || bad "$bundle holds no upstream archive"
		grep -qE '/vendor/[^/]+/(crates|cargo-home/registry/cache)/' <<<"$listing" || bad "$bundle holds no vendored crates"
	else
		bad "$port: SOURCE-OFFER.txt names $bundle, which is not in dist/"
	fi
done
[ "$n" -gt 0 ] || bad "no built port in dist/ to check"

# THE CHECKER MUST REFUSE A PORT THAT IS MISSING THINGS (known-bads, on a copy)
first="$(ls -d "$here"/dist/*/ 2>/dev/null | while read -r d; do published "$(basename "$d")" && ! is_cmake "$(basename "$d")" && ls "$d"*-feathers.clap >/dev/null 2>&1 && { echo "$d"; break; }; done)"
if [ -n "$first" ]; then
	port="$(basename "$first")"
	tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
	refuse() { # what, command to damage the copy
		rm -rf "$tmp/p"; cp -a "$first" "$tmp/p"; ( cd "$tmp/p" && eval "$2" )
		# shellcheck disable=SC2046
		if checker "$tmp/p" $(flags_for "$port") >/dev/null 2>&1; then bad "the checker accepted a port with $1"; else say "ok  refused: $1"; fi
	}
	refuse "no licenses/ folder" 'rm -rf licenses'
	refuse "no GPL text" 'rm -f LICENSE'
	refuse "no notice" 'rm -f MODIFIED-NOTICE.txt'
	refuse "an undated notice" "sed -i 's/Modified: [0-9-]*/Modified:/' MODIFIED-NOTICE.txt"
	refuse "no source offer" 'rm -f SOURCE-OFFER.txt'
	refuse "an offer naming no bundle" "sed -i 's/feathers-ports-source-[0-9-]*.tar.gz/the source/' SOURCE-OFFER.txt"
	refuse "one crate's notice missing" 'rm -rf licenses/cargo/$(ls licenses/cargo | head -1)'
fi
# THE HOSTABILITY CHECK MUST REFUSE AN INSTRUMENT (the Six Sines build, kept unpublished, is one)
inst="$(ls "$here"/dist/six-sines/*-feathers.clap 2>/dev/null | head -1)"
if [ -n "$inst" ]; then
	if python3 -I "$here/scripts/check-hostable.py" "$inst" >/dev/null 2>&1; then bad "the hostability check accepted an instrument"; else say "ok  refused: an instrument ($(basename "$inst"))"; fi
fi
# THE SAME FOR THE CMAKE PORT
cm="$(ls -d "$here"/dist/*/ 2>/dev/null | while read -r d; do published "$(basename "$d")" && is_cmake "$(basename "$d")" && ls "$d"*-feathers.clap >/dev/null 2>&1 && { echo "$d"; break; }; done)"
if [ -n "$cm" ]; then
	cport="$(basename "$cm")"; ctmp="$(mktemp -d)"
	crefuse() {
		rm -rf "$ctmp/p"; cp -a "$cm" "$ctmp/p"; ( cd "$ctmp/p" && eval "$2" )
		if cmake_port_ok "$ctmp/p" "$cport" >/dev/null 2>&1; then bad "the checker accepted $cport with $1"; else say "ok  refused: $cport with $1"; fi
	}
	crefuse "no AGPL text" 'rm -f LICENSE-AGPL-3.0.txt'
	crefuse "a notice that names the GPL, not the AGPL" "sed -i 's/AGPL-3.0-or-later/GPL-3.0-or-later/' NOTICE.txt"
	crefuse "no source offer" 'rm -f SOURCE-OFFER.txt'
	crefuse "an offer naming a bundle that does not exist" "sed -i 's/feathers-ports-source-[0-9-]*.tar.gz/feathers-ports-source-1999-01-01.tar.gz/' SOURCE-OFFER.txt"
	crefuse "no JUCE licence" 'rm -f licenses/JUCE-LICENSE.md'
	crefuse "no patches" 'rm -rf patches'
	rm -rf "$ctmp"
fi
exit $fail
