#!/bin/bash
# 检查历史 initramfs 构建目录的内容
for d in /opt/work/verify /opt/work/verify2; do
	echo "== $d"
	ls "$d" 2>/dev/null
	file "$d/bin/busybox" 2>/dev/null | cut -c1-110
	printf '  模块数: '
	find "$d/lib/modules" -name '*.ko' 2>/dev/null | wc -l
done
echo "== 构建树中的 arm64 busybox 候选"
find /opt -maxdepth 3 -name 'busybox*' -size +100k 2>/dev/null | head -5
