#!/bin/bash
# 对照实验：把 overlay 套到 stock capep 基础 DTB（dtb-03）上，看 entry.40 是否本来就套不上。
set -u
SRC=/opt/src/linux-sm8450-liuqin
FDTOVERLAY=$SRC/scripts/dtc/fdtoverlay
BASE=/opt/work/yudi-abl/dtbs/dtb-03.dtb
OVL_DIR=/opt/work/yudi-abl/overlays

ok=0
fail=0
for f in "$OVL_DIR"/entry.*; do
	case $f in *.dtb) continue ;; esac
	if "$FDTOVERLAY" -i "$BASE" -o /tmp/apply-capep.dtb "$f" >/tmp/fdtoverlay2.log 2>&1; then
		ok=$((ok + 1))
	else
		fail=$((fail + 1))
		printf 'FAIL %s: %s\n' "$(basename "$f")" "$(tail -1 /tmp/fdtoverlay2.log)"
	fi
done
echo "stock capep 结果: 成功 $ok / 失败 $fail"
