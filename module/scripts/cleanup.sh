#!/system/bin/sh
# shellcheck shell=sh
# Full rollback of every rule/route/iface this module creates.
# Used by: uninstall.sh, action panic, watchdog full-rollback, disable path.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-${0%/*}/..}}"
# Resolve when called as scripts/cleanup.sh
case "$TS_MODDIR" in
  */scripts) TS_MODDIR="${TS_MODDIR%/scripts}" ;;
esac
# shellcheck source=/dev/null
[ -f "$TS_MODDIR/lib/common.sh" ] && . "$TS_MODDIR/lib/common.sh"
ts_load_config 2>/dev/null || true
ts_mkdirs 2>/dev/null || true

TS_WG_IFACE="${WG_IFACE:-warp0}"
TS_TABLE=205
TS_PRIO_ENDPOINT=20900
TS_PRIO_PROBE=20940
TS_PRIO_TETHER=20950
TS_PRIO_ALL=20960
TS_CHAIN_OUT=ts_ttl_out
TS_CHAIN_IN=ts_ttl_in
TS_NFT_TABLE=ts_stealth

ts_cleanup_watcher() {
  # The watchdog calls this itself; it must survive to switch things back on
  [ -n "${TS_KEEP_WATCHDOG:-}" ] || ts_kill_pidfile "$TS_DATADIR/watchdog.pid" watchdog.sh
  ts_kill_pidfile "$TS_PIDFILE" watcher.sh
  [ -n "${TS_KEEP_WATCHDOG:-}" ] || ts_kill_pidfile "$TS_DATADIR/autohotspot.pid" autohotspot.sh
  [ -n "${TS_KEEP_WATCHDOG:-}" ] || ts_kill_pidfile "$TS_DATADIR/logs/logcat.pid" debug.sh
  # A start that is still working would put rules back after this cleanup
  for _s in ttl warp dpi; do ts_kill_running "$_s"; done
  ts_kill_pidfile "$TS_DATADIR/wireguard-go.pid" wireguard-go
}

ts_cleanup_iptables() {
  # Hooks
  ts_ipt -t mangle -D POSTROUTING -j "$TS_CHAIN_OUT" 2>/dev/null || true
  ts_ipt -t mangle -D PREROUTING -j "$TS_CHAIN_IN" 2>/dev/null || true
  ts_ip6t -t mangle -D POSTROUTING -j "$TS_CHAIN_OUT" 2>/dev/null || true
  ts_ip6t -t mangle -D PREROUTING -j "$TS_CHAIN_IN" 2>/dev/null || true
  # Chains
  for _ch in "$TS_CHAIN_OUT" "$TS_CHAIN_IN"; do
    ts_ipt -t mangle -F "$_ch" 2>/dev/null || true
    ts_ipt -t mangle -X "$_ch" 2>/dev/null || true
    ts_ip6t -t mangle -F "$_ch" 2>/dev/null || true
    ts_ip6t -t mangle -X "$_ch" 2>/dev/null || true
  done
  # NAT / FORWARD leftovers
  ts_ipt -t nat -D POSTROUTING -o "$TS_WG_IFACE" -j MASQUERADE 2>/dev/null || true
  ts_ip6t -t nat -D POSTROUTING -o "$TS_WG_IFACE" -j MASQUERADE 2>/dev/null || true
  for _pat in ${TETHER_IFACES:-rndis+ ncm+ usb+ wlan+ ap+ swlan+ SoftAp+ bt-pan}; do
    ts_ipt -D FORWARD -i "$_pat" -j REJECT 2>/dev/null || true
    ts_ip6t -D FORWARD -i "$_pat" -j REJECT 2>/dev/null || true
  done
  # After a rollback the kill switch, if on, stays: it does not touch the phone's own traffic
  [ -n "${TS_KEEP_WATCHDOG:-}" ] || KILL_SWITCH=0 ts_kill_apply
  for _t in ts_ipt ts_ip6t; do
    $_t -D FORWARD -j ts_fwd 2>/dev/null || true
    $_t -F ts_fwd 2>/dev/null || true
    $_t -X ts_fwd 2>/dev/null || true
  done
  # nft
  if command -v nft >/dev/null 2>&1; then
    nft delete table inet "$TS_NFT_TABLE" 2>/dev/null || true
  fi
}

