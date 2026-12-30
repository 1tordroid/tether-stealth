#!/system/bin/sh
# shellcheck shell=sh
# One plain sentence per thing that may fight with this module. No output = nothing found.
TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
TS_MODULES="${TS_MODULES:-/data/adb/modules}"

for _p in "$TS_MODULES"/*/module.prop; do
  _d=${_p%/module.prop}
  [ "${_d##*/}" = tether_stealth_warp ] && continue
  [ -f "$_p" ] && [ ! -f "$_d/disable" ] && [ ! -f "$_d/remove" ] || continue
  if grep -E '^(id|name)=' "$_p" | grep -qiE 'ttl|tether|vpn ?hotspot|warp'; then
    echo "Module \"$(sed -n 's/^name=//p' "$_p" | head -1)\" may also change hotspot rules."
  fi
done
if ts_ipt -t mangle -S 2>/dev/null | grep -- '-j TTL' | grep -qv -- '-A ts_'; then
  echo "Another program also sets TTL rules."
fi
_pk=$(pm list packages -e --user 0 2>/dev/null)
while read -r _id _name; do
  case "
$_pk
" in *"
package:$_id
"*) echo "$_name is installed. It can replace the hotspot rules of this module." ;; esac
done <<'L'
be.mygod.vpnhotspot VPN Hotspot
dev.ukanth.ufirewall AFWall+
com.adguard.android AdGuard
L
# A VPN app is fine in the default mode, but not when the whole phone goes through WARP
ts_load_config
if ts_route_all && [ -n "$(ts_list_matching_ifaces 'tun+')" ]; then
  echo "A VPN app is connected while ROUTE_MODE is \"all\". Use \"tether\" to run both."
fi
exit 0
