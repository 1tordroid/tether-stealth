#!/bin/sh
# Standalone config parser & ts_cfg_set test (Bug 6 + injection safety).
# Usage: <shell> t_config.sh <module_dir>
M="$1"
[ -n "$M" ] || M="$(cd "$(dirname "$0")/../module" && pwd)"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ck() {
  _d="$1"; shift
  if "$@" >/dev/null 2>&1; then PASS=$((PASS+1)); echo "ok   $_d"
  else FAIL=$((FAIL+1)); echo "FAIL $_d"; fi
}

export TS_MODDIR="$M" TS_DATADIR="$T/d" TS_CONFIG="$T/d/config"
mkdir -p "$TS_DATADIR"

# 1. Fresh config.default loads cleanly with zero stderr and exact space-containing values
cp "$M/config.default" "$TS_CONFIG"
# shellcheck source=/dev/null
. "$M/lib/common.sh"
_err="$T/err1"
ts_load_config 2>"$_err"
ck "config.default loads with zero stderr" test ! -s "$_err"
ck "config.default DPI_ARGS exact" test "$DPI_ARGS" = "--split 1 --disorder 1 --auto=torst"
ck "config.default MOBILE_IFACES exact" test "$MOBILE_IFACES" = "rmnet_data+ rmnet+ ccmni+ wwan+ sipa_eth+"
ck "config.default TETHER_IFACES exact" test "$TETHER_IFACES" = "rndis+ ncm+ usb+ wlan+ ap+ swlan+ SoftAp+ bt-pan"

# 2. User edits with spaces in DPI_ARGS / MOBILE_IFACES / TETHER_IFACES are honored
cat > "$TS_CONFIG" <<'EOF'
DPI_ARGS="--split 2 --oob 1 --tlsrec 1+s"
MOBILE_IFACES="rmnet_data+ ccmni+"
TETHER_IFACES="wlan2 rndis0 ap0"
TTL_VALUE=65
EOF
ts_load_config 2>"$T/err2"
ck "edited config loads with zero stderr" test ! -s "$T/err2"
ck "edited DPI_ARGS honored" test "$DPI_ARGS" = "--split 2 --oob 1 --tlsrec 1+s"
ck "edited MOBILE_IFACES honored" test "$MOBILE_IFACES" = "rmnet_data+ ccmni+"
ck "edited TETHER_IFACES honored" test "$TETHER_IFACES" = "wlan2 rndis0 ap0"
ck "edited TTL_VALUE honored" test "$TTL_VALUE" = "65"

# 3. ts_cfg_set round-trips (simple token stays unquoted; spaced value gets quoted)
ts_cfg_set KILL_SWITCH 1
ck "ts_cfg_set simple token updates in-memory" test "$KILL_SWITCH" = "1"
ck "ts_cfg_set simple token grep-friendly" grep -q '^KILL_SWITCH=1$' "$TS_CONFIG"
ts_cfg_set DPI_ARGS "--split 3 --fake -1 --auto=torst"
ck "ts_cfg_set spaced value updates in-memory" test "$DPI_ARGS" = "--split 3 --fake -1 --auto=torst"
ck "ts_cfg_set spaced value written quoted" grep -q '^DPI_ARGS="--split 3 --fake -1 --auto=torst"$' "$TS_CONFIG"
DPI_ARGS=""
KILL_SWITCH=""
ts_load_config 2>"$T/err3"
ck "ts_cfg_set round-trip reload zero stderr" test ! -s "$T/err3"
ck "ts_cfg_set round-trip DPI_ARGS preserved" test "$DPI_ARGS" = "--split 3 --fake -1 --auto=torst"
ck "ts_cfg_set round-trip KILL_SWITCH preserved" test "$KILL_SWITCH" = "1"

# 4. Legacy unquoted v1.1.0 config + CRLF endings load cleanly without executing tokens
printf 'TTL_VALUE=64\r\nDPI_ARGS=--split 1 --disorder 1 --auto=torst\r\nMOBILE_IFACES=rmnet_data+ rmnet+\r\nTETHER_IFACES=wlan+ rndis+\r\n' > "$TS_CONFIG"
ts_load_config 2>"$T/err4"
ck "legacy unquoted CRLF config loads with zero stderr" test ! -s "$T/err4"
ck "legacy unquoted DPI_ARGS preserved" test "$DPI_ARGS" = "--split 1 --disorder 1 --auto=torst"
ck "legacy unquoted MOBILE_IFACES preserved" test "$MOBILE_IFACES" = "rmnet_data+ rmnet+"
ck "legacy unquoted TETHER_IFACES preserved" test "$TETHER_IFACES" = "wlan+ rndis+"

# 5. Shell injection payloads in config MUST NOT execute commands
_pwn="$T/pwned"
printf 'DPI_ARGS=$(touch %s)\nTTL_VALUE=64; touch %s\nUNKNOWN_EVIL_KEY=1\n' "$_pwn" "$_pwn" > "$TS_CONFIG"
ts_load_config 2>"$T/err5"
ck "injection payload did not execute" test ! -e "$_pwn"
ck "unknown key ignored on load" test -z "${UNKNOWN_EVIL_KEY:-}"
ck "unknown key rejected by ts_cfg_set" sh -c ". '$M/lib/common.sh'; ! ts_cfg_set UNKNOWN_EVIL_KEY 1"

echo "RESULT t_config.sh pass=$PASS fail=$FAIL"
[ "$FAIL" = 0 ]
