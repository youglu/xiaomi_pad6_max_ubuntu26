#!/bin/bash
# Final user/service setup for the yudi rootfs, run after packages are in place.
set -euo pipefail

ROOT=${ROOT:-/opt/src/rootfs/yudi}
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu

bash "$WS/scripts/rootfs-chroot.sh" "
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get install -y --no-install-recommends gnome-session gnome-terminal > /tmp/final.log 2>&1 || tail -5 /tmp/final.log
if ! id yudi >/dev/null 2>&1; then
	useradd -m -s /bin/bash -G sudo,audio,video,input,render yudi
	echo 'yudi:yudi' | chpasswd
fi
systemctl enable gdm3
systemctl set-default graphical.target
systemctl enable bluetooth
apt-get clean
"

echo "== summary"
bash "$WS/scripts/rootfs-chroot.sh" "dpkg-query -W -f='\${Package} \${Status}\n' gdm3 gnome-shell gnome-session gnome-terminal | cat; du -sh /; ls /home" 2>&1 | tail -8
