#!/system/bin/sh
# shellcheck shell=sh
# Cloudflare WARP via WireGuard (kernel WG preferred, wireguard-go fallback).
# NO Android VpnService / NO VPN permission — root WireGuard only.
# VPN-app coexistence: priorities 20900/20950 sit AFTER netd VPN rules (10000–14000) and
# BEFORE RULE_PRIORITY_TETHERING (21000). We never touch foreign tun* (only warp0).
# Endpoint host rule uses table main so traffic to Cloudflare avoids loops even if a
# user VpnService is up. ROUTE_MODE=all can fight VPN apps — keep tether (default).
# Policy routing: tether clients -> table 205 -> warp0; endpoint via mobile.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs
ts_find_busybox || true

TS_WG="${TS_MODDIR}/bin/wg"
TS_WGCF="${TS_MODDIR}/bin/wgcf"
TS_WGO="${TS_MODDIR}/bin/wireguard-go"
TS_WG_CONF="${TS_WGDIR}/warp.conf"
TS_WGCF_ACCOUNT="${TS_WGDIR}/wgcf-account.toml"
TS_WGCF_PROFILE="${TS_WGDIR}/wgcf-profile.conf"
TS_WGO_PID="${TS_DATADIR}/wireguard-go.pid"

# netd RULE_PRIORITY_TETHERING = 21000. Stay just before it.
TS_PRIO_ENDPOINT=20900
TS_PRIO_PROBE=20940
TS_PRIO_TETHER=20950
TS_PRIO_ALL=20960
TS_TABLE=205
TS_CHAIN_FWD=ts_fwd
TS_WG_IFACE="${WG_IFACE:-warp0}"
# Mark on the tunnel's own packets, so ROUTE_MODE=all does not send them into the tunnel again.
# Bit 29 is outside the bits Android's netd uses to choose a network.
TS_FWMARK=0x20000000

ts_warp_bin_ok() {
  [ -x "$TS_WG" ] && [ -x "$TS_WGCF" ]
}

ts_warp_pick_backend() {
  case "${WG_BACKEND:-auto}" in
    kernel) TS_WG_ACTIVE=kernel; return 0 ;;
    userspace|go) TS_WG_ACTIVE=userspace; return 0 ;;
  esac
  if [ -d /sys/module/wireguard ] || [ -f /sys/module/wireguard/version ]; then
    TS_WG_ACTIVE=kernel
    return 0
  fi
  if ip link add dev ts_wg_probe type wireguard 2>/dev/null; then
    ip link del ts_wg_probe 2>/dev/null || true
    TS_WG_ACTIVE=kernel
    return 0
  fi
  TS_WG_ACTIVE=userspace
  return 0
}

ts_warp_register() {
  if [ -f "$TS_WG_CONF" ] && grep -q "PrivateKey" "$TS_WG_CONF" 2>/dev/null; then
    return 0
  fi
  if [ -f "$TS_WGCF_PROFILE" ]; then
    cp -f "$TS_WGCF_PROFILE" "$TS_WG_CONF"
    return 0
  fi
  ts_log "WARP: registering Cloudflare WARP account via wgcf (first run)"
  cd "$TS_WGDIR" || return 1
  if [ ! -f "$TS_WGCF_ACCOUNT" ]; then
    _to=""; command -v timeout >/dev/null 2>&1 && _to="timeout 60"
    if ! $_to "$TS_WGCF" register --accept-tos >/dev/null 2>"$TS_DATADIR/wgcf-register.err"; then
      ts_log "WARP: wgcf register failed: $(tr '\n' ' ' < "$TS_DATADIR/wgcf-register.err" 2>/dev/null)"
      return 1
    fi
  fi
  if ! "$TS_WGCF" generate >/dev/null 2>"$TS_DATADIR/wgcf-generate.err"; then
    ts_log "WARP: wgcf generate failed"
    return 1
  fi
  [ -f "$TS_WGCF_PROFILE" ] || return 1
  cp -f "$TS_WGCF_PROFILE" "$TS_WG_CONF"
  chmod 600 "$TS_WG_CONF" "$TS_WGCF_PROFILE" "$TS_WGCF_ACCOUNT" 2>/dev/null || true
  ts_log "WARP: profile ready at $TS_WG_CONF"
  return 0
}

