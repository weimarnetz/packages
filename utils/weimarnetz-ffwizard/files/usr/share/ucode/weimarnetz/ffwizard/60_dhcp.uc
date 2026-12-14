// ffwizard module: dnsmasq, odhcpd, DHCP for ether/vap/roam, /etc/hosts.ff, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { readfile, writefile } from 'fs';

let ipsystem = require('weimarnetz.ipsystem');

const DNS_SERVERS = [
	'5.1.66.255',     // https://ffmuc.net/wiki/doku.php?id=knb:dohdot
	'5.9.164.112',    // https://digitalcourage.de/support/zensurfreier-dns-server
	'185.150.99.255', // https://ffmuc.net/wiki/doku.php?id=knb:dohdot
];
const HOSTS_FF = '/etc/hosts.ff';
const VAP = 'vap';
const ROAM = 'roam';
const WAN = 'wan';

function enabled(s) {
	return s.enabled == '1';
}

// true if any enabled ether or wifi section meshes with olsr
function olsr_mesh(c) {
	let mesh = false;
	for (let type in [ 'ether', 'wifi' ])
		c.foreach('ffwizard', type, (s) => {
			if (enabled(s) && s.olsr_mesh == '1')
				mesh = true;
		});
	return mesh;
}

function setup_dnsmasq(c, mesh) {
	c.foreach('dhcp', 'dnsmasq', (s) => {
		let sec = s['.name'];
		c.set('dhcp', sec, 'local', '/olsr/');
		c.set('dhcp', sec, 'domain', 'olsr');
		c.set('dhcp', sec, 'allservers', '1');
		c.delete('dhcp', sec, 'server');
		c.set('dhcp', sec, 'server', DNS_SERVERS);
		if (mesh) {
			c.delete('dhcp', sec, 'addnhosts');
			c.set('dhcp', sec, 'addnhosts', [ '/tmp/hosts/olsr.ipv4', HOSTS_FF ]);
		}
	});
}

// recreates the section, so it ends up at the end of the config like before
function new_pool(ctx, name, opts) {
	let c = ctx.cursor;
	c.delete('dhcp', name);
	c.set('dhcp', name, 'dhcp');
	c.set('dhcp', name, 'interface', name);
	c.set('dhcp', name, 'ignore', '0');
	for (let k in [ 'start', 'limit' ])
		if (opts[k] != null)
			c.set('dhcp', name, k, '' + opts[k]);
	c.set('dhcp', name, 'leasetime', opts.leasetime);

	let options = [ '119,olsr,lan,p2p' ];
	if (length(ctx.profile.captive))
		push(options, `114,${ctx.profile.captive}`);
	c.set('dhcp', name, 'dhcp_option', options);
	c.set('dhcp', name, 'domain', [ 'olsr', 'lan', 'p2p' ]);
}

function setup_pool(ctx, name, cidr) {
	let net = ipsystem.cidr(cidr);
	new_pool(ctx, name, {
		start: net ? 1 : null,
		limit: net ? net.size - 2 : null,
		leasetime: '15m',
	});
}

function setup_roaming(ctx) {
	new_pool(ctx, ROAM, {
		start: ctx.nets?.roaming_dhcp_offset,
		limit: 254,
		leasetime: '6h',
	});
}

function process(ctx) {
	let c = ctx.cursor;

	setup_dnsmasq(c, olsr_mesh(c));

	c.foreach('dhcp', 'odhcpd', (s) => {
		c.set('dhcp', s['.name'], 'maindhcp', '0');
	});

	c.foreach('ffwizard', 'ether', (s) => {
		if (enabled(s))
			setup_pool(ctx, s['.name'], ctx.nets?.[s['.name']]);
	});

	c.foreach('ffwizard', 'wifi', (s) => {
		if (!enabled(s))
			return;
		c.delete('dhcp', VAP);
		if (ctx.nets) {
			ctx.log(`Setup ${s['.name']} with ${ctx.nets.wifi}`);
			setup_pool(ctx, VAP, ctx.nets.wifi);
		}
		setup_roaming(ctx);
	});

	c.set('dhcp', WAN, 'ignore', '1');
	c.set('dhcp', WAN, 'dhcpv6', 'disabled');
	c.set('dhcp', WAN, 'ra', 'disabled');

	return true;
}

// names for the node's own addresses, served by dnsmasq via addnhosts
function services(ctx) {
	let n = ctx.nets ?? {};
	let ip = (k) => split(n[k] ?? '', '/')[0];
	let host = trim(readfile('/proc/sys/kernel/hostname') ?? '');
	let lines = [];

	for (let h in [ 'internet', 'kiste', 'router', 'mutti', 'frei.funk' ])
		push(lines, `${ip('lan')} ${h}`);
	push(lines,
		`${ip('radio0_mesh')} mesh0.${host}.olsr`,
		`${ip('radio1_mesh')} mesh1.${host}.olsr`,
		`${ip('radio0_11s')} 11s.${host}.olsr`,
		`${ip('radio1_11s')} 11s.${host}.olsr`,
		`${ip('vpn_ip')} vpn.${host}.olsr`,
		`${ip('wifi')} vap.${host}.olsr`,
		`${ip('roaming_gw')} roam.${host}.olsr`);

	writefile(HOSTS_FF, join('\n', lines) + '\n');
}

return { process, services };
