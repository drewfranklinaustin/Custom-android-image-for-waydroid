Here is the updated Markdown build document matching the single-drive + 4 GB /swapfile + dual-TTY Cage Wayland kiosk (tty8) + SSH X11 forwarding (xauth) configuration:

Custom Raspberry Pi OS Trixie Image (Single-Drive + 4 GB Swapfile + Dual-TTY Cage/Waydroid + Docker + Steam + Wine)

Note: Written with AI.
This guide builds a single reusable 64-bit Raspberry Pi OS (Debian 13 Trixie) Desktop image configured for a standard single-drive setup (SD card, USB drive, or NVMe SSD). On first boot, it expands the root filesystem (/) in place to fill the drive, creates a 4 GB /swapfile (vm.swappiness=10), pre-configures headless SSH and X11 forwarding (xauth), installs Docker Engine, recommended utilities including Synaptic, Waydroid, the full Steam client (via Box86/Box64), and Wine (x64) via Pi-Apps, and configures two parallel Wayland sessions on separate TTYs for instant switching:
• tty7 (Ctrl+Alt+F7): Standard Raspberry Pi OS Desktop (labwc, DISPLAY=:0).
• tty8 (Ctrl+Alt+F8): Dedicated Cage Wayland kiosk (WLR_BACKENDS=drm,libinput) running waydroid show-full-ui fullscreen inside Android's isolated LXC container.

1. Download Raspberry Pi OS Trixie (64-Bit Desktop)

Create a working directory (adjust /home/pi/Downloads if your username differs) and download the latest 64-bit Trixie Desktop image (Desktop is required for running the full Steam client and dual-TTY graphical sessions):
bash
sudo mkdir -p /home/pi/Downloads
LATEST_DIR=$(curl -fsSL https://raspberrypi.com \
  | grep -oE 'raspios_arm64-[0-9]{4}-[0-9]{2}-[0-9]{2}/' | sort -u | tail -n 1)
LATEST_FILE=$(curl -fsSL "https://raspberrypi.com{LATEST_DIR}" \
  | grep -oE '[^"]+-raspios-[^"]+-arm64\.img\.xz' | head -n 1)
sudo wget -O /home/pi/Downloads/raspios-trixie-arm64.img.xz \
  "https://raspberrypi.com{LATEST_DIR}${LATEST_FILE}"
Use code with caution.

2. Decompress the Image

Extract the .img.xz archive so it can be attached to a loop device:
bash
unxz -v /home/pi/Downloads/raspios-trixie-arm64.img.xz
Use code with caution.

3. Attach the Image to a Loop Device

Run losetup with --partscan (-P) on the extracted .img file so Linux maps its partitions:
bash
LOOP_DEV=$(sudo losetup --show -fP /home/pi/Downloads/raspios-trixie-arm64.img)
echo "$LOOP_DEV"
Use code with caution.
Verify that ${LOOP_DEV}p1 (FAT32 bootfs) and ${LOOP_DEV}p2 (ext4 rootfs) are mapped:
bash
lsblk "$LOOP_DEV"
Use code with caution.

4. Mount bootfs and rootfs, and Write First-Boot Scripts

1. Mount both partitions (p1 and p2):
bash
sudo mkdir -p /mnt/pi-boot /mnt/pi-root
sudo mount "${LOOP_DEV}p1" /mnt/pi-boot
sudo mount "${LOOP_DEV}p2" /mnt/pi-root
Use code with caution.
2. Write the single-drive firstrun.sh script to /mnt/pi-boot/firstrun.sh:
(On Boot 1, firstrun.sh expands the root partition in place to fill your drive, removes itself from cmdline.txt, and reboots into the online setup stage.)
bash
sudo tee /mnt/pi-boot/firstrun.sh > /dev/null << 'EOF'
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
sudo chmod +x /mnt/pi-boot/firstrun.sh
Use code with caution.
3. Write /mnt/pi-root/usr/local/sbin/setup-apps.sh:
(Runs once online after root expansion. Creates the 4 GB /swapfile, configures SSH X11 forwarding with xauth and the cage-waydroid.service Wayland kiosk on tty8, installs Docker Engine, Waydroid, Pi-Apps, Steam, and Wine x64, displays a Zenity progress bar if a monitor is connected, and reboots.)
bash
sudo tee /mnt/pi-root/usr/local/sbin/setup-apps.sh > /dev/null << 'STAGE2'
#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/setup-apps.log) 2>&1
export DEBIAN_FRONTEND=noninteractive

