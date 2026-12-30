#!/system/bin/sh
# shellcheck shell=sh
# Lightweight re-apply daemon. Single instance via pidfile.
# Prefer `ip monitor` when available; else poll every WATCH_INTERVAL_SEC.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs

ts_watcher_already() {
  if [ -f "$TS_PIDFILE" ]; then
    _old=$(cat "$TS_PIDFILE" 2>/dev/null)
    case "$_old" in ''|*[!0-9]*) ;; *)
      if [ -d "/proc/$_old" ]; then
        # Same script?
        if tr '\000' ' ' < "/proc/$_old/cmdline" 2>/dev/null | grep -q "watcher.sh"; then
          return 0
        fi
      fi
      ;;
    esac
  fi
  return 1
}

ts_fingerprint() {
  # Without a hotspot nobody uses the rules: look only for a hotspot or a changed config
  if ts_idle; then echo "idle $(ls -l "$TS_CONFIG" 2>/dev/null)"; return 0; fi
  # Compact fingerprint of network + tether + our rules
  {
    echo "boot=$(getprop sys.boot_completed 2>/dev/null)"
    echo "net=$(getprop sys.connectivity.metrics 2>/dev/null)"
    ls /sys/class/net 2>/dev/null
    ip -o link show 2>/dev/null | awk -F': ' '{print $2}' 
    settings get global tether_dun_required 2>/dev/null
    ts_ipt -t mangle -L ts_ttl_out -n 2>/dev/null | wc -l
    ip rule show priority 20950 2>/dev/null
    ts_tether_ifaces
    ip link show "${WG_IFACE:-warp0}" 2>/dev/null | head -1
  } | sha256sum 2>/dev/null | awk '{print $1}'
}

ts_watcher_tick() {
  if ts_disabled; then
    ts_switched_off "$TS_PIDFILE"
  fi
  ts_load_config
  sh "${TS_MODDIR}/scripts/ttl.sh" apply >/dev/null 2>&1 || true
  ts_kill_apply
  if ! ts_warp_wanted; then
    rm -f "$TS_RUNDIR/warp.suspended"
    if ts_iface_exists "$WG_IFACE"; then sh "${TS_MODDIR}/scripts/warp.sh" down >/dev/null 2>&1 || true; fi
  elif ! ts_warp_suspended; then
    if ts_warp_active; then _do=reapply-policy; else _do=up; fi
    sh "${TS_MODDIR}/scripts/warp.sh" "$_do" >/dev/null 2>&1 || ts_warp_suspend
  fi
  sh "${TS_MODDIR}/scripts/dpi.sh" reapply >/dev/null 2>&1 || true
  sh "${TS_MODDIR}/scripts/status.sh" >/dev/null 2>&1 || true
}

# A hotspot that comes or goes while the rules are being made must not count as already handled
ts_watcher_apply() {
  _was=$(ts_tether_ifaces)
  ts_watcher_tick
  _last=$(ts_fingerprint)
  [ "$_was" = "$(ts_tether_ifaces)" ] || _last=""
}

ts_watcher_run() {
  if ts_watcher_already; then
    ts_log "watcher: already running (pid $(cat "$TS_PIDFILE"))"
    exit 0
  fi
  echo $$ > "$TS_PIDFILE"
  ts_log "watcher: start pid=$$ interval=${WATCH_INTERVAL_SEC:-12}s"
  _last=""
  _idle=0
  # Initial apply
  ts_watcher_apply

  if command -v ip >/dev/null 2>&1; then
    # Mix: ip monitor with timeout fallback so we still poll
    while true; do
      if ts_disabled; then ts_switched_off "$TS_PIDFILE"; fi
      # Block briefly on link/addr/route events; wake at least every interval
      _int="${WATCH_INTERVAL_SEC:-12}"
      if command -v timeout >/dev/null 2>&1; then
        timeout "$_int" "$TS_IP" -o monitor link addr route >/dev/null 2>&1 || true
      else
        # No timeout binary: just sleep
        sleep "$_int"
      fi
      _now=$(ts_fingerprint)
      if [ "$_now" != "$_last" ]; then
        ts_log "watcher: network change detected"
        _idle=0
        ts_watcher_apply
      else
        _idle=$((_idle + 1))
        # Periodic safety re-apply (~60 s, ~5 min without a hotspot) in case netd flushed silently
        case "$_now" in idle*) _max=25 ;; *) _max=5 ;; esac
        if [ "$_idle" -ge "$_max" ]; then
          _idle=0
          ts_watcher_apply
        fi
      fi
    done
  else
    while true; do
      if ts_disabled; then ts_switched_off "$TS_PIDFILE"; fi
      sleep "${WATCH_INTERVAL_SEC:-12}"
      ts_watcher_tick
    done
  fi
}

case "${1:-run}" in
  run) ts_watcher_run ;;
  tick) ts_watcher_tick ;;
  stop)
    ts_kill_pidfile "$TS_PIDFILE" watcher.sh
    ;;
  *) echo "usage: watcher.sh run|tick|stop" >&2; exit 1 ;;
esac
