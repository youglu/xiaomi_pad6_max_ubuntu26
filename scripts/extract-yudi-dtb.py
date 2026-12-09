#!/usr/bin/env python3
"""Extract DTB/DTBO/boot cmdline from yudi MIUI factory images (read-only, no fastboot).

Outputs into yudi-hardware/dtb/ and yudi-hardware/boot-image/.
Pure python, no external deps.
"""
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG_DIR = os.path.join(os.path.dirname(ROOT), 'yudi_images_mui14',
                       'yudi_images_V14.0.6.0.TMHCNXM_13.0', 'images')
OUT_DTB = os.path.join(ROOT, 'yudi-hardware', 'dtb')
OUT_BOOT = os.path.join(ROOT, 'yudi-hardware', 'boot-image')

FDT_MAGIC = 0xd00dfeed
DTBO_MAGIC = 0xd7b7ab1e


def be32(b, o):
    return struct.unpack_from('>I', b, o)[0]


def le32(b, o):
    return struct.unpack_from('<I', b, o)[0]


# ---------------------------------------------------------------- DTS printer
STRING_HINT = ('compatible', 'model', 'status', 'name', 'label', 'bootargs',
               'stdout-path', 'clock-output-names', 'regulator-name',
               'regulator-always-on', 'phandle', 'interrupt-names', 'pinctrl-names',
               'qcom,board-id', 'qcom,msm-id', 'qcom,pmic-id')

STRING_SUFFIX = ('-names', '-name', 'compatible', 'model', 'status', 'label',
                 'bootargs', 'stdout-path', '-type', '-mode', '-state',
                 'technology', '-supply', 'manufacturer')


def is_string_prop(name):
    return (name in STRING_HINT) or any(name.endswith(s) for s in STRING_SUFFIX)


def looks_like_strings(v):
    if not v:
        return False
    body = v.rstrip(b'\x00')
    if not body:
        return False
    parts = [p for p in body.split(b'\x00') if p]
    return bool(parts) and all(all(32 <= c < 127 for c in p) for p in parts)


