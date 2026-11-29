// weimarnetz.registrator - client for the Weimarnetz registrator
// (https://github.com/weimarnetz/registrator), which hands out the
// nodenumber for a router's MAC address.
//
// Every function returns the object that the ubus object "registrator"
// has always returned (LuCI, owm and luci-app-owm read it):
//   { success: bool, code: int, message: string, nodenumber: int }
// nodenumber is -1 if there is none.
//
// Server behaviour (RegistratorController.kt):
//   GET  knotenByMac?mac=M  200 + node | 404, empty body
//   POST knoten?mac=M       201 new node | 303 + node already registered for M
//   PUT  knoten/N?mac=M     201 N was free and M unknown | 200 N belongs to M
//                           401 N belongs to another MAC (result = that node)
//                               or M is registered with another number (result = null)
//                           500, empty body, if N is out of range
//
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

let http = require('weimarnetz.http');
let uci = require('uci').cursor();
let bus = require('ubus').connect();

const DEFAULT_SERVER = 'https://reg.weimarnetz.de';
const DEFAULT_NETWORK = 'ffweimar';
const MIN_NODENUMBER = 2;
const MAX_NODENUMBER = 1000;
const TIMEOUT_MS = 15000;

const MSG_CONNECT = "There's a problem connecting to the registrator server, please ask weimarnetz for help";

function log(prio, msg) {
	system(['logger', '-t', 'registrator', '-p', prio, msg]);
}

function result(success, code, message, nodenumber) {
	return {
		success: !!success,
		code: code ?? 500,
		message: message,
		nodenumber: nodenumber ?? -1
	};
}

function valid_nodenumber(n) {
	return type(n) == 'int' && n >= MIN_NODENUMBER && n <= MAX_NODENUMBER;
}

function local_nodenumber() {
	let n = int(uci.get('ffwizard', 'settings', 'nodenumber') ?? -1);
	return type(n) == 'int' ? n : -1;
}

function store_nodenumber(n) {
	if (!uci.set('ffwizard', 'settings', 'nodenumber', '' + n) ||
	    !uci.commit('ffwizard')) {
		log('err', `could not store nodenumber ${n}: ${uci.error()}`);
		return false;
	}
	system('/sbin/reload_config');
	log('notice', `set new nodenumber to ${n}`);
	return true;
}

function get_mac() {
	let dev = uci.get('network', 'lan', 'device') ?? uci.get('network', 'wan', 'device');
	if (!dev)
		return null;

	let mac = bus?.call('network.device', 'status', { name: dev })?.macaddr;
	return match(mac, /^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/) ? mac : null;
}

