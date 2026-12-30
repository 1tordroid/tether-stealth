# usage: run.sh [module dir] ; runs every t_*.sh in mksh and BusyBox at the same time (about 1 minute)
cd "$(dirname "$0")"; modprobe -a wireguard xt_HL xt_REDIRECT xt_conntrack xt_state xt_multiport xt_owner ipt_REJECT ip6t_REJECT iptable_nat ip6table_nat iptable_mangle ip6table_mangle iptable_filter ip6table_filter 2>/dev/null
mkdir -p /system/bin; ln -sfn /usr/sbin/ip /system/bin/ip
NEW=${1:-../module}; O=$(mktemp -d); printf '#!/bin/sh\nexec busybox sh "$@"\n' > /tmp/bbsh; chmod +x /tmp/bbsh
for s in mksh /tmp/bbsh; do for t in t_*.sh; do timeout 300 bash ./net.sh "$NEW" $s $t > "$O/${s##*/}-$t" 2>&1 & done; done
for s in mksh "busybox sh"; do $s config_plain.sh "$NEW" > "$O/${s%% *}-config" 2>&1 & done
wait; for f in $O/*; do echo "#### ${f##*/}"; if [ -n "$VERBOSE" ]; then cat "$f"; else grep -vE '^ok|^# Warn|ttl_backend' "$f"; fi; done; rm -r "$O"
