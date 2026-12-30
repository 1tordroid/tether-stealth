#!/system/bin/sh
# shellcheck shell=sh
# Install-time compatibility report. Verdict: SUPPORTED / UNSTABLE / UNSUPPORTED.

TS_COMPAT_VERDICT=SUPPORTED
TS_COMPAT_REASONS=""
TS_API_MIN=31
TS_API_MAX=37

ts_ic_say() {
  if type ts_say >/dev/null 2>&1; then ts_say "$1"
  elif type ui_print >/dev/null 2>&1; then ui_print "$1"
  else echo "$1"; fi
}

ts_ic_note() { TS_COMPAT_REASONS="${TS_COMPAT_REASONS:+$TS_COMPAT_REASONS; }$1"; }

ts_require_bootmode() {
  [ "${BOOTMODE:-}" = "true" ] && return 0
  ts_ic_say "! This is a KernelSU/Magisk/APatch module — do not flash from recovery."
  if type ts_error_abort >/dev/null 2>&1; then
    ts_error_abort TS101 "Cannot flash from recovery." "$TS_HINT_TS101"
  fi
  exit 1
}

ts_compat_probe() {
  TS_ARCH=$(getprop ro.product.cpu.abi 2>/dev/null)
  [ -z "$TS_ARCH" ] && TS_ARCH=$(uname -m 2>/dev/null)
  TS_SDK=$(getprop ro.build.version.sdk 2>/dev/null)
  TS_MODEL=$(getprop ro.product.model 2>/dev/null)
  TS_DEVICE=$(getprop ro.product.device 2>/dev/null)
  TS_NAME=$(getprop ro.product.name 2>/dev/null)
  TS_FINGER=$(getprop ro.build.fingerprint 2>/dev/null)
  TS_KVER=$(uname -r 2>/dev/null)
  TS_SELINUX=$(getenforce 2>/dev/null || echo unknown)
  TS_ROM=unknown
  case "$TS_FINGER" in
    *[Dd]erp*[Ff]est*|*[Dd]erpFest*) TS_ROM=DerpFest ;;
    *lineage*|*Lineage*) TS_ROM=LineageOS ;;
    *OxygenOS*|*oxygen*) TS_ROM=OxygenOS ;;
    *ColorOS*|*color*) TS_ROM=ColorOS ;;
    *)
      _disp=$(getprop ro.modversion 2>/dev/null)
      _disp=${_disp:-$(getprop ro.derpfest.version 2>/dev/null)}
      case "$_disp" in *[Dd]erp*) TS_ROM=DerpFest ;; esac
      ;;
  esac

  TS_HAS_TTL=0
  TS_HAS_HL=0
  TS_HAS_NFT=0
  TS_HAS_TUN=0
  TS_HAS_KWG=0
  if [ -r /proc/net/ip_tables_targets ] && grep -qw TTL /proc/net/ip_tables_targets; then TS_HAS_TTL=1; fi
  if [ -r /proc/net/ip6_tables_targets ] && grep -qw HL /proc/net/ip6_tables_targets; then TS_HAS_HL=1; fi
  # Also try help probes (some GKI builds list targets only after module load)
  if [ "$TS_HAS_TTL" = "0" ] && iptables -t mangle -j TTL -h >/dev/null 2>&1; then TS_HAS_TTL=1; fi
  if [ "$TS_HAS_HL" = "0" ] && ip6tables -t mangle -j HL -h >/dev/null 2>&1; then TS_HAS_HL=1; fi
  command -v nft >/dev/null 2>&1 && TS_HAS_NFT=1
  [ -e /dev/net/tun ] || [ -c /dev/tun ] && TS_HAS_TUN=1
  if [ -d /sys/module/wireguard ] || [ -f /sys/module/wireguard/version ]; then
    TS_HAS_KWG=1
  elif ip link add type wireguard help >/dev/null 2>&1; then
    TS_HAS_KWG=1
  fi

  TS_COMPAT_VERDICT=SUPPORTED
  TS_COMPAT_REASONS=""

  case "$TS_ARCH" in
    arm64-v8a|aarch64|arm64) ;;
    *)
      TS_COMPAT_VERDICT=UNSUPPORTED
      ts_ic_note "ABI $TS_ARCH not arm64"
      ;;
  esac

  _ttl_ok=0
  [ "$TS_HAS_TTL" = "1" ] && [ "$TS_HAS_HL" = "1" ] && _ttl_ok=1
  [ "$TS_HAS_NFT" = "1" ] && _ttl_ok=1
  if [ "$_ttl_ok" = "0" ]; then
    TS_COMPAT_VERDICT=UNSUPPORTED
    ts_ic_note "no_ttl_backend (no iptables TTL/HL and no nft)"
  elif [ "$TS_HAS_TTL" = "0" ] || [ "$TS_HAS_HL" = "0" ]; then
    [ "$TS_COMPAT_VERDICT" = "SUPPORTED" ] && TS_COMPAT_VERDICT=UNSTABLE
    ts_ic_note "partial TTL/HL (TTL=$TS_HAS_TTL HL=$TS_HAS_HL nft=$TS_HAS_NFT)"
  fi

  case "$TS_SDK" in
    ''|*[!0-9]*)
      [ "$TS_COMPAT_VERDICT" = "SUPPORTED" ] && TS_COMPAT_VERDICT=UNSTABLE
      ts_ic_note "unknown API"
      ;;
    *)
      if [ "$TS_SDK" -lt "$TS_API_MIN" ] || [ "$TS_SDK" -gt "$TS_API_MAX" ]; then
        [ "$TS_COMPAT_VERDICT" = "SUPPORTED" ] && TS_COMPAT_VERDICT=UNSTABLE
        ts_ic_note "API $TS_SDK outside $TS_API_MIN–$TS_API_MAX"
      fi
      ;;
  esac

  # Reference: OnePlus 12 CPH2573 / device OP595DL1 / codename waffle.
  # DerpFest often reports OP595DL1 — that is expected, not a fail.
  # Any other device (e.g. OnePlus 15) = UNSTABLE (forceable), NEVER blocked,
  # as long as hard requirements (arm64 + TTL/nft) passed above.
  # Device checks are FLASH-TIME ONLY — never re-checked at boot.
  _dev_ok=0
  case "$TS_DEVICE" in waffle|OP595DL1|CPH2573) _dev_ok=1 ;; esac
  case "$TS_NAME" in waffle*|OP595DL1*|CPH2573*) _dev_ok=1 ;; esac
  case "$TS_MODEL" in *CPH2573*|*"OnePlus 12"*|*"OnePlus12"*) _dev_ok=1 ;; esac
  if [ "$_dev_ok" = "0" ]; then
    [ "$TS_COMPAT_VERDICT" = "SUPPORTED" ] && TS_COMPAT_VERDICT=UNSTABLE
    ts_ic_note "device $TS_MODEL / $TS_DEVICE / name=${TS_NAME:-?} ROM=${TS_ROM:-?} (ref: OnePlus 12 waffle/OP595DL1)"
  fi

  if [ "$TS_HAS_TUN" = "0" ]; then
    [ "$TS_COMPAT_VERDICT" = "SUPPORTED" ] && TS_COMPAT_VERDICT=UNSTABLE
    ts_ic_note "no /dev/net/tun (WARP userspace may fail)"
  fi
}

