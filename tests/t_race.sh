# The hotspot goes off, or comes on, while the watcher is still making the rules (seen on the OnePlus 12, 30 Dec 2026)
sed -i "2i [ -f $T/hook ] \&\& { rm $T/hook; ip addr \$(cat $T/what) 10.20.30.246/24 dev wlan2; }" $M/scripts/dpi.sh
cfg WATCH_INTERVAL_SEC 4; tun(){ ph /usr/sbin/ip link show warp0; }  # noticed late = 5 rounds = 20 s or more
wait_(){ n=$1; shift; while [ $n -gt 0 ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; n=$((n-1)); done; return 1; }
echo del > $T/what; touch $T/hook; S watcher.sh run >/dev/null 2>&1 & X=$!
wait_ 15 [ ! -f $T/hook ]; ck "hotspot off during the start: WARP goes to sleep soon" wait_ 15 no tun; sleep 2
echo add > $T/what; touch $T/hook; echo "# x" >> $TS_DATADIR/config; wait_ 15 [ ! -f $T/hook ]; ck "hotspot on during a pass: WARP starts soon" wait_ 15 tun
[ $FAIL = 0 ] || { date; cat $TS_DATADIR/log.txt; ls -la $TS_DATADIR/run; }
S cleanup.sh all
