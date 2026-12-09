#!/bin/bash
# 把诊断 overlay 套到 stock capep dtb-03 上，并校验关键属性没有丢失。
#
# 用法:
#   scripts/mk-diag-boot.sh [dtb-only|verify-only]
#
# 输入（环境变量可覆盖）：
#   BASE_DTB     基础 DTB，默认 yudi-abl/dtbs/dtb-03.dtb
#   OVERLAY      overlay DTS，默认 scripts/yudi-diag-overlay.dts
#   OUT_DTB      输出 DTB，默认 output/boot/dtb-03-diag.dtb
#   FB_W / FB_H  宽高（默认 1800 / 2880）
#
# 输出：
#   $OUT_DTB  合并后的 DTB
#   校验通过打印 "diag dtb OK"，否则非零退出。
#
# 不打包 boot.img —— 那是 WSL2 侧 mkbootimg 的活，本脚本只负责 DTB。
set -euo pipefail

ROOT=${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}
BASE_DTB=${BASE_DTB:-$ROOT/yudi-abl/dtbs/dtb-03.dtb}
OVERLAY=${OVERLAY:-$ROOT/scripts/yudi-diag-overlay.dts}
OUT_DTB=${OUT_DTB:-$ROOT/output/boot/dtb-03-diag.dtb}
OUT_OVERLAY=${OUT_OVERLAY:-$ROOT/output/boot/yudi-diag.dtbo}
FB_W=${FB_W:-1800}
FB_H=${FB_H:-2880}

case "${1:-dtb}" in
  dtb)
    if [ ! -f "$BASE_DTB" ]; then
      echo "error: base DTB not found: $BASE_DTB" >&2
      exit 1
    fi
    mkdir -p "$(dirname "$OUT_DTB")" "$(dirname "$OUT_OVERLAY")"

    # dtc 不支持 -D，几何参数需要覆盖时先 sed 生成临时副本
    src="$OVERLAY"
    if [ "$FB_W" != 1800 ] || [ "$FB_H" != 2880 ]; then
      src="$OUT_OVERLAY.dts"
      sed -e "s/width = <1800>/width = <$FB_W>/" \
          -e "s/height = <2880>/height = <$FB_H>/" \
          -e "s/stride = <(1800 \* 4)>/stride = <($FB_W * 4)>/" \
          "$OVERLAY" > "$src"
      echo "geometry overridden -> ${FB_W}x${FB_H} ($src)"
    fi

    dtc -@ -I dts -O dtb -o "$OUT_OVERLAY" "$src"
    echo "overlay compiled: $OUT_OVERLAY"

    fdtoverlay -i "$BASE_DTB" -o "$OUT_DTB" "$OUT_OVERLAY"
    echo "diag dtb assembled: $OUT_DTB"
    ;;
  verify-only)
    ;;
  *)
    echo "usage: $0 [dtb|verify-only]" >&2
    exit 1
    ;;
esac

# --- 校验：合并后的 DTB 必须包含我们注入的所有属性 ---
# 注意：不能用 `echo "$DTS" | grep -q`，grep -q 命中即退出会让 echo 收到
# SIGPIPE，在 pipefail 下整条管道被判为失败，产生假阴性。落盘再 grep。
TMP_DTS=$(mktemp)
trap 'rm -f "$TMP_DTS"' EXIT
dtc -I dtb -O dts "$OUT_DTB" 2>/dev/null > "$TMP_DTS" || true

fail=0
for required in \
    'compatible = "simple-framebuffer";' \
    "reg = <0x00 0xb8000000 0x00 0x$(printf '%x' "$((0x2b00000))")>;" \
    "width = <0x$(printf '%x' "$FB_W")>;" \
    "height = <0x$(printf '%x' "$FB_H")>;" \
    "stride = <0x$(printf '%x' "$((FB_W * 4))")>;" \
    'format = "a8r8g8b8";' \
    'earlycon=simplefb keep_bootcon' \
    'console=drm_log console=tty0' \
    'initcall_blacklist=simplefb_driver_init' \
    'initcall_debug ignore_loglevel loglevel=8' \
    'panic=0 panic_on_oops=1' \
    'softlockup_panic=1' \
    'watchdog_thresh=5' \
    ; do
    if ! grep -qF "$required" "$TMP_DTS"; then
      echo "MISSING: $required" >&2
      fail=1
    fi
done

# /chosen 必须有 #address-cells / #size-cells / ranges，否则 simplefb 解析 reg 失败
chosen=$(awk '/^\tchosen \{/,/^\t\};/' "$TMP_DTS")
for req in '#address-cells = <0x02>;' '#size-cells = <0x02>;' 'ranges;'; do
    if ! grep -qF "$req" <<<"$chosen"; then
      echo "MISSING in /chosen: $req" >&2
      fail=1
    fi
done

if [ "$fail" = 1 ]; then
    echo "diag dtb FAILED verification" >&2
    exit 1
fi

echo "diag dtb OK: $OUT_DTB ($(stat -c %s "$OUT_DTB") bytes)"
echo "  geometry: ${FB_W}x${FB_H}, stride=$((FB_W*4)), a8r8g8b8"
echo "  cmdline : $(grep -m1 'bootargs = ' "$TMP_DTS" | sed 's/^[[:space:]]*//' | cut -c1-140)"

# 导出 DT 里真正生效的 bootargs，供 boot 镜像组装使用。
# 内核读的是 /chosen/bootargs 而不是镜像头部，但两者必须一致（liuqin 的
# build-bootimg.sh 在此不一致时直接 fail），所以从产物里取，而不是各写一份。
CMDLINE_FILE="${OUT_DTB%.dtb}.cmdline"
grep -m1 'bootargs = ' "$TMP_DTS" \
    | sed 's/^[[:space:]]*bootargs = "//; s/";\{0,1\}$//' \
    > "$CMDLINE_FILE"
echo "  cmdline exported: $CMDLINE_FILE"
