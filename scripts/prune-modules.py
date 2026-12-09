#!/usr/bin/env python3
"""Move modules that the rescue image does not need into <stage>/pruned/."""
import os
import re
import shutil
import sys

stage = sys.argv[1]
keep = re.compile(
    r"msm\.ko$|drm\.ko$|drm_kms_helper|drm_display_helper|drm_client_lib|drm_exec"
    r"|drm_suballoc_helper|drm_ttm_helper|panel-novatek|backlight-ktz|hid-nanosic"
    r"|usb-typec|typec|ucsi|pmic-glink|qcom_qmi|qcom_pd_mapper|qcom-smd|qmp"
    r"|phy-|pinctrl-msm|pinctrl-sm8475|rpmh|qcom-rpmh|regulator|nvmem|smem"
    r"|cmd-db|llcc|interconnect|rpmsg|smp2p|smsm|glink|socinfo|qcom_edac"
    r"|dwc3|ufs|sdhci|i2c-qup|spi-geni|msm-geni|pmic_glink|auxiliary"
    r"|i2c-core|i2c-|spi-|qcom-|qnoc|icc-"
)

pruned = stage.rstrip("/") + "-pruned"
os.makedirs(pruned, exist_ok=True)

moved = 0
for root, _dirs, files in os.walk(os.path.join(stage, "lib/modules")):
    for name in files:
        if not name.endswith(".ko"):
            continue
        if keep.search(name):
            continue
        shutil.move(os.path.join(root, name), os.path.join(pruned, name))
        moved += 1

print(f"pruned {moved} modules")
