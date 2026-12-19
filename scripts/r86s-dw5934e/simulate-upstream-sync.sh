#!/bin/sh
# Local-only simulation: update master from a synthetic upstream commit and merge
# that mainline into the r86s adaptation branch (and test a direct merge too).
# Uses temporary repositories with --shared object access; never fetches or pushes
# to a real remote and never rewrites the checkout where this script is invoked.
# Usage: simulate-upstream-sync.sh [upstream-or-mainline-ref]
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT"
if [ "$#" -gt 1 ]; then
    echo "usage: $0 [upstream-or-mainline-ref]" >&2
    exit 2
fi
fail() { echo "FAIL: $*" >&2; exit 1; }
if ! command -v git >/dev/null 2>&1 || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    fail "a Git checkout is required for the sync simulation"
fi
if ! git diff --quiet -- || ! git diff --cached --quiet --; then
    fail "commit or stash tracked changes before running the simulation (the test clones HEAD)"
fi
head=$(git rev-parse HEAD)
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
    fail "no usable upstream/mainline ref; pass one explicitly or set R86S_SYNC_BASE"
fi
if ! initial_merge_base=$(git merge-base "$base_sha" "$head"); then
    fail "HEAD and $base have no common ancestor"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/r86s-sync-sim.XXXXXX") || fail "cannot create a temporary directory"
cleanup() { [ -n "${tmp:-}" ] && [ -d "$tmp" ] && rm -rf -- "$tmp"; }
trap cleanup 0 HUP INT TERM

# The temporary bare origin reads existing objects through alternates (--shared).
git clone -q --bare --shared "$ROOT" "$tmp/origin.git"
git -C "$tmp/origin.git" remote remove origin 2>/dev/null || true
git -C "$tmp/origin.git" symbolic-ref HEAD refs/heads/master
git -C "$tmp/origin.git" update-ref refs/heads/master "$base_sha"
git -C "$tmp/origin.git" update-ref refs/heads/r86s-dw5934e "$head"
git clone -q --shared --branch master "$tmp/origin.git" "$tmp/upstream-author"
git clone -q --shared --branch master "$tmp/origin.git" "$tmp/mainline"
git clone -q --shared --branch r86s-dw5934e "$tmp/origin.git" "$tmp/feature"
for r in upstream-author mainline feature; do
    git -C "$tmp/$r" config user.name "r86s upstream sync simulation"
    git -C "$tmp/$r" config user.email "simulation@example.invalid"
    git -C "$tmp/$r" config commit.gpgsign false
done

echo "== r86s upstream-sync simulation (temporary local repositories) =="
echo "real checkout: $ROOT"
echo "real HEAD (read-only input): $head"
echo "upstream/mainline input: $base ($base_sha)"
echo "initial merge base: $initial_merge_base"

# Synthetic upstream work: modify only upstream-tracked files our branch restored.
printf "\n<!-- r86s-sync-simulation: upstream README change -->\n" >> "$tmp/upstream-author/README.md"
printf "\n# r86s-sync-simulation: upstream feed default change\n" >> "$tmp/upstream-author/feeds.conf.default"
git -C "$tmp/upstream-author" add -- README.md feeds.conf.default
git -C "$tmp/upstream-author" commit -q -m "simulated upstream update to README and feeds.conf.default"
upstream_commit=$(git -C "$tmp/upstream-author" rev-parse HEAD)
git -C "$tmp/upstream-author" push -q origin HEAD:refs/heads/master
echo "synthetic upstream commit: $upstream_commit"

# Step 1: mainline master fast-forwards to the upstream change and is published.
git -C "$tmp/mainline" fetch -q origin master
git -C "$tmp/mainline" merge --ff-only origin/master
git -C "$tmp/mainline" push -q origin master
[ "$(git -C "$tmp/mainline" rev-parse HEAD)" = "$upstream_commit" ] || fail "mainline did not advance to the upstream commit"
grep -Fq "r86s-sync-simulation: upstream README change" "$tmp/mainline/README.md" || fail "mainline lacks the upstream README change"
grep -Fq "r86s-sync-simulation: upstream feed default change" "$tmp/mainline/feeds.conf.default" || fail "mainline lacks the upstream feed change"
echo "ok: mainline master fast-forwarded to the synthetic upstream commit"

# Step 2: the adaptation branch merges the updated mainline.
git -C "$tmp/feature" fetch -q origin master
git -C "$tmp/feature" merge --no-edit origin/master
merged_head=$(git -C "$tmp/feature" rev-parse HEAD)
[ "$(git -C "$tmp/feature" rev-parse HEAD^1)" = "$head" ] || fail "feature merge did not keep the original branch tip as first parent"
[ "$(git -C "$tmp/feature" rev-parse HEAD^2)" = "$upstream_commit" ] || fail "feature merge did not bring in the synthetic upstream commit"

