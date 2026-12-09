#!/usr/bin/env python3
"""列出 Android vendor_boot 镜像 DTB 段里的所有 FDT。

用法: python3 list-vendorboot-dtbs.py <vendor_boot.img> [dtb_offset] [dtb_size]

FDT 按 4 字节对齐扫描（magic = d0 0d fe ed），逐个打印偏移、总长、
root 节点的 model / qcom,msm-id / qcom,board-id。
"""

import struct
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"
DEFAULT_OFF = 0x14F2000
DEFAULT_SIZE = 6443441


def root_props(blob, base):
    """从 FDT 中取出 root 节点感兴趣的属性，返回 (dict, 节点名列表)"""
    hdr = struct.unpack(">10I", blob[0:40])
    _, totalsize, off_struct, off_strings, _, _, _, _, _, _ = hdr
    pos = off_struct
    depth = 0
    props = {}
    node_names = []

    def align4(x):
        return (x + 3) & ~3

    while pos + 4 <= totalsize:
        tok = struct.unpack(">I", blob[pos:pos + 4])[0]
        pos += 4
        if tok == 1:  # FDT_BEGIN_NODE
            end = blob.index(b"\x00", pos)
            name = blob[pos:end].decode("utf-8", "replace")
            pos = align4(end + 1)
            depth += 1
            if depth <= 2:
                node_names.append((depth, name))
        elif tok == 2:  # FDT_END_NODE
            depth -= 1
        elif tok == 3:  # FDT_PROP
            length, nameoff = struct.unpack(">II", blob[pos:pos + 8])
            pos += 8
            val = blob[pos:pos + length]
            pos = align4(pos + length)
            if depth == 1:
                end = blob.index(b"\x00", off_strings + nameoff)
                pname = blob[off_strings + nameoff:end].decode("ascii", "replace")
                if pname.startswith(("model", "qcom,msm-id", "qcom,board-id",
                                     "qcom,pmic-id", "compatible")):
                    props[pname] = val
        elif tok == 4:  # FDT_NOP
            continue
        elif tok == 9:  # FDT_END
            break
        else:
            return props, node_names, f"未知 token {tok} @ {base + pos - 4:#x}"
    return props, node_names, None


def cells(val):
    return [f"{c:#x}" for c in struct.unpack(f">{len(val)//4}I", val)] if len(val) % 4 == 0 else ["?"]


def main():
    img_path = sys.argv[1]
    off = int(sys.argv[2], 0) if len(sys.argv) > 2 else DEFAULT_OFF
    size = int(sys.argv[3], 0) if len(sys.argv) > 3 else DEFAULT_SIZE

    with open(img_path, "rb") as f:
        f.seek(off)
        region = f.read(size)

    print(f"区段 {off:#x} .. {off + size:#x} ({size} 字节)")
    found = 0
    i = 0
    while i < len(region) - 4:
        if region[i:i + 4] != FDT_MAGIC:
            i += 4
            continue
        totalsize = struct.unpack(">I", region[i + 4:i + 8])[0]
        if not (16 < totalsize <= len(region) - i):
            i += 4
            continue
        blob = region[i:i + totalsize]
        props, nodes, err = root_props(blob, off + i)
        found += 1
        print(f"\n[{found}] 偏移 {off + i:#x} (区段内 +{i:#x}) 总长 {totalsize} B"
              + (f"  解析异常: {err}" if err else ""))
        model = props.get("model", b"").rstrip(b"\x00").decode("utf-8", "replace")
        print(f"    model      : {model}")
        for key in ("compatible", "qcom,msm-id", "qcom,board-id", "qcom,pmic-id"):
            if key in props:
                if key == "compatible":
                    txt = props[key].rstrip(b"\x00").replace(b"\x00", b" | ").decode()
                    print(f"    {key:<11}: {txt}")
                else:
                    print(f"    {key:<11}: <{' '.join(cells(props[key]))}>")
        i += (totalsize + 3) & ~3

    print(f"\n共 {found} 个 FDT")


if __name__ == "__main__":
    main()
