#!/bin/sh
# Install a built x86_64 ImmortalWrt image with a clean configuration, or roll
# back to a saved previous image. Run as root ON THE R86S TARGET only.
#
# Safety: requires a backup directory on a filesystem separate from /, writes a
# sysupgrade config backup first, test-validates the image with sysupgrade -T,
# and asks for confirmation unless --yes is given. The flash always uses -n.
set -eu
PROG=${0##*/}

die() { printf '%s: %s\n' "$PROG" "$*" >&2; exit 1; }
usage() {
    cat <<'EOF'
Usage:
  r86s-flash.sh install  <image>         --backup-dir <dir> [--sha256 <hex>] [--yes]
  r86s-flash.sh rollback <previous-image> --backup-dir <dir> [--sha256 <hex>] [--yes]

<dir> must be on a mounted filesystem other than / (for example a USB disk at
/mnt/usb). The script stores a sysupgrade config backup and a manifest there;
copy them off the router as well. The image is validated with sysupgrade -T,
then flashed with sysupgrade -n, so old configuration and QModem files are NOT
carried into the new image. Without --yes the script waits for "yes" on stdin.
EOF
}

if [ $# -lt 1 ]; then usage >&2; exit 2; fi
action=$1
shift
case "$action" in
    install|rollback) ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

image=""
backup_dir=""
want_sha=""
assume_yes=0
while [ $# -gt 0 ]; do
    case "$1" in
        --backup-dir)
            [ $# -ge 2 ] || die "--backup-dir needs a directory"
            backup_dir=$2
            shift 2
            ;;
        --sha256)
            [ $# -ge 2 ] || die "--sha256 needs a hex digest"
            want_sha=$2
            shift 2
            ;;
        --yes)
            assume_yes=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            die "unknown option: $1"
            ;;
        *)
            [ -z "$image" ] || die "only one image file may be given"
            image=$1
            shift
            ;;
    esac
done

[ -n "$image" ] || die "missing image file"
[ -n "$backup_dir" ] || die "--backup-dir is required"
[ "$(id -u)" = "0" ] || die "run as root on the R86S target"
[ "$(uname -m)" = "x86_64" ] || die "this adaptation targets x86_64 only"
for tool in sysupgrade sha256sum awk df readlink sync; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

[ -f "$image" ] || die "image is not a regular file: $image"
image=$(readlink -f "$image") || die "cannot resolve image path"
[ -f "$image" ] || die "image not found after path resolution: $image"

[ -d "$backup_dir" ] || die "backup directory does not exist: $backup_dir"
backup_dir_abs=$(cd "$backup_dir" && pwd -P) || die "cannot resolve backup directory"
case "$backup_dir_abs" in
    *[[:space:]]*) die "backup directory must not contain whitespace" ;;
    /tmp|/tmp/*|/var|/var/*|/run|/run/*|/overlay|/overlay/*|/rom|/rom/*)
        die "backup directory is volatile/read-only on OpenWrt: $backup_dir_abs" ;;
esac

root_fs=$(df -P / | awk 'NR==2 {print $NF}')
backup_fs=$(df -P "$backup_dir_abs" | awk 'NR==2 {print $NF}')
[ -n "$root_fs" ] || die "cannot determine filesystem of /"
[ -n "$backup_fs" ] || die "cannot determine filesystem of backup directory"
if [ "$backup_fs" = "/" ] || [ "$backup_fs" = "$root_fs" ]; then
    die "backup directory must be on a separate filesystem from / (got mount point $backup_fs); mount external storage first"
fi

actual_sha=$(sha256sum "$image" | awk '{print $1}')
if [ -n "$want_sha" ]; then
    want_sha=$(printf '%s' "$want_sha" | tr 'A-F' 'a-f')
    [ "$actual_sha" = "$want_sha" ] || die "SHA-256 mismatch: image is $actual_sha"
    echo "SHA-256 verified: $actual_sha"
else
    echo "NOTICE: no --sha256 was supplied; computed image SHA-256: $actual_sha"
fi

if [ "$action" = "rollback" ]; then
    echo "Action: rollback. The saved previous image will be flashed with a clean configuration."
else
    echo "Action: install. The new image will be flashed with a clean configuration."
fi

echo "[1/3] Verifying the image without flashing: sysupgrade -T"
if ! sysupgrade -T "$image"; then
    die "sysupgrade -T rejected the image; nothing was flashed"
fi

ts=$(date +%Y%m%d-%H%M%S)
prefix="$backup_dir_abs/r86s-dw5934e-$action-$ts"
backup="$prefix.backup.tar.gz"
manifest="$prefix.manifest.txt"
echo "[2/3] Backing up current configuration to $backup"
if ! sysupgrade -k -b "$backup"; then
    die "configuration backup failed; nothing was flashed"
fi
[ -s "$backup" ] || die "configuration backup is empty or missing; nothing was flashed"
backup_sha=$(sha256sum "$backup" | awk '{print $1}')
{
    echo "created_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "action=$action"
    echo "image=$image"
    echo "image_sha256=$actual_sha"
    echo "backup=$backup"
    echo "backup_sha256=$backup_sha"
    echo "uname=$(uname -a)"
    if [ -f /etc/openwrt_release ]; then
        echo "---- /etc/openwrt_release ----"
        cat /etc/openwrt_release
    fi
} > "$manifest" || die "could not write backup manifest; nothing was flashed"
sync

cat <<EOF

Backup archive : $backup
Backup SHA-256 : $backup_sha
Manifest       : $manifest
Image          : $image
Image SHA-256  : $actual_sha

The next step runs sysupgrade -n, which erases current configuration (including
any old QModem files) and reboots. It does not modify modem firmware. Copy the
backup and manifest off this device before continuing if you have not already.
EOF

if [ "$assume_yes" -ne 1 ]; then
    printf 'Type yes to flash and reboot: '
    if ! IFS= read -r answer; then
        echo
        die "no confirmation received; nothing was flashed"
    fi
    [ "$answer" = "yes" ] || die "confirmation not given; nothing was flashed"
fi

echo "[3/3] Calling sysupgrade -n; the device should reboot."
if ! sysupgrade -n "$image"; then
    die "sysupgrade returned an error"
fi
