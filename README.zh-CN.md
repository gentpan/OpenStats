<div align="center">

<img src="Assets/icon.png" alt="OpenStats" width="112" height="112">

# OpenStats

**Mac 的状态，抬眼就看见——CPU、GPU、内存、网络与温度常驻菜单栏，还能调风扇、防休眠、管理启动项，检测 IP 纯净度。**

[![Release](https://img.shields.io/badge/%E7%89%88%E6%9C%AC-0.7.0-6ee02b)](https://getopenstats.com/#download)
[![Stars](https://img.shields.io/github/stars/gentpan/OpenStats?style=flat&color=f5c518&label=%E6%98%9F%E6%A0%87)](https://github.com/gentpan/OpenStats/stargazers)
[![Last commit](https://img.shields.io/github/last-commit/gentpan/OpenStats?color=black&label=%E6%9C%80%E8%BF%91%E6%8F%90%E4%BA%A4)](https://github.com/gentpan/OpenStats/commits/main)
[![Commit activity](https://img.shields.io/github/commit-activity/m/gentpan/OpenStats?color=black&label=%E6%8F%90%E4%BA%A4)](https://github.com/gentpan/OpenStats/graphs/commit-activity)
[![CI](https://github.com/gentpan/OpenStats/actions/workflows/ci.yml/badge.svg)](https://github.com/gentpan/OpenStats/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20%E8%8A%AF%E7%89%87%20%2F%20Intel-black)](https://getopenstats.com/#download)
[![License](https://img.shields.io/badge/license-MIT-black)](LICENSE)

OpenStats 是一款 macOS 菜单栏应用，实时显示 Mac 正在做什么：各核心 CPU 负载、GPU、内存压力、
网速、磁盘、电池、温度和风扇，并且可以直接处理：给风扇提速、合盖后继续运行、停用启动项；
网络详情还能检测公网 IP 的纯净度，看出出口是否被标记为 VPN、代理、机房或有滥用记录。
所有数据都在你自己的 Mac 上读取，没有统计上报。账号是可选的：用 GitHub、Google 或 Apple 登录后可以把偏好设置同步到其他 Mac，云端只保存邮箱、姓名与设置文档。此外会联网的只有几项可关闭的功能：打开网络详情时查询公网 IP 与纯净度、定时 ping 你选择的探测目标，以及每天检查一次新版本。

[下载](https://getopenstats.com/#download) ·
[官网](https://getopenstats.com) ·
[更新日志](CHANGELOG.md) ·
[架构说明](ARCHITECTURE.md)

[English](README.md) · **简体中文**

</div>

---

## 安装

从官网下载 OpenStats 0.7.0（Developer ID 签名、经过 Apple 公证），按 Mac 的芯片选择：

| 芯片 | 下载 |
|---|---|
| Apple 芯片（M1、M2、M3、M4、M5 系列） | [OpenStats-0.7.0-AppleSilicon.dmg](https://getopenstats.com/download/OpenStats-0.7.0-AppleSilicon.dmg) |
| Intel 芯片 | [OpenStats-0.7.0-Intel.dmg](https://getopenstats.com/download/OpenStats-0.7.0-Intel.dmg) |

不确定是哪种，看苹果菜单 › 关于本机：写着“芯片 Apple M…”是 Apple 芯片，写着“处理器 Intel…”是 Intel。
也可以用 Homebrew 安装，会自动选对版本。新版 Homebrew 不加载未经信任的第三方 tap，所以要先 `trust` 一次：

```bash
brew tap gentpan/tap
brew trust gentpan/tap
brew install --cask openstats
```

需要 macOS 14（Sonoma）或更高版本。主要在 Apple 芯片上开发和测试；Intel 机型上不能用 Apple 智能解释进程，
CPU 不分性能核与能效核，部分功耗与频率读数可能不显示。
界面支持简体中文与 English，默认跟随系统语言，可在“设置 · 通用 · 语言”中切换。

## 最近更新

<!-- changelog:start -->
<!-- 由 Scripts/sync_changelog.py 从 CHANGELOG.md 生成，请勿手改。 -->

最新版本 **0.8.0**（2026-12-05） · [完整更新日志](CHANGELOG.md)

<details open>
<summary><b>2026-12-05</b> · 0.8.0 · 新增 19 · 调整 2 · 修复 1</summary>

**新增**

- 自定义提醒规则：在「设置 · 通知 · 自定义规则」里任选指标（CPU 总占用、各组最高温度、GPU 占用、内存占用率与压力、交换区、启动盘可用空间、磁盘读写、网络上下行、电池电量、整机功耗、风扇转速），设“高于 / 低于”的阈值、持续多久才提醒、两次提醒的间隔，可选恢复时再通知一次。原有的 7 种提醒不变。
- 风扇曲线：温度与风扇页的调速模式新增“曲线”，按温度自动调转速。可选安静、均衡、性能三个预设或自己拖动曲线上的点，温度来源可选 CPU 最高、CPU 平均、GPU 或整机最高；升温立刻跟上、降温低 3°C 才减速，避免忽快忽慢。CPU 达到安全温度时同样交还系统控制。
- Apple 芯片功耗：GPU 弹窗新增“芯片功耗”，列出 GPU、神经网络引擎、内存与媒体引擎的功耗；部分芯片的后三项几分钟才刷新一次，显示的是近几分钟的平均值。
- 按应用的 GPU 占用与估算功耗：进程页新增 GPU 与“估算功耗”两列，GPU 弹窗新增“GPU 占用最多的应用”。
- 降频检测：CPU 弹窗显示性能核是否正在降频（高负载下频率明显低于最高频率，且温度高或热状态异常）。
- 温度与风扇页新增“能量流向”：电源输入或电池放电 → 整机消耗（拆成 GPU、神经网络引擎、内存、媒体引擎和其余部分）→ 电池充电。
- 温度与风扇页新增“压力测试”：可选 30 秒、1 分钟或 3 分钟，所有核心满载，实时画出 CPU 温度、性能核频率与整机功耗，结束后给出最高温度、平均频率，以及是否出现降频。
- 每块磁盘的读写速度：接了外置盘时，磁盘弹窗和磁盘页按盘分别显示读写速度。
- 菜单栏新增“传感器温度”项：可以把任意温度分组、单个传感器或 SSD 温度放进菜单栏。
- 菜单栏新增“Wi-Fi”项：显示当前 Wi-Fi 名称，可选信号强度格数；有线和断网时分别显示“有线”“离线”。读取 Wi-Fi 名称需要定位授权，打开这一项时会询问一次，之后也可以在网络详情里点“允许读取”。
- 网速新增“接口图标”样式：网速前面用图标标出当前走的是 Wi-Fi、有线、VPN 还是已离线。
- 菜单栏图标被系统隐藏（例如 macOS 26 在「系统设置 · 菜单栏」里关掉了 OpenStats，或被刘海挤掉）时，启动后会打开主窗口提醒，并可直接打开系统设置。
- 历史页可以把当前范围导出为 CSV 或 JSON；保留时长可选 7、30 或 90 天，时间范围新增“30 天”，超过 8 天的数据按小时合并保存。
- 指标接口：监控大屏服务新增 `/api/v1/snapshot`（JSON）与 `/metrics`（Prometheus 格式），可接入 Grafana、Home Assistant 等。局域网访问需要在「设置 · 监控大屏」里生成的令牌，本机访问不需要。
- 远程设备：在「设置 · 监控大屏 · 远程设备」里添加局域网里其他 Mac 上的 OpenStats（也可以自动发现），侧边栏新增“远程设备”页，按设备显示 CPU、内存、温度、网络、电池和在线状态。
- 快捷指令：可以在“快捷指令”里读取 CPU 占用与温度、内存、磁盘空间、电池、网速和公网 IP，也可以开关防休眠、释放内存、刷新 DNS 缓存、切换风扇模式、打开指定页面。
- 控制中心（macOS 26）新增防休眠开关、释放内存和打开 OpenStats 三个控件。
- 小组件新增“网络速度”“温度与风扇”“电池与蓝牙设备”；“系统概览”可以自选显示哪几项。温度、风扇和蓝牙电量需要 OpenStats 在运行。
- 界面语言新增繁体中文与日语。

**调整**

- 「设置 · 通用」的语言选项改成下拉菜单。
- 选择英文等界面语言时，系统提供的菜单与对话框按钮也跟随应用语言。

**修复**

- 修复在网络详情里点击折叠的 DNS 等行展开时偶尔闪退的问题：会在点击后立刻消失的行与折叠按钮不再挂系统悬停提示。跟进 [Issue #23](https://github.com/gentpan/OpenStats/issues/23)。

</details>

<details>
<summary><b>2026-11-27</b> · 0.7.6 · 修复 1</summary>

**修复**

- 卸载应用时补查当前用户的临时目录（`/var/folders/…/T`）：名字是包名、包名加后缀，或前面多一个点的隐藏文件（如 `.com.example.app.y62PA3`）都会列为缓存；内嵌组件的临时文件默认不勾选，属于另一个已安装应用的不认领。跟进 [Issue #4](https://github.com/gentpan/OpenStats/issues/4)。

</details>

<details>
<summary><b>2026-11-27</b> · 0.7.5 · 新增 2 · 调整 2 · 修复 3</summary>

**新增**

- 监控大屏新增亮色配色：页脚的按钮在“深色 / 亮色 / 跟随系统”之间切换，选择记在看大屏的那台设备上；网址后面加 `?theme=light`、`?theme=dark` 或 `?theme=auto` 也可以指定，方便没法点按钮的挂墙屏。默认仍是深色。
- 监控大屏补上 GPU 占用、CPU 与 GPU 温度、内存压力、风扇转速、电池状态与健康度、健康分，各核心占用按性能档分组。

**调整**

- 监控大屏的样式改成和主窗口的仪表盘一致：同样的卡片、配色和图表（CPU 柱状历史、网络上传绿下载蓝），文字跟随应用的语言、温度单位和 CPU 口径设置，进程条数跟随“排行显示数量”；字号随屏幕大小整体缩放，宽屏时进程表排在右侧。
- 监控大屏的动效跟着真实数据走：风扇图标按实际转速旋转，图表在两次采样之间平滑滚动，数字渐变到新值，进程排名变化时行会滑到新位置；系统开启“减弱动态效果”时全部关闭。

**修复**

- 修复长时间运行时采样不断累积 Mach 端口引用的问题：CPU、内存与进程数的采样现在复用同一个 host 端口，取到的处理器集端口用完归还。
- 修复手动调节风扇后辅助工具异常退出、重启时不会把风扇交还给系统的问题：调速前先把“风扇已接管”记到状态文件，调速失败时当场交还。
- 修复关闭合盖防休眠时如果恢复系统睡眠失败，界面显示已关闭、系统却一直禁止睡眠的问题：现在会自动重试直到恢复，辅助工具重新连上时也会立刻补发。

</details>

<!-- changelog:end -->

## 活跃度

<p align="center">
  <img src="Assets/readme/activity.zh.svg" alt="近 26 周每天的提交数" width="760">
</p>

<p align="center">
  <a href="https://star-history.com/#gentpan/OpenStats&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=gentpan/OpenStats&type=Date&theme=dark">
      <img alt="星标历史" src="https://api.star-history.com/svg?repos=gentpan/OpenStats&type=Date" width="760">
    </picture>
  </a>
</p>

## 界面一览

<p align="center">
  <img src="Assets/readme/overview-dark.png" width="49%" alt="主窗口仪表盘（深色）">
  <img src="Assets/readme/overview-light.png" width="49%" alt="主窗口仪表盘（浅色）">
</p>

## 数据显示在哪里

**菜单栏**
- 八种风格整体选择、统一套用：双行文字、单行文字、图标、圆环、饼图、柱状历史、电量条、状态圆点；
  也可以给个别指标单独指定。设置里每种风格都有示例预览，并说明图形代表什么。
- 网速可选双行圆点、双行箭头或单行：绿色上传、蓝色下载，始终带单位（`KB/s`、`MB/s`、`GB/s`）。
- 字号小而统一：两行布局 7pt 标签加 10pt 数值，单行 11pt，网速 9pt；数值等宽，刷新时菜单栏不抖动。
  鼠标悬停显示完整读数。

<p align="center"><img src="Assets/readme/menubar-dark.png" width="600" alt="菜单栏"></p>

**详情弹窗**——每个指标一个菜单栏图标，点击弹出该项的窄详情，显示哪些区块可在设置里勾选；按 `Esc` 关闭。
- **CPU**：占用与状态、与 30 秒前的变化、CPU 温度与余量、1 / 3 / 5 分钟走势；核心热力图与此刻各核心占用；核心分工与频率；排队程度（每核平均负载与趋势）；按应用汇总。
- **内存**：还可用多少与压力走势；内存水位条；压缩省下的内存与交换区读写；按应用汇总。
- **网络**：流量历史；连接探测格子（通了是绿格、不通是红格，探路由器时路由器通但外网不通是橙格，最近 60 次）；接口、Wi-Fi 信号、VPN / 代理；本地与公网 IPv4 / IPv6，
  归属地国旗、ASN；IP 纯净度评分与 F 到 A+ 等级、风险标记（VPN、代理、Tor、机房、滥用记录）；DNS 一键刷新，一键切换 Cloudflare、Google、腾讯、阿里云或手动填写；各进程流量。
- **磁盘**：启动磁盘容量分段条（已用、可清除、可用）；读写速度与 60 秒走势；SSD 健康；读写最多的应用。
- **GPU**、**温度与风扇**：使用历史、各组温度、风扇转速与快捷模式。
- **电池**：电量与剩余 / 充满时间、适配器功率与电池温度；最近 24 小时电量曲线；功耗；健康度与循环次数；已连接蓝牙设备的电量（AirPods、妙控键盘 / 鼠标 / 触控板）。没有电池的 Mac 只显示蓝牙设备。

<p align="center">
  <img src="Assets/readme/popover-cpu-light.png" width="32%" alt="CPU 详情弹窗">
  <img src="Assets/readme/popover-disk-light.png" width="32%" alt="磁盘详情弹窗">
  <img src="Assets/readme/popover-memory-dark.png" width="32%" alt="内存详情弹窗（深色）">
</p>

**IP 纯净度检测**——网络详情里直接看出口 IP 干不干净：CleanIP.io 纯净度评分与 F 到 A+ 等级色带，风险评分与命中的
风险标记（VPN、代理、Tor、机房、滥用记录等）；IP 地址区块用徽章标出原生 / 广播、住宅 / 机房。IPv4 与 IPv6 分别检测，
结果在本机缓存 7 天，换了 IP 或点刷新才重查。

<p align="center">
  <img src="Assets/readme/ip-purity-light.png" width="40%" alt="IP 地址与 IP 纯净度（浅色）">
  <img src="Assets/readme/ip-purity-dark.png" width="40%" alt="IP 地址与 IP 纯净度（深色）">
</p>

**主窗口**——左侧边栏切换仪表盘、本机信息、历史、CPU、GPU、内存、磁盘、网络、温度与风扇、电池，以及进程、启动项、防休眠几个工具，宽高都可调整。
菜单栏弹窗底部有快捷开关：每项独立的弹窗、合并面板的每个标签都能一键开关防休眠与风扇调速，右侧箭头可选时长、合盖运行或风扇档位。
仪表盘有健康评分、芯片与系统徽章、三列指标卡片、核心负载、电池和高占用进程。

**用 Apple 智能解释进程**——看不懂的进程右键「用 Apple 智能解释」，由系统自带的本机大模型说明它是什么、占用是否正常、能否退出。
不接入第三方 AI，不联网；需要 macOS 26 并开启 Apple 智能，回答可能不准确，结束进程前请自行确认。

浅色为白底蓝色、深色为黑底蓝色，窗口与弹窗统一外观，可一键切换或跟随系统。

<p align="center">
  <img src="Assets/readme/thermal-dark.png" width="49%" alt="温度与风扇">
  <img src="Assets/readme/keepawake-light.png" width="49%" alt="防休眠">
</p>

## 风扇与睡眠

| 风扇模式 | 行为 |
|---|---|
| 自动 | 交还 macOS 温控 |
| 降温 | 固定在最低到最高转速之间的 60% |
| 强冷 | 最高转速 |
| 自定义 | 用滑块在风扇转速范围内自由设定 |

自定义模式下，CPU 一旦达到安全温度（默认 95°C）就交还系统控制。退出 OpenStats 或应用崩溃时，
风扇恢复自动。合盖运行在使用电池且电量低于你设定的下限时自动关闭。

这两项需要系统权限，由一个通过 `SMAppService` 注册的小型辅助工具完成，首次使用时在
“系统设置 › 通用 › 登录项”中批准一次。辅助工具只提供固定的几个操作：设置风扇目标转速、恢复自动、
切换 `pmset disablesleep`、刷新 DNS 缓存、释放内存，**不执行任意命令**。它会校验调用方的代码签名，
应用断开连接时恢复风扇与睡眠设置；异常退出后，下次开机也会恢复。

## 系统维护

释放内存在内存页顶栏，刷新 DNS 缓存在网络页的 DNS 区块。已安装辅助工具时直接执行，否则请求一次管理员授权。

## 启动项

列出当前用户、所有用户的 LaunchAgents 和系统 LaunchDaemons，显示所属应用、可执行文件、是否登录时运行 /
保持运行，以及运行中、已加载、已停用状态。当前用户的启动项可以直接停用或重新启用（写入 launchd 停用记录并卸载，
不删除文件），其余只读，并提供系统登录项设置的入口。

<p align="center"><img src="Assets/readme/startup-items-light.png" width="600" alt="启动项"></p>

## 你的数据

指标来自本机的内核接口（`host_processor_info`、`host_statistics64`、`sysctl`）、IOKit 与 SMC。
偏好设置保存在应用自己的 user defaults 中，不含个人信息。没有任何统计与上报。

会联网的功能都可以关闭。前两项在“设置 → 网络”中，检查更新在“设置 · 关于”中：

- **公网 IP**：打开网络详情时向 Cloudflare `1.1.1.1`（回退 ipify）请求一次公网地址，10 分钟内不重复请求。归属地、ASN、网络类型与纯净度评分由这台 Mac 直接向 `cleanip.io` 查询，只发送公网地址、不经过我们的服务器；地址没变、不满 7 天就沿用上次结果，点刷新才重查。
- **连接探测**：打开网络详情时每秒（后台每分钟）向你选择的目标（Cloudflare、Google、阿里云、腾讯或路由器）发送一次 ICMP ping；选路由器时，路由器有回应后还会再 ping 一次阿里云与 Cloudflare 的公共地址来确认外网是否通。只在菜单栏显示网络项或打开网络详情时运行。
- **检查更新**：启动时与之后每天向 getopenstats.com 读取一次版本清单，只下载清单本身；发现新版本时提示，由你决定是否安装。

账号是可选的，只在登录后同步偏好设置，不含任何监控数据。

用 Apple 智能解释进程完全在本机完成，进程信息不会离开这台 Mac。

## 构建与运行

需要 macOS 14+、**Xcode 26 或更高版本**（仅有 CommandLineTools 时缺少 SwiftUI 宏插件）以及
[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
brew install xcodegen
make run                  # 生成工程，编译 Debug 并启动
make install              # 编译 Release，安装到 /Applications 并启动
make test                 # 单元测试：指标采集、SMC 编解码、删除安全边界
make open                 # 生成工程并用 Xcode 打开
```

菜单栏应用没什么可截图的窗口，可以用本机实时数据渲染各个界面：

```bash
build/DerivedData/Build/Products/Debug/OpenStats.app/Contents/MacOS/OpenStats --snapshot ./snapshots
```

需要测量面板打开时的资源占用，用 `--show-panel` 启动，面板会自动展开并固定。

修改 `CHANGELOG.md` 后运行 `python3 Scripts/sync_changelog.py`，更新上方的“最近更新”和活跃度图。

## 分发

只走 Developer ID，不上 App Store——沙盒不允许访问 SMC、读取其他应用的缓存、安装特权辅助工具，
而这正是大部分功能。

| 你拥有的 | 别人打开时看到的 |
|---|---|
| 什么都没有 | ad-hoc 签名，只能在你自己的 Mac 上运行。别人会看到 *“OpenStats 已损坏”*。 |
| Developer ID 证书 | 启用 Hardened Runtime。别人会看到 *“Apple 无法检查其是否包含恶意软件”*。 |
| 证书 + 公证 | Gatekeeper 放行，只有常规的 *“从互联网下载”* 提示。 |

`make build` 与 `make install` 会自动使用钥匙串里的第一个 Developer ID Application 证书签名，没有证书时退回 ad-hoc。
辅助工具在运行时读取自己的签名团队，只接受同一团队签名的调用方。

```bash
make release                          # 签名、公证、装订，生成 DMG 与 Homebrew cask
NOTARY_PROFILE=OpenStats make release # 使用其他 notarytool 钥匙串凭据
SKIP_NOTARIZE=1 make release          # 生成未公证的 DMG，仅供本机测试
```

`Scripts/release.sh` 会拒绝生成 Gatekeeper 仍会拒绝的 DMG。

## 架构

- `Packages/OpenStatsKit/Sources/SMC`——SMC 读写、风扇控制、温度传感器发现。
- `Packages/OpenStatsKit/Sources/Metrics`——CPU、内存、网络、GPU、磁盘、电池、进程、传感器的采集器，
  以及只采集屏幕上需要的指标的 `MetricsHub`。
- `Packages/OpenStatsKit/Sources/Cleaner`——磁盘工具（大文件查找、本地快照、宗卷校验）、启动项读取，以及统一的删除入口。
- `Packages/OpenStatsKit/Sources/HelperShared`——XPC 协议与系统维护命令。
- `Packages/OpenStatsKit/Sources/OpenStatsUI`——设计 token、主窗口各页与设置页、详情弹窗、菜单栏绘制。
- `Helper/`——特权辅助工具及其 launchd 配置；`App/`——应用入口。

更多内容见 [ARCHITECTURE.md](ARCHITECTURE.md)。应用的每一项改动都按日期记录在 [CHANGELOG.md](CHANGELOG.md)。

## 致谢

OpenStats 基于以下开源项目，谢谢。

| 项目 | 作者 | 许可证 | OpenStats 借鉴了什么 |
|---|---|---|---|
| [Stats](https://github.com/exelban/stats) | Serhiy Mytrovtsiy | MIT | SMC 访问、Apple Silicon 风扇解锁流程、菜单栏迷你样式的字号参数 |
| [QuotaBar](https://github.com/gentpan/quotabar) | GiantAccel, LLC | MIT | 本 README 的版式、更新日志同步与活跃度图脚本 |

详见 [ThirdPartyNotices.md](ThirdPartyNotices.md)。

OpenStats 是独立的第三方应用，与 Apple 及文中提到的其他公司没有隶属、认可或赞助关系。相关名称与标志归各自所有者所有。

## 许可证

MIT，见 [LICENSE](LICENSE)。
