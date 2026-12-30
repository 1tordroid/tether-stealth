# Faults found by the independent review of 1.2.0 (30 Dec 2026)
R=$TS_DATADIR/run; rules(){ ip netns exec $P iptables-save; ip netns exec $P ip6tables-save; ip -n $P rule; ip -n $P link; }; clean(){ ! rules | grep -E 'ts_|warp0|lookup 205'; }
until_(){ n=$1; shift; while [ $n -gt 0 ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; n=$((n-1)); done; return 1; }
printf 'SAVED_TETHER_DUN_REQUIRED=null\nSAVED_TETHER_OFFLOAD_DISABLED=null\nSAVED_BPF_OFFLOAD=null\n' > $TS_DATADIR/settings.bak
# another program on the proxy port
ip netns exec $P python3 -c 'import http.server as h
class H(h.BaseHTTPRequestHandler):
    def do_GET(s): s.send_response(200); s.end_headers(); s.wfile.write(b"stranger")
    def log_message(s,*a): pass
h.HTTPServer(("0.0.0.0",1080),H).serve_forever()' & X=$!; sleep 1
S dpi.sh reapply; ck "port 1080 taken: clients are not sent to the other program" via direct; ck "port 1080 taken: ByeDPI says off" [ "$(S dpi.sh status)" = dpi=off ]
kill $X; wait $X 2>/dev/null; S dpi.sh reapply; ck "port free again: ByeDPI runs" [ "$(S dpi.sh status)" = dpi=on ]; S dpi.sh stop
# numbers in pid files that belong to somebody else now
sleep 300 & X=$!; for f in ciadpi.pid watcher.pid watchdog.pid wireguard-go.pid; do echo $X > $TS_DATADIR/$f; done; S dpi.sh stop; S cleanup.sh all; ck "foreign process with an old number is not killed" kill -0 $X; kill $X
# nothing comes back after cleanup
S ttl.sh apply >/dev/null; S dpi.sh reapply; S warp.sh up; ck "after cleanup no script adds rules" clean; rm -f $R/stopped
flock $R/warp.lock sleep 3 & S warp.sh up & sleep 1; S cleanup.sh all; wait $! ; sleep 3; ck "a start waiting in line gives up after cleanup" clean; rm -f $R/stopped
# kill switch
cfg KILL_SWITCH 1; S watcher.sh tick; for i in 1 2; do ph iptables -I FORWARD 1 -i wlan+ ! -o warp0 -j REJECT; done; S warp.sh down
TS_KEEP_WATCHDOG=1 S cleanup.sh all; ck "rollback: kill switch still blocks clients" [ -z "$(web)" ]; S cleanup.sh all; ck "panic: clients online, doubled rules gone too" via direct; cfg KILL_SWITCH 0; rm -f $R/stopped
# module switched off while running
S watcher.sh run >/dev/null 2>&1 & until_ 15 via warp; : > $T/settings.log; touch $M/disable; ck "switched off: rules go" until_ 25 clean; ck "switched off: Android settings are put back" until_ 5 grep -q 'delete global tether_offload_disabled' $T/settings.log
rm -f $M/disable $R/stopped
# ByeDPI hangs and only the phone's apps notice
printf '#!/bin/sh\nshift 2; exec setpriv --reuid 2000 --regid 2000 --clear-groups sh -c "$1"\n' > $T/bin/su; chmod +x $T/bin/su; chmod 755 $T $T/bin; sed -i "s#^TS_SU=.*#TS_SU=$T/bin/su#" $M/scripts/watchdog.sh
cfg WARP_ENABLED 0; cfg DPI_SCOPE all; S dpi.sh reapply; ck "apps online through ByeDPI: ok" [ "$(S watchdog.sh probe)" = ok ]
kill -STOP $(cat $TS_DATADIR/ciadpi.pid); ck "ByeDPI hangs: watchdog sees it" [ "$(S watchdog.sh probe)" = apps ]; kill -CONT $(cat $TS_DATADIR/ciadpi.pid); S dpi.sh stop; cfg DPI_SCOPE tether; cfg WARP_ENABLED 1
# WireGuard without kernel support
if [ -f ../build/wgo/wireguard-go-linux ]; then  # needs wireguard-go built for this computer
cp ../build/wgo/wireguard-go-linux $M/bin/wireguard-go; chmod +x $M/bin/wireguard-go; mkdir -p /var/run/wireguard; cfg WG_BACKEND userspace; sed -i "s/^WG_IFACE=.*//" $TS_DATADIR/config; echo WG_IFACE=wu$ID >> $TS_DATADIR/config
S warp.sh up; ck "wireguard-go: client on WARP" via warp; W=$(cat $TS_DATADIR/wireguard-go.pid); ck "wireguard-go: pid file is right" kill -0 $W; S warp.sh down; sleep 1; ck "wireguard-go: ends with WARP" no kill -0 $W
fi
# status for the app is kept until the phone is unlocked
A=t.$ID; sed -i "s/^TS_APP=.*/TS_APP=$A/" $M/lib/common.sh; printf '#!/bin/sh\necho x >> %s/am.log\n' $T > $T/bin/am; chmod +x $T/bin/am
S status.sh >/dev/null; ck "before unlock nothing is sent" [ ! -s $T/am.log ]; mkdir -p /data/data/$A; S status.sh >/dev/null; ck "after unlock the waiting status is sent" [ "$(wc -l < $T/am.log)" = 1 ]; rmdir /data/data/$A
# log helper: ends with cleanup, and rests without a hotspot
S debug.sh roll-start; sleep 1; L=$(cat $TS_DATADIR/logs/logcat.pid); ck "log helper runs" kill -0 $L; S cleanup.sh all; ck "log helper ends with cleanup" no kill -0 $L; rm -f $R/stopped
# uninstall: the module folder disappears before Android is up
S ttl.sh apply >/dev/null; : > $T/settings.log; printf '#!/bin/sh\n[ -f %s/up ] && echo 1; exit 0\n' $T > $T/bin/getprop
ph $SH $M/uninstall.sh; mv $M $T/gone; touch $T/up; ck "uninstall: rules and settings put back once Android is up" until_ 10 sh -c "grep -q 'delete global tether_offload_disabled' $T/settings.log"; ck "uninstall: removes its own copy" until_ 10 [ ! -d $TS_DATADIR/uninstall ]; ck "uninstall: no rules left" clean