TARGET_USER="pi"
SWAP_SIZE_MB="4096"
USER_UID=$(id -u "$TARGET_USER")
USER_HOME=$(eval echo "~$TARGET_USER")

echo ">>> Starting single-drive application setup..."

# Wait up to 60s for the desktop session so the graphical progress bar can display
for i in $(seq 1 60); do
  if [ -S /tmp/.X11-unix/X0 ] || [ -S "/run/user/${USER_UID}/wayland-0" ]; then
    break
  fi
  sleep 1
done

PROGRESS_FIFO="/tmp/setup-progress.fifo"
rm -f "$PROGRESS_FIFO"
mkfifo "$PROGRESS_FIFO"
chmod 666 "$PROGRESS_FIFO"

if [ -S /tmp/.X11-unix/X0 ] || [ -S "/run/user/${USER_UID}/wayland-0" ]; then
  sudo -u "$TARGET_USER" DISPLAY=:0 XDG_RUNTIME_DIR="/run/user/${USER_UID}" \
    zenity --progress --title="Raspberry Pi Setup" \
    --text="Initializing setup..." --percentage=0 --auto-close --no-cancel --width=420 < "$PROGRESS_FIFO" &
  ZENITY_PID=$!
else
  cat "$PROGRESS_FIFO" >/dev/null &
  ZENITY_PID=$!
fi

exec 3>"$PROGRESS_FIFO"
update_progress() {
  echo "$1" >&3
  echo "# $2" >&3
}

# --- Step 1: Configure 4 GB Swapfile ---
update_progress 10 "Configuring ${SWAP_SIZE_MB} MB swapfile..."
systemctl stop dphys-swapfile.service 2>/dev/null || true
systemctl disable dphys-swapfile.service 2>/dev/null || true
swapoff /swapfile 2>/dev/null || true
rm -f /swapfile

if ! fallocate -l "${SWAP_SIZE_MB}M" /swapfile 2>/dev/null; then
  dd if=/dev/zero of=/swapfile bs=1M count="$SWAP_SIZE_MB" status=progress
fi

chmod 600 /swapfile
mkswap -L root-swapfile /swapfile
sed -i '\|/swapfile|d' /etc/fstab
echo "/swapfile none swap sw,pri=10 0 0" >> /etc/fstab
swapon -a
echo "vm.swappiness=10" > /etc/sysctl.d/99-swapfile.conf
sysctl -p /etc/sysctl.d/99-swapfile.conf || true

# --- Step 2: Install Base Packages, Cage Wayland Kiosk & X11 Forwarding ---
update_progress 25 "Installing utilities, Vulkan drivers, Cage, and xauth..."
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  wget \
  gnupg \
  git \
  htop \
  btop \
  tmux \
  vim \
  nvme-cli \
  gparted \
  synaptic \
  vlc \
  mesa-vulkan-drivers \
  cage \
  xwayland \
  xauth \
  dbus-x11

# --- Step 3: Configure SSH X11 Forwarding & Cage Waydroid Session on TTY8 ---
update_progress 40 "Configuring SSH X11 forwarding and Cage session on tty8..."

mkdir -p /etc/ssh/sshd_config.d
cat << 'SSHDX11' > /etc/ssh/sshd_config.d/99-x11-forwarding.conf
X11Forwarding yes
X11DisplayOffset 10
X11UseLocalhost yes
SSHDX11
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true

# Wrapper script launched by Cage on TTY8: waits for Waydroid initialization, then runs Android fullscreen
cat << 'CAGEWRAP' > /usr/local/bin/start-cage-waydroid.sh
#!/bin/bash
set -euo pipefail

# If Waydroid hasn't been initialized yet, wait until `sudo waydroid init` is run
if [ ! -d /var/lib/waydroid/images ]; then
  echo "Waydroid is not initialized yet. Switch to TTY7 or SSH in and run: sudo waydroid init"
  while [ ! -d /var/lib/waydroid/images ]; do
    sleep 5
  done
fi

systemctl is-active --quiet waydroid-container.service || sleep 3
exec waydroid show-full-ui
CAGEWRAP
chmod +x /usr/local/bin/start-cage-waydroid.sh

