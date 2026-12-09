#!/usr/bin/env python3
"""在 dtbo 条目中找出与本机身份匹配的那一个（xiaomi,miboard-id == 0xb / board-id 0x10008）。

用法: find-yudi-dtbo.py <overlays 目录>
"""

import glob
import os
import struct
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"
WANTED = ("model", "compatible", "qcom,msm-id", "qcom,board-id",
          "xiaomi,miboard-id", "qcom,pmic-id")


def root_props(blob):
    (magic, totalsize, off_struct, off_strings, _, _, _, _, _, _) = \
        struct.unpack(">10I", blob[:40])
    pos, depth, props = off_struct, 0, {}

    def align4(x):
        return (x + 3) & ~3

    while pos + 4 <= totalsize:
        tok = struct.unpack(">I", blob[pos:pos + 4])[0]
        pos += 4
        if tok == 1:
            end = blob.index(b"\x00", pos)
            pos = align4(end + 1)
            depth += 1
        elif tok == 2:
            depth -= 1
        elif tok == 3:
            length, nameoff = struct.unpack(">II", blob[pos:pos + 8])
            pos += 8
            val = blob[pos:pos + length]
            pos = align4(pos + length)
            if depth == 1:
                end = blob.index(b"\x00", off_strings + nameoff)
                name = blob[off_strings + nameoff:end].decode("ascii", "replace")
                if name in WANTED:
                    props[name] = val
        elif tok == 4:
            continue
        else:
            break
    return props


def cells(val):
    return " ".join(f"{c:#x}" for c in struct.unpack(f">{len(val)//4}I", val))


def main():
    ovl_dir = sys.argv[1]
    matches = []
    for path in sorted(glob.glob(os.path.join(ovl_dir, "entry.*")),
                       key=lambda p: int(p.rsplit(".", 1)[1])):
        if path.endswith(".dtb"):
            continue
        blob = open(path, "rb").read()
        if blob[:4] != FDT_MAGIC:
            print(f"{os.path.basename(path)}: 非 FDT，跳过")
            continue
        props = root_props(blob)
        mid = props.get("xiaomi,miboard-id")
        bid = props.get("qcom,board-id")
        model = props.get("model", b"").rstrip(b"\x00").decode("utf-8", "replace")
        mid_txt = cells(mid) if mid else "-"
        bid_txt = cells(bid) if bid else "-"
        hit = (mid and struct.unpack(f">{len(mid)//4}I", mid)[0] == 0xb) or \
              (bid and struct.unpack(f">{len(bid)//4}I", bid)[0] == 0x10008)
        print(f"{os.path.basename(path):<10} model={model or '-':<42} "
              f"board-id=<{bid_txt}> miboard-id=<{mid_txt}>"
              f"{'   <== 匹配本机' if hit else ''}")
        if hit:
            matches.append(os.path.basename(path))
    print(f"\n匹配条目: {matches or '无'}")


if __name__ == "__main__":
    main()
