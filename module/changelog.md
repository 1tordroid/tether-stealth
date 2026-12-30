# Changelog

## v1.4.2 (2026-12-30)
**Improved**
- ByeDPI is now built from its public source together with this module, with three later fixes of the ByeDPI project. All its options stay the same

## v1.4.1 (2026-12-30)
**New**
- Updates inside the app: it shows "Update available", downloads the whole module, installs it through your root manager and asks for the restart. "Check for updates" is under Help

**Fixed**
- The installer said that WARP registers at the first hotspot use. It does so only in the modes WARP and Auto
- WARP could not start on phones whose kernel has no WireGuard
- Scrolled text ran under the clock

**Improved**
- WARP parts rebuilt with the newest Go and libraries
- New look for the app: the state and the way your traffic takes at a glance, mobile data as a big number, light and dark, and a comfortable width on tablets
- Log files are smaller, hold only what concerns the hotspot, and stay with the module until you share them

## v1.4.0 (2026-12-30)
**New**
- One choice instead of two switches: Auto, ByeDPI, WARP or Off, in the app, on the module page and with `tsctl mode`
- Auto stays with ByeDPI while a few test sites open, and uses WARP while one of them does not. It checks every half hour and after a change of network
- Bluetooth tethering is covered too
- Runs next to your own VPN app in every mode. Checked in a simulated network, not on a phone yet

**Changed**
- ByeDPI is the default for new installations, so no WARP account is created until you choose WARP or Auto. An update keeps your setting

## v1.3.2 (2026-12-30)
**Changed**
- The data meter is no longer made for one carrier: there is no built-in 300 GB any more. Until you set a limit it only counts, without warnings

**New**
- The app recognises the carrier of your SIM and shows a known fair-use limit with its source, if there is one. You decide whether to use it
- The list of limits is refreshed from the project page when the app opens. The app tells you when the known limit changed or when you use another carrier

## v1.3.1 (2026-12-30)
**Changed**
- The module is now simply called "Tether Stealth". Your settings stay the same
- New licence: free for noncommercial use, commercial use only with permission

**New**
- "How it works" in the app and on the module page, and the full changelog on the module page
- Update notices in your root manager, from the release page

## v1.3.0 (2026-12-30)
**New: one module for everything**
- "Hotspot AutoOn" is built in: your saved Wi-Fi hotspot can start by itself after every restart. Switch in the app, in the WebUI, or `tsctl hotspot on/off`; `tsctl hotspot now` starts it at once
- When you install this version, it takes over the setting of the separate Hotspot AutoOn module, and that module is removed at the next restart
- Off by default for new installations

**Fixed**
- A hotspot turned off while WARP was still starting left WARP running for about 5 minutes; one turned on at such a moment could wait up to a minute for WARP

## v1.2.0 (2026-12-30)
**New: companion app "Tether Stealth"**
- Live status in plain words, with switches for the kill switch, WARP and ByeDPI
- Alerts when WARP is down, clients are blocked, rules were removed or the module switched itself off, each with Share logs
- Conflict check: other TTL or hotspot modules, VPN Hotspot, AFWall+, AdGuard, foreign TTL rules
- Mobile data meter for the bill cycle (300 GB by default), with a warning at 80 and 95 percent
- Quick Settings tile for the kill switch, and a home screen widget
- The module still works on its own; `tsctl` has two new commands, `conflicts` and `bundle`

**Fixed**
- The phone's own IPv6 connection stopped working while the module was active, on Wi-Fi and mobile data. Cause: the hop limit rule also changed neighbour discovery packets, which must keep 255
- A Wi-Fi radio without a connection was treated as a hotspot, and rules stayed on it after it became the uplink
- `ROUTE_MODE=all` sent the tunnel's own packets back into the tunnel
- `DPI_SCOPE=all` and `phone` never started
- Settings with a comment or spaces after the value were misread; a wrong number could make a busy loop
- Turning WARP off, or Panic, during a WARP start left parts of it running
- The WebUI and `tsctl` toggles could not turn off a WARP that was unable to connect
- A restart within the first minutes without signal could count as a failed boot
- The message after a failed boot was sent before the phone could show it
- Status called a switched-off WARP "failed"; after Panic it said "Applying" for ever

- With another program on the ByeDPI port, hotspot web traffic could be sent to that program
- Panic could leave rules behind when a script was still waiting; now nothing starts again before a restart
- Uninstalling or switching the module off left the Android tethering settings changed. Cause: they were put back before Android was ready to store them
- A process number left over from the last start could stop a program that had nothing to do with the module
- After a safety rollback the kill switch no longer held
- Log bundles hold less about the phone

**Improved**
- Far less background work and no log writing while no hotspot is on, which saves battery and storage wear
- With the hotspot off, WARP sleeps and the watchdog sends no test packets
- Status and log are written only when something changed

