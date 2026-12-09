#!/usr/bin/env python3
"""Minimal Android boot image header dump (v0..v4)."""
import struct
import sys

path = sys.argv[1]
d = open(path, "rb").read()
hv = struct.unpack("<I", d[40:44])[0]
print("magic:", d[:8])
if hv in (3, 4):
    ks, rs, osv, hsz = struct.unpack("<IIII", d[8:24])
    cmdline = d[44:44 + 1536].split(b"\x00")[0].decode(errors="replace")
    print("kernel_size:", ks, "ramdisk_size:", rs)
    print("header_version:", hv, "header_size:", hsz, "os_version:", hex(osv))
    print("cmdline:", cmdline)
    page = 4096
    print("kernel_offset:", page, "ramdisk_offset:", page + ((ks + page - 1) // page) * page)
else:
    ks = struct.unpack("<I", d[8:12])[0]
    rs = struct.unpack("<I", d[16:20])[0]
    page = struct.unpack("<I", d[36:40])[0]
    cmdline = d[64:576].split(b"\x00")[0].decode(errors="replace")
    print("kernel_size:", ks, "ramdisk_size:", rs, "page_size:", page)
    print("cmdline:", cmdline)
