#!/bin/sh
# golden test: runs the old shell engine (tests/old) and the new ucode engine on
# the same fixtures and compares the resulting configs, see README.md
# runs inside an OpenWrt rootfs container, see tests/run.sh

REPO=/repo
PKG=$REPO/utils/weimarnetz-ffwizard
T=$PKG/tests
OUT=/out
EXTERNAL="$REPO/net/weimarnetz-fastd/root/usr/lib/ffwizard.d/*.sh
	$REPO/utils/weimarnetz-metrics-exporter/root/usr/lib/ffwizard.d/*.sh"
CONFIGS="system network wireless dhcp olsrd ffwizard fastd prometheus-node-exporter-ucode"

mkdir -p $OUT /stubs /var/run /var/lock /tmp/hosts /etc/rc.d
cp $T/stubs/* /stubs/
for s in olsrd olsrd6 cron fastd; do cp $T/stubs/initscript /etc/init.d/$s; done
export PATH=/stubs:$PATH
for p in jsoninfo.so.1.1 txtinfo.so.1.1 nameservice.so.0.4 dyn_gw.so.0.5 watchdog.so.0.1 arprefresh.so.0.1; do
	touch /usr/lib/olsrd_$p
done

reset_state() {
	rm -rf /etc/config/* /tmp/.uci /fixture /etc/hosts.ff
	rm -f /etc/rc.d/*
	cp $T/fixtures/base/config/* /etc/config/
	cp $T/fixtures/$1/config/* /etc/config/
	# optional: services that are enabled before the run
	for s in $(cat $T/fixtures/$1/enabled-services 2>/dev/null); do
		ln -sf ../init.d/$s /etc/rc.d/S65$s
	done
	ln -s $T/fixtures/$1 /fixture
	printf 'kernel.panic=3\n' > /etc/sysctl.conf
	printf '00  /var/run/config.check/ffwizard\n11  /var/run/config.check/network\n' > /var/run/config.md5
	: > /tmp/stub.log
}

install_engine() {
	rm -rf /usr/lib/ffwizard.d /usr/share/ucode/weimarnetz /usr/lib/weimarnetz /usr/sbin/ffwizard
	mkdir -p /usr/lib/ffwizard.d /usr/share/ucode/weimarnetz /usr/lib/weimarnetz
	if [ "$1" = old ]; then
		cp $T/old/ffwizard /usr/sbin/ffwizard
		cp $T/old/ffwizard.d/* /usr/lib/ffwizard.d/
		cp $T/old/ipsystem.sh /usr/lib/weimarnetz/
	else
		cp $PKG/files/usr/sbin/ffwizard /usr/sbin/ffwizard
		cp -r $PKG/files/usr/share/ucode/weimarnetz/* /usr/share/ucode/weimarnetz/
		cp $PKG/files/usr/lib/weimarnetz/* /usr/lib/weimarnetz/
		cp $PKG/files/usr/lib/ffwizard.d/* /usr/lib/ffwizard.d/
	fi
	cp $EXTERNAL /usr/lib/ffwizard.d/
	chmod +x /usr/sbin/ffwizard
}

snapshot() {
	for c in $CONFIGS; do
		echo "### uci $c"; uci -q export $c
	done
	for f in /etc/hosts.ff /etc/sysctl.conf /var/run/config.md5; do
		echo "### $f"; cat $f 2>/dev/null
	done
	# sorted: ucode modules call services after the commit, the shell modules did it in between
	echo "### /tmp/stub.log (sorted)"; sort /tmp/stub.log
	echo "### /etc/rc.d"; ls /etc/rc.d
}

for fx in $(ls $T/fixtures | grep -v -e base -e urandom); do
	for e in old new; do
		reset_state $fx
		install_engine $e
		/usr/sbin/ffwizard > $OUT/$fx.$e-log 2>&1
		echo "exit $?" >> $OUT/$fx.$e-log
		snapshot > $OUT/$fx.$e
	done
done
# tests/run.sh compares the .old and .new files
