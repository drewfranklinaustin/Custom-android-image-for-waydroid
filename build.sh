#!/usr/bin/env bash

set -euo pipefail

ANDROID_BRANCH="android-17.0.0_r2"
MANIFEST_BASE="https://googlesource.com"
RPI_MANIFEST_BASE="https://githubusercontent.com"

usage() {
  cat <<'EOF'
Usage: ./build.sh --device rpi4|rpi5 [options]

Options:
  --device rpi4|rpi5       Required Raspberry Pi target.
  --variant tablet|tv|car  Android UI variant. Default: tablet.
  --init                   Initialize the AOSP manifest and Raspberry Pi manifest.
  --shallow                Use shallow repo initialization with --init.
  --remove-projects        Download the optional project-removal manifest with --init.
  --skip-sync              Do not run repo sync.
  --skip-image             Build partitions but do not create the flashable image.
  --jobs N                 Parallel make jobs. Default: nproc.
  --sync-jobs N            Parallel repo sync jobs. Default: 4.
  --dry-run                Print commands without executing them.
  -h, --help               Show this help.

Example:
  ./build.sh --device rpi5 --variant tablet --init --jobs 16
EOF
}

device=""
variant="tablet"
initialize=false
shallow=false
remove_projects=false
sync=true
make_image=true
jobs="$(nproc)"
sync_jobs=4
dry_run=false

while (($#)); do
  case "$1" in
    --device)
      (($# >= 2)) || { echo "error: --device requires a value" >&2; exit 2; }
      device="$2"
      shift 2
      ;;
    --variant)
      (($# >= 2)) || { echo "error: --variant requires a value" >&2; exit 2; }
      variant="$2"
      shift 2
      ;;
    --init) initialize=true; shift ;;
    --shallow) shallow=true; shift ;;
    --remove-projects) remove_projects=true; shift ;;
    --skip-sync) sync=false; shift ;;
    --skip-image) make_image=false; shift ;;
    --jobs)
      (($# >= 2)) || { echo "error: --jobs requires a value" >&2; exit 2; }
      jobs="$2"
      shift 2
      ;;
    --sync-jobs)
      (($# >= 2)) || { echo "error: --sync-jobs requires a value" >&2; exit 2; }
      sync_jobs="$2"
      shift 2
      ;;
    --dry-run) dry_run=true; shift ;;
    -h|--help) usage; exit 0 ;;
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

case "$variant" in
  tablet|tv|car) ;;
  *)
    echo "error: --variant must be tablet, tv, or car" >&2
    usage >&2
    exit 2
    ;;
esac

if ! [[ "$jobs" =~ ^[1-9][0-9]*$ ]]; then
  echo "error: --jobs must be a positive integer" >&2
  exit 2
fi

if ! [[ "$sync_jobs" =~ ^[1-9][0-9]*$ ]]; then
  echo "error: --sync-jobs must be a positive integer" >&2
  exit 2
fi

run() {
  if "$dry_run"; then
    printf '+'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

if "$initialize"; then
  if ! "$dry_run"; then
    if ! command -v repo >/dev/null; then
      echo "error: repo is not installed or not on PATH" >&2
      exit 1
    fi
    if [[ -z "$(git config --get user.name || true)" || -z "$(git config --get user.email || true)" ]]; then
      echo "error: git user.name and user.email must be configured before running repo init" >&2
      exit 1
    fi
  fi

  init_args=(-u "$MANIFEST_BASE" -b "$ANDROID_BRANCH")
  if "$shallow"; then
    init_args+=(--depth=1)
  fi
  run repo init "${init_args[@]}"

  run mkdir -p .repo/local_manifests
  run curl --fail --location --show-error "$RPI_MANIFEST_BASE/manifest_brcm_rpi.xml" \
    -o .repo/local_manifests/manifest_brcm_rpi.xml

  if "$remove_projects"; then
    run curl --fail --location --show-error "$RPI_MANIFEST_BASE/remove_projects.xml" \
      -o .repo/local_manifests/remove_projects.xml
  fi
fi

if "$sync"; then
  run repo sync "-j${sync_jobs}"
fi

if ! "$dry_run" && [[ ! -f build/envsetup.sh ]]; then
  echo "error: build/envsetup.sh not found; run this script from an initialized AOSP source tree" >&2
  exit 1
fi

case "$variant" in
  tablet) lunch_target="aosp_${device}-cp4a-userdebug" ;;
  tv) lunch_target="aosp_${device}_tv-cp4a-userdebug" ;;
  car) lunch_target="aosp_${device}_car-cp4a-userdebug" ;;
esac

if "$dry_run"; then
  printf '+ . build/envsetup.sh\n'
  printf '+ lunch %q\n' "$lunch_target"
else
  # shellcheck disable=SC1091
  source build/envsetup.sh
  lunch "$lunch_target"
fi

run make bootimage systemimage vendorimage "-j${jobs}"

if "$make_image"; then
  image_script="./${device}-mkimg.sh"
  if ! "$dry_run" && [[ ! -f "$image_script" ]]; then
    echo "error: $image_script not found after the partition build" >&2
    exit 1
  fi
  run bash "$image_script"
fi
