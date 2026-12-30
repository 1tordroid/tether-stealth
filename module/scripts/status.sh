#!/system/bin/sh
# shellcheck shell=sh
# Live status + emoji module.prop description. Green check only if net verified.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_mkdirs
ts_lock status
ts_load_config

_disabled=0
_reason=""
if [ -f "${TS_MODDIR}/disable" ] || [ -f "$TS_DATADIR/disable" ]; then
  _disabled=1
  [ -f "$TS_DATADIR/disabled.reason" ] && _reason=$(cat "$TS_DATADIR/disabled.reason" 2>/dev/null)
fi

_ttl=0
_warp=off
_dpi=off
_kill="${KILL_SWITCH:-0}"
_wg="${WG_IFACE:-warp0}"
_net=0
_mif="?"
_bundle=""

if [ "$_disabled" = "0" ]; then
  if ts_ipt -t mangle -L ts_ttl_out -n >/dev/null 2>&1; then _ttl=1
  elif command -v nft >/dev/null 2>&1 && nft list table inet ts_stealth >/dev/null 2>&1; then _ttl=1; fi
  if ts_warp_active; then _warp=on; fi
  if [ -f "$TS_DATADIR/ciadpi.pid" ] && [ -d "/proc/$(cat "$TS_DATADIR/ciadpi.pid" 2>/dev/null)" ]; then _dpi=on; fi
  _mif=$(ts_list_matching_ifaces "${MOBILE_IFACES:-rmnet_data+ rmnet+}" | head -1)
  [ -z "$_mif" ] && _mif="?"
  # Connectivity verified flag (written by watchdog/probe)
  if [ -f "$TS_DATADIR/watchdog.state" ]; then
    case "$(cat "$TS_DATADIR/watchdog.state" 2>/dev/null)" in
      ok) _net=1 ;;
    esac
  fi
fi
[ -f "$TS_DATADIR/last_debug_bundle" ] && _bundle=$(cat "$TS_DATADIR/last_debug_bundle" 2>/dev/null)
_forced=""; [ -f "$TS_DATADIR/forced" ] && _forced=$(cat "$TS_DATADIR/forced" 2>/dev/null)
_we=0; if ts_warp_chosen; then _we=1; fi  # Auto that does not need WARP counts as off
_wd=""; [ -f "$TS_DATADIR/watchdog.state" ] && _wd=$(cat "$TS_DATADIR/watchdog.state" 2>/dev/null)

_new=$(
  echo "disabled=$_disabled"
  [ -n "$_reason" ] && echo "disabled_reason=$_reason"
  echo "ttl_active=$_ttl"
  echo "warp=$_warp"
  echo "mode=$(ts_mode)"
  echo "warp_enabled=$_we"
  echo "dpi=$_dpi"
  echo "dpi_enabled=$DPI_ENABLED"
  echo "auto_hotspot=$AUTO_HOTSPOT"
  echo "kill_switch=$_kill"
  echo "net_verified=$_net"
  echo "route_mode=${ROUTE_MODE:-tether}"
  echo "mobile_iface=$_mif"
  echo "wg_iface=$_wg"
  echo "ipv6_mode=${IPV6_MODE:-block}"
  [ -n "$_forced" ] && echo "forced=$_forced"
  _up=$(ts_update_ready); [ -n "$_up" ] && echo "update_ready=$_up"
  [ -n "$_wd" ] && echo "watchdog=$_wd"
  [ -f "$TS_RUNDIR/warp.suspended" ] && echo "warp_retry=1"
  [ -n "$_bundle" ] && echo "debug_bundle=$_bundle"
)
# This runs every few seconds: write only what changed
if [ "$_new" != "$(cat "$TS_STATUS" 2>/dev/null)" ]; then
  printf '%s\n' "$_new" > "$TS_STATUS.tmp" && mv -f "$TS_STATUS.tmp" "$TS_STATUS"
fi
ts_app_send "$_new"

# Description
if [ "$_disabled" = "1" ]; then
  _desc="❌ Disabled after failed boot – tap Action to switch it on again"
else
  _ttl_e="❌"; [ "$_ttl" = "1" ] && _ttl_e="✅"
  _warp_e="❌"; [ "$_warp" = "on" ] && _warp_e="✅"
  _dpi_e="⏸"
  [ "$_dpi" = "on" ] && _dpi_e="✅"
  [ "$_warp" = "on" ] && _dpi_e="⏸"
  _kill_e="🔓 OFF"; [ "$_kill" = "1" ] && _kill_e="🔒 ON"

  if [ "$_wd" = "restart_needed" ]; then
    _desc="🔄 Not running. Restart the phone to start the module"
  elif [ "$_wd" = "idle" ] && [ "$_ttl" = "1" ]; then
    _desc="💤 Ready, hotspot is off | TTL ${_ttl_e} | Kill ${_kill_e}"
  elif [ "$_kill" = "1" ] && [ "$_warp" != "on" ]; then
    _desc="🔒 Kill switch blocking – WARP down | TTL ${_ttl_e} | ByeDPI ${_dpi_e}"
  elif [ "$_we" = "1" ] && { [ "$_wd" = "warp_fallback" ] || { [ "$_warp" != "on" ] && [ "$_dpi" = "on" ]; }; }; then
    _desc="⚠️ WARP failed → direct + ByeDPI | TTL ${_ttl_e} | Kill ${_kill_e}"
  elif [ "$_wd" = "full_rollback" ] || [ -f "$TS_DATADIR/watchdog-rolled-back" ]; then
    _desc="⚠️ Watchdog rolled back | Kill ${_kill_e} – check logs"
  elif [ "$_net" = "1" ] && [ "$_ttl" = "1" ]; then
    _desc="✅ Working | TTL ${_ttl_e} | WARP ${_warp_e} | ByeDPI ${_dpi_e} | Kill ${_kill_e}"
  else
    _desc="⏳ Applying | TTL ${_ttl_e} | WARP ${_warp_e} | ByeDPI ${_dpi_e} | Kill ${_kill_e}"
  fi
  [ -n "$_forced" ] && _desc="UNSTABLE (forced) | ${_desc}"
fi
_desc="${_desc} · Tordroid"
ts_update_module_desc "$_desc"
echo "$_desc"
