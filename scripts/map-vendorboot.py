#!/usr/bin/env python3
"""Walk the vendor_boot lz4 legacy stream and map the whole image layout."""
import struct

IMG = ("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/"
       "yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img")
d = open(IMG, "rb").read()

# 1. walk lz4 legacy blocks
off = 4096
blocks = []
while off + 4 <= len(d):
    (blen,) = struct.unpack("<I", d[off:off + 4])
    if blen == 0 or blen > 8 * 1024 * 1024 or off + 4 + blen > len(d):
        break
    blocks.append((off, blen))
    off += 4 + blen
print(f"lz4 blocks: {len(blocks)}")
for o, b in blocks[:6]:
    print(f"  @0x{o:x} len {b}")
if len(blocks) > 6:
    print("  ...")
print(f"stream end: 0x{off:x} ({off}), total compressed {off - 4096}")

# 2. what follows the stream?
end = (off + 4095) & ~4095
print(f"\nnext page-aligned: 0x{end:x}")

# 3. look for a DTB magic anywhere after the stream
pos = d.find(b"\xd0\x0d\xfe\xed")
print("first DTB magic at:", pos, f"(0x{pos:x})" if pos >= 0 else "")
if pos >= 0:
    (size,) = struct.unpack(">I", d[pos + 4:pos + 8])
    print(f"  declared dtb size: {size}")

# 4. bootconfig: last 2128 bytes before the AVB vbmeta block
avb0 = d.rfind(b"AVB0")
print(f"\nAVB0 at 0x{avb0:x}; region before it:")
print("  0x%x..0x%x hex: %s" % (avb0 - 64, avb0, d[avb0 - 64:avb0].hex()))

# 5. dump the words at the end of header again with meaning guesses
print("\nheader words 0x0000-0x0040:")
for o in range(0, 0x40, 4):
    (v,) = struct.unpack("<I", d[o:o + 4])
    print(f"  0x{o:02x}: 0x{v:08x} ({v})")
