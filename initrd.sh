#!/usr/bin/env bash
# Build the garnet recovery initramfs from ./initramfs into <output>/initramfs.img.
set -euo pipefail

PROJECT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
CONFIG_FILE="$PROJECT_DIR/config"
SRC_DIR="$PROJECT_DIR/initramfs"

die() {
    echo "initrd.sh: error: $*" >&2
    exit 1
}

info() {
    echo "==> $*"
}

usage() {
    cat <<'EOF'
Usage: ./initrd.sh [options]

Build a gzip-compressed cpio initramfs from ./initramfs and write it to
<output>/initramfs.img (build/initramfs.img by default).

Options:
  -c, --config FILE       Use an alternate config file (default: ./config)
      --output DIR        Override output directory from config
      --refresh-busybox   Re-download busybox even if it is cached
  -h, --help              Show this help

busybox is downloaded from busybox_link in the config and installed as
bin/busybox in the initramfs.
EOF
}

# ---------------------------------------------------------------------------
# Defaults (config file overrides these)
# ---------------------------------------------------------------------------
busybox_link=https://github.com/xerta555/Busybox-Binaries/raw/refs/heads/master/busybox-arm64
output=build
REFRESH_BUSYBOX=0

# First pass: find --config before sourcing the config file.
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case "${args[$i]}" in
        -c|--config)
            ((i + 1 < ${#args[@]})) || die "--config requires a file"
            CONFIG_FILE="${args[$((i + 1))]}"
            ;;
    esac
done

if [[ "$CONFIG_FILE" != /* ]]; then
    CONFIG_FILE="$PROJECT_DIR/$CONFIG_FILE"
fi
[[ -f "$CONFIG_FILE" ]] || die "config file not found: $CONFIG_FILE"

# shellcheck disable=SC1090
source "$CONFIG_FILE"

# Second pass: options and overrides.
set -- "${args[@]}"
while (($#)); do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -c|--config)
            shift 2
            ;;
        --output)
            [[ $# -ge 2 ]] || die "--output requires a path"
            output=$2
            shift 2
            ;;
        --refresh-busybox)
            REFRESH_BUSYBOX=1
            shift
            ;;
        *)
            die "unknown argument: $1 (try --help)"
            ;;
    esac
done

[[ -d "$SRC_DIR" ]] || die "initramfs source directory not found: $SRC_DIR"
[[ -n "$busybox_link" ]] || die "busybox_link is not set in $CONFIG_FILE"

if [[ "$output" != /* ]]; then
    OUT_DIR="$PROJECT_DIR/$output"
else
    OUT_DIR=$output
fi

STAGE_DIR="$OUT_DIR/.initramfs-root"
BUSYBOX_CACHE="$OUT_DIR/busybox"
INITRAMFS_IMG="$OUT_DIR/initramfs.img"

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "missing host tool: $1"
}

need_cmd cpio
need_cmd gzip
need_cmd find

download() {
    local url=$1 dest=$2 tmp
    tmp="$dest.tmp"

    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 3 -o "$tmp" "$url" || return 1
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$tmp" "$url" || return 1
    else
        die "missing host tool: curl or wget"
    fi

    [[ -s "$tmp" ]] || { rm -f "$tmp"; return 1; }
    mv -f "$tmp" "$dest"
}

# ---------------------------------------------------------------------------
# Stage the source tree
# ---------------------------------------------------------------------------
info "Staging initramfs from $SRC_DIR"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
cp -a "$SRC_DIR/." "$STAGE_DIR/"

# ---------------------------------------------------------------------------
# busybox
# ---------------------------------------------------------------------------
if [[ "$REFRESH_BUSYBOX" == 1 || ! -s "$BUSYBOX_CACHE" ]]; then
    info "Downloading busybox"
    download "$busybox_link" "$BUSYBOX_CACHE" ||
        die "failed to download busybox from $busybox_link"

    if [[ "$(head -c 4 "$BUSYBOX_CACHE")" != $'\x7fELF' ]]; then
        rm -f "$BUSYBOX_CACHE"
        die "downloaded busybox is not an ELF binary"
    fi
else
    info "Using cached busybox"
fi

mkdir -p "$STAGE_DIR/bin"
install -m 0755 "$BUSYBOX_CACHE" "$STAGE_DIR/bin/busybox"

# ---------------------------------------------------------------------------
# Pack
# ---------------------------------------------------------------------------
mkdir -p "$OUT_DIR"
info "Packing $INITRAMFS_IMG"
(
    cd "$STAGE_DIR"
    find . -print0 | cpio --null -o -H newc --owner=0:0 --reproducible --quiet
) | gzip -9 -n >"$INITRAMFS_IMG"

info "Wrote $INITRAMFS_IMG ($(du -h "$INITRAMFS_IMG" | cut -f1))"
