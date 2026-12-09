#!/bin/bash
# 模拟 ABL：把 stock dtbo 的每个 overlay 都套到注入了 sink 的主线 DTB 上。
# 任一 overlay 套用失败，ABL 都可能拒绝启动，所以要求全部通过。
set -u

SRC=/opt/src/linux-sm8450-liuqin
FDTOVERLAY=$SRC/scripts/dtc/fdtoverlay
DTC=$SRC/scripts/dtc/dtc
BASE=/opt/work/yudi-abl/input.dtb
OVL_DIR=/opt/work/yudi-abl/overlays
TMP=/opt/work/yudi-abl/apply-check.dtb

ok=0
fail=0
for f in "$OVL_DIR"/entry.*; do
	case $f in
	*.dtb) continue ;;   # 跳过早期命名的旧文件
	esac
	if "$FDTOVERLAY" -i "$BASE" -o "$TMP" "$f" >/tmp/fdtoverlay.log 2>&1; then
		ok=$((ok + 1))
	else
		fail=$((fail + 1))
		echo "FAIL $(basename "$f")"
		head -3 /tmp/fdtoverlay.log | sed 's/^/    /'
	fi
done
echo "overlay 套用结果: 成功 $ok / 失败 $fail"

echo "== 包内 DTB 校验"
dd if=/mnt/d/mobile_flush/xiaomipad6max/ubuntu/output/boot/boot-yudi-v2-sink.img \
	bs=1 skip=17821696 count=219879 status=none of=/opt/work/yudi-abl/img-dtb.dtb
"$DTC" -I dtb -O dts /opt/work/yudi-abl/img-dtb.dtb 2>/dev/null | grep -E 'qcom,board-id|qcom,msm-id|xiaomi,miboard-id|-abl-overlay-sink|^	model' | head -8
