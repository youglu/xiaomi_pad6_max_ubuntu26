# yudi 面板规格（来自运行时设备树，权威值）

来源：`/proc/device-tree` 运行时合并结果
节点：`/soc/qcom,mdss_mdp@ae00000/qcom,mdss_dsi_m80_42_02_0a_dsc_video`
采集日期：2026-11-26

## 结论

面板为 **双 DSI（dual-link）横向拼接**：两条 DSI 各驱动 1440×1800，合计 **2880×1800**。
Android 侧 `wm size` 报告 `1800x2880`（竖屏坐标），物理方向为横屏 2880×1800。
此前"1440×3120"的判断是被其他机型共享面板节点误导，已纠正。

| 属性 | 值 |
|---|---|
| panel-name | `xiaomi m80 42 02 0a video mode dual dsi dphy panel` |
| panel-type | video mode |
| traffic-mode | burst_mode |
| 单链路宽度 | 1440 |
| 单链路高度 | 1800 |
| 合计分辨率 | 2880 × 1800 |
| 帧率 | 120 Hz |
| DSI 时钟 | 830,950,000 Hz |
| 压缩 | DSC，8 bit-per-pixel |
| DSC slice | 720 × 20 |

## 时序（单链路，单位：像素行）

| 参数 | 值 |
|---|---|
| h-front-porch | 65 |
| h-back-porch | 38 |
| h-pulse-width | 10 |
| v-front-porch | 26 |
| v-back-porch | 118 |
| v-pulse-width | 2 |

## 对主线移植的影响

1. **主线 DTS 当前没有任何面板时序**（`sm8475-xiaomi-yudi.dts` 只有 `mdss_dsi0/1` 与 PHY），
   时序依赖 `panel-novatek-nt36532.c` 驱动内置 mode 表，需要按上表核对/补全。
2. 双链路需要 `&mdss_dsi0` 与 `&mdss_dsi1` 同时使能，并与 `mdss_dsi0_out/mdss_dsi1_out`
   的 endpoint 正确配对（当前 DTS 已有 endpoint，但未绑定具体 panel mode）。
3. DSC 参数（720×20 slice、8bpp）必须与驱动中的 `struct drm_dsc_config` 一致，
   否则会出现画面错位或黑屏。
4. 背光由独立 KTZ8866 控制（不通过 DSI 0x51 亮度寄存器），亮度曲线需另行适配。

## 数据可靠性

- 全部数值来自设备运行时 DT 的二进制 cell，已按大端解析
- 与 Android `wm size`（1800×2880）交叉验证一致
- 未使用任何猜测值；面板初始化序列仍在厂商 DT 的 `qcom,mdss-dsi-on-command` 中，
  后续做驱动适配时逐字节导出

## 驱动 mode 表核对（第 1 项，2026-11-26）

对照对象：
- 驱动：`drivers/gpu/drm/panel/panel-novatek-nt36532.c`
  （`yudi_mode_120` :434-447、`yudi_desc` :474-497、`yudi_reset` :65-73）
- 厂商 DT：`.../qcom,mdss_dsi_m80_42_02_0a_dsc_video/qcom,mdss-dsi-display-timings/timing@0`

| 参数 | 厂商 DT（权威） | 驱动 | 结论 |
|---|---|---|---|
| 单链路分辨率 | 1440 × 1800 | 2×(1440) × 1800 = 2880×1800 | 一致 |
| 帧率 | 120 | clock 公式含 120 | 一致 |
| h front/back/pulse | 65 / 38 / 10 | 65 / 38 / 10 | 一致 |
| v front/back/pulse | 26 / 118 / 2 | 26 / 118 / 2 | 一致 |
| 物理尺寸 | 3015 × 1884（0.1 mm） | width_mm 301 / height_mm 188 | 一致 |
| 位深 | 24 bpp | `MIPI_DSI_FMT_RGB888` | 一致 |
| traffic-mode | `burst_mode` | `MIPI_DSI_MODE_VIDEO_BURST` | 一致 |
| DSC 版本 | 0x11（1.1） | major 1 / minor 1 | 一致 |
| DSC slice | 720 × 20，2 slice/pkt | 720 × 20，`dsc_slice_per_pkt=2` | 一致 |
| DSC 位深 | bpc 8 / bpp 8、block prediction | 8 / `8<<4`、`block_pred_enable` | 一致 |
| DSC scr-version | 0 | 未设置（默认 0） | 一致 |
| display-topology | `[2, 2, 2]`（双 DSI） | `dsi[0]`+`dsi[1]` | 一致（graph 配对待第 3 项确认） |
| reset 序列 | 1/1ms → 0/3ms → 1/15ms（物理电平） | 驱动 0→1→0，1-2/3-4/15-16ms | 一致，但**必须配 `GPIO_ACTIVE_LOW`** |
| 像素时钟 | 830,950,000 Hz（`0x31874A70`） | 全宽 pclk 725,313,120 Hz | 见下 |

