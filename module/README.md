<div align="center">

# Tether Stealth

**TTL/HL fix, ByeDPI and optional Cloudflare WARP (WireGuard) for Android hotspot, USB and Bluetooth tethering, with an Auto mode.**

![Version](https://img.shields.io/badge/version-v1.4.1-111827?style=flat&labelColor=0b0f17)
![Arch](https://img.shields.io/badge/arch-arm64--v8a-1f2937?style=flat&labelColor=0b0f17)
![Root Managers](https://img.shields.io/badge/root-KSU%20%7C%20KSU--Next%20%7C%20SukiSU%20%7C%20APatch%20%7C%20Magisk-1f2937?style=flat&labelColor=0b0f17)
![License](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-1f2937?style=flat&labelColor=0b0f17)
![VPN Permission](https://img.shields.io/badge/Android%20VpnService-none%20required-065f46?style=flat&labelColor=0b0f17)

*Author: **Tordroid** · Shared respectfully with the community. Carrier fair-use limits still apply.*

</div>

---

## Overview

**Tether Stealth** normalizes the TTL/HL values of Wi-Fi hotspot, USB and Bluetooth tethering, runs **ByeDPI** (`ciadpi`) transparently by default, and optionally tunnels tethered client traffic through **Cloudflare WARP** via root-managed WireGuard (`warp0`, **never** Android `VpnService`), with ByeDPI as stand-in when WARP is unavailable (unless Kill Switch is ON). In **Auto** it uses WARP only while ByeDPI cannot open a few test sites.

---

## Start Here

| Control Surface | What It Does |
|-----------------|--------------|
| **Action Button** | Instant one-tap **Kill Switch** toggle. If module auto-disabled after a failed boot, collects a debug bundle and re-enables. |
| **Companion app** | "Tether Stealth": live status, kill switch, mode (Auto, ByeDPI, WARP, Off), hotspot after a restart, alerts with Share logs, conflict check, mobile data meter, Quick Settings tile and widget. Installed with the module; allow root for it in your root manager. The module works without it. |
| **WebUI** | Kill Switch, mode, hotspot after a restart, Share logs, Panic (clear all rules), Re-enable. Native in KSU-family & APatch; on Magisk use **KsuWebUI** or **MMRL**. |
| **CLI (`tsctl`)** | `tsctl status | mode auto/byedpi/warp/off | kill on/off | warp on/off | dpi on/off | hotspot on/off/now | logs | bundle new/last | conflicts | panic | enable` |
| **Config File** | `/data/adb/tether_stealth/config` (parsed safely line-by-line; no shell `eval`) |
| **Debug Bundles** | `/data/adb/tether_stealth/bundles/` (keeps the last 5). `tsctl logs` puts a copy into `Download/TetherStealth` and opens the share sheet |

---

## One module

The zip holds everything: TTL/HL, WARP, ByeDPI, the companion app and the hotspot start after a restart. The separate module **Hotspot AutoOn** is no longer needed: the installer takes over its setting and has it removed at the next restart.

---

## Updates

The app shows "Update available", downloads the whole module, checks that it comes from Tordroid, installs it through your root manager and asks for the restart. Your settings stay. KernelSU, APatch and Magisk also show the update in their own module list.

---

## Key Architecture & Safety

- **Zero Android VPN permission:** WARP uses kernel WireGuard or bundled `wireguard-go` on `warp0`. Phone apps keep their own default network or any user VPN (`tun0`, etc.) in default `ROUTE_MODE=tether`.
- **Coexistence with VPN apps:** Policy priorities `20900 / 20950 / 20960` sit after netd VPN rules (~10000–14000) and before tethering (`21000`). Foreign `tun*` interfaces are never matched or rewritten. Your own VPN and this module run at the same time in every mode. With ByeDPI, the web traffic of hotspot devices then goes through your VPN too, because Android sends traffic of root programs there; with WARP it goes through WARP.
- **ByeDPI with strict `INPUT` guard:** `ciadpi` v0.17.3 runs in transparent mode (`-E`, default args `--split 1 --disorder 1 --auto=torst`) only when WARP is down and Kill Switch is OFF. Port `1080` is blocked from both upstream and direct client connections.
- **Kill Switch (fail-closed for clients):** When `KILL_SWITCH=1`, tethered clients are `REJECT`ed if `warp0` is down (no silent leak, ByeDPI stays off). **Phone's own traffic is never blocked.**
- **Client-path Watchdog:** Probes the actual tethered client path (`warp0` UP + bound probe) using monotonic `/proc/uptime`. On WARP failure, suspends WARP for `WARP_RETRY_SEC` without wiping `WARP_ENABLED=1` from config. In default `tether` mode, a carrier dead zone does not trigger false rollback.
- **Android-native `wgcf`:** built for Android, so DNS and certificates work without `/etc/resolv.conf`. Build details: `bin/SOURCES.txt`.
- **Safe config loader:** `lib/common.sh` parses `/data/adb/tether_stealth/config` with an allowlisted line-by-line `KEY=VALUE` parser (no `. "$TS_CONFIG"`, no `eval`), supporting quoted values, CRLF, and legacy unquoted v1.1.0/v1.1.1 configs.

### Safety Guards

| Mechanism | Location |
|-----------|----------|
| Recovery flash block (`BOOTMODE` only) | `lib/install_checks.sh` (`ts_require_bootmode`) |
| Root manager detection & min version | `lib/manager_detect.sh` |
| `UNSTABLE` on other phones: Vol-Down 3s force (flash only) | `lib/force_override.sh` — **never checked at boot** |
| First-failed-boot auto-disable + 60s healthy mark | `post-fs-data.sh`, `service.sh` |
| Non-blocking boot + bounded waits | `post-fs-data.sh`, `service.sh` |
| Full idempotent cleanup & uninstall restore | `scripts/cleanup.sh`, `uninstall.sh`, `tsctl panic` |
| KernelSU BusyBox `ip` wrapper (`/system/bin/ip`) | `lib/common.sh` |

---

## Compatibility & Testing Transparency

- **Reference device:** OnePlus 12 (`waffle`, arm64, KernelSU-Next / DerpFest). OnePlus 15 and other arm64 devices install as **UNSTABLE** via 3-second Vol-Down override at flash time.
- **v1.4.1 was tested in Linux network namespaces** (real WireGuard, real `ciadpi`, in both `mksh` and BusyBox `ash`): 226 checks in each shell, plus 23 for the settings file, covering client paths, kill switch, watchdog, IPv6, `ROUTE_MODE=all`, `DPI_SCOPE=all`, settings, app messages, the hotspot start after a restart and cleanup.
- **On a real phone:** OnePlus 12, Android 17, with Wi-Fi as the source. Mobile data as the source, USB tethering, the WebUI page and battery use still need a check. Hotspot and WARP starting by themselves after a restart worked there. That was only tried on Android 17; where Android refuses the call, nothing changes.
- **Known limitations:**
  - With `ROUTE_MODE=all` and `IPV6_MODE=block`, the phone's own IPv6 traffic stays outside WARP.
  - ByeDPI handles TCP on ports 80 and 443 over IPv4. QUIC and IPv6 pass by it.
  - Hotspot DNS currently uses the phone's resolver rather than routing through WARP.
  - The companion app stays installed when the module is removed. Uninstall it like any other app.

---

## Privacy

- This project is not made by or connected with Cloudflare.
- WARP is a Cloudflare service. The first start creates a WARP account and accepts Cloudflare's terms; hotspot traffic then goes through Cloudflare. It is used only in the modes WARP and Auto; Auto starts it only when needed.
- Auto opens these pages from the phone every half hour while the hotspot is on: Wikipedia, Telegram, Signal, Discord, YouTube, X and a Google test page. Change the list with `AUTO_TEST_URLS`.
- The app sends no data about you to its maker. It asks GitHub for the newest version and the list of carrier limits, and downloads an update only when you tap Update.
- Log bundles stay on the phone until you share them. They can contain app names and network addresses.

---

## Quick Verification (On-Device)

```sh
tsctl status
iptables -t mangle -L ts_ttl_out -v -n
ip rule | grep -E '20900|20950|20960'
```

## Licence and credits

- Made by **Tordroid**: [tordroid.com](https://tordroid.com), [github.com/1tordroid](https://github.com/1tordroid)
- Free to use, change and share for noncommercial purposes under the [PolyForm Noncommercial License 1.0.0](LICENSE). Please pass on the licence and its "Required Notice" line. Commercial use needs written permission.
- Includes [wireguard-tools](https://git.zx2c4.com/wireguard-tools) (GPL-2.0), [wireguard-go](https://git.zx2c4.com/wireguard-go), [wgcf](https://github.com/ViRb3/wgcf) and [ByeDPI](https://github.com/hufrea/byedpi) (MIT). Thank you to their authors. They keep their own licences: see THIRD_PARTY_NOTICES.
- WireGuard is a registered trademark of Jason A. Donenfeld.

## Rescue

- **KSU-Next:** Vol Down ×3 at boot logo (safe mode).
- **Magisk:** Volume-key safe mode.
- **After auto-disable:** Tap **Action** to collect a debug bundle and re-enable.
- **Clear all rules immediately:** WebUI **Panic** or `tsctl panic`.
