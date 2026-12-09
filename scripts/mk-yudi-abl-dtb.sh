#!/bin/bash
# 把主线 yudi DTB 处理成 ABL 能接受的形态。
#
# ABL 在引导时会把它自己的 dtbo overlay 合到内核 DTB 上；overlay 里的
# __fixups__ 引用的是厂商 DTB 的 label，主线 DTB 没有这些节点会直接导致
# 合并失败并中止启动。liuqin 项目用 tools/lib/abl-symbols.py 解决：
# 把所有被引用的 label 映射到一个惰性 sink 节点，合并"成功但写空"。
#
# 本脚本：
#   1. 从原厂 vendor_boot 里切出 14 个基座 FDT（供提取 label 用）
#   2. 给主线 DTB 叠加 msm-id/board-id（ABL 识别用）
#   3. 调 abl-symbols.py 生成最终 DTB
#
# 用法: scripts/mk-yudi-abl-dtb.sh [输出路径]
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
K=$ROOT/linux-sm8450-yudi
SRC_DTB=${SRC_DTB:-$K/arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb}
VENDOR_BOOT=${VENDOR_BOOT:-/run/media/youg/diskE1/yudi_bl_backup/vendor_boot_a.img}
DTBO_DIR=${DTBO_DIR:-$ROOT/yudi-hardware/dtb/dtbo}
OUT=${1:-$ROOT/output/boot/yudi-abl.dtb}
TOOL=$ROOT/xiaomipad-6pro-mainline/tools/lib/abl-symbols.py
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

[ -r "$SRC_DTB" ] || { echo "error: $SRC_DTB 不存在，先 make qcom/sm8475-xiaomi-yudi.dtb" >&2; exit 1; }
[ -r "$VENDOR_BOOT" ] || { echo "error: $VENDOR_BOOT 不可读" >&2; exit 1; }

# 1. 切出基座 FDT
python3 - "$VENDOR_BOOT" "$WORK" <<'PY'
import struct, sys, pathlib
img = pathlib.Path(sys.argv[1]).read_bytes()
out = pathlib.Path(sys.argv[2])
i, n = 0, 0
while True:
    i = img.find(b'\xd0\x0d\xfe\xed', i)
    if i < 0:
        break
    total = struct.unpack_from('>I', img, i + 4)[0]
    if 0 < total < 4 << 20:
        (out / f'base-{n:02d}.dtb').write_bytes(img[i:i + total])
        n += 1
        i += total
    else:
        i += 4
print(f'extracted {n} base FDTs')
if n < 3:
    raise SystemExit('too few base FDTs found')
PY

# 2. 叠加 ABL 识别属性（值取自 yudi 运行时 DT：msm-id/board-id）
cat > "$WORK/identity.dts" <<'DTS'
/dts-v1/;
/plugin/;
/ {
	fragment@0 {
		target-path = "/";
		__overlay__ {
			qcom,msm-id = <531 0x10000 540 0x10000 530 0x10000>;
			qcom,board-id = <0x10008 0>;
		};
	};
};
DTS
dtc -@ -I dts -O dtb -o "$WORK/identity.dtbo" "$WORK/identity.dts" 2>/dev/null
fdtoverlay -i "$SRC_DTB" -o "$WORK/merged.dtb" "$WORK/identity.dtbo"

# 3. 收集 dtbo 的 fixup label，生成 sink
mkdir -p "$WORK/entries"
i=0
for f in "$DTBO_DIR"/dtbo-*.dtb; do
    cp "$f" "$WORK/entries/entry.$i"
    i=$((i + 1))
done
echo "dtbo entries: $i"

SINK_ARGS=()
for f in "$WORK"/base-*.dtb; do
    SINK_ARGS+=(--symbols-from-dtb "$f")
done

mkdir -p "$(dirname "$OUT")"
python3 "$TOOL" \
    --boot-dtb "$WORK/merged.dtb" \
    --overlay-dir "$WORK/entries" \
    "${SINK_ARGS[@]}" \
    --sink-phandle \
    --dtc /usr/bin/dtc \
    --output "$OUT"

echo "abl-ready dtb: $OUT ($(stat -c %s "$OUT") bytes)"