ts_warp_resolve_endpoint() {
  _ep="${WARP_ENDPOINT:-engage.cloudflareclient.com:2408}"
  _host="${_ep%:*}"
  _port="${_ep##*:}"
  case "$_host" in
    *.*.*.*) TS_EP_IP="$_host"; TS_EP_PORT="$_port"; return 0 ;;
  esac
  TS_EP_IP=""
  if command -v getent >/dev/null 2>&1; then
    TS_EP_IP=$(getent ahostsv4 "$_host" 2>/dev/null | awk 'NR==1{print $1}')
  fi
  if [ -z "$TS_EP_IP" ] && [ -n "${TS_BUSYBOX:-}" ]; then
    TS_EP_IP=$("$TS_BUSYBOX" nslookup "$_host" 2>/dev/null | awk '/^Name/ {n=1} n { for (i=1;i<=NF;i++) if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) a=$i } END{print a}')
  fi
  if [ -z "$TS_EP_IP" ]; then
    _fb="${WARP_ENDPOINT_FALLBACK:-162.159.192.1:2408}"
    TS_EP_IP="${_fb%:*}"
    _port="${_fb##*:}"
    ts_log "WARP: DNS failed for $_host — using fallback $TS_EP_IP"
  fi
  TS_EP_PORT="$_port"
  return 0
}

ts_warp_parse_conf() {
  TS_WG_ADDR4=""
  TS_WG_ADDR6=""
  TS_WG_PRIV=""
  TS_WG_PUB=""
  TS_WG_PSK=""
  while IFS= read -r _line || [ -n "$_line" ]; do
    # wgcf writes "Key = value"
    _line=$(printf '%s' "$_line" | tr -d ' \t\r')
    case "$_line" in
      Address=*)
        _a=${_line#Address=}
        oldifs=$IFS; IFS=,
        for _p in $_a; do
          case "$_p" in
            *:*) TS_WG_ADDR6="$_p" ;;
            *) TS_WG_ADDR4="$_p" ;;
          esac
        done
        IFS=$oldifs
        ;;
      PrivateKey=*) TS_WG_PRIV=${_line#PrivateKey=} ;;
      PublicKey=*) TS_WG_PUB=${_line#PublicKey=} ;;
      PresharedKey=*) TS_WG_PSK=${_line#PresharedKey=} ;;
    esac
  done < "$TS_WG_CONF"
  [ -n "$TS_WG_PRIV" ] && [ -n "$TS_WG_PUB" ] && [ -n "$TS_WG_ADDR4" ]
}

ts_warp_up_iface() {
  ts_warp_pick_backend
  ts_warp_resolve_endpoint
  ts_warp_parse_conf || { ts_log "WARP: bad profile"; return 1; }

  ip link del "$TS_WG_IFACE" 2>/dev/null || true
  ts_kill_pidfile "$TS_WGO_PID" wireguard-go

  if [ "$TS_WG_ACTIVE" = "kernel" ]; then
    if ! ip link add dev "$TS_WG_IFACE" type wireguard 2>/dev/null; then
      ts_log "WARP: kernel WG create failed — falling back to wireguard-go"
      TS_WG_ACTIVE=userspace
    fi
  fi

  if [ "$TS_WG_ACTIVE" = "userspace" ]; then
    [ -x "$TS_WGO" ] || { ts_log "WARP: wireguard-go missing"; return 1; }
    [ -e /dev/net/tun ] || { ts_log "WARP: /dev/net/tun missing"; return 1; }
    mkdir -p "$TS_RUNDIR/wireguard"
    "$TS_WGO" -f "$TS_WG_IFACE" </dev/null >/dev/null 2>"$TS_DATADIR/wireguard-go.err" 9>&- &
    echo $! > "$TS_WGO_PID"
    _i=0
    while [ "$_i" -lt 15 ]; do
      ts_iface_exists "$TS_WG_IFACE" && break
      sleep 1
      _i=$((_i + 1))
    done
    ts_iface_exists "$TS_WG_IFACE" || { ts_log "WARP: wireguard-go failed to create iface"; return 1; }
  fi

  # Write runtime conf with resolved IP endpoint, then wg setconf (portable)
  _tmp="$TS_WGDIR/warp-runtime.conf"
  (
    umask 077
    {
      echo "[Interface]"
      echo "PrivateKey = $TS_WG_PRIV"
      echo "FwMark = $TS_FWMARK"
      echo "[Peer]"
      echo "PublicKey = $TS_WG_PUB"
      [ -n "$TS_WG_PSK" ] && echo "PresharedKey = $TS_WG_PSK"
      echo "Endpoint = ${TS_EP_IP}:${TS_EP_PORT}"
      echo "AllowedIPs = 0.0.0.0/0, ::/0"
      echo "PersistentKeepalive = 25"
    } > "$_tmp"
  )
  chmod 600 "$_tmp" 2>/dev/null || true
  if ! "$TS_WG" setconf "$TS_WG_IFACE" "$_tmp"; then
    ts_log "WARP: wg setconf failed"
    return 1
  fi

  ip -4 addr flush dev "$TS_WG_IFACE" 2>/dev/null || true
  ip -4 addr add "$TS_WG_ADDR4" dev "$TS_WG_IFACE" 2>/dev/null || true
  if [ -n "$TS_WG_ADDR6" ] && [ "${IPV6_MODE:-block}" != "block" ]; then
    ip -6 addr add "$TS_WG_ADDR6" dev "$TS_WG_IFACE" 2>/dev/null || true
  fi
  ip link set mtu "${MTU:-1280}" dev "$TS_WG_IFACE" 2>/dev/null || true
  ip link set up dev "$TS_WG_IFACE" 2>/dev/null || true
  ts_log "WARP: $TS_WG_IFACE up via $TS_WG_ACTIVE endpoint=${TS_EP_IP}:${TS_EP_PORT} mtu=${MTU:-1280}"
  return 0
}

