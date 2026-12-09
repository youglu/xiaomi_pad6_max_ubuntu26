#!/system/bin/sh
# Device-side root hardware collector for yudi (Xiaomi Pad 6 Max 14).
# Run: su -c sh /data/local/tmp/yudi_root_collect.sh
OUT=/data/local/tmp/yudi_dump
rm -rf $OUT
mkdir -p $OUT
d=$OUT

run() { name=$1; shift; "$@" > $d/$name.txt 2>&1; }

{
  echo "== cmdline =="; cat /proc/cmdline
  echo "== bootconfig =="; cat /proc/bootconfig
} > $d/01-cmdline-bootconfig.txt 2>&1

cat /proc/partitions > $d/02-partitions.txt 2>&1
for b in $(ls /dev/block/by-name); do printf "%-24s %s\n" "$b" "$(readlink -f /dev/block/by-name/$b)"; done > $d/03-by-name.txt 2>&1

{
  echo "== input devices =="; cat /proc/bus/input/devices
  echo "== getevent -pl =="; getevent -pl
} > $d/04-input.txt 2>&1

{
  echo "== drm =="; ls -l /sys/class/drm
  for c in /sys/class/drm/card0-DSI-1 /sys/class/drm/card0-DP-1; do
    echo "--- $c"; cat $c/status 2>&1; cat $c/modes 2>&1; cat $c/enabled 2>&1
  done
  echo "== edid =="; od -A x -t x1z /sys/class/drm/card0-DSI-1/edid 2>&1 | head -40
  echo "== backlight =="; for b in /sys/class/backlight/*; do echo "-- $b"; cat $b/max_brightness $b/brightness 2>&1; ls $b/..; done
  echo "== panel misc =="; find /sys -maxdepth 4 -name '*panel*' 2>/dev/null | head -40
} > $d/05-display.txt 2>&1

{
  echo "== i2c devices =="
  for x in /sys/bus/i2c/devices/*; do
    echo "-- $x"
    cat $x/name 2>&1
    cat $x/of_node/compatible 2>&1 | tr '\0' '\n'
  done
  echo "== spi =="
  for x in /sys/bus/spi/devices/*; do echo "-- $x"; cat $x/name 2>&1; cat $x/of_node/compatible 2>&1 | tr '\0' ' '; echo; done
  echo "== spmi =="; ls /sys/bus/spmi/devices
  echo "== slim =="; ls /sys/bus/slimbus/devices
} > $d/06-i2c-spi.txt 2>&1

{
  echo "== kgsl =="; cat /sys/class/kgsl/kgsl-3d0/gpu_model 2>&1
  cat /sys/class/kgsl/kgsl-3d0/gpu_available_frequencies 2>&1
  cat /sys/class/kgsl/kgsl-3d0/gpu_available_governors 2>&1
  cat /sys/class/kgsl/kgsl-3d0/devfreq/available_frequencies 2>&1
  echo "== devfreq =="; ls /sys/class/devfreq
} > $d/07-gpu.txt 2>&1

{
  echo "== power_supply =="
  for p in /sys/class/power_supply/*; do echo "=== $p"; cat $p/uevent 2>&1; done
  echo "== charger =="; ls /sys/class/qcom-battery 2>&1; cat /sys/class/qcom-battery/* 2>&1 | head -80
} > $d/08-power.txt 2>&1

{
  echo "== ufs =="; cat /sys/block/sda/device/model /sys/block/sda/device/vendor /sys/block/sda/device/rev /sys/block/sda/size 2>&1
  echo "== ufshc =="; ls /sys/devices/platform/soc/*ufshc* 2>&1
  echo "== net =="; for n in /sys/class/net/*; do echo "-- $n"; cat $n/address 2>&1; readlink -f $n/device 2>&1; done
} > $d/09-storage-net.txt 2>&1

{
  echo "== firmware list =="; ls -l /vendor/firmware 2>&1; ls -l /vendor/firmware_mnt/image 2>&1
  echo "== modules =="; cat /vendor/lib/modules/modules.load 2>&1
} > $d/10-firmware-modules.txt 2>&1

cp /proc/config.gz $d/kernel-config.gz 2>/dev/null
zcat /proc/config.gz > $d/11-kernel-config.txt 2>/dev/null

{
  echo "== devinfo =="; ls /proc/devinfo 2>&1; for f in /proc/devinfo/*; do echo "-- $f"; cat $f 2>&1; echo; done
  echo "== hardwareinfo dt =="; ls /proc/device-tree/soc/*hardware* 2>&1
} > $d/12-devinfo.txt 2>&1

dmesg > $d/13-dmesg.txt 2>&1
logcat -d -b all > $d/14-logcat.txt 2>&1

{
  echo "== audio =="; cat /proc/asound/cards 2>&1; ls /sys/class/sound 2>&1
  echo "== sound card0 =="; ls /sys/class/sound/card0 2>&1; cat /sys/class/sound/card0/id 2>&1
} > $d/15-audio.txt 2>&1

{
  echo "== usb =="; ls /sys/class/typec 2>&1; cat /sys/class/typec/*/uevent 2>&1; ls /sys/class/udc 2>&1
  echo "== extcon =="; ls /sys/class/extcon 2>&1
} > $d/16-usb.txt 2>&1

tar -czf $d/device-tree.tar.gz -C /proc device-tree 2>/dev/null
chmod -R 755 $d
echo DONE
