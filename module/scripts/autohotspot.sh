#!/system/bin/sh
# shellcheck shell=sh
# Turns the saved Wi-Fi hotspot on after a restart. Until v1.2.0 this was the separate module "Hotspot AutoOn".
# usage: autohotspot.sh boot|now   USB tethering is never touched.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs
AH_MODE="${1:-boot}"
AH_PIDFILE="$TS_DATADIR/autohotspot.pid"
AH_SETTLE=15
AH_WINDOW=300

ah_uptime() { cut -d. -f1 /proc/uptime; }
ah_on() { timeout 20 dumpsys tethering 2>/dev/null | grep -qE '^[[:space:]]*(wlan|softap|swlan|ap_br_wlan|ap_br_softap)[0-9]+ - TetheredState'; }
ah_ready() {
  timeout 10 service check wifi 2>/dev/null | grep -q found \
    && timeout 10 service check tethering 2>/dev/null | grep -q found \
    && timeout 10 cmd wifi status >/dev/null 2>&1
}

# The switch, Panic and a disabled module also stop a start that is still being tried
ah_wanted() {
  [ "$AH_MODE" = now ] && return 0
  ts_load_config
  [ "$AUTO_HOTSPOT" = 1 ] && ! ts_disabled && ! ts_stopped
}

# ITetheringConnector.startTethering (call 4): Wi-Fi, global, no hotspot settings = the saved ones. $1 = calling package
ah_call() {
  timeout 20 service call tethering 4 i32 1 i32 48 i32 0 i32 0 i32 0 i32 0 i32 0 i32 0 i32 1 i32 0 \
    i32 -1 i32 -1 i32 -1 s16 "$1" s16 tether_stealth null >/dev/null 2>&1
}

# $1 = highest number of attempts. Which caller Android accepts differs between versions.
ah_start() {
  _try=0
  for _wait in 5 10 20 30 40 0; do
    ah_on && return 0
    ah_wanted && [ "$_try" -lt "$1" ] || return 1
    _try=$((_try + 1))
    case $((_try % 3)) in 1) ah_call com.android.shell ;; 2) ah_call android ;; *) ah_call com.android.settings ;; esac
    _n=0
    while [ "$_n" -lt 8 ]; do ah_on && return 0; sleep 2; _n=$((_n + 1)); done
    ts_log "autohotspot: attempt $_try did not turn the hotspot on"
    [ "$_try" -lt "$1" ] && sleep "$_wait"
  done
  return 1
}

if [ "$AH_MODE" = now ]; then
  if ah_start 3; then echo "hotspot=on"; exit 0; fi
  echo "hotspot=failed"; exit 1
fi

ah_wanted || exit 0
echo $$ > "$AH_PIDFILE"
_t0=$(ah_uptime)
_i=0
while [ "$_i" -lt 60 ] && ! ah_ready; do sleep 2; _i=$((_i + 1)); done
sleep "$AH_SETTLE"
if ah_start 6; then
  ts_log "autohotspot: hotspot is on"
  # Some systems drop it again right after the start. At most 2 repairs, so a hotspot turned off on purpose stays off.
  _fix=0; _off=0
  while [ $(($(ah_uptime) - _t0)) -lt "$AH_WINDOW" ] && [ "$_fix" -lt 2 ] && ah_wanted; do
    sleep 10
    if ah_on; then _off=0; continue; fi
    _off=$((_off + 1))
    [ "$_off" -lt 2 ] && continue
    _off=0; _fix=$((_fix + 1))
    ts_log "autohotspot: hotspot dropped, turning it on again ($_fix of 2)"
    ah_start 2
  done
elif ah_wanted; then
  ts_log "autohotspot: could not turn the hotspot on"
fi
rm -f "$AH_PIDFILE"