ts_warp_clear_policy() {
  rm -f "$TS_RUNDIR/warp.active"
  for _prio in "$TS_PRIO_ENDPOINT" "$TS_PRIO_PROBE" "$TS_PRIO_TETHER" "$TS_PRIO_ALL"; do
    while ip -4 rule del priority "$_prio" 2>/dev/null; do :; done
    while ip -6 rule del priority "$_prio" 2>/dev/null; do :; done
  done
  ip -4 route flush table "$TS_TABLE" 2>/dev/null || true
  ip -6 route flush table "$TS_TABLE" 2>/dev/null || true
  for _t in ts_ipt ts_ip6t; do
    $_t -t nat -D POSTROUTING -o "$TS_WG_IFACE" -j MASQUERADE 2>/dev/null || true
    $_t -D FORWARD -j "$TS_CHAIN_FWD" 2>/dev/null || true
    $_t -F "$TS_CHAIN_FWD" 2>/dev/null || true
    $_t -X "$TS_CHAIN_FWD" 2>/dev/null || true
  done
  for _pat in $TETHER_IFACES; do
    ts_ip6t -D FORWARD -i "$_pat" -j REJECT 2>/dev/null || true
  done
}

# $1 = -4|-6  $2 = priority  $3... = selector. Adds the rule once.
ts_warp_rule() {
  _fam=$1; _prio=$2; shift 2
  ip "$_fam" rule show priority "$_prio" 2>/dev/null | grep -q -- "$* lookup" \
    || ip "$_fam" rule add "$@" lookup "$TS_TABLE" priority "$_prio"
}

# Android ends its own FORWARD chain with DROP for every pair it did not set up itself,
# so hotspot <-> warp0 must be accepted before that chain is reached.
ts_warp_forward() {
  _t=$1
  $_t -N "$TS_CHAIN_FWD" 2>/dev/null || true
  for _if in $(ts_tether_ifaces); do
    $_t -C "$TS_CHAIN_FWD" -i "$_if" -o "$TS_WG_IFACE" -j ACCEPT 2>/dev/null \
      || $_t -A "$TS_CHAIN_FWD" -i "$_if" -o "$TS_WG_IFACE" -j ACCEPT || return 1
    $_t -C "$TS_CHAIN_FWD" -i "$TS_WG_IFACE" -o "$_if" -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
      || $_t -A "$TS_CHAIN_FWD" -i "$TS_WG_IFACE" -o "$_if" -m state --state RELATED,ESTABLISHED -j ACCEPT || return 1
  done
  $_t -C FORWARD -j "$TS_CHAIN_FWD" 2>/dev/null || $_t -I FORWARD 1 -j "$TS_CHAIN_FWD" || return 1
  $_t -t nat -C POSTROUTING -o "$TS_WG_IFACE" -j MASQUERADE 2>/dev/null \
    || $_t -t nat -A POSTROUTING -o "$TS_WG_IFACE" -j MASQUERADE
}

