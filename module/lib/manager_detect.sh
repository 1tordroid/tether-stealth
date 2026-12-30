#!/system/bin/sh
# shellcheck shell=sh
# shellcheck disable=SC2034
# Root manager detection for KernelSU / KSU-Next / SukiSU / APatch / Magisk.
# Adapted pattern (no package-name identity). Binary scans use tr '\000' '\n'.

TS_RM_ADB="${TS_RM_ADB:-/data/adb}"
TS_RM_MIN_KERNELSU=32680
TS_RM_MIN_KSUNEXT=33355
TS_RM_MIN_SUKISU=35000
TS_RM_MIN_APATCH=11282
TS_RM_MIN_MAGISK=27000

TS_KSU_FORK_MARKERS="
com.resukisu|BakaSU / ReSukiSU
ReSukiSU|BakaSU / ReSukiSU
com.kowx712.supermanager|KOWSU (KOWX712)
me.yuki.fina|FinaSU
FinaSU|FinaSU
com.kazesu.manager|KazeSU
KazeSU|KazeSU
com.sakisu.sakisu|SakiSU
SakiSU|SakiSU
"
TS_APATCH_FORK_MARKERS="
me.yuki.folk|FolkPatch
FolkPatch|FolkPatch
me.yuki.aster|Aster
"

ts_rm_isnum() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; return 0; }
ts_rm_has() { [ -r "$1" ] && tr '\000' '\n' < "$1" 2>/dev/null | grep -qF -- "$2"; }
ts_rm_first_file() {
  for _ff in "$@"; do
    [ -f "$_ff" ] && { printf '%s\n' "$_ff"; return 0; }
  done
  return 1
}
ts_rm_lower() { printf '%s' "$1" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'; }
ts_rm_sig() { TS_RM_SIGNALS="${TS_RM_SIGNALS:+$TS_RM_SIGNALS; }$1"; }
ts_rm_set() { TS_RM_VERDICT="$1"; TS_RM_CODE="${2:-}"; TS_RM_REASON="${3:-}"; }
ts_rm_block() { ts_rm_set block "$1" "$2"; }
ts_rm_say() {
  if type ts_say >/dev/null 2>&1; then ts_say "$1"
  elif type ui_print >/dev/null 2>&1; then ui_print "$1"
  else echo "$1"; fi
}

ts_rm_marker_scan() {
  _mt="$1"
  set --
  _mifs=$IFS
  IFS='
'
  for _ml in $_mt; do
    [ -n "$_ml" ] && set -- "$@" -e "${_ml%%|*}"
  done
  IFS=$_mifs
  [ $# -gt 0 ] || return 1
  _hit=$(tr '\000' '\n' 2>/dev/null | grep -oF "$@" 2>/dev/null | head -n 1)
  [ -n "$_hit" ] || return 1
  printf '%s\n' "$_mt" | awk -F'|' -v h="$_hit" '$1 == h { print $2; exit }'
}
ts_rm_file_markers() {
  [ -r "$1" ] || return 1
  ts_rm_marker_scan "$2" < "$1"
}

ts_rm_check_min() {
  TS_RM_MIN="$1"
  ts_rm_isnum "$TS_RM_VERCODE" || return 0
  ts_rm_isnum "$TS_RM_MIN" || return 0
  if [ "$TS_RM_VERCODE" -lt "$TS_RM_MIN" ]; then
    ts_rm_block TS107 "Manager too old: $TS_RM_LABEL $TS_RM_VERCODE < min $TS_RM_MIN"
  fi
}

ts_rm_busybox_path() {
  case "$TS_RM_FAMILY" in
    ksu) echo /data/adb/ksu/bin/busybox ;;
    apatch) echo /data/adb/ap/bin/busybox ;;
    magisk) echo /data/adb/magisk/busybox ;;
    *) echo "" ;;
  esac
}

