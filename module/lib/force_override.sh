#!/system/bin/sh
# shellcheck shell=sh
# Vol-Down hold FORCE for UNSTABLE-only codes (TS107 manager old, TS108 API, TS112 device).

TS_FORCE_HOLD_S="${TS_FORCE_HOLD_S:-3}"
TS_FORCE_TIMEOUT_S="${TS_FORCE_TIMEOUT_S:-20}"
TS_FORCE_POLL="${TS_FORCE_POLL:-0.25}"
TS_FORCED="${TS_FORCED:-}"
TS_FORCED_DETAIL="${TS_FORCED_DETAIL:-}"

ts_rc_say() {
  if type ts_say >/dev/null 2>&1; then ts_say "$1"
  elif type ui_print >/dev/null 2>&1; then ui_print "$1"
  else echo "$1"; fi
}

# 0 = held, 1 = timeout, 2 = Vol Up
ts_vol_down_hold() {
  _tmp="${TMPDIR:-/dev/tmp}/ts-getevent.$$"
  mkdir -p "${_tmp%/*}" 2>/dev/null
  : > "$_tmp" 2>/dev/null || return 1
  _gcmd="${TS_TEST_GETEVENT_CMD:-getevent -lq}"
  command -v "${_gcmd%% *}" >/dev/null 2>&1 || { rm -f "$_tmp"; return 1; }
  # shellcheck disable=SC2086
  $_gcmd > "$_tmp" 2>/dev/null &
  _gpid=$!
  _need=$(awk -v h="$TS_FORCE_HOLD_S" -v p="$TS_FORCE_POLL" 'BEGIN { printf "%d", (h / p) + 0.5 }')
  _per_s=$(awk -v p="$TS_FORCE_POLL" 'BEGIN { n = int((1 / p) + 0.5); if (n < 1) n = 1; printf "%d", n }')
  _max=$((TS_FORCE_TIMEOUT_S * _per_s))
  _held=0
  _t=0
  _ok=1
  while [ "$_t" -lt "$_max" ]; do
    if [ $((_t % _per_s)) -eq 0 ]; then
      ts_rc_say "  ... $((TS_FORCE_TIMEOUT_S - _t / _per_s)) s"
    fi
    sleep "$TS_FORCE_POLL" 2>/dev/null || sleep 1
    _t=$((_t + 1))
    if grep -qE 'KEY_VOLUMEUP[[:space:]]+DOWN' "$_tmp" 2>/dev/null; then
      _ok=2
      break
    fi
    _last="$(grep -E 'KEY_VOLUMEDOWN[[:space:]]+(DOWN|UP)' "$_tmp" 2>/dev/null | tail -1 | awk '{print $NF}')"
    case "$_last" in
      DOWN) _held=$((_held + 1)) ;;
      *) _held=0 ;;
    esac
    if [ "$_held" -ge "$_need" ]; then
      _ok=0
      break
    fi
  done
  kill "$_gpid" 2>/dev/null
  wait "$_gpid" 2>/dev/null
  rm -f "$_tmp"
  return "$_ok"
}

# Only TS107 / TS108 / TS112 are forceable.
ts_force_override() {
  _fc="$1"
  _fr="$2"
  case "$_fc" in
    TS107|TS108|TS112) ;;
    *) return 1 ;;
  esac
  # An update from the app has nobody at the keys: what was accepted on this phone before stays accepted
  if [ -f "$TS_RUNDIR/updating" ] && grep -q "$_fc" "$TS_DATADIR/forced" 2>/dev/null; then
    TS_FORCED="${TS_FORCED:+$TS_FORCED,}$_fc"
    TS_FORCED_DETAIL="${TS_FORCED_DETAIL:+$TS_FORCED_DETAIL | }$_fc: $_fr"
    ts_rc_say "- $_fc was accepted before on this phone"
    return 0
  fi
  ts_rc_say " "
  ts_rc_say "UNSTABLE: $_fr"
  ts_rc_say "Dev FORCE only — may misbehave. Boot-loop guard stays ON."
  ts_rc_say "HOLD Vol Down ${TS_FORCE_HOLD_S} s = force | Vol Up = cancel"
  ts_vol_down_hold
  _r=$?
  case "$_r" in
    0)
      TS_FORCED="${TS_FORCED:+$TS_FORCED,}$_fc"
      TS_FORCED_DETAIL="${TS_FORCED_DETAIL:+$TS_FORCED_DETAIL | }$_fc: $_fr"
      ts_rc_say "! FORCED ($_fc). Installing in UNSTABLE mode."
      return 0
      ;;
    2) ts_rc_say "- Cancelled (Volume Up). Nothing changed." ;;
    *) ts_rc_say "- Timed out. Cancelled safely, nothing changed." ;;
  esac
  return 1
}