ts_compat_report() {
  ts_ic_say " "
  ts_ic_say "===== Compatibility report ====="
  ts_ic_say " ABI/arch     : ${TS_ARCH:-?} "
  ts_ic_say " Android API  : ${TS_SDK:-?} "
  ts_ic_say " Model        : ${TS_MODEL:-?} "
  ts_ic_say " Device/name  : ${TS_DEVICE:-?} / ${TS_NAME:-?} "
  ts_ic_say " ROM          : ${TS_ROM:-?} "
  ts_ic_say " Fingerprint  : ${TS_FINGER:-?} "
  ts_ic_say " Kernel       : ${TS_KVER:-?} "
  ts_ic_say " SELinux      : ${TS_SELINUX:-?} "
  ts_ic_say " iptables TTL : $TS_HAS_TTL   ip6tables HL : $TS_HAS_HL "
  ts_ic_say " nftables     : $TS_HAS_NFT "
  ts_ic_say " /dev/net/tun : $TS_HAS_TUN "
  ts_ic_say " Kernel WG    : $TS_HAS_KWG (else bundled wireguard-go) "
  ts_ic_say " Verdict      : $TS_COMPAT_VERDICT "
  [ -n "$TS_COMPAT_REASONS" ] && ts_ic_say " Notes        : $TS_COMPAT_REASONS "
  ts_ic_say "================================"
}

ts_compat_enforce() {
  ts_compat_probe
  ts_compat_report
  case "$TS_COMPAT_VERDICT" in
    SUPPORTED) return 0 ;;
    UNSUPPORTED)
      case "$TS_COMPAT_REASONS" in
        *ABI*)
          if type ts_error_abort >/dev/null 2>&1; then
            ts_error_abort TS110 "$TS_COMPAT_REASONS" "$TS_HINT_TS110"
          fi
          ;;
        *no_ttl_backend*)
          if type ts_error_abort >/dev/null 2>&1; then
            ts_error_abort TS111 "$TS_COMPAT_REASONS" "$TS_HINT_TS111"
          fi
          ;;
      esac
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort TS111 "$TS_COMPAT_REASONS" "$TS_HINT_TS111"
      fi
      exit 1
      ;;
    UNSTABLE)
      # Forceable paths: API window and/or device mismatch and/or partial TTL
      _why="$TS_COMPAT_REASONS"
      _code=TS108
      case "$_why" in
        *device*) _code=TS112 ;;
        *API*) _code=TS108 ;;
        *) _code=TS108 ;;
      esac
      if type ts_force_override >/dev/null 2>&1 \
         && ts_force_override "$_code" "$_why"; then
        return 0
      fi
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort "$_code" "$_why" "HOLD Vol Down 3s to force, or use a supported device/ROM."
      fi
      exit 1
      ;;
  esac
}
