#!/system/bin/sh
# shellcheck shell=sh
# Action button: INSTANT kill-switch toggle (all managers).
# If disabled after failure: re-enable + create debug bundle (no prompts).

MODDIR="${0%/*}"
export MODDIR TS_MODDIR="$MODDIR"
# shellcheck source=/dev/null
. "$MODDIR/lib/common.sh"
ts_mkdirs
ts_load_config

ts_apply_kill() {
  ts_kill_apply
  sh "$MODDIR/scripts/dpi.sh" reapply >/dev/null 2>&1 || true
}

echo "===== Tether Stealth ====="

# Disabled after a failure: switch it on again (no prompt)
if [ -f "$MODDIR/disable" ] || [ -f "$TS_DATADIR/disable" ]; then
  echo "STATE: DISABLED — re-enabling"
  sh "$MODDIR/scripts/debug.sh" fail "reenable-after-disable" >/dev/null 2>&1
  rm -f "$MODDIR/disable" "$TS_DATADIR/disable" "$TS_DATADIR/disabled.reason"
  rm -f "$MODDIR/boot_counter" "$MODDIR/healthy"
  echo 0 > "$MODDIR/boot_counter" 2>/dev/null
  echo restart_needed > "$TS_DATADIR/watchdog.state"
  sh "$MODDIR/scripts/status.sh" >/dev/null 2>&1 || true
  echo "Re-enabled. Reboot to start the module."
  echo "To share the logs: Share logs in the app, or su -c tsctl logs"
  echo "==============================="
  exit 0
fi

# Instant kill-switch toggle
_cur="${KILL_SWITCH:-0}"
if [ "$_cur" = "1" ]; then _new=0; else _new=1; fi
ts_cfg_set KILL_SWITCH "$_new"
KILL_SWITCH="$_new"
ts_apply_kill
if [ "$_new" = "1" ]; then
  echo "Kill switch: ON (tether blocked when WARP is down; phone traffic OK)"
else
  echo "Kill switch: OFF"
fi
sh "$MODDIR/scripts/status.sh"
echo ""
[ -f "$TS_STATUS" ] && cat "$TS_STATUS"
echo ""
echo "More controls: WebUI (KSU/APatch) or Magisk via KsuWebUI/MMRL"
echo "CLI: tsctl status|mode auto/byedpi/warp/off|kill on/off|warp on/off|dpi on/off|hotspot on/off/now|logs|panic|enable"
echo "==============================="