def fmt_value(name, v):
    if not v:
        return '';
    if is_string_prop(name) and looks_like_strings(v):
        parts = [p.decode('ascii', 'replace') for p in v.rstrip(b'\x00').split(b'\x00')]
        parts = [p for p in parts if p]
        if len(parts) == 1:
            return '"%s"' % parts[0]
        return ', '.join('"%s"' % p for p in parts)
    if len(v) % 4 == 0:
        cells = struct.unpack('>%dI' % (len(v) // 4), v)
        return '<%s>' % ' '.join('0x%02x' % c if c < 0x100 else '0x%x' % c for c in cells)
    if looks_like_strings(v):
        return '"%s"' % v.rstrip(b'\x00').decode('ascii', 'replace')
    return '[%s]' % ' '.join('%02x' % c for c in v)


def dump_dts(data):
    if be32(data, 0) != FDT_MAGIC:
        raise ValueError('not a DTB')
    off_struct = be32(data, 8)
    off_strings = be32(data, 12)
    lines = ['/dts-v1/;', '']
    pos = off_struct
    depth = 0
    path = []
    while True:
        tok = be32(data, pos)
        pos += 4
        if tok == 1:  # FDT_BEGIN_NODE
            end = data.index(b'\x00', pos)
            name = data[pos:end].decode('ascii', 'replace') or '/'
            pos = (end + 4) & ~3
            lines.append('%s%s {' % ('\t' * depth, name))
            path.append(name)
            depth += 1
        elif tok == 2:  # FDT_END_NODE
            depth -= 1
            path.pop()
            lines.append('%s};' % ('\t' * depth))
            lines.append('')
        elif tok == 3:  # FDT_PROP
            ln = be32(data, pos)
            nameoff = be32(data, pos + 4)
            pos += 8
            pname = data[off_strings + nameoff:data.index(b'\x00', off_strings + nameoff)].decode()
            val = data[pos:pos + ln]
            pos = (pos + ln + 3) & ~3
            lines.append('%s%s = %s;' % ('\t' * depth, pname, fmt_value(pname, val)))
        elif tok == 4:  # FDT_NOP
            continue
        elif tok == 9:  # FDT_END
            break
        else:
            raise ValueError('bad token 0x%x at %d' % (tok, pos - 4))
    return '\n'.join(lines) + '\n'


def extract_dtbo(path, outdir):
    blob = open(path, 'rb').read()
    print('dtbo: magic=0x%08x total=%d' % (be32(blob, 0), len(blob)))
    if be32(blob, 0) != DTBO_MAGIC:
        print('  !! not a dtbo image format, dump raw')
        return []
    header_size = be32(blob, 8)
    entry_size = be32(blob, 12)
    entry_count = be32(blob, 16)
    entries_off = be32(blob, 20)
    page_size = be32(blob, 28)
    print('  header_size=%d entry_size=%d count=%d page_size=%d' %
          (header_size, entry_size, entry_count, page_size))
    os.makedirs(outdir, exist_ok=True)
    out = []
    for i in range(entry_count):
        base = entries_off + i * entry_size
        dt_size, dt_off, dt_id, dt_rev = struct.unpack_from('>IIII', blob, base)
        custom = struct.unpack_from('>IIII', blob, base + 16)
        if dt_size == 0 or dt_size > len(blob):
            continue
        dtb = blob[dt_off:dt_off + dt_size]
        fname = 'dtbo-%02d-id%d-rev%d.dtb' % (i, dt_id, dt_rev)
        fp = os.path.join(outdir, fname)
        open(fp, 'wb').write(dtb)
        try:
            dts = dump_dts(dtb)
            open(fp[:-4] + '.dts', 'w', encoding='utf-8').write(dts)
            compat = [ln for ln in dts.splitlines() if 'qcom,' in ln and 'compatible' in ln]
            print('  [%02d] %s size=%d id=%d rev=%d custom=%s' %
                  (i, fname, dt_size, dt_id, dt_rev, custom))
            for c in compat[:4]:
                print('        ' + c.strip())
        except Exception as e:
            print('  [%02d] %s parse failed: %s' % (i, fname, e))
        out.append(fp)
    return out


def extract_vendor_boot(path, outdir):
    blob = open(path, 'rb').read()
    os.makedirs(outdir, exist_ok=True)
    magic = blob[:8].decode('ascii', 'replace').rstrip('\x00')
    print('vendor_boot: magic=%r size=%d' % (magic, len(blob)))
    if not magic.startswith('VNDRBOOT'):
        return
    version = le32(blob, 8)
    page_size = le32(blob, 12)
    print('  version=%d page_size=%d' % (version, page_size))
    cmdline = blob[28:28 + 2048].rstrip(b'\x00').decode('ascii', 'replace')
    vendor_ramdisk_size = le32(blob, 24)
    header_size = le32(blob, 2096)
    dtb_size = le32(blob, 2100)
    dtb_addr = struct.unpack_from('<Q', blob, 2104)[0]
    if version >= 4:
        tbl_size = le32(blob, 2112)
        tbl_num = le32(blob, 2116)
        bootconfig_size = le32(blob, 2124)
        print('  ramdisk_table_size=%d entries=%d bootconfig_size=%d' %
              (tbl_size, tbl_num, bootconfig_size))
        hdr = header_size
    else:
        hdr = 2112
    open(os.path.join(outdir, 'vendor_boot_cmdline.txt'), 'w').write(cmdline + '\n')
    print('  vendor_ramdisk_size=%d dtb_size=%d dtb_addr=0x%x' %
          (vendor_ramdisk_size, dtb_size, dtb_addr))
    dtb_off = (hdr + vendor_ramdisk_size + page_size - 1) // page_size * page_size
    if dtb_size:
        dtb = blob[dtb_off:dtb_off + dtb_size]
        fp = os.path.join(outdir, 'vendor_boot_image.dtb')
        open(fp, 'wb').write(dtb)
        try:
            open(fp[:-4] + '.dts', 'w', encoding='utf-8').write(dump_dts(dtb))
            print('  dtb extracted: %s (%d bytes)' % (fp, dtb_size))
        except Exception as e:
            print('  dtb parse failed: %s' % e)


def extract_boot(path, outdir):
    blob = open(path, 'rb').read()
    os.makedirs(outdir, exist_ok=True)
    print('boot: magic=%r size=%d' % (blob[:8].decode('ascii', 'replace').rstrip('\x00'), len(blob)))
    if blob[:8] != b'ANDROID!':
        return
    kernel_size = le32(blob, 8)
    ramdisk_size = le32(blob, 16)
    header_version = le32(blob, 40)
    cmdline = (blob[64:64 + 512] + blob[608:608 + 1024]).rstrip(b'\x00').decode('ascii', 'replace')
    print('  header_version=%d kernel_size=%d ramdisk_size=%d' %
          (header_version, kernel_size, ramdisk_size))
    open(os.path.join(outdir, 'boot_cmdline.txt'), 'w').write(cmdline + '\n')
    print('  cmdline: %s' % cmdline)


def main():
    dtbo = os.path.join(IMG_DIR, 'dtbo.img')
    vboot = os.path.join(IMG_DIR, 'vendor_boot.img')
    boot = os.path.join(IMG_DIR, 'boot.img')
    if os.path.exists(dtbo):
        extract_dtbo(dtbo, os.path.join(OUT_DTB, 'dtbo'))
    if os.path.exists(vboot):
        extract_vendor_boot(vboot, os.path.join(OUT_DTB, 'vendor_boot'))
    if os.path.exists(boot):
        extract_boot(boot, OUT_BOOT)


if __name__ == '__main__':
    main()
