#!/usr/bin/env bash
# Prepare this checkout from the tracked target config and build the x86/64 image.
# This script does not edit the tracked config: normalization stays in .config.
# Usage: scripts/r86s-dw5934e/build-image.sh [--prepare-only]
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"
mode="${1:-build}"
if [[ $# -gt 1 ]]; then
    echo "usage: $0 [--prepare-only]" >&2
    exit 2
fi
case "$mode" in
    build|--prepare-only) ;;
    *) echo "usage: $0 [--prepare-only]" >&2; exit 2 ;;
esac

JOBS="${JOBS:-$(nproc)}"
CONFIG=configs/r86s-dw5934e-imm.config
FEEDS_TEMPLATE=configs/r86s-dw5934e-imm.feeds.conf
if [[ ! -f "$FEEDS_TEMPLATE" ]]; then
    echo "error: missing branch-owned feeds template: $FEEDS_TEMPLATE" >&2
    exit 1
fi
if grep -qE '^[[:space:]]*src-git[[:space:]]+qmodem([ ;]|$)' "$FEEDS_TEMPLATE"; then
    echo "error: $FEEDS_TEMPLATE still lists qmodem" >&2
    exit 1
fi
if [[ ! -f feeds.conf ]]; then
    cp -- "$FEEDS_TEMPLATE" feeds.conf
    echo "[r86s] created ignored feeds.conf from $FEEDS_TEMPLATE"
elif ! cmp -s -- "$FEEDS_TEMPLATE" feeds.conf; then
    echo "error: local feeds.conf differs from $FEEDS_TEMPLATE; move it aside so this script can regenerate it" >&2
    exit 1
else
    echo "[r86s] using branch-owned feeds.conf from $FEEDS_TEMPLATE"
fi
if [[ -e feeds/qmodem.index || -d feeds/qmodem || -e package/feeds/qmodem ]]; then
    echo "error: stale QModem feed state exists; remove feeds/ and rerun from a fresh checkout" >&2
    exit 1
fi

if [[ ! -d feeds/packages || ! -d feeds/luci || ! -f feeds/packages.index ]]; then
    echo "[r86s] updating and installing feeds from the local branch-owned feeds.conf"
    ./scripts/feeds update -a
    ./scripts/feeds install -a
fi
while read -r kind name _rest; do
    case "$kind" in
        src-git|src-link)
            if [[ ! -f "feeds/$name.index" ]]; then
                echo "error: feeds/$name.index is missing after feed setup" >&2
                exit 1
            fi
            ;;
    esac
done < "$FEEDS_TEMPLATE"
if grep -li qmodem feeds/*.index >/dev/null 2>&1; then
    echo "error: a feed index still mentions qmodem; refusing to build" >&2
    exit 1
fi

echo "[r86s] using $CONFIG ($(wc -l < "$CONFIG") lines)"
cp "$CONFIG" .config
make defconfig
scripts/r86s-dw5934e/check-config.sh .config
scripts/r86s-dw5934e/check-source.sh

if [[ "$mode" == "--prepare-only" ]]; then
    echo "[r86s] config prepared; no compilation requested (--prepare-only)"
    exit 0
fi

mkdir -p bin
log="${R86S_BUILD_LOG:-bin/r86s-dw5934e-build.log}"
echo "[r86s] starting full build with -j$JOBS; log: $log"
set -o pipefail
make -j"$JOBS" 2>&1 | tee "$log"
scripts/r86s-dw5934e/check-config.sh .config
echo "[r86s] build command finished. Image directory listing:"
ls -lh bin/targets/x86/64/
