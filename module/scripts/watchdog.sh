#!/system/bin/sh
# shellcheck shell=sh
# Network safety watchdog. Checks the path the hotspot clients use, not only the phone's own.
# WARP dead -> clients go direct; phone broken by our own rules -> full rollback.
# Kill switch ON: do NOT silently fall back; keep retrying WARP; tether stays blocked.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs

TS_WG_IFACE="${WG_IFACE:-warp0}"
TS_WD_FAIL_SEC="${WATCHDOG_FAIL_SEC:-45}"
TS_WD_PROBE_SEC="${WATCHDOG_PROBE_SEC:-5}"
TS_WD_BACKOFF_SEC="${WATCHDOG_BACKOFF_SEC:-120}"
TS_WD_STATE="${TS_DATADIR}/watchdog.state"
TS_WD_PID="${TS_DATADIR}/watchdog.pid"

ts_wd_state() { [ "$(cat "$TS_WD_STATE" 2>/dev/null)" = "$1" ] || echo "$1" > "$TS_WD_STATE"; }

# A full status costs most of a CPU second on a phone: only when the state changed. The watcher
# refreshes it with every tick anyway.
ts_wd_report() {
  _st=$(cat "$TS_WD_STATE" 2>/dev/null)
  [ "$_st" = "${_reported:-}" ] && return 0
  _reported=$_st
  sh "${TS_MODDIR}/scripts/status.sh" >/dev/null 2>&1 || true
}

# Fast-fail check that warp0 has IFF_UP (bit 0x1) set in sysfs if readable.
ts_wd_warp_up() {
  _fl=$(cat "/sys/class/net/$TS_WG_IFACE/flags" 2>/dev/null || echo "")
  [ -z "$_fl" ] && return 0
  [ $((_fl & 1)) -eq 1 ]
}

# ByeDPI leaves root alone, so with DPI_SCOPE=all or phone only a probe as an ordinary user
# (2000 = shell) shows whether apps are online. Without a usable su nothing is claimed.
# BusyBox has a su of its own that knows no numbers, hence the path.
TS_SU=/system/bin/su
ts_wd_apps_ok() {
  _ph=$(cat "$TS_DATADIR/ciadpi.pid" 2>/dev/null)
  [ -n "$_ph" ] && ts_affects_phone && ts_ipt -t nat -C OUTPUT -j ts_dpi_out 2>/dev/null || return 0
  "$TS_SU" 2000 -c true >/dev/null 2>&1 || return 0
  for _u in http://1.1.1.1/cdn-cgi/trace http://connectivitycheck.gstatic.com/generate_204; do
    "$TS_SU" 2000 -c "curl -fsS -m 5 --connect-timeout 4 -o /dev/null $_u" >/dev/null 2>&1 && return 0
  done
  return 1
}

# apps (only the phone's apps are cut off) | ok | clients (phone online, but the path the clients use is dead) | offline
ts_wd_check() {
  if ts_warp_active; then
    if ts_wd_warp_up && ts_probe "$TS_WG_IFACE"; then echo ok
    elif ts_probe; then echo clients
    else echo offline; fi
  elif ts_probe; then
    if ts_wd_apps_ok; then echo ok; else echo apps; fi
  else echo offline; fi
}

ts_wd_already() {
  if [ -f "$TS_WD_PID" ]; then
    _old=$(cat "$TS_WD_PID" 2>/dev/null)
    case "$_old" in ''|*[!0-9]*) ;; *)
      [ -d "/proc/$_old" ] && tr '\000' ' ' < "/proc/$_old/cmdline" 2>/dev/null | grep -q "watchdog.sh" && return 0
      ;;
    esac
  fi
  return 1
}

ts_wd_warp_fallback() {
  # Suspend first, so the watcher does not bring it straight back
  ts_warp_suspend
  sh "${TS_MODDIR}/scripts/warp.sh" down >/dev/null 2>&1 || true
  ts_kill_apply
  sh "${TS_MODDIR}/scripts/dpi.sh" reapply >/dev/null 2>&1 || true
  if [ "$KILL_SWITCH" = "1" ]; then
    ts_log "watchdog: WARP dead, kill switch ON - clients blocked, retrying WARP"
    ts_wd_state kill_blocking
    if [ ! -f "$TS_DATADIR/watchdog-kill-logged" ]; then
      sh "${TS_MODDIR}/scripts/debug.sh" collect "killswitch-warp-down" >/dev/null 2>&1 || true
      touch "$TS_DATADIR/watchdog-kill-logged"
    fi
  else
    ts_log "watchdog: WARP dead - clients moved to the direct path, retrying WARP"
    ts_wd_state warp_fallback
  fi
}

ts_wd_run() {
  ts_wd_already && { ts_log "watchdog: already running"; exit 0; }
  echo $$ > "$TS_WD_PID"
  ts_log "watchdog: start pid=$$"
  _since=""
  _backoff_until=""

  while true; do
    if ts_disabled; then ts_switched_off "$TS_WD_PID"; fi
    ts_load_config
    _now=$(ts_uptime)

    if [ -n "$_backoff_until" ]; then
      if [ "$_now" -lt "$_backoff_until" ]; then sleep "$TS_WD_PROBE_SEC"; continue; fi
      _backoff_until=""
      rm -f "$TS_DATADIR/watchdog-rolled-back" "$TS_RUNDIR/stopped"
      ts_log "watchdog: backoff over - starting again"
      sh "${TS_MODDIR}/scripts/watcher.sh" run >/dev/null 2>&1 &
    fi

    # No hotspot, and nothing of ours in the phone's own path: let the mobile radio sleep.
    if ts_idle; then
      _since=""
      ts_wd_state idle
      ts_wd_report
      sleep 30
      continue
    fi

    _res=$(ts_wd_check)
    if [ "$_res" = "offline" ] && ! ts_affects_phone; then
      _since=""
      ts_wd_state offline
    elif [ "$_res" = "ok" ]; then
      [ -n "$_since" ] && ts_log "watchdog: net OK again"
      _since=""
      ts_wd_state ok
      [ "$AUTO_MODE" = 1 ] && sh "${TS_MODDIR}/scripts/auto.sh" check >/dev/null 2>&1
    else
      [ -n "$_since" ] || { _since=$_now; ts_log "watchdog: failing ($_res)"; }
      if [ $((_now - _since)) -lt "$TS_WD_FAIL_SEC" ]; then
        ts_wd_state failing
      elif ts_warp_active; then
        _since=""
        ts_wd_warp_fallback
      else
        ts_log "watchdog: FULL ROLLBACK"
        TS_KEEP_WATCHDOG=1 sh "${TS_MODDIR}/scripts/cleanup.sh" all "watchdog-full-rollback" >/dev/null 2>&1 || true
        ts_wd_state full_rollback
        touch "$TS_DATADIR/watchdog-rolled-back"
        sh "${TS_MODDIR}/scripts/debug.sh" fail "watchdog-full-rollback" >/dev/null 2>&1 || true
        _since=""
        _backoff_until=$(($(ts_uptime) + TS_WD_BACKOFF_SEC))
        ts_log "watchdog: backoff ${TS_WD_BACKOFF_SEC}s"
      fi
    fi
    ts_wd_report
    sleep "$TS_WD_PROBE_SEC"
  done
}

case "${1:-run}" in
  run) ts_wd_run ;;
  probe) ts_wd_check ;;
  stop)
    ts_kill_pidfile "$TS_WD_PID" watchdog.sh
    ;;
  *) echo "usage: watchdog.sh run|probe|stop" >&2; exit 1 ;;
esac
