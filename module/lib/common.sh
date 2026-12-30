#!/system/bin/sh
# shellcheck shell=sh
# Shared helpers for Tether Stealth.
# shellcheck disable=SC2034

TS_MODDIR="${TS_MODDIR:-${MODDIR:-${MODPATH:-}}}"
TS_DATADIR="${TS_DATADIR:-/data/adb/tether_stealth}"
TS_CONFIG="${TS_CONFIG:-$TS_DATADIR/config}"
TS_STATUS="${TS_STATUS:-$TS_DATADIR/status}"
TS_LOG="${TS_LOG:-$TS_DATADIR/log.txt}"
TS_PIDFILE="${TS_PIDFILE:-$TS_DATADIR/watcher.pid}"
TS_RUNDIR="${TS_RUNDIR:-$TS_DATADIR/run}"
TS_WGDIR="${TS_WGDIR:-$TS_DATADIR/wg}"
TS_PROP_DESC_PREFIX="TTL/HL fix + Cloudflare WARP · "

# KernelSU runs module scripts in BusyBox, whose own "ip" ignores its arguments and reports
# success. Always use Android's.
TS_IP=/system/bin/ip
[ -x "$TS_IP" ] || TS_IP=ip
ip() { command "$TS_IP" "$@"; }

ts_mkdirs() {
  mkdir -p "$TS_DATADIR" "$TS_RUNDIR" "$TS_WGDIR" "$TS_RUNDIR/wireguard" 2>/dev/null || true
  chmod 700 "$TS_DATADIR" "$TS_WGDIR" 2>/dev/null || true
}

# Resolve busybox for the active root manager.
ts_find_busybox() {
  for _bb in \
    /data/adb/ksu/bin/busybox \
    /data/adb/ap/bin/busybox \
    /data/adb/magisk/busybox \
    /data/adb/modules/busybox-ndk/system/bin/busybox \
    /system/xbin/busybox \
    /system/bin/busybox; do
    if [ -x "$_bb" ]; then
      TS_BUSYBOX="$_bb"
      return 0
    fi
  done
  TS_BUSYBOX=""
  return 1
}

ts_bb() {
  if [ -n "${TS_BUSYBOX:-}" ] && [ -x "$TS_BUSYBOX" ]; then
    "$TS_BUSYBOX" "$@"
  else
    "$@"
  fi
}

# Allowlisted config key setter (no eval, no shell execution of config values).
ts_cfg_apply_kv() {
  # A bad number would break every test below it, and 0 seconds would make a busy loop.
  case "$1" in
    *_SEC|MTU|TTL_VALUE|TTL_INCOMING|DPI_PORT|LOG_MAX_BYTES) case "$2" in ''|0*|*[!0-9]*) return 1 ;; esac ;;
    WARP_ENABLED|KILL_SWITCH|DPI_ENABLED|AUTO_MODE|DISABLE_*) case "$2" in 0|1) ;; *) return 1 ;; esac ;;
  esac
  case "$1" in
    TTL_VALUE) TTL_VALUE="$2" ;;
    TTL_INCOMING) TTL_INCOMING="$2" ;;
    WARP_ENABLED) WARP_ENABLED="$2" ;;
    ROUTE_MODE) ROUTE_MODE="$2" ;;
    MTU) MTU="$2" ;;
    WARP_ENDPOINT) WARP_ENDPOINT="$2" ;;
    WARP_ENDPOINT_FALLBACK) WARP_ENDPOINT_FALLBACK="$2" ;;
    WG_BACKEND) WG_BACKEND="$2" ;;
    IPV6_MODE) IPV6_MODE="$2" ;;
    KILL_SWITCH) KILL_SWITCH="$2" ;;
    DPI_ENABLED) DPI_ENABLED="$2" ;;
    AUTO_HOTSPOT) AUTO_HOTSPOT="$2" ;;
    AUTO_MODE) AUTO_MODE="$2" ;;
    AUTO_TEST_URLS) AUTO_TEST_URLS="$2" ;;
    AUTO_CONTROL_URL) AUTO_CONTROL_URL="$2" ;;
    DPI_ARGS) DPI_ARGS="$2" ;;
    DPI_SCOPE) DPI_SCOPE="$2" ;;
    DPI_PORTS) DPI_PORTS="$2" ;;
    DPI_PORT) DPI_PORT="$2" ;;
    MOBILE_IFACES) MOBILE_IFACES="$2" ;;
    TETHER_IFACES) TETHER_IFACES="$2" ;;
    WG_IFACE) WG_IFACE="$2" ;;
    WATCH_INTERVAL_SEC) WATCH_INTERVAL_SEC="$2" ;;
    WATCHDOG_FAIL_SEC) WATCHDOG_FAIL_SEC="$2" ;;
    WATCHDOG_PROBE_SEC) WATCHDOG_PROBE_SEC="$2" ;;
    WATCHDOG_BACKOFF_SEC) WATCHDOG_BACKOFF_SEC="$2" ;;
    WARP_RETRY_SEC) WARP_RETRY_SEC="$2" ;;
    HEALTHY_DELAY_SEC) HEALTHY_DELAY_SEC="$2" ;;
    DISABLE_TETHER_OFFLOAD) DISABLE_TETHER_OFFLOAD="$2" ;;
    DISABLE_DUN) DISABLE_DUN="$2" ;;
    LOG_MAX_BYTES) LOG_MAX_BYTES="$2" ;;
    *) return 1 ;;
  esac
  return 0
}

