#!/usr/bin/env python3
"""Dump Android boot/vendor_boot v4 headers and look for AVB footers."""
import struct
import sys


def dump_boot(path):
    d = open(path, "rb").read()
    print(f"--- boot image: {path} ({len(d)} bytes)")
    print("magic:", d[:8])
    ks, rs, osv, hsz = struct.unpack("<IIII", d[8:24])
    hv = struct.unpack("<I", d[40:44])[0]
    cmd = d[44:44 + 1536].split(b"\x00")[0].decode(errors="replace")
    print(f"kernel={ks} ramdisk={rs} header_size={hsz} header_version={hv}")
    print("cmdline:", cmd[:120])
    # AVB footer is the last 64 bytes of the image
    tail = d[-64:]
    print("avb_footer_present:", tail[:4] == b"AVBf",
          "| avb0_magic_at_4096:", d[4096:4104] == b"AVB0" or d[0:4] == b"AVB0")


def dump_vendor_boot(path):
    d = open(path, "rb").read()
    print(f"--- vendor_boot: {path} ({len(d)} bytes)")
    print("magic:", d[:8])
    hv, page = struct.unpack("<II", d[8:16])
    vrs = struct.unpack("<I", d[16:20])[0]
    vcmd = d[20:20 + 2048].split(b"\x00")[0].decode(errors="replace")
    dtb_size = struct.unpack("<I", d[2072:2076])[0]
    tbl_size, entry_num, entry_size, bc_size = struct.unpack("<IIII", d[2084:2100])
    print(f"header_version={hv} page_size={page} vendor_ramdisk={vrs} dtb={dtb_size}")
    print(f"ramdisk_table={tbl_size} entries={entry_num} entry_size={entry_size} bootconfig={bc_size}")
    print("vendor_cmdline:", vcmd[:120])
    print("avb_footer_present:", d[-64:][:4] == b"AVBf")


if __name__ == "__main__":
    for p in sys.argv[1:]:
        if p.endswith("vendor_boot.img") or "vendor_boot" in p:
            dump_vendor_boot(p)
        else:
            dump_boot(p)
