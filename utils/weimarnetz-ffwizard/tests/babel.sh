#!/bin/sh
# 35_babel with the real babeld package: config, babeld accepts the generated
# file, cleanup after removing babeld
# runs inside an OpenWrt rootfs container (needs network), see tests/run.sh

REPO=/repo
PKG=$REPO/utils/weimarnetz-ffwizard
T=$PKG/tests
fail=0

mkdir -p /stubs /var/run /var/lock /tmp/hosts /etc/rc.d /usr/share/ucode/weimarnetz
cp $T/stubs/* /stubs/
for s in olsrd olsrd6 cron; do cp $T/stubs/initscript /etc/init.d/$s; done
export PATH=/stubs:$PATH

if command -v apk >/dev/null; then
	apk update >/dev/null 2>&1; apk add babeld >/dev/null 2>&1
else
	opkg update >/dev/null 2>&1; opkg install babeld >/dev/null 2>&1
fi
[ -x /usr/sbin/babeld ] || { echo "FAIL could not install babeld"; exit 1; }
cp /etc/config/babeld /tmp/babeld.default
# records the calls of the module; enable/disable go to the real script
mv /etc/init.d/babeld /etc/init.d/babeld.real
cat > /etc/init.d/babeld <<'EOS'
#!/bin/sh
echo "$*" >> /tmp/babeld-init.log
case "$1" in enable|disable) /etc/init.d/babeld.real "$1" ;; esac
EOS
chmod +x /etc/init.d/babeld

cp $PKG/files/usr/sbin/ffwizard /usr/sbin/ffwizard
cp -r $PKG/files/usr/share/ucode/weimarnetz/* /usr/share/ucode/weimarnetz/

rm -rf /etc/config/* /tmp/.uci
cp $T/fixtures/base/config/* /etc/config/
cp $T/fixtures/weimar-lanmesh-wifi-ap/config/* /etc/config/
cp /tmp/babeld.default /etc/config/babeld
ln -sfn $T/fixtures/weimar-lanmesh-wifi-ap /fixture
: > /var/run/config.md5
# the package enables babeld on install, it is not running (no interfaces)
: > /tmp/babeld-init.log

check() {
	if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi
}

# node 600 = 0x258, Weimar profile: fd10:63::/48
ffwizard > /tmp/ffwizard.log 2>&1 || { cat /tmp/ffwizard.log; fail=1; }

check "node address" "$(uci -q get network.babel_node.ip6addr)" "fd10:63:0:258f::1/128"
check "node device" "$(uci -q get network.babel_node.device)" "lo"
check "unreachable" "$(uci -q get network.babel_unreachable.target) $(uci -q get network.babel_unreachable.type)" \
	"fd10:63:0:2580::/60 unreachable"
check "wifi mesh ifname" "$(uci -q get wireless.wifinet0_11s.ifname)" "mesh0"
check "no ifname without mesh" "$(uci -q get wireless.wifinet1_vap.ifname)" ""
check "interfaces" "$(uci show babeld | grep -E '@interface.*(ifname|type)=' | cut -d= -f2 | tr -d "'" | xargs)" \
	"br-lan wired mesh0 wireless"
check "example sections removed" "$(uci show babeld | grep -c ignore)" "0"
check "enabled" "$(ls /etc/rc.d/S*babeld | wc -l)" "1"
# reload_config would skip the new config, so the module restarts babeld itself
check "restarted" "$(cat /tmp/babeld-init.log | xargs)" "restart"

# the init script of the package writes babeld's config file; without procd and
# ubus it keeps the device names as they are
(
	procd_open_instance() { :; }; procd_set_param() { :; }; procd_close_instance() { :; }
	. /lib/functions.sh
	. /etc/init.d/babeld.real
	start_service
) 2>/dev/null
echo "--- /var/etc/babeld.conf"; cat /var/etc/babeld.conf
check "filters" "$(grep -E '^ *(redistribute|in) ' /var/etc/babeld.conf | sed 's/  */ /g; s/^ //' | tr '\n' ';')" \
"redistribute ip fd10:63:0:2580::/60 eq 60 allow;redistribute local deny;redistribute deny;in ip ::/0 eq 0 deny;in ip fd10:63::/48 ge 48 allow;in deny;"

# babeld parses the config before it forks and exits with 1 on an error; the
# container does not allow its sysctls, that only shows up later in the log
babeld -I /tmp/babeld.pid -L /tmp/babeld.log -c /var/etc/babeld.conf -D 2>/tmp/babeld.err
rc=$?
cat /tmp/babeld.err
check "babeld parses the config" "$rc $(grep -c "parse" /tmp/babeld.err)" "0 0"
sleep 1
kill "$(cat /tmp/babeld.pid 2>/dev/null)" 2>/dev/null

# babeld removed: the network sections go away again
rm /etc/init.d/babeld
ffwizard > /tmp/ffwizard.log 2>&1 || { cat /tmp/ffwizard.log; fail=1; }
check "cleanup node" "$(uci -q get network.babel_node)" ""
check "cleanup route" "$(uci -q get network.babel_unreachable)" ""
check "cleanup ifname" "$(uci -q get wireless.wifinet0_11s.ifname)" ""

exit $fail
