# 小米平板 6 Max 14（yudi）Ubuntu 26.04 新手操作手册

> 适用设备：Xiaomi Pad 6 Max 14，代号 `yudi`，型号 2307BRPDCC，SoC 为骁龙 8+ Gen 1（SM8475）
>
> 适用系统：Ubuntu 26.04 + 主线 Linux 6.17
>
> 文档日期：2026-12-03
>
> 面向对象：第一次接触这台平板、第一次使用 Linux 的人

---

## 先读这一页

这台平板现在能像一台普通的 Linux 平板一样使用：能进桌面、能触摸、能连 Wi-Fi、能放声音、能待机，也能一键切回 Android。

但请先记住三句话：

1. **它不是普通笔记本，刷机有风险。** 系统启动靠的是一个很小的 `boot_a` 分区，刷错会开不了机。
2. **日常使用和换系统只碰 `boot_a`。** 不要刷 `boot_b`、`vendor_boot`、`vbmeta`、`super`、`persist`、`modem`。只有首次安装需要新建分区（第 8 章），那时也**不要恢复原厂 GPT**。
3. **不懂就先备份、先问。** 项目里所有“能救回来”的方案，前提都是你还留着原厂 `boot_a` 备份。

如果你只是想正常使用，请直接看第 1～7 章。第 8 章是“从零安装/换机”，风险高，建议有经验的人陪同操作。

---

## 目录