## v1.1.4 (2026-12-29)
- **Bug 9 (Fix):** `customize.sh` now sets `0755` permissions on `$MODPATH/system/bin` so `/system/bin/tsctl` is executable immediately after a fresh flash.
- Security and stability improvements
- **Bug 11 (Fix):** `scripts/status.sh` now ensures the status-writer `{ ... }` block exits `0` (trailing `:`) so `mv -f "$TS_STATUS.tmp" "$TS_STATUS"` always executes even when `$_bundle` is empty; `/data/adb/tether_stealth/status` is now atomically updated on every tick.
- **Bug 12 (Fix):** All 7 helper scripts (`scripts/{debug,dpi,status,ttl,warp,watchdog,watcher}.sh`) now derive `TS_MODDIR` from `$0` when neither `TS_MODDIR` nor `MODDIR` is set, so direct invocations no longer fail with `/lib/common.sh: No such file or directory`.
- **Bug 13 (Fix):** `scripts/watcher.sh` now throttles unchanged-fingerprint re-apply ticks to every 5th idle cycle (~60 s) instead of every 12 s, eliminating continuous log spam and iptables churn while still reacting immediately on any network change.
- Tested on a OnePlus 12: WARP, TTL, kill switch, ByeDPI and log bundles

## v1.1.3
- **Bug 8 (Fix):** On Android 17 the bundled `wg` stopped at once, so WARP could not start. Rebuilt `wg` v1.0.20260223 with a newer NDK and checked it on a OnePlus 12.
- Security and stability improvements
- Parts list added

## v1.1.2
- **Bug 1 (WARP profile parser):** Fixed `wgcf-profile.conf` parsing in `scripts/warp.sh` to handle spaces around `=` (`Key = value`), so WARP actually starts.
- **Bug 2 (Android `tetherctrl_FORWARD`):** Added explicit `FORWARD` rules allowing hotspot/tether clients <-> `warp0` before Android's `tetherctrl_FORWARD` `DROP` policy.
- **Bug 3 (ByeDPI listen address + INPUT guard):** `ciadpi` now listens on all addresses behind a strict `INPUT` firewall guard (blocking upstream/direct access to port 1080) so `REDIRECT` to the hotspot gateway IP works on ports 80/443.
- **Bug 4 (Client-path watchdog):** Rewrote `scripts/watchdog.sh` to probe the tethered client path (`warp0` IFF_UP + bound probe) using monotonic `/proc/uptime`, suspending WARP for `WARP_RETRY_SEC` on failure without turning off `WARP_ENABLED` in config, and avoiding false rollbacks during phone dead zones in default `tether` mode.
- **Bug 5 (Android-native `wgcf`):** Replaced Linux `wgcf` with an Android-native arm64 build (commit `de6bba7147dc965a1b8e4de113a709750697ccea`, `GOOS=android`, cgo, NDK 29.0.14206865 android31, Go 1.27.3) so DNS resolution and Android CA trust work without `/etc/resolv.conf`.
- **Bug 6 (Safe config parsing & quoting):** Quoted space-containing values in `config.default` (`DPI_ARGS`, `MOBILE_IFACES`, `TETHER_IFACES`), replaced blind `. "$TS_CONFIG"` sourcing with a safe allowlisted line-by-line `KEY=VALUE` parser (no `eval`, handles quoted values, CRLF, and legacy unquoted v1.1.0/v1.1.1 configs cleanly), and unified `ts_cfg_set` in `lib/common.sh` so `action.sh` and `tsctl` always write properly quoted values.
- **Bug 7 (KernelSU BusyBox `ip` wrapper):** Added `ip()` wrapper in `lib/common.sh` invoking `/system/bin/ip` so KernelSU's BusyBox dummy `ip` never silently drops routing commands.
- **Reliability & safety improvements:** Idempotent firewall/policy rules (only added when missing); `iptables -w 5` lock waits; WARP takes clients only after tunnel traffic passes; ByeDPI never runs while kill-switch is ON; turning kill-switch OFF removes its rules; cleanup deletes previously unset settings instead of storing `null` and restores BPF offload override.
- **Merged from v1.1.1:** Accurate Action/WebUI/`tsctl` install text in `customize.sh`, MediaStore `content://` debug bundle sharing with `Download/TetherStealth` fallback in `scripts/debug.sh`, and detailed failure notification text.

## v1.1.1
- Install text: Action is described as the instant one-tap kill-switch toggle; panic and the other controls are named as WebUI / `tsctl`.
- Debug share: no longer starts a share intent with a raw `file://` URI (Android 7+ `FileUriExposedException`). Uses a MediaStore `content://` URI when one can be resolved, otherwise opens Download/TetherStealth and prints the exact bundle path. Bundles are still written to `/sdcard/Download/TetherStealth/` and the last 5 are kept.
- Failure notification text now includes the reason, bundle filename and full path. Shell `cmd notification post` cannot attach a Share action; that stays for the companion app.
- Watchdog: when WARP is enabled and `warp0` is up, also checks the WARP path (interface UP, recent handshake or advancing rx, or a probe bound to `warp0`). Falls back to the existing phone connectivity check when WARP is off or a bound probe is unsupported. Rollback ladder and kill-switch behaviour are unchanged.

## v1.1.0
- Safety: auto-disable after first failed boot (healthy mark + 60s)
- Network watchdog: ByeDPI drop → WARP drop → full rollback; kill-switch aware
- ByeDPI (ciadpi) transparent DPI bypass when WARP is down; no VPN permission
- WARP remains root-level WireGuard only (no VpnService); coexists with VPN apps in tether mode
- Action = instant kill-switch toggle; WebUI + `tsctl` for WARP/ByeDPI/logs/panic
- Debug bundles + rolling logcat; notify on failure; Share logs
- Licence file, THIRD_PARTY_NOTICES, .gitignore
- Other phones than the OnePlus 12 install as UNSTABLE after a key press; the device is never checked again at boot

## v1.0.0
- Initial: TTL/HL stealth, WARP, watcher, multi-manager support
