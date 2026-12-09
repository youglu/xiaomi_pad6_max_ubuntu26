#!/bin/bash
# Inspect the packed yudi ext4 rootfs image without mounting it.
set -uo pipefail

I=/mnt/d/mobile_flush/xiaomipad6max/ubuntu/output/rootfs/ubuntu-26.04-yudi-rootfs.img

echo "== hostname"; debugfs -R 'cat /etc/hostname' "$I" 2>/dev/null
echo "== modules dir"; debugfs -R 'ls -l /lib/modules/6.17.0-rc1' "$I" 2>/dev/null | head -6
echo "== home"; debugfs -R 'ls -l /home' "$I" 2>/dev/null | head -4
echo "== gnome-shell"; debugfs -R 'stat /usr/bin/gnome-shell' "$I" 2>/dev/null | grep -E 'Inode|Size'
echo "== gdm3 unit"; debugfs -R 'stat /etc/systemd/system/graphical.target.wants' "$I" 2>/dev/null | head -4
