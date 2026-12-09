#!/usr/bin/env python3
"""Decode the stock vendor_boot vendor_ramdisk (LZ4 legacy frame) manually.

Legacy frame layout: magic 0x184C2102, then repeated [u32 block_len][raw lz4 block].
The uncompressed size is not stored, so lz4.block.decompress is retried with
decreasing sizes until one succeeds.
"""
import io
import struct
import subprocess
import sys

IMG = ("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/"
       "yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img")

data = open(IMG, "rb").read()
print("bytes at 4096:", data[4096:4112].hex())

try:
    import lz4.block as lz4b
except ImportError:
    print("no python lz4, installing")
    subprocess.run([sys.executable, "-m", "pip", "install", "--break-system-packages", "-q", "lz4"], check=True)
    import lz4.block as lz4b

off = 4096
magic = data[off:off + 4]
print("magic:", magic.hex())
off += 4
out = b""
while off + 4 <= len(data):
    (blen,) = struct.unpack("<I", data[off:off + 4])
    if blen == 0 or blen > 8 * 1024 * 1024:
        print(f"stop at offset {off}, block len {blen}")
        break
    block = data[off + 4:off + 4 + blen]
    if len(block) != blen:
        print("truncated block")
        break
    chunk = None
    for size in range(4 * 1024 * 1024, 64, -64):
        try:
            chunk = lz4b.decompress(block, uncompressed_size=size)
            break
        except Exception:
            continue
    if chunk is None:
        print(f"failed to inflate block at {off} (len {blen})")
        break
    out += chunk
    off += 4 + blen

print("decompressed:", len(out))
open("/opt/tools/stock-vendor-ramdisk.cpio", "wb").write(out)
print(subprocess.run(["cpio", "-itv"], input=out, capture_output=True).stdout.decode()[:1500])
