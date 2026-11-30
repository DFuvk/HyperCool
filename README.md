# HyperCool - Heat & Battery Fix

<p align="center">
  <img src="docs/hypercool-poster.jpg" alt="HyperCool: a cooler phone, a longer battery, one clean WebUI" />
</p>

<p align="center">
  <img src="docs/hypercool-showcase.gif" alt="HyperCool showcase: cooler phone, longer battery" width="100%" />
</p>

KernelSU / Magisk module for Qualcomm and MediaTek phones. Less heat, less battery drain, longer battery life.
Focused on battery life, not peak performance.

Everything is configured via WebUI and applied on the next boot. Only lightweight keepers run in the background, and only when enabled.

<p align="center">
  <a href="https://github.com/yudharn/HyperCool/releases"><img alt="Downloads" src="docs/badges/downloads.svg"></a>
  <a href="https://github.com/yudharn/HyperCool/stargazers"><img alt="Stars" src="docs/badges/stars.svg"></a>
  <img alt="Android 11+" src="docs/badges/android.svg" />
  <a href="https://github.com/yudharn/HyperCool/releases/latest"><img alt="Latest release" src="docs/badges/release.svg"></a>
</p>

## Features
`Every feature has its own switch in the WebUI. Changes apply at boot; turning a feature off (or uninstalling) restores the original values. Unsupported features are skipped.`

**Heat control**
- Big / little core, GPU and memory bus frequency caps (with lock), GPU power collapse
- Calmer CPU governor (WALT / schedutil), kernel touch boost off
- Background apps on little cores, prime core parking (Qualcomm)
- CPU keeper: puts the caps back when the ROM undoes them
- UI blur off and cooler charging
- Heat guard: lower refresh rate and big-core limit while the battery is hot; can also hold the busiest background apps, stop app optimizing on the charger and turn on Battery Saver with the screen off
- Pause / bypass charging when hot, at a level or while gaming (charging switch, 0 mA current limit or charger input off; Qualcomm and MediaTek), battery temperature warning that names the busiest app
- Game battery mode: Android Game Mode with a 60 FPS cap and lower render resolution for games

**Battery drain (kernel)**
- Adaptive screen-off power profile, deep CPU sleep, UFS power saving
- Fewer writeback wakeups, kernel debug off, kernel wakelock blocker
- Screen-off: keep Wi-Fi on, Location / Bluetooth off, mobile data / NFC off (back on at screen-on)
- 5G off (4G kept) during screen-off and / or while Heat guard cools the phone
- Hibernate background apps a few minutes after the screen goes off (Protected, default and in-use apps are skipped), plus Hibernate apps now on Home
- Screen-off drain check: drain per screen-off, time really asleep, alert when high, and the app that kept the phone awake
- Wake lock hunter and alarm hunter: apps that keep the phone awake or wake it too often are held back
- F2FS cleanup and app optimization (dex2oat) once a week with the screen off
- Battery history: 48 h chart of level, temperature and screen-on / screen-off drain, hours at 40 / 45 °C, capacity measured from charges

**Apps**
- Keep important apps alive, restrict other user apps
- Block apps in background (exact alarms too, if you want), disable apps, hibernate never-used apps

**Battery drain (system)**
- Cached app freezer, aggressive Doze, fewer alarms in Doze, GMS Doze, App Standby, Android background drain monitor, clean the not-optimized list
- Wi-Fi / BT scanning off, Fast Pair scanning off, slower Bluetooth scans with the screen off, limited background location, network standby saving
- Less stats, logging and telemetry; analytics, ad packages and Joyose off

**Long battery**
- Stronger Battery Saver with auto level, night Battery Saver, staged low-battery mode, screen dimming, Smart Pixels
- Refresh rate cap, adaptive refresh rate, lower rate for chosen apps, animation scale, lower screen resolution

**Extras**
- Scheduler, I/O and common kernel tuning, balanced system defaults, MiGT / Metis off
- Faster network connections (TCP / BBR; for speed, not battery)
- RAM optimizer, multitasking profile, ZRAM size and compression
- GMS ads / analytics freeze, log cleanup, vendor diagnostics off
- Kernel power saving, Energy Aware Scheduler (C-state aware), idle USB / I2C / SPI power saving
- Fewer background jobs, compact background apps when RAM is low
- Auto app cache clean, on-demand app optimization, leftover app folder cleanup, boot notification

**Home**
- Search, Recent activity and Keeper status
- Idle drain, battery check, battery history and battery calibration
- Top battery use, Wake sources (with the apps holding wake locks), CPU use now

## Requirements
- Android 11+
- KernelSU, KernelSU Next or APatch (Magisk: open the WebUI with MMRL or KsuWebUI)
- Qualcomm or MediaTek SoC, any ROM

## Files
- `/data/adb/hypercool/config.conf` settings
- `/data/adb/hypercool/status.conf` last boot result
- `/data/adb/hypercool/boot.log` log
- `sh /data/adb/hypercool/restore.sh --all` restore every system change by hand

## Credits
- Frosty by Drsexo
- Power Saver Pro by @ShastikXD & @TempMeow (some code by @kveld9)
- Hyper Optimize by Tatsh
- Xtreme Battery Saver (DethByte64), Universal GMS Doze, sysconfig-patcher
- WebUI Mono theme: design inspired by Duck ToolBox by Eltavine (MIT)
- WebUI reference: Specter by @dpejoh1

## Support

> [!NOTE]
> If HyperCool is useful to you, consider supporting development:
>
> <a href="https://ko-fi.com/yudharn"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi"></a>

Other ways to support: [SociaBuzz](https://sociabuzz.com/yudharn) · [QRIS](https://t.me/ArchivesModules/1476)

<a href="https://t.me/ModuleArchives"><img src="docs/badges/telegram.svg" alt="Telegram channel" height="30"></a>

## Disclaimer
HyperCool changes kernel and system settings. Use it at your own risk; the author is not responsible
for bootloops, data loss or damage. Make a backup first, and turn features off one by one if something
misbehaves. Provided without any warranty (see the GPL).

## License
GPL-3.0-or-later. Copyright (C) 2026 Yudharn. See [LICENSE](LICENSE).
Modified versions must stay GPL-3.0, keep the source open and keep this copyright notice.
Google Sans font: SIL Open Font License (`webroot/GoogleSans-OFL.txt`).
