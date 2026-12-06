#!/bin/sh
# compares weimarnetz.ipsystem with the old shell implementation (tests/old),
# runs inside an OpenWrt rootfs container, see tests/run.sh
PKG=/repo/utils/weimarnetz-ffwizard
fail=0

mkdir -p /usr/share/ucode/weimarnetz
cp $PKG/files/usr/share/ucode/weimarnetz/ipsystem.uc /usr/share/ucode/weimarnetz/

old() { ( . $PKG/tests/old/ipsystem.sh; node2nets_json "$1" ) 2>/dev/null; }
# same output format as the old function, roaming_dhcp_offset was a string there
new() {
	ucode -e 'let n = require("weimarnetz.ipsystem").node2nets(ARGV[0]);
		if (!n) exit(1);
		n.roaming_dhcp_offset = "" + n.roaming_dhcp_offset;
		printf("%J\n", n);' -- "$1"
}

out=/tmp/ipsystem.cmp
: > $out
for n in -1 0 1 abc "" $(seq 2 1020) 1021 1100; do
	o=$(old "$n"); orc=$?
	w=$(new "$n"); wrc=$?
	printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$orc" "${o:-null}" "$wrc" "${w:-null}" >> $out
done

ucode -e '
	import { open } from "fs";
	let f = open(ARGV[0]), line, bad = 0, total = 0;
	while ((line = f.read("line")) != null && length(line)) {
		let c = split(rtrim(line, "\n"), "\t");
		let o = json(c[2]), w = json(c[4]);
		total++;
		if (c[1] != c[3] || sprintf("%J", o) != sprintf("%J", w)) {
			if (bad++ < 10)
				printf("node2nets %s: old rc=%s %J / new rc=%s %J\n", c[0], c[1], o, c[3], w);
		}
	}
	printf("node2nets: %d cases, %d differ\n", total, bad);
	exit(bad ? 1 : 0);
' $out || fail=1

# cidr() against ipcalc.sh
for c in 10.63.2.1/26 10.63.2.33/28 10.63.255.254/27 10.63.4.62/16 10.63.4.48/32 \
	100.64.0.1/10 100.65.0.0/24 0.0.0.0/0 255.255.255.255/32 192.168.1.1/24; do
	# ipcalc.sh leaves BROADCAST unset for /31 and /32
	exp=$(eval "$(ipcalc.sh "$c")"; echo "$IP $NETMASK $NETWORK ${BROADCAST:+$BROADCAST }$PREFIX")
	got=$(ucode -e 'let c = require("weimarnetz.ipsystem").cidr(ARGV[0]);
		print(join(" ", [ c.ip, c.netmask, c.network, ...(c.prefix < 31 ? [ c.broadcast ] : []), c.prefix ]))' "$c")
	[ "$exp" = "$got" ] || { echo "cidr $c: ipcalc '$exp' / ucode '$got'"; fail=1; }
done
[ $fail = 0 ] && echo "cidr: ok"

exit $fail
