#!/bin/bash
set -euo pipefail

# ==============================================================================
# Configuration (override via environment variables or edit defaults below)
# ==============================================================================
WORK_DIR="${WORK_DIR:-$HOME/Downloads}"
IMG_URL="${IMG_URL:-}"
IMG_NAME="${IMG_NAME:-raspios-trixie-arm64}"

TARGET_USER="${TARGET_USER:-pi}"
TARGET_PASS="${TARGET_PASS:-raspberry}"
SWAP_SIZE_MB="${SWAP_SIZE_MB:-4096}"

# Optional Wi-Fi (leave WIFI_SSID empty to skip Wi-Fi setup)
WIFI_SSID="${WIFI_SSID:-}"
WIFI_PASS="${WIFI_PASS:-}"
WIFI_COUNTRY="${WIFI_COUNTRY:-US}"

# Set to 1 if you explicitly want to re-compress to .img.xz (uses low-RAM settings)
COMPRESS_IMG="${COMPRESS_IMG:-0}"

BOOT_MNT="/mnt/pi-boot"
ROOT_MNT="/mnt/pi-root"
LOOP_DEV=""

# ==============================================================================
# Cleanup trap (ensures mounts and loop devices are detached on exit or error)
# ==============================================================================
cleanup() {
  sync || true
  mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT" || true
  mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT" || true
  if [ -n "$LOOP_DEV" ] && losetup "$LOOP_DEV" &>/dev/null; then
    losetup -d "$LOOP_DEV" || true
  fi
}
trap cleanup EXIT

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root (e.g., sudo ./build-image.sh)"
  exit 1
fi

for cmd in curl wget unxz losetup sed openssl uuidgen; do
  if ! command -v "$cmd" &>/dev/null; then
    echo "Missing required tool: $cmd"
    exit 1
  fi
done

mkdir -p "$WORK_DIR" "$BOOT_MNT" "$ROOT_MNT"
cd "$WORK_DIR"

# ==============================================================================
# 1. Resolve Latest Image URL, Download & Decompress
# ==============================================================================
if [ ! -f "${IMG_NAME}.img" ]; then
  if [ ! -f "${IMG_NAME}.img.xz" ]; then
    if [ -z "$IMG_URL" ]; then
      echo ">>> Resolving latest 64-bit Raspberry Pi OS image URL..."
      LATEST_DIR=$(curl -fsSL https://raspberrypi.com \
        | grep -oE 'raspios_arm64-[0-9]{4}-[0-9]{2}-[0-9]{2}/' | sort -u | tail -n 1)
      LATEST_FILE=$(curl -fsSL "https://raspberrypi.com{LATEST_DIR}" \
        | grep -oE '[^"]+-raspios-[^"]+-arm64\.img\.xz' | head -n 1)
      IMG_URL="https://raspberrypi.com{LATEST_DIR}${LATEST_FILE}"
    fi
    echo ">>> Downloading ${IMG_URL}..."
    wget -O "${IMG_NAME}.img.xz" "$IMG_URL"
  fi
  echo ">>> Decompressing ${IMG_NAME}.img.xz..."
  unxz -v "${IMG_NAME}.img.xz"
fi

# ==============================================================================
# 2. Attach Loop Device & Mount Partitions
# ==============================================================================
echo ">>> Attaching loop device..."
LOOP_DEV=$(losetup --show -fP "${IMG_NAME}.img")
echo "Attached at $LOOP_DEV"
mount "${LOOP_DEV}p1" "$BOOT_MNT"
mount "${LOOP_DEV}p2" "$ROOT_MNT"

# ==============================================================================
# 3. Write Single-Drive firstrun.sh (Expands RootFS & Triggers Reboot)
# ==============================================================================
echo ">>> Writing firstrun.sh to boot partition..."
cat << 'EOF' > "${BOOT_MNT}/firstrun.sh"
#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/firstrun-expand.log) 2>&1

BOOT_DIR="/boot/firmware"
[ ! -d "$BOOT_DIR" ] && BOOT_DIR="/boot"

echo ">>> Expanding root filesystem on single drive..."
if command -v raspi-config >/dev/null 2>&1; then
  raspi-config nonint do_expand_rootfs || true
else
  ROOT_PART=$(findmnt -n -o SOURCE /)
  ROOT_DISK="/dev/$(lsblk -no PKNAME "$ROOT_PART")"
  PART_NUM=$(cat "/sys/class/block/$(basename "$ROOT_PART")/partition")
  parted -s "$ROOT_DISK" resizepart "$PART_NUM" 100% || true
  resize2fs "$ROOT_PART" || true
fi

