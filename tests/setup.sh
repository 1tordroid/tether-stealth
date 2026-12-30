export DEBIAN_FRONTEND=noninteractive
apt-get install -y -q --no-install-recommends mksh wireguard-tools shellcheck iptables busybox-static >/tmp/apt.log 2>&1 || { apt-get update -q >/dev/null 2>&1; apt-get install -y -q --no-install-recommends mksh wireguard-tools shellcheck iptables busybox-static >/tmp/apt.log 2>&1; }
tail -2 /tmp/apt.log; for t in mksh wg shellcheck iptables-legacy busybox; do command -v $t; done
[ -d /opt/byedpi142 ] || ( git clone -q https://github.com/hufrea/byedpi /opt/byedpi142 && cd /opt/byedpi142 && git checkout -q v0.17.3 && git -c user.name=t -c user.email=t@t cherry-pick 856cc487 a3e03026 306b65d4 >/dev/null ) || exit 1
cp "$(dirname "$0")/../build/ciadpi-direct.h" /opt/byedpi142/
make -B -C /opt/byedpi142 CFLAGS="-include ciadpi-direct.h" >/tmp/byedpi.log 2>&1; mkdir -p /opt/byedpi; cp /opt/byedpi142/ciadpi /opt/byedpi/ciadpi; ls -l /opt/byedpi/ciadpi; /opt/byedpi/ciadpi --help 2>&1 | head -40