# Safe line-by-line KEY=VALUE config loader (works in mksh and BusyBox ash).
# Supports quoted values, single-quoted values, CRLF endings, and legacy unquoted
# v1.1.0/v1.1.1 values containing spaces — without sourcing or eval.
ts_load_config() {
  # Defaults
  TTL_VALUE=64
  TTL_INCOMING=65
  WARP_ENABLED=0
  ROUTE_MODE=tether
  MTU=1280
  WARP_ENDPOINT=engage.cloudflareclient.com:2408
  WARP_ENDPOINT_FALLBACK=162.159.192.1:2408
  WG_BACKEND=auto
  IPV6_MODE=block
  KILL_SWITCH=0
  DPI_ENABLED=1
  AUTO_HOTSPOT=0
  AUTO_MODE=0
  AUTO_TEST_URLS="https://www.wikipedia.org/ https://telegram.org/ https://signal.org/ https://discord.com/ https://www.youtube.com/ https://x.com/"
  AUTO_CONTROL_URL=https://www.gstatic.com/generate_204
  DPI_ARGS='--split 1 --disorder 1 --auto=torst'
  DPI_SCOPE=tether
  DPI_PORTS=80,443
  DPI_PORT=1080
  HEALTHY_DELAY_SEC=60
  WATCHDOG_FAIL_SEC=45
  WATCHDOG_PROBE_SEC=5
  WATCHDOG_BACKOFF_SEC=120
  WARP_RETRY_SEC=60
  MOBILE_IFACES="rmnet_data+ rmnet+ ccmni+ wwan+ sipa_eth+"
  TETHER_IFACES="rndis+ ncm+ usb+ wlan+ ap+ swlan+ SoftAp+ bt-pan"
  WG_IFACE=warp0
  WATCH_INTERVAL_SEC=12
  DISABLE_TETHER_OFFLOAD=1
  DISABLE_DUN=1
  LOG_MAX_BYTES=262144

  [ -f "$TS_CONFIG" ] || return 0
  _cr=$(printf '\r')
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%$_cr}"
    # Trim leading spaces/tabs for comment/blank detection
    _trim="$_line"
    while :; do
      case "$_trim" in
        ' '*|'	'*) _trim="${_trim#?}" ;;
        *) break ;;
      esac
    done
    case "$_trim" in
      ''|'#'*) continue ;;
      *=*) ;;
      *) continue ;;
    esac
    _k="${_trim%%=*}"
    _v="${_trim#*=}"
    # Trim trailing spaces/tabs from key
    while :; do
      case "$_k" in
        *' '|*'	') _k="${_k%?}" ;;
        *) break ;;
      esac
    done
    # Unquoted values: drop a trailing comment. All values: drop spaces around them.
    case "$_v" in '"'*|"'"*) ;; *) _v="${_v%%[ 	]#*}" ;; esac
    while :; do
      case "$_v" in
        *' '|*'	') _v="${_v%?}" ;;
        *) break ;;
      esac
    done
    # Strip one matching pair of outer quotes if present
    case "$_v" in
      '"'*'"')
        if [ "${#_v}" -ge 2 ]; then
          _v="${_v#\"}"
          _v="${_v%\"}"
          _v=$(printf '%s' "$_v" | sed 's/\\"/"/g; s/\\\\/\\/g')
        fi
        ;;
      "'"*"'")
        if [ "${#_v}" -ge 2 ]; then
          _v="${_v#\'}"
          _v="${_v%\'}"
        fi
        ;;
    esac
    ts_cfg_apply_kv "$_k" "$_v" || true
  done < "$TS_CONFIG"
}