# Clean up firstrun trigger from cmdline.txt
sed -i 's| systemd.run=[^ ]*||g; s| systemd.run_success_action=[^ ]*||g; s| systemd.unit=[^ ]*||g' "${BOOT_DIR}/cmdline.txt"
rm -f "${BOOT_DIR}/firstrun.sh"

echo ">>> Root expansion complete! Rebooting into setup..."
exit 0
EOF

chmod +x "${BOOT_MNT}/firstrun.sh"

# ==============================================================================
# 4. Write Post-Boot Application, Swapfile & Dual-TTY Setup Script
# ==============================================================================
echo ">>> Installing setup-apps.sh and one-shot systemd service..."
cat << STAGE2 > "${ROOT_MNT}/usr/local/sbin/setup-apps.sh"
#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/setup-apps.log) 2>&1
export DEBIAN_FRONTEND=noninteractive

TARGET_USER="${TARGET_USER}"
SWAP_SIZE_MB="${SWAP_SIZE_MB}"
USER_UID=\$(id -u "\$TARGET_USER")
USER_HOME=\$(eval echo "~\$TARGET_USER")

echo ">>> Starting single-drive application setup..."

# Wait up to 60s for the desktop session so the graphical progress bar can display
for i in \$(seq 1 60); do
  if [ -S /tmp/.X11-unix/X0 ] || [ -S "/run/user/\${USER_UID}/wayland-0" ]; then
    break
  fi
  sleep 1
done

PROGRESS_FIFO="/tmp/setup-progress.fifo"
rm -f "\$PROGRESS_FIFO"
mkfifo "\$PROGRESS_FIFO"
chmod 666 "\$PROGRESS_FIFO"

if [ -S /tmp/.X11-unix/X0 ] || [ -S "/run/user/\${USER_UID}/wayland-0" ]; then
  sudo -u "\$TARGET_USER" DISPLAY=:0 XDG_RUNTIME_DIR="/run/user/\${USER_UID}" \
    zenity --progress --title="Raspberry Pi Setup" \
    --text="Initializing setup..." --percentage=0 --auto-close --no-cancel --width=420 < "\$PROGRESS_FIFO" &
  ZENITY_PID=\$!
else
  cat "\$PROGRESS_FIFO" >/dev/null &
  ZENITY_PID=\$!
fi

exec 3>"\$PROGRESS_FIFO"
update_progress() {
  echo "\$1" >&3
  echo "# \$2" >&3
}

# --- Step 1: Configure 4 GB Swapfile ---
update_progress 10 "Configuring \${SWAP_SIZE_MB} MB swapfile..."
systemctl stop dphys-swapfile.service 2>/dev/null || true
systemctl disable dphys-swapfile.service 2>/dev/null || true
swapoff /swapfile 2>/dev/null || true
rm -f /swapfile

if ! fallocate -l "\${SWAP_SIZE_MB}M" /swapfile 2>/dev/null; then
  dd if=/dev/zero of=/swapfile bs=1M count="\$SWAP_SIZE_MB" status=progress
fi

chmod 600 /swapfile
mkswap -L root-swapfile /swapfile
sed -i '\|/swapfile|d' /etc/fstab
echo "/swapfile none swap sw,pri=10 0 0" >> /etc/fstab
swapon -a
echo "vm.swappiness=10" > /etc/sysctl.d/99-swapfile.conf
sysctl -p /etc/sysctl.d/99-swapfile.conf || true

# --- Step 2: Install Base Packages, X11 Window Manager, X11 Forwarding & Firejail ---
update_progress 20 "Installing utilities, Vulkan drivers, X11 WM, xauth, and Firejail..."
apt-get update
apt-get install -y --no-install-recommends \\
  ca-certificates \\
  curl \\
  wget \\
  gnupg \\
  git \\
  htop \\
  btop \\
  tmux \\
  vim \\
  nvme-cli \\
  gparted \\
  synaptic \\
  vlc \\
  mesa-vulkan-drivers \\
  xserver-xorg \\
  xserver-xorg-video-fbdev \\
  xinit \\
  x11-xserver-utils \\
  xauth \\
  dbus-x11 \\
  openbox \\
  obconf \\
  tint2 \\
  lxterminal \\
  firejail

# --- Step 3: Configure SSH X11 Forwarding & Hardened Jailed X11 on TTY8 (:1 / vt8) ---
update_progress 35 "Configuring SSH X11 forwarding and jailed X11 on tty8..."

mkdir -p /etc/ssh/sshd_config.d
cat << 'SSHDX11' > /etc/ssh/sshd_config.d/99-x11-forwarding.conf
X11Forwarding yes
X11DisplayOffset 10
X11UseLocalhost yes
SSHDX11
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true