# Safe to repeat: adds only what is missing, so running connections survive every tick.
# Client routing comes last, after NAT and forwarding are known to be in place.
ts_warp_apply_policy() {
  # An interface that stopped being a hotspot must not keep its rules
  _ifs=$(ts_tether_ifaces)
  if ts_ifaces_changed warp "$_ifs"; then
    while ip -4 rule del priority "$TS_PRIO_TETHER" 2>/dev/null; do :; done
    while ip -6 rule del priority "$TS_PRIO_TETHER" 2>/dev/null; do :; done
    ts_ipt -F "$TS_CHAIN_FWD" 2>/dev/null || true
    ts_ip6t -F "$TS_CHAIN_FWD" 2>/dev/null || true
    ts_ifaces_save warp "$_ifs"
  fi
  _ep=$(sed -n 's/^Endpoint = \(.*\):.*/\1/p' "$TS_WGDIR/warp-runtime.conf" 2>/dev/null)
  ip -4 route replace default dev "$TS_WG_IFACE" table "$TS_TABLE" || return 1
  ts_warp_forward ts_ipt || return 1
  ip -4 rule show priority "$TS_PRIO_ENDPOINT" 2>/dev/null | grep -q "to $_ep " \
    || ip -4 rule add to "$_ep/32" lookup main priority "$TS_PRIO_ENDPOINT" || return 1

  if [ "$IPV6_MODE" = "warp" ]; then
    ip -6 route replace default dev "$TS_WG_IFACE" table "$TS_TABLE" || return 1
    ts_warp_forward ts_ip6t || return 1
  elif [ "$IPV6_MODE" = "block" ]; then
    for _pat in $TETHER_IFACES; do
      ts_ip6t -C FORWARD -i "$_pat" -j REJECT 2>/dev/null \
        || ts_ip6t -I FORWARD 1 -i "$_pat" -j REJECT 2>/dev/null || true
    done
  fi

  _fams=-4; [ "$IPV6_MODE" = "warp" ] && _fams="-4 -6"
  for _f in $_fams; do
    case "$ROUTE_MODE" in
      all|whole|device) ts_warp_rule "$_f" "$TS_PRIO_ALL" not from all fwmark "$TS_FWMARK/$TS_FWMARK" || return 1 ;;
      *)
        for _if in $(ts_tether_ifaces); do
          ts_warp_rule "$_f" "$TS_PRIO_TETHER" from all iif "$_if" || return 1
        done
        ;;
    esac
  done
  [ -f "$TS_RUNDIR/warp.active" ] || ts_log "WARP: policy applied mode=$ROUTE_MODE table=$TS_TABLE ipv6=$IPV6_MODE"
  touch "$TS_RUNDIR/warp.active"
}

# Is the tunnel really passing traffic? Asked before any client is moved into it.
ts_warp_ready() {
  ip -4 route replace default dev "$TS_WG_IFACE" table "$TS_TABLE" || return 1
  ts_warp_rule -4 "$TS_PRIO_PROBE" from all oif "$TS_WG_IFACE" || return 1
  for _i in 1 2 3; do ts_probe "$TS_WG_IFACE" && return 0; done
  return 1
}

ts_warp_down() {
  ts_warp_clear_policy
  ip link del "$TS_WG_IFACE" 2>/dev/null || true
  ts_kill_pidfile "$TS_WGO_PID" wireguard-go
  ts_log "WARP: down"
}

ts_warp_up() {
  [ "${WARP_ENABLED:-1}" = "1" ] || { ts_log "WARP: disabled in config"; return 0; }
  ts_warp_bin_ok || { ts_log "WARP: binaries missing"; return 1; }
  ts_warp_register || return 1
  ts_warp_clear_policy
  if ! ts_warp_up_iface; then ts_warp_down; return 1; fi
  if ! ts_warp_ready; then
    ts_log "WARP: tunnel passes no traffic - clients stay on the direct path"
    ts_warp_down
    return 1
  fi
  if ! ts_warp_apply_policy; then
    ts_log "WARP: could not set client routing - rolled back"
    ts_warp_down
    return 1
  fi
  rm -f "$TS_RUNDIR/warp.suspended"
}

ts_warp_set_enabled() {
  _v="$1"
  if [ -f "$TS_CONFIG" ]; then
    if grep -q '^WARP_ENABLED=' "$TS_CONFIG" 2>/dev/null; then
      _tmp="$TS_CONFIG.tmp"
      awk -v v="$_v" 'BEGIN{d=0} /^WARP_ENABLED=/ { print "WARP_ENABLED=" v; d=1; next } { print } END { if (!d) print "WARP_ENABLED=" v }'         "$TS_CONFIG" > "$_tmp" && mv -f "$_tmp" "$TS_CONFIG"
    else
      echo "WARP_ENABLED=${_v}" >> "$TS_CONFIG"
    fi
  fi
  WARP_ENABLED="$_v"
}

ts_warp_toggle() {
  if ts_warp_active; then
    ts_warp_set_enabled 0
    ts_warp_down
    echo "warp=off"
  else
    ts_warp_set_enabled 1
    if ts_warp_up; then echo "warp=on"; else echo "warp=error"; fi
  fi
}

case "${1:-up}" in
  up|toggle|reapply-policy) ts_lock_start warp ;;
  down) ts_kill_running warp; ts_lock warp ;;  # off wins over a start that is still trying
esac

case "${1:-up}" in
  up) ts_warp_up ;;
  down) ts_warp_down ;;
  toggle) ts_warp_toggle ;;
  reapply-policy) ts_warp_apply_policy || { ts_warp_down; exit 1; } ;;
  status)
    if ts_warp_active; then echo "warp=on"; else echo "warp=off"; fi
    ;;
  *) echo "usage: warp.sh up|down|toggle|reapply-policy|status" >&2; exit 1 ;;
esac
