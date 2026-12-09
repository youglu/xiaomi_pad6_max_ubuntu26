#!/bin/bash
# Repair the yudi rootfs kernel module tree and report desktop packages.
set -uo pipefail

R=/opt/src/rootfs/yudi
STASH=/opt/stage/rootfs-wrong-modules
mkdir -p "$STASH"

echo "== current module dirs"
ls "$R/lib/modules"

for d in "$R/lib/modules"/*; do
	name=$(basename "$d")
	if [ "$name" != "6.17.0-rc1" ]; then
		echo "stashing $name"
		if ! mv "$d" "$STASH/"; then
			echo "mv failed, copying instead: $name"
			cp -a "$d" "$STASH/" && find "$d" -mindepth 1 -maxdepth 1 -exec true {} \;
		fi
	fi
done

echo "== remaining"
ls "$R/lib/modules"
echo "ko count: $(find "$R/lib/modules" -name '*.ko' | wc -l)"

if [ -d "$R/lib/modules/6.17.0-rc1" ]; then
	depmod -b "$R" 6.17.0-rc1 && echo DEPMOD_OK
	ls "$R/lib/modules/6.17.0-rc1" | head -5
fi

echo "== desktop packages"
chroot "$R" dpkg-query -W -f='${Package} ${Status}\n' gdm3 gnome-shell gnome-session gnome-control-center 2>&1 | head -6
