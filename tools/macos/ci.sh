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
  harfbuzz cppunit"
# keg-only formulas whose .pc files pkg-config must see (icu4c/zlib come in via libxml2/curl)
KEG_PC="curl libarchive libxml2 glibmm@2.66 cairomm@1.14 pangomm@2.46 libsigc++@2 zlib-ng-compat"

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
	echo "$p$H/lib/pkgconfig"
}

step_deps () {
	# shellcheck disable=SC2086
	run_logged deps brew install --quiet $BREW_DEPS
}

step_configure () {
	local H
	H=$(brew --prefix)
	export PKG_CONFIG_PATH
	PKG_CONFIG_PATH=$(pkg_config_path)
	# --boost-include must be the keg dir (see memory/instruction.md: Lua 5.4 header shadowing)
	run_logged configure python3 ./waf configure --arm64 --with-backends=coreaudio,dummy --no-lrdf --optimize --test \
		--boost-include="$H/opt/boost/include" \
		--also-include="$H/include,$H/opt/gettext/include,$H/opt/jpeg-turbo/include,$H/opt/libarchive/include" \
		--also-libdir="$H/lib"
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
