#!/system/bin/sh
# shellcheck shell=sh
# TTL/HL mangle rules (iptables preferred, nft fallback). Idempotent.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config

TS_CHAIN_OUT="ts_ttl_out"
TS_CHAIN_IN="ts_ttl_in"
TS_NFT_TABLE="ts_stealth"

ts_ttl_probe() {
  TS_TTL_BACKEND=none
  if ts_has_target /proc/net/ip_tables_targets TTL \
     || iptables -t mangle -j TTL -h >/dev/null 2>&1; then
    if ts_has_target /proc/net/ip6_tables_targets HL \
       || ip6tables -t mangle -j HL -h >/dev/null 2>&1; then
      TS_TTL_BACKEND=iptables
      return 0
    fi
  fi
  if ts_has_nft; then
    TS_TTL_BACKEND=nft
    return 0
  fi
  TS_TTL_BACKEND=none
  return 1
}

ts_ttl_ensure_chain() {
  # $1 = ipt|ip6t  $2 = chain
  _cmd="$1"
  _ch="$2"
  if [ "$_cmd" = ipt ]; then
    ts_ipt -t mangle -N "$_ch" 2>/dev/null || true
    ts_ipt -t mangle -F "$_ch" 2>/dev/null || true
  else
    ts_ip6t -t mangle -N "$_ch" 2>/dev/null || true
    ts_ip6t -t mangle -F "$_ch" 2>/dev/null || true
  fi
}

ts_ttl_hook() {
  # Ensure jump from POSTROUTING/PREROUTING into our chain (once)
  _cmd="$1"   # ipt|ip6t
  _hook="$2"  # POSTROUTING|PREROUTING
  _ch="$3"
  if [ "$_cmd" = ipt ]; then
    if ! ts_ipt -t mangle -C "$_hook" -j "$_ch" 2>/dev/null; then
      ts_ipt -t mangle -I "$_hook" 1 -j "$_ch" 2>/dev/null \
        || ts_ipt -t mangle -A "$_hook" -j "$_ch" 2>/dev/null || true
    fi
  else
    if ! ts_ip6t -t mangle -C "$_hook" -j "$_ch" 2>/dev/null; then
      ts_ip6t -t mangle -I "$_hook" 1 -j "$_ch" 2>/dev/null \
        || ts_ip6t -t mangle -A "$_hook" -j "$_ch" 2>/dev/null || true
    fi
  fi
}

ts_ttl_hook_all() {
  ts_ttl_hook ipt POSTROUTING "$TS_CHAIN_OUT"
  ts_ttl_hook ipt PREROUTING "$TS_CHAIN_IN"
  ts_ttl_hook ip6t POSTROUTING "$TS_CHAIN_OUT"
  ts_ttl_hook ip6t PREROUTING "$TS_CHAIN_IN"
}

ts_ttl_apply_ipt() {
  _ttl="${TTL_VALUE:-64}"
  _in="${TTL_INCOMING:-65}"
  _mif="${MOBILE_IFACES:-rmnet_data+ rmnet+ ccmni+ wwan+}"
  _tif="${TETHER_IFACES:-rndis+ ncm+ usb+ wlan+ ap+ swlan+}"
  _wg="${WG_IFACE:-warp0}"

  # Refill only when a rule is missing: a flush lets packets out with the wrong TTL.
  _n=0; for _pat in $_mif "$_wg"; do _n=$((_n + 1)); done
  _m=0; for _pat in $_tif; do _m=$((_m + 1)); done
  if [ "$(ts_ipt -t mangle -S "$TS_CHAIN_OUT" 2>/dev/null | grep -c -- "--ttl-set $_ttl\$")" = "$_n" ] \
     && [ "$(ts_ip6t -t mangle -S "$TS_CHAIN_OUT" 2>/dev/null | grep -c -- "--hl-set $_ttl\$")" = "$_n" ] \
     && [ "$(ts_ipt -t mangle -S "$TS_CHAIN_IN" 2>/dev/null | grep -c -- "--ttl-set $_in\$")" = "$_m" ] \
     && [ "$(ts_ip6t -t mangle -S "$TS_CHAIN_IN" 2>/dev/null | grep -c -- "--hl-set $_in\$")" = "$_m" ]; then
    ts_ttl_hook_all
    return 0
  fi

  ts_ttl_ensure_chain ipt "$TS_CHAIN_OUT"
  ts_ttl_ensure_chain ipt "$TS_CHAIN_IN"
  ts_ttl_ensure_chain ip6t "$TS_CHAIN_OUT"
  ts_ttl_ensure_chain ip6t "$TS_CHAIN_IN"
  TS_TTL_CHANGED=1

  # Neighbour discovery must arrive with hop limit 255 and multicast listener messages with 1.
  # With any other value they are dropped and the phone loses IPv6.
  for _ch in "$TS_CHAIN_OUT" "$TS_CHAIN_IN"; do
    for _type in 130 131 132 133 134 135 136 137 143; do
      ts_ip6t -t mangle -A "$_ch" -p icmpv6 --icmpv6-type "$_type" -j RETURN 2>/dev/null || true
    done
  done

  for _pat in $_mif "$_wg"; do
    ts_ipt -t mangle -A "$TS_CHAIN_OUT" -o "$_pat" -j TTL --ttl-set "$_ttl" 2>/dev/null || true
    ts_ip6t -t mangle -A "$TS_CHAIN_OUT" -o "$_pat" -j HL --hl-set "$_ttl" 2>/dev/null || true
  done

  for _pat in $_tif; do
    ts_ipt -t mangle -A "$TS_CHAIN_IN" -i "$_pat" -j TTL --ttl-set "$_in" 2>/dev/null || true
    ts_ip6t -t mangle -A "$TS_CHAIN_IN" -i "$_pat" -j HL --hl-set "$_in" 2>/dev/null || true
  done

  ts_ttl_hook_all
  return 0
}

