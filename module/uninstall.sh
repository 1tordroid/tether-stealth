#!/system/bin/sh
# shellcheck shell=sh
# Root managers run this early in a start, before Android's settings service is there, and delete the
# module folder right after. So a copy waits in the background, puts the settings back and removes itself.
MODDIR="${0%/*}"
DATADIR="${TS_DATADIR:-/data/adb/tether_stealth}"
W="$DATADIR/uninstall"
rm -rf "$W"; mkdir -p "$W"
cp -r "$MODDIR/lib" "$MODDIR/scripts" "$W/" || exit 0
(
  i=0
  while [ "$i" -lt 150 ] && [ "$(getprop sys.boot_completed 2>/dev/null)" != 1 ]; do sleep 2; i=$((i + 1)); done
  # Installed again in the meantime: leave everything to the new copy
  if [ ! -d /data/adb/modules/tether_stealth_warp ]; then
    rm -f "$DATADIR/logs/logcat.pid"
    TS_MODDIR="$W" sh "$W/scripts/cleanup.sh" all uninstall
  fi
  rm -rf "$W"
) </dev/null >/dev/null 2>&1 &
# /data/adb/tether_stealth (settings and WARP account) stays for a new installation
exit 0