# Safely persist an allowlisted config key=value to $TS_CONFIG and update in-memory var.
# Values containing whitespace or special characters are double-quoted; simple tokens stay plain.
ts_cfg_set() {
  _k="$1"
  _v="$2"
  ts_cfg_apply_kv "$_k" "$_v" || return 1
  case "$_v" in
    ''|*[!A-Za-z0-9._:,/+=-]*)
      _esc=$(printf '%s' "$_v" | sed 's/\\/\\\\/g; s/"/\\"/g')
      _fmt="\"$_esc\""
      ;;
    *)
      _fmt="$_v"
      ;;
  esac
  ts_mkdirs
  if [ -f "$TS_CONFIG" ]; then
    awk -v k="$_k" -v v="$_fmt" 'BEGIN{d=0} index($0,k"=")==1 { print k"="v; d=1; next } { print } END { if (!d) print k"="v }' \
      "$TS_CONFIG" > "$TS_CONFIG.tmp" && mv -f "$TS_CONFIG.tmp" "$TS_CONFIG"
  else
    printf '%s=%s\n' "$_k" "$_fmt" > "$TS_CONFIG.tmp" && mv -f "$TS_CONFIG.tmp" "$TS_CONFIG"
  fi
}

ts_log_rotate() {
  [ -f "$TS_LOG" ] || return 0
  _sz=$(wc -c < "$TS_LOG" 2>/dev/null || echo 0)
  case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
  _max="${LOG_MAX_BYTES:-262144}"
  if [ "$_sz" -gt "$_max" ]; then
    mv -f "$TS_LOG" "$TS_LOG.1" 2>/dev/null || true
  fi
}

ts_log() {
  ts_mkdirs
  ts_log_rotate
  _ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "?")
  printf '%s %s\n' "$_ts" "$*" >> "$TS_LOG" 2>/dev/null || true
}

ts_write_status() {
  # key=value lines → $TS_STATUS
  ts_mkdirs
  {
    echo "updated=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo unknown)"
    echo "$*"
  } > "$TS_STATUS.tmp" 2>/dev/null && mv -f "$TS_STATUS.tmp" "$TS_STATUS"
}

ts_update_module_desc() {
  _desc="$1"
  _prop="${TS_MODDIR:-}/module.prop"
  [ -f "$_prop" ] || return 0
  grep -qxF "description=$_desc" "$_prop" && return 0
  awk -v d="$_desc" 'BEGIN{done=0} /^description=/ { print "description=" d; done=1; next } { print } END { if (!done) print "description=" d }' \
    "$_prop" > "$_prop.tmp" 2>/dev/null && mv -f "$_prop.tmp" "$_prop"
}

# "Hotspot AutoOn" is part of this module now. Take over its setting and let the root manager remove it at the
# next start. Its own boot guard may have switched it off; only a switch-off by hand counts as "not wanted".
ts_take_over_autoon() {
  _old="${TS_MODULES:-/data/adb/modules}/hotspot_autoon"
  [ -d "$_old" ] && [ ! -f "$_old/remove" ] || return 1
  if ! grep -q '^AUTO_HOTSPOT=' "$TS_CONFIG" 2>/dev/null; then
    _want=1
    grep -q '^ENABLED=0' "${TS_AUTOON_DATA:-/data/adb/hotspot_autoon}/config" 2>/dev/null && _want=0
    [ -f "$_old/disable" ] && ! grep -q '^description=.*Auto-disabled' "$_old/module.prop" && _want=0
    ts_cfg_set AUTO_HOTSPOT "$_want"
  fi
  touch "$_old/remove"
}

ts_disabled() {
  [ -f "${TS_MODDIR:-}/disable" ] && return 0
  [ -f "$TS_DATADIR/disable" ] && return 0
  return 1
}

# Watcher and watchdog end here when the module is switched off: take everything back, then exit.
ts_switched_off() {
  ts_log "module switched off - removing its rules"
  rm -f "$1"
  sh "${TS_MODDIR}/scripts/cleanup.sh" all disabled >/dev/null 2>&1
  sh "${TS_MODDIR}/scripts/status.sh" >/dev/null 2>&1
  exit 0
}

# netd holds the same lock, so always wait for it
ts_ipt() { iptables -w 5 "$@"; }
ts_ip6t() { ip6tables -w 5 "$@"; }

ts_has_target() {
  # $1 = file (ip_tables_targets / ip6_tables_targets) $2 = name
  [ -r "$1" ] && grep -qw "$2" "$1" 2>/dev/null
}

