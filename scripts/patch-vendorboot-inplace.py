#!/usr/bin/env python3
"""将等长 diag DTB 原位写入 stock vendor_boot 的 capep 槽位。

stock vendor_boot DTB 段 = 14 个 FDT 字节级紧密连排（无任何间隙/尾部冗余），
capep 为 #2，偏移 0x15dcc04，长度 480,812。diag DTB 已补齐为等长且
total_size 改为 480,812，因此原位覆盖后，其后所有 FDT 的绝对偏移
与 bootconfig/AVB footer 全部保持不变。

用法: patch-vendorboot-inplace.py <stock.img> <diag.dtb> <out.img> [partition_size]
"""

import struct
import sys

FDT_MAGIC = b"\xd0\x0d\xfe\xed"
SEG_START = 0x14F2000
SEG_SIZE = 6443441
CAPEP_OFF = 0x15DCC04
CAPEP_SIZE = 480812


def enumerate_fdts(blob, start, size):
    out, i = [], start
    end = start + size
    while i + 8 <= end:
        if blob[i:i + 4] != FDT_MAGIC:
            raise SystemExit(f"no FDT magic at {i:#x}")
        total, = struct.unpack_from(">I", blob, i + 4)
        if total <= 16 or i + total > end:
            raise SystemExit(f"bad FDT size {total} at {i:#x}")
        out.append((i, total))
        i += total
    if i != end:
        raise SystemExit(f"FDT array ends at {i:#x}, expected {end:#x}")
    return out


def main():
    stock, diag_path, out_path = sys.argv[1:4]
    part_size = int(sys.argv[4]) if len(sys.argv) > 4 else 100663296

    img = bytearray(open(stock, "rb").read())
    diag = open(diag_path, "rb").read()
    if len(diag) != CAPEP_SIZE:
        raise SystemExit(f"diag size {len(diag)} != capep slot {CAPEP_SIZE}")

    # 写前验证：stock 段内 14 个 FDT 连续，且 #2 在 capep 偏移
    fdts = enumerate_fdts(img, SEG_START, SEG_SIZE)
    print(f"stock: {len(fdts)} FDTs, contiguous")
    if len(fdts) != 14 or fdts[2][0] != CAPEP_OFF or fdts[2][1] != CAPEP_SIZE:
        raise SystemExit("capep slot position/size mismatch")

    # 原位覆盖
    img[CAPEP_OFF:CAPEP_OFF + CAPEP_SIZE] = diag

    # 写后验证：仍是 14 个 FDT、偏移全不变、#2 含 framebuffer
    fdts2 = enumerate_fdts(img, SEG_START, SEG_SIZE)
    assert fdts2 == fdts, "FDT offsets changed!"
    print(f"after: {len(fdts2)} FDTs, all offsets unchanged")

    b2 = bytes(img[CAPEP_OFF:CAPEP_OFF + CAPEP_SIZE])
    assert b"simple-framebuffer" in b2, "framebuffer node missing"
    assert b"earlycon=simplefb" in b2, "bootargs missing"

    # 补齐到分区大小
    if len(img) != part_size:
        img = img[:part_size] + b"\x00" * max(0, part_size - len(img))
    open(out_path, "wb").write(img)
    print(f"written {out_path} ({len(img)} bytes)")

    # 其余 FDT 内容逐字节未变
    stock_bytes = open(stock, "rb").read()
    changed = [n for n, (off, tot)
               in enumerate(fdts) if n != 2
               and bytes(img[off:off + tot]) != stock_bytes[off:off + tot]]
    print("other FDTs modified:", changed or "none")


if __name__ == "__main__":
    main()
