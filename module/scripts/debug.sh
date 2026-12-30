#!/system/bin/sh
# shellcheck shell=sh
# Debug bundle + rolling logcat + failure notify/share.

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_mkdirs

TS_ROLL_DIR="${TS_DATADIR}/logs"
TS_BUNDLE_DIR="${TS_DATADIR}/bundles"  # private; a copy leaves only when somebody shares it
TS_SHARE_DIR="/sdcard/Download/TetherStealth"
TS_LAST_BUNDLE="${TS_DATADIR}/last_debug_bundle"

ts_debug_redact_file() {
  # stdin -> stdout, strip keys, tokens, and passwords (Checklist #133)
  # The serial number also hides in other values, such as the chip id: take out the number itself
  _sn=$(getprop ro.serialno 2>/dev/null); case "$_sn" in ''|*[!A-Za-z0-9]*|?|??|???) _sn='serial-unknown' ;; esac
  sed -e "s/$_sn/<redacted>/g" -e 's/\(serialno=\)[^ ]*/\1<redacted>/g' \
      -e 's/\(PrivateKey[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(PresharedKey[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(private_key[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(access_token[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(license_key[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(Authorization:[[:space:]]*Bearer[[:space:]]*\)[^[:space:]"]*/\1<redacted>/g' \
      -e 's/\(Bearer[[:space:]]\)[A-Za-z0-9._~+/-]\{16,\}/\1<redacted>/g' \
      -e 's/\(preSharedKey[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(passphrase[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(password[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g' \
      -e 's/\(psk[[:space:]]*=[[:space:]]*\).*/\1<redacted>/g'
}

# Only the parts of Android that run the hotspot, never the lines of other apps.
# Long numbers can be phone or SIM numbers, and hardware addresses name a device.
ts_debug_logcat() {
  logcat -d -v threadtime -t "$1" -s Tethering TetheringService TetheringManager IpServer BpfCoordinator OffloadController netd iptables WireGuard TetherStealth 2>/dev/null | ts_debug_anonymous
}
ts_debug_anonymous() {
  ts_debug_redact_file | sed -E -e 's/[0-9]{10,}/<number>/g' -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/<address>/g' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+/<mail>/g' -e 's/((SSID|ssid)["=: ]+)[^,]*/\1<name>/g'
}

ts_debug_roll_start() {
  mkdir -p "$TS_ROLL_DIR"
  # Size-capped rolling logcat (best-effort, background)
  if [ -f "$TS_ROLL_DIR/logcat.pid" ]; then
    _p=$(cat "$TS_ROLL_DIR/logcat.pid" 2>/dev/null)
    grep -q debug.sh "/proc/$_p/cmdline" 2>/dev/null && return 0
  fi
  (
    while true; do
      # Without a hotspot nothing new can go wrong: spare the storage
      ts_load_config
      if [ -f "$TS_ROLL_DIR/logcat.snap" ] && ts_idle; then sleep 15; continue; fi
      ts_debug_logcat 500 > "$TS_ROLL_DIR/logcat.snap.tmp" || true
      mv -f "$TS_ROLL_DIR/logcat.snap.tmp" "$TS_ROLL_DIR/logcat.snap" 2>/dev/null || true
      # Cap total dir ~1.5MB
      _sz=$(du -sk "$TS_ROLL_DIR" 2>/dev/null | awk '{print $1}')
      case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
      if [ "$_sz" -gt 1536 ]; then
        rm -f "$TS_ROLL_DIR/logcat.old" 2>/dev/null
        mv -f "$TS_ROLL_DIR/logcat.snap" "$TS_ROLL_DIR/logcat.old" 2>/dev/null || true
      fi
      sleep 15
    done
  ) &
  echo $! > "$TS_ROLL_DIR/logcat.pid"
}

ts_debug_notify() {
  _title="$1"
  _text="$2"
  # Plain notification for phones without the companion app, which shows its own with a Share button
  [ -f "$TS_RUNDIR/app.ok" ] && return 0
  if command -v cmd >/dev/null 2>&1; then
    cmd notification post -S bigtext -t "$_title" tag_tether_stealth "$_text" >/dev/null 2>&1 || true
  fi
}

