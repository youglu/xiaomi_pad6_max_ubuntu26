#!/usr/bin/env python3
"""从 stock vendor_boot.img 拆出 DTB 段里的所有 FDT，并从 dtbo.img 拆出各 overlay 条目。

用法: extract-abl-dtbs.py <vendor_boot.img> <dtbo.img> <输出目录>

输出:
  <输出目录>/dtbs/dtb-NN.dtb      vendor_boot DTB 段里的基础平台 DTB
  <输出目录>/overlays/entry-NN.dtb  dtbo 分区里的 overlay 条目
"""

import os
import struct
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"
DTBO_MAGIC = 0xD7B7AB1E
DTB_OFF = 0x14F2000
DTB_SIZE = 6443441


def split_vendor_boot(src, out_dir):
    with open(src, "rb") as f:
        f.seek(DTB_OFF)
        region = f.read(DTB_SIZE)
    os.makedirs(out_dir, exist_ok=True)
    n, i = 0, 0
    while i < len(region) - 8:
        if region[i:i + 4] != FDT_MAGIC:
            i += 4
            continue
        total = struct.unpack(">I", region[i + 4:i + 8])[0]
        if not (16 < total <= len(region) - i):
            i += 4
            continue
        n += 1
        path = os.path.join(out_dir, f"dtb-{n:02d}.dtb")
        with open(path, "wb") as o:
            o.write(region[i:i + total])
        print(f"  {path}  offset={DTB_OFF + i:#x} size={total}")
        i += (total + 3) & ~3
    return n


def split_dtbo(src, out_dir):
    with open(src, "rb") as f:
        data = f.read()
    # 厂商镜像整个 dtbo 头部与条目都是大端
    total_size, header_size, entry_size, count, entries_off, page_size, ver = \
        struct.unpack(">7I", data[4:32])
    print(f"  dtbo: total={total_size} header={header_size} entry_size={entry_size} "
          f"count={count} entries_off={entries_off} page_size={page_size} ver={ver}")
    os.makedirs(out_dir, exist_ok=True)
    for k in range(count):
        base = entries_off + k * entry_size
        dt_size, dt_off, dt_id, dt_rev = struct.unpack(">4I", data[base:base + 16])
        blob = data[dt_off:dt_off + dt_size]
        if blob[:4] != FDT_MAGIC:
            print(f"  entry {k}: 跳过，magic 不符")
            continue
        path = os.path.join(out_dir, f"entry.{k}")
        with open(path, "wb") as o:
            o.write(blob)
        print(f"  {path}  offset={dt_off:#x} size={dt_size} id={dt_id:#x} rev={dt_rev:#x}")
    return count


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    vendor_boot, dtbo, out = sys.argv[1:4]
    print("== vendor_boot DTB 段:")
    n_base = split_vendor_boot(vendor_boot, os.path.join(out, "dtbs"))
    print(f"  共 {n_base} 个基础 DTB")
    print("== dtbo 分区:")
    n_ov = split_dtbo(dtbo, os.path.join(out, "overlays"))
    print(f"  共 {n_ov} 个 overlay 条目")


if __name__ == "__main__":
    main()