### 时钟换算（可对上）

主线在 `dsi_adjust_pclk_for_compression()` 中按 DSC 压缩比缩短有效行宽：
`new_hdisplay = 2880×8/(8×3) = 960`，`new_htotal = 3106-2880+960 = 1186`。
于是单链路 pclk = 725,313,120 / 2 × 1186/3106 = **276,954,720 Hz**，
乘以 3 字节/像素得 **830,864,160**，与厂商 `830,950,000` 相差 0.01%。
即厂商 clockrate 与「8 bpp DSC 压缩后的单链路 pclk」严格同源，porch/DSC 参数匹配。

### reset 极性（关键，勿改）

厂商 `qcom,mdss-dsi-reset-sequence = <1 1 0 3 1 15>`，物理波形高→低→高、结束为高（释放）。
`yudi_reset()` 写逻辑值 0→1→0，只有 `GPIO_ACTIVE_LOW` 才能反相成物理高→低→高。
当前 DTS 的 `reset-gpios = <&tlmm 0 GPIO_ACTIVE_LOW>` 正确；若改成 ACTIVE_HIGH，
面板会全程处于复位状态，且 DSI 写全部返回成功、dmesg 无报错（静默黑屏）。
厂商 `qcom,platform-reset-gpio = <&tlmm 0 0>`（GPIO 0）也与 DTS 一致。

### 缺失 / 需新增项

| # | 项 | 现状 | 处理 |
|---|---|---|---|
| 1 | vsp / vsn ±5.5V | 驱动只申请 `vddio`/`dvddbuck`/`dvddldo` 3 路；厂商有 5 路 | 已由 DTS 的 `display_panel_dvdd_*`/vsp/vsn fixed regulator 覆盖（GPIO 2/93/66/53 与厂商 `display_gpio_regulator_*` 完全一致），带 `regulator-always-on`，属"能用但不省电"，可接受 |
| 2 | 供电使能顺序 | 厂商 dvddldo → iovdd → dvddbuck；驱动 `supplies[]` 为 vddio → dvddbuck → dvddldo | 待真机验证；若面板不亮再调整数组顺序 |
| 3 | PPS 发送链路 | 驱动只在 `nt36532_cmd_dsi()`（优先 dsi[1]）发一次 PPS；厂商开 `qcom,mdss-dsi-panel-broadcast-mode`（两链路都收） | 双链路 DSC 可能需每链路各发一次 PPS；真机出现半屏花屏时优先排查此项 |
| 4 | 双链路探测 | 驱动用 `of_graph_get_remote_node(dsi->dev.of_node, 1, -1)` 找第二个 DSI host，要求 port 1 的 remote 是 **DSI host 节点**；当前 DTS 该 endpoint 指向 `panel@0` 自身 | 预计 `-EPROBE_DEFER` 卡住；第 3 项（endpoint 配对）处理 |
| 5 | 可变刷新率 | 厂商 `qcom,dsi-supported-dfps-list = 120,60,90,50,48,30` | 驱动只暴露固定 120 Hz；满足需求，多档刷新率留待后续 |
| 6 | TE | 厂商无 `te-gpios` 顶层属性（video 模式） | 不需要 |

结论：mode 表本身**不需要新增参数**，驱动内置的 yudi mode 与厂商 DT 完全一致；
剩余问题都在 mode 表之外（PPS 广播、双链路探测、供电顺序）。

