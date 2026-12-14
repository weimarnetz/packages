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

# node2nets6(): examples, invalid input, all nodenumbers unique and inside the /48
ucode -e '
	let ips = require("weimarnetz.ipsystem"), bad = 0;
	let ula = "fd12:3456:789a::/48";
	let check = (name, got, exp) => {
		if (sprintf("%J", got) != sprintf("%J", exp)) {
			printf("node2nets6 %s: got %J, expected %J\n", name, got, exp);
			bad++;
		}
	};

	check("52", ips.node2nets6(52, ula), {
		ula_net6:  "fd12:3456:789a::/48",
		node_net6: "fd12:3456:789a:340::/60",
		wifi6:     "fd12:3456:789a:340::/64",
		lan6:      "fd12:3456:789a:341::/64",
		node_ip6:  "fd12:3456:789a:34f::1/128",
	});
	check("1020", ips.node2nets6(1020, ula)?.node_net6, "fd12:3456:789a:3fc0::/60");
	check("no /48", ips.node2nets6(2, "fd12:3456:789a::")?.lan6, "fd12:3456:789a:21::/64");
	check("short", ips.node2nets6(2, "fd10:63::/48"), {
		ula_net6:  "fd10:63::/48",
		node_net6: "fd10:63:0:20::/60",
		wifi6:     "fd10:63:0:20::/64",
		lan6:      "fd10:63:0:21::/64",
		node_ip6:  "fd10:63:0:2f::1/128",
	});

	for (let c in [ [ 1, ula ], [ 1021, ula ], [ "abc", ula ], [ 2, null ], [ 2, "" ],
			[ 2, "fd12:3456:789a::/56" ], [ 2, "fd12:3456:789a:1::/48" ],
			[ 2, "2001:db8:1::/48" ], [ 2, "10.63.0.0/16" ] ])
		check(`${c[0]} ${c[1]}`, ips.node2nets6(c[0], c[1]), null);

	let seen = {};
	for (let n = 2; n <= 1020; n++) {
		let net = ips.node2nets6(n, ula).node_net6;
		if (seen[net] || substr(net, 0, 15) != "fd12:3456:789a:") {
			printf("node2nets6 %d: %s not unique or outside the /48\n", n, net);
			bad++;
		}
		seen[net] = true;
	}

	printf("node2nets6: %s\n", bad ? `${bad} failed` : "ok");
	exit(bad ? 1 : 0);
' || fail=1

exit $fail
