# The user's own VPN (tun0) next to every mode. Rule as Android sets it for a VPN: all uids of the first user, root too.
CTL="ph $SH $M/tsctl.test"; sed "s#/data/adb/modules_update/tether_stealth_warp#$M#g; s#/data/adb/modules/tether_stealth_warp#$M#g" $M/system/bin/tsctl > $M/tsctl.test
user(){ ip netns exec $P setpriv --reuid 10123 --regid 10123 --clear-groups curl -s -m 5 --connect-timeout 4 http://1.1.1.1/who; }
app(){ [ "$(user)" = "$1" ]; }
online(){ w=$(web); echo "#    client path: ${w:-none}" >&3; [ -n "$w" ]; }
exec 3>&1
ip link add tun0 netns $P type veth peer name vpn0 netns $I; ip -n $P addr add 10.8.0.2/24 dev tun0; ip -n $I addr add 10.8.0.1/24 dev vpn0; ip -n $I link set vpn0 up
vpn(){ if [ $1 = on ]; then ip -n $P link set tun0 up; ip -n $P route replace default via 10.8.0.1 dev tun0 onlink table 1004; ip -n $P rule add fwmark 0x0/0x20000 iif lo uidrange 0-99999 lookup 1004 priority 13000
  else ip -n $P rule del priority 13000; ip -n $P link set tun0 down; fi; }
vpnstate(){ ip -n $P rule show priority 13000; ip -n $P route show table 1004; ip -n $P addr show tun0 | grep 'inet '; }
printf 'AUTO_TEST_URLS="http://1.1.1.1/a"\nAUTO_CONTROL_URL=http://1.1.1.1/c\n' >> $TS_DATADIR/config
# As read on the OnePlus 12 (Android 16): what comes in from the hotspot is marked "protected from VPN", and accepted connections inherit it
ph sysctl -qw net.ipv4.tcp_fwmark_accept=1 net.ipv4.fwmark_reflect=1; ph iptables -t mangle -A INPUT -i wlan2 -j MARK --set-xmark 0x30066/0x7fefffff
ip -n $P rule add fwmark 0x10066/0x1ffff iif lo lookup 1002 priority 16000
S ttl.sh apply >/dev/null; vpn on; was=$(vpnstate)
ck "VPN carries the phone's apps" app vpn
for m in off byedpi warp auto; do
  $CTL mode $m >/dev/null; [ $m = auto ] && S auto.sh check
  ck "$m: phone apps stay in the user's VPN" app vpn; ck "$m: client online beside the VPN" online
done
ck "module left the VPN's rule, route and address alone" [ "$(vpnstate)" = "$was" ]
for m in byedpi warp; do
  $CTL mode $m >/dev/null; vpn off; S watcher.sh tick; ck "$m: VPN switched off: client online" online; ck "$m: VPN switched off: phone online" app direct
  vpn on; S watcher.sh tick; ck "$m: VPN switched on: client online" online; ck "$m: VPN switched on: phone in the VPN" app vpn
done
$CTL mode auto >/dev/null; S auto.sh check; vpn off; S auto.sh check; ck "Auto notices that the VPN went off" sh -c "grep -q ' wlan0 ' $TS_DATADIR/run/auto.state"
vpn on; S auto.sh check; ck "Auto notices that the VPN came on" sh -c "grep -q ' tun0 ' $TS_DATADIR/run/auto.state"
$CTL mode warp >/dev/null; $CTL kill on >/dev/null; S watcher.sh tick; ck "kill switch: client only through WARP" via warp; ck "kill switch: phone apps in the VPN" app vpn
S cleanup.sh all; ck "cleanup leaves the VPN alone" [ "$(vpnstate)" = "$was" ]; ck "after cleanup: phone apps in the VPN" app vpn
