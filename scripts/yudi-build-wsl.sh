#!/bin/sh
# Build helper for yudi (Xiaomi Pad 6 Max 14) mainline kernel inside WSL2.
# Usage: sh /mnt/d/mobile_flush/xiaomipad6max/ubuntu/scripts/yudi-build-wsl.sh [dtb|kernel|modules|all]
set -e

SRC=${SRC:-/opt/src/linux-sm8450-liuqin}
OUT=${OUT:-/opt/out/yudi}
ARCH=arm64
CROSS=aarch64-linux-gnu-
JOBS=${JOBS:-4}

cd "$SRC"

case "${1:-dtb}" in
  dtb)
    make ARCH=$ARCH CROSS_COMPILE=$CROSS -j$JOBS qcom/sm8475-xiaomi-yudi.dtb
    mkdir -p "$OUT/dtb"
    cp arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dtb "$OUT/dtb/"
    echo "DTB -> $OUT/dtb/sm8475-xiaomi-yudi.dtb"
    ;;
  kernel)
    make ARCH=$ARCH CROSS_COMPILE=$CROSS -j$JOBS Image.gz
    mkdir -p "$OUT/kernel"
    cp arch/arm64/boot/Image.gz "$OUT/kernel/"
    echo "Kernel -> $OUT/kernel/Image.gz"
    ;;
  modules)
    make ARCH=$ARCH CROSS_COMPILE=$CROSS -j$JOBS modules
    ;;
  all)
    make ARCH=$ARCH CROSS_COMPILE=$CROSS -j$JOBS Image.gz dtbs modules
    ;;
  *)
    echo "usage: $0 [dtb|kernel|modules|all]"
    exit 1
    ;;
esac
