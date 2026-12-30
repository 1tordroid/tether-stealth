# Less used settings. "user" = an ordinary app on the phone (root is exempt from ByeDPI by design).
user(){ ip netns exec $P setpriv --reuid 10123 --regid 10123 --clear-groups curl -s -m 5 --connect-timeout 4 http://1.1.1.1/who; }
S ttl.sh apply >/dev/null
cfg ROUTE_MODE all; S warp.sh up; S dpi.sh reapply
ck "ROUTE_MODE=all: phone apps go through WARP" [ "$(user)" = warp ]
ck "ROUTE_MODE=all: client goes through WARP" via warp
S warp.sh down; S dpi.sh reapply; ck "ROUTE_MODE=all, WARP down: phone back online" [ "$(user)" = direct ]
cfg ROUTE_MODE tether; cfg DPI_SCOPE all; S dpi.sh stop; S dpi.sh start
ck "DPI_SCOPE=all: phone apps online" [ "$(user)" = direct ]
ck "DPI_SCOPE=all: phone traffic really uses ByeDPI" sh -c "ip netns exec $P iptables -t nat -vnL ts_dpi_out | awk '/REDIRECT/&&\$1>0{f=1} END{exit !f}'"
ck "DPI_SCOPE=all: client online" via direct
S dpi.sh stop; cfg DPI_SCOPE tether
# IPv6 through WARP
ip -n $P addr add fd00::1/64 dev wlan2 nodad; ip -n $C addr add fd00::5/64 dev eth0 nodad; ip -n $C -6 route add default via fd00::1
ph sysctl -qw net.ipv6.conf.all.forwarding=1; ip -n $I addr add 2001:db8:9::1/128 dev lo; ip -n $I -6 route add 2606:4700::2/128 dev wgs
ip netns exec $I wg set wgs peer $(echo $K | wg pubkey) allowed-ips 172.16.0.2/32,2606:4700::2/128
S warp.sh up; ck "IPV6_MODE=block: client IPv6 is blocked" no cl ping -6 -c 1 -W 2 2001:db8:9::1
S warp.sh down; cfg IPV6_MODE warp; S warp.sh up; ck "IPV6_MODE=warp: client IPv6 goes through WARP" cl ping -6 -c 1 -W 3 2001:db8:9::1
S cleanup.sh all; ck "cleanup leaves nothing (IPv6 too)" no sh -c "(ip netns exec $P iptables-save; ip netns exec $P ip6tables-save; ip -n $P rule; ip -n $P -6 rule) | grep -E 'ts_|warp0|lookup 205'"
