# 音频修复说明（8× CS35L43 / TDM / UCM）

记录 yudi（Xiaomi Pad 6 Max 14）在 Ubuntu 26.04 + Mainline 6.17 下扬声器无声问题的
定位过程与最终修复。结论：**ALSA 直放与 PipeWire 桌面输出均可用，左右声道分离正常**。

## 1. 硬件与拓扑

| 项目 | 说明 |
|---|---|
| 功放 | 8 × Cirrus CS35L43（DEVID `0x35a42`，REVID `0xA1`，寄存器族同 CS35L41） |
| I2C0（i2c15） | `TLH@0x40` `TLL@0x41` `TRL@0x42` `TRH@0x43` |
| I2C1（i2c17） | `BLH@0x40` `BLL@0x41` `BRL@0x42` `BRH@0x43` |
| 声卡 | `Xiaomi-Pad-6-Max`（driver `sm8450`），machine driver `sound/soc/qcom/sc8280xp.c` |
| 播放后端 | `TERTIARY_TDM_RX_0`，4 slot × 32 bit，DSP_A 帧格式 |
| 通道分配 | 左声道：TLH/TLL/BLH/BLL → TDM slot0；右声道：TRL/TRH/BRL/BRH → slot1 |

CS35L43 没有 DSP1 固件（原厂 `cs35l43_dlkm` 也未下发 wmfw），因此走 **ASP 模拟通路 +
TDM 直通**，不能照搬 liuqin（4×CS35L41 + 保护 DSP）的 DSP 源配置。

## 2. 现象

- 播放任意音频完全无声；
- 音量、路由、`aplay` 均正常退出，寄存器看起来“已配置”；
- 播放后偶发 `aplay` 卡死（D 状态），`irq/*-cs35l41` 卡在 `geni_i2c_xfer`，整条 I2C 总线死锁。

## 3. 根因（共 5 层）

### 3.1 TDM 字长用错

`cs35l41_pcm_hw_params()` 把 `params_width()`（S24_LE → 24）同时用于槽宽和字长。
yudi 的 TDM 是 **32 bit 物理槽宽**，24 bit 会让功放在错误的位位置取样 → 恒定静音。

修复：yudi 上槽宽与字长都取 `params_physical_width()`（32）。

### 3.2 DAC 输入源停在 DSP

芯片复位后 `CS35L41_DAC_PCM1_SRC (0x4C00)` 默认 `0x36`（DSP 源），而 yudi 没有 DSP 固件，
必须写 `0x08`（ASPRX1）。

两个坑：

1. 写入时机太早会被芯片在 `GLOBAL_EN` 后约 100 ms 的寄存器初始化覆盖；
2. 该寄存器非 volatile，regmap 缓存默认值是 `0x08`，`regmap_update_bits()` 读到缓存后
   认为“已是目标值”而**直接跳过硬件写入**（返回 0，但寄存器没变）。

修复：Main AMP `POST_PMU` 完成后调度一个 250 ms 的延迟工作
（`cs35l41_pcm_src_work`），用 `regmap_write()` 强制写 `DAC_PCM1_SRC = ASPRX1`。

### 3.3 CS35L43 中断误报导致 I2C 死锁

主线按 CS35L41 解析状态位，在 L43 上误报 Amp short / Over temperature，INTB 常驻低电平
→ 中断风暴（4 颗功放约 640 次/2 s）→ threaded IRQ 持锁 `geni_i2c_xfer` → 总线死锁。

修复：L43 在 probe 阶段屏蔽全部中断源：

```
IRQ1_MASK1..4 = 0xFFFFFFFF
```

### 3.4 左右声道都收 slot0

8 颗功放默认 `SP_FRAME_RX_SLOT (0x4820) = 0x00000100`，即 RX1 只收 slot0。
因此 front-left 正常、front-right 无声。

修复：延迟工作中按 `sound-name-prefix` 的第二个字符判断左右（`TLH`/`BLL` → L，`TRL`/`BRL` → R）：

- 左：`0x00000100`（RX1 = slot0）
- 右：`0x00000101`（RX1 = slot1）

### 3.5 桌面测试按钮报 “No such driver”

GNOME 设置面板的 Test 按钮通过 libcanberra 播放，rootfs 缺少 `libcanberra-pulse`，
走 PulseAudio 后端时报 `Failed to play sound: No such driver`，PCM 根本没有打开。

修复：安装 `libcanberra-pulse`（PipeWire 的 pipewire-pulse 提供兼容 socket）。

## 4. 代码改动

内核（`linux-sm8450-yudi`）：

