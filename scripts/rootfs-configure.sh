#!/bin/bash
# Configure the yudi Ubuntu rootfs after package installation.
# Usage: bash scripts/rootfs-configure.sh
set -euo pipefail

ROOT=${ROOT:-/opt/src/rootfs/yudi}
SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
KVER=$(make -s -C "$SRC" ARCH=arm64 kernelrelease)

echo "== identity"
printf 'yudi\n' > "$ROOT/etc/hostname"
cat > "$ROOT/etc/hosts" <<'EOF'
127.0.0.1	localhost
127.0.1.1	yudi
::1		localhost ip6-localhost ip6-loopback
ff02::1		ip6-allnodes
ff02::2		ip6-allrouters
EOF

echo "== kernel modules"
make -C "$SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
	INSTALL_MOD_PATH="$ROOT" INSTALL_MOD_STRIP=1 modules_install > /dev/null
python3 "$WS/scripts/prune-modules.py" "$ROOT"
depmod -b "$ROOT" "$KVER"

echo "== firmware directories"
mkdir -p "$ROOT/lib/firmware/qcom/sm8475/yudi" \
	 "$ROOT/lib/firmware/ath11k/WCN6855/hw2.0" \
	 "$ROOT/lib/firmware/qca"

echo "== services"
chroot "$ROOT" /bin/bash -c "systemctl enable NetworkManager bluetooth 2>/dev/null || true; \
	systemctl set-default graphical.target 2>/dev/null || true; \
	systemctl enable gdm3 2>/dev/null || true"

echo "== touch rotation udev rule (panel is mounted rotated on the folio)"
cat > "$ROOT/etc/udev/rules.d/99-yudi-touch.rules" <<'EOF'
# Novatek NT36532 on SPI: mark as internal touchscreen so GNOME applies the
# panel's rotation from iio-sensor-proxy.
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="NVTCapacitiveTouchScreen*", ENV{ID_INPUT_TOUCHSCREEN}="1", ENV{ID_INPUT}="1"
EOF

echo "== done"