## 初始化序列比对（第 2 项，2026-11-26）

工具：`scripts/compare-panel-init.py`（可直接重跑，自动从运行时 DT 读取并解析驱动源码）。

厂商 `qcom,mdss-dsi-on-command` = **1023 字节 / 113 条命令**，头部 7 字节
`dtype, last, vc, ack, wait_ms, flag, len`；驱动 `yudi_init_sequence()` 也是 113 条。
按序匹配 109 条，**3 处不一致**：

| # | 厂商（权威） | 驱动实际发送 | 性质 |
|---|---|---|---|
| 1 | `30 ff`、`31 fe` | `12 ff`、`13 fe` | **opcode 错误**：驱动用了 `MIPI_DCS_SET_PARTIAL_ROWS`(0x12) / `SET_PARTIAL_COLUMNS`(0x13)，但这是 Novatek 0x23 页内的寄存器 0x30/0x31 |
| 2 | `51 5c`（1 字节，亮度 92） | `51 00 5c`（2 字节） | 值相同、长度不同（`mipi_dsi_dcs_set_display_brightness_multi()` 总是发 2 字节） |
| 3 | `51 0f ff`（亮度 0x0FFF=4095） | `51 ff 0f`（0xFF0F，超量程） | **字节序写反**：应为 `0x0fff`，代码写成 `0xff0f` |

厂商 `qcom,mdss-dsi-off-command` = 45 字节 / 5 条：
`39 ff 27` → `39 d1 20` → `39 ff 10` → `05 28 00`(wait 0) → `05 10 00`(wait 100ms)。
驱动 `nt36532_off()` 只发 `28` 和 `10`，**缺少前三条**（先切 0x27 页把 d1 写成 0x20，再切回 0x10 页）。

已修复（2026-11-26，`drivers/gpu/drm/panel/panel-novatek-nt36532.c`）：

- `yudi_init_sequence()`：0x12/0x13 → 0x30/0x31；`0x005c` → 单字节 `0x51 0x5c`；
  `0xff0f` → `0x51 0x0f 0xff`
- 新增 `yudi_off_sequence()` 回调（`panel_desc.off_sequence`），`nt36532_off()` 先发
  `ff 27 / d1 20 / ff 10` 再 display off + sleep in；pipa 走 NULL 分支，行为不变
- 修复后 `scripts/compare-panel-init.py` 结果：**113 / 113 完全一致**
- 单文件编译通过（`panel-novatek-nt36532.o` 重新生成，无告警）
- 亮度最终由 KTZ8866 控制（`bl_ctrl_external`），0x51 只是面板内部寄存器，但仍按厂商值写
- 产物更新（2026-11-26）：驱动是 `=m`，故 `Image.gz` 与重构后的 `sm8475-xiaomi-yudi.dtb`
  与 `output/` 现有文件 md5 完全一致（`5a9361a1…` / `92666f17…`），无需重建 boot.img；
  `panel-novatek-nt36532.ko` 已重编（122,152 B，md5 `ba8b6abc…`）并替换进
  `output/initramfs/yudi-initramfs.cpio.gz`（3,135,453 B，内部模块 md5 校验一致）；
  `rootfs` 镜像已同步刷新（2026-11-26）：替换 panel 模块（md5 `ba8b6abc…`）、补入
  `ktz8866.ko`/`backlight.ko`、`depmod -b` 重建索引（`modules.dep` 159 行），挂载/卸载均成功
- 背光模块补齐（2026-11-26）：原 initramfs 里**没有** `ktz8866.ko`，且 init 写的是
  `modprobe backlight-ktz8866`（模块真名 `ktz8866`），背光永远不会加载。现已补入
  `ktz8866.ko` + 依赖 `backlight.ko`、重建 `modules.dep`，并把 init 列表改为
  `ktz8866`；同时移除内置项（`CONFIG_DRM=y`、`CONFIG_HID_NANOSIC=y`）与不存在的
  `ufs_qcom_ice`，modprobe 失败会打印 `!! modprobe … failed`。新
  `yudi-initramfs.cpio.gz` = 3,178,139 B，已解包校验 init 一致、两个 .ko 就位