mkdir -p /etc/X11 /etc/X11/xorg.conf.d
cat << 'XWRAPPER' > /etc/X11/Xwrapper.config
allowed_users=anybody
needs_root_rights=yes
XWRAPPER

# Detect the active vc4 DRM card so Xorg on :1 doesn't grab the render-only v3d node
VC4_CARD=\$(grep -l "vc4" /sys/class/drm/card*/device/uevent 2>/dev/null | head -n 1 | cut -d/ -f5 || echo "card0")
cat << XORGCONF > /etc/X11/xorg.conf.d/99-vc4-secondary.conf
Section "Device"
    Identifier "RaspberryPiVC4"
    Driver "modesetting"
    Option "kmsdev" "/dev/dri/\${VC4_CARD}"
    Option "AccelMethod" "glamor"
EndSection
XORGCONF

mkdir -p "\${USER_HOME}/x11-jail" "\${USER_HOME}/.config/openbox" "\${USER_HOME}/.config/firejail"

cat << 'JAILPROFILE' > "\${USER_HOME}/.config/firejail/x11-session.profile"
# Persistent private home inside ~/x11-jail
private \${HOME}/x11-jail
private-tmp
private-dev

# Keep GPU acceleration (/dev/dri) and audio/input working cleanly
nodvd
notv
nou2f
nogroups
nonewprivs
noroot
caps.drop all

# Allow D-Bus and PTY allocation so terminals and desktop tools don't hang
protocol unix,inet,inet6,netlink
JAILPROFILE

cat << 'OBMENU' > "\${USER_HOME}/.config/openbox/autostart"
tint2 &
lxterminal &
OBMENU

cat << 'XINITRC' > "\${USER_HOME}/.xinitrc-jail"
#!/bin/sh
export XDG_RUNTIME_DIR="/run/user/\$(id -u)"
exec dbus-run-session -- firejail --profile="\$HOME/.config/firejail/x11-session.profile" openbox-session
XINITRC

chmod +x "\${USER_HOME}/.xinitrc-jail"
chown -R "\${TARGET_USER}:\${TARGET_USER}" \\
  "\${USER_HOME}/x11-jail" \\
  "\${USER_HOME}/.config/openbox" \\
  "\${USER_HOME}/.config/firejail" \\
  "\${USER_HOME}/.xinitrc-jail"

usermod -aG video,render,input,tty "\${TARGET_USER}"
systemctl mask getty@tty8.service

cat << JAILSVC > /etc/systemd/system/jail-x11.service
[Unit]
Description=Jailed X11 Window Manager Session on TTY8
After=systemd-user-sessions.service lightdm.service network.target
Conflicts=getty@tty8.service

[Service]
Type=simple
User=\${TARGET_USER}
PAMName=login
TTYPath=/dev/tty8
TTYReset=yes
TTYVHangup=yes
StandardInput=tty
StandardOutput=journal
StandardError=journal
Environment=HOME=\${USER_HOME}
Environment=DISPLAY=:1
ExecStartPre=/bin/sleep 3
ExecStart=/usr/bin/xinit \${USER_HOME}/.xinitrc-jail -- :1 vt8 -novtswitch -nolisten tcp -keeptty
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical.target
JAILSVC

systemctl daemon-reload
systemctl enable jail-x11.service

# --- Step 4: Add Docker & Waydroid Repositories ---
update_progress 50 "Adding Docker and Waydroid repositories..."
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://docker.com -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

cat << 'DOCKERREPO' > /etc/apt/sources.list.d/docker.sources
Types: deb
URIs: https://docker.com
Suites: trixie
Components: stable
Architectures: arm64
Signed-By: /etc/apt/keyrings/docker.asc
DOCKERREPO

curl -fsSL https://waydro.id -o /tmp/waydroid-repo.sh
bash /tmp/waydroid-repo.sh trixie
rm -f /tmp/waydroid-repo.sh

# --- Step 5: Install Docker & Waydroid ---
update_progress 65 "Installing Docker Engine and Waydroid..."
apt-get update
apt-get install -y \\
  docker-ce \\
  docker-ce-cli \\
  containerd.io \\
  docker-buildx-plugin \\
  docker-compose-plugin \\
  waydroid

systemctl enable docker
systemctl start docker
usermod -aG docker "\$TARGET_USER"

# --- Step 6: Install Pi-Apps & Steam ---
update_progress 80 "Installing Pi-Apps and Steam (this may take several minutes)..."
su - "\$TARGET_USER" -c 'wget -qO- https://githubusercontent.com | bash'
su - "\$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Steam"'

# --- Step 7: Install Wine (x64) ---
update_progress 92 "Installing Wine (x64)..."
if [ "\$(getconf PAGE_SIZE)" = "4096" ]; then
  su - "\$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Wine (x64)"'
