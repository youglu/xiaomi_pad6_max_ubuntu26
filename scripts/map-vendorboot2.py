#!/usr/bin/env python3
"""Precisely map the Xiaomi vendor_boot sections."""
import struct

IMG = ("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/"
       "yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img")
d = open(IMG, "rb").read()


def align(x, p=4096):
    return (x + p - 1) & ~(p - 1)


# 1. walk the lz4 legacy stream (magic occupies the first 4 bytes)
off = 4096 + 4
total = 0
blocks = 0
while off + 4 <= len(d):
    (blen,) = struct.unpack("<I", d[off:off + 4])
    if blen == 0 or blen > 8 * 1024 * 1024 or off + 4 + blen > len(d):
        break
    blocks += 1
    total += blen
    off += 4 + blen
print(f"lz4 blocks={blocks} compressed={total} stream=[0x1000..0x{off:x}] next=0x{align(off):x}")

# 2. validate the FDT found earlier
fdt = d.find(b"\xd0\x0d\xfe\xed")
if fdt >= 0:
    totalsize, off_struct, off_strings, off_rsv, version, last_comp = struct.unpack(
        ">IIIIII", d[fdt + 4:fdt + 28])
    print(f"FDT @0x{fdt:x}: totalsize={totalsize} version={version} "
          f"size_dt_struct={struct.unpack('>I', d[fdt+36:fdt+40])[0]}")
    print(f"  FDT ends at 0x{fdt + totalsize:x}, page-aligned 0x{align(fdt + totalsize):x}")

# 3. candidate fields in the header that match section boundaries
print("\nheader words vs sections:")
words = {}
for o in range(8, 0x900, 4):
    (v,) = struct.unpack("<I", d[o:o + 4])
    words[o] = v
for o, v in words.items():
    if v in (fdt, align(fdt), total, align(off), 480776, 16777216, 32768, 2128):
        print(f"  0x{o:03x} = {v} (0x{v:x})")

# 4. what sits between stream end and FDT
print(f"\nregion 0x{align(off):x}..0x{fdt:x} first bytes: {d[align(off):align(off)+32].hex()}")
print("gap size:", fdt - align(off))
