# Auto mode: ByeDPI while the test sites open, WARP while one does not. The site is 203.0.113.9, the control page 1.1.1.1.
CTL="ph $SH $M/tsctl.test"; sed "s#/data/adb/modules/tether_stealth_warp#$M#g; s#/data/adb/modules_update/tether_stealth_warp#$M#g" $M/system/bin/tsctl > $M/tsctl.test
site(){ ip netns exec $I iptables -F INPUT; [ $1 = open ] || ip netns exec $I iptables -A INPUT -s 192.168.50.117 -d $2 -p tcp --dport 80 -j REJECT --reject-with tcp-reset; }
again(){ sed -i 's/^\([^ ]* [^ ]*\) [0-9]*/\1 0/' $TS_DATADIR/run/auto.state; S auto.sh check; }
mode(){ $CTL mode | grep -qx "mode=$1"; }
is(){ S status.sh >/dev/null; grep -qx "$1" $TS_DATADIR/status; }
printf 'AUTO_TEST_URLS="http://1.1.1.1/a http://203.0.113.9/b"\nAUTO_CONTROL_URL=http://1.1.1.1/c\n' >> $TS_DATADIR/config
S ttl.sh apply >/dev/null
ck "an old config without the new key keeps WARP" sh -c "sed -i /^AUTO_MODE/d $TS_DATADIR/config"; ck "old config: mode is warp" mode warp
$CTL mode byedpi >/dev/null; ck "ByeDPI chosen" mode byedpi; ck "ByeDPI runs, client online" via direct; ck "status: ByeDPI in use" is dpi=on; ck "no WARP" is warp=off
S auto.sh check; ck "outside Auto nothing is tested" [ ! -f $TS_DATADIR/run/auto.state ]
site open; $CTL mode auto >/dev/null; ck "Auto chosen" mode auto; S auto.sh check
ck "site opens: stays with ByeDPI" is warp=off; ck "client direct" via direct; ck "Auto without WARP is not a failed WARP" is warp_enabled=0
site shut 203.0.113.9; S auto.sh check; ck "answer holds for half an hour" is warp=off
again; ck "site blocked: WARP by itself" is warp=on; ck "client goes through WARP" via warp; ck "status counts WARP as chosen" is warp_enabled=1
S watcher.sh tick; ck "next tick keeps WARP" is warp=on
again; ck "still blocked: WARP stays" is warp=on
site shut 1.1.1.1; again; ck "control page dead: nothing changes" is warp=on
site open; again; ck "site opens again: back to ByeDPI" is warp=off; ck "client direct again" via direct; ck "ByeDPI runs again" is dpi=on
sed -i 's/^[^ ]*/otherboot/; s/byedpi$/warp/' $TS_DATADIR/run/auto.state; S watcher.sh tick; ck "answer of an earlier boot does not count" is warp=off
sed -i 's/^\([^ ]*\) [^ ]*/\1 rmnet0/' $TS_DATADIR/run/auto.state; site shut 203.0.113.9; S auto.sh check; ck "other network: tested at once" is warp=on
site open; again; $CTL kill on >/dev/null; S watcher.sh tick; ck "kill switch in Auto: WARP" is warp=on; $CTL kill off >/dev/null; S watcher.sh tick; ck "kill switch off: ByeDPI" is warp=off
ck "test proxy is gone" no sh -c "ip netns exec $P ss -ltn | grep -q :1081"
$CTL mode off >/dev/null; ck "Off" mode off; ck "Off: neither runs" is dpi=off; ck "Off: client online" via direct
$CTL mode warp >/dev/null; ck "WARP chosen" mode warp; ck "WARP: client goes through it" via warp
$CTL mode nonsense >/dev/null; ck "wrong word changes nothing" mode warp
$CTL mode auto >/dev/null; $CTL warp off >/dev/null; ck "old command 'warp off' leaves Auto" mode byedpi
sed -i 's/^TETHER_IFACES=.*/TETHER_IFACES="rndis+ wlan+ bt-pan"/' $TS_DATADIR/config; ip -n $P link add bt-pan type dummy; ip -n $P addr add 192.168.44.1/24 dev bt-pan; ip -n $P link set bt-pan up
S ttl.sh apply >/dev/null; ck "Bluetooth: TTL rule" sh -c "ip netns exec $P iptables -t mangle -S ts_ttl_in | grep -q -- '-i bt-pan .*--ttl-set 65'"; S dpi.sh reapply; ck "Bluetooth: ByeDPI" sh -c "ip netns exec $P iptables -t nat -S | grep -q -- '-i bt-pan'"