git -c core.quotepath=false diff --name-only "$initial_merge_base" "$head" > "$tmp/branch-added.txt"
[ -s "$tmp/branch-added.txt" ] || fail "branch has no added files relative to its merge base"
branch_count=$(wc -l < "$tmp/branch-added.txt" | tr -d " ")
check_merged_tree() {
    label=$1
    commit=$2
    git -C "$tmp/feature" merge-base --is-ancestor "$head" "$commit" || fail "$label lost the adaptation commit history"
    git -C "$tmp/feature" merge-base --is-ancestor "$upstream_commit" "$commit" || fail "$label lost the upstream commit history"
    grep -Fq "r86s-sync-simulation: upstream README change" "$tmp/feature/README.md" || fail "$label lost the upstream README change"
    grep -Fq "r86s-sync-simulation: upstream feed default change" "$tmp/feature/feeds.conf.default" || fail "$label lost the upstream feed change"
    while IFS= read -r path; do
        [ -n "$path" ] || continue
        [ -e "$tmp/feature/$path" ] || fail "$label lost branch-owned path: $path"
        git -C "$tmp/feature" diff --quiet "$commit" -- "$path" || fail "$label changed branch-owned path while merging: $path"
    done < "$tmp/branch-added.txt"
    echo "ok: $label retained $branch_count branch-owned paths identical to the original branch tip"
}
check_merged_tree "master-to-feature merge" "$merged_head"
echo "feature merge commit: $merged_head (parents: $head + $upstream_commit)"

# The isolation audit must accept the merged tree when pointed at the updated mainline.
(cd "$tmp/feature" && sh scripts/r86s-dw5934e/check-upstream-sync.sh origin/master) || fail "upstream-sync audit did not accept the merged feature tree"
(cd "$tmp/feature" && sh scripts/r86s-dw5934e/check-source.sh) || fail "source checks did not pass on the merged feature tree"
echo "ok: static checks and the upstream-sync audit pass on the merged feature tree"

# Publish only to the isolated bare origin and verify both branch refs.
git -C "$tmp/feature" push -q origin HEAD:refs/heads/r86s-dw5934e
[ "$(git -C "$tmp/origin.git" rev-parse refs/heads/master)" = "$upstream_commit" ] || fail "isolated origin master does not match the synthetic upstream commit"
[ "$(git -C "$tmp/origin.git" rev-parse refs/heads/r86s-dw5934e)" = "$merged_head" ] || fail "isolated origin feature ref does not match the merged tip"
echo "ok: isolated origin master and r86s-dw5934e (updated together) match their expected tips"

# Also cover a branch that merges upstream directly instead of via master.
git -C "$tmp/feature" checkout -q -b simulation-direct "$head"
git -C "$tmp/feature" merge --no-edit "$upstream_commit"
direct_head=$(git -C "$tmp/feature" rev-parse HEAD)
check_merged_tree "direct upstream-to-feature merge" "$direct_head"
echo "ok: alternative direct upstream-to-feature merge also succeeds"

# Negative control: the audit must reject a modification of an upstream-tracked file.
git -C "$tmp/feature" checkout -q -b simulation-negative "$direct_head"
printf "\n# synthetic non-additive change\n" >> "$tmp/feature/feeds.conf.default"
git -C "$tmp/feature" add -- feeds.conf.default
git -C "$tmp/feature" commit -q -m "simulated forbidden edit to an upstream-tracked file"
if (cd "$tmp/feature" && sh scripts/r86s-dw5934e/check-upstream-sync.sh "$upstream_commit") > "$tmp/negative.log" 2>&1; then
    fail "negative control: audit accepted a modification of an upstream-tracked file"
fi
grep -Fq "FAIL: non-additive change relative to upstream/mainline:" "$tmp/negative.log" || fail "negative control failed for an unexpected reason"
echo "ok: negative control rejected the synthetic non-additive change"

[ "$(git rev-parse HEAD)" = "$head" ] || fail "real checkout HEAD changed during simulation"
git diff --quiet -- || fail "real checkout tracked worktree changed during simulation"
git diff --cached --quiet -- || fail "real checkout index changed during simulation"
echo "ok: real checkout HEAD, tracked worktree and index remain unchanged"
echo "RESULT: mainline + feature upstream-sync simulation PASS"
