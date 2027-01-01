#!/usr/bin/env bash

set -euo pipefail

ANDROID_BRANCH="android-17.0.0_r2"
MANIFEST_BASE="https://android.googlesource.com/platform/manifest"
RPI_MANIFEST_BASE="https://raw.githubusercontent.com/raspberry-vanilla/android_local_manifest/android-17.0"
GAPPS_REPO="https://github.com/MindTheGapps/vendor_gapps.git"
GAPPS_BRANCH="cinnamonbun"

usage() {
  cat <<'EOF'
Usage: ./build-atv.sh --device rpi4|rpi5 [options]

Automates AOSP initialization, optional MindTheGapps and Widevine L3 integration,
partition compilation, and flashable image creation for Raspberry Pi 4 / 5.

Options:
  --device rpi4|rpi5         Required Raspberry Pi target.
  --variant tv|tablet|car    Android UI variant. Default: tv.
  --init                     Initialize the AOSP manifest and Raspberry Pi manifest.
  --shallow                  Use shallow repo initialization with --init.
  --remove-projects          Download the optional project-removal manifest with --init.
  --gapps                    Clone and include MindTheGapps (vendor/gapps) in the build.
  --gapps-branch BRANCH      MindTheGapps branch to clone. Default: cinnamonbun.
  --widevine                 Include pre-extracted Widevine L3 (vendor/widevine) in the build.
  --widevine-src <path>      Extract Widevine L3 from factory ZIP, Widevine ZIP, or vendor.img
                             using ./extract-widevine.sh and include it in the build.
  --skip-sync                Do not run repo sync.
  --skip-image               Build partitions but do not create the flashable image.
  --jobs N                   Parallel make jobs. Default: nproc.
  --sync-jobs N              Parallel repo sync jobs. Default: 4.
  --dry-run                  Print commands without executing them.
  -h, --help                 Show this help.

Examples:
  ./build-atv.sh --device rpi5 --variant tv --init --gapps --widevine-src ~/Downloads/vendor.img
  ./build-atv.sh --device rpi5 --variant tablet --gapps --skip-sync
EOF
}

device=""
variant="tv"
initialize=false
shallow=false
remove_projects=false
with_gapps=false
with_widevine=false
widevine_src=""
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
    --gapps) with_gapps=true; shift ;;
    --gapps-branch)
      (($# >= 2)) || { echo "error: --gapps-branch requires a value" >&2; exit 2; }
      GAPPS_BRANCH="$2"
      shift 2
      ;;
    --widevine) with_widevine=true; shift ;;
    --widevine-src)
      (($# >= 2)) || { echo "error: --widevine-src requires a value" >&2; exit 2; }
      widevine_src="$2"
      with_widevine=true
      shift 2
      ;;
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

inject_product_mk() {
  local mk_file="$1"
  local comment="$2"
  local inherit_line="$3"

  if "$dry_run"; then
    printf '+ ensure %q is in %q\n' "$inherit_line" "$mk_file"
    return 0
  fi

  if [[ ! -f "$mk_file" ]]; then
    echo "error: $mk_file not found; cannot inject $inherit_line" >&2
    exit 1
  fi

  if ! grep -Fq "$inherit_line" "$mk_file"; then
    echo "==> Adding $comment to $mk_file..."
    printf '\n# %s\n%s\n' "$comment" "$inherit_line" >> "$mk_file"
  else
    echo "==> $comment already present in $mk_file."
  fi
}

# 1. Extract Widevine L3 blobs if a source archive/image is provided
if [[ -n "$widevine_src" ]]; then
  if ! "$dry_run"; then
    if [[ ! -f ./extract-widevine.sh ]]; then
      echo "error: ./extract-widevine.sh not found in $(pwd)" >&2
      exit 1
    fi
    chmod +x ./extract-widevine.sh
  fi
  echo "==> Running Widevine extraction from $widevine_src..."
  run ./extract-widevine.sh "$widevine_src"
fi

# 2. Initialize AOSP & Raspberry Pi local manifests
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

# 3. Sync source tree
if "$sync"; then
  run repo sync "-j${sync_jobs}"
fi

if ! "$dry_run" && [[ ! -f build/envsetup.sh ]]; then
  echo "error: build/envsetup.sh not found; run this script from an initialized AOSP source tree" >&2
  exit 1
fi

# 4. Select lunch target and device product makefile
case "$variant" in
  tablet)
    lunch_target="aosp_${device}-cp4a-userdebug"
    product_mk="device/brcm/${device}/aosp_${device}.mk"
    ;;
  tv)
    lunch_target="aosp_${device}_tv-cp4a-userdebug"
    product_mk="device/brcm/${device}/aosp_${device}_tv.mk"
    ;;
  car)
    lunch_target="aosp_${device}_car-cp4a-userdebug"
    product_mk="device/brcm/${device}/aosp_${device}_car.mk"
    ;;
esac

# 5. Wire MindTheGapps if requested
if "$with_gapps"; then
  if [[ ! -d vendor/gapps ]]; then
    run git clone --depth=1 -b "$GAPPS_BRANCH" "$GAPPS_REPO" vendor/gapps
  fi
  inject_product_mk \
    "$product_mk" \
    "Include MindTheGapps" \
    '$(call inherit-product-if-exists, vendor/gapps/arm64/arm64-vendor.mk)'
fi

# 6. Wire Widevine L3 if requested
if "$with_widevine"; then
  if ! "$dry_run" && [[ ! -f vendor/widevine/widevine-vendor.mk ]]; then
    echo "error: vendor/widevine/widevine-vendor.mk not found; run with --widevine-src <path> first" >&2
    exit 1
  fi
  inject_product_mk \
    "$product_mk" \
    "Include Widevine L3" \
    '$(call inherit-product-if-exists, vendor/widevine/widevine-vendor.mk)'
fi

# 7. Configure environment and build partitions
if "$dry_run"; then
  printf '+ . build/envsetup.sh\n'
  printf '+ lunch %q\n' "$lunch_target"
else
  # shellcheck disable=SC1091
  source build/envsetup.sh
  lunch "$lunch_target"
fi

run make bootimage systemimage vendorimage "-j${jobs}"

# 8. Package flashable image
if "$make_image"; then
  image_script="./${device}-mkimg.sh"
  if ! "$dry_run" && [[ ! -f "$image_script" ]]; then
    echo "error: $image_script not found after the partition build" >&2
    exit 1
  fi
  run bash "$image_script"
fi
