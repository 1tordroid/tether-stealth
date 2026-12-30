#!/bin/bash
# Real-kernel test: client -> "phone" (module scripts) -> internet, in network namespaces.
# usage: net.sh <module dir> <shell> ; run as root in WSL. No phone, no real internet.
SRC=$1; SH=$2; CASE=$3; ID=$$; C=c$ID; P=p$ID; I=i$ID; T=$(mktemp -d); PASS=0; FAIL=0
export XTABLES_LOCKFILE=$T/xt.lock PATH=$T/bin:/usr/sbin:/usr/bin:/sbin:/bin
cleanup(){ for n in $C $P $I; do ip netns pids $n 2>/dev/null | xargs -r kill -9 2>/dev/null; ip netns del $n 2>/dev/null; done; rm -rf "$T"; }
trap cleanup EXIT
ck(){ d=$1; shift; if "$@" >/dev/null 2>&1; then PASS=$((PASS+1)); echo "ok   $d"; else FAIL=$((FAIL+1)); echo "FAIL $d"; fi; }
no(){ ! "$@"; }
ph(){ if [ -f $T/bbin_ip ]; then ip netns exec $P env PATH=$T/ks:$PATH "$@"; else ip netns exec $P env "$@"; fi; }
cl(){ ip netns exec $C "$@"; }
web(){ cl curl -s -m 4 --connect-timeout 3 http://1.1.1.1/who; }
via(){ [ "$(web)" = "$1" ]; }
S(){ s=$1; shift; ph $SH "$M/scripts/$s" "$@"; }
mkdir -p $T/bin; cp -r "$SRC" $T/m; M=$T/m; export TS_MODDIR=$M TS_DATADIR=$T/d
mkdir -p $TS_DATADIR/wg; cp $M/config.default $TS_DATADIR/config
for t in iptables ip6tables; do ln -s $(command -v $t-legacy) $T/bin/$t; done
cat > $T/bin/settings <<X
#!/bin/sh
echo "\$*" >> $T/settings.log; [ "\$1" = get ] && echo null; exit 0
X
cp $T/bin/settings $T/bin/device_config; printf '#!/bin/sh\nexit 0\n' > $T/bin/logcat; cp $T/bin/logcat $T/bin/getprop; chmod +x $T/bin/*
if [ "$SH" = /tmp/bbsh ]; then printf '#!/bin/sh\necho "ip: ignoring all arguments"; exit 0\n' > $T/bbin_ip; fi
cp $(command -v wg) $M/bin/wg; cp /opt/byedpi/ciadpi $M/bin/ciadpi; chmod +x $M/bin/*
if [ -f $T/bbin_ip ]; then mkdir $T/ks; mv $T/bbin_ip $T/ks/ip; chmod +x $T/ks/ip; ln -s ks/ip $T/bbin_ip; fi  # KernelSU BusyBox: "ip" is a dummy
# topology: client -wlan2- phone -wlan0- internet
for n in $C $P $I; do ip netns add $n; ip -n $n link set lo up; done
ip link add wlan2 netns $P type veth peer name eth0 netns $C; ip link add wlan0 netns $P type veth peer name eth0 netns $I
ip -n $P addr add 10.20.30.246/24 dev wlan2; ip -n $C addr add 10.20.30.5/24 dev eth0
ip -n $P addr add 192.168.50.117/24 dev wlan0; ip -n $I addr add 192.168.50.1/24 dev eth0
ip -n $I addr add 1.1.1.1/32 dev lo; ip -n $I addr add 162.159.192.1/32 dev lo; ip -n $I addr add 203.0.113.9/32 dev lo
for x in "$P wlan2" "$C eth0" "$P wlan0" "$I eth0"; do set -- $x; ip -n $1 link set $2 up; done
ip -n $C route add default via 10.20.30.246
# Android style: no default in main, per-interface tables, same rule priorities as the OP12
mkdir -p /etc/iproute2/rt_tables.d; printf '1001 wlan0\n1002 wlan2\n1003 wlan1\n' > /etc/iproute2/rt_tables.d/tstest.conf
ip -n $P route add default via 192.168.50.1 dev wlan0 table 1001; ip -n $P route add 10.20.30.0/24 dev wlan2 table 1002
ip -n $P rule add lookup 1002 priority 20000; ip -n $P rule add iif wlan2 lookup 1001 priority 21000; ip -n $P rule add iif lo lookup 1001 priority 29998
ip -n $P rule add unreachable priority 32000; ip -n $P rule del priority 32767; 
ph sysctl -qw net.ipv4.ip_forward=1 net.ipv4.conf.all.rp_filter=0 net.ipv4.conf.wlan0.rp_filter=0 net.ipv4.conf.wlan2.rp_filter=0 net.ipv4.conf.default.rp_filter=0
ph iptables -N tetherctrl_FORWARD; ph iptables -A FORWARD -j tetherctrl_FORWARD
ph iptables -A tetherctrl_FORWARD -i wlan0 -o wlan2 -m state --state RELATED,ESTABLISHED -j ACCEPT
ph iptables -A tetherctrl_FORWARD -i wlan2 -o wlan0 -j ACCEPT; ph iptables -A tetherctrl_FORWARD -j DROP
ph iptables -t nat -A POSTROUTING -o wlan0 -j MASQUERADE
# internet: web server that says which path the request came by; WARP peer
cat > $T/srv.py <<'X'
import http.server,sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        a=s.client_address[0]; b=(b"warp" if a.startswith("172.16.") else b"vpn" if a.startswith("10.8.") else b"direct"); s.send_response(200); s.send_header("Content-Length",str(len(b))); s.end_headers(); s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(("0.0.0.0",80),H).serve_forever()
X
ip netns exec $I python3 $T/srv.py & sleep 1
K=$(wg genkey); SK=$(wg genkey); SP=$(echo $SK | wg pubkey)
ip -n $I link add wgs type wireguard; echo $SK > $T/sk
ip netns exec $I wg set wgs listen-port 2408 private-key $T/sk peer $(echo $K | wg pubkey) allowed-ips 172.16.0.2/32
ip -n $I link set wgs up; ip -n $I route add 172.16.0.2/32 dev wgs
printf '[Interface]\nPrivateKey = %s\nAddress = 172.16.0.2/32, 2606:4700::2/128\nDNS = 1.1.1.1\nMTU = 1280\n\n[Peer]\nPublicKey = %s\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = engage.cloudflareclient.com:2408\n' "$K" "$SP" > $TS_DATADIR/wg/wgcf-profile.conf
sed -i 's/^WARP_ENDPOINT=.*/WARP_ENDPOINT=162.159.192.1:2408/' $TS_DATADIR/config
sed -i 's/^WARP_ENABLED=.*/WARP_ENABLED=1/' $TS_DATADIR/config
cfg(){ sed -i "s/^$1=.*/$1=$2/" $TS_DATADIR/config; }
kern(){ ip -n $I link set wgs $1; [ $1 = up ] && ip -n $I route replace 172.16.0.2/32 dev wgs; }
. "$(dirname "$0")/$CASE"
echo "RESULT $CASE $SH pass=$PASS fail=$FAIL"; [ $FAIL = 0 ]
