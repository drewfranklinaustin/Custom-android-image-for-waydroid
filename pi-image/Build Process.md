Here is the updated Markdown documentation reflecting the single-drive setup (SD card, USB drive, or NVMe SSD) alongside the dual-TTY graphical architecture (standard Raspberry Pi Desktop on tty7 + hardened Firejail/Openbox X11 session on tty8), Docker, Waydroid, Steam, and Wine (x64).

Custom Raspberry Pi OS Trixie Image (Single-Drive + Dual-TTY Jailed X11 + Docker + Steam + Waydroid + Wine)

Note: Written with AI.
This guide builds a single reusable 64-bit Raspberry Pi OS (Debian 13 Trixie) Desktop image configured for a standard single-drive setup (SD card, USB drive, or NVMe SSD). On first boot, it expands the root filesystem (/) in place to fill the drive, pre-configures headless SSH/user access, installs Docker Engine, recommended utilities including Synaptic, Waydroid, the full Steam client (via Box86/Box64), and Wine (x64) via Pi-Apps, and configures two parallel graphical sessions on separate TTYs:
• tty7 (Ctrl+Alt+F7): Standard Raspberry Pi OS Desktop (DISPLAY=:0).
• tty8 (Ctrl+Alt+F8): Hardened, Firejail-sandboxed X11 window manager session running Openbox (DISPLAY=:1 on vt8) with isolated D-Bus and explicit vc4 DRM binding.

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
(Runs once online after root expansion. Configures the hardened Firejail + Openbox X11 session on tty8, installs Docker Engine, Waydroid, Pi-Apps, Steam, and Wine x64, displays a Zenity progress bar if a monitor is connected, and reboots.)
bash
sudo tee /mnt/pi-root/usr/local/sbin/setup-apps.sh > /dev/null << 'STAGE2'
#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/setup-apps.log) 2>&1
export DEBIAN_FRONTEND=noninteractive

TARGET_USER="pi"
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

# --- Step 1: Install Base Packages, X11 Window Manager & Firejail ---
update_progress 15 "Installing utilities, Vulkan drivers, X11 WM, and Firejail..."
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
  xserver-xorg \
  xserver-xorg-video-fbdev \
  xinit \
  x11-xserver-utils \
  dbus-x11 \
  openbox \
  obconf \
  tint2 \
  lxterminal \
  firejail

# --- Step 2: Configure Hardened Jailed X11 Session on TTY8 (:1 / vt8) ---
update_progress 30 "Configuring hardened jailed X11 session on tty8..."

mkdir -p /etc/X11 /etc/X11/xorg.conf.d
cat << 'XWRAPPER' > /etc/X11/Xwrapper.config
allowed_users=anybody
needs_root_rights=yes
XWRAPPER

# Detect the active vc4 DRM card so Xorg on :1 doesn't grab the render-only v3d node
VC4_CARD=$(grep -l "vc4" /sys/class/drm/card*/device/uevent 2>/dev/null | head -n 1 | cut -d/ -f5 || echo "card0")
cat << XORGCONF > /etc/X11/xorg.conf.d/99-vc4-secondary.conf
Section "Device"
    Identifier "RaspberryPiVC4"
    Driver "modesetting"
    Option "kmsdev" "/dev/dri/${VC4_CARD}"
    Option "AccelMethod" "glamor"
EndSection
XORGCONF

mkdir -p "${USER_HOME}/x11-jail" "${USER_HOME}/.config/openbox" "${USER_HOME}/.config/firejail"

cat << 'JAILPROFILE' > "${USER_HOME}/.config/firejail/x11-session.profile"
# Persistent private home inside ~/x11-jail
private ${HOME}/x11-jail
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

cat << 'OBMENU' > "${USER_HOME}/.config/openbox/autostart"
tint2 &
lxterminal &
OBMENU

cat << 'XINITRC' > "${USER_HOME}/.xinitrc-jail"
#!/bin/sh
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
exec dbus-run-session -- firejail --profile="$HOME/.config/firejail/x11-session.profile" openbox-session
XINITRC

