#!/bin/sh

set -eu

usage() {
  cat <<'EOF'
Usage: ./build-atv-widevine.sh --device rpi4|rpi5 [options]

Automates Widevine L3 extraction, device makefile wiring, and the Android TV build.

Options:
  --device rpi4|rpi5       Required Raspberry Pi target.
  --widevine-src <path>    Path to factory ZIP, Widevine ZIP, or vendor.img.
                           (Optional if vendor/widevine/widevine-vendor.mk already exists)
  --init                   Initialize the AOSP and Raspberry Pi manifests.
  --shallow                Use shallow repo initialization with --init.
  --remove-projects        Download the optional project-removal manifest with --init.
  --skip-sync              Skip repo sync.
  --skip-image             Build partitions without generating the flashable image.
  --jobs N                 Parallel make jobs.
  --sync-jobs N            Parallel repo sync jobs.
  --dry-run                Print build.sh commands without executing them.
  -h, --help               Show this help.

Example:
  ./build-atv-widevine.sh --device rpi5 --widevine-src ~/Downloads/vendor.img --init
EOF
}

device=""
widevine_src=""
build_args=""

# Helper to safely append arguments for build.sh
append_arg() {
  if [ -z "$build_args" ]; then
    build_args="$1"
  else
    build_args="$build_args
$1"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --device)
      [ $# -ge 2 ] || { echo "error: --device requires a value" >&2; exit 2; }
      device="$2"
      append_arg "--device"
      append_arg "$2"
      shift 2
      ;;
    --widevine-src)
      [ $# -ge 2 ] || { echo "error: --widevine-src requires a value" >&2; exit 2; }
      widevine_src="$2"
      shift 2
      ;;
    --init|--shallow|--remove-projects|--skip-sync|--skip-image|--dry-run)
      append_arg "$1"
      shift
      ;;
    --jobs|--sync-jobs)
      [ $# -ge 2 ] || { echo "error: $1 requires a value" >&2; exit 2; }
      append_arg "$1"
      append_arg "$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$device" in
  rpi4|rpi5) ;;
  *)
    echo "error: --device must be rpi4 or rpi5" >&2
    usage >&2
    exit 2
    ;;
esac

# Ensure helper scripts are executable
chmod +x ./build.sh
[ -f ./extract-widevine.sh ] && chmod +x ./extract-widevine.sh

# 1. Extract Widevine blobs if a source archive/image is provided
if [ -n "$widevine_src" ]; then
  if [ ! -x ./extract-widevine.sh ]; then
    echo "error: ./extract-widevine.sh not found in $(pwd)" >&2
    exit 1
  fi
  echo "==> Running Widevine extraction from $widevine_src..."
  ./extract-widevine.sh "$widevine_src"
fi

# 2. Wire vendor/widevine/widevine-vendor.mk into the target device makefile (idempotent)
DEVICE_MK="device/brcm/${device}/aosp_${device}_tv.mk"
INHERIT_LINE='$(call inherit-product-if-exists, vendor/widevine/widevine-vendor.mk)'

if [ -f "vendor/widevine/widevine-vendor.mk" ]; then
  if [ -f "$DEVICE_MK" ]; then
    if ! grep -Fq "vendor/widevine/widevine-vendor.mk" "$DEVICE_MK"; then
      echo "==> Adding Widevine inherit rule to $DEVICE_MK..."
      printf '\n%s\n' "$INHERIT_LINE" >> "$DEVICE_MK"
    else
      echo "==> Widevine inherit rule already present in $DEVICE_MK."
    fi
  else
    echo "warning: $DEVICE_MK not found yet (run with --init first if tree is uninitialized)." >&2
  fi
fi

# 3. Execute build.sh locked to --variant tv
echo "==> Starting Android TV build for $device..."
OLD_IFS="$IFS"
IFS='
'
# shellcheck disable=SC2086
set -- $build_args --variant tv
IFS="$OLD_IFS"

exec ./build.sh "$@"
