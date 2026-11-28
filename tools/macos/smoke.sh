#!/bin/bash
# Run tools/macos/smoke.lua headless against the build tree (default) or an app bundle:
#   tools/macos/smoke.sh                       # build tree
#   tools/macos/smoke.sh /Applications/Ardour9.app
set -uo pipefail
TOP=$(cd "$(dirname "$0")/../.." && pwd)
SMOKE_DIR=$(mktemp -d "${TMPDIR:-/tmp}/ardour-smoke.XXXXXX") || exit 1
export SMOKE_DIR
echo "smoke session dir: $SMOKE_DIR"
if [ $# -gt 0 ]; then
	ARDOUR_BUNDLED=true "$1/Contents/MacOS/ardour9-lua" "$TOP/tools/macos/smoke.lua"
else
	export TOP
	set +u # the env script reads unset vars
	# shellcheck disable=SC1091
	. "$TOP/build/gtk2_ardour/ardev_common_waf.sh"
	"$TOP/build/luasession/luasession" "$TOP/tools/macos/smoke.lua"
fi
rc=$?
[ $rc -eq 0 ] && rm -rf "$SMOKE_DIR"   # keep the session for inspection on failure
exit $rc
