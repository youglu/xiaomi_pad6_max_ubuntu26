#!/bin/bash
# 读取显示相关 reserved-memory 节点的属性值
D=/mnt/d/mobile_flush/xiaomipad6max/ubuntu/yudi-hardware/device-tree/reserved-memory
for n in non_secure_display_region demura_heap_region global_sync_region; do
	echo "== $n"
	ls "$D/$n"
	for p in reg size alloc-ranges alignment; do
		if [ -e "$D/$n/$p" ]; then
			printf '  %-12s ' "$p"
			od -An -tx1 "$D/$n/$p" | tr -d '\n'
			echo
		fi
	done
done
