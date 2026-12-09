#!/usr/bin/env python3
"""把 vendor_boot 的 DTB 段（多个 FDT 拼接）拆成单个 DTB，并打印身份属性。

用法: split-dtbseg.py <dtbseg.dtb> <输出目录>
"""

import os
import struct
import subprocess
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"


def read_str(dtb, name):
    try:
        out = subprocess.run(
            ["dtc", "-I", "dtb", "-O", "dts", dtb],
            capture_output=True, check=True, text=True,
        ).stdout
    except Exception:
        return "?"
    for key in ("model", "compatible", "qcom,msm-id", "qcom,board-id"):
        pass
    return out


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    src, out_dir = sys.argv[1:3]
    blob = open(src, "rb").read()
    os.makedirs(out_dir, exist_ok=True)

    n, i, found = 0, 0, []
    while i < len(blob) - 8:
        if blob[i:i + 4] != FDT_MAGIC:
            i += 4
            continue
        total = struct.unpack(">I", blob[i + 4:i + 8])[0]
        if not (16 < total <= len(blob) - i):
            i += 4
            continue
        n += 1
        path = os.path.join(out_dir, f"dtb-{n:02d}.dtb")
        with open(path, "wb") as o:
            o.write(blob[i:i + total])
        found.append((n, i, total, path))
        i += (total + 3) & ~3

    print(f"共拆出 {n} 个基础 DTB (输入 {len(blob)} 字节)")
    for n, off, total, path in found:
        dts = subprocess.run(
            ["dtc", "-I", "dtb", "-O", "dts", path],
            capture_output=True, text=True,
        ).stdout
        model = comp = msmid = ""
        for line in dts.splitlines():
            s = line.strip()
            if s.startswith("model =") and not model:
                model = s.split("=", 1)[1].strip().rstrip(";")
            elif s.startswith("compatible =") and not comp:
                comp = s.split("=", 1)[1].strip().rstrip(";")
            elif s.startswith("qcom,msm-id") and not msmid:
                msmid = s.split("=", 1)[1].strip().rstrip(";")
        print(f"  #{n} off={off:#x} size={total} model={model} "
              f"compatible={comp} msm-id={msmid}")


if __name__ == "__main__":
    main()
