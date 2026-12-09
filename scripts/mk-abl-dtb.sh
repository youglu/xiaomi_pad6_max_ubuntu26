#!/bin/bash
# 生成供 ABL 使用的主线 DTB：
#   1) 把根身份属性逐字节镜像成 stock capep（dtb-03，ABL 已验证接受）
#   2) 注入 __symbols__ 并集 + sink，让 stock overlay / Gunyah RM DTBO 能套用
set -euo pipefail

SRC=/opt/src/linux-sm8450-liuqin
WS=/mnt/d/mobile_flush/xiaomipad6max/ubuntu
TOOLS=$WS/xiaomipad-6pro-mainline/tools/lib
WORK=/opt/work/yudi-abl
DTC=$SRC/scripts/dtc/dtc

"$DTC" -I dtb -O dtb -o "$WORK/mainline.dtb" \
	"$SRC/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb"

python3 "$TOOLS/abl-dtb-ids.py" \
	--boot-dtb "$WORK/mainline.dtb" \
	--stock-dtb "$WORK/dtbs/dtb-03.dtb" \
	--output "$WORK/mainline-stockids.dtb" \
	--dtc "$DTC"

set -- --boot-dtb "$WORK/mainline-stockids.dtb" --overlay-dir "$WORK/overlays"
for base in "$WORK"/dtbs/dtb-0[0-9].dtb; do
	set -- "$@" --symbols-from-dtb "$base"
done
python3 "$TOOLS/abl-symbols.py" "$@" --sink-phandle --dtc "$DTC" \
	--output "$WORK/input.dtb"

echo "== 结果根属性"
"$DTC" -I dtb -O dts "$WORK/input.dtb" 2>/dev/null | sed -n '1,14p'
