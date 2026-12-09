#!/usr/bin/env python3
"""构建与 stock capep DTB 等长的诊断 DTB（用于 vendor_boot 原位替换）。

背景（2026-11-29）：
  - v4 boot 无 DTB 字段，内核拿到的是 ABL 从 vendor_boot DTB 段选出的
    capep 基座 DTB（+dtbo-40）。该 DT 没有 /chosen/framebuffer，
    所以 earlycon=simplefb 永远无法注册 —— 这是"Logo 常驻无文字"的真因。
  - vendor_boot 的 DTB 段是 14 个 FDT 字节级紧密连排、段尾零冗余，
    capep 是 #2，长度 480,812 字节。diag 若变长就必须整体平移并改动
    段长，会连带动 bootconfig/AVB footer 偏移。因此改为"等长原位替换"。
  - 腾空间：删除 dcc_v2 下的 link_list_0/1（纯调试寄存器列表，约 13KB，
    dtbo-40 未按 phandle 引用）。

用法: build-capep-diag.py <capep.dts> <out.dtb> <target_size>
"""

import re
import subprocess
import sys

BOOTARGS = (
    "earlycon=simplefb keep_bootcon console=drm_log loglevel=8 "
    "ignore_loglevel initcall_debug initcall_blacklist=simplefb_driver_init "
    "clk_ignore_unused pd_ignore_unused panic=0 softlockup_panic=1 "
    "hung_task_panic=1 watchdog_thresh=5 nokaslr kpti=0"
)

FRAMEBUFFER = """\t\tframebuffer@b8000000 {
\t\t\tcompatible = "simple-framebuffer";
\t\t\treg = <0x00 0xb8000000 0x00 0x2b00000>;
\t\t\twidth = <0xb40>;
\t\t\theight = <0x708>;
\t\t\tstride = <0x2d00>;
\t\t\tformat = "a8r8g8b8";
\t\t};
"""


def remove_block(lines, header_pattern):
    """删除以 header_pattern 开头、按花括号配对的整个节点块。"""
    out = []
    i = 0
    removed = 0
    while i < len(lines):
        if re.search(header_pattern, lines[i]):
            indent = len(lines[i]) - len(lines[i].lstrip("\t"))
            depth = 0
            j = i
            while j < len(lines):
                depth += lines[j].count("{") - lines[j].count("}")
                if depth == 0 and j > i:
                    break
                j += 1
            # 连同可能的结尾 "};" 一起跳过
            i = j + 1
            removed += 1
            continue
        out.append(lines[i])
        i += 1
    return out, removed