ts_has_nft() {
  command -v nft >/dev/null 2>&1
}

ts_iface_exists() {
  [ -d "/sys/class/net/$1" ]
}

ts_list_matching_ifaces() {
  # Expand iptables-style patterns (foo+) against /sys/class/net as foo*
  _pats="$1"
  for _if in /sys/class/net/*; do
    _n="${_if##*/}"
    [ "$_n" = "*" ] && continue
    for _pat in $_pats; do
      _g=$_pat
      case "$_g" in
        *+) _g="${_g%+}*" ;;
      esac
      # shellcheck disable=SC2254
      case "$_n" in
        $_g) echo "$_n"; break ;;
      esac
    done
  done
}

# Hotspot/USB interfaces that serve clients now. The phone's own Wi-Fi also matches wlan+:
# while not connected it has no address, and as uplink it has a default route in its own table.
ts_tether_ifaces() {
  for _tif in $(ts_list_matching_ifaces "$TETHER_IFACES"); do
    ip -4 addr show dev "$_tif" 2>/dev/null | grep -q 'inet ' || continue
    ip -4 route show table "$_tif" 2>/dev/null | grep -q '^default' || echo "$_tif"
  done
}

# Remember which interfaces the rules were made for; true when that list changed.
# $1 = name  $2 = list
ts_ifaces_changed() { [ "$2" != "$(cat "$TS_RUNDIR/$1.ifaces" 2>/dev/null)" ]; }
ts_ifaces_save() { echo "$2" > "$TS_RUNDIR/$1.ifaces"; }

ts_route_all() { case "$ROUTE_MODE" in all|whole|device) return 0 ;; esac; return 1; }

# The one choice the person makes. "warp" keeps ByeDPI as its stand-in.
ts_mode() {
  if [ "$AUTO_MODE" = 1 ]; then echo auto
  elif [ "$WARP_ENABLED" = 1 ]; then echo warp
  elif [ "$DPI_ENABLED" = 1 ]; then echo byedpi
  else echo off; fi
}

# Last answer of scripts/auto.sh: boot id, uplink, valid until, byedpi|warp. Only good for this boot.
TS_AUTO="$TS_RUNDIR/auto.state"
ts_boot_id() { cat /proc/sys/kernel/random/boot_id; }
ts_auto_warp() { grep -q "^$(ts_boot_id) .* warp\$" "$TS_AUTO" 2>/dev/null; }

# The kill switch lets clients out through WARP only, so Auto has no choice then.
ts_warp_chosen() {
  [ "$WARP_ENABLED" = 1 ] || return 1
  [ "$AUTO_MODE" != 1 ] || [ "$KILL_SWITCH" = 1 ] || ts_auto_warp
}

# Version that is installed and only waits for a restart, or nothing
TS_UPDATE_DIR="${TS_UPDATE_DIR:-/data/adb/modules_update/tether_stealth_warp}"
ts_update_ready() { [ -f "$TS_RUNDIR/updating" ] || sed -n 's/^version=//p' "$TS_UPDATE_DIR/module.prop" 2>/dev/null; }

# In tether mode the tunnel sleeps while no hotspot is on: nobody would use it.
ts_warp_wanted() {
  ts_warp_chosen || return 1
  ts_route_all || [ -n "$(ts_tether_ifaces)" ]
}

# In the default modes nothing of ours touches the phone's own traffic, so a phone
# without any network means "no signal", not "broken by this module".
ts_affects_phone() {
  ts_route_all && return 0
  [ "$DPI_ENABLED" = "1" ] || return 1
  case "$DPI_SCOPE" in all|phone) return 0 ;; esac
  return 1
}

# No hotspot, and nothing of ours in the phone's own path
ts_idle() { ! ts_affects_phone && [ -z "$(ts_tether_ifaces)" ]; }

# Stop a warp.sh or dpi.sh that is still working. $1 = warp|dpi
ts_kill_running() {
  _rp=$(cat "$TS_RUNDIR/$1.pid" 2>/dev/null)
  case "$_rp" in ''|*[!0-9]*|"$$") return 0 ;; esac
  [ -r "/proc/$_rp/cmdline" ] || return 0
  tr '\000' ' ' 2>/dev/null < "/proc/$_rp/cmdline" | grep -q "$1.sh" && kill -9 "$_rp" 2>/dev/null
  return 0
}

