// ffwizard module: wifi devices and ifaces (11s, vap with optional OWE, roaming), network interfaces, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { popen, access } from 'fs';

let ipsystem = require('weimarnetz.ipsystem');

const RANDOM_SSID_PREFIX = 'random setup wn ssid';
const LEGACY_RATES = '12000 18000 24000 36000 48000 54000';
const VAP = 'vap';
const ROAM = 'roam';
const HOSTAPD = '/usr/sbin/hostapd';
const OWE_SUFFIX = ' OWE';

// the ubus CLI instead of the ubus module, so the tests can stub it
function ubus_call(object, method, args) {
	let cmd = `ubus call ${object} ${method}`;
	if (args != null)
		cmd += ` '${args}'`;
	let p = popen(`${cmd} 2>/dev/null`);
	if (!p)
		return null;
	let out = p.read('all');
	p.close();
	try {
		return json(out);
	}
	catch (e) {
		return null;
	}
}

function command_output(cmd) {
	let p = popen(cmd);
	if (!p)
		return '';
	let out = p.read('all');
	p.close();
	return out ?? '';
}

function is_ac_radio(radio) {
	let phy = ubus_call('iwinfo', 'phyname', `{ "section":"${radio}" }`)?.phyname;
	let info = ubus_call('iwinfo', 'info', `{ "device":"${phy}"}`);
	return type(info?.hwmodes) == 'array' && ('ac' in info.hwmodes);
}

// leading digits like awk, 0 otherwise
function num(s) {
	return int(match(s ?? '', /^[0-9]+/)?.[0] ?? 0);
}

// only older builds: from 25.12 on the driver defaults are used
function need_legacy_wifi_rates() {
	let version = ubus_call('system', 'board')?.release?.version;
	if (!length(version))
		return true;
	let v = split(version, '.');
	return num(v[0]) * 1000 + num(v[1]) < 25012;
}

// OpenWrt's hostapd answers "hostapd -v<feature>" with exit code 0 if built in;
// wpad-mesh-* has no OWE, wpad-* (full) and wpad-basic-* have it
function has_owe() {
	return access(HOSTAPD) && system(`${HOSTAPD} -vowe >/dev/null 2>&1`) == 0;
}

function ensure_wifi_section(c, device) {
	c.set('ffwizard', device, 'wifi');
}

// keep a custom AP ssid in ffwizard before the wifi ifaces are deleted
function preserve_ssid(c, s) {
	let device = s.device;
	if (!length(device) || length(c.get('ffwizard', device, 'ap_ssid')))
		return;
	let network = type(s.network) == 'array' ? join(' ', s.network) : s.network;
	if (s.mode != 'ap' || network == ROAM || s.encryption == 'owe')
		return;
	ensure_wifi_section(c, device);
	let ssid = s.ssid;
	if (!length(ssid) || ssid == 'OpenWrt' || index(ssid, RANDOM_SSID_PREFIX) == 0)
		return;
	c.set('ffwizard', device, 'ap_ssid', ssid);
}

function configure_roaming(c, s) {
	let device = s.device;
	if (!length(device) || length(c.get('ffwizard', device, 'roaming')))
		return;
	ensure_wifi_section(c, device);
	c.set('ffwizard', device, 'roaming', '1');
}

function section_names(c, config, type) {
	let names = [];
	c.foreach(config, type, (s) => { push(names, s['.name']); });
	return names;
}

// "wifi config" only adds radios that are missing in the committed config,
// so the devices are deleted and committed before
function redetect_wifi(ctx) {
	let c = ctx.cursor;
	for (let n in section_names(c, 'wireless', 'wifi-device'))
		c.delete('wireless', n);
	c.commit('wireless');
	system('wifi config');
	c.unload('wireless');
}

// uci_set with an empty value deletes the option
function set(c, config, sec, opt, val) {
	if (length(val))
		c.set(config, sec, opt, val);
	else
		c.delete(config, sec, opt);
}

function setup_ip(ctx, cfg, ipaddr) {
	let c = ctx.cursor;
	if (c.get('network', cfg) == null)
		c.set('network', cfg, 'interface');
	let net = ipsystem.cidr(ipaddr);
	if (net) {
		c.set('network', cfg, 'ipaddr', net.ip);
		c.set('network', cfg, 'netmask', net.netmask);
	}
	if (c.get('network', cfg, 'type') != null)
		c.delete('network', cfg, 'type');
	c.set('network', cfg, 'proto', 'static');
	ctx.log(`${cfg}: ${ipaddr ?? ''}`);
}

function setup_bridge(ctx, cfg, ipaddr) {
	let c = ctx.cursor;
	setup_ip(ctx, cfg, ipaddr);
	if (cfg == ROAM)
		c.set('network', cfg, 'macaddr', '02:ff:ff:ff:23:42');
	c.set('network', cfg, 'type', 'bridge');
}

function setup_ether(ctx, s) {
	if (s.enabled != '1' || !length(s.device) || s.device == 'none')
		return;
	let ipaddr = ctx.nets?.[s.device];
	if (!length(ipaddr)) {
		ctx.log(`ERR ${s['.name']} - missing ip`);
		return;
	}
	setup_ip(ctx, s['.name'], ipaddr);
}

function add_iface(c, name, opts) {
	c.set('wireless', name, 'wifi-iface');
	for (let k, v in opts)
		set(c, 'wireless', name, k, v);
}

