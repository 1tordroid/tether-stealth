# What the companion app depends on: status messages, log file, conflict list, tsctl. "am" and "pm" are stand-ins.
A=com.tordroid.tetherstealth; mkdir -p /data/data/$A; R=$TS_DATADIR/run
printf '#!/bin/sh\necho "$*" >> %s/am.log\necho "Broadcast completed: result=$(cat %s/ack)"\n' $T $T > $T/bin/am; echo 1 > $T/ack
printf '#!/bin/sh\necho "$*" >> %s/cmd.log\n' $T > $T/bin/cmd; printf '#!/bin/sh\necho package:com.android.shell\necho package:be.mygod.vpnhotspot\n' > $T/bin/pm; chmod +x $T/bin/*
sent(){ grep -c EventReceiver $T/am.log 2>/dev/null; }
# tsctl knows only its real place on the phone
sed -i "s#^for _d in .*#for _d in $M; do#" $M/system/bin/tsctl; CTL="ph $SH $M/system/bin/tsctl"
$CTL status > $T/st; ck "status names the settings the app reads" sh -c "grep -q ^warp_enabled=1 $T/st && grep -q ^dpi_enabled=1 $T/st && grep -q ^kill_switch=0 $T/st && grep -q ^disabled=0 $T/st"
n=$(sent); ck "app is told" [ "$n" = 1 ]; ck "app's answer is kept" [ -f $R/app.ok ]
$CTL status >/dev/null; ck "same status is not sent twice" [ "$(sent)" = 1 ]
$CTL kill toggle >/dev/null; ck "kill switch on: app is told" grep -q kill_switch=1 $T/am.log; $CTL kill toggle >/dev/null
S debug.sh fail t1 >/dev/null; ck "app shows alerts itself: no second plain one" [ ! -s $T/cmd.log ]
echo 0 > $T/ack; $CTL kill on >/dev/null; $CTL kill off >/dev/null; S debug.sh fail t2 >/dev/null; ck "app cannot show alerts: plain notification" grep -q "Reason: t2" $T/cmd.log
b=$(cat $TS_DATADIR/last_debug_bundle); $CTL bundle last > $T/b1; ck "bundle last = file of the last problem" cmp $b $T/b1
$CTL bundle new > $T/b2; ck "bundle new is a complete archive" sh -c "tar -tzf $T/b2 | grep -q meta.txt"
rm -f "$b" "$(cat $TS_DATADIR/last_debug_bundle)"
kern down; S watcher.sh tick; $CTL status > $T/st; ck "WARP down is reported as being retried" grep -q ^warp_retry=1 $T/st
kern up; S warp.sh up; $CTL status > $T/st; ck "WARP back: no retry any more" sh -c "grep -q ^warp=on $T/st && ! grep -q warp_retry $T/st"
mkdir -p $T/mods/a $T/mods/b $T/mods/hotspot_autoon; printf 'id=x_ttl\nname=TTL Fixer\n' > $T/mods/a/module.prop; printf 'id=y_ttl\nname=Old TTL\n' > $T/mods/b/module.prop; touch $T/mods/b/disable; printf 'id=hotspot_autoon\nname=Hotspot AutoOn\n' > $T/mods/hotspot_autoon/module.prop
S ttl.sh apply >/dev/null; TS_MODULES=$T/mods S conflicts.sh > $T/c
ck "conflicts: active TTL module and VPN Hotspot, nothing else" sh -c "[ \$(wc -l < $T/c) = 2 ] && grep -q 'TTL Fixer' $T/c && grep -q 'VPN Hotspot' $T/c"
ph iptables -t mangle -A POSTROUTING -j TTL --ttl-set 60; TS_MODULES=$T/mods S conflicts.sh > $T/c; ck "conflicts: foreign TTL rule" grep -q 'Another program' $T/c; ph iptables -t mangle -D POSTROUTING -j TTL --ttl-set 60
$CTL panic >/dev/null; $CTL status > $T/st; ck "panic: rules gone, restart asked for" sh -c "grep -q ^ttl_active=0 $T/st && grep -q ^watchdog=restart_needed $T/st"
touch $M/disable; $CTL status > $T/st; ck "disabled is reported" grep -q ^disabled=1 $T/st; $CTL enable >/dev/null; $CTL status > $T/st; ck "enable: restart asked for" sh -c "grep -q ^disabled=0 $T/st && grep -q ^watchdog=restart_needed $T/st"
# failed boot: the script must return at once and report only when the phone is up
printf '#!/bin/sh\n[ -f %s/up ] && echo 1; exit 0\n' $T > $T/bin/getprop; : > $T/cmd.log; echo 1 > $M/boot_counter; rm -f $M/healthy $M/disable; sed -i "s#^DATADIR=.*#DATADIR=$TS_DATADIR#; s#sleep 20#sleep 1#" $M/post-fs-data.sh
t0=$(date +%s); ph $SH $M/post-fs-data.sh; t1=$(date +%s); ck "failed boot: script returns at once" [ $((t1-t0)) -le 1 ]; ck "failed boot: module is off" [ -f $M/disable ]
sleep 3; ck "failed boot: no message before the phone is up" [ ! -s $T/cmd.log ]; touch $T/up; for i in 1 2 3 4 5 6 7 8 9 10; do [ -s $T/cmd.log ] && break; sleep 1; done; ck "failed boot: message once it is up" grep -q auto_disabled $T/cmd.log