# Kill the process of a pid file, but only when it is still ours: numbers are used again after a
# restart. $1 = file  $2 = part of its command line
ts_kill_pidfile() {
  _kp=$(cat "$1" 2>/dev/null); rm -f "$1"
  case "$_kp" in ''|*[!0-9]*|"$$") return 0 ;; esac
  [ -r "/proc/$_kp/cmdline" ] && tr '\000' ' ' 2>/dev/null < "/proc/$_kp/cmdline" | grep -q -- "$2" || return 0
  kill "$_kp" 2>/dev/null; kill -9 "$_kp" 2>/dev/null
  return 0
}

# "stopped" is written by cleanup.sh: from then on nothing may add rules, not even a script that was
# waiting for the lock. The next start of the phone, or the watchdog after its pause, removes it.
ts_stopped() { [ -f "$TS_RUNDIR/stopped" ]; }

# Watcher, watchdog and the user's own taps run the same scripts; one at a time.
# The lock ends with the script. mksh hides fd 9 from children, hence 9>&9.
ts_lock() {
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>"$TS_RUNDIR/$1.lock"
  flock 9 9>&9 2>/dev/null || true
  echo $$ > "$TS_RUNDIR/$1.pid"
  ts_load_config
}

ts_lock_start() {
  ts_lock "$1"
  if ts_stopped; then exit 0; fi
}

# WARP counts as active only while clients are really routed into it.
ts_warp_active() {
  [ -f "$TS_RUNDIR/warp.active" ] && ts_iface_exists "$WG_IFACE"
}

# Tell the companion app. Its folder has no readable name before the first unlock, so nothing is
# sent then. The app answers 1 when it shows alerts itself; app.ok keeps that answer.
TS_APP=com.tordroid.tetherstealth
ts_app_send() {
  if [ ! -d "/data/data/$TS_APP" ]; then rm -f "$TS_RUNDIR/app.ok"; return 0; fi
  [ "$1" != "$(cat "$TS_RUNDIR/app.sent" 2>/dev/null)" ] || return 0
  printf '%s\n' "$1" > "$TS_RUNDIR/app.sent"
  rm -f "$TS_RUNDIR/app.ok"
  _to=""; command -v timeout >/dev/null 2>&1 && _to="timeout 10"
  case "$($_to am broadcast --user 0 -f 32 -n "$TS_APP/.EventReceiver" --es status "$1" 2>/dev/null)" in
    *result=1*) touch "$TS_RUNDIR/app.ok" ;;
  esac
  return 0
}

ts_uptime() { read -r _up _ < /proc/uptime; echo "${_up%%.*}"; }

ts_warp_suspend() { echo "$(($(ts_uptime) + WARP_RETRY_SEC))" > "$TS_RUNDIR/warp.suspended"; }

ts_warp_suspended() {
  _until=$(cat "$TS_RUNDIR/warp.suspended" 2>/dev/null)
  [ -n "$_until" ] && [ "$(ts_uptime)" -lt "$_until" ]
}

# $1 = optional interface to probe through
ts_probe() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -m 4 --connect-timeout 3 ${1:+--interface "if!$1"} -o /dev/null http://1.1.1.1/cdn-cgi/trace 2>/dev/null && return 0
    curl -fsS -m 4 --connect-timeout 3 ${1:+--interface "if!$1"} -o /dev/null http://connectivitycheck.gstatic.com/generate_204 2>/dev/null && return 0
  fi
  ping -c 1 -W 3 ${1:+-I "$1"} 1.1.1.1 >/dev/null 2>&1 && return 0
  ping -c 1 -W 3 ${1:+-I "$1"} 8.8.8.8 >/dev/null 2>&1
}

# Kill switch: clients may leave through WARP only. Valid even while warp0 does not exist.
ts_kill_apply() {
  _on=$KILL_SWITCH
  # After Panic the hotspot must work; after a rollback by the watchdog the switch still holds
  if ts_stopped && [ "$(cat "$TS_RUNDIR/stopped")" != rollback ]; then _on=0; fi
  for _pat in $TETHER_IFACES; do
    for _t in ts_ipt ts_ip6t; do
      if [ "$_on" = "1" ]; then
        $_t -C FORWARD -i "$_pat" ! -o "$WG_IFACE" -j REJECT 2>/dev/null \
          || $_t -I FORWARD 1 -i "$_pat" ! -o "$WG_IFACE" -j REJECT 2>/dev/null || true
      else
        while $_t -D FORWARD -i "$_pat" ! -o "$WG_IFACE" -j REJECT 2>/dev/null; do :; done
      fi
    done
  done
}