function base_url() {
	let server = uci.get('freifunk', 'community', 'registrator') ?? '';
	if (!length(server))
		server = DEFAULT_SERVER;
	if (!match(server, /^https?:\/\//))
		server = 'https://' + server;
	server = rtrim(server, '/');

	let network = uci.get('ffwizard', 'settings', 'ipschema') ?? '';
	if (!match(network, /^[A-Za-z0-9_-]+$/))
		network = DEFAULT_NETWORK;

	return `${server}/${network}`;
}

// -> { status, data, error }; data is the JSON body or null
function call(method, path) {
	let res = http.request_json(method, `${base_url()}/${path}`, {
		user_agent: 'registrator',
		timeout: TIMEOUT_MS
	});
	if (res.error)
		log('err', `${method} ${path} failed: ${res.error}`);
	return res;
}

function number_of(res) {
	let n = res.data?.result?.number;
	return valid_nodenumber(n) ? n : null;
}

// --- server calls ------------------------------------------------------

// -> { state: 'found', number } | { state: 'unknown' } | { state: 'error', code }
function lookup(mac) {
	let res = call('GET', `knotenByMac?mac=${mac}`);
	if (res.error)
		return { state: 'error', code: 500 };
	if (res.status == 200 && number_of(res))
		return { state: 'found', number: number_of(res) };
	if (res.status == 404)
		return { state: 'unknown' };
	return { state: 'error', code: res.status };
}

function put(mac, n) {
	let res = call('PUT', `knoten/${n}?mac=${mac}`);
	if (res.error)
		return result(false, 500, MSG_CONNECT);

	if (res.status == 200 || res.status == 201) {
		log('notice', `heartbeat for nodenumber ${n} (mac ${mac}) sent, status ${res.status}`);
		return result(true, res.status, `Registrator: ${n} found for mac ${mac} and/or successfully updated`, n);
	}
	if (res.status == 401) {
		let owner = res.data?.result;
		let msg = owner
			? `Registrator: nodenumber ${n} is registered for another router`
			: `Registrator: mac address ${mac} is already registered with another nodenumber`;
		log('warn', msg);
		return result(false, 401, msg);
	}

	log('warn', `failed to update nodenumber ${n} for mac ${mac}, status ${res.status}`);
	return result(false, res.status, `Registrator: Failed to update/register node with mac address ${mac}`);
}

// --- public API --------------------------------------------------------

function status() {
	let mac = get_mac();
	if (!mac)
		return result(false, 500, 'Registrator: could not determine the mac address of this router');

	let l = lookup(mac);
	if (l.state == 'found') {
		log('notice', `found mac ${mac} with number ${l.number}`);
		return result(true, 200, `Registrator: found mac ${mac} with number ${l.number}`, l.number);
	}
	if (l.state == 'unknown') {
		log('warn', `could not find mac ${mac}`);
		return result(false, 404, `Registrator: could not find mac address ${mac}`);
	}
	log('err', 'could not connect to the registrator service');
	return result(false, l.code, MSG_CONNECT);
}

// Get the next free nodenumber, or the one the server already has for this MAC.
function register() {
	let mac = get_mac();
	if (!mac)
		return result(false, 500, 'Registrator: could not determine the mac address of this router');

	let res = call('POST', `knoten?mac=${mac}`);
	if (res.error)
		return result(false, 500, MSG_CONNECT);

	let n = number_of(res);
	if (n && (res.status == 200 || res.status == 201 || res.status == 303)) {
		if (n != local_nodenumber() && !store_nodenumber(n))
			return result(false, 500, `Registrator: got nodenumber ${n}, but could not store it`, n);
		let msg = res.status == 201
			? `Registrator: nodenumber ${n} successfully created for mac address ${mac}`
			: `Registrator: ${n} found for mac ${mac} and/or successfully updated`;
		log('notice', msg);
		return result(true, res.status, msg, n);
	}

	log('warn', `failed to register mac ${mac}, status ${res.status}`);
	return result(false, res.status || 500, `Registrator: Failed to update/register node with mac address ${mac}`);
}

// Called hourly by cron. Keeps the server entry alive and makes sure the
// local nodenumber matches the server.
function heartbeat() {
	let mac = get_mac();
	if (!mac)
		return result(false, 500, 'Registrator: could not determine the mac address of this router');

	let local = local_nodenumber();
	let l = lookup(mac);

	// server down or broken: never touch the local configuration
	if (l.state == 'error') {
		log('err', 'could not connect to the registrator service');
		return result(false, l.code, MSG_CONNECT);
	}

	// the server knows this router: its number wins
	if (l.state == 'found') {
		if (l.number != local) {
			log('notice', `server has nodenumber ${l.number} for mac ${mac}, local is ${local}, adopting it`);
			if (!store_nodenumber(l.number))
				return result(false, 500, `Registrator: could not store nodenumber ${l.number}`, l.number);
		}
		return put(mac, l.number);
	}

	// unknown MAC: claim the local number again, or get a new one
	if (valid_nodenumber(local)) {
		let r = put(mac, local);
		if (r.code != 401)
			return r;
		log('warn', `nodenumber ${local} is taken by another router, registering a new one`);
	}
	return register();
}

// Register this router with a number chosen by the user and store it.
function given_number(n) {
	n = int(n);
	if (!valid_nodenumber(n))
		return result(false, 400, `Registrator: the nodenumber must be between ${MIN_NODENUMBER} and ${MAX_NODENUMBER}`);

	let mac = get_mac();
	if (!mac)
		return result(false, 500, 'Registrator: could not determine the mac address of this router');

	let r = put(mac, n);
	if (r.success && n != local_nodenumber() && !store_nodenumber(n))
		return result(false, 500, `Registrator: registered nodenumber ${n}, but could not store it`, n);
	return r;
}

return { status, register, heartbeat, given_number };
