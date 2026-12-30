# Saved settings are data, never commands; logs hold only the hotspot's own lines and stay private until shared.
printf '#!/bin/sh\necho "$*" >> %s/settings.log\n' $T > $T/bin/settings; cp $T/bin/settings $T/bin/device_config
cat > $T/bin/logcat <<'L'
#!/bin/sh
echo "$*" >> $0.args
echo "Tethering: upstream 919876543210 from aa:bb:cc:dd:ee:ff me@example.org SSID: My Home, up"
case " $* " in *" -s "*) ;; *) echo "OtherApp: private line" ;; esac
L
printf '#!/bin/sh\necho "[ro.product.model]: [Test]"\necho "[gsm.sim.number]: [secret-line]"\n' > $T/bin/getprop; chmod +x $T/bin/*
printf 'SAVED_TETHER_DUN_REQUIRED=1;touch %s/ran\nSAVED_TETHER_OFFLOAD_DISABLED=$(touch %s/ran)\nSAVED_BPF_OFFLOAD=false\ntouch %s/ran\n' $T $T $T > $TS_DATADIR/settings.bak
S cleanup.sh settings; ck "saved settings are never run" [ ! -e $T/ran ]
ck "odd value counts as unset" grep -q '^delete global tether_dun_required' $T/settings.log
ck "good value is put back" grep -q 'put connectivity override_tether_enable_bpf_offload false' $T/settings.log
printf 'SAVED_TETHER_DUN_REQUIRED=1\nSAVED_TETHER_OFFLOAD_DISABLED=null\n' > $TS_DATADIR/settings.bak; : > $T/settings.log; S cleanup.sh settings
ck "number is put back" grep -q '^put global tether_dun_required 1' $T/settings.log; ck "null deletes" grep -q '^delete global tether_offload_disabled' $T/settings.log
ck "missing value is left alone" no grep -q bpf $T/settings.log
b=$(S debug.sh fail t1 | tail -1); ck "after a fault the logs stay private" [ "${b#$TS_DATADIR/bundles/}" != "$b" ]; ck "file is there" [ -s "$b" ]
ck "folder is closed" [ "$(stat -c %a $TS_DATADIR/bundles)" = 700 ]
mkdir -p $T/x; tar -xzf "$b" -C $T/x
ck "own lines are kept" grep -q 'Tethering: upstream' $T/x/logcat.txt; ck "no lines of other apps" no grep -rq 'private line' $T/x
ck "no long numbers" no grep -rq 919876543210 $T/x; ck "no hardware address" no grep -q 'aa:bb:cc' $T/x/logcat.txt
ck "no mail address and no Wi-Fi name" no grep -qE "example.org|My Home" $T/x/logcat.txt
ck "phone model is kept" grep -q ro.product.model $T/x/getprop.txt; ck "no SIM lines" no grep -q secret-line $T/x/getprop.txt
