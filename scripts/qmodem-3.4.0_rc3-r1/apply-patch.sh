#!/bin/sh
# Strict version gate for the RM502Q-AE PCIe MHI netdev-name fix.
# Only qmodem 3.4.0_rc3-r1 at cf4185da37e4b4c55d91508b359baaccb0ed8a86 is accepted.

set -eu

PINNED_QMODEM_COMMIT='cf4185da37e4b4c55d91508b359baaccb0ed8a86'
PINNED_QMODEM_VERSION='3.4.0_rc3'
PINNED_QMODEM_RELEASE='1'
PINNED_PATCH_SHA256='f5b198e9f538b23343258ac74c4f3da11336b55356776ed1b819c485118cc34a'

SCRIPT_REL='application/qmodem/files/usr/share/qmodem/modem_dial.sh'
DRIVER_REL='driver/quectel_MHI/src/devices/mhi_netdev_quectel.c'

PRE_SCRIPT_SHA256='170f4882d9bd52b748562575968faaddd4e39d5f46445e697cb542756cd9390d'
PRE_DRIVER_SHA256='3d1876abf0992e022e3a5ca474882a99d97552f5ac729e51fd0409c9cc61482e'
POST_SCRIPT_SHA256='a17ce3806f36d2bfcd9a447be1ae52de41db13af5edd1f377cf8d8898885f6fe'
POST_DRIVER_SHA256='93263d722721941dd496bc71047408b33310ef69f5321b4e8f8d361f624575a7'

SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
PATCH="$SELF_DIR/qmodem-3.4.0_rc3-r1-rm502q.patch"
SRC="$SELF_DIR/../../feeds/qmodem"
CHECK_ONLY=0

usage() {
    cat <<'EOF'
Usage: apply-patch.sh [--check] [--source PATH]

Apply the RM502Q-AE MHI netdev-name fix to a qmodem feed checkout.
Only qmodem 3.4.0_rc3-r1 (commit cf4185da37e4b4c55d91508b359baaccb0ed8a86) is supported.

  --check         verify the pinned state and patch applicability without writing
  --source PATH   qmodem feed checkout (default: ../../feeds/qmodem from this script)
  -h, --help      show this help
EOF
}

die() {
    printf 'REFUSED: %s\n' "$*" >&2
    exit 1
}

sha256_of() {
    sha256sum -- "$1" | cut -d' ' -f1
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --check)
            CHECK_ONLY=1
            shift
            ;;
        --source)
            [ "$#" -ge 2 ] || die '--source requires a path'
            SRC=$2
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown argument: $1 (use --help)"
            ;;
    esac
done

command -v git >/dev/null 2>&1 || die 'git is required'
command -v sha256sum >/dev/null 2>&1 || die 'sha256sum is required'
[ -f "$PATCH" ] || die "patch file not found: $PATCH"

patch_sha=$(sha256_of "$PATCH")
[ "$patch_sha" = "$PINNED_PATCH_SHA256" ] || die "patch checksum mismatch (got $patch_sha); refusing"

