#!/system/bin/sh
# Flash-time installer for Magisk / KernelSU / KernelSU-Next / SukiSU / APatch.
# shellcheck disable=SC2034
SKIPUNZIP=0

if [ -f "$MODPATH/error-codes.sh" ]; then
  # shellcheck source=/dev/null
  . "$MODPATH/error-codes.sh"
fi
for _lib in common.sh manager_detect.sh force_override.sh install_checks.sh; do
  if [ -f "$MODPATH/lib/$_lib" ]; then
    # shellcheck source=/dev/null
    . "$MODPATH/lib/$_lib"
  else
    ui_print "! Missing lib/$_lib"
    abort "! Incomplete zip"
  fi
done

TS_MODDIR="$MODPATH"
MODDIR="$MODPATH"

ui_print "**********************************************"
ui_print " Tether Stealth  $(grep -m1 '^version=' "$MODPATH/module.prop" 2>/dev/null | cut -d= -f2)"
ui_print " KernelSU / KSU-Next / SukiSU / APatch / Magisk"
ui_print " Made by Tordroid (1tordroid)"
ui_print "**********************************************"

# Safety: BOOTMODE only (never recovery)
ts_require_bootmode
# Manager identity + min versions (TS107 forceable)
ts_rm_enforce
# Compat report: hard abort only for !arm64 or no TTL/nft; else UNSTABLE forceable
ts_compat_enforce

ts_mkdirs
if [ -n "${TS_FORCED:-}" ]; then
  echo "$TS_FORCED" > "$TS_DATADIR/forced"
  echo "$TS_FORCED_DETAIL" > "$TS_DATADIR/forced.detail"
  ui_print "- UNSTABLE (forced: $TS_FORCED). Details: Action → status."
else
  rm -f "$TS_DATADIR/forced" "$TS_DATADIR/forced.detail"
fi

ui_print "- Checking bundled arm64 binaries..."
for _b in wg wgcf wireguard-go ciadpi; do
  if [ ! -f "$MODPATH/bin/$_b" ]; then
    ts_error_abort TS120 "Missing bin/$_b" "$TS_HINT_TS120"
  fi
  chmod 755 "$MODPATH/bin/$_b"
done

# Never ship / overwrite on-device secrets: WARP keys live only under $TS_DATADIR/wg/
if [ ! -f "$TS_DATADIR/config" ]; then
  cp -f "$MODPATH/config.default" "$TS_DATADIR/config"
  ui_print "- Wrote default config → $TS_DATADIR/config"
else
  ui_print "- Keeping existing config at $TS_DATADIR/config"
  # 1.4.0: Bluetooth tethering too, unless the list was changed by hand
  sed -i 's/^TETHER_IFACES="rndis+ ncm+ usb+ wlan+ ap+ swlan+ SoftAp+"$/TETHER_IFACES="rndis+ ncm+ usb+ wlan+ ap+ swlan+ SoftAp+ bt-pan"/' "$TS_DATADIR/config"
fi

if ts_take_over_autoon; then
  ui_print "- Hotspot AutoOn is built in now; the old module goes away at the next restart"
fi

# Safety: drop stale disable/tamper/boot flags on EVERY reflash
# (live module dir). Also clear modules_update twin if present.
ui_print "- Resetting boot-safety flags (fresh install)"
for _root in "$MODPATH" "/data/adb/modules/tether_stealth_warp" "/data/adb/modules_update/tether_stealth_warp"; do
  [ -d "$_root" ] || continue
  rm -f "$_root/disable" "$_root/boot_counter" "$_root/healthy" \
        "$_root/bootloop-guard.log" "$_root/tamper-detected" 2>/dev/null
done
rm -f "$TS_DATADIR/disable" "$TS_DATADIR/disabled.reason" \
      "$TS_DATADIR/watchdog-rolled-back" "$TS_DATADIR/watchdog.state" 2>/dev/null
echo 0 > "$MODPATH/boot_counter" 2>/dev/null

_bb=$(ts_rm_busybox_path)
[ -n "$_bb" ] && ui_print "- Busybox hint: $_bb"

# Companion app. The package service cannot read /data/adb, hence the copy.
if [ -f "$MODPATH/app.apk" ]; then
  _apk=/data/local/tmp/tether-stealth-app.apk
  if cp -f "$MODPATH/app.apk" "$_apk" && chmod 644 "$_apk" && pm install -r --user 0 "$_apk" >/dev/null 2>&1; then
    ui_print "- Companion app installed. Allow root for \"Tether Stealth\" in your root manager"
  else
    ui_print "- Companion app not installed; the module works without it"
  fi
  rm -f "$_apk" "$MODPATH/app.apk"
fi

ui_print "- Setting permissions"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
set_perm_recursive "$MODPATH/scripts" 0 0 0755 0755
if [ -d "$MODPATH/system/bin" ]; then
  set_perm_recursive "$MODPATH/system/bin" 0 0 0755 0755
fi
set_perm_recursive "$MODPATH/lib" 0 0 0755 0644
for _s in customize.sh post-fs-data.sh service.sh action.sh uninstall.sh; do
  [ -f "$MODPATH/$_s" ] && set_perm "$MODPATH/$_s" 0 0 0755
done
if [ -d "$MODPATH/webroot" ]; then
  set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
fi

ui_print " "
ui_print "Safety:"
ui_print "  • Never flash from recovery (BOOTMODE only)"
ui_print "  • Auto-disable after the FIRST failed boot"
ui_print "  • Never blocks boot; disable = skip next cycle"
ui_print "  • Network watchdog: checks client path (WARP fallback → rollback)"
ui_print "  • Action = instant one-tap kill-switch toggle"
ui_print "  • Panic / WARP / ByeDPI / Share logs: WebUI or tsctl"
ui_print "  • No device/model checks at boot"
ui_print " "
ui_print "After reboot:"
ui_print "  • TTL/HL auto-applies (USB tether + hotspot)"
ui_print "  • WARP is used only in the modes WARP and Auto; its first use accepts Cloudflare's terms"
ui_print "  • Action: INSTANT kill-switch toggle (or re-enable if disabled)"
ui_print "  • WebUI / tsctl: WARP, ByeDPI, Share logs, Panic"
ui_print "  • Start the hotspot after a restart: switch in the app or WebUI"
ui_print "  • Config: /data/adb/tether_stealth/config"
ui_print "  • Logs:   /data/adb/tether_stealth/log.txt"
ui_print " "
ui_print "Rescue: KSU-Next Vol Down x3 at boot logo (safe mode),"
ui_print "  or Magisk volume-key safe mode; or Action to re-enable"
ui_print "  after auto-disable; panic (clear rules) is in WebUI / tsctl."
ui_print "Done."
