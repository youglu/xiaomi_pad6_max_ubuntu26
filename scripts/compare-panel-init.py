#!/usr/bin/env python3
"""比对厂商 DT 的 qcom,mdss-dsi-on-command / off-command 与主线面板驱动的初始化序列。

厂商格式（每命令 7 字节头 + payload）:
    [dtype, 0, 0, wait_ms, 0, 0, len] + payload[len]

驱动侧从 C 源码解析 mipi_dsi_dcs_write_seq_multi() 及其命名封装。
"""

import difflib
import os
import re
import sys

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DT_BASE = (os.path.join(_ROOT, "yudi-hardware/device-tree/soc") +
           "/qcom,mdss_mdp@ae00000/qcom,mdss_dsi_m80_42_02_0a_dsc_video/"
           "qcom,mdss-dsi-display-timings/timing@0")
DRV_DEFAULT = os.path.join(_ROOT, "linux-sm8450-yudi/drivers/gpu/drm/panel/panel-novatek-nt36532.c")

# MIPI DCS 常量（linux/include/video/mipi_display.h）
DCS = {
    "MIPI_DCS_NOP": 0x00,
    "MIPI_DCS_SOFT_RESET": 0x01,
    "MIPI_DCS_GET_POWER_MODE": 0x0a,
    "MIPI_DCS_SET_PARTIAL_ROWS": 0x12,
    "MIPI_DCS_SET_PARTIAL_COLUMNS": 0x13,
    "MIPI_DCS_SET_DISPLAY_ON": 0x29,
    "MIPI_DCS_SET_DISPLAY_OFF": 0x28,
    "MIPI_DCS_SET_COLUMN_ADDRESS": 0x2a,
    "MIPI_DCS_SET_PAGE_ADDRESS": 0x2b,
    "MIPI_DCS_SET_SCROLL_AREA": 0x33,
    "MIPI_DCS_SET_TEAR_OFF": 0x34,
    "MIPI_DCS_SET_TEAR_ON": 0x35,
    "MIPI_DCS_SET_ADDRESS_MODE": 0x36,
    "MIPI_DCS_SET_SCROLL_START": 0x37,
    "MIPI_DCS_EXIT_IDLE_MODE": 0x38,
    "MIPI_DCS_ENTER_IDLE_MODE": 0x39,
    "MIPI_DCS_SET_3D_CONTROL": 0x3d,
    "MIPI_DCS_GET_3D_CONTROL": 0x3f,
    "MIPI_DCS_SET_VSYNC_TIMING": 0x40,
    "MIPI_DCS_GET_SCANLINE": 0x45,
    "MIPI_DCS_SET_DISPLAY_BRIGHTNESS": 0x51,
    "MIPI_DCS_GET_DISPLAY_BRIGHTNESS": 0x52,
    "MIPI_DCS_WRITE_CONTROL_DISPLAY": 0x53,
    "MIPI_DCS_GET_CONTROL_DISPLAY": 0x54,
    "MIPI_DCS_SET_CABC_MIN_BRIGHTNESS": 0x5e,
    "MIPI_DSI_DCS_TEAR_MODE_VBLANK": 0,
}

# 命名封装 -> (cmd, 参数个数或固定 payload)
WRAPPERS = {
    "mipi_dsi_dcs_set_pixel_format_multi": (0x3a, 1),
    "mipi_dsi_dcs_set_display_brightness_multi": (0x51, 2),
    "mipi_dsi_dcs_exit_sleep_mode_multi": (0x11, 0),
    "mipi_dsi_dcs_enter_sleep_mode_multi": (0x10, 0),
    "mipi_dsi_dcs_set_display_on_multi": (0x29, 0),
    "mipi_dsi_dcs_set_display_off_multi": (0x28, 0),
    "mipi_dsi_dcs_set_tear_on_multi": (0x35, 1),
}


def parse_vendor(path):
    """返回 [(dtype, ack, wait_ms, payload), ...]

    头部 7 字节: dtype, last, vc, ack, wait_ms, flag, len
    """
    raw = open(path, "rb").read()
    out, i = [], 0
    while i < len(raw):
        if i + 7 > len(raw):
            raise SystemExit(f"{path}: 头部越界 offset={i} 剩余={len(raw)-i}")
        dtype, ack, wait, ln = raw[i], raw[i + 3], raw[i + 4], raw[i + 6]
        payload = raw[i + 7:i + 7 + ln]
        if len(payload) != ln:
            raise SystemExit(f"{path}: payload 越界 offset={i} len={ln}")
        out.append((dtype, ack, wait, payload))
        i += 7 + ln
    return out, len(raw)