else
  echo "WARNING: Kernel page size is not 4 KB; skipping Wine (x64)." >&2
fi

apt-get clean

# --- Step 8: Finish & Reboot ---
update_progress 100 "Setup complete! Rebooting into dual-TTY desktop..."
sleep 2
exec 3>&-
rm -f "\$PROGRESS_FIFO"

systemctl disable setup-apps.service
rm -f /etc/systemd/system/setup-apps.service /usr/local/sbin/setup-apps.sh
reboot
STAGE2

chmod +x "${ROOT_MNT}/usr/local/sbin/setup-apps.sh"

cat << 'SERVICE' > "${ROOT_MNT}/etc/systemd/system/setup-apps.service"
[Unit]
Description=Install configured applications on first online boot
After=local-fs.target network-online.target
Wants=network-online.target

[Service]
Type=oneshot
TimeoutStartSec=infinity
ExecStart=/usr/local/sbin/setup-apps.sh

[Install]
WantedBy=multi-user.target
SERVICE

ln -sf /etc/systemd/system/setup-apps.service "${ROOT_MNT}/etc/systemd/system/multi-user.target.wants/setup-apps.service"

# ==============================================================================
# 5. Pre-Configure Headless User, SSH, and Optional Wi-Fi
# ==============================================================================
echo ">>> Configuring headless user (${TARGET_USER}) and SSH..."
PASS_HASH=$(openssl passwd -6 "$TARGET_PASS")
echo "${TARGET_USER}:${PASS_HASH}" > "${BOOT_MNT}/userconf.txt"
touch "${BOOT_MNT}/ssh"

if [ -n "$WIFI_SSID" ]; then
  echo ">>> Configuring Wi-Fi (${WIFI_SSID})..."
  cat << EOF > "${ROOT_MNT}/etc/NetworkManager/system-connections/preconfigured.nmconnection"
[connection]
id=preconfigured
uuid=$(uuidgen)
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=${WIFI_SSID}

[wifi-security]
key-mgmt=wpa-psk
psk=${WIFI_PASS}

[ipv4]
method=auto

[ipv6]
method=auto
EOF
  chmod 600 "${ROOT_MNT}/etc/NetworkManager/system-connections/preconfigured.nmconnection"
  sed -i "s|$| cfg80211.ieee80211_regdom=${WIFI_COUNTRY}|" "${BOOT_MNT}/cmdline.txt"
fi

# ==============================================================================
# 6. Patch config.txt (4 KB Kernel for Pi 5) and cmdline.txt
# ==============================================================================
echo ">>> Configuring 4 KB kernel for Pi 5 compatibility (Steam & Wine)..."
if [ -f "${BOOT_MNT}/config.txt" ] && ! grep -q "kernel=kernel8.img" "${BOOT_MNT}/config.txt"; then
  printf '\n[pi5]\nkernel=kernel8.img\n' >> "${BOOT_MNT}/config.txt"
fi

echo ">>> Patching cmdline.txt..."
sed -i 's| init=/usr/lib/raspberrypi-sys-mods/firstboot||g; s| init=/usr/lib/raspi-config/init_resize.sh||g' "${BOOT_MNT}/cmdline.txt"
sed -i 's|$| systemd.run=/boot/firmware/firstrun.sh systemd.run_success_action=reboot systemd.unit=kernel-command-line.target|' "${BOOT_MNT}/cmdline.txt"

# ==============================================================================
# 7. Detach Loop Device & Optional Compression
# ==============================================================================
echo ">>> Unmounting and detaching loop device..."
sync
umount "$ROOT_MNT"
umount "$BOOT_MNT"
losetup -d "$LOOP_DEV"
LOOP_DEV=""

OUTPUT_FILE="${WORK_DIR}/${IMG_NAME}.img"
if [ "$COMPRESS_IMG" = "1" ]; then
  echo ">>> Re-compressing ${IMG_NAME}.img with low-RAM settings..."
  xz -v -1 -T2 "${IMG_NAME}.img"
  OUTPUT_FILE="${WORK_DIR}/${IMG_NAME}.img.xz"
fi

echo "=============================================================================="
echo "Build complete: ${OUTPUT_FILE}"
echo "Swapfile: ${SWAP_SIZE_MB} MB (/swapfile)"
echo "TTY7 (Ctrl+Alt+F7): Standard Raspberry Pi Desktop"
echo "TTY8 (Ctrl+Alt+F8): Jailed X11 Window Manager (Openbox + Firejail)"
echo "SSH X11 Forwarding: Enabled (connect with ssh -Y ${TARGET_USER}@<pi-ip>)"
echo "=============================================================================="
