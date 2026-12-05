// ffwizard module: olsrd (IPv4) interfaces, HNA, plugins; olsrd6 stays off, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { glob, basename } from 'fs';

let ipsystem = require('weimarnetz.ipsystem');

const PLUGIN_GLOB = '/usr/lib/olsrd_*so*';

const BASE = {
	IpVersion: '4',
	AllowNoInt: 'yes',
	NatThreshold: '0.75',
	LinkQualityAlgorithm: 'etx_ffeth',
	LinkQualityLevel: '2',
	LinkQualityFishEye: '1',
	Willingness: '7',
	MprCoverage: '7',
	FIBMetric: 'flat',
	TcRedundancy: '2',
};

const INTERFACE_DEFAULTS = {
	MidValidityTime: '500.0',
	TcInterval: '2.0',
	HnaValidityTime: '125.0',
	HelloValidityTime: '125.0',
	TcValidityTime: '500.0',
	Ip4Broadcast: '255.255.255.255',
	MidInterval: '25.0',
	HelloInterval: '3.0',
	HnaInterval: '10.0',
};

// matched in this order against the library name
const PLUGINS = [
	[ 'json', { accept: '127.0.0.1', port: '9090', ignore: '0' } ],
	[ 'dyn_gw', { CheckInterval: '1000', PingInterval: '5', Ping: [ '1.1.1.1', '8.8.8.8', '8.8.4.4' ] } ],
	[ 'arprefresh', {} ],
	[ 'txtinfo', { accept: '127.0.0.1', port: '2006', ignore: '0' } ],
	[ 'watchdog', { file: '/var/run/olsrd.watchdog.ipv4', interval: '5', ignore: '0' } ],
	[ 'nameservice', {
		services_file: '/var/etc/services.olsr.ipv4',
		latlon_file: '/var/run/latlon.ipv4',
		hosts_file: '/tmp/hosts/olsr.ipv4',
		suffix: '.olsr',
		ignore: '0',
	} ],
];

let olsr_enabled = false;

function add(c, type, opts) {
	let sec = c.add('olsrd', type);
	for (let k, v in opts)
		c.set('olsrd', sec, k, v);
	return sec;
}

function remove_all(c, type) {
	let names = [];
	c.foreach('olsrd', type, (s) => { push(names, s['.name']); });
	for (let n in names)
		c.delete('olsrd', n);
}

function plugin_options(ctx, library) {
	for (let p in PLUGINS) {
		if (index(library, p[0]) < 0)
			continue;
		let opts = { ...p[1] };
		if (p[0] == 'nameservice') {
			let services = ctx.cursor.get('ffwizard', 'olsr', 'service');
			if (services)
				opts.service = type(services) == 'array' ? services : [ services ];
		}
		return opts;
	}
	return { ignore: '1' };
}

function process(ctx) {
	let c = ctx.cursor;

	for (let t in [ 'InterfaceDefaults', 'Interface', 'Hna4', 'LoadPlugin' ])
		remove_all(c, t);

	olsr_enabled = false;

	c.foreach('ffwizard', 'ether', (s) => {
		if (s.enabled != '1' || s.olsr_mesh != '1')
			return;
		add(c, 'Interface', { interface: s['.name'], ignore: '0', Mode: 'ether' });
		olsr_enabled = true;
	});

	c.foreach('ffwizard', 'wifi', (s) => {
		if (s.enabled != '1' || s.olsr_mesh != '1' || s.idx == null || s.idx == '-1')
			return;
		add(c, 'Interface', { interface: `radio${s.idx}_11s`, ignore: '0', Mode: 'mesh' });
		olsr_enabled = true;
	});

	let net = ipsystem.cidr(ctx.nets?.node_net);
	if (net)
		add(c, 'Hna4', { netmask: net.netmask, netaddr: net.network });

	c.foreach('ffwizard', 'hna4', (s) => {
		if (s.netaddr == null || s.netmask == null)
			return;
		ctx.log(`custom hna config for ${s.netaddr}/${s.netmask}`);
		add(c, 'Hna4', { netaddr: s.netaddr, netmask: s.netmask });
	});

	// without olsr interfaces the olsrd config stays as it is
	if (!olsr_enabled) {
		c.revert('olsrd');
		return true;
	}

	c.foreach('olsrd', 'olsrd', (s) => {
		for (let k, v in BASE)
			c.set('olsrd', s['.name'], k, v);
		c.delete('olsrd', s['.name'], 'MainIp');
	});

	add(c, 'InterfaceDefaults', INTERFACE_DEFAULTS);

	for (let file in sort(glob(PLUGIN_GLOB) ?? [])) {
		let library = split(basename(file), '.')[0];
		add(c, 'LoadPlugin', { library, ...plugin_options(ctx, library) });
	}

	return true;
}

function enabled(name) {
	return length(glob(`/etc/rc.d/S*${name}`) ?? []) > 0;
}

function services(ctx) {
	let active = enabled('olsrd');

	if (olsr_enabled && !active) {
		system('/etc/init.d/olsrd enable');
		system('/etc/init.d/olsrd restart');
	}
	else if (!olsr_enabled && active) {
		system('/etc/init.d/olsrd stop');
		system('/etc/init.d/olsrd disable');
	}

	// stop on a service procd does not know prints "Command failed: Not found"
	if (enabled('olsrd6')) {
		system('/etc/init.d/olsrd6 stop');
		system('/etc/init.d/olsrd6 disable');
	}
}

return { process, services };
