#!/system/bin/sh
# 阻止 Android OTA 覆盖/切换 slot：OTA 会写 inactive slot 并切 active，
# 那会破坏双系统的 boot_a，也切到一个 Android 无法启动的槽位。
# 每次开机执行一次；pm enable com.android.updater 可恢复。
MODDIR=${0%/*}
LOG="$MODDIR/ota-freeze.log"

until [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ]; do
	sleep 5
done

for pkg in ${YUDI_OTA_PACKAGES:-com.android.updater}; do
	printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$pkg" >>"$LOG" 2>/dev/null
	pm disable-user --user 0 "$pkg" >>"$LOG" 2>&1
done
