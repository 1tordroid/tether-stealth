#!/system/bin/sh
# shellcheck shell=sh
# Auto mode: ByeDPI as long as it opens the test sites, WARP while it does not.
# usage: auto.sh check   (does nothing while the last answer still holds)

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs

AU_PORT=$((DPI_PORT + 1))

# A ByeDPI of our own on the phone itself: the one for the hotspot takes redirected clients only
ts_auto_open() {
  curl -fs -m 8 --connect-timeout 6 -x "socks5h://127.0.0.1:$AU_PORT" -o /dev/null "$1" 2>/dev/null
}

# byedpi | warp | nothing when it cannot be told
ts_auto_test() {
  # shellcheck disable=SC2086
  "$TS_MODDIR/bin/ciadpi" -i 127.0.0.1 -p "$AU_PORT" ${DPI_ARGS} >/dev/null 2>&1 </dev/null 9>&- &
  _ap=$!
  sleep 1
  _bad=0
  # Without this one the line itself is down, or curl cannot do it: no reason to change anything
  if [ -d "/proc/$_ap" ] && ts_auto_open "$AUTO_CONTROL_URL"; then
    for _u in $AUTO_TEST_URLS; do
      ts_auto_open "$_u" || { sleep 2; ts_auto_open "$_u"; } || { _bad=1; ts_log "auto: ByeDPI does not open $_u"; break; }
    done
    if ts_auto_open "$AUTO_CONTROL_URL"; then
      if [ "$_bad" = 1 ]; then echo warp; else echo byedpi; fi
    fi
  fi
  kill "$_ap" 2>/dev/null
}

ts_auto_check() {
  [ "$AUTO_MODE" = 1 ] && [ "$KILL_SWITCH" != 1 ] && command -v curl >/dev/null 2>&1 || return 0
  _up=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -1)
  # shellcheck disable=SC2046
  set -- $(cat "$TS_AUTO" 2>/dev/null)
  if [ "$1" = "$(ts_boot_id)" ] && [ "$2" = "${_up:-none}" ] && [ "$(ts_uptime)" -lt "${3:-0}" ]; then return 0; fi
  _old=byedpi; if ts_auto_warp; then _old=warp; fi
  _new=$(ts_auto_test)
  _next=1800; [ -n "$_new" ] || { _new=$_old; _next=120; }
  echo "$(ts_boot_id) ${_up:-none} $(($(ts_uptime) + _next)) $_new" > "$TS_AUTO.tmp" && mv -f "$TS_AUTO.tmp" "$TS_AUTO"
  [ "$_new" = "$_old" ] && return 0
  ts_log "auto: now $_new"
  sh "$TS_MODDIR/scripts/watcher.sh" tick
}

case "${1:-check}" in
  check) ts_lock_start auto; ts_auto_check ;;
  *) echo "usage: auto.sh check" >&2; exit 1 ;;
esac