ts_rm_detect_ksu() {
  TS_RM_FAMILY=ksu
  TS_RM_VERCODE="${KSU_VER_CODE:-}"
  TS_RM_VER="${KSU_VER:-}"
  _d=$(ts_rm_first_file "$TS_RM_ADB/ksud" "$TS_RM_ADB/ksu/bin/ksud" || true)
  TS_RM_DAEMON="$_d"
  if [ -z "$_d" ] && [ -z "$TS_RM_VERCODE" ]; then
    TS_RM_NAME=fake_env TS_RM_LABEL="KSU env without ksud"
    ts_rm_block TS102 "KSU=true but no ksud / KSU_VER_CODE."
    return 0
  fi
  if [ "${KSU_LATE_LOAD:-}" = "1" ] || [ "${KSU_RUNTIME_MODE:-}" = "late-load" ]; then
    ts_rm_block TS106 "KernelSU late-load (temporary root) is not supported."
  fi
  TS_RM_NAME=ksu_unknown TS_RM_LABEL="KernelSU (unrecognised)"
  if [ -n "$_d" ] && [ -r "$_d" ]; then
    _fl=$(ts_rm_file_markers "$_d" "$TS_KSU_FORK_MARKERS" || true)
    if [ -n "$_fl" ]; then
      TS_RM_NAME=ksu_fork TS_RM_LABEL="$_fl"
      ts_rm_sig "ksud has $_fl strings"
      ts_rm_block TS105 "$_fl daemon detected."
    elif ts_rm_has "$_d" "Powered by KernelSU-Next" && ts_rm_has "$_d" "com.rifsxd.ksunext"; then
      TS_RM_NAME=ksunext TS_RM_LABEL="KernelSU-Next"
      ts_rm_sig "ksud = KernelSU-Next"
    elif ts_rm_has "$_d" "com.sukisu." && ts_rm_has "$_d" "KSU_SUKISU"; then
      TS_RM_NAME=sukisu TS_RM_LABEL="SukiSU Ultra/Nova"
      ts_rm_sig "ksud = SukiSU"
    elif ts_rm_has "$_d" "me.weishu.kernelsu"; then
      TS_RM_NAME=kernelsu TS_RM_LABEL="KernelSU"
      ts_rm_sig "ksud = KernelSU (tiann)"
    else
      # Env fallbacks when strings differ
      if [ "${KSU_NEXT:-}" = "true" ] || [ -n "${KSU_NEXT_VER_CODE:-}" ]; then
        TS_RM_NAME=ksunext TS_RM_LABEL="KernelSU-Next"
        ts_rm_sig "env KSU_NEXT"
      elif [ "${KSU_SUKISU:-}" = "true" ]; then
        TS_RM_NAME=sukisu TS_RM_LABEL="SukiSU Ultra/Nova"
        ts_rm_sig "env KSU_SUKISU"
      else
        ts_rm_sig "ksud has no known official marker"
      fi
    fi
  else
    [ "${KSU_SUKISU:-}" = "true" ] && { TS_RM_NAME=sukisu TS_RM_LABEL="SukiSU Ultra/Nova"; ts_rm_sig "env KSU_SUKISU"; }
    [ "${KSU_NEXT:-}" = "true" ] && { TS_RM_NAME=ksunext TS_RM_LABEL="KernelSU-Next"; ts_rm_sig "env KSU_NEXT"; }
  fi
  case "$TS_RM_NAME" in
    ksunext) ts_rm_check_min "$TS_RM_MIN_KSUNEXT" ;;
    sukisu) ts_rm_check_min "$TS_RM_MIN_SUKISU" ;;
    kernelsu) ts_rm_check_min "$TS_RM_MIN_KERNELSU" ;;
    ksu_fork) : ;;
    *)
      [ "$TS_RM_VERDICT" = "allow" ] && ts_rm_set warn "" "KernelSU build not recognised (untested)."
      ts_rm_check_min "$TS_RM_MIN_KERNELSU"
      ;;
  esac
  return 0
}

ts_rm_detect_apatch() {
  TS_RM_FAMILY=apatch
  TS_RM_VERCODE="${APATCH_VER_CODE:-}"
  TS_RM_VER="${APATCH_VER:-}"
  _d=$(ts_rm_first_file "$TS_RM_ADB/apd" || true)
  TS_RM_DAEMON="$_d"
  if [ -z "$_d" ] && [ -z "$TS_RM_VERCODE" ]; then
    TS_RM_NAME=fake_env TS_RM_LABEL="APatch env without apd"
    ts_rm_block TS102 "APATCH=true but no apd / APATCH_VER_CODE."
    return 0
  fi
  TS_RM_NAME=apatch TS_RM_LABEL="APatch"
  if [ -n "$_d" ] && [ -r "$_d" ]; then
    _fl=$(ts_rm_file_markers "$_d" "$TS_APATCH_FORK_MARKERS" || true)
    if [ -n "$_fl" ]; then
      TS_RM_NAME=apatch_fork TS_RM_LABEL="$_fl"
      ts_rm_block TS105 "$_fl daemon detected."
    else
      ts_rm_sig "apd present"
    fi
  fi
  ts_rm_check_min "$TS_RM_MIN_APATCH"
  return 0
}

