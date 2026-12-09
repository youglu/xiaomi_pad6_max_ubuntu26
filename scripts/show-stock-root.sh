#!/bin/bash
# 打印 stock 基础 DTB 的根节点属性（前 22 行）
SRC=/opt/src/linux-sm8450-liuqin
DTC=$SRC/scripts/dtc/dtc
for n in 01 02 03; do
	echo "== dtb-$n"
	"$DTC" -I dtb -O dts "/opt/work/yudi-abl/dtbs/dtb-$n.dtb" 2>/dev/null | sed -n '1,22p'
done
