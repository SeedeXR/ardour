#!/bin/bash
# macOS arm64 build/test/package pipeline. Same script locally and in
# .github/workflows/macos.yml, so a green local run == a green CI run.
#
#   tools/macos/ci.sh deps|configure|build|unit|smoke|package|all
#
# Logs: every step tees to $LOGDIR/<step>.log (default build-logs/, gitignored).
set -euo pipefail

TOP=$(cd "$(dirname "$0")/../.." && pwd)
cd "$TOP"
LOGDIR=${LOGDIR:-$TOP/build-logs}
mkdir -p "$LOGDIR"
JOBS=$(sysctl -n hw.ncpu)

BREW_DEPS="pkgconf boost glib glibmm@2.66 cairo cairomm@1.14 pango pangomm@2.46 libsigc++@2
  libsndfile libsamplerate fftw rubberband aubio vamp-plugin-sdk lilv serd sord sratom lv2
  liblo taglib libusb libxml2 libarchive curl gettext jpeg-turbo libpng fontconfig freetype
  harfbuzz cppunit libwebsockets jack raptor autoconf automake libtool"
# keg-only formulas whose .pc files pkg-config must see (icu4c/zlib come in via libxml2/curl)
KEG_PC="curl libarchive libxml2 glibmm@2.66 cairomm@1.14 pangomm@2.46 libsigc++@2 zlib-ng-compat"

# liblrdf (LADSPA metadata) is not in Homebrew: pinned release, built static into
# build-deps/ (gitignored) so there is no extra dylib to bundle
LRDF_VERSION=0.6.1
LRDF_SHA256=d579417c477ac3635844cd1b94f273ee2529a8c3b6b21f9b09d15f462b89b1ef
DEPS_PREFIX=$TOP/build-deps/prefix

log () { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
run_logged () { local name=$1; shift; log "== $name: $*"; "$@" 2>&1 | tee "$LOGDIR/$name.log"; }

pkg_config_path () {
	local H p f
	H=$(brew --prefix)
	p=""
	for f in $KEG_PC; do
		[ -d "$H/opt/$f/lib/pkgconfig" ] && p="$p$H/opt/$f/lib/pkgconfig:"
	done
	for f in "$H"/opt/icu4c*/lib/pkgconfig; do [ -d "$f" ] && p="$p$f:"; done
	echo "$p$DEPS_PREFIX/lib/pkgconfig:$H/lib/pkgconfig"
}

step_deps () {
	# shellcheck disable=SC2086
	run_logged deps brew install --quiet $BREW_DEPS
	build_lrdf
}

build_lrdf () {
	local src=$TOP/build-deps/src tarball
	# done = static lib present AND lrdf.pc patched (a run interrupted before the sed must redo it)
	if [ -f "$DEPS_PREFIX/lib/liblrdf.a" ] && grep -q '^Libs: .*-lraptor2' "$DEPS_PREFIX/lib/pkgconfig/lrdf.pc" 2>/dev/null; then
		log "liblrdf $LRDF_VERSION already in $DEPS_PREFIX"; return 0
	fi
	mkdir -p "$src"
	tarball=$src/lrdf-$LRDF_VERSION.tar.gz
	run_logged lrdf-fetch curl -fsSL -o "$tarball" "https://github.com/swh/LRDF/archive/refs/tags/v$LRDF_VERSION.tar.gz"
	if ! echo "$LRDF_SHA256  $tarball" | shasum -a 256 -c - >/dev/null; then
		log "ERROR: liblrdf tarball checksum mismatch ($tarball)"; return 1
	fi
	rm -rf "$src/LRDF-$LRDF_VERSION" && tar -C "$src" -xzf "$tarball"
	export PKG_CONFIG_PATH
	PKG_CONFIG_PATH=$(pkg_config_path)
	(cd "$src/LRDF-$LRDF_VERSION" \
		&& run_logged lrdf-autoreconf autoreconf -fi \
		&& run_logged lrdf-configure ./configure --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
		&& run_logged lrdf-build make -j"$JOBS" install)
	# static lib: raptor must be on the normal link line, not Libs.private
	sed -i '' -e '/^Libs.private:/d' -e "s|^Libs: .*|Libs: -L\${libdir} -llrdf $(pkg-config --libs raptor2)|" "$DEPS_PREFIX/lib/pkgconfig/lrdf.pc"
	log "liblrdf $LRDF_VERSION installed in $DEPS_PREFIX"
}

step_configure () {
	local H
	H=$(brew --prefix)
	export PKG_CONFIG_PATH
	PKG_CONFIG_PATH=$(pkg_config_path)
	# --boost-include must be the keg dir (see memory/instruction.md: Lua 5.4 header shadowing)
	run_logged configure python3 ./waf configure --arm64 --with-backends=coreaudio,dummy,jack --optimize --test \
		--boost-include="$H/opt/boost/include" \
		--also-include="$H/include,$H/opt/gettext/include,$H/opt/jpeg-turbo/include,$H/opt/libarchive/include" \
		--also-libdir="$H/lib"
	# optional features are mandatory=False in wscript: fail loudly instead of shipping without them
	local feature missing=0
	for feature in "Checking for 'lrdf'" "Checking for 'libwebsockets'" "Checking for 'jack'"; do
		if ! grep -aqE "$feature.*yes" "$LOGDIR/configure.log"; then # one grep: no SIGPIPE under pipefail
			log "ERROR: configure did not find: ${feature#Checking for }"; missing=1
		fi
	done
	return $missing
}

step_build () {
	run_logged build python3 ./waf build -j"$JOBS"
	run_logged i18n python3 ./waf i18n_mo
}

# upstream cppunit suites (built by --test): build/libs/<lib>/run-tests
step_unit () {
	local fail=0 lib bin
	export TOP
	set +u # the env script reads unset vars (ASAN_COREDUMP, ...)
	# shellcheck disable=SC1091
	. build/gtk2_ardour/ardev_common_waf.sh
	set -u
	# macOS TMPDIR lives under the /var -> /private/var symlink; pbd's canonical_path tests compare real paths
	TMPDIR=$(cd "${TMPDIR:-/tmp}" && pwd -P)
	export TMPDIR
	for lib in pbd temporal evoral midi++2 audiographer ardour; do
		bin=build/libs/$lib/run-tests
		if [ ! -x "$bin" ]; then log "SKIP $lib (no $bin)"; continue; fi
		if run_logged "unit-$lib" "$bin"; then log "PASS unit-$lib"; else log "FAIL unit-$lib"; fail=1; fi
	done
	return $fail
}

# headless functional smoke: engine start, session create, record, playback, export
step_smoke () {
	run_logged smoke "$TOP/tools/macos/smoke.sh"
}

step_package () {
	local release_version
	# osx_build copies build/gtk2_ardour/ardour-<version of HEAD>; the build names
	# it after the version at configure time, so a commit since then breaks cp
	# shellcheck disable=SC1091
	release_version=$(cd tools/osx_packaging && . ../define_versions.sh >/dev/null && echo "$release_version")
	if [ ! -x "build/gtk2_ardour/ardour-$release_version" ]; then
		log "ERROR: no build/gtk2_ardour/ardour-$release_version (HEAD moved since configure). Run: $0 configure && $0 build"
		return 1
	fi
	mkdir -p output
	(cd tools/osx_packaging && run_logged package ./osx_build --public --noharvid --stack "$(brew --prefix)")
	mv tools/osx_packaging/Ardour-*.dmg output/
	log "DMG: $(ls output/*.dmg)"
}

case "${1:-all}" in
	deps|configure|build|unit|smoke|package) "step_$1" ;;
	all) step_deps; step_configure; step_build; step_unit; step_smoke; step_package ;;
	*) echo "usage: $0 deps|configure|build|unit|smoke|package|all" >&2; exit 2 ;;
esac
