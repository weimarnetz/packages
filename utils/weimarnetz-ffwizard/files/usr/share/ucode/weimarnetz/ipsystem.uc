// weimarnetz.ipsystem - nodenumber to networks, IPv4 helpers, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

const DEFAULTS = {
	city: 63,
	network: 10,
	range_start: 2,
	range_end: 1020,
};

const ROAMING_BLOCK = '100.64.0.1/10';
const ROAMING_GW = '100.64.0.1';

function ip2int(ip) {
	let a = iptoarr(ip);
	if (length(a) != 4)
		return null;
	return ((a[0] << 24) | (a[1] << 16) | (a[2] << 8) | a[3]) & 0xffffffff;
}

function int2ip(n) {
	return arrtoip([ (n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255 ]);
}

function prefix_to_mask(prefix) {
	return prefix == 0 ? 0 : (0xffffffff << (32 - prefix)) & 0xffffffff;
}

// "10.63.2.1/26" -> { ip, prefix, netmask, network, broadcast, size }
// like ipcalc.sh, a missing prefix means /32
function cidr(s) {
	if (type(s) != 'string')
		return null;

	let m = match(s, /^([0-9.]+)(\/([0-9]+))?$/);
	if (!m)
		return null;

	let ip = ip2int(m[1]);
	let prefix = m[3] != null ? int(m[3]) : 32;
	if (ip == null || prefix < 0 || prefix > 32)
		return null;

	let mask = prefix_to_mask(prefix);
	let net = ip & mask;

	return {
		ip: int2ip(ip),
		prefix,
		netmask: int2ip(mask),
		network: int2ip(net),
		broadcast: int2ip(net | (~mask & 0xffffffff)),
		size: 1 << (32 - prefix),
	};
}

// each node has its own /24 in 100.65.0.0 upwards, unique in the whole network
function roaming_net(nodenumber) {
	let k = nodenumber - 2;
	return sprintf('100.%d.%d.0/24', 65 + (k >> 8), k & 255);
}

// all networks of a node; null if the nodenumber is out of range
function node2nets(nodenumber, opts) {
	let o = { ...DEFAULTS, ...(opts ?? {}) };
	let nr = int(nodenumber);

	if (type(nr) != 'int' || nr < o.range_start || nr > o.range_end)
		return null;

	// 1..255 per third octet, four blocks of /26 in the fourth
	let n = nr, s = 0;
	if (nr > 765)      { n = nr - 765; s = 192; }
	else if (nr > 510) { n = nr - 510; s = 128; }
	else if (nr > 255) { n = nr - 255; s = 64;  }

	let base = `${o.network}.${o.city}.${n}.`;
	let ip = (off, prefix) => `${base}${s + off}/${prefix}`;
	let roaming = roaming_net(nr);

	return {
		node_net:    ip(1, 26),
		wifi:        ip(1, 27),
		lan:         ip(33, 28),
		radio0_mesh: ip(48, 32),
		radio1_mesh: ip(49, 32),
		radio0_11s:  ip(50, 32),
		radio1_11s:  ip(51, 32),
		vpn_ip:      ip(62, 16),
		roaming_block: ROAMING_BLOCK,
		roaming_net:   roaming,
		roaming_gw:    ROAMING_GW,
		roaming_dhcp_offset: ip2int(split(roaming, '/')[0]) - ip2int(ROAMING_GW),
	};
}

// "fdxx:xxxx:xxxx::/48" -> its first 6 bytes; null unless a ULA /48
function ula48(s) {
	let m = match(type(s) == 'string' ? s : '', /^([0-9a-fA-F:]+)(\/48)?$/);
	let a = m ? iptoarr(m[1]) : null;
	if (length(a) != 16 || a[0] != 0xfd)
		return null;
	for (let i = 6; i < 16; i++)
		if (a[i])
			return null;
	return slice(a, 0, 6);
}

// IPv6 networks of a node: an /60 per node in the community's ULA /48, the
// nodenumber as three hex nibbles, see docs/babel.md; null if out of range or
// without a valid ULA prefix
function node2nets6(nodenumber, ula_prefix, opts) {
	let o = { ...DEFAULTS, ...(opts ?? {}) };
	let nr = int(nodenumber);
	let base = ula48(ula_prefix);

	if (!base || type(nr) != 'int' || nr < o.range_start || nr > o.range_end || nr > 0xfff)
		return null;

	let net = (s, suffix) => {
		let v = (nr << 4) | s;
		return arrtoip([ ...base, v >> 8, v & 255, 0, 0, 0, 0, 0, 0, 0, suffix ]);
	};

	return {
		ula_net6:  `${arrtoip([ ...base, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ])}/48`,
		node_net6: `${net(0, 0)}/60`,
		wifi6:     `${net(0, 0)}/64`,
		lan6:      `${net(1, 0)}/64`,
		node_ip6:  `${net(15, 1)}/128`,
	};
}

return {
	node2nets,
	node2nets6,
	cidr,
	ip2int,
	int2ip,
	prefix_to_mask,
};
