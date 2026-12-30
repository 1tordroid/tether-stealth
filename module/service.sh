#!/system/bin/sh
# shellcheck shell=sh
MODDIR="${0%/*}"
export MODDIR TS_MODDIR="$MODDIR"
LOG="$MODDIR/bootloop-guard.log"
HEALTHY="$MODDIR/healthy"
COUNTER="$MODDIR/boot_counter"

[ -f "$MODDIR/disable" ] && exit 0
[ -f /data/adb/tether_stealth/disable ] && exit 0

# shellcheck source=/dev/null
. "$MODDIR/lib/common.sh"
ts_mkdirs
ts_load_config
ts_find_busybox || true

(
  i=0
  while [ "$i" -lt 60 ]; do
    [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    ts_disabled && exit 0
    sleep 2
    i=$((i + 1))
  done
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || {
    ts_log "service: boot_completed timeout"
    echo "service: boot_completed timeout" >> "$LOG"
    exit 0
  }
  ts_disabled && exit 0
  ts_log "service: boot_completed — applying"

  # Rolling logcat buffer for pre-failure snapshots
  sh "$MODDIR/scripts/debug.sh" roll-start >/dev/null 2>&1 || true

  sleep 5
  ts_disabled && exit 0

  _bak="$TS_DATADIR/settings.bak"
  if [ ! -f "$_bak" ]; then
    _plain() { case "$1" in true|false) echo "$1" ;; ''|*[!0-9]*) echo null ;; *) echo "$1" ;; esac; }
    {
      echo "SAVED_TETHER_DUN_REQUIRED=$(_plain "$(settings get global tether_dun_required 2>/dev/null)")"
      echo "SAVED_TETHER_OFFLOAD_DISABLED=$(_plain "$(settings get global tether_offload_disabled 2>/dev/null)")"
      echo "SAVED_BPF_OFFLOAD=$(_plain "$(device_config get connectivity override_tether_enable_bpf_offload 2>/dev/null)")"
    } > "$_bak" 2>/dev/null || true
  fi

  rm -f "$TS_RUNDIR/warp.active" "$TS_RUNDIR/warp.suspended" "$TS_RUNDIR/stopped" "$TS_RUNDIR/updating" "$TS_RUNDIR"/*.ifaces "$TS_DATADIR/watchdog.state"
  ts_kill_apply
  sh "$MODDIR/scripts/ttl.sh" apply >> "$TS_LOG" 2>&1 || true

  # The watcher starts WARP or ByeDPI and retries. Waiting for WARP here would delay the
  # healthy mark by minutes without signal, and an early reboot would then count as a failed boot.
  sh "$MODDIR/scripts/watcher.sh" run >> "$TS_LOG" 2>&1 &
  sh "$MODDIR/scripts/watchdog.sh" run >> "$TS_LOG" 2>&1 &
  sh "$MODDIR/scripts/autohotspot.sh" boot >> "$TS_LOG" 2>&1 &

  _stable="${HEALTHY_DELAY_SEC:-60}"
  s=0
  while [ "$s" -lt "$_stable" ]; do
    ts_disabled && exit 0
    sleep 5
    s=$((s + 5))
  done
  echo 0 > "$COUNTER" 2>/dev/null
  touch "$HEALTHY" 2>/dev/null
  rm -f "$TS_DATADIR/disabled.reason" 2>/dev/null
  ts_log "service: healthy"
  echo "service: healthy" >> "$LOG"
  sh "$MODDIR/scripts/status.sh" >> "$TS_LOG" 2>&1 || true
) &
exit 0
