#!/system/bin/sh
# shellcheck shell=sh
# ByeDPI (ciadpi) root transparent proxy. NO VpnService / NO VPN permission.
# Runs for tether TCP when WARP is NOT up (auto).

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs

TS_CIADPI="${TS_MODDIR}/bin/ciadpi"
TS_DPI_PID="${TS_DATADIR}/ciadpi.pid"
TS_DPI_PORT="${DPI_PORT:-1080}"
TS_DPI_CHAIN="ts_dpi_redir"
TS_DPI_GUARD="ts_dpi_in"
TS_DPI_OUT="ts_dpi_out"
TS_DPI_ARGS_DEFAULT='--split 1 --disorder 1 --auto=torst'

ts_dpi_enabled() { [ "${DPI_ENABLED:-1}" = "1" ]; }

# Never with the kill switch: the proxy sends client traffic out directly.
ts_dpi_should_run() {
  ts_dpi_enabled && [ "$KILL_SWITCH" != "1" ] && ! ts_warp_active || return 1
  ts_dpi_phone || [ -n "$(ts_tether_ifaces)" ]
}

ts_dpi_phone() { [ "$DPI_SCOPE" = "all" ] || [ "$DPI_SCOPE" = "phone" ]; }

ts_dpi_clear_redir() {
  ts_ipt -t nat -D PREROUTING -j "$TS_DPI_CHAIN" 2>/dev/null || true
  ts_ipt -t nat -D OUTPUT -j "$TS_DPI_OUT" 2>/dev/null || true
  for _ch in "$TS_DPI_CHAIN" "$TS_DPI_OUT"; do
    ts_ipt -t nat -F "$_ch" 2>/dev/null || true
    ts_ipt -t nat -X "$_ch" 2>/dev/null || true
  done
}

# REDIRECT delivers to the address of the hotspot interface, so ciadpi has to listen on all
# addresses. This guard lets in only redirected hotspot connections and the phone itself.
ts_dpi_guard() {
  ts_ipt -N "$TS_DPI_GUARD" 2>/dev/null || true
  if ! ts_ipt -C "$TS_DPI_GUARD" -j DROP 2>/dev/null; then
    ts_ipt -A "$TS_DPI_GUARD" -i lo -j RETURN || return 1
    ts_ipt -A "$TS_DPI_GUARD" -j DROP || return 1
  fi
  for _if in $(ts_tether_ifaces); do
    ts_ipt -C "$TS_DPI_GUARD" -i "$_if" -m conntrack --ctstate DNAT -j RETURN 2>/dev/null \
      || ts_ipt -I "$TS_DPI_GUARD" 1 -i "$_if" -m conntrack --ctstate DNAT -j RETURN || return 1
  done
  ts_ipt -C INPUT -p tcp --dport "$TS_DPI_PORT" -j "$TS_DPI_GUARD" 2>/dev/null \
    || ts_ipt -I INPUT 1 -p tcp --dport "$TS_DPI_PORT" -j "$TS_DPI_GUARD"
}

ts_dpi_clear_guard() {
  ts_ipt -D INPUT -p tcp --dport "$TS_DPI_PORT" -j "$TS_DPI_GUARD" 2>/dev/null || true
  ts_ipt -F "$TS_DPI_GUARD" 2>/dev/null || true
  ts_ipt -X "$TS_DPI_GUARD" 2>/dev/null || true
}

ts_dpi_running() {
  _dp=$(cat "$TS_DPI_PID" 2>/dev/null)
  [ -n "$_dp" ] && [ -d "/proc/$_dp" ] || return 1
  # The open port must be ciadpi's own: with another program on it, clients would be sent there
  for _ino in $(awk -v p=":$(printf '%04X' "$TS_DPI_PORT")\$" '$2 ~ p && $4 == "0A" {print $10}' /proc/net/tcp); do
    # shellcheck disable=SC2010
    ls -l "/proc/$_dp/fd" 2>/dev/null | grep -q "socket:\[$_ino\]" && return 0
  done
  return 1
}

