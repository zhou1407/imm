#!/bin/sh
# Audit that this adaptation adds files only relative to the upstream/mainline ref.
# Does not fetch, merge, push, or modify the repository.
# Usage: check-upstream-sync.sh [upstream-or-mainline-ref]
# The default ref may also be supplied with R86S_SYNC_BASE.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT"
if [ "$#" -gt 1 ]; then
    echo "usage: $0 [upstream-or-mainline-ref]" >&2
    exit 2
fi
if ! command -v git >/dev/null 2>&1 || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "FAIL: a Git checkout is required to audit branch ownership" >&2
    exit 2
fi
base=${1:-${R86S_SYNC_BASE:-}}
if [ -z "$base" ]; then
    for candidate in origin/master imm-local/master refs/tags/imm-baseline-17ab03e3; do
        if git rev-parse --verify --quiet "$candidate^{commit}" >/dev/null; then
            base=$candidate
            break
        fi
    done
fi
if [ -z "$base" ] || ! base_sha=$(git rev-parse --verify --quiet "$base^{commit}"); then
    echo "FAIL: no usable upstream/mainline ref; pass one explicitly or set R86S_SYNC_BASE" >&2
    exit 2
fi

if ! merge_base=$(git merge-base "$base_sha" HEAD); then
    echo "FAIL: HEAD and $base have no common ancestor" >&2
    exit 2
fi
echo "upstream/mainline ref: $base ($base_sha)"
echo "HEAD: $(git rev-parse HEAD)"
echo "merge base: $merge_base"
changes_file=$(mktemp)
trap 'rm -f "$changes_file"' 0 HUP INT TERM
git -c core.quotepath=false diff --name-status "$merge_base" HEAD > "$changes_file"
if [ ! -s "$changes_file" ]; then
    echo "FAIL: branch adds no files relative to $base; expected the r86s adaptation" >&2
    exit 1
fi
if ! awk -F '\t' '$1 != "A" {print "FAIL: non-additive change relative to upstream/mainline: " $0 > "/dev/stderr"; bad=1} END {exit bad ? 1 : 0}' "$changes_file"; then
    exit 1
fi
count=$(wc -l < "$changes_file")
echo "ok: branch differs from upstream/mainline only by added files ($count paths)"
sed 's/^/  /' "$changes_file"
echo "RESULT: upstream-sync isolation PASS"