| 文件 | 改动 |
|---|---|
| `include/sound/cs35l41.h` | 新增 `CS35L43_CHIP_ID (0x35a42)` |
| `sound/soc/codecs/cs35l41-i2c.c` | OF match 增加 `cirrus,cs35l43` |
| `sound/soc/codecs/cs35l41-lib.c` | L43 REVID A1 errata 表；boost 电感/电容缺省值兜底 |
| `sound/soc/codecs/cs35l41.c` | L43 分支、IRQ 全屏蔽、TDM 32 bit 字长、延迟选源与槽位分配 |
| `sound/soc/codecs/cs35l41.h` | `struct cs35l41_private` 增加 `chip_id`、`pcm_src_work` |
| `sound/soc/qcom/sc8280xp.c` | `Xiaomi-Pad-6-Max` 使用 DSP_A + 48 kHz/4ch S24_LE 的 TDM 限制 |
| `sound/soc/qcom/qdsp6/audioreach.c` | TDM 4 slot × 32 bit、sync_mode/invert 与厂商一致 |
| `arch/arm64/boot/dts/qcom/sm8475-xiaomi-yudi.dts` | 8 颗 CS35L43 节点、供电与声卡定义 |

用户空间（本仓库 `device/ubuntu`）：

- `usr/share/alsa/ucm2/conf.d/sm8450/Xiaomi-Pad-6-Max.conf`
- `usr/share/alsa/ucm2/Qualcomm/sm8450/Xiaomi-Pad-6-Max/HiFi.conf`

UCM 只做三件事：打开 TDM 路由、把 8 颗功放数字音量设为 913、模拟音量设为 14。
不向 PipeWire 暴露硬件音量控件（软件音量更安全）。

## 5. 部署

模块只存在于 rootfs（initramfs 不含 cs35l41），替换后重启即可，**不需要改 boot 镜像**：

```bash
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 \
     M=sound/soc/codecs snd-soc-cs35l41.ko
scp sound/soc/codecs/snd-soc-cs35l41.ko root@<设备IP>:/tmp/
ssh root@<设备IP> '
  cp -f /tmp/snd-soc-cs35l41.ko /lib/modules/$(uname -r)/kernel/sound/soc/codecs/
  depmod -a && reboot'
```

UCM 与依赖包：

```bash
tar -C device/ubuntu -czf - usr/share/alsa | ssh root@<设备IP> 'tar -C / -xzf -'
ssh root@<设备IP> 'apt-get install -y --no-install-recommends libcanberra-pulse'
```

## 6. 验证

```bash
# 1) 声卡与 PipeWire sink
cat /proc/asound/cards                    # 应出现 Xiaomi-Pad-6-Max
wpctl status                              # 应有 "Built-in Audio Multichannel"

# 2) 播放中检查关键寄存器（32bit 大端地址/值）
amixer -c0 cset "name=TERTIARY_TDM_RX_0 Audio Mixer MultiMedia1" on,off
for p in TLH TLL TRL TRH BLH BLL BRL BRH; do
  amixer -c0 cset "name=$p Digital PCM Volume" 913
  amixer -c0 cset "name=$p Analog PCM Volume" 14
done
# 播放 48 kHz/4ch S24_LE 测试音，然后：
i2ctransfer -f -y 0 w4@0x40 0x00 0x00 0x4c 0x00 r4   # -> 0x00000008 (ASPRX1)
i2ctransfer -f -y 0 w4@0x40 0x00 0x00 0x48 0x20 r4   # 左: 0x00000100
i2ctransfer -f -y 0 w4@0x42 0x00 0x00 0x48 0x20 r4   # 右: 0x00000101
i2ctransfer -f -y 0 w4@0x40 0x00 0x00 0x20 0x14 r4   # -> 0x00000001 (已上电)

# 3) 中断计数应全为 0，无 Amp short / Over temperature
grep cs35l41 /proc/interrupts
dmesg | grep -iE "Amp short|Over temperature"

# 4) 桌面：设置 → 声音 → Test，front left / front right 均应出声
```

## 7. 已知限制 / 注意事项

- **没有扬声器保护校准**（Halo / Protection DSP 未加载）。UCM 将模拟增益限制在 14
  （约 +14.5 dB），请勿长时间满音量播放。
- 开机偶发黑屏、屏幕右侧花边：与本音频修复无关，是 DSI 模式设置/时钟的老问题。
  用 DPMS 关开（Mutter `PowerSaveMode` 设 3 再设 0）或重启即可恢复；`dmesg` 中可见
  `clk_branch_toggle` 告警。
- 若设备重启后直接进入 fastboot：ABL 把 A/B 槽标记为 unbootable（Linux 不回写启动成功标志），
  执行 `fastboot --set-active=a && fastboot reboot` 恢复。
- 耳机（WCD938x）与录音路径未在本阶段验证，UCM 目前只有 Speaker 设备。
