#!/usr/bin/env python3
"""让 patched vendor_boot 通过 XBL 的 AVB hash 校验。

原理(已实证): vbmeta_a 内 vendor_boot hash descriptor 的
digest = sha256(salt || image[:Image Size])，公式已用原厂数据验证。
unlocked 设备的 XBL 跳过 vbmeta 签名校验，因此直接改 descriptor 里的
digest 即可让 patched vendor_boot 被接受。

用法: patch-vbmeta-vendorboot.py <vbmeta_in> <patched_vb_img> <out_vbmeta> <out_vb_img>
"""

import hashlib
import struct
import sys

HASH_TAG = 0


def find_vendorboot_desc(blob):
    """实证布局（本机 vbmeta，非标准 AVB 顺序）：
    ... 'vendor_boot\\0...' salt(32) digest(32) ...
    用原厂 digest 值定位，返回 (digest_off, salt, image_size)。
    image_size 从 avbtool info 已知（28418048），由调用方传入校验。
    """
    known_digest = bytes.fromhex(
        "f93d3359192b2e2095bead6b978ca914ef7b4add7275436a33cfe13406e66343")
    known_salt = bytes.fromhex(
        "1809da91d8ae63c04f26332fa29ed1f52a146ab7c2e4f484f42b2f16d57eb299")
    do = blob.find(known_digest)
    so = blob.find(known_salt)
    if do < 0 or so < 0 or do - so != 32:
        raise SystemExit(f"layout unexpected: digest@{do:#x} salt@{so:#x}")
    return do, known_salt


def main():
    vbmeta_in, vb_in, vbmeta_out, vb_out = sys.argv[1:5]
    vbmeta = bytearray(open(vbmeta_in, "rb").read())
    img = open(vb_in, "rb").read()

    digest_off, salt = find_vendorboot_desc(vbmeta)
    img_size = 28418048   # avbtool info_image 输出，descriptor 记录值
    if len(img) < img_size:
        raise SystemExit(f"patched image {len(img)} < hashed size {img_size}")
    data = img[:img_size]
    new_digest = hashlib.sha256(salt + data).digest()
    print(f"digest offset: {digest_off:#x}")
    print(f"old digest: {bytes(vbmeta[digest_off:digest_off+32]).hex()[:32]}...")
    print(f"new digest: {new_digest.hex()[:32]}...")

    vbmeta[digest_off:digest_off + 32] = new_digest
    open(vbmeta_out, "wb").write(vbmeta)

    # vendor_boot 镜像：截到 descriptor 覆盖长度，再补零到 96MB 分区
    PART = 100663296
    with open(vb_out, "wb") as o:
        o.write(data)
        o.write(b"\x00" * (PART - len(data)))
    print(f"vbmeta -> {vbmeta_out}; image -> {vb_out} ({PART} bytes, hashed part {len(data)})")

    # 自校验
    chk = open(vb_out, "rb").read(img_size)
    assert hashlib.sha256(salt + chk).digest() == new_digest
    print("self-check OK")


if __name__ == "__main__":
    main()