chmod +x "${USER_HOME}/.xinitrc-jail"
chown -R "${TARGET_USER}:${TARGET_USER}" \
  "${USER_HOME}/x11-jail" \
  "${USER_HOME}/.config/openbox" \
  "${USER_HOME}/.config/firejail" \
  "${USER_HOME}/.xinitrc-jail"

usermod -aG video,render,input,tty "${TARGET_USER}"
systemctl mask getty@tty8.service

cat << JAILSVC > /etc/systemd/system/jail-x11.service
[Unit]
Description=Jailed X11 Window Manager Session on TTY8
After=systemd-user-sessions.service lightdm.service network.target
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
Environment=DISPLAY=:1
ExecStartPre=/bin/sleep 3
ExecStart=/usr/bin/xinit ${USER_HOME}/.xinitrc-jail -- :1 vt8 -novtswitch -nolisten tcp -keeptty
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical.target
JAILSVC

systemctl daemon-reload
systemctl enable jail-x11.service

# --- Step 3: Add Docker & Waydroid Repositories ---
update_progress 45 "Adding Docker and Waydroid repositories..."
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

cat << 'DOCKERREPO' > /etc/apt/sources.list.d/docker.sources
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: trixie
Components: stable
Architectures: arm64
Signed-By: /etc/apt/keyrings/docker.asc
DOCKERREPO

curl -fsSL https://repo.waydro.id -o /tmp/waydroid-repo.sh
bash /tmp/waydroid-repo.sh trixie
rm -f /tmp/waydroid-repo.sh

# --- Step 4: Install Docker & Waydroid ---
update_progress 60 "Installing Docker Engine and Waydroid..."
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

# --- Step 5: Install Pi-Apps & Steam ---
update_progress 75 "Installing Pi-Apps and Steam (this may take several minutes)..."
su - "$TARGET_USER" -c 'wget -qO- https://raw.githubusercontent.com/Botspot/pi-apps/master/install | bash'
su - "$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Steam"'

# --- Step 6: Install Wine (x64) ---
update_progress 90 "Installing Wine (x64)..."
if [ "$(getconf PAGE_SIZE)" = "4096" ]; then
  su - "$TARGET_USER" -c 'DISPLAY=:0 ~/pi-apps/manage install "Wine (x64)"'
else
  echo "WARNING: Kernel page size is not 4 KB; skipping Wine (x64)." >&2
fi

apt-get clean

# --- Step 7: Finish & Reboot ---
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

8. Post-Boot Verification & Dual-TTY Switching

Insert your drive into your Raspberry Pi and power it on. On Boot 1, firstrun.sh expands the root partition and immediately reboots. On Boot 2, setup-apps.service installs the dual-TTY X11 jail, Docker, Waydroid, Steam, and Wine (x64) before performing one final reboot.
Wait 8 to 12 minutes, then verify the system via SSH or terminal:
bash
lsblk -f
systemctl status jail-x11.service
docker run --rm hello-world
command -v steam box64 wine waydroid synaptic firejail
Use code with caution.

Switching Between Graphical Sessions

• Main Desktop (tty7): Press Ctrl+Alt+F7 to view the standard Raspberry Pi OS desktop (DISPLAY=:0).
• Jailed X11 Window Manager (tty8): Press Ctrl+Alt+F8 to switch to the isolated Openbox session (DISPLAY=:1 on vt8). All files created inside this session are confined to ~/x11-jail, and sandbox rules can be customized anytime in ~/.config/firejail/x11-session.profile.
(Note: Waydroid is installed and ready for initialization; once compatible binder kernel support is confirmed, initialize Android with sudo waydroid init.)
If you'd like, I can also:
Provide the complete standalone build-image.sh script matching this updated single-drive + hardened dual-TTY guideAdd custom jail isolation rules (such as separate network namespaces or read-only host mounts in ~/.config/firejail/x11-session.profile)Include Waydroid binder module setup in the image build steps
