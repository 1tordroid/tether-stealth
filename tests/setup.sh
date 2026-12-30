export DEBIAN_FRONTEND=noninteractive
apt-get install -y -q --no-install-recommends mksh wireguard-tools shellcheck iptables busybox-static >/tmp/apt.log 2>&1 || { apt-get update -q >/dev/null 2>&1; apt-get install -y -q --no-install-recommends mksh wireguard-tools shellcheck iptables busybox-static >/tmp/apt.log 2>&1; }
tail -2 /tmp/apt.log; for t in mksh wg shellcheck iptables-legacy busybox; do command -v $t; done
[ -d /opt/byedpi ] || git clone -q --depth 1 -b v0.17.3 https://github.com/hufrea/byedpi /opt/byedpi
make -C /opt/byedpi >/tmp/byedpi.log 2>&1; ls -l /opt/byedpi/ciadpi; /opt/byedpi/ciadpi --help 2>&1 | head -40