ts_debug_collect() {
  _reason="${1:-manual}"
  _ts=$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo unknown)
  _name="TetherStealth-debug-${_ts}"
  _work="${TS_DATADIR}/debug_work"
  rm -rf "$_work"
  mkdir -p "$_work" "$TS_BUNDLE_DIR"
  chmod 700 "$TS_BUNDLE_DIR"

  {
    echo "reason=$_reason"
    echo "time=$(date '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null)"
    echo "version=$(grep -m1 '^version=' "$TS_MODDIR/module.prop" 2>/dev/null)"
    echo "model=$(getprop ro.product.model)"
    echo "device=$(getprop ro.product.device)"
    echo "name=$(getprop ro.product.name)"
    echo "sdk=$(getprop ro.build.version.sdk)"
    echo "fingerprint=$(getprop ro.build.fingerprint)"
    echo "kernel=$(uname -a)"
    echo "selinux=$(getenforce 2>/dev/null)"
    echo "ksu=${KSU:-} ver=${KSU_VER:-} code=${KSU_VER_CODE:-}"
    echo "apatch=${APATCH:-}"
    echo "magisk=${MAGISK_VER:-} ${MAGISK_VER_CODE:-}"
  } > "$_work/meta.txt"

  if [ -f "$TS_LOG" ]; then ts_debug_anonymous < "$TS_LOG" > "$_work/module-log.txt" 2>/dev/null || true; fi
  ts_debug_anonymous < "$TS_STATUS" > "$_work/status.txt" 2>/dev/null || true
  if [ -f "$TS_CONFIG" ]; then ts_debug_anonymous < "$TS_CONFIG" > "$_work/config.redacted.txt"; fi
  if [ -f "$TS_ROLL_DIR/logcat.snap" ]; then ts_debug_anonymous < "$TS_ROLL_DIR/logcat.snap" > "$_work/logcat-rolling.txt" 2>/dev/null || true; fi
  if [ -f "$TS_ROLL_DIR/logcat.old" ]; then ts_debug_anonymous < "$TS_ROLL_DIR/logcat.old" > "$_work/logcat-rolling-old.txt" 2>/dev/null || true; fi
  cp -f "$TS_MODDIR/bootloop-guard.log" "$_work/bootloop-guard.log" 2>/dev/null || true

  ts_debug_logcat 1500 > "$_work/logcat.txt" || true
  dmesg 2>/dev/null | grep -iE 'wireguard|warp0|tether|rndis|ncm|iptables|nf_|xt_' | tail -n 400 | ts_debug_anonymous > "$_work/dmesg-tail.txt" || true

  ip rule show 2>/dev/null | ts_debug_anonymous > "$_work/ip-rule.txt" || true
  ip route show table all 2>/dev/null | ts_debug_anonymous > "$_work/ip-route.txt" || true
  ip -6 rule show 2>/dev/null | ts_debug_anonymous > "$_work/ip6-rule.txt" || true
  iptables-save 2>/dev/null | ts_debug_anonymous > "$_work/iptables-save.txt" || true
  ip6tables-save 2>/dev/null | ts_debug_anonymous > "$_work/ip6tables-save.txt" || true
  nft list ruleset 2>/dev/null | ts_debug_anonymous > "$_work/nft.txt" || true
  "${TS_MODDIR}/bin/wg" show all > "$_work/wg-show.txt" 2>/dev/null || true
  # Ensure no private keys slipped in
  if [ -f "$_work/wg-show.txt" ]; then
    ts_debug_anonymous < "$_work/wg-show.txt" > "$_work/wg-show.redacted.txt"
    mv -f "$_work/wg-show.redacted.txt" "$_work/wg-show.txt"
  fi
  ls -la /sys/class/net > "$_work/ifaces.txt" 2>/dev/null || true
  getprop 2>/dev/null | grep -E '^\[ro\.(product|build|board|soc|kernel)\.' | ts_debug_anonymous > "$_work/getprop.txt" 2>/dev/null || true

  _out="${TS_BUNDLE_DIR}/${_name}.tar.gz"
  if ! tar -czf "$_out" -C "$_work" . 2>/dev/null; then
    _out="${TS_DATADIR}/${_name}.tar.gz"
    tar -czf "$_out" -C "$_work" . 2>/dev/null || true
  fi
  echo "$_out" > "$TS_LAST_BUNDLE"
  # Keep the last 5
  ls -1t "$TS_BUNDLE_DIR"/TetherStealth-debug-*.tar.gz 2>/dev/null | tail -n +6 | while read -r _old; do
    rm -f "$_old"
  done
  rm -rf "$_work"
  ts_log "debug: bundle $_out reason=$_reason"
  echo "$_out"
}

