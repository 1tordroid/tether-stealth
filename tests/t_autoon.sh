# Hotspot after a restart, and taking over the old module "Hotspot AutoOn". dumpsys and service are stand-ins.
H=$T/hs; echo 0 > $T/need; : > $T/calls
printf '#!/bin/sh\n[ -f %s ] && echo "    wlan2 - TetheredState - lastError = 0" || echo "    wlan2 - AvailableState"\n' $H > $T/bin/dumpsys
cat > $T/bin/service <<X
#!/bin/sh
[ "\$1" = check ] && { echo "Service \$2: found"; exit 0; }
echo "\$*" >> $T/calls; [ \$(wc -l < $T/calls) -ge \$(cat $T/need) ] && touch $H; exit 0
X
printf '#!/bin/sh\nexit 0\n' > $T/bin/cmd; chmod +x $T/bin/*
sed -i 's/^AH_SETTLE=.*/AH_SETTLE=0/; s/^AH_WINDOW=.*/AH_WINDOW=6/; s/sleep 10/sleep 1/; s/sleep 2/sleep 0/; s/sleep "$_wait"/sleep 0/' $M/scripts/autohotspot.sh
calls(){ wc -l < $T/calls; }; fresh(){ : > $T/calls; rm -f $H; echo $1 > $T/need; }
echo AUTO_HOTSPOT=0 >> $TS_DATADIR/config
fresh 1; S autohotspot.sh boot; ck "switched off: nothing is called" [ $(calls) = 0 ]
S autohotspot.sh now > $T/o; ck "now: works with the switch off" sh -c "grep -q hotspot=on $T/o && [ $(calls) = 1 ]"
cfg AUTO_HOTSPOT 1; fresh 3; S autohotspot.sh boot; ck "boot: third caller accepted, then no more calls" sh -c "[ -f $H ] && [ $(calls) = 3 ]"
ck "boot: Wi-Fi only (type 0), saved settings" sh -c "! grep -v 'call tethering 4 i32 1 i32 48 i32 0 i32 0' $T/calls | grep -q ."
ck "boot: no pid file left" [ ! -f $TS_DATADIR/autohotspot.pid ]
# what switched the old module off: a number left over from the last start that now belongs to another program
sleep 60 & X=$!; echo $X > $TS_DATADIR/autohotspot.pid; fresh 1; S autohotspot.sh boot; ck "boot: a left-over pid file does not stop it" [ -f $H ]; ck "boot: the other program is left alone" kill -0 $X; kill $X
fresh 1; touch $H; S autohotspot.sh boot; ck "boot: already on, nothing is called" [ $(calls) = 0 ]
fresh 99; S autohotspot.sh boot; ck "boot: gives up after 6 attempts" [ $(calls) = 6 ]; fresh 99; no S autohotspot.sh now > $T/o; ck "now: failure is reported" grep -q hotspot=failed $T/o
fresh 1; S autohotspot.sh boot & sleep 1; rm -f $H; sleep 3; ck "dropped: turned on again" [ -f $H ]; wait $!
sed -i 's/^AH_WINDOW=.*/AH_WINDOW=60/' $M/scripts/autohotspot.sh
fresh 1; S autohotspot.sh boot & X=$!; for i in 1 2 3 4 5 6 7 8 9 10; do sleep 1; rm -f $H; done; ck "turned off on purpose: at most 2 repairs" [ $(calls) = 3 ]; ck "after 2 repairs the script ends" no kill -0 $X
fresh 1; S autohotspot.sh boot & X=$!; sleep 1; cfg AUTO_HOTSPOT 0; sleep 2; ck "switch turned off: script ends" no kill -0 $X; cfg AUTO_HOTSPOT 1
fresh 1; S autohotspot.sh boot & X=$!; sleep 1; S cleanup.sh all; sleep 1; ck "panic: script ends" no kill -0 $X; rm -f $R/stopped $TS_DATADIR/run/stopped
touch $M/disable; fresh 1; S autohotspot.sh boot; ck "module disabled: nothing is called" [ $(calls) = 0 ]; rm -f $M/disable
# tsctl
sed -i "s#^for _d in .*#for _d in $M; do#" $M/system/bin/tsctl; CTL="ph $SH $M/system/bin/tsctl"
$CTL hotspot toggle >/dev/null; $CTL status > $T/st; ck "tsctl: toggle turns it off, status says so" grep -q ^auto_hotspot=0 $T/st; $CTL hotspot on >/dev/null; $CTL status > $T/st; ck "tsctl: on" grep -q ^auto_hotspot=1 $T/st
# old module. $1 = its description, $2 = disabled?, $3 = its ENABLED, $4 = our own setting before
old(){ rm -rf $T/mo $T/od; mkdir -p $T/mo/hotspot_autoon $T/od; printf 'id=hotspot_autoon\ndescription=%s\n' "$1" > $T/mo/hotspot_autoon/module.prop; [ "$2" = y ] && touch $T/mo/hotspot_autoon/disable; echo ENABLED=$3 > $T/od/config; sed -i '/^AUTO_HOTSPOT/d' $TS_DATADIR/config; [ -n "$4" ] && echo AUTO_HOTSPOT=$4 >> $TS_DATADIR/config; take; }
take(){ TS_MODULES=$T/mo TS_AUTOON_DATA=$T/od ph $SH -c ". $M/lib/common.sh; ts_take_over_autoon"; }
is(){ grep -qx "AUTO_HOTSPOT=$1" $TS_DATADIR/config && [ -f $T/mo/hotspot_autoon/remove ]; }
old "✅ on" n 1; ck "old module on: taken over, marked for removal" is 1
old "❌ Auto-disabled after a failed boot." y 1; ck "old module off by its guard: still wanted" is 1
old "✅ on" y 1; ck "old module off by hand: stays off" is 0
old "✅ on" n 0; ck "old module off in its settings: stays off" is 0
old "✅ on" n 1 0; ck "own setting wins" is 0
rm -rf $T/mo/hotspot_autoon; ck "no old module: nothing to do" no take