usermod -aG video,render,input,tty "${TARGET_USER}"
systemctl mask getty@tty8.service

cat << CAGESVC > /etc/systemd/system/cage-waydroid.service
[Unit]
Description=Cage Wayland Kiosk Session for Waydroid on TTY8
After=systemd-user-sessions.service lightdm.service waydroid-container.service network.target
Wants=waydroid-container.service
Conflicts=getty@tty8.service

[Service]
Type=simple
User=${TARGET_USER}
PAMName=login
TTYPath=/dev/tty8
TTYReset=yes
TTYVHangup=yes
StandardInput=tty
StandardOutput=journal
StandardError=journal
Environment=HOME=${USER_HOME}
Environment=XDG_SESSION_TYPE=wayland
Environment=XDG_CURRENT_DESKTOP=cage
Environment=WLR_BACKENDS=drm,libinput
# Wait briefly so tty7 claims primary DRM master first, avoiding boot race conditions
ExecStartPre=/bin/sleep 3
ExecStart=/usr/bin/cage -s -- /usr/local/bin/start-cage-waydroid.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=graphical.target
CAGESVC

systemctl daemon-reload
systemctl enable cage-waydroid.service

# --- Step 4: Add Docker & Waydroid Repositories ---
update_progress 55 "Adding Docker and Waydroid repositories..."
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
update_progress 70 "Installing Docker Engine and Waydroid..."
apt-get update
apt-get install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin \
  waydroid

systemctl enable docker
systemctl start docker
usermod -aG docker "$TARGET_USER"

# --- Step 6: Install Pi-Apps & Steam ---
update_progress 82 "Installing Pi-Apps and Steam (this may take several minutes)..."
su - "$TARGET_USER" -c 'wget -qO- https://githubusercontent.com | bash'
su - "$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Steam"'

# --- Step 7: Install Wine (x64) ---
update_progress 92 "Installing Wine (x64)..."
if [ "$(getconf PAGE_SIZE)" = "4096" ]; then
  su - "$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Wine (x64)"'
else
  echo "WARNING: Kernel page size is not 4 KB; skipping Wine (x64)." >&2
fi

apt-get clean

# --- Step 8: Finish & Reboot ---
update_progress 100 "Setup complete! Rebooting into dual-TTY desktop..."
sleep 2
exec 3>&-
rm -f "$PROGRESS_FIFO"

systemctl disable setup-apps.service
rm -f /etc/systemd/system/setup-apps.service /usr/local/sbin/setup-apps.sh
reboot
STAGE2
sudo chmod +x /mnt/pi-root/usr/local/sbin/setup-apps.sh
Use code with caution.
4. Register the one-shot setup-apps.service on rootfs:
bash
sudo tee /mnt/pi-root/etc/systemd/system/setup-apps.service > /dev/null << 'SERVICE'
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
sudo ln -sf /etc/systemd/system/setup-apps.service /mnt/pi-root/etc/systemd/system/multi-user.target.wants/setup-apps.service
Use code with caution.

5. Pre-Configure Headless User, SSH, and Wi-Fi

(Note: If you use a username other than pi, update TARGET_USER="pi" inside setup-apps.sh above to match.)
1. Create userconf.txt on bootfs (replace pi and yourpassword with your desired credentials):
bash
PASS_HASH=$(openssl passwd -6 'yourpassword')
echo "pi:${PASS_HASH}" | sudo tee /mnt/pi-boot/userconf.txt > /dev/null
Use code with caution.
2. Enable the SSH server on first boot:
bash
sudo touch /mnt/pi-boot/ssh
Use code with caution.
3. (Optional) Pre-configure Wi-Fi via NetworkManager on rootfs:
If you are booting wirelessly without Ethernet, add a NetworkManager profile while /mnt/pi-root is mounted (replace US, YourSSID, and YourWiFiPassword as needed):
bash
sudo tee /mnt/pi-root/etc/NetworkManager/system-connections/preconfigured.nmconnection > /dev/null << EOF
[connection]
id=preconfigured
uuid=$(uuidgen)
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=YourSSID

[wifi-security]
key-mgmt=wpa-psk
psk=YourWiFiPassword

[ipv4]
method=auto