ts_cleanup_policy() {
  rm -f "$TS_RUNDIR/warp.active" "$TS_RUNDIR/warp.suspended" "$TS_RUNDIR"/*.ifaces
  for _prio in "$TS_PRIO_ENDPOINT" "$TS_PRIO_PROBE" "$TS_PRIO_TETHER" "$TS_PRIO_ALL"; do
    while ip -4 rule del priority "$_prio" 2>/dev/null; do :; done
    while ip -6 rule del priority "$_prio" 2>/dev/null; do :; done
  done
  ip -4 route flush table "$TS_TABLE" 2>/dev/null || true
  ip -6 route flush table "$TS_TABLE" 2>/dev/null || true
}

ts_cleanup_iface() {
  ip link del "$TS_WG_IFACE" 2>/dev/null || true
}

# "null" is how Android prints an unset value; writing it back would store the word.
ts_restore() {
  if [ "$2" = "null" ] || [ -z "$2" ]; then settings delete global "$1" >/dev/null 2>&1 || true
  else settings put global "$1" "$2" >/dev/null 2>&1 || true; fi
}

# One saved value. The file is only read, never run; anything but a number, true or false counts as unset.
ts_saved() {
  _v=$(sed -n "s/^$1=//p" "$_bak" | head -n 1)
  case "$_v" in true|false) ;; *[!0-9]*) _v=null ;; esac
  echo "$_v"
}

ts_cleanup_settings() {
  _bak="${TS_DATADIR:-/data/adb/tether_stealth}/settings.bak"
  [ -f "$_bak" ] || return 0
  ! grep -q '^SAVED_TETHER_DUN_REQUIRED=' "$_bak" || ts_restore tether_dun_required "$(ts_saved SAVED_TETHER_DUN_REQUIRED)"
  ! grep -q '^SAVED_TETHER_OFFLOAD_DISABLED=' "$_bak" || ts_restore tether_offload_disabled "$(ts_saved SAVED_TETHER_OFFLOAD_DISABLED)"
  if grep -q '^SAVED_BPF_OFFLOAD=' "$_bak" && command -v device_config >/dev/null 2>&1; then
    _bpf=$(ts_saved SAVED_BPF_OFFLOAD)
    if [ "$_bpf" = "null" ] || [ -z "$_bpf" ]; then
      device_config delete connectivity override_tether_enable_bpf_offload >/dev/null 2>&1 || true
    else
      device_config put connectivity override_tether_enable_bpf_offload "$_bpf" >/dev/null 2>&1 || true
    fi
  fi
}

ts_cleanup_dpi() {
  ts_ipt -t nat -D PREROUTING -j ts_dpi_redir 2>/dev/null || true
  ts_ipt -t nat -D OUTPUT -j ts_dpi_out 2>/dev/null || true
  for _ch in ts_dpi_redir ts_dpi_out; do
    ts_ipt -t nat -F "$_ch" 2>/dev/null || true
    ts_ipt -t nat -X "$_ch" 2>/dev/null || true
  done
  ts_ipt -D INPUT -p tcp --dport "${DPI_PORT:-1080}" -j ts_dpi_in 2>/dev/null || true
  ts_ipt -F ts_dpi_in 2>/dev/null || true
  ts_ipt -X ts_dpi_in 2>/dev/null || true
  ts_kill_pidfile "$TS_DATADIR/ciadpi.pid" ciadpi
}

ts_cleanup_all() {
  _reason="${1:-manual}"
  if type ts_log >/dev/null 2>&1; then
    ts_log "cleanup: full rollback ($_reason)"
  fi
  if [ -n "${TS_KEEP_WATCHDOG:-}" ]; then echo rollback; else echo stopped; fi > "$TS_RUNDIR/stopped"
  ts_cleanup_watcher
  ts_cleanup_dpi
  ts_cleanup_policy
  ts_cleanup_iptables
  ts_cleanup_iface
  ts_cleanup_settings
  if type ts_log >/dev/null 2>&1; then
    ts_log "cleanup: done ($_reason)"
  fi
}

case "${1:-all}" in
  all) ts_cleanup_all "${2:-manual}" ;;
  watcher) ts_cleanup_watcher ;;
  dpi) ts_cleanup_dpi ;;
  iptables) ts_cleanup_iptables ;;
  policy) ts_cleanup_policy ;;
  iface) ts_cleanup_iface ;;
  settings) ts_cleanup_settings ;;
  *) echo "usage: cleanup.sh all|watcher|iptables|policy|iface|settings [reason]" >&2; exit 1 ;;
esac
