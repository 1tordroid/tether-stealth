ck "baseline: client online" via direct
S ttl.sh apply; S dpi.sh reapply
ck "ByeDPI: client web works" via direct
ck "ByeDPI is really in the path" sh -c "ip netns exec $P iptables -t nat -vnL ts_dpi_redir | awk '/REDIRECT/&&\$1>0{f=1}END{exit !f}'"
ck "proxy port closed to upstream network" no ip netns exec $I curl -s -m 2 http://192.168.50.117:1080/
ck "proxy port closed to direct client use" no cl curl -s -m 2 http://10.20.30.246:1080/
p1=$(cat $TS_DATADIR/ciadpi.pid); S dpi.sh reapply; ck "ByeDPI not restarted by a tick" [ "$p1" = "$(cat $TS_DATADIR/ciadpi.pid)" ]
S warp.sh up; ck "WARP comes up" sh -c "[ \"\$(ip netns exec $P env TS_MODDIR=$M $SH $M/scripts/warp.sh status)\" = warp=on ]"
S dpi.sh reapply; ck "client goes through WARP" via warp
a=$(ph iptables-save | grep '^-A' | sort | sha256sum; ip -n $P rule); S warp.sh reapply-policy; S ttl.sh apply; S dpi.sh reapply
ck "second tick changes nothing" [ "$a" = "$(ph iptables-save | grep '^-A' | sort | sha256sum; ip -n $P rule)" ]
ck "upstream Wi-Fi is not routed into WARP" no sh -c "ip -n $P rule | grep -q 'iif wlan0 lookup 205'"
cfg KILL_SWITCH 1; ph $SH -c ". $M/lib/common.sh; ts_load_config; ts_kill_apply"; S dpi.sh reapply
ck "kill switch on, WARP up: client online via WARP" via warp
S warp.sh down; S dpi.sh reapply; ck "kill switch on, WARP down: client blocked" [ -z "$(web)" ]
ck "phone itself stays online" ph curl -fs -m 3 http://1.1.1.1/who
cfg KILL_SWITCH 0; ph $SH -c ". $M/lib/common.sh; ts_load_config; ts_kill_apply"; S dpi.sh reapply
ck "kill switch off: client back online" via direct
kern down; S warp.sh up; ck "dead WARP server: clients never moved into it" via direct
kern up; S warp.sh up; S dpi.sh reapply; ck "WARP again after recovery" via warp
S cleanup.sh all; ck "cleanup leaves no rule behind" no sh -c "(ip netns exec $P iptables-save; ip netns exec $P ip6tables-save; ip -n $P rule; ip -n $P link) | grep -E 'ts_|warp0|205|1080'"
ck "client online after cleanup" via direct
ck "unset settings are deleted, not stored as null" no grep -E 'put .* null' $T/settings.log