- [1. 这个项目到底做了什么](#1-这个项目到底做了什么)
- [2. 现在能做什么、还不能做什么](#2-现在能做什么还不能做什么)
- [3. 小白名词小课堂](#3-小白名词小课堂)
- [4. 第一次开机（系统已装好）](#4-第一次开机系统已装好)
- [5. 连接平板：USB、Wi-Fi、串口](#5-连接平板usbwi-fi串口)
- [6. 日常使用](#6-日常使用)
- [7. 系统维护](#7-系统维护)
- [8. 从零安装 / 换一台设备（高风险）](#8-从零安装--换一台设备高风险)
- [9. 常见问题排查](#9-常见问题排查)
- [10. 命令速查表](#10-命令速查表)
- [11. 安全底线与免责声明](#11-安全底线与免责声明)

---

## 1. 这个项目到底做了什么

一句话：**把原本给“小米平板 6 Pro”准备的主线 Linux + Ubuntu 方案，移植到了“小米平板 6 Max 14”上，并把显示、触摸、Wi-Fi、蓝牙、声音、电源、双系统这些关键功能逐个修到可用。**

可以把它想成装修一套房子：

- 内核 = 房子的水电基础；
- 设备树（DTB）= 这间房子的户型图，告诉系统“屏幕接在哪、触摸接在哪、Wi-Fi 接在哪”；
- 驱动 = 各种电器的说明书和转接头；
- 根文件系统（rootfs）= 家具和日用品，也就是你看到的 Ubuntu 桌面；
- 固件 = 电器内部的出厂程序，比如 Wi-Fi 芯片的校准表。

这次移植做完的主要成果：

| 子系统 | 做了什么 | 你实际能感受到什么 |
|---|---|---|
| 启动 | 主线 Linux 6.17 在 yudi 上启动，UFS 存储、USB、显示依次就绪 | 开机能看到 Ubuntu 登录界面 |
| 显示 | 适配 14 英寸 2880×1800 120Hz 双 DSI 面板与 DSC | 桌面清晰、刷新率高 |
| 背光 | 适配 ktz8866 背光芯片，并清掉 bootloader 遗留的关灯标志 | 开机中等亮度，不再满亮度刺眼 |
| GPU | Adreno 730 使用 freedreno/msm 硬件加速 | 桌面动画、视频更流畅 |
| 触摸 | Novatek NT36532 触摸驱动，修正了 90° 坐标转置 | 手指点哪里，屏幕就点哪里 |
| Wi-Fi | WCN6855（ath11k）使用本机厂商固件、BDF 和 regdb | 2.4G/5G 都正常，5G 实测可达 2401 Mbps |
| 蓝牙 | 在设备树里补上本机蓝牙地址 | 蓝牙控制器能正常启动 |
| 声音 | 8 颗 CS35L43 功放、TDM 32bit、左右声道分槽 | 外放有声，左右声道分离 |
| 电源 | 电源键短按待机、长按关机，合盖待机 | 像平板一样按一下就休眠 |
| 双系统 | Ubuntu 和 Android 共用 `boot_a`，一键切换 | 桌面图标切 Android，Magisk 按钮切回 Ubuntu |
| 网络 | USB 网卡固定 IP，Wi-Fi 固定 MAC | 每次开机 SSH 地址不变 |
| 固件保护 | 开机自检 + APT 钩子，防止升级覆盖 5G 固件 | `apt upgrade` 后 5G 不会偷偷变弱 |

### 1.1 几个关键难点（知道就好，不需要背）

- **设备树要自己写。** 厂商原厂系统用的是 Android 的设备树，主线 Linux 不认，需要把屏幕、触摸、Wi-Fi、音频等节点重新描述一遍。
- **固件必须配套。** Wi-Fi 的 `amss`、`board-2`、`regdb` 三个文件必须来自同一套厂商固件，混用会 5G 很弱甚至驱动起不来。
- **驱动要改。** 比如 CS35L43 功放和主线支持的 CS35L41 很像但不完全一样，触摸坐标也相对屏幕转了 90°。
- **启动链很敏感。** 内核、设备树、initramfs 三者版本必须对得上，否则会黑屏且 USB 都看不到。

这些细节已经写进 `docs/` 下的专题文档，新手不需要全部理解，遇到问题按第 9 章查即可。

---

## 2. 现在能做什么、还不能做什么

### 2.1 已实机验证可用

| 功能 | 状态 | 使用方式 / 注意事项 |
|---|---|---|
| 开机进桌面 | ✅ | GDM 登录后进入 GNOME Wayland 桌面 |
| 显示 | ✅ | 2880×1800，支持 120/90/60/50/48/30Hz |
| 亮度调节 | ✅ | 设置里的亮度滑块；没有自动亮度 |
| GPU 加速 | ✅ | Adreno 730，日常桌面够用 |
| 多点触摸 | ✅ | 十点触摸，坐标已校准 |
| Wi-Fi 2.4G / 5G | ✅ | 5G 近路由器约 -20 dBm、2401 Mbps |
| 蓝牙 | ✅ | 控制器地址 `F4:1A:9C:8B:13:12` |
| 扬声器 | ✅ | 8 颗功放，左右声道分离 |
| 电源键 | ✅ | 短按待机/唤醒，长按关机 |
| 合盖待机 | ✅ | 磁吸保护套合盖休眠，开盖唤醒 |
| 深度待机 | ✅ | s2idle 和 deep 都能唤醒 |
| USB 网络 | ✅ | 固定 `192.168.42.2`，可 SSH |
| USB 串口控制台 | ✅ | `/dev/ttyACM0`，无网络时救命 |
| 双系统切换 | ✅ | Ubuntu 桌面图标 ↔ Android Magisk 模块 |

### 2.2 还没验证 / 有已知限制

| 功能 | 状态 | 说明 |
|---|---|---|
| 自动旋转 | ❓ | `iio-sensor-proxy` 未启用，屏幕不会自动转 |
| 手写笔 | ❓ | 输入设备能枚举，但坐标映射还没实测 |
| 摄像头 | ❓ | 未验证 |
| 耳机 / 录音 | ❓ | WCD938x 耳机与录音路径未验证，当前 UCM 只有扬声器 |
| 外接显示器 | ❌ | USB-C DP altmode 卡在 ADSP/PD 协商，暂不可用 |
| 音量键 / 媒体键 | ⚠️ | 为了修电源键，禁用了 `gsd-media-keys`，所以音量键暂时无效，请用屏幕音量滑块 |
| 扬声器保护 | ⚠️ | 没有加载保护 DSP，**不要长时间满音量播放** |
| 开机显示小毛病 | ⚠️ | 偶发黑屏或屏幕右侧花边，待机再唤醒或重启通常可恢复 |
| Android OTA | ⚠️ | 已冻结 Android 更新器，**不要升级 Android**，否则双系统可能被破坏 |

> `✅` = 实机验证通过；`❓` = 未验证，不代表一定不能用；`❌` = 已验证不可用；`⚠️` = 能用但有注意事项。

---

## 3. 小白名词小课堂

不需要背，遇到看不懂的词回来查。

| 名词 | 你可以把它想成 | 在这台平板上具体是什么 |
|---|---|---|
| **fastboot** | 刷机模式，电脑通过 USB 给平板“换启动文件” | 关机后按住 **电源 + 音量减** 进入 |
| **boot 分区 / `boot_a`** | 启动钥匙 | 里面装着内核、设备树、initramfs；刷它就能换系统 |
| **内核（kernel）** | 硬件和软件之间的总管家 | Linux 6.17，负责驱动屏幕、Wi-Fi、触摸等 |
| **设备树（DTB）** | 硬件户型图 | 告诉内核“屏幕接在哪个口、触摸接在哪个口” |
| **initramfs** | 临时启动工具箱 | 开机最早期加载，负责找到真正的根文件系统 |
| **rootfs / 根文件系统** | 系统本体 | 你看到的 Ubuntu 文件、桌面、软件都在这里 |
| **固件（firmware）** | 芯片内部的小程序 | Wi-Fi、蓝牙芯片启动时加载 |
| **BDF / regdb** | Wi-Fi 的天线校准表和频道规则 | 5G 信号强弱、能不能用某些信道全靠它 |
| **SSH** | 用另一台电脑远程操作平板 | 通过 USB 网络或 Wi-Fi 连进来敲命令 |
| **slot A / `boot_a`** | 启动槽位 | 这台设备的 Android 和 Ubuntu 都从 A 槽启动 |
| **Magisk** | Android 的 root 工具 | Android 侧用它安装“切回 Ubuntu”的模块 |
| **UCM** | 声卡的路由说明书 | 告诉系统声音从哪颗功放、哪个声道出来 |

---

## 4. 第一次开机（系统已装好）

> 这一章假设平板已经刷好 Ubuntu，你只需要使用。

### 4.1 开机、关机、强制重启

**开机**：长按电源键，看到小米 logo 后松手，等待 Ubuntu 登录界面。

**正常关机**：点右上角电源菜单 → 关机；或短按电源键进入待机后，长按电源键关机。

**强制重启**（卡死、黑屏、没反应时）：

> 长按电源键 **15～20 秒**，直到屏幕完全黑掉，再松手，重新按电源键开机。

**进入 fastboot**（只有刷机时才用）：

> 先关机，然后按住 **电源键 + 音量减键** 不放，直到出现 fastboot 画面。

### 4.2 登录桌面

出现 GDM 登录界面后：

1. 点你的用户名；
2. 输入安装时设置的密码；
3. 回车进入 GNOME 桌面。

> 如果你拿到的是别人装好的机器，用户名和密码请问部署者。本项目默认通过 `root` 账户做 SSH 管理，但桌面日常账户由安装者创建。

### 4.3 第一次连 Wi-Fi

1. 点屏幕右上角的网络图标；
2. 选择你的 Wi-Fi；
3. 输入密码；
4. 连上后打开浏览器，随便访问一个网页确认能上网。

> 如果 5G Wi-Fi 信号很弱，先看 [9.8](#98-5g-wi-fi-信号很弱)，不要急着重装系统。

### 4.4 打开终端，做一次健康检查

在桌面按 `Ctrl + Alt + T`（需要外接键盘），或在应用列表里搜索“Terminal / 终端”。

把下面整段复制进终端，回车：

```bash
echo "===== 系统版本 ====="
cat /etc/os-release | head -3
uname -r
echo "===== 磁盘 ====="
df -h /
echo "===== 内存 ====="
free -h
echo "===== 显示 ====="
cat /sys/class/drm/card0-DSI-1/status 2>/dev/null
echo "===== 背光 ====="
cat /sys/class/backlight/*/brightness 2>/dev/null
echo "===== 声卡 ====="
cat /proc/asound/cards
echo "===== 网络 ====="
ip -br addr
echo "===== 蓝牙 ====="
hciconfig -a 2>/dev/null | head -5
```

正常情况应该看到：

- 系统是 Ubuntu 26.04；
- `/` 有剩余空间；
- `card0-DSI-1` 显示 `connected`；
- 背光有数值；
- 声卡里有 `Xiaomi-Pad-6-Max`；
- `wlp1s0` 或 `usb0` 有 IP；
- 蓝牙地址是 `F4:1A:9C:8B:13:12`，状态 `UP RUNNING`。

### 4.5 修改密码

在终端执行：

```bash
passwd
```

先输入当前密码，再输入两遍新密码。

> 如果你是通过 `root` SSH 登录的，也建议改掉默认密码，并且不要把 SSH 暴露到公网。

### 4.6 安装常用软件

Ubuntu 26.04 自带“软件中心”，也可以命令行：

```bash
sudo apt update
sudo apt install htop vlc
```

`htop` 是看 CPU/内存的工具，`vlc` 是播放器。按需安装即可。

---

## 5. 连接平板：USB、Wi-Fi、串口

新手最常用的是 **USB 数据线 + SSH**。它不依赖 Wi-Fi，系统网络没起来也能用。

### 5.1 用 USB-C 数据线连接（推荐）

准备一根**支持数据传输**的 USB-C 线（很多充电线只能充电，不能用）。

连接后，平板会虚拟出一块“USB 网卡”：

- 平板侧地址：`192.168.42.2`
- 电脑侧网卡名：通常是 `enx021122334401`
- 电脑侧地址：由平板自动分配

#### 在 Linux 电脑上

打开终端：

```bash
ip -br addr
```

看到 `enx021122334401` 或类似的 `enx...` 网卡后：

```bash
ssh root@192.168.42.2
```

第一次连接会提示 `The authenticity of host ... can't be established`，输入 `yes` 回车，再输入密码。

#### 在 Windows 电脑上

Windows 10/11 通常会自动识别 RNDIS 网卡。打开 PowerShell：

```powershell
ssh root@192.168.42.2
```

如果提示找不到 `ssh`，在“设置 → 应用 → 可选功能”里安装“OpenSSH 客户端”。

如果设备管理器里出现未知的“USB 以太网”设备，右键更新驱动，选择“网络适配器 → Microsoft → USB RNDIS Adapter”。

#### 在 macOS 上

macOS 对 RNDIS 支持不好，优先用 Wi-Fi SSH，或者给平板接 USB 键盘直接操作。

### 5.2 用 Wi-Fi 连接

如果平板已经连上 Wi-Fi，并且部署过固定 MAC，地址通常是：

```bash
ssh root@192.168.9.170
```

不确定 IP 时：

1. 在平板终端执行 `ip -br addr`，看 `wlp1s0` 后面的地址；
2. 或者登录路由器后台，找主机名类似 `ubuntu` 的设备；
3. 然后 `ssh 用户名@那个IP`。

### 5.3 用 USB 串口控制台（救急）

当 Wi-Fi 没起来、SSH 连不上，但平板还能开机时，USB 串口是最后的救命通道。

平板会虚拟出一个串口设备：

- Linux：`/dev/ttyACM0`
- Windows：设备管理器里会出现一个 COM 口

Linux 下用：

```bash
sudo apt install screen
sudo screen /dev/ttyACM0 115200
```

或者：

```bash
sudo apt install picocom
sudo picocom -b 115200 /dev/ttyACM0
```

Windows 下用 PuTTY，选择对应的 COM 口，波特率 `115200`。

退出 `screen`：按 `Ctrl + A`，再按 `K`，然后按 `Y`。

> 串口控制台在系统启动阶段就能看到内核日志，适合排查黑屏、驱动加载失败。

### 5.4 接 USB 键盘和鼠标

用一个 USB-C 扩展坞，接普通 USB 键盘、鼠标、U 盘。

建议新手常备：

- 一个 USB-C 转 USB-A 的转接头；
- 一个有线或无线 USB 键盘；
- 一个 U 盘（备份文件、救急用）。

### 5.5 在电脑和平板之间传文件

从电脑传到平板：

```bash
scp 本地文件 root@192.168.42.2:/root/
```

从平板传到电脑：

```bash
scp root@192.168.42.2:/root/文件 ./
```

传整个文件夹：

```bash
scp -r 本地文件夹 root@192.168.42.2:/root/
```

---

## 6. 日常使用

### 6.1 显示、分辨率、刷新率、亮度

- **分辨率**：默认 2880×1800。
- **刷新率**：设置 → 显示 → 刷新率，可选 120/90/60/50/48/30Hz。日常用 120Hz 更顺滑，省电可以选 60Hz。
- **缩放**：14 英寸高分屏建议把“缩放”调到 150%～200%，字才不会太小。
- **亮度**：设置 → 电源 → 亮度滑块，或点右上角系统菜单里的亮度条。
- **自动亮度**：暂不可用，需要手动调。

**偶发黑屏 / 屏幕右侧花边**：

这是 DSI 显示初始化的老问题，不是你的操作坏了。处理顺序：

1. 短按电源键待机，再短按唤醒；
2. 还不恢复就重启；
3. 通过 SSH 执行 `sudo systemctl restart gdm`（会退出当前桌面会话，相当于重新登录）。

### 6.2 声音

- 右上角系统菜单有音量滑块；
- 设置 → 声音 → 测试，可以分别测试左/右声道；
- 外放正常，左右声道是分开的。

**注意：**

1. **音量键暂时无效**。这是为了修电源键而禁用 `gsd-media-keys` 的副作用，请用屏幕音量滑块。
2. **不要长时间满音量播放**。当前没有加载扬声器保护 DSP，UCM 已把模拟增益限制在较安全的范围，但满音量长时间使用仍有风险，建议不超过 70%。
3. 蓝牙耳机、有线耳机、麦克风录音尚未验证，不要默认它们可用。

如果完全没声音，看 [9.6](#96-完全没声音)；如果只有一边有声，看 [9.7](#97-只有一边声道有声音)。

### 6.3 Wi-Fi

- 支持 2.4G 和 5G；
- 正常近场 5G 应该能看到 `-20 dBm` 左右、速率 `2401 Mbps`；
- 2.4G 正常约 `-30 dBm`、`270 Mbps`。

查看当前连接：

```bash
iw dev wlp1s0 link
nmcli device status
```

**不要做的事：**

- 不要手动替换 `/lib/firmware/ath11k/WCN6855/` 下的固件；
- 不要卸载 `linux-firmware`；
- 不要照抄别的机器的 MAC 地址或 BDF 文件。

系统里已经装了固件保护服务，`apt upgrade` 后会自动把厂商固件还原。检查它是否正常：

```bash
systemctl status yudi-wifi-firmware-guard
```

如果 5G 突然变弱，看 [9.8](#98-5g-wi-fi-信号很弱)。

### 6.4 蓝牙

打开设置 → 蓝牙，打开开关，搜索并配对设备。

命令行查看：

```bash
bluetoothctl show
bluetoothctl devices
```

正常情况下会看到：

```text
Controller F4:1A:9C:8B:13:12
Powered: yes
```

如果 `hciconfig` 显示 `DOWN RAW`，说明蓝牙地址没写进去，看 [9.10](#910-蓝牙没有-controller--hci0-down-raw)。

### 6.5 电源键、待机、合盖

- **短按电源键**：进入待机（屏幕熄灭，系统休眠）；
- **再短按**：唤醒；
- **长按电源键**：关机；
- **合上磁吸保护套**：待机；
- **打开保护套**：唤醒。

验证待机日志：

```bash
journalctl -b | grep -E "PM: suspend (entry|exit)"
```

看到 `PM: suspend entry (deep)` 和 `PM: suspend exit` 就说明正常。

**如果唤醒后屏幕停在日志、看不到桌面：**

这是 fbcon 还占着显示、GNOME 没拿回 DRM 导致的。开机守卫已经会在每次启动时自动解绑 fbcon。临时恢复可以执行：

```bash
sudo loginctl unlock-session 1
sudo sh -c 'echo 0 > /sys/class/vtconsole/vtcon1/bind'
sudo systemctl restart gdm    # 仍不恢复时
```

> 内核日志里出现 `disp_cc_mdss_* status stuck at 'on'` 的 WARNING，是 MSM DSI 时钟的已知问题，不影响 suspend 本身；屏幕日志被 fbcon 覆盖才是桌面回不来的直接原因。

**如果短按电源键直接关机，或按了没反应：**

说明电源键策略没装好。在电脑上执行（需要仓库和 SSH）：

```bash
DEV=root@192.168.42.2 scripts/install-device-config.sh
```

**如果待机后唤不醒，或重启直接进 fastboot：**

这是 ABL 把启动槽标记成“不可启动”导致的。进入 fastboot 后执行：

```bash
fastboot --set-active=a
fastboot reboot
```

### 6.6 触摸和手写笔

- 十点触摸正常，坐标已校准；
- 手写笔能被系统识别为输入设备，但坐标映射还没有完整实测，暂时不要依赖手写笔做精细操作；
- 如果触摸位置整体错位，通常是刷了旧镜像，重刷 v94 或更新版本即可。

### 6.7 双系统切换（Ubuntu ↔ Android）

两个系统都从 `boot_a` 启动，切换的本质是“把目标系统的 boot 镜像写进 `boot_a`，校验后重启”。

#### Ubuntu → Android

在 Ubuntu 桌面搜索“**重启到 Android**”，双击图标，输入密码确认。

或者终端执行：

```bash
sudo yudi-switch to-android
```

#### Android → Ubuntu

在 Android 上打开 **Magisk** → 模块 → `yudi_boot_ubuntu` → 点“操作”按钮。

或者 Android 终端（需要 root）：

```bash
su -c boot-ubuntu
```

#### 查看当前状态

```bash
sudo yudi-switch status
```

正常输出类似：

```text
boot_a     /dev/sde14 (201326592 bytes)
live       ubuntu
ubuntu     ready, MATCHES boot_a
android    ready
```

#### 重要限制

- **不要升级 Android 系统（OTA）**。Android 侧已经冻结更新器，升级可能切槽或改分区，破坏双系统。
- 切换脚本会校验镜像 SHA256、回读比对，失败会自动回滚，不会重启。
- 如果切换被拒绝，说明镜像库和设备当前 `boot_a` 不一致，需要重新导入镜像（见 [9.13](#913-双系统切换被拒绝)）。
- Android 侧必须有 root（Magisk），否则只能从 Ubuntu 单向往 Android 切。

### 6.8 外接键盘、鼠标、U 盘

- 用 USB-C 扩展坞接键盘鼠标，即插即用；
- U 盘一般会自动挂载，在文件管理器左侧能看到；
- 外接显示器暂时不可用（DP altmode 未打通），不要在这上面浪费时间。

### 6.9 存储空间

这台机器 Ubuntu 根分区不大，系统本身和常用软件够用，但不适合囤大量视频。

查看剩余空间：

```bash
df -h /
```

大文件建议放 U 盘或移动硬盘，不要塞满根分区。

---

## 7. 系统维护

### 7.1 更新软件

普通更新：

```bash
sudo apt update
sudo apt upgrade
```

彻底更新：

```bash
sudo apt update
sudo apt full-upgrade
```

更新后重启：

```bash
sudo reboot
```

**注意事项：**

- 更新 `linux-firmware` 可能覆盖 Wi-Fi 厂商固件，但 `yudi-wifi-firmware-guard` 会自动还原；
- 更新后检查一下保护服务：

```bash
systemctl status yudi-wifi-firmware-guard
```

- 不要卸载 `linux-firmware`、`linux-firmware-qualcomm-wireless`；
- 不要随便安装“主线内核”或“第三方内核包”，这台机器用的是自己构建的 boot 镜像，装了也不会自动切换，反而可能混淆。

### 7.2 查看系统状态和日志

```bash
# 当前内核
uname -r

# 系统版本
cat /etc/os-release

# 启动用了多久、哪里慢
systemd-analyze
systemd-analyze blame | head -20

# 本次启动的错误日志
journalctl -b -p err

# 内核日志最后 50 行
sudo dmesg -T | tail -50

# 待机/唤醒记录
journalctl -b | grep -E "PM: suspend|Power key"

# 声音相关
cat /proc/asound/cards
wpctl status
```

### 7.3 备份个人文件

最简单：把 `home` 目录拷到 U 盘或另一台电脑。

```bash
# 挂载 U 盘后，假设 U 盘在 /media/你的用户名/USB
rsync -av --progress ~/ /media/你的用户名/USB/backup/
```

只备份文档、图片、代码：

```bash
rsync -av ~/Documents ~/Pictures ~/Projects /media/你的用户名/USB/backup/
```

### 7.4 添加用户、修改密码

添加一个新用户：

```bash
sudo adduser 新用户名
sudo usermod -aG sudo 新用户名
```

修改某个用户的密码：

```bash
sudo passwd 用户名
```

### 7.5 清理空间

```bash
# 看谁占空间
df -h
sudo du -xh / | sort -h | tail -20

# 清理 apt 缓存
sudo apt clean
sudo apt autoremove

# 限制日志大小
sudo journalctl --vacuum-size=200M
```

### 7.6 时间和时区

```bash
timedatectl
sudo timedatectl set-timezone Asia/Shanghai
sudo timedatectl set-ntp true
```

### 7.7 常用服务管理

```bash
# 看服务状态
systemctl status 服务名

# 重启桌面登录管理器
sudo systemctl restart gdm

# 重启网络
sudo systemctl restart NetworkManager

# 查看固件保护服务
systemctl status yudi-wifi-firmware-guard
```

---

## 8. 从零安装 / 换一台设备（高风险）

> **警告：这一章会改分区表，操作不当会丢数据、开不了机。**
>
> 第一次操作请找有经验的人陪同，并且先把第 8.3 节的备份做完。
>
> 如果你只是使用现成设备，可以跳过本章。

### 8.0 整体流程

```text
确认型号 → 解锁 bootloader → 备份原厂分区 → 缩小 userdata 并新建 yudi-root
→ 写入 Ubuntu rootfs → 刷入 boot_a → 首次启动验证
→ 部署电源/声音/网络/双系统配置 → 安装 Android 侧 Magisk 模块
```

### 8.1 准备清单

**硬件：**

- 一台 Linux 电脑（Ubuntu 最省事）；
- 一根支持数据传输的 USB-C 线；
- USB-C 扩展坞、USB 键盘（救急用）；
- 平板电量 50% 以上；
- 一个移动硬盘或大 U 盘（备份原厂分区）。

**软件（Linux 电脑）：**

```bash
sudo apt update
sudo apt install -y \
  android-tools-adb android-tools-fastboot \
  build-essential git bc bison flex libssl-dev libncurses-dev \
  device-tree-compiler cpio python3 python3-pip \
  gcc-aarch64-linux-gnu gdisk e2fsprogs rsync
```

**文件：**

- 可用的 boot 镜像：推荐 `boot-yudi-v94-wifi.img`（含 v93 音频内核 + 5G 修复）；
- Ubuntu rootfs：`ubuntu-26.04-yudi-rootfs.img` 或打包好的 `ubuntu-rootfs.tar.gz`；
- 原厂 `boot_a` 备份、`vendor_boot_a` 备份、`vbmeta_a` 备份；
- GPT 备份（主 GPT + 备份 GPT）。

> 仓库不包含厂商固件、内核镜像和任何设备唯一数据（MAC、序列号、校准数据）。这些需要你自己从原厂固件或本机备份中获取。

### 8.2 解锁 bootloader

如果 `fastboot devices` 能看到设备，并且 `fastboot getvar unlocked` 返回 `yes`，说明已经解锁，跳过。

否则需要：

1. 在小米账号里申请解锁权限；
2. 使用小米官方解锁工具（Mi Unlock）；
3. 按提示绑定账号，通常需要等待一段时间；
4. 解锁会**清空所有数据**。

> 解锁有风险，也可能影响保修。请自行评估。

### 8.3 备份（只做一次，必须做）

在 Android root 下，把关键分区备份到 `/sdcard`，再拷到电脑。

```bash
# 分区表
sgdisk --backup=/sdcard/gpt-backup.bin /dev/block/sda

# 启动相关分区
dd if=/dev/block/by-name/boot_a        of=/sdcard/boot_a-orig.img
dd if=/dev/block/by-name/vendor_boot_a of=/sdcard/vendor_boot_a-orig.img
dd if=/dev/block/by-name/vbmeta_a      of=/sdcard/vbmeta_a-orig.img
```

然后把 `/sdcard/*.img` 和 `gpt-backup.bin` 拷到电脑，校验：

```bash
sha256sum boot_a-orig.img vendor_boot_a-orig.img vbmeta_a-orig.img gpt-backup.bin
```

**没有备份，不要继续。**

> 如果 Android 里没有 `sgdisk`，可以先通过 Magisk 模块/Termux 安装 `gdisk` 和 `e2fsprogs`，或者在电脑上读取/备份分区表。

### 8.4 新建 yudi-root 分区

Ubuntu 需要一个独立分区，通常命名为 `yudi-root`，从 `userdata` 里缩出来。

> 这一步是破坏性操作。分区表改错，Android 和 Ubuntu 都可能起不来。

#### 做法 A：固件版本完全一致（推荐）

如果目标设备和本项目的原厂固件版本一致（MIUI V14.0.6.0.TMHCNXM），可以直接写入项目已生成的 GPT：

```bash
# 在 Android root 下，把 gpt-head-new.bin / gpt-tail-new.bin 放到 /sdcard
dd if=/sdcard/gpt-head-new.bin of=/dev/block/sda bs=512 seek=0 conv=fsync

# 计算备份 GPT 的位置：磁盘总扇区数 - 备份 GPT 占用扇区数
# 如果 blockdev 不支持 --getsz，用：SECTORS=$(cat /sys/block/sda/size)
SECTORS=$(blockdev --getsz /dev/block/sda)
TAIL_SECTORS=$(( $(wc -c < /sdcard/gpt-tail-new.bin) / 512 ))
dd if=/sdcard/gpt-tail-new.bin of=/dev/block/sda bs=512 \
   seek=$((SECTORS - TAIL_SECTORS)) conv=fsync

sync
```

写入后立刻核对：

```bash
sgdisk -p /dev/block/sda
ls -l /dev/block/by-name/yudi-root
```

应该能看到 `yudi-root` 分区，大小约 1152 MiB。

> **不要照抄 `/dev/sda36` 这种分区号。** 不同分区表里编号可能不同，统一用 `/dev/block/by-name/yudi-root` 最稳。

#### 做法 B：固件版本不同（不建议新手操作）

需要用 `sgdisk` 手工缩小 `userdata`，再新建分区。这里有两个坑：

1. `userdata` 是 F2FS，F2FS **不支持在线缩容**，必须先备份数据、重建文件系统；
2. 缩容后 Android 首次启动可能触发文件系统检查甚至格式化。

如果你不熟悉这些，**不要自己做**，找有经验的人协助，或者先备份全部数据再操作。

新建分区时：

- 分区名必须是 `yudi-root`；
- 大小至少能装下 rootfs；
- 类型用 Linux filesystem。

#### 格式化并写入 rootfs

```bash
# 确认分区存在
ls -l /dev/block/by-name/yudi-root

# 格式化为 ext4
mkfs.ext4 -L yudi-root /dev/block/by-name/yudi-root

# 挂载
mkdir -p /mnt/yudi-root
mount -t ext4 /dev/block/by-name/yudi-root /mnt/yudi-root
```

> 如果 Android 里提示找不到 `mkfs.ext4`，可以在电脑上先做好 ext4 镜像，再按“方式 2”写入；或者用 Magisk 模块/Termux 安装 `e2fsprogs`。

然后二选一：

**方式 1：tar 包（推荐，最稳）**

```bash
tar -C /mnt/yudi-root -xf /sdcard/ubuntu-rootfs.tar.gz
sync
umount /mnt/yudi-root
```

**方式 2：镜像文件**

```bash
# 先看分区到底多大
blockdev --getsize64 /dev/block/by-name/yudi-root

# 再看镜像多大
ls -l /sdcard/ubuntu-26.04-yudi-rootfs.img
```

> **重要：仓库里的 `ubuntu-26.04-yudi-rootfs.img` 是 8 GiB 的 ext4 文件系统镜像。**
>
> 如果你按 1152 MiB 建分区，**绝对不能**直接 `dd` 这个 8 GiB 镜像进去，会写坏分区。
>
> 只有分区大小 ≥ 镜像大小时才能 `dd`：

```bash
dd if=/sdcard/ubuntu-26.04-yudi-rootfs.img \
   of=/dev/block/by-name/yudi-root bs=4M conv=fsync
sync
```

如果不确定，优先用 tar 方式。

### 8.5 刷入 boot 镜像

在电脑上，确认设备在 fastboot：

```bash
fastboot devices
```

刷入：

```bash
fastboot flash boot_a /path/to/boot-yudi-v94-wifi.img
fastboot reboot
```

> 只刷 `boot_a`。不要刷 `boot_b`、`vendor_boot`、`vbmeta`、`super`。
>
> 如果出现 `SendBuffer() Protocol error`，换一个 USB 口、换一根线，重新进 fastboot 再试。

### 8.6 首次启动验证

重启后耐心等待。首次启动可能黑屏一小会儿，这是正常的。

用 USB 线连电脑，尝试：

```bash
ssh root@192.168.42.2
```

登录后逐项检查：

```bash
uname -r
cat /sys/class/drm/card0-DSI-1/status
cat /sys/class/backlight/*/brightness
ip -br addr
cat /proc/asound/cards
hciconfig -a
```

确认：

- 内核版本正确；
- 显示 `connected`；
- 背光有值；
- `usb0` 是 `192.168.42.2`；
- 声卡是 `Xiaomi-Pad-6-Max`；
- 蓝牙控制器能起来。

### 8.7 部署设备配置

在电脑上，进入仓库目录，按顺序执行。

**电源键 / 合盖 / 声音 UCM / libcanberra：**

```bash
DEV=root@192.168.42.2 scripts/install-device-config.sh
```

**Wi-Fi 固件保护：**

```bash
# 通过 USB 网络连接（推荐）
DEV=root@192.168.42.2 scripts/install-wifi-firmware-guard.sh

# 如果已经配好 Wi-Fi，也可以走 Wi-Fi
# DEV=root@192.168.9.170 scripts/install-wifi-firmware-guard.sh
```

> 这个脚本只负责“保护”已有厂商固件，不负责首次安装。首次必须用含厂商固件的 v94 镜像/initramfs，否则脚本会校验失败。

**双系统切换（Ubuntu 侧）：**

```bash
UB=/path/to/boot-yudi-v94-wifi.img \
AN=/path/to/boot_a-stock-or-magisk.img \
DEV=root@192.168.42.2 \
scripts/install-switch.sh
```

> `UB` 是 Ubuntu 的 boot 镜像，`AN` 是 Android 的 boot 镜像。不要用仓库里的默认路径，按你自己的文件位置填。

**Android 侧 Magisk 模块：**

```bash
UB=/path/to/boot-yudi-v94-wifi.img \
AN=/path/to/boot_a-stock-or-magisk.img \
scripts/build-magisk-module.sh
```

生成 `out/yudi_boot_ubuntu-v0.1.zip`，拷到 Android，在 Magisk 里安装，重启。

### 8.8 音频模块（如果新 rootfs 没有声音）

音频驱动模块在 rootfs 里，不在 boot 镜像里。如果新系统没有声音，先确认：

```bash
lsmod | grep cs35l41
cat /proc/asound/cards
```

如果没有 `cs35l41` 模块，在内核源码目录构建并安装：

```bash
cd linux-sm8450-yudi
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 \
     M=sound/soc/codecs snd-soc-cs35l41.ko

scp sound/soc/codecs/snd-soc-cs35l41.ko root@192.168.42.2:/tmp/

ssh root@192.168.42.2 '
  cp -f /tmp/snd-soc-cs35l41.ko /lib/modules/$(uname -r)/kernel/sound/soc/codecs/
  depmod -a
  reboot'
```

UCM 配置由 `install-device-config.sh` 安装，它会同时装 `libcanberra-pulse`。

### 8.9 自己构建 boot 镜像（进阶）

只有需要改内核/设备树/initramfs 时才做。

> 下面的命令假设你已经有一份可编译的 `linux-sm8450-yudi` 内核树，并且 `scripts/mk-initramfs-local.sh` 里的路径与你的环境一致。普通用户请直接用预编译的 `boot-yudi-v94-wifi.img`，不要自己构建。

#### 8.9.1 编译内核

```bash
cd linux-sm8450-yudi
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- Image.gz
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules
```

#### 8.9.2 编译 DTB 并转成 ABL 可用格式

```bash
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     qcom/sm8475-xiaomi-yudi.dtb

cd ..
bash scripts/mk-yudi-abl-dtb.sh output/boot/yudi-abl-new.dtb
```

#### 8.9.3 构建 initramfs（最容易踩坑）

**模块目录名必须和内核的 `kernelrelease` 完全一致。**

`scripts/mk-initramfs-local.sh` 会用当前内核源码的 `make kernelrelease` 自动生成模块目录名，**不会读取你手动传入的 `KREL` 环境变量**。所以：

> 旧版 `INSTALL-QUICKSTART.md` 里让你手动传 `KREL=` 的写法，在当前脚本上不生效；请以本节为准。

- 如果 `Image.gz` 和当前源码是同一个提交，直接运行：

```bash
OUT=output/initramfs/yudi-initramfs-new.cpio.gz \
bash scripts/mk-initramfs-local.sh
```

- 如果 `Image.gz` 是旧提交构建的，先把源码切到那个提交，或者基于一个**已验证能启动的 initramfs** 解包，只替换 `init` 脚本后重新打包，保证 `lib/modules/<版本>` 与 Image 一致。

验证模块目录名：

```bash
# 看 initramfs 里的目录
ls lib/modules/

# 看某个模块实际要求的版本
modinfo -F vermagic lib/modules/*/kernel/drivers/gpu/drm/panel/panel-xiaomi-m80.ko
```

如果 `KREL` 不对，开机会黑屏、USB 无设备、没有任何日志。

#### 8.9.4 打包 boot 镜像

```bash
python3 tools/aosp-mkbootimg/mkbootimg.py \
  --header_version 2 \
  --base 0x00000000 \
  --kernel linux-sm8450-yudi/arch/arm64/boot/Image.gz \
  --ramdisk output/initramfs/yudi-initramfs-new.cpio.gz \
  --dtb output/boot/yudi-abl-new.dtb \
  --kernel_offset 0x8000 \
  --ramdisk_offset 0x01000000 \
  --tags_offset 0x100 \
  --dtb_offset 0x01f00000 \
  --pagesize 4096 \
  --cmdline "earlycon=simplefb keep_bootcon console=tty0 console=ttyGS0,115200 ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused rootwait panic=0" \
  --output output/boot/boot-yudi-new.img
```

加 AVB hash footer：

```bash
python3 tools/avb/avbtool.py add_hash_footer \
  --image output/boot/boot-yudi-new.img \
  --partition_name boot \
  --partition_size 201326592 \
  --algorithm NONE \
  --rollback_index 0
```

注意：

- **不要**在 cmdline 或 DTS 的 `/chosen/bootargs` 里加 `initcall_blacklist=simplefb_driver_init`，否则早期显示全黑；
- DTB 的 `bootargs` 和 boot 镜像的 cmdline 会**拼接**，排查黑屏时两处都要看；
- `tools/aosp-mkbootimg` 和 `tools/avb/avbtool.py` 来自 AOSP/AVB，不在本仓库里，需要自己获取。

### 8.10 回滚

**回滚 Ubuntu 到 Android：**

```bash
fastboot flash boot_a /path/to/boot_a-orig.img
fastboot reboot
```

**回滚 Ubuntu boot 到上一版：**

```bash
fastboot flash boot_a /path/to/上一版boot.img
```

**不要**为了回滚 Android 去恢复原厂 GPT，否则会删掉 `yudi-root` 分区，Ubuntu 数据全丢。

---

## 9. 常见问题排查

> 排查原则：**先看现象，再找证据，最后动手。** 不要一上来就重刷。

### 9.1 刷入后黑屏，USB 无设备，SSH 不通

**现象**：开机黑屏，电脑 `lsusb` 看不到设备，串口也没有输出。

**最可能原因**：initramfs 里的模块目录名和内核版本不一致，导致所有模块加载失败，连 USB 和存储都没起来。

**处理：**

1. 如果你只是刷了现成镜像：重新刷回已知可用的 v94，确认镜像完整；
2. 如果你自己构建了镜像：检查 `KREL`，按 [8.9.3](#893-构建-initramfs最容易踩坑) 重新生成 initramfs；
3. 确认没有把 22 MB 的 slim 镜像和 192 MiB 的完整镜像搞混，刷入分区大小要匹配。

### 9.2 有小米 logo，之后黑屏，但能进桌面

**最可能原因**：DTS 的 `/chosen/bootargs` 里硬编码了 `initcall_blacklist=simplefb_driver_init`，早期显示被禁用。

**处理：**

- 普通用户：重刷 v91 之后的镜像；
- 开发者：从 DTS 删除这行，重新编译 DTB 和 boot 镜像；
- 注意 DTB 的 `bootargs` 优先级很高，只改 `mkbootimg` 的 `--cmdline` 可能没用。

### 9.3 桌面偶发黑屏 / 屏幕右侧花边

**原因**：DSI 模式/时钟初始化的老问题。

**处理：**

1. 短按电源键待机，再唤醒；
2. 重启；
3. SSH 执行 `sudo systemctl restart gdm`。

如果频繁出现，记录 `dmesg` 里的 `clk_branch_toggle` 告警，反馈给维护者。

### 9.4 短按电源键直接关机，或完全没反应

**原因**：`gsd-media-keys` 在 Wayland 下持有电源键 inhibitor，但抓不到按键，导致 logind 的行为被阻塞。

**处理：**

```bash
DEV=root@192.168.42.2 scripts/install-device-config.sh
```

然后验证：

```bash
busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
  org.freedesktop.login1.Manager HandlePowerKey

systemd-inhibit --list | grep -c handle-power-key
```

期望 `HandlePowerKey` 是 `"suspend"`，inhibitor 数量是 `0`。

如果日志里出现 `Unit suspend.target is masked, refusing operation`，说明休眠目标被禁用了，先解除：

```bash
sudo systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target
```

> 根分区镜像已内置 `yudi-power-key-guard.service`，每次开机自动恢复上述配置；一般不需要手动执行。手动部署时运行 `install-device-config.sh` 也会安装并启用它。

副作用：音量键/媒体键失效。

### 9.5 待机后唤不醒 / 重启直接进 fastboot

**原因**：ABL 会把 A/B 槽标记为不可启动，而 Linux 不会回写“启动成功”标志。

**处理：**

1. 按住电源键 15～20 秒强制关机；
2. 按住电源 + 音量减进入 fastboot；
3. 执行：

```bash
fastboot --set-active=a
fastboot reboot
```

### 9.6 完全没声音

按顺序检查：

```bash
# 1. 声卡是否存在
cat /proc/asound/cards

# 2. PipeWire 是否正常
wpctl status

# 3. 音频模块是否加载
lsmod | grep cs35l41

# 4. 测试按钮依赖的包
dpkg -l libcanberra-pulse

# 5. 音量是否静音
wpctl get-volume @DEFAULT_AUDIO_SINK@
```

处理：

- 没有 `Xiaomi-Pad-6-Max` 声卡：检查设备树/内核是否含音频改动，重刷 v93 之后的镜像；
- 没有 `cs35l41` 模块：按 [8.8](#88-音频模块如果新-rootfs-没有声音) 安装模块；
- 没有 `libcanberra-pulse`：在平板上执行 `sudo apt install libcanberra-pulse`；
- UCM 缺失：在电脑上执行 `DEV=root@192.168.42.2 scripts/install-device-config.sh`；
- 音量被静音：在右上角音量菜单里取消静音，或 `wpctl set-mute @DEFAULT_AUDIO_SINK@ 0`。

### 9.7 只有一边声道有声音

**原因**：8 颗功放的 TDM 接收槽位没按左右声道分配，或者 UCM 没装好。

**处理：**

1. 重新执行 `DEV=... scripts/install-device-config.sh`；
2. 重启；
3. 在设置 → 声音 → 测试里分别点“左前”“右前”确认。

如果仍然只有一边，检查功放是否都 probe：

```bash
dmesg | grep -i cs35l41
grep cs35l41 /proc/interrupts
```

### 9.8 5G Wi-Fi 信号很弱

**现象**：2.4G 正常，5G 只有 `-80 dBm`，或者根本扫不到。

**原因**：Wi-Fi 固件被换回上游通用版本，BDF/regdb 不匹配。

**处理：**

```bash
# 看保护服务状态
systemctl status yudi-wifi-firmware-guard

# 手动跑一次修复
sudo /usr/local/sbin/yudi-wifi-firmware-guard

# 看当前连接
iw dev wlp1s0 link
```

如果还是弱：

1. 确认 `/lib/firmware/ath11k/WCN6855/hw2.0/` 下四个文件是厂商版本；
2. 重新刷 v94 或更新镜像；
3. 不要单独替换某一个文件，`amss`、`board-2`、`regdb` 必须成套。

### 9.9 Wi-Fi MAC / IP 每次重启都变

**原因**：ath11k 固件每次启动生成的“永久 MAC”本身会变，`cloned-mac-address=permanent` 无效。

**处理**：给每个 Wi-Fi 连接设置字面量固定 MAC（**换成你自己的 MAC，不要照抄**）：

```bash
# 把 FIXED 换成你自己的 Wi-Fi MAC，不要照抄示例
FIXED=00:03:7f:12:27:ed
nmcli -t -f NAME,TYPE con show | grep ':802-11-wireless$' | cut -d: -f1 |
while IFS= read -r c; do
  sudo nmcli con modify "$c" wifi.cloned-mac-address "$FIXED"
done
sudo systemctl restart NetworkManager
```

固定 IP 也可以在 NetworkManager 里把连接改成 `ipv4.method=manual`，填地址、网关、DNS。

### 9.10 蓝牙没有 controller / hci0 DOWN RAW

**现象**：

```text
hciconfig hci0
  BD Address: 00:00:00:00:5A:AD
  DOWN RAW
btmgmt info -> Index list with 0 items
```

**原因**：设备树里没有写本机蓝牙地址，驱动把控制器标记为未配置。

**处理：**

- 普通用户：重刷包含蓝牙修复的 v84 之后镜像（v94 已包含）；
- 开发者：在 DTS 的蓝牙节点加入本机地址（小端格式），重新编译 DTB 和 boot 镜像。

地址要从 Android 侧的 `dumpsys bluetooth_manager` 获取，**不要照抄别的机器**。

验证：

```bash
hciconfig -a
btmgmt info
```

期望 `UP RUNNING`，`Index list with 1 item`。

### 9.11 触摸位置错位

**原因**：旧镜像的触摸坐标没有做 90° 转置。

**处理：**

- 重刷 v94 或更新镜像；
- 开发者确认驱动里有 `nvt_rotate_xy()`，并且 DTS 里没有重复的 `touchscreen-inverted-x`。

### 9.12 开机瞬间满亮度，随后变暗

**原因**：旧 initramfs 里把背光直接写成了最大亮度。

**处理：** 重刷 v87 之后的镜像（v94 已修复）。

### 9.13 双系统切换被拒绝

**现象**：`yudi-switch` 报镜像不匹配，或“当前 boot_a 不是已知镜像”。

**原因**：镜像库里的 boot 镜像和设备当前 `boot_a` 不一致，比如你手动刷过机、重打过 Magisk 补丁、升级了 Ubuntu boot。

**处理：**

```bash
# Ubuntu 侧更新镜像库
sudo yudi-switch import-ubuntu /path/to/新ubuntu-boot.img
sudo yudi-switch import-android /path/to/新android-boot.img

# 查看状态
sudo yudi-switch status
```

然后重新构建并安装 Android 侧 Magisk 模块：

```bash
UB=/path/to/新ubuntu-boot.img \
AN=/path/to/新android-boot.img \
scripts/build-magisk-module.sh
```

### 9.14 fastboot 卡住 / Protocol error

**处理：**

1. 拔掉 USB 线，重新插；
2. 换一个 USB 口，最好用电脑后面的 USB 口；
3. 换一根支持数据传输的线；
4. 杀掉残留的 fastboot 进程：

```bash
# Linux / macOS
pkill -f fastboot
```

Windows 在任务管理器里结束 `fastboot.exe`。

5. 重新进入 fastboot 再刷。

### 9.15 SSH 连不上

按顺序检查：

1. 线是不是数据线？
2. 电脑上有没有出现 `enx...` 网卡？

```bash
ip -br addr
```

3. 能不能 ping 通？

```bash
ping 192.168.42.2
```

4. 平板是否开机完成？首次启动可能还没起来；
5. 用 USB 串口控制台看日志；
6. 如果 Wi-Fi SSH 连不上，改用 USB 线，`192.168.42.2` 不依赖 Wi-Fi。

### 9.16 系统能 SSH，但桌面黑屏 / 卡住

先尝试重启桌面登录管理器：

```bash
sudo systemctl restart gdm
```

如果无效，看日志：

```bash
journalctl -b -p err
sudo dmesg -T | tail -50
```

必要时重启：

```bash
sudo reboot
```

### 9.17 磁盘满了

```bash
df -h /
sudo du -xh / | sort -h | tail -20
```

常见可清理项：

```bash
sudo apt clean
sudo apt autoremove
sudo journalctl --vacuum-size=200M
```

不要把根分区塞满，系统会变得不稳定。

---

## 10. 命令速查表

| 我想做什么 | 命令 |
|---|---|
| 看系统版本 | `cat /etc/os-release` |
| 看内核版本 | `uname -r` |
| 看磁盘 | `df -h /` |
| 看内存 | `free -h` |
| 看 IP | `ip -br addr` |
| 看 Wi-Fi 连接 | `iw dev wlp1s0 link` |
| 看 Wi-Fi 设备 | `nmcli device status` |
| 看蓝牙 | `hciconfig -a` / `bluetoothctl show` |
| 看声卡 | `cat /proc/asound/cards` |
| 看音频路由 | `wpctl status` |
| 看本次启动错误 | `journalctl -b -p err` |
| 看内核日志 | `sudo dmesg -T \| tail -50` |
| 看待机记录 | `journalctl -b \| grep "PM: suspend"` |
| 重启桌面 | `sudo systemctl restart gdm` |
| 重启网络 | `sudo systemctl restart NetworkManager` |
| 检查 Wi-Fi 固件保护 | `systemctl status yudi-wifi-firmware-guard` |
| 手动修复 Wi-Fi 固件 | `sudo /usr/local/sbin/yudi-wifi-firmware-guard` |
| 查看双系统状态 | `sudo yudi-switch status` |
| 切到 Android | `sudo yudi-switch to-android` |
| 更新软件 | `sudo apt update && sudo apt upgrade` |
| 改密码 | `passwd` |
| 设置时区 | `sudo timedatectl set-timezone Asia/Shanghai` |
| 进入 fastboot | 关机后按住 电源 + 音量减 |
| 强制重启 | 长按电源 15～20 秒 |
| 修复启动槽 | `fastboot --set-active=a && fastboot reboot` |
| 刷 boot | `fastboot flash boot_a 镜像.img` |
| 看 fastboot 设备 | `fastboot devices` |

---

## 11. 安全底线与免责声明

### 11.1 不要做的事

- 不要刷 `boot_b`、`vendor_boot`、`vbmeta`、`super`、`persist`、`modem`；
- 不要恢复原厂 GPT，除非你确定要彻底删除 Ubuntu 分区；
- 不要升级 Android OTA；
- 不要把别的机器的 MAC、蓝牙地址、BDF、regdb 拷到这台机器；
- 不要长时间满音量播放；
- 不要把 SSH 暴露到公网，默认密码要及时改；
- 不要在没备份的情况下改分区表。

### 11.2 出问题时的最小自救

1. 长按电源 15～20 秒强制关机；
2. 按住电源 + 音量减进 fastboot；
3. 刷回你备份的原厂 `boot_a`：

```bash
fastboot flash boot_a /path/to/boot_a-orig.img
fastboot reboot
```

4. 如果 fastboot 都进不去，尝试 USB 串口控制台或找有经验的人用 EDL 模式救援。

### 11.3 免责声明

本项目仅供学习研究。刷机有风险，可能导致设备无法启动、数据丢失或保修失效。所有操作请自行评估并承担后果。

仓库不包含任何厂商专有固件、内核镜像或设备唯一数据（MAC、序列号、校准数据）。请从你自己的设备备份或合法渠道获取。

---

## 附录 A：重要文件放在哪

```text
xiaomi_pad6_max_ubuntu26/
├── README.md                 项目总览与当前状态
├── docs/
│   ├── BEGINNER-GUIDE.md     本手册
│   ├── INSTALL-QUICKSTART.md 快速刷入指南（偏开发者）
│   ├── TROUBLESHOOTING.md    故障排查（偏开发者）
│   ├── DUALBOOT.md           双系统原理与安全机制
│   ├── BLUETOOTH.md          蓝牙地址问题
│   ├── AUDIO-config.md       音频修复细节
│   ├── NETWORK-config.md     网络、MAC、5G 修复
│   ├── HARDWARE-INVENTORY.md 硬件清单
│   ├── HARDWARE-DIFFERENCE.md 与 liuqin 的硬件差异
│   ├── DTS-PORTING.md        设备树移植记录
│   ├── DRIVER-MAPPING.md     驱动映射
│   ├── PANEL-SPEC.md         屏幕规格
│   ├── FEASIBILITY.md        可行性分析
│   └── PORTING-PLAN.md       移植计划
├── device/
│   ├── ubuntu/               Ubuntu 侧配置、UCM、切换脚本
│   └── android/              Android 侧 Magisk 模块
├── kernel/
│   ├── patches/              内核补丁
│   ├── files/                改动后的完整源文件
│   └── config/               yudi 内核配置片段
├── rootfs/                   initramfs init 脚本、udev 规则
├── scripts/                  构建、安装、刷机脚本
└── tools/                    触摸抓取、串口调试等工具
```

常用镜像位置（本项目工作区）：

```text
output/boot/boot-yudi-v94-wifi.img     最新推荐 boot 镜像
output/boot/boot-yudi-v93-audio.img    音频修复版
output/rootfs/ubuntu-26.04-yudi-rootfs.img  rootfs 镜像（8 GiB）
output/recovery/boot_a-magisk.img      Android Magisk 补丁 boot
output/recovery/boot_a-stock-mui14.img 原厂 Android boot
```

> 这些路径只在当前开发机上有意义。换一台电脑时，以你实际拿到的文件为准。

---

## 附录 B：版本记录（新手只需知道最新版）

| 版本 | 主要内容 |
|---|---|
| v84 | 修复蓝牙 BD 地址 |
| v87 / v89 | 背光中等亮度、显示初始化提前 |
| v91 | 实验性修复早期显示黑屏 |
| v93 | 修复 8× CS35L43 扬声器无声、左右声道 |
| v94 | 在 v93 基础上修复 5G 弱信号（厂商固件 + BDF + regdb + 固定 MAC） |

**当前推荐：`boot-yudi-v94-wifi.img`。**

---

## 附录 C：一句话记住怎么用

- **开机**：长按电源键。
- **待机/唤醒**：短按电源键。
- **强制重启**：长按电源键 15～20 秒。
- **进 fastboot**：关机后按住电源 + 音量减。
- **连平板**：USB 线 + `ssh root@192.168.42.2`。
- **切 Android**：桌面“重启到 Android”图标。
- **切回 Ubuntu**：Android Magisk 里 `yudi_boot_ubuntu` 的“操作”。
- **没声音**：先看声卡和 `libcanberra-pulse`，不要满音量。
- **5G 弱**：先跑 `yudi-wifi-firmware-guard`。
- **进不了系统**：fastboot 刷回备份的 `boot_a`。

祝你使用顺利。
