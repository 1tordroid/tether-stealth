<p align="center"><img src="docs/look/overview.webp" width="100%" alt="Tether Stealth at a glance: see the way it takes, Wi-Fi, USB and Bluetooth, know your data, pick a way or let Auto pick, updates when you say so, hotspot back after a restart"></p>

<h1 align="center">Tether Stealth</h1>

<p align="center"><b>Share your phone's internet over Wi-Fi hotspot, USB or Bluetooth with a fixed TTL. One root module and its app.</b></p>

## Made for unlimited plans

For people who share their own unlimited data and stay inside the fair-use limit. Some providers slow the speed down when they notice a hotspot. Tether Stealth is made to keep your provider from noticing it, so that your speed is not cut for sharing. The data meter warns you before your limit. It depends on the provider, so we can't promise it for everyone. Your plan's terms may limit tethering, so please check yours.

<p align="center">
  <a href="https://github.com/1tordroid/tether-stealth/releases/latest"><img src="https://tordroid.com/b/version-1.4.2-1550c8?style=flat&labelColor=0b1f4d" alt="Version 1.4.2"></a>
  <img src="https://tordroid.com/b/Android-12%2B-1550c8?style=flat&labelColor=0b1f4d" alt="Android 12 or newer">
  <img src="https://tordroid.com/b/needs-root-1550c8?style=flat&labelColor=0b1f4d" alt="Needs root">
  <a href="https://github.com/1tordroid/tether-stealth/releases"><img src="https://tordroid.com/badge/tether-stealth.svg" alt="Downloads till date"></a>
</p>

<p align="center"><a href="https://github.com/1tordroid/tether-stealth/releases/latest"><b>Download</b></a> · <a href="#install">Install</a> · <a href="module/changelog.md">What is new</a> · <a href="https://github.com/1tordroid/tether-stealth/issues">Report a problem</a> · <a href="https://tordroid.com/tether-stealth/">Website</a> · <a href="https://t.me/TordroidTetherStealth">News channel</a></p>

<p align="center">
  <img src="docs/look/light-home.webp" width="24%" alt="Light: the hotspot works, and the four modes">
  <img src="docs/look/light-more.webp" width="24%" alt="Light: mobile data, switches and help">
  <img src="docs/look/dark-home.webp" width="24%" alt="Dark: the hotspot works, and the four modes">
  <img src="docs/look/dark-more.webp" width="24%" alt="Dark: mobile data, switches and help">
</p>

## What makes it different

- **Never takes the VPN slot.** Everything runs inside the module, in every mode. Your own VPN app can run at the same time.
- **Hotspot, USB and Bluetooth** are all covered, for IPv4 and IPv6.
- **Auto mode.** ByeDPI is the default. In Auto the phone tests a few sites every half hour and changes to Cloudflare WARP only while ByeDPI cannot open them.
- **Hotspot after a restart.** Turns your saved hotspot on by itself.
- **Data meter.** Counts the mobile data of your bill cycle and warns you at 80 and 95 percent of the limit you set. It knows some published fair-use limits and shows where each number comes from.
- **Kill switch.** Hotspot devices are blocked while WARP is down. The phone itself stays online.
- **Looks after itself.** A watchdog repairs the rules, and after a failed start the module switches itself off.

## Modes

| Mode | What it does |
|---|---|
| **ByeDPI** (default) | TTL fix, and simple website blocks are passed without a tunnel or an account |
| **Auto** | ByeDPI, and WARP while ByeDPI cannot open the test sites |
| **WARP** | Hotspot traffic goes through Cloudflare WARP, ByeDPI steps in when it is down |
| **Off** | Only the TTL fix |

## You need

- A rooted phone with KernelSU, KernelSU-Next, APatch or Magisk
- arm64, Android 12 or newer
- A kernel that can change the TTL. The installer checks this and stops with a clear message if it cannot.

| Tested | Result |
|---|---|
| OnePlus 12, Android 17, KernelSU-Next | Works: hotspot, restart, WARP, app |
| Other phones, APatch, Magisk | Not tried on a real phone yet. The installer asks you to hold Volume Down to go on. Please tell us how it went. |

## Install

1. Download `TetherStealth-v1.4.2-arm64.zip` from the [newest release](https://github.com/1tordroid/tether-stealth/releases/latest).
2. Install it in your root manager and restart the phone.
3. Open the app "Tether Stealth" and allow root for it in your root manager.

Your settings are in the app, in the module's page and in `tsctl` on the command line. Everything else is in the [module guide](module/README.md).

## Updates

The app tells you when a new version is out. It downloads the whole module, installs it through your root manager and asks for the restart. Your settings stay. The root manager shows the update too.

## Good to know

- Your plan's terms may limit tethering, and the fair-use limit of the plan still counts. This module does not change either.
- ByeDPI covers web traffic over TCP and IPv4. QUIC and IPv6 pass by it.
- The first use of WARP, also in Auto, creates a WARP account and accepts Cloudflare's terms.
- This project is not made by or connected with Cloudflare. WireGuard is a registered trademark of Jason A. Donenfeld.
- The app stays when you remove the module. Uninstall it like any other app.
- Settings and WARP account files stay too, so that a new installation finds them. To delete them: `su -c rm -rf /data/adb/tether_stealth`

## Privacy

The app sends no data about you to its maker. It asks GitHub for the newest version and for the public list of carrier limits, and never names your carrier. In Auto the phone opens a few public pages every half hour while the hotspot is on: Wikipedia, Telegram, Signal, Discord, YouTube, X and a Google test page. While the hotspot is on, the module checks the connection with 1.1.1.1, 8.8.8.8 and connectivitycheck.gstatic.com. With WARP it registers the phone at Cloudflare, under Cloudflare's own terms and privacy policy. Logs stay in the module's private folder until you share them.

## Licence and credits

Made by **Tordroid**: [tordroid.com](https://tordroid.com), [github.com/1tordroid](https://github.com/1tordroid)

The source is open to read, use, change and share for noncommercial purposes under the [PolyForm Noncommercial License 1.0.0](LICENSE). Commercial use needs written permission.

Built on the work of others, who keep their own licences: [ByeDPI](https://github.com/hufrea/byedpi) (MIT), [wgcf](https://github.com/ViRb3/wgcf) (MIT), [wireguard-go](https://git.zx2c4.com/wireguard-go) (MIT) and [wireguard-tools](https://git.zx2c4.com/wireguard-tools) (GPL-2.0). Thank you. The full texts and the source of each program are in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) and [module/bin/SOURCES.txt](module/bin/SOURCES.txt).
