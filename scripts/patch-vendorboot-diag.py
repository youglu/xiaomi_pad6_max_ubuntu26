#!/usr/bin/env python3
"""把诊断 DTB 注入 stock vendor_boot 的 DTB 段。

背景（2026-11-29）：三次 v2+boot-DTB 实验均为"Logo 常驻、earlycon 未注册"，
结合 11-26 结论（本机只接受 v4 boot；v4 boot 无 DTB 字段，DTB 必须由
vendor_boot 提供），推断 boot 分区 DTB 从未真正传给内核。改为注入
vendor_boot —— 这是 ABL 实际使用的 DTB 来源。

做法：vendor_boot 镜像的 DTB 段是多个 FDT 顺序拼接（本例 6 个，
capep 在 index 2）。diag DTB 比原 dtb-03 大 198 字节，无法原位替换，
故重排整个段：[dtb0, dtb1, diag, dtb3, dtb4, dtb5]，4 字节对齐连续存放，
段剩余空间清零。ABL 顺序扫描匹配 msm-id 0x213，命中 diag 即停。

用法: patch-vendorboot-diag.py <stock_vendor_boot.img> <diag.dtb> <out.img>
"""

import struct
import subprocess
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"


def parse_segment(blob):
    """按 split-dtbseg.py 的容错逻辑顺序解析 FDT 数组。"""
    out, i = [], 0
    while i < len(blob) - 8:
        if blob[i:i + 4] != FDT_MAGIC:
            i += 4
            continue
        total = struct.unpack(">I", blob[i + 4:i + 8])[0]
        if not (16 < total <= len(blob) - i):
            i += 4
            continue
        out.append((i, total))
        i += (total + 3) & ~3
    return out


def model_of(dtb_bytes):
    import tempfile, os
    f = tempfile.NamedTemporaryFile(suffix=".dtb", delete=False)
    f.write(dtb_bytes); f.close()
    try:
        dts = subprocess.run(["dtc", "-I", "dtb", "-O", "dts", f.name],
                             capture_output=True, text=True, timeout=60).stdout
    finally:
        os.unlink(f.name)
    for ln in dts.splitlines():
        s = ln.strip()
        if s.startswith("model ="):
            return s.split("=", 1)[1].strip().rstrip(";")
    return "?"


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    stock, diag_path, out_path = sys.argv[1:4]

    img = bytearray(open(stock, "rb").read())
    diag = open(diag_path, "rb").read()

    # 定位 DTB 段：扫描首个 FDT 作为段起点（小米布局 header 字段不可信）
    seg_start = img.find(FDT_MAGIC)
    if seg_start < 0:
        raise SystemExit("no FDT found in stock image")
    print(f"segment starts at {seg_start:#x}")

    # 段长：header offset 20 的 dtb_size（小米镜像此字段为 16MB 分配值）
    (dtb_size,) = struct.unpack("<I", bytes(img[20:24]))
    if not (0x100000 <= dtb_size <= 0x2000000):
        dtb_size = 16 * 1024 * 1024
    print(f"dtb_size field: {dtb_size:#x}")

    seg = bytes(img[seg_start:seg_start + dtb_size])
    fdts = parse_segment(seg)
    print(f"found {len(fdts)} FDTs")
    if len(fdts) != 6:
        raise SystemExit(f"expected 6 FDTs, got {len(fdts)} — abort")

    blobs = [seg[off:off + total] for off, total in fdts]
    for n, b in enumerate(blobs):
        print(f"  #{n} size={len(b)} model={model_of(b)}")

    # index 2 必须是 capep（SM8475, msm-id 0x213）
    m = model_of(blobs[2])
    if "CapeP" not in m:
        raise SystemExit(f"FDT #2 is not capep (model={m}) — abort")

    # 重排：#2 替换为 diag，其余顺序与内容不变
    new = bytearray()
    for n, b in enumerate(blobs):
        chunk = diag if n == 2 else b
        new += chunk
        pad = (-len(chunk)) & 3
        new += b"\x00" * pad
    if len(new) > dtb_size:
        raise SystemExit(f"rebuilt segment {len(new)} > {dtb_size}")

    # 写回：只覆盖 [seg_start, seg_start+len(new))。原数组之后有零 padding，
    # 再往后是厂商配置块（实测 ~2MB 非零，清零会破坏）。新数组比原数组大
    # 198 字节，溢入 padding 区即可；越过首个非零厂商数据则中止。
    old_end = seg_start + fdts[-1][0] + fdts[-1][1]  # 实际数组终点
    nz_off = old_end
    while nz_off < seg_start + dtb_size and img[nz_off] == 0:
        nz_off += 1
    if seg_start + len(new) > nz_off:
        raise SystemExit(f"new array overruns vendor data at {nz_off:#x} "
                         f"(end {seg_start + len(new):#x})")
    # 先清零整个旧数组区（含 FDT 间间隙），再写新数组；避免残留字节被
    # ABL 的 FDT 扫描误读。vendor 数据起点 nz_off 不动。
    img[seg_start:old_end] = b"\x00" * (old_end - seg_start)
    img[seg_start:seg_start + len(new)] = bytes(new)

    with open(out_path, "wb") as o:
        o.write(img)
    print(f"patched: {out_path} ({len(img)} bytes), segment {len(new)} bytes")

    # 验证：重新解析输出镜像
    check = open(out_path, "rb").read()
    fdts2 = parse_segment(check[seg_start:seg_start + dtb_size])
    assert len(fdts2) == 6, f"reparse got {len(fdts2)}"
    b2 = check[seg_start + fdts2[2][0]: seg_start + fdts2[2][0] + fdts2[2][1]]
    assert b2 == diag, "diag DTB bytes mismatch"
    dts = subprocess.run(["dtc", "-I", "dtb", "-O", "dts", "-"],
                         input=b2, capture_output=True).stdout.decode(errors="replace")
    assert "simple-framebuffer" in dts, "framebuffer node missing!"
    assert "earlycon=simplefb" in dts, "bootargs missing!"
    print("verify OK: 6 FDTs, #2 = diag with simple-framebuffer + earlycon bootargs")


if __name__ == "__main__":
    main()
