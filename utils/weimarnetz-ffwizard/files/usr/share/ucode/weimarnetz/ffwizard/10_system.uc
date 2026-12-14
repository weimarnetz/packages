// ffwizard module: hostname, timezone, location, sysctl, cron, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

import { open, popen, readfile, writefile } from 'fs';

const DEFAULT_NAMES = [ '', 'LEDE', 'OpenWrt' ];
const SYSCTL_CONF = '/etc/sysctl.conf';

function random_alnum(n) {
	let f = open('/dev/urandom'), s = '';
	while (length(s) < n)
		s += replace(f.read(64), /[^A-Za-z0-9]/g, '');
	f.close();
	return substr(s, 0, n);
}

function process(ctx) {
	let c = ctx.cursor;
	let settings = c.get_all('ffwizard', 'settings') ?? {};
	let hostname = settings.hostname ?? 'OpenWrt';

	c.foreach('system', 'system', (s) => {
		let sec = s['.name'];

		if (hostname in DEFAULT_NAMES) {
			hostname = s.hostname ?? hostname;
			ctx.log(`No custom hostname! Using ${hostname}`);
		}
		let was_random = match(hostname, /^ff.*-[0-9]{4}-random-[a-zA-Z0-9]{4}/);

		if (hostname in DEFAULT_NAMES || was_random) {
			hostname = `ff${ctx.community}-${ctx.nodenumber}`;
			if (ctx.random)
				hostname += `-random-${random_alnum(4)}`;
		}
		else {
			ctx.log(`Using ${hostname}`);
		}
		c.set('system', sec, 'hostname', hostname);

		c.set('system', sec, 'zonename', 'Europe/Berlin');
		c.set('system', sec, 'timezone', 'CET-1CEST,M3.5.0,M10.5.0/3');

		for (let o in [ 'location', 'latitude', 'longitude' ])
			if (length(settings[o]))
				c.set('system', sec, o, settings[o]);
	});
	return true;
}

function setup_sysctl() {
	let mem = int(match(readfile('/proc/meminfo') ?? '', /MemTotal:\s+([0-9]+)/)?.[1] ?? 0);
	let p = popen('sysctl -n vm.min_free_kbytes');
	let min_free = trim(p.read('all'));
	p.close();
	if (mem < 32768)
		min_free = '128';

	let conf = split(readfile(SYSCTL_CONF) ?? '', '\n');
	for (let entry in [
		'vm.panic_on_oom=1',
		'kernel.panic_on_oops=1',
		'kernel.panic_on_warn=0',
		'kernel.panic_on_rcu_stall=1',
		'kernel.panic=10',
		`vm.min_free_kbytes=${min_free}`,
	]) {
		system(`sysctl -w '${entry}' >/dev/null`);
		if (!(entry in conf)) {
			writefile(SYSCTL_CONF, (readfile(SYSCTL_CONF) ?? '') + entry + '\n');
			push(conf, entry);
		}
	}
	system('sysctl -qp 2>/dev/null');
}

function services(ctx) {
	setup_sysctl();
	system('/etc/init.d/cron enable');
	system('/etc/init.d/cron start');
}

return { process, services };
