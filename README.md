<div align="center">

<img src="Assets/icon.png" alt="OpenStats" width="112" height="112">

# OpenStats

**Your Mac at a glance — CPU, GPU, memory, network and temperatures in the menu bar, with fan control, keep-awake, startup items and an IP cleanliness check.**

[![Release](https://img.shields.io/badge/release-0.7.0-6ee02b)](https://getopenstats.com/#download)
[![Stars](https://img.shields.io/github/stars/gentpan/OpenStats?style=flat&color=f5c518&label=stars)](https://github.com/gentpan/OpenStats/stargazers)
[![Last commit](https://img.shields.io/github/last-commit/gentpan/OpenStats?color=black&label=last%20commit)](https://github.com/gentpan/OpenStats/commits/main)
[![Commit activity](https://img.shields.io/github/commit-activity/m/gentpan/OpenStats?color=black&label=commits)](https://github.com/gentpan/OpenStats/graphs/commit-activity)
[![CI](https://github.com/gentpan/OpenStats/actions/workflows/ci.yml/badge.svg)](https://github.com/gentpan/OpenStats/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon%20%2F%20Intel-black)](https://getopenstats.com/#download)
[![License](https://img.shields.io/badge/license-MIT-black)](LICENSE)

OpenStats is a macOS menu-bar app that shows what your Mac is doing right now — per-core
CPU load, GPU, memory pressure, network speed, disk, battery, temperatures and fans — and
lets you act on it: spin the fans up, keep the Mac awake with the lid closed and disable
startup items. Network details also check how clean your public IP is —
whether it is flagged as a VPN, proxy, data center or for abuse.
Everything is read on your own Mac, and there is no telemetry. An account is optional: sign in with GitHub, Google or Apple to sync your preferences to other Macs; the cloud keeps only your email, name and the settings document. Beyond that, the only network traffic comes from features you can turn off: a public-IP and cleanliness lookup when you open network details, a ping probe to a target you choose, and a daily check for a new version.

[Download](https://getopenstats.com/#download) ·
[Website](https://getopenstats.com) ·
[Changelog](CHANGELOG.md) ·
[Architecture](ARCHITECTURE.md)

**English** · [简体中文](README.zh-CN.md)

</div>

---

## Install

Download OpenStats 0.7.0 from the website (signed with a Developer ID certificate and notarized by Apple) —
pick the build for your Mac's chip:

| Chip | Download |
|---|---|
| Apple silicon (M1, M2, M3, M4, M5) | [OpenStats-0.7.0-AppleSilicon.dmg](https://getopenstats.com/download/OpenStats-0.7.0-AppleSilicon.dmg) |
| Intel | [OpenStats-0.7.0-Intel.dmg](https://getopenstats.com/download/OpenStats-0.7.0-Intel.dmg) |

Not sure? Apple menu › About This Mac says "Chip Apple M…" on Apple silicon and "Processor Intel…" on Intel.
Homebrew picks the right build for you. Recent Homebrew refuses to load casks from an untrusted third-party
tap, so trust it once first:

```bash
brew tap gentpan/tap
brew trust gentpan/tap
brew install --cask openstats
```

Requires macOS 14 (Sonoma) or later. Developed and tested mainly on Apple silicon; on Intel Macs, Apple
Intelligence process explanations are unavailable, CPU cores are not split into performance and efficiency
groups, and some power and frequency readings may be missing. The interface is in English and Simplified Chinese, following the
system language by default; switch it in Settings → General → Language.

## Recent updates

<!-- changelog:start -->
<!-- Generated from CHANGELOG.md by Scripts/sync_changelog.py. Do not edit by hand. -->

Latest release **0.8.0** (2026-12-05) · [full changelog](CHANGELOG.md) (kept in Chinese)

<details open>
<summary><b>2026-12-05</b> · 0.8.0 · 19 added · 2 changed · 1 fixed</summary>

**Added**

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

**Changed**

- 「设置 · 通用」的语言选项改成下拉菜单。
- 选择英文等界面语言时，系统提供的菜单与对话框按钮也跟随应用语言。

**Fixed**

- 修复在网络详情里点击折叠的 DNS 等行展开时偶尔闪退的问题：会在点击后立刻消失的行与折叠按钮不再挂系统悬停提示。跟进 [Issue #23](https://github.com/gentpan/OpenStats/issues/23)。

</details>

<details>
<summary><b>2026-11-27</b> · 0.7.6 · 1 fixed</summary>

**Fixed**

- 卸载应用时补查当前用户的临时目录（`/var/folders/…/T`）：名字是包名、包名加后缀，或前面多一个点的隐藏文件（如 `.com.example.app.y62PA3`）都会列为缓存；内嵌组件的临时文件默认不勾选，属于另一个已安装应用的不认领。跟进 [Issue #4](https://github.com/gentpan/OpenStats/issues/4)。

</details>

<details>
<summary><b>2026-11-27</b> · 0.7.5 · 2 added · 2 changed · 3 fixed</summary>

**Added**

- 监控大屏新增亮色配色：页脚的按钮在“深色 / 亮色 / 跟随系统”之间切换，选择记在看大屏的那台设备上；网址后面加 `?theme=light`、`?theme=dark` 或 `?theme=auto` 也可以指定，方便没法点按钮的挂墙屏。默认仍是深色。
- 监控大屏补上 GPU 占用、CPU 与 GPU 温度、内存压力、风扇转速、电池状态与健康度、健康分，各核心占用按性能档分组。

**Changed**

- 监控大屏的样式改成和主窗口的仪表盘一致：同样的卡片、配色和图表（CPU 柱状历史、网络上传绿下载蓝），文字跟随应用的语言、温度单位和 CPU 口径设置，进程条数跟随“排行显示数量”；字号随屏幕大小整体缩放，宽屏时进程表排在右侧。
- 监控大屏的动效跟着真实数据走：风扇图标按实际转速旋转，图表在两次采样之间平滑滚动，数字渐变到新值，进程排名变化时行会滑到新位置；系统开启“减弱动态效果”时全部关闭。

**Fixed**

- 修复长时间运行时采样不断累积 Mach 端口引用的问题：CPU、内存与进程数的采样现在复用同一个 host 端口，取到的处理器集端口用完归还。
- 修复手动调节风扇后辅助工具异常退出、重启时不会把风扇交还给系统的问题：调速前先把“风扇已接管”记到状态文件，调速失败时当场交还。
- 修复关闭合盖防休眠时如果恢复系统睡眠失败，界面显示已关闭、系统却一直禁止睡眠的问题：现在会自动重试直到恢复，辅助工具重新连上时也会立刻补发。

</details>

<!-- changelog:end -->

## Activity

<p align="center">
  <img src="Assets/readme/activity.svg" alt="Commits per day over the last 26 weeks" width="760">
</p>

<p align="center">
  <a href="https://star-history.com/#gentpan/OpenStats&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=gentpan/OpenStats&type=Date&theme=dark">
      <img alt="Star history" src="https://api.star-history.com/svg?repos=gentpan/OpenStats&type=Date" width="760">
    </picture>
  </a>
</p>

## At a glance

<p align="center">
  <img src="Assets/readme/overview-dark.png" width="49%" alt="Main window dashboard, dark">
  <img src="Assets/readme/overview-light.png" width="49%" alt="Main window dashboard, light">
</p>

## Where the numbers show

**Menu bar**
- Eight styles, chosen once for every metric: two-line text, one-line text, icons, rings,
  pies, history bars, level meters and status dots. Any metric can be given its own style;
  Settings previews each one with sample data and says what the shape means.
- Network speed in two rows with dots or arrows, or on one line — green for upload, blue for
  download, always with its unit (`KB/s`, `MB/s`, `GB/s`).
- Small and consistent type: 7 pt labels over 10 pt figures, 11 pt on one line, 9 pt for
  network speed. Figures are fixed-width, so the bar does not jitter. Hover for every reading.

<p align="center"><img src="Assets/readme/menubar-dark.png" width="600" alt="Menu bar"></p>

**Detail popovers** — each metric gets its own menu-bar item; click it for a narrow popover.
Choose which sections each popover shows in Settings. `Esc` closes it.
- **CPU.** Usage with a status and 30-second change, thermal headroom; a per-core heatmap; load by core type;
  queueing (load average per core, rising or falling); usage summed by app.
- **Memory.** What is still available with a pressure timeline; a waterline bar; memory saved by compression and
  live swap I/O; usage summed by app.
- **Network.** Traffic history; a connection-probe grid (green when reachable, red when not, orange when the router answers but the internet does not, last 60 pings); interface,
  Wi-Fi signal, VPN / proxy; local and public IPv4 / IPv6 with a flag, region and ASN; an IP cleanliness score with an F to A+
  grade and risk flags (VPN, proxy, Tor, data center, abuse); DNS flush
  and one-click switching to Cloudflare, Google, Tencent, Alibaba Cloud or manual servers;
  per-process traffic.
- **Disk.** Startup disk capacity as a segmented bar (used, purgeable, available); read / write speed with a
  60-second history; SSD health; the apps reading and writing the most.
- **GPU**, **Temperature & fans.** History, sensor groups, fan speeds and quick modes.
- **Battery.** Charge level, time remaining, adapter wattage and battery temperature; a 24-hour charge curve; power draw; health and cycle count; the batteries of connected Bluetooth devices (AirPods, Magic Keyboard / Mouse / Trackpad). Macs without a battery show the Bluetooth devices only.

<p align="center">
  <img src="Assets/readme/popover-cpu-light.png" width="32%" alt="CPU popover">
  <img src="Assets/readme/popover-disk-light.png" width="32%" alt="Disk popover">
  <img src="Assets/readme/popover-memory-dark.png" width="32%" alt="Memory popover, dark">
</p>

**IP cleanliness check** — see at a glance whether your public IP is clean: the CleanIP.io score with an F to A+ grade
band, a risk score and the risk flags it hits (VPN, proxy, Tor, data center, abuse history and more); the IP address
block marks native vs. broadcast and residential vs. data center with badges. IPv4 and IPv6 are checked separately,
and results are cached on the Mac for 7 days unless the address changes or you refresh.

<p align="center">
  <img src="Assets/readme/ip-purity-light.png" width="40%" alt="IP address and IP cleanliness, light">
  <img src="Assets/readme/ip-purity-dark.png" width="40%" alt="IP address and IP cleanliness, dark">
</p>

**Main window** — a sidebar with Dashboard, This Mac, History, CPU, GPU, Memory, Disk, Network, Temperature & fans,
Battery, plus the Processes, Startup items and Keep awake tools; resizable in both directions.
Quick toggles at the bottom of every menu bar popover, and of every tab in the combined panel, turn Keep awake and fan control
on or off in one click; the arrow next to each picks a duration, lid-closed mode or a fan mode.

**Ask Apple Intelligence about a process** — right-click a process you don't recognise and the on-device
model explains what it is, whether its usage looks normal and whether it is safe to quit. No third-party AI and
no network; requires macOS 26 with Apple Intelligence turned on. Answers can be wrong — check before you quit anything.

White and blue in light mode, black and blue in dark mode — one look across windows and popovers,
switched with one click or following the system.

<p align="center">
  <img src="Assets/readme/thermal-dark.png" width="49%" alt="Temperature & fans">
  <img src="Assets/readme/keepawake-light.png" width="49%" alt="Keep awake">
</p>

## Fans and sleep

| Fan mode | What it does |
|---|---|
| Auto | Hands the fans back to macOS |
| Cool | Holds them at 60% between minimum and maximum speed |
| Max | Full speed |
| Custom | A slider, anywhere in the fan's range |

In Custom, the fans are handed back to macOS the moment the CPU reaches the safety
temperature (95 °C by default). Quitting OpenStats, or the app crashing, restores automatic
control. Running with the lid closed switches itself off on battery below a floor you choose.

Both need system privileges, provided by a small helper registered with `SMAppService` and
approved once in System Settings → General → Login Items. The helper offers a fixed set of
operations — set a fan's target speed, return fans to auto, toggle `pmset disablesleep`,
flush the DNS cache, purge memory — and **never runs arbitrary commands**. It checks the
caller's code signature, restores fans and sleep when the app disconnects, and after an
unclean exit restores them at the next boot.

## Maintenance

Purge memory from the top of the Memory page and flush the DNS cache from the DNS section of the Network page — through the helper if it is
installed, otherwise after a one-time administrator prompt.

## Startup items

Lists LaunchAgents for the current user and all users, plus system LaunchDaemons, with the owning app,
executable, whether it runs at login or is kept alive, and whether it is running, loaded or disabled. Your own items can
be disabled or re-enabled in place (recorded in launchd's disabled list and unloaded, no files deleted); the rest are
read-only, with a shortcut to the system Login Items settings.

<p align="center"><img src="Assets/readme/startup-items-light.png" width="600" alt="Startup items"></p>

## Your data

Metrics come from the kernel (`host_processor_info`, `host_statistics64`, `sysctl`), IOKit and the
SMC on your own Mac. Preferences live in the app's user defaults and contain nothing personal.
There is no analytics and no telemetry.

Every feature that touches the network can be turned off — the first two in Settings → Network, the update
check in Settings → About:

- **Public IP**: when you open network details, one request to Cloudflare `1.1.1.1` (ipify as fallback)
  for your public address, cached for 10 minutes. Location, ASN, network type and the cleanliness score
  come from `cleanip.io`, queried directly from each Mac with nothing but the public address and never
  through our servers; a result is kept for a week unless the address changes or you refresh.
- **Connection probe**: an ICMP ping to the target you pick (Cloudflare, Google, Alibaba Cloud,
  Tencent or your router) once a second while network details are open (every minute in the background), only while the network item is in the menu bar
  or network details are open. With the router as target, a reply is followed by a ping to Alibaba Cloud `223.5.5.5` and Cloudflare `1.1.1.1`
  to tell "router up, internet down" from "all good".
- **Update check**: at launch and once a day, the app reads a version manifest from getopenstats.com — the
  manifest only. When a new version is out it asks; nothing installs without your click.

An account is optional and only syncs preferences after you sign in; it never carries monitoring data.

Process explanations run entirely on device through Apple Intelligence; process details never leave the Mac.

## Build & run

Requires macOS 14+, **Xcode 26 or later** (CommandLineTools
alone lacks the SwiftUI macro plugins) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
make run                  # generate the project, build Debug and launch
make install              # build Release, install into /Applications and launch
make test                 # unit tests: metrics, SMC decoding, deletion safety
make open                 # generate the project and open it in Xcode
```

The app is a menu-bar agent, so there is little to screenshot. Render the surfaces with
live data instead:

```bash
build/DerivedData/Build/Products/Debug/OpenStats.app/Contents/MacOS/OpenStats --snapshot ./snapshots
```

To measure the panel while it is open, launch with
`--show-panel`, which opens the panel and pins it.

After editing `CHANGELOG.md`, run `python3 Scripts/sync_changelog.py` to refresh the recent
updates above and the activity chart.

## Distribution

Developer ID only, not the App Store — the sandbox forbids talking to the SMC, reading other
apps' caches and installing a privileged helper, which is most of the feature set.

| What you have | What others get |
|---|---|
| Nothing | Ad-hoc signature — runs on your Mac only. Others see *"OpenStats is damaged"*. |
| Developer ID certificate | Hardened runtime. Others see *"Apple cannot check it for malicious software"*. |
| Certificate + notarization | Gatekeeper accepts it — the normal *"downloaded from the internet"* prompt. |

`make build` and `make install` sign with the first Developer ID Application certificate in
the keychain and fall back to ad-hoc without one. The helper reads its own team at run time
and accepts only callers signed by the same team.

```bash
make release                          # sign, notarize, staple, build the DMG and a Homebrew cask
NOTARY_PROFILE=OpenStats make release # use another notarytool keychain profile
SKIP_NOTARIZE=1 make release          # an unnotarized DMG for testing on this Mac only
```

`Scripts/release.sh` refuses to produce a DMG that Gatekeeper would still reject.

## Architecture

- `Packages/OpenStatsKit/Sources/SMC` — SMC reads and writes, fan control, temperature
  sensor discovery.
- `Packages/OpenStatsKit/Sources/Metrics` — samplers for CPU, memory, network, GPU, disk,
  battery, processes and sensors, and `MetricsHub`, which samples only what is on screen.
- `Packages/OpenStatsKit/Sources/Cleaner` — disk tools (large-file finder, local snapshots,
  volume verification), startup item reading and the single deletion funnel.
- `Packages/OpenStatsKit/Sources/HelperShared` — the XPC protocol and maintenance commands.
- `Packages/OpenStatsKit/Sources/OpenStatsUI` — design tokens, the panel, settings and the
  menu-bar renderer.
- `Helper/` — the privileged helper and its launchd plist. `App/` — the entry point.

More in [ARCHITECTURE.md](ARCHITECTURE.md). Every change to the app is logged, dated, in
[CHANGELOG.md](CHANGELOG.md).

## Acknowledgements

OpenStats builds on these open-source projects. Thank you.

| Project | Author | License | What OpenStats took |
|---|---|---|---|
| [Stats](https://github.com/exelban/stats) | Serhiy Mytrovtsiy | MIT | SMC access, the Apple Silicon fan unlock sequence and the menu-bar mini widget metrics |
| [QuotaBar](https://github.com/gentpan/quotabar) | GiantAccel, LLC | MIT | This README's layout, the changelog sync and the activity chart |

Details in [ThirdPartyNotices.md](ThirdPartyNotices.md).

OpenStats is an independent third-party app. It is not affiliated with, endorsed by, or
sponsored by Apple or any other company it mentions. Their names and logos belong to their
respective owners.

## License

MIT — see [LICENSE](LICENSE).
