#!/bin/sh
# OWE transition mode for the vap in 20_network, with a hostapd stub that
# does or does not have OWE
# runs inside an OpenWrt rootfs container, see tests/run.sh

REPO=/repo
PKG=$REPO/utils/weimarnetz-ffwizard
T=$PKG/tests
FX=weimar-dualband
fail=0

mkdir -p /stubs /var/run /var/lock /tmp/hosts /etc/rc.d /usr/share/ucode/weimarnetz
cp $T/stubs/* /stubs/
for s in olsrd olsrd6 cron; do cp $T/stubs/initscript /etc/init.d/$s; done
export PATH=/stubs:$PATH
cp $PKG/files/usr/sbin/ffwizard /usr/sbin/ffwizard
cp -r $PKG/files/usr/share/ucode/weimarnetz/* /usr/share/ucode/weimarnetz/

# hostapd -vowe: exit 0 if /tmp/hostapd-owe exists
cat > /usr/sbin/hostapd <<'EOF'
#!/bin/sh
[ "$1" = "-vowe" ] && [ -e /tmp/hostapd-owe ] && exit 0
exit 1
EOF
chmod +x /usr/sbin/hostapd

check() {
	if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi
}

# $1: owe for the node, $2: vap on radio0, $3: hostapd has OWE
run() {
	rm -rf /etc/config/* /tmp/.uci /tmp/hostapd-owe
	cp $T/fixtures/base/config/* /etc/config/
	cp $T/fixtures/$FX/config/* /etc/config/
	ln -sfn $T/fixtures/$FX /fixture
	: > /var/run/config.md5
	uci set ffwizard.settings.owe="$1"
	uci set ffwizard.radio0.vap="$2"
	uci commit ffwizard
	[ "$3" = 1 ] && touch /tmp/hostapd-owe
	ffwizard > /tmp/ffwizard.log 2>&1 || { cat /tmp/ffwizard.log; fail=1; }
}
w() { uci -q get "wireless.$1"; }

echo "# OWE on, hostapd with OWE: both radios"
run 1 1 1
check "vap ifname" "$(w wifinet0_vap.ifname)" "vap0"
check "vap points to owe" "$(w wifinet0_vap.owe_transition_ifname)" "vapowe0"
check "vap stays open" "$(w wifinet0_vap.encryption)" ""
check "owe iface" "$(w wifinet0_vapowe.mode) $(w wifinet0_vapowe.network) $(w wifinet0_vapowe.device)" "ap vap radio0"
check "owe encryption" "$(w wifinet0_vapowe.encryption) $(w wifinet0_vapowe.ieee80211w) $(w wifinet0_vapowe.hidden)" "owe 2 1"
check "owe ifname" "$(w wifinet0_vapowe.ifname)" "vapowe0"
check "owe points to vap" "$(w wifinet0_vapowe.owe_transition_ifname)" "vap0"
check "owe ssid" "$(w wifinet0_vapowe.ssid)" "$(w wifinet0_vap.ssid) OWE"
check "radio1 owe pair" "$(w wifinet1_vap.ifname) $(w wifinet1_vapowe.ifname) $(w wifinet1_vapowe.owe_transition_ifname)" "vap1 vapowe1 vap1"

echo "# long SSID is cut to 32 characters"
uci set ffwizard.radio0.ap_ssid='weimarnetz.de | 0123456789abcdef'
uci commit ffwizard
ffwizard > /tmp/ffwizard.log 2>&1 || { cat /tmp/ffwizard.log; fail=1; }
check "owe ssid cut" "$(w wifinet0_vapowe.ssid)" "weimarnetz.de | 0123456789ab OWE"

echo "# the OWE ssid is never taken as ap_ssid"
uci delete ffwizard.radio0.ap_ssid
uci set wireless.wifinet0_vap.ssid=OpenWrt
uci commit
ffwizard > /tmp/ffwizard.log 2>&1 || { cat /tmp/ffwizard.log; fail=1; }
check "ap_ssid" "$(uci -q get ffwizard.radio0.ap_ssid)" ""

echo "# hostapd without OWE (wpad-mesh-*)"
run 1 1 0
check "no owe iface" "$(w wifinet0_vapowe)" ""
check "vap without owe" "$(w wifinet0_vap.ifname)$(w wifinet0_vap.owe_transition_ifname)" ""
check "logged per radio" "$(grep -c 'OWE not supported' /tmp/ffwizard.log)" "2"

echo "# vap off on radio0"
run 1 0 1
check "no owe iface on radio0" "$(w wifinet0_vapowe)" ""
check "owe iface on radio1" "$(w wifinet1_vapowe.encryption)" "owe"

echo "# OWE off (default)"
run 0 1 1
check "no owe iface" "$(w wifinet0_vapowe)" ""
check "vap without owe" "$(w wifinet0_vap.ifname)$(w wifinet0_vap.owe_transition_ifname)" ""

exit $fail
