cfg WATCHDOG_FAIL_SEC 6; cfg WATCHDOG_PROBE_SEC 1; cfg WATCH_INTERVAL_SEC 2; cfg WATCHDOG_BACKOFF_SEC 5; echo WARP_RETRY_SEC=8 >> $TS_DATADIR/config
until_(){ n=$1; shift; while [ $n -gt 0 ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; n=$((n-1)); done; return 1; }
S warp.sh up; S watcher.sh run >/dev/null 2>&1 & S watchdog.sh run >/dev/null 2>&1 &
ck "watcher+watchdog: client on WARP" until_ 15 via warp
kern down
ck "WARP server dies: client back online without help" until_ 45 via direct
ck "WARP stays enabled in the user's config" grep -q '^WARP_ENABLED=1' $TS_DATADIR/config
kern up; ck "WARP server returns: client on WARP again" until_ 45 via warp
ip -n $P link set wlan0 down; sleep 14; ip -n $P link set wlan0 up; ip -n $P route replace default via 192.168.50.1 dev wlan0 onlink table 1001
ck "dead zone does not switch the module off" ph iptables -t mangle -S ts_ttl_out
ck "client online after dead zone" until_ 45 sh -c "[ -n \"\$(ip netns exec $C curl -s -m 4 http://1.1.1.1/who)\" ]"
ck "watchdog still alive" sh -c "kill -0 \$(cat $TS_DATADIR/watchdog.pid)"
[ $FAIL = 0 ] || tail -25 $TS_DATADIR/log.txt
