#!/usr/bin/env python3
"""Parse the active vendor panel node (m80_42_02_0a) from the runtime DT dump."""
import os
import struct

BASE = ("/mnt/d/mobile_flush/xiaomipad6max/ubuntu/yudi-hardware/device-tree/soc/"
        "qcom,mdss_mdp@ae00000/qcom,mdss_dsi_m80_42_02_0a_dsc_video")

WANT = [
    "qcom,mdss-dsi-panel-name", "qcom,mdss-dsi-panel-type",
    "qcom,mdss-dsi-panel-width", "qcom,mdss-dsi-panel-height",
    "qcom,mdss-dsi-h-front-porch", "qcom,mdss-dsi-h-back-porch",
    "qcom,mdss-dsi-h-pulse-width", "qcom,mdss-dsi-v-front-porch",
    "qcom,mdss-dsi-v-back-porch", "qcom,mdss-dsi-v-pulse-width",
    "qcom,mdss-dsi-panel-framerate", "qcom,mdss-dsi-panel-clockrate",
    "qcom,mdss-dsi-traffic-mode", "qcom,compression-mode",
    "qcom,mdss-dsc-slice-width", "qcom,mdss-dsc-slice-height",
    "qcom,mdss-dsc-bit-per-pixel", "qcom,mdss-dsi-t-clk-post",
    "qcom,mdss-dsi-t-clk-pre", "qcom,mdss-dsi-phy-voltage",
    "qcom,mdss-dsi-lane-0-state", "qcom,mdss-dsi-lane-1-state",
    "qcom,mdss-dsi-lane-2-state", "qcom,mdss-dsi-lane-3-state",
    "qcom,mdss-dsi-panel-orientation", "qcom,mdss-dsi-panel-hdr-enabled",
]


def show(path, indent=""):
    for prop in WANT:
        f = os.path.join(path, prop)
        if not os.path.exists(f):
            continue
        data = open(f, "rb").read()
        if prop.endswith(("name", "mode")):
            print(f"{indent}{prop} = {data.rstrip(chr(0).encode()).decode(errors='replace')}")
        else:
            vals = [struct.unpack(">I", data[i:i + 4])[0]
                    for i in range(0, len(data) - 3, 4)]
            print(f"{indent}{prop} = {vals}")


print("== panel node")
show(BASE)

timings = os.path.join(BASE, "qcom,mdss-dsi-display-timings")
if os.path.isdir(timings):
    for t in sorted(os.listdir(timings)):
        tp = os.path.join(timings, t)
        if os.path.isdir(tp):
            print(f"\n== {t}")
            show(tp, "  ")
