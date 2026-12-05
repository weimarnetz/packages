// ffwizard module: fastd VPN (config, network interface, olsrd interface), see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { access, popen, readfile, writefile } from 'fs';

const NAME = 'fastd';     // network and olsrd interface, peer section in profile/ffwizard
const NET = 'vpn';        // fastd instance
const PEER = 'server';

function names(c, config, type) {
	let l = [];
	c.foreach(config, type, (s) => { push(l, s['.name']); });
	return l;
}

function as_list(v) {
	return type(v) == 'array' ? v : (v != null ? [ v ] : []);
}

function use_l2tp(c) {
	if (c.get('ffwizard', 'fastd', 'offload_l2tp') != '1')
		return false;
	let kernel = trim(readfile('/proc/sys/kernel/osrelease') ?? '');
	return access(`/lib/modules/${kernel}/l2tp_eth.ko`);
}

function setup_olsr(ctx) {
	let c = ctx.cursor;
	for (let n in names(c, 'olsrd', 'Interface'))
		if (c.get('olsrd', n, 'interface') == NAME)
			c.delete('olsrd', n);

	let sec = c.add('olsrd', 'Interface');
	c.set('olsrd', sec, 'interface', NAME);
	c.set('olsrd', sec, 'ignore', '0');
	c.set('olsrd', sec, 'Mode', 'ether');
}

function setup_network(ctx) {
	let c = ctx.cursor;
	ctx.log(`configure network ${NAME} for fastd`);
	c.delete('network', NAME);
	c.delete('network', 'tap0');   // old name
	c.set('network', NAME, 'interface');
	c.set('network', NAME, 'proto', 'static');
	c.set('network', NAME, 'auto', '0');
	c.set('network', NAME, 'device', use_l2tp(c) ? 'l2tpeth0' : 'tap0');
}

function setup_fastd(ctx, secret) {
	let c = ctx.cursor;
	c.delete('fastd', NET);
	c.delete('fastd', PEER);

	let vpn_ip = ctx.nets?.vpn_ip;
	ctx.log(`vpn ip is ${vpn_ip ?? ''}`);
	if (!length(vpn_ip)) {
		ctx.log('ERR missing vpn ip');
		return;
	}

	let l2tp = use_l2tp(c);
	c.set('fastd', NET, 'fastd');
	for (let k, v in {
		enabled: '1',
		syslog_level: 'debug',
		method: [ l2tp ? 'null@l2tp' : 'null' ],
		offload_l2tp: l2tp ? '1' : '0',
		mode: 'multitap',
		bind: [ '0.0.0.0:10000' ],
		mtu: '1280',
		forward: '0',
		persist_interface: '0',
	})
		c.set('fastd', NET, k, v);
	if (length(secret))
		c.set('fastd', NET, 'secret', secret);
	c.set('fastd', NET, 'on_up', '/lib/netifd/fastd-up $INTERFACE');
	c.set('fastd', NET, 'on_establish', `/lib/netifd/fastd-establish $INTERFACE ${vpn_ip} $PEER_ADDRESS`);
	c.set('fastd', NET, 'on_down', '/lib/netifd/fastd-down $INTERFACE');

	c.set('fastd', PEER, 'peer');
	c.set('fastd', PEER, 'enabled', '1');
	c.set('fastd', PEER, 'net', NET);
}

// the vpn section 'fastd' of the profile, or of ffwizard as fallback
function add_peers(ctx, config) {
	let c = ctx.cursor;
	let s = c.get_all(config, NAME);
	if (s?.['.type'] != 'vpn')
		return;
	if (!length(s.pubkey) || !length(s.url)) {
		ctx.log(`WARN no vpn peers in ${config} found`);
		return;
	}
	c.set('fastd', PEER, 'key', s.pubkey);
	if (type(s.url) == 'array')
		c.set('fastd', PEER, 'remote', [ ...as_list(c.get('fastd', PEER, 'remote')), ...s.url ]);
}

function process(ctx) {
	let c = ctx.cursor;

	setup_olsr(ctx);

	// the fastd package ships no config
	if (!access('/etc/config/fastd'))
		writefile('/etc/config/fastd', '');

	let secret = c.get('fastd', NET, 'secret');
	for (let t in [ 'fastd', 'peer', 'peer_group' ])
		for (let n in names(c, 'fastd', t)) {
			ctx.log(`disable ${n} in fastd config`);
			c.set('fastd', n, 'enabled', '0');
		}

	setup_network(ctx);
	setup_fastd(ctx, secret);

	add_peers(ctx, `profile_${ctx.community}`);
	if (!length(c.get('fastd', PEER, 'key'))) {
		ctx.log('no community server, using default');
		add_peers(ctx, 'ffwizard');
	}
	return true;
}

// generate_key needs the committed config; it prints the public key
function services(ctx) {
	let p = popen('/etc/init.d/fastd generate_key vpn');
	let key = trim(p?.read('all') ?? '');
	p?.close();
	if (length(key))
		ctx.log(`fastd public key: ${key}`);
	system('/etc/init.d/fastd disable');
}

return { process, services };
