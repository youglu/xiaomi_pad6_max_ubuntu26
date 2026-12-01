#!/bin/bash
# 构建 Android 端 Magisk 模块 yudi_boot_ubuntu-<ver>.zip
#
# 模块内置两份完整 boot 镜像（Android 原厂 + Ubuntu），这样即使 Android
# 无法挂载 yudi-root 分区，也能完成切换与回滚。
#
# 用法:
#   scripts/build-magisk-module.sh
#   UB=<ubuntu-boot.img> AN=<android-boot.img> scripts/build-magisk-module.sh
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
SRC=$ROOT/device/android/yudi_boot_ubuntu
OUT=${OUT:-$ROOT/out}
UB=${UB:-$ROOT/../output/boot/boot-yudi-v84-btaddr.img}
AN=${AN:-/run/media/youg/diskE1/yudi_bl_backup/boot_a.img}
VER=$(sed -n 's/^version=//p' "$SRC/module.prop")

[ -f "$UB" ] || { echo "缺少 Ubuntu boot 镜像: $UB" >&2; exit 1; }
[ -f "$AN" ] || { echo "缺少 Android boot 镜像: $AN" >&2; exit 1; }

STAGE=$(mktemp -d)
mkdir -p "$STAGE/images/ubuntu" "$STAGE/images/android" "$STAGE/system/bin"
cp "$SRC/module.prop" "$SRC/action.sh" "$SRC/service.sh" "$STAGE/"
cp "$SRC/system/bin/boot-ubuntu" "$STAGE/system/bin/"
chmod 755 "$STAGE/action.sh" "$STAGE/service.sh" "$STAGE/system/bin/boot-ubuntu"

cp "$UB" "$STAGE/images/ubuntu/boot.img"
cp "$AN" "$STAGE/images/android/boot.img"
( cd "$STAGE/images/ubuntu" && sha256sum boot.img >SHA256SUMS )
( cd "$STAGE/images/android" && sha256sum boot.img >SHA256SUMS )

mkdir -p "$OUT"
ZIP=$OUT/yudi_boot_ubuntu-$VER.zip
python3 - "$STAGE" "$ZIP" <<'PY'
import pathlib, sys, zipfile
stage, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for p in sorted(stage.rglob("*")):
        if p.is_file():
            z.write(p, p.relative_to(stage).as_posix())
print(f"{out} ({out.stat().st_size} bytes)")
PY
