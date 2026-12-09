#!/usr/bin/env python3
"""Reverse engineer the Xiaomi vendor_boot header layout.

AOSP layouts for reference (vendor_boot):
  v3: magic, header_version, page_size, vendor_ramdisk_size,
      cmdline[2048], tags_addr, dtb_size, dtb_addr(u64)
  v4: v3 + vendor_ramdisk_table_size, table_entry_num, table_entry_size,
      bootconfig_size

The stock image does not match either, so this script maps every 4-byte word
that looks like a plausible size/offset and prints the region layout.
"""
import struct

IMG = ("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/"
       "yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img")

d = open(IMG, "rb").read()
print(f"file size: {len(d)} (0x{len(d):x})")
print("magic:", d[:8])

# 1. words in the header area that look like sizes (1 KB .. 16 MB)
print("\n== candidate size words (offset, value)")
for off in range(8, 2200, 4):
    (v,) = struct.unpack("<I", d[off:off + 4])
    if 1024 <= v <= 16 * 1024 * 1024:
        print(f"  0x{off:04x} = {v} (0x{v:x})")

# 2. printable strings in the header (cmdline region)
print("\n== strings in header")
start = None
for i in range(8, 2110):
    c = d[i]
    if 32 <= c < 127:
        if start is None:
            start = i
    else:
        if start is not None and i - start >= 6:
            print(f"  0x{start:04x}: {d[start:i].decode()}")
        start = None

# 3. tail layout: AVB footer / vbmeta
print("\n== tail")
print("  last 64 bytes:", d[-64:][:32].hex())
print("  AVBf at:", d.rfind(b"AVBf"))
print("  AVB0 at:", d.rfind(b"AVB0"))

# 4. where does the lz4 frame start / how long is it
print("\n== lz4")
lz = d.find(b"\x02\x21\x4c\x18")
print("  legacy magic at:", lz)
(blen,) = struct.unpack("<I", d[lz + 4:lz + 8])
print(f"  first block len: {blen}, payload ends at {lz + 8 + blen}")
print("  bytes after payload:", d[lz + 8 + blen:lz + 8 + blen + 32].hex())
