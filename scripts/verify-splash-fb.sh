#!/bin/bash
# yudi framebuffer 几何取证脚本 —— 在真机 Android 上运行，确认 ABL splash 的实际
# 地址/宽高/跨度/格式，供 scripts/yudi-diag-overlay.dts 与主线 DTS 校正。
#
# 用法:
#   adb shell "su -c 'sh /data/local/tmp/verify-splash-fb.sh'"
# 或（设备已 root 且 adb 有 root 权限）:
#   adb root && sh scripts/verify-splash-fb.sh
#
# 输出:
#   打印 framebuffer 的地址、大小、宽高、stride、像素格式（如能读取）。
#   若无法读取（/dev/mem 被禁或无权限），打印诊断建议。
#
# 证据来源优先级：
#   1. /sys/class/graphics/fb0/（高通 msm fbdev 暴露的接口，最可靠）
#   2. /proc/iomem（内核保留内存区域，地址可信）
#   3. dumpsys SurfaceFlinger（Android 显示栈，宽高可信）
#   4. /dev/mem 直接读取（需 STRICT_DEVMEM=n 或 root，风险最高）

set -euo pipefail

msg() { echo "[verify-splash-fb] $*"; }

# 检查 root
if [ "$(id -u)" != "0" ]; then
    msg "error: 需要 root 权限（su -c 或 adb root）"
    exit 1
fi

# --- 方法 1：/sys/class/graphics/fb0/（高通 fbdev）---
if [ -d /sys/class/graphics/fb0 ]; then
    msg "=== 方法 1: /sys/class/graphics/fb0/ ==="
    for f in virtual_size stride bits_per_pixel name; do
        [ -e /sys/class/graphics/fb0/$f ] && msg "  $f: $(cat /sys/class/graphics/fb0/$f)"
    done
    # 高通 fbdev 还有 format / color_format 等
    for f in format color_format pixformat; do
        [ -e /sys/class/graphics/fb0/$f ] && msg "  $f: $(cat /sys/class/graphics/fb0/$f)"
    done
fi

# --- 方法 2：/proc/iomem（保留内存）---
msg "=== 方法 2: /proc/iomem (splash_region) ==="
grep -iE "b8000000|splash|display|framebuffer" /proc/iomem | head -5

# --- 方法 3：dumpsys SurfaceFlinger（Android 显示栈）---
msg "=== 方法 3: dumpsys SurfaceFlinger (display info) ==="
dumpsys SurfaceFlinger 2>/dev/null | grep -iE "display|width|height|density" | head -10

# --- 方法 4：/dev/mem 直接读取（可选，风险高）---
# 高通 splash 通常在 0xb8000000，读取前 16 字节判断格式
if [ -e /dev/mem ]; then
    msg "=== 方法 4: /dev/mem @ 0xb8000000 (前 16 字节) ==="
    if dd if=/dev/mem bs=16 count=1 skip=$((0xb8000000)) 2>/dev/null | od -tx1 -N16; then
        msg "  （高通 splash 通常是 BGRA8888 = a8r8g8b8，前 4 字节应为非零像素）"
    else
        msg "  读取失败（可能 STRICT_DEVMEM=y 或权限不足）"
    fi
else
    msg "=== 方法 4: /dev/mem 不可用 ==="
fi

# --- 方法 5：运行时 DT 的 splash_region（最权威，但只有地址/大小）---
msg "=== 方法 5: /proc/device-tree/reserved-memory/splash_region ==="
if [ -d /proc/device-tree/reserved-memory/splash_region ]; then
    for f in reg size; do
        [ -e /proc/device-tree/reserved-memory/splash_region/$f ] && {
            msg "  $f: $(od -An -tx1 /proc/device-tree/reserved-memory/splash_region/$f | tr -d '\n')"
        }
    done
fi

msg "=== 完成 ==="
msg "请将上述输出发给移植项目，用于校正 simplefb 几何参数。"