# Adds only what is missing.
ts_dpi_apply_redir() {
  ts_ipt -t nat -N "$TS_DPI_CHAIN" 2>/dev/null || true
  for _if in $(ts_tether_ifaces); do
    ts_ipt -t nat -C "$TS_DPI_CHAIN" -i "$_if" -p tcp -m multiport --dports "$DPI_PORTS" \
      -j REDIRECT --to-ports "$TS_DPI_PORT" 2>/dev/null \
      || ts_ipt -t nat -I "$TS_DPI_CHAIN" 1 -i "$_if" -p tcp -m multiport --dports "$DPI_PORTS" \
        -j REDIRECT --to-ports "$TS_DPI_PORT" || return 1
  done
  if ts_dpi_phone && ! ts_ipt -t nat -C OUTPUT -j "$TS_DPI_OUT" 2>/dev/null; then
    # Own chain: the kernel refuses "-m owner" in a chain that PREROUTING uses too.
    ts_ipt -t nat -N "$TS_DPI_OUT" 2>/dev/null || ts_ipt -t nat -F "$TS_DPI_OUT" || return 1
    # uid 0 = ciadpi itself; without this its own connections would loop back into it
    ts_ipt -t nat -A "$TS_DPI_OUT" -m owner --uid-owner 0 -j RETURN || return 1
    ts_ipt -t nat -A "$TS_DPI_OUT" -o lo -j RETURN || return 1
    ts_ipt -t nat -A "$TS_DPI_OUT" -p tcp -m multiport --dports "$DPI_PORTS" \
      -j REDIRECT --to-ports "$TS_DPI_PORT" || return 1
    ts_ipt -t nat -I OUTPUT 1 -j "$TS_DPI_OUT" || return 1
  fi
  ts_ipt -t nat -C PREROUTING -j "$TS_DPI_CHAIN" 2>/dev/null \
    || ts_ipt -t nat -I PREROUTING 1 -j "$TS_DPI_CHAIN"
}

ts_dpi_stop() {
  ts_dpi_clear_redir
  if [ -f "$TS_DPI_PID" ]; then
    ts_kill_pidfile "$TS_DPI_PID" ciadpi
    ts_log "DPI: stopped"
  fi
  ts_dpi_clear_guard
}

ts_dpi_start() {
  if ! ts_dpi_should_run; then
    ts_dpi_stop
    return 0
  fi
  [ -x "$TS_CIADPI" ] || { ts_log "DPI: ciadpi missing"; return 1; }
  # Interfaces or scope changed: start clean, so no old redirect or guard rule stays behind
  _ifs="$DPI_SCOPE $(ts_tether_ifaces)"
  if ts_ifaces_changed dpi "$_ifs"; then ts_dpi_stop; ts_ifaces_save dpi "$_ifs"; fi
  if ! ts_dpi_running; then
    ts_dpi_stop
    ts_dpi_guard || { ts_log "DPI: cannot protect port $TS_DPI_PORT - not started"; ts_dpi_stop; return 1; }
    _args="${DPI_ARGS:-$TS_DPI_ARGS_DEFAULT}"
    # shellcheck disable=SC2086
    "$TS_CIADPI" -i 0.0.0.0 -p "$TS_DPI_PORT" -E $_args \
      >/dev/null 2>"$TS_DATADIR/ciadpi.err" </dev/null 9>&- &
    echo $! > "$TS_DPI_PID"
    _i=0
    while [ "$_i" -lt 5 ] && ! ts_dpi_running; do sleep 1; _i=$((_i + 1)); done
    ts_dpi_running || { ts_log "DPI: start failed - clients stay on the direct path"; ts_dpi_stop; return 1; }
    ts_log "DPI: up :$TS_DPI_PORT args=$_args scope=$DPI_SCOPE"
  fi
  if ! ts_dpi_guard || ! ts_dpi_apply_redir; then
    ts_log "DPI: rules failed - rolled back"
    ts_dpi_stop
    return 1
  fi
}

ts_dpi_set_enabled() {
  _v="$1"
  if [ -f "$TS_CONFIG" ]; then
    awk -v v="$_v" 'BEGIN{d=0} /^DPI_ENABLED=/ { print "DPI_ENABLED=" v; d=1; next } { print } END { if (!d) print "DPI_ENABLED=" v }' \
      "$TS_CONFIG" > "$TS_CONFIG.tmp" && mv -f "$TS_CONFIG.tmp" "$TS_CONFIG"
  fi
  DPI_ENABLED="$_v"
}

ts_dpi_toggle() {
  if [ "${DPI_ENABLED:-1}" = "1" ]; then
    ts_dpi_set_enabled 0
    ts_dpi_stop
    echo "dpi=off"
  else
    ts_dpi_set_enabled 1
    if ts_dpi_start; then echo "dpi=on"; else echo "dpi=error"; fi
  fi
}

case "${1:-start}" in
  start|toggle|reapply) ts_lock_start dpi ;;
  stop) ts_kill_running dpi; ts_lock dpi ;;
esac

case "${1:-start}" in
  start) ts_dpi_start ;;
  stop) ts_dpi_stop ;;
  toggle) ts_dpi_toggle ;;
  status)
    if ts_dpi_running; then echo "dpi=on"; else echo "dpi=off"; fi
    ;;
  reapply)
    ts_dpi_start
    ;;
  *) echo "usage: dpi.sh start|stop|toggle|status|reapply" >&2; exit 1 ;;
esac
