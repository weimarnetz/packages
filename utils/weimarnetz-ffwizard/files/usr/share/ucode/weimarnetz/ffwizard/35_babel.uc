// ffwizard module: babeld for IPv6 inside the mesh (ULA only), only if babeld
// is installed, see README.md and docs/babel.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { access, glob } from 'fs';
import * as ubus from 'ubus';

const INITSCRIPT = '/etc/init.d/babeld';
// network sections owned by this module, removed again without babeld
const NODE_IFACE = 'babel_node';
const UNREACHABLE = 'babel_unreachable';

let babel_enabled = false;

function add(c, type, opts) {
	let sec = c.add('babeld', type);
	for (let k, v in opts)
		c.set('babeld', sec, k, v);
	return sec;
}

function remove_all(c, type) {
	let names = [];
	c.foreach('babeld', type, (s) => { push(names, s['.name']); });
	for (let n in names)
		c.delete('babeld', n);
}

function remove_network(c) {
	for (let n in [ NODE_IFACE, UNREACHABLE ])
		if (c.get('network', n) != null)
			c.delete('network', n);
}

// babeld resolves logical names only once at start, wifi comes up later. So
// it gets device names, which it picks up whenever they appear.
function mesh_interfaces(ctx) {
	let c = ctx.cursor;
	let ifaces = [];

	c.foreach('ffwizard', 'ether', (s) => {
		if (s.enabled != '1' || s.olsr_mesh != '1')
			return;
		let name = s['.name'];
		let dev = c.get('network', name, 'device') ?? c.get('network', name, 'ifname') ?? name;
		push(ifaces, { ifname: dev, type: 'wired' });
	});

	c.foreach('ffwizard', 'wifi', (s) => {
		if (s.enabled != '1' || s.olsr_mesh != '1' || s.idx == null || s.idx == '-1')
			return;
		// 20_network has just created this wifi-iface without an ifname
		let iface = `wifinet${s.idx}_11s`;
		if (c.get('wireless', iface) == null)
			return;
		let dev = `mesh${s.idx}`;
		c.set('wireless', iface, 'ifname', dev);
		push(ifaces, { ifname: dev, type: 'wireless' });
	});

	return ifaces;
}

function process(ctx) {
	let c = ctx.cursor;
	let nets = ctx.nets6;

	babel_enabled = false;

	if (!access(INITSCRIPT)) {
		remove_network(c);
		return true;
	}
	if (!nets) {
		ctx.log('babel: no ula_prefix in the profile, leaving babeld alone');
		remove_network(c);
		return true;
	}

	// node address and the unreachable route for the own /60, which babeld announces
	c.set('network', NODE_IFACE, 'interface');
	c.set('network', NODE_IFACE, 'proto', 'static');
	c.set('network', NODE_IFACE, 'device', 'lo');
	c.set('network', NODE_IFACE, 'ip6addr', nets.node_ip6);

	c.set('network', UNREACHABLE, 'route6');
	c.set('network', UNREACHABLE, 'interface', NODE_IFACE);
	c.set('network', UNREACHABLE, 'type', 'unreachable');
	c.set('network', UNREACHABLE, 'target', nets.node_net6);

	// babeld: our sections only, own additions belong into /etc/babeld.conf
	for (let t in [ 'general', 'interface', 'filter' ])
		remove_all(c, t);

	add(c, 'general', { ipv6_subtrees: 'true', ubus_bindings: 'true' });

	for (let i in mesh_interfaces(ctx))
		add(c, 'interface', i);

	// first match wins
	add(c, 'filter', { type: 'redistribute', ip: nets.node_net6, eq: '60', action: 'allow' });
	add(c, 'filter', { type: 'redistribute', local: 'true', action: 'deny' });
	add(c, 'filter', { type: 'redistribute', action: 'deny' });
	add(c, 'filter', { type: 'in', ip: '::/0', eq: '0', action: 'deny' });
	add(c, 'filter', { type: 'in', ip: nets.ula_net6, ge: '48', action: 'allow' });
	add(c, 'filter', { type: 'in', action: 'deny' });

	ctx.log(`babel: ${nets.node_net6}`);
	babel_enabled = true;
	return true;
}

function running() {
	let conn = ubus.connect();
	if (!conn)
		return false;
	let list = conn.call('service', 'list', { name: 'babeld' });
	conn.disconnect();
	for (let n, i in list?.babeld?.instances ?? {})
		if (i.running)
			return true;
	return false;
}

function services(ctx) {
	if (!babel_enabled)
		return;
	if (!length(glob('/etc/rc.d/S*babeld') ?? []))
		system(`${INITSCRIPT} enable`);
	// not via reload_config: it ignores configs that are new since its last
	// run, as /etc/config/babeld right after installing babeld. reload
	// restarts babeld only if the generated config changed; restart also
	// gets it out of procd's crash loop (the package starts it without interfaces).
	system(`${INITSCRIPT} ${running() ? 'reload' : 'restart'}`);
}

return { process, services };