[ -d "$SRC" ] || die "qmodem source directory not found: $SRC"
GIT_TOP=$(git -C "$SRC" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $SRC"
SRC=$(CDPATH= cd -- "$GIT_TOP" && pwd -P)

head_commit=$(git -C "$SRC" rev-parse --verify HEAD 2>/dev/null) || die 'qmodem checkout has no HEAD commit'
[ "$head_commit" = "$PINNED_QMODEM_COMMIT" ] || die "unsupported qmodem commit: $head_commit; only 3.4.0_rc3-r1 ($PINNED_QMODEM_COMMIT) is supported"

[ -f "$SRC/version.mk" ] || die 'version.mk not found in qmodem checkout'
version=$(sed -n 's/^QMODEM_VERSION:=//p' "$SRC/version.mk")
[ "$version" = "$PINNED_QMODEM_VERSION" ] || die "unsupported qmodem version: '$version'; only $PINNED_QMODEM_VERSION-r$PINNED_QMODEM_RELEASE is supported"

# Mirror the qmodem_commitcount logic from version.mk for PKG_RELEASE.
last_bump=$(git -C "$SRC" log --pretty=format:'%h %s' . | grep -m 1 -e ': [uU]pdate to ' -e ': [bB]ump to ' | cut -f 1 -d ' ')
if [ -n "$last_bump" ]; then
    release=$(($(git -C "$SRC" rev-list --count "$last_bump..HEAD" .) + 1))
else
    release=$(git -C "$SRC" rev-list --count HEAD .)
fi
[ "$release" = "$PINNED_QMODEM_RELEASE" ] || die "unsupported qmodem package release: r$release; only $PINNED_QMODEM_VERSION-r$PINNED_QMODEM_RELEASE is supported"

[ -f "$SRC/$SCRIPT_REL" ] || die "missing target file: $SCRIPT_REL"
[ -f "$SRC/$DRIVER_REL" ] || die "missing target file: $DRIVER_REL"

script_sha=$(sha256_of "$SRC/$SCRIPT_REL")
driver_sha=$(sha256_of "$SRC/$DRIVER_REL")
changes=$(git -C "$SRC" diff --name-only HEAD --)
expected_changes=$(printf '%s\n%s' "$SCRIPT_REL" "$DRIVER_REL")

if [ "$script_sha" = "$PRE_SCRIPT_SHA256" ] && [ "$driver_sha" = "$PRE_DRIVER_SHA256" ]; then
    state=pristine
    [ -z "$changes" ] || die "qmodem working tree has local tracked changes; only a clean pinned checkout can be patched"
elif [ "$script_sha" = "$POST_SCRIPT_SHA256" ] && [ "$driver_sha" = "$POST_DRIVER_SHA256" ]; then
    state=patched
    if [ "$changes" != "$expected_changes" ]; then
        die "pinned patch is present, but other tracked files differ from HEAD; refusing an ambiguous tree"
    fi
else
    die "target files are neither pristine nor exactly patched; refusing partial or modified state"
fi

if [ "$state" = patched ]; then
    printf 'ALREADY_PATCHED: qmodem %s-r%s (%s); no changes made\n' "$PINNED_QMODEM_VERSION" "$PINNED_QMODEM_RELEASE" "$PINNED_QMODEM_COMMIT"
    exit 0
fi

git -C "$SRC" apply --check --whitespace=nowarn "$PATCH" || die 'patch does not apply cleanly to this pinned checkout'

if [ "$CHECK_ONLY" -eq 1 ]; then
    printf 'CHECK_OK: qmodem %s-r%s (%s); patch applies cleanly (no changes made)\n' "$PINNED_QMODEM_VERSION" "$PINNED_QMODEM_RELEASE" "$PINNED_QMODEM_COMMIT"
    exit 0
fi

git -C "$SRC" apply --whitespace=nowarn "$PATCH" || die 'git apply failed'

if [ "$(sha256_of "$SRC/$SCRIPT_REL")" != "$POST_SCRIPT_SHA256" ] || [ "$(sha256_of "$SRC/$DRIVER_REL")" != "$POST_DRIVER_SHA256" ] || [ "$(git -C "$SRC" diff --name-only HEAD --)" != "$expected_changes" ]; then
    if git -C "$SRC" apply -R --whitespace=nowarn "$PATCH" >/dev/null 2>&1; then
        die 'post-apply verification failed; patch was reverted'
    fi
    die 'post-apply verification failed and automatic revert failed; inspect git status and restore both target files'
fi

printf 'APPLIED: qmodem %s-r%s (%s); only the two pinned files were changed\n' "$PINNED_QMODEM_VERSION" "$PINNED_QMODEM_RELEASE" "$PINNED_QMODEM_COMMIT"
exit 0