# Look up a MediaStore content:// URI for a saved bundle.
# Android 7+ throws FileUriExposedException if an activity is started with a
# raw file:// URI in EXTRA_STREAM, so sharing must use content:// or not share
# the file bytes through an intent at all.
ts_debug_media_id() {
  _want="$1"
  _base=${_want##*/}
  command -v content >/dev/null 2>&1 || return 1
  # Ask MediaScanner to index the new file (broadcast, not an activity start).
  if command -v am >/dev/null 2>&1; then
    am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$_want" >/dev/null 2>&1 || true
  fi
  _id=""
  for _uri in content://media/external/file content://media/external/downloads; do
    _rows=$(content query --uri "$_uri" --projection _id:_display_name --where "_display_name='$_base'" 2>/dev/null) || _rows=""
    _id=$(printf '%s\n' "$_rows" | sed -n 's/.*_id=\([0-9][0-9]*\).*/\1/p' | head -1)
    case "$_id" in
      ''|*[!0-9]*) _id="" ;;
      *)
        # downloads collection ids are not valid under content://media/external/file
        if [ "$_uri" = "content://media/external/downloads" ]; then
          echo "content://media/external/downloads/$_id"
        else
          echo "content://media/external/file/$_id"
        fi
        return 0
        ;;
    esac
  done
  # Fallback: match stored path when _display_name is unavailable.
  _rows=$(content query --uri content://media/external/file --projection _id:_data 2>/dev/null) || _rows=""
  _id=$(printf '%s\n' "$_rows" | awk -v b="$_base" 'index($0,b){ if (match($0, /_id=[0-9]+/)) { print substr($0, RSTART+4, RLENGTH-4); exit } }')
  case "$_id" in
    ''|*[!0-9]*) return 1 ;;
    *) echo "content://media/external/file/$_id"; return 0 ;;
  esac
}

ts_debug_open_folder() {
  command -v am >/dev/null 2>&1 || return 1
  # DocumentsUI folder for Download/TetherStealth. content:// so no FileUriExposedException.
  am start -a android.intent.action.VIEW \
    -d "content://com.android.externalstorage.documents/document/primary%3ADownload%2FTetherStealth" \
    -t "vnd.android.document/directory" >/dev/null 2>&1 && return 0
  am start -a android.intent.action.VIEW_DOWNLOADS >/dev/null 2>&1 && return 0
  return 1
}

ts_debug_share() {
  _path=$(ts_debug_collect "${1:-share}")
  if mkdir -p "$TS_SHARE_DIR" 2>/dev/null && cp -f "$_path" "$TS_SHARE_DIR/" 2>/dev/null; then _path="$TS_SHARE_DIR/${_path##*/}"; fi
  _base=${_path##*/}
  echo "Debug bundle: $_path"
  echo "Share this file from Files > Download > TetherStealth: $_base"
  _shared=0
  if command -v am >/dev/null 2>&1; then
    _curi=""
    case "$_path" in
      /sdcard/*|/storage/*) _curi=$(ts_debug_media_id "$_path" 2>/dev/null) || _curi="" ;;
    esac
    case "$_curi" in
      content://*)
        if am start -a android.intent.action.SEND -t application/gzip \
          --es android.intent.extra.SUBJECT "Tether Stealth debug" \
          --es android.intent.extra.TEXT "Tether Stealth debug bundle: $_base" \
          --eu android.intent.extra.STREAM "$_curi" \
          --grant-read-uri-permission >/dev/null 2>&1; then
          _shared=1
          ts_log "debug: share sheet via $_curi"
          echo "Opened share sheet for $_base"
        fi
        ;;
    esac
    if [ "$_shared" = "0" ]; then
      if ts_debug_open_folder; then
        ts_log "debug: opened Downloads/TetherStealth folder; bundle $_path"
        echo "Opened Download/TetherStealth. Select $_base to share it."
      else
        ts_log "debug: share UI unavailable; bundle $_path"
        echo "Share UI unavailable. Bundle path: $_path"
      fi
    fi
  fi
  echo "$_path"
}

ts_debug_on_failure() {
  _reason="$1"
  _path=$(ts_debug_collect "$_reason")
  sh "$TS_MODDIR/scripts/status.sh" >/dev/null 2>&1 || true
  ts_debug_notify "Tether Stealth disabled" "Reason: $_reason. To share the logs, run: su -c tsctl logs"
  # Update description hint
  if type ts_update_module_desc >/dev/null 2>&1; then
    ts_update_module_desc "❌ Disabled ($_reason) – tap Action to switch it on again · Tordroid"
  fi
  echo "$_path"
}

case "${1:-collect}" in
  collect) ts_debug_collect "${2:-manual}" ;;
  bundle)  # the file itself on stdout, for the companion app: last = the one of the latest problem
    _b=$(cat "$TS_LAST_BUNDLE" 2>/dev/null)
    [ "${2:-new}" = last ] && [ -f "$_b" ] || _b=$(ts_debug_collect app-share)
    cat "$_b" ;;
  share) ts_debug_share "${2:-share}" ;;
  roll-start) ts_debug_roll_start ;;
  fail) ts_debug_on_failure "${2:-failure}" ;;
  *) echo "usage: debug.sh collect|share|roll-start|fail [reason]" >&2; exit 1 ;;
esac