def main():
    src, out, target = sys.argv[1], sys.argv[2], int(sys.argv[3])
    text = open(src).read()
    lines = text.splitlines(keepends=True)

    # 1) 删除调试用的 link_list 节点
    lines, n = remove_block(lines, r"^\s+link_list_\d+ \{")
    print(f"removed {n} link_list node(s)")

    text = "".join(lines)

    # 1b) 把 splash 区标记为 no-map，使其从 System RAM 移除
    #     （arm64 __ioremap_caller/memremap 拒绝映射 System RAM；
    #       厂商 splash_region 没有 no-map，故另加一个 no-map 节点覆盖同范围）
    rm_re = re.compile(r"(\treserved-memory \{\n)")
    m_rm = rm_re.search(text)
    if not m_rm:
        raise SystemExit("reserved-memory node not found")
    if "splash_no_map" not in text:
        # 子节点必须排在全部属性之后，故插到 reserved-memory 第一个子节点之前
        child_re = re.compile(r"\n\t\t[A-Za-z0-9_@\-.]+ \{\n")
        m_child = child_re.search(text, m_rm.end())
        if not m_child:
            raise SystemExit("reserved-memory first child not found")
        ins = m_child.start() + 1
        text = (text[:ins]
                + '\t\tsplash_no_map@b8000000 {\n'
                  '\t\t\treg = <0x00 0xb8000000 0x00 0x2b00000>;\n'
                  '\t\t\tno-map;\n'
                  '\t\t};\n'
                + text[ins:])


    # 1c) 打开 UFS。capep 基座 DT 里 ufshc/ufsphy 都是 disabled，phy 连
    #     compatible 都没有，时钟/复位名是厂商名字，主线 ufs-qcom + qmp-ufs
    #     驱动认不出来。这里按主线要求改写，供电轨取自 yudi 运行时 DT 里
    #     ufshc 的 vcc/vccq phandle，并与 liuqin(SM8475) 已验证的主线 DTS 一致：
    #       vcc      = pm8350_l7   (2.95V, 0x2fb)
    #       vccq     = pm8350_l9   (1.2V,  0x2fc)
    #       vdda-phy = pm8350_l5   (0.88V, 0x232)
    #       vdda-pll = pm8350c_l10 (1.2V,  0x233)
    #     若 ABL 随后仍用 dtbo 把 phy 的 compatible 改回厂商名，
    #     linux-sm8450-yudi 的 qmp-ufs 驱动已加了同名 alias，两条路都能绑上。
    def node_block(name):
        m = re.search(r"(\n\t\t" + re.escape(name) + r" \{\n)(.*?)(\n\t\t\};)",
                      text, re.S)
        if not m:
            raise SystemExit(f"{name} node not found")
        return m

    def replace_prop(body, prop, value):
        pat = re.compile(r"^\t\t\t" + re.escape(prop) + r" = [^\n]*$", re.M)
        if not pat.search(body):
            raise SystemExit(f"{prop} not found in node")
        return pat.sub(lambda _: f"\t\t\t{prop} = {value};", body, count=1)

    # --- ufshc：主线 compatible、去掉主线不认识的 core_clk_ice、加供电 ---
    m = node_block("ufshc@1d84000")
    body = m.group(2)
    body = replace_prop(body, "compatible",
                        '"qcom,sm8450-ufshc", "qcom,ufshc"')
    body = replace_prop(body, "clock-names",
                        '"core_clk", "bus_aggr_clk", "iface_clk", '
                        '"core_clk_unipro", "ref_clk", "tx_lane0_sync_clk", '
                        '"rx_lane0_sync_clk", "rx_lane1_sync_clk"')
    body = replace_prop(body, "clocks",
                        "<0x24 0x97 0x24 0x0a 0x24 0x96 0x24 0xa6 "
                        "0x20 0x00 0x24 0xa4 0x24 0xa0 0x24 0xa2>")
    body = replace_prop(body, "freq-table-hz",
                        "<0x47868c0 0x32a9f880 0x00 0x00 0x00 0x00 "
                        "0x47868c0 0x32a9f880 0x00 0x00 0x00 0x00 "
                        "0x00 0x00 0x00 0x00>")
    # 互连改用主线 sm8450 的节点 id：
    #   aggre1_noc MASTER_UFS_MEM(4) -> mc_virt SLAVE_EBI1(1)
    #   gem_noc MASTER_APPSS_PROC(2) -> config_noc SLAVE_UFS_MEM_CFG(38)
    body = replace_prop(body, "interconnects",
                        "<0xa7 0x04 0x00 0x46 0x01 0x00 "
                        "0x49 0x02 0x00 0xa3 0x26 0x00>")
    body = body.replace(
        '\t\t\tstatus = "disabled";',
        '\t\t\tvcc-supply = <0x2fb>;\n'
        '\t\t\tvcc-max-microamp = <0x10c8e0>;\n'
        '\t\t\tvccq-supply = <0x2fc>;\n'
        '\t\t\tvccq-max-microamp = <0x124f80>;\n'
        '\t\t\tstatus = "okay";')
    text = text[:m.start()] + m.group(1) + body + m.group(3) + text[m.end():]

    # --- ufsphy：补 compatible、主线时钟/复位名、vdda 供电、使能 ---
    m = node_block("ufsphy_mem@1d80000")
    body = m.group(2)
    body = body.replace(
        "\t\t\treg = <0x1d80000 0x2000>;",
        '\t\t\tcompatible = "qcom,sm8475-qmp-ufs-phy";\n'
        "\t\t\treg = <0x1d80000 0x2000>;", 1)
    body = replace_prop(body, "clock-names", '"ref", "ref_aux", "qref"')
    body = replace_prop(body, "clocks", "<0x20 0x00 0x24 0x9d 0x24 0x95>")
    body = body.replace(
        "\t\t\tresets = <0xa5 0x00>;",
        '\t\t\tresets = <0xa5 0x00>;\n'
        '\t\t\treset-names = "ufsphy";', 1)
    # gcc 的 ufs_phy_*_symbol_*_clk 以 <&ufs_mem_phy N> 引用
    if "#clock-cells" not in body:
        body = body.replace("\t\t\t#phy-cells = <0x00>;",
                            "\t\t\t#phy-cells = <0x00>;\n"
                            "\t\t\t#clock-cells = <0x01>;", 1)
    body = body.replace(
        '\t\t\tstatus = "disabled";',
        '\t\t\tvdda-phy-supply = <0x232>;\n'
        '\t\t\tvdda-pll-supply = <0x233>;\n'
        '\t\t\tstatus = "okay";')
    text = text[:m.start()] + m.group(1) + body + m.group(3) + text[m.end():]

    # 1e) 时钟/互连控制器改用主线 compatible。
    #     capep 基座 DT 的 gcc / rpmhclk / ICC 全是厂商名（cape-gcc、
    #     waipio-rpmh-clk、waipio-*_noc），主线驱动一个都不认，于是
    #     rpmhcc 不 probe -> gcc 拿不到 bi_tcxo -> 所有消费者 -517。
    #     只改 UFS 用得到的几个，其余保持原样。
    compat_swaps = [
        ('"qcom,cape-gcc", "syscon"', '"qcom,gcc-sm8450", "syscon"'),
        ('"qcom,waipio-rpmh-clk"', '"qcom,sm8450-rpmh-clk"'),
        ('"qcom,waipio-clk_virt"', '"qcom,sm8450-clk-virt"'),
        ('"qcom,waipio-mc_virt"', '"qcom,sm8450-mc-virt"'),
        ('"qcom,waipio-config_noc"', '"qcom,sm8450-config-noc"'),
        ('"qcom,waipio-gem_noc"', '"qcom,sm8450-gem-noc"'),
        ('"qcom,waipio-aggre1_noc"', '"qcom,sm8450-aggre1-noc"'),
    ]
    for old, new in compat_swaps:
        if old not in text:
            raise SystemExit(f"compatible {old} not found")
        text = text.replace(old, new)

    # rpmhcc：主线 clk-rpmh 从 "xo" 取参考时钟，厂商节点没有这个属性
    m = re.search(r"\n(\t+)qcom,rpmhclk \{\n(.*?)\n\1\};", text, re.S)
    if not m:
        raise SystemExit("rpmhclk node not found")
    ind, body = m.group(1), m.group(2)
    if "clock-names" not in body:
        body = (body.rstrip("\n")
                + "\n\t\t\tclock-names = \"xo\";\n"
                  "\t\t\tclocks = <0x268>;")
    text = text[:m.start()] + "\n" + ind + "qcom,rpmhclk {\n" + body + "\n" + ind + "};" + text[m.end():]

    # gcc 需要作为 GDSC provider 暴露给 UFS PHY 等消费者
    m = re.search(r"\n(\t+)clock-controller@100000 \{\n(.*?)\n\1\};", text, re.S)
    if not m:
        raise SystemExit("gcc node not found")
    ind, body = m.group(1), m.group(2)
    if "#power-domain-cells" not in body:
        body = body.replace("\t\t\t#reset-cells = <0x01>;",
                            "\t\t\t#reset-cells = <0x01>;\n"
                            "\t\t\t#power-domain-cells = <0x01>;", 1)
    text = text[:m.start()] + "\n" + ind + "clock-controller@100000 {\n" + body + "\n" + ind + "};" + text[m.end():]

    # UFS 用到的 ICC provider：主线是 2 个 cell（节点 id + 0）
    for name in ["interconnect@0", "interconnect@1", "interconnect@1500000",
                 "interconnect@16e0000", "interconnect@19100000"]:
        m = re.search(r"\n(\t+)" + re.escape(name) + r" \{\n(.*?)\n\1\};",
                      text, re.S)
        if not m:
            raise SystemExit(f"{name} node not found")
        ind, body = m.group(1), m.group(2)
        body = body.replace("#interconnect-cells = <0x01>;",
                            "#interconnect-cells = <0x02>;")
        text = (text[:m.start()] + "\n" + ind + name + " {\n" + body
                + "\n" + ind + "};" + text[m.end():])

    # 2) 替换 /chosen 的 bootargs，并补齐 simplefb 解析 reg 所需的三项
    chosen_re = re.compile(r"(\tchosen \{\n)(.*?)(\n\t\};)", re.S)
    m = chosen_re.search(text)
    if not m:
        raise SystemExit("chosen node not found")
    body = m.group(2)
    body = re.sub(r'\t\tbootargs = "[^"]*";',
                  f'\t\tbootargs = "{BOOTARGS}";', body, count=1)
    if "bootargs" not in body:
        raise SystemExit("bootargs property not replaced")
    if "#address-cells" not in body:
        body = "\t\t#address-cells = <0x02>;\n\t\t#size-cells = <0x02>;\n\t\tranges;\n" + body
    if "simple-framebuffer" not in body:
        body = body + "\n" + FRAMEBUFFER.rstrip("\n")
    text = text[:m.start()] + m.group(1) + body + m.group(3) + text[m.end():]

    open("/tmp/capep-diag.dts", "w").write(text)

    # 3) 编译
    subprocess.run(["dtc", "-@", "-I", "dts", "-O", "dtb",
                    "-o", out, "/tmp/capep-diag.dts"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    size = len(open(out, "rb").read())
    print(f"compiled size = {size} (target {target}, delta {size - target:+d})")
    if size > target:
        raise SystemExit("too large: need to free more space")

    # 4) 补零到目标长度（FDT 解析按 total_size，尾部零不影响）
    with open(out, "ab") as f:
        f.write(b"\x00" * (target - size))
    final = len(open(out, "rb").read())
    print(f"padded to {final}")


if __name__ == "__main__":
    main()