[ipv6]
method=auto
EOF
sudo chmod 600 /mnt/pi-root/etc/NetworkManager/system-connections/preconfigured.nmconnection
sudo sed -i 's|$| cfg80211.ieee80211_regdom=US|' /mnt/pi-boot/cmdline.txt
Use code with caution.

6. Patch config.txt (Pi 5 4 KB Kernel) and cmdline.txt

1. Configure the 4 KB kernel (kernel8.img) on Raspberry Pi 5 so Steam and Wine (x64) run without page-size errors:
bash
if [ -f /mnt/pi-boot/config.txt ] && ! grep -q "kernel=kernel8.img" /mnt/pi-boot/config.txt; then
  printf '\n[pi5]\nkernel=kernel8.img\n' | sudo tee -a /mnt/pi-boot/config.txt > /dev/null
fi
Use code with caution.
2. Strip the default SD-card resizer and append the systemd.run trigger so firstrun.sh expands the root filesystem on first boot:
bash
sudo sed -i 's| init=/usr/lib/raspberrypi-sys-mods/firstboot||g; s| init=/usr/lib/raspi-config/init_resize.sh||g' /mnt/pi-boot/cmdline.txt
sudo sed -i 's|$| systemd.run=/boot/firmware/firstrun.sh systemd.run_success_action=reboot systemd.unit=kernel-command-line.target|' /mnt/pi-boot/cmdline.txt
Use code with caution.
Verify that /mnt/pi-boot/cmdline.txt is still one continuous line:
bash
cat /mnt/pi-boot/cmdline.txt
Use code with caution.

7. Unmount, Detach, and Optional Re-Compression

1. Unmount both partitions and detach the loop device:
bash
sync
sudo umount /mnt/pi-root
sudo umount /mnt/pi-boot
sudo losetup -d "$LOOP_DEV"
Use code with caution.
2. (Optional) Re-compress into .img.xz using low-RAM settings (Raspberry Pi Imager also accepts the raw .img directly):
bash
xz -v -1 -T2 /home/pi/Downloads/raspios-trixie-arm64.img
Use code with caution.
3. Flash with Raspberry Pi Imager:
	• Select Choose OS → Use custom and pick raspios-trixie-arm64.img (or .img.xz).
	• Flash to your SD card, USB drive, or NVMe SSD.
	• When prompted to apply OS customization settings, select No so Imager does not overwrite your custom firstrun.sh.

8. Post-Boot Verification, Dual-TTY Switching & X11 Forwarding

Insert your drive into your Raspberry Pi and power it on. On Boot 1, firstrun.sh expands the root partition and immediately reboots. On Boot 2, setup-apps.service creates /swapfile, configures cage-waydroid.service and xauth, and installs Docker, Waydroid, Steam, and Wine (x64) before performing one final reboot.
Wait 8 to 12 minutes, then verify the system via SSH or terminal:
bash
lsblk -f
swapon --show
systemctl status cage-waydroid.service
docker run --rm hello-world
command -v steam box64 wine waydroid synaptic cage xauth
Use code with caution.

Initializing Waydroid & Switching TTYs

1. Initialize Waydroid once (from tty7 terminal or SSH, once compatible binder kernel support is confirmed):bash
sudo waydroid init
Use code with caution.
(Or sudo waydroid init -s GAPPS if you want Google Play Services.)
2. Main Desktop (tty7): Press Ctrl+Alt+F7 to switch to the standard Raspberry Pi OS desktop (labwc).
3. Cage Wayland Kiosk (tty8): Press Ctrl+Alt+F8 to flip instantaneously to fullscreen Android running inside Cage (start-cage-waydroid.sh automatically launches waydroid show-full-ui as soon as /var/lib/waydroid/images is initialized).
4. SSH X11 Forwarding: Connect from a client device running an X11 server (Xorg/Xwayland on Linux, VcXsrv/MobaXterm on Windows, XQuartz on macOS, or Termux:X11 on Android) using ssh -Y pi@<pi-ip>, then launch X11 apps directly over the tunnel (for example, GDK_BACKEND=x11 synaptic &).
If you'd like to refine anything else in the guide or build-image.sh, let me know:
• Pre-running waydroid init automatically during setup-apps.sh (so Android is already initialized on tty8 right after the final reboot)
• Adding binder kernel module configuration (/etc/modules-load.d/waydroid.conf) for Waydroid on Raspberry Pi OS Trixie
