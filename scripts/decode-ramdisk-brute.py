#!/usr/bin/env python3
"""Brute-force decode the LZ4 legacy block inside the stock vendor_boot.

The first block's compressed length (2,273,592) is known; the decompressed
length is not stored, so python-lz4 is retried with sizes stepping down by 4 KiB.
"""
import subprocess
import sys

IMG = ("/mnt/d/mobile_flush/xiaomipad6max/yudi_images_mui14/"
       "yudi_images_V14.0.6.0.TMHCNXM_13.0/images/vendor_boot.img")

try:
    import lz4.block as lz4b
except ImportError:
    subprocess.run([sys.executable, "-m", "pip", "install", "--break-system-packages",
                    "-q", "lz4"], check=True)
    import lz4.block as lz4b

d = open(IMG, "rb").read()
start = 4096
(blen,) = __import__("struct").unpack("<I", d[start + 4:start + 8])
block = d[start + 8:start + 8 + blen]
print(f"compressed block: {blen} bytes")

best = None
for size in range(8 * 1024 * 1024, 32 * 1024, -4096):
    try:
        out = lz4b.decompress(block, uncompressed_size=size)
        best = (size, out)
        break
    except Exception:
        continue

if best is None:
    print("decode failed for all sizes")
    sys.exit(1)

size, out = best
print(f"decoded {len(out)} bytes (buffer {size})")
open("/opt/tools/stock-vendor-ramdisk.cpio", "wb").write(out)
print(subprocess.run(["cpio", "-itv"], input=out, capture_output=True).stdout.decode()[:1200])