def split_args(s):
    """按顶层逗号切分 C 函数实参"""
    args, depth, cur = [], 0, ""
    for ch in s:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            args.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        args.append(cur.strip())
    return args


def eval_token(tok):
    tok = tok.strip()
    if tok in DCS:
        return DCS[tok]
    if re.fullmatch(r"0x[0-9a-fA-F]+", tok):
        return int(tok, 16)
    if re.fullmatch(r"\d+", tok):
        return int(tok)
    raise KeyError(tok)


def parse_driver(path, func):
    src = open(path, encoding="utf-8").read()
    start = src.index(f"static int {func}(")
    end = src.index("\n}\n", start)
    body = src[start:end]

    seq = []          # (cmd, payload bytes, 备注)
    for m in re.finditer(r"(mipi_dsi_[a-z_]+)\s*\(", body):
        name = m.group(1)
        # 取到配对的右括号
        i, depth = m.end() - 1, 0
        while True:
            if body[i] == "(":
                depth += 1
            elif body[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        args = split_args(body[m.end():i])
        args = [a for a in args if a != "&dsi_ctx"]

        if name == "mipi_dsi_dcs_write_seq_multi":
            cmd = eval_token(args[0])
            payload = bytes(eval_token(a) & 0xff for a in args[1:])
            seq.append((cmd, payload, ""))
        elif name == "mipi_dsi_msleep":
            seq.append((None, b"", f"sleep {eval_token(args[0])}ms"))
        elif name in WRAPPERS:
            cmd, argc = WRAPPERS[name]
            vals = [eval_token(a) for a in args]
            if argc == 2 and len(vals) == 1:      # 16 位值拆成高/低字节
                vals = [vals[0] >> 8, vals[0] & 0xff]
            else:
                vals = [v & 0xff for v in vals]
            seq.append((cmd, bytes(vals), ""))
        else:
            seq.append((None, b"", f"未知调用 {name}"))
    return seq


def fmt(cmd, payload):
    if cmd is None:
        return "<delay>"
    return f"{cmd:02x} " + payload.hex(" ") if payload else f"{cmd:02x}"


def main():
    drv = sys.argv[1] if len(sys.argv) > 1 else DRV_DEFAULT

    for kind in ("on", "off"):
        path = f"{DT_BASE}/qcom,mdss-dsi-{kind}-command"
        vendor, size = parse_vendor(path)
        print(f"=== 厂商 {kind}-command: {size} 字节, {len(vendor)} 条命令")
        for dtype, ack, wait, payload in vendor:
            print(f"  {dtype:02x} ack={ack:02x} wait={wait:<3} {payload.hex(' ')}")

    vendor_on, _ = parse_vendor(f"{DT_BASE}/qcom,mdss-dsi-on-command")
    vseq = [(payload[0], payload[1:]) for _, _, _, payload in vendor_on]

    dseq_all = parse_driver(drv, "yudi_init_sequence")
    dseq = [(c, p) for c, p, note in dseq_all if c is not None]
    delays = [note for c, _, note in dseq_all if c is None]

    print(f"\n=== 驱动 yudi_init_sequence: {len(dseq)} 条命令, 延时 {delays}")
    print(f"厂商 {len(vseq)} 条 / 驱动 {len(dseq)} 条")

    sm = difflib.SequenceMatcher(a=[f"{c:02x} {p.hex()}" for c, p in vseq],
                                 b=[f"{c:02x} {p.hex()}" for c, p in dseq])
    same = sum(bl.size for bl in sm.get_matching_blocks())
    print(f"\n完全相同(按序匹配) {same} 条")

    print("\n=== 差异（厂商 -> 驱动）")
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag == "equal":
            continue
        print(f"[{tag}] 厂商[{i1}:{i2}] 驱动[{j1}:{j2}]")
        for k in range(i1, i2):
            print(f"    - 厂商 {fmt(*vseq[k])}")
        for k in range(j1, j2):
            print(f"    + 驱动 {fmt(*dseq[k])}")


if __name__ == "__main__":
    main()