ts_rm_detect_magisk() {
  TS_RM_FAMILY=magisk
  TS_RM_VERCODE="${MAGISK_VER_CODE:-}"
  TS_RM_VER="${MAGISK_VER:-}"
  TS_RM_NAME=magisk TS_RM_LABEL="Magisk"
  case "$(ts_rm_lower "$TS_RM_VER")" in
    *kitsune*|*delta*)
      TS_RM_NAME=magisk_fork TS_RM_LABEL="Kitsune / Magisk Delta"
      ts_rm_block TS105 "Kitsune / Magisk Delta is not supported."
      return 0
      ;;
    *alpha*) TS_RM_LABEL="Magisk Alpha"; ts_rm_sig "Magisk Alpha" ;;
  esac
  _b=$(ts_rm_first_file "$TS_RM_ADB/magisk/magisk" "$TS_RM_ADB/magisk/magisk64" || true)
  if [ -n "$_b" ] && ts_rm_has "$_b" "huskydg"; then
    TS_RM_NAME=magisk_fork TS_RM_LABEL="Kitsune / Magisk Delta"
    ts_rm_block TS105 "Kitsune / Magisk Delta binary detected."
    return 0
  fi
  ts_rm_sig "MAGISK_VER=$TS_RM_VER"
  ts_rm_check_min "$TS_RM_MIN_MAGISK"
  return 0
}

ts_rm_detect() {
  TS_RM_FAMILY=none TS_RM_NAME=none TS_RM_LABEL="none" TS_RM_VER="" TS_RM_VERCODE=""
  TS_RM_MIN="" TS_RM_DAEMON="" TS_RM_SIGNALS=""
  ts_rm_set allow "" ""
  if [ "${APATCH:-}" = "true" ]; then
    ts_rm_detect_apatch
  elif [ "${KSU:-}" = "true" ]; then
    ts_rm_detect_ksu
  elif [ -n "${MAGISK_VER_CODE:-}" ] || [ -n "${MAGISK_VER:-}" ]; then
    ts_rm_detect_magisk
  else
    ts_rm_block TS102 "No KernelSU / Magisk / APatch installer environment."
  fi
  TS_BUSYBOX_HINT=$(ts_rm_busybox_path)
  return 0
}

ts_rm_enforce() {
  ts_rm_detect
  ts_rm_say "- Root manager: $TS_RM_LABEL ${TS_RM_VER:+($TS_RM_VER / $TS_RM_VERCODE)}"
  [ -n "$TS_RM_SIGNALS" ] && ts_rm_say "  signals: $TS_RM_SIGNALS"
  case "$TS_RM_VERDICT" in
    allow) return 0 ;;
    warn)
      ts_rm_say "! Untested root manager: $TS_RM_REASON"
      return 0
      ;;
  esac
  case "$TS_RM_CODE" in
    TS105)
      ts_rm_say "! Unsupported fork: $TS_RM_REASON"
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort TS105 "$TS_RM_REASON" "$TS_HINT_TS105"
      fi
      exit 1
      ;;
    TS106)
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort TS106 "$TS_RM_REASON" "$TS_HINT_TS106"
      fi
      exit 1
      ;;
    TS107)
      if type ts_force_override >/dev/null 2>&1 \
         && ts_force_override TS107 "Unverified on $TS_RM_LABEL ${TS_RM_VERCODE:-?} (min ${TS_RM_MIN:-?})"; then
        return 0
      fi
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort TS107 "$TS_RM_REASON" "$TS_HINT_TS107"
      fi
      exit 1
      ;;
    *)
      if type ts_error_abort >/dev/null 2>&1; then
        ts_error_abort "${TS_RM_CODE:-TS102}" "$TS_RM_REASON" "$TS_HINT_TS102"
      fi
      exit 1
      ;;
  esac
}
