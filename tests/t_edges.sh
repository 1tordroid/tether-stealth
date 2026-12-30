# Faults found by reading 1.1.4 (29 Dec 2026). wlan1 = a Wi-Fi radio that is not connected yet.
until_(){ n=$1; shift; while [ $n -gt 0 ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; n=$((n-1)); done; return 1; }
CM=". $M/lib/common.sh; ts_load_config"
ip link add rmnet_data0 netns $P type veth peer name rm0 netns $I
ip -n $P link set rmnet_data0 up; ip -n $I link set rm0 up
ip -n $P addr add 2001:db8:1::2/64 dev wlan0 nodad; ip -n $I addr add 2001:db8:1::1/64 dev eth0 nodad
ip -n $P addr add 2001:db8:2::2/64 dev rmnet_data0 nodad; ip -n $I addr add 2001:db8:2::1/64 dev rm0 nodad
p6(){ ip -n $P -6 neigh flush all; ip -n $I -6 neigh flush all; ph ping -6 -c 2 -W 2 -I $1 $2; }
ck "baseline: phone IPv6 on Wi-Fi" p6 wlan0 2001:db8:1::1
ck "baseline: phone IPv6 on mobile data" p6 rmnet_data0 2001:db8:2::1
S ttl.sh apply >/dev/null
ck "TTL rules on: phone IPv6 on Wi-Fi still works" p6 wlan0 2001:db8:1::1
ck "TTL rules on: phone IPv6 on mobile data still works" p6 rmnet_data0 2001:db8:2::1
# an unconnected radio is no hotspot, and a radio that becomes the uplink must lose its rules
ip link add wlan1 netns $P type veth peer name eth1 netns $I; ip -n $P link set wlan1 up; ip -n $I link set eth1 up
ck "unconnected Wi-Fi radio is not treated as hotspot" no sh -c "ip netns exec $P env TS_MODDIR=$M $SH -c '$CM; ts_tether_ifaces' | grep -qx wlan1"
ip -n $P addr add 192.168.9.2/24 dev wlan1; ip -n $I addr add 192.168.9.1/24 dev eth1
S dpi.sh reapply; S warp.sh up; ip -n $P route add default via 192.168.9.1 dev wlan1 onlink table 1003
S warp.sh reapply-policy; ck "WARP: rules of a radio that became the uplink are gone" no sh -c "(ip -n $P rule; ip netns exec $P iptables-save) | grep -q wlan1"
S warp.sh down; S dpi.sh reapply; ck "ByeDPI: the same" no sh -c "ip netns exec $P iptables-save | grep -q wlan1"
# config
c(){ printf '%s\n' "$1" > $T/cfgt; ph env TS_CONFIG=$T/cfgt $SH -c "$CM; echo \"[\$$2]\"" 2>/dev/null; }
ck "config: comment after a value" [ "$(c 'KILL_SWITCH=1   # on' KILL_SWITCH)" = "[1]" ]
ck "config: spaces after a value" [ "$(c 'WARP_ENABLED=0  ' WARP_ENABLED)" = "[0]" ]
ck "config: nonsense number keeps the default" [ "$(c 'WATCHDOG_PROBE_SEC=abc' WATCHDOG_PROBE_SEC)" = "[5]" ]
ck "config: 0 seconds cannot make a busy loop" [ "$(c 'WATCH_INTERVAL_SEC=0' WATCH_INTERVAL_SEC)" = "[12]" ]
ck "config: old unquoted list" [ "$(c 'TETHER_IFACES=rndis+ wlan+' TETHER_IFACES)" = "[rndis+ wlan+]" ]
# switching off must win over a start that is still running
kern down; S warp.sh up & sleep 2; S cleanup.sh all; wait $!; sleep 1
ck "panic during a WARP start leaves nothing behind" no sh -c "(ip netns exec $P iptables-save; ip -n $P rule; ip -n $P link) | grep -E 'ts_fwd|warp0|lookup 205'"
rm -f $TS_DATADIR/run/stopped
kern up
S warp.sh up; cfg WARP_ENABLED 0; S watcher.sh tick; ck "WARP switched off in the config: next tick takes it down" [ "$(S warp.sh status)" = warp=off ]
ck "status does not call a switched-off WARP failed" no sh -c "ip netns exec $P env TS_MODDIR=$M $SH $M/scripts/status.sh | grep -q failed"
cfg WARP_ENABLED 1; S warp.sh up; S status.sh >/dev/null; i1=$(stat -c %i $M/module.prop $TS_DATADIR/status); S status.sh >/dev/null
ck "unchanged status is not written again" [ "$i1" = "$(stat -c %i $M/module.prop $TS_DATADIR/status)" ]
# hotspot off: no tunnel, no probes
ip -n $P addr del 192.168.9.2/24 dev wlan1; ip -n $P addr del 10.20.30.246/24 dev wlan2; S watcher.sh tick
ck "hotspot off: WARP sleeps" no ip -n $P link show warp0
cfg WATCHDOG_PROBE_SEC 1; r0=$(ph cat /sys/class/net/wlan0/statistics/tx_packets); (S watchdog.sh run >/dev/null 2>&1 &) ; sleep 6; r1=$(ph cat /sys/class/net/wlan0/statistics/tx_packets)
echo "     packets sent by an idle module in 6 s: $((r1-r0))"; ck "hotspot off: watchdog sends no probes" [ $((r1-r0)) -le 3 ]
S watchdog.sh stop; ip -n $P addr add 10.20.30.246/24 dev wlan2; ip -n $P route replace 10.20.30.0/24 dev wlan2 table 1002; S watcher.sh tick
ck "hotspot on again: client on WARP" until_ 5 via warp
