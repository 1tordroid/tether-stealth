# "tsctl update": what the app calls after it has downloaded and checked a new version. ksud, apd and magisk are stand-ins.
export TS_RM_ADB=$T/adb TS_UPDATE_DIR=$T/upd TS_APP_CACHE=$T/cache; mkdir -p $T/adb/ksu $T/cache
CTL="ph $SH $M/tsctl.test"; sed "s#/data/adb/modules_update/tether_stealth_warp#$M#g; s#/data/adb/modules/tether_stealth_warp#$M#g" $M/system/bin/tsctl > $M/tsctl.test
printf '#!/bin/sh\necho "$*" >> %s/am.log\n' $T > $T/bin/am; chmod +x $T/bin/am
mgr(){ printf '#!/bin/sh\necho "%s $*" >> %s/mgr.log\nls %s/run/updating >> %s/mgr.log\n%s\n' "$1" $T $TS_DATADIR $T "$3" > $2; chmod +x $2; }
good="mkdir -p $T/upd; echo version=v9.9.9 > $T/upd/module.prop"
zip(){ echo "zip $1" > $T/cache/update.zip; sha256sum $T/cache/update.zip | cut -d' ' -f1; }
fresh(){ rm -rf $T/upd $T/mgr.log $T/am.log; }
mgr ksud $T/adb/ksud "$good"
S status.sh >/dev/null; ck "no update waiting" no grep -q update_ready $TS_DATADIR/status
h=$(zip 1); ck "wrong checksum is refused" no $CTL update 0000; ck "no checksum is refused" no $CTL update; ck "nothing was handed over" [ ! -f $T/mgr.log ]
ck "update installs" $CTL update $h; ck "through ksud" grep -q "ksud module install $TS_DATADIR/update.zip" $T/mgr.log; ck "marker is there while it runs" grep -q updating $T/mgr.log
ck "marker and both files are gone" sh -c "[ ! -f $TS_DATADIR/run/updating ] && [ ! -f $TS_DATADIR/update.zip ] && [ ! -f $T/cache/update.zip ]"; ck "app is opened again" grep -q MainActivity $T/am.log
ck "status asks for the restart" grep -qx update_ready=v9.9.9 $TS_DATADIR/status
fresh; $CTL panic >/dev/null; h=$(zip 2); ck "works after Panic" $CTL update $h; ck "after Panic: really installed" [ -f $T/upd/module.prop ]
fresh; mgr ksud $T/adb/ksud "exit 1"; h=$(zip 3); ck "failed install is reported" no $CTL update $h; S status.sh >/dev/null; ck "failed: no restart asked for" no grep -q update_ready $TS_DATADIR/status
fresh; mgr ksud $T/adb/ksud true; h=$(zip 4); ck "manager says yes but installed nothing: failure" no $CTL update $h
fresh; mgr ksud $T/adb/ksud "$good; exit 1"; h=$(zip 4b); ck "half installed: failure" no $CTL update $h; ck "half installed: taken away again" [ ! -d $T/upd ]
fresh; eval "$good"; touch $TS_DATADIR/run/updating; S status.sh >/dev/null; ck "no restart offered while it installs" no grep -q update_ready $TS_DATADIR/status; rm $TS_DATADIR/run/updating
fresh; mgr ksud $T/adb/ksud "sleep 2; $good"; h=$(zip 4c); $CTL update $h & a=$!; sleep 0.7; ck "second tap waits and does no harm" no $CTL update $h; wait $a; ck "first one is installed" [ -f $T/upd/module.prop ]; ck "handed over once" [ $(grep -c "ksud module" $T/mgr.log) = 1 ]
fresh; rm -r $T/adb/ksu $T/adb/ksud; mkdir $T/adb/ap; mgr apd $T/adb/apd "$good"; h=$(zip 5); ck "APatch" $CTL update $h; ck "through apd" grep -q "apd module install" $T/mgr.log
fresh; rm -r $T/adb/ap $T/adb/apd; mgr magisk $T/bin/magisk "$good"; h=$(zip 6); ck "Magisk" $CTL update $h; ck "through magisk" grep -q "magisk --install-module" $T/mgr.log
# The app dies in the middle of the install: the work goes on
fresh; mgr magisk $T/bin/magisk "sleep 3; $good"; h=$(zip 7); $CTL update $h >/dev/null 2>&1 & c=$!; sleep 1.5; pkill -9 -f "$M/tsctl.test update"; wait $c 2>/dev/null; sleep 3; ck "goes on without its caller" [ -f $T/upd/module.prop ]
# Force step
f(){ ph env TS_FORCE_TIMEOUT_S=0 TS_TEST_GETEVENT_CMD=true $SH -c ". $M/lib/common.sh; . $M/lib/force_override.sh; ts_force_override $1 x"; }
echo TS112 > $TS_DATADIR/forced; ck "by hand: still asks for the key" no f TS112
touch $TS_DATADIR/run/updating; ck "app update: accepted before stays accepted" f TS112; ck "app update: a new reason is not accepted" no f TS108