ts_ttl_apply_nft() {
  _ttl="${TTL_VALUE:-64}"
  _in="${TTL_INCOMING:-65}"
  if nft list table inet "$TS_NFT_TABLE" >/dev/null 2>&1; then nft delete table inet "$TS_NFT_TABLE" 2>/dev/null || true; fi
  nft add table inet "$TS_NFT_TABLE" 2>/dev/null || return 1
  nft add chain inet "$TS_NFT_TABLE" postrouting \
    '{ type filter hook postrouting priority 300; policy accept; }' 2>/dev/null || return 1
  nft add chain inet "$TS_NFT_TABLE" prerouting \
    '{ type filter hook prerouting priority -150; policy accept; }' 2>/dev/null || return 1

  # Same reason as in ts_ttl_apply_ipt
  for _ch in postrouting prerouting; do
    nft add rule inet "$TS_NFT_TABLE" "$_ch" icmpv6 type '{ 130-137, 143 }' return 2>/dev/null || return 1
  done

  for _pat in ${MOBILE_IFACES:-rmnet_data+}; do
    _pref=${_pat%+}
    nft add rule inet "$TS_NFT_TABLE" postrouting oifname "${_pref}*" ip ttl set "$_ttl" 2>/dev/null || true
    nft add rule inet "$TS_NFT_TABLE" postrouting oifname "${_pref}*" ip6 hoplimit set "$_ttl" 2>/dev/null || true
  done
  for _pat in ${TETHER_IFACES:-rndis+}; do
    _pref=${_pat%+}
    nft add rule inet "$TS_NFT_TABLE" prerouting iifname "${_pref}*" ip ttl set "$_in" 2>/dev/null || true
    nft add rule inet "$TS_NFT_TABLE" prerouting iifname "${_pref}*" ip6 hoplimit set "$_in" 2>/dev/null || true
  done
  return 0
}

ts_ttl_android_settings() {
  if [ "${DISABLE_DUN:-1}" = "1" ]; then
    settings put global tether_dun_required 0 >/dev/null 2>&1 || true
  fi
  if [ "${DISABLE_TETHER_OFFLOAD:-1}" = "1" ]; then
    # 1 = hardware/BPF offload disabled so packets hit the kernel stack
    settings put global tether_offload_disabled 1 >/dev/null 2>&1 || true
  fi
  # Best-effort: DeviceConfig override for BPF offload (may need reboot / be ignored)
  if command -v device_config >/dev/null 2>&1; then
    device_config put connectivity override_tether_enable_bpf_offload false >/dev/null 2>&1 || true
  fi
}

ts_ttl_apply() {
  ts_ttl_android_settings
  if ! ts_ttl_probe; then
    ts_log "TTL: UNSUPPORTED — no iptables TTL/HL and no nft"
    echo "ttl_backend=none"
    return 1
  fi
  case "$TS_TTL_BACKEND" in
    iptables)
      if ts_ttl_apply_ipt; then
        [ -n "${TS_TTL_CHANGED:-}" ] && ts_log "TTL: applied via iptables/ip6tables (TTL/HL=${TTL_VALUE:-64})"
        echo "ttl_backend=iptables"
        return 0
      fi
      ;;
    nft)
      if ts_ttl_apply_nft; then
        ts_log "TTL: applied via nftables"
        echo "ttl_backend=nft"
        return 0
      fi
      ;;
  esac
  ts_log "TTL: apply failed (backend=$TS_TTL_BACKEND)"
  return 1
}

ts_ttl_status() {
  if ts_ipt -t mangle -L "$TS_CHAIN_OUT" -n >/dev/null 2>&1; then
    echo "ttl_active=1"
  elif ts_has_nft && nft list table inet "$TS_NFT_TABLE" >/dev/null 2>&1; then
    echo "ttl_active=1"
  else
    echo "ttl_active=0"
  fi
}

# CLI
case "${1:-apply}" in
  apply) ts_mkdirs; ts_lock_start ttl; ts_ttl_apply ;;
  status) ts_ttl_status ;;
  probe) ts_ttl_probe; echo "ttl_backend=$TS_TTL_BACKEND" ;;
  *) echo "usage: ttl.sh apply|status|probe" >&2; exit 1 ;;
esac