function setup_wifi(ctx, s) {
	let c = ctx.cursor;
	let cfg = s['.name'];
	let idx = int(s.idx ?? -1);
	if (s.enabled != '1' || type(idx) != 'int' || idx < 0)
		return;

	let device = `radio${idx}`;
	let profile = ctx.profile;
	let band = c.get('wireless', device, 'band') ?? c.get('wireless', device, 'hwmode');
	let channel, htmode;

	if (band == '5g' || match(band, /^11a/)) {
		channel = profile.channel5ghz || '104';
		htmode = is_ac_radio(device) ? 'VHT20' : 'HT20';
	}
	else if (band == '2g' || band == '11g') {
		channel = profile.channel2ghz || '5';
		htmode = 'HT20';
	}
	else {
		ctx.log(`ERR unknown band: ${band ?? ''}`);
	}

	set(c, 'wireless', device, 'htmode', htmode);
	set(c, 'wireless', device, 'channel', channel);
	c.set('wireless', device, 'disabled', '0');
	c.set('wireless', device, 'country', 'DE');
	if (need_legacy_wifi_rates())
		for (let o in [ 'supported_rates', 'basic_rate' ]) {
			let l = c.get('wireless', device, o);
			c.set('wireless', device, o, [ ...(type(l) == 'array' ? l : (l != null ? [ l ] : [])), LEGACY_RATES ]);
		}

	if (s.olsr_mesh == '1') {
		ctx.log(`${cfg}: 11s`);
		let network = `${cfg}_11s`;
		let ssid = sprintf(profile.mesh_ssid ?? '', ctx.nodenumber, channel ?? '');
		add_iface(c, `wifinet${idx}_11s`, {
			device,
			encryption: 'none',
			mode: 'mesh',
			ssid: substr(replace(ssid, /mesh/g, '11s'), 0, 32),
			mesh_id: 'freifunk',
			mesh_fwding: '0',
			network,
			mcast_rate: '12000',
		});
		setup_ip(ctx, network, ctx.nets?.[`${device}_11s`]);
	}

	let vap = s.vap == '1';
	if (vap && index(command_output(`iw phy${idx} info`), 'interface combinations are not supported') >= 0) {
		vap = false;
		ctx.log(`${cfg}: virtual ap not supported`);
	}
	if (vap) {
		ctx.log(`${cfg}: virtual ap supported`);
		let ap_ssid = c.get('ffwizard', device, 'ap_ssid');
		if (!length(ap_ssid))
			ap_ssid = substr(sprintf(profile.ap_ssid ?? '', ctx.nodenumber), 0, 32);
		if (ctx.random)
			ap_ssid = `${RANDOM_SSID_PREFIX} ${ctx.nodenumber}`;
		// per node, for all radios: the same ssid with and without OWE
		// would depend on the band a client picks
		let owe = c.get('ffwizard', 'settings', 'owe') == '1';
		if (owe && !has_owe()) {
			owe = false;
			ctx.log(`${cfg}: OWE not supported by hostapd, needs wpad-mbedtls or similar`);
		}
		// transition mode: open AP for all clients, hidden OWE AP that capable
		// clients switch to; both point to each other by ifname
		add_iface(c, `wifinet${idx}_vap`, {
			device,
			mode: 'ap',
			network: VAP,
			ssid: ap_ssid,
			ifname: owe ? `vap${idx}` : null,
			owe_transition_ifname: owe ? `vapowe${idx}` : null,
		});
		if (owe) {
			ctx.log(`${cfg}: OWE transition mode`);
			add_iface(c, `wifinet${idx}_vapowe`, {
				device,
				mode: 'ap',
				network: VAP,
				ssid: substr(ap_ssid, 0, 32 - length(OWE_SUFFIX)) + OWE_SUFFIX,
				encryption: 'owe',
				ieee80211w: '2',
				hidden: '1',
				ifname: `vapowe${idx}`,
				owe_transition_ifname: `vap${idx}`,
			});
		}
		setup_bridge(ctx, VAP, ctx.nets?.wifi);
	}

	if (s.roaming == '1') {
		ctx.log(`${cfg}: roaming ap enabled`);
		add_iface(c, `wifinet${idx}_roaming`, {
			device,
			mode: 'ap',
			isolate: '1',
			network: ROAM,
			ssid: profile.ssid,
			max_inactivity: '5',
			max_listen_interval: '128',
		});
		setup_bridge(ctx, ROAM, ctx.nets?.roaming_block);
	}
}

function process(ctx) {
	let c = ctx.cursor;

	c.foreach('wireless', 'wifi-iface', (s) => preserve_ssid(c, s));
	c.foreach('wireless', 'wifi-iface', (s) => configure_roaming(c, s));

	redetect_wifi(ctx);
	for (let n in section_names(c, 'wireless', 'wifi-iface'))
		c.delete('wireless', n);

	// leftovers of older firmwares
	for (let n in section_names(c, 'network', 'interface'))
		if (match(n, /^(intercity.*|wlan|wlanadhoc|wlanRADIO.*)$/))
			c.delete('network', n);

	c.foreach('ffwizard', 'ether', (s) => setup_ether(ctx, s));
	c.foreach('ffwizard', 'wifi', (s) => setup_wifi(ctx, s));

	return true;
}

return { process };
