// ffwizard module: where the prometheus node exporter listens, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

function process(ctx) {
	let c = ctx.cursor;
	let public = c.get('ffwizard', 'prometheus', 'expose_to_public') == '1';

	ctx.log(public ? 'exposing metrics to public' : 'exposing metrics locally only');
	c.set('prometheus-node-exporter-ucode', 'main', 'listen_interface', public ? '*' : 'loopback');
	return true;
}

return { process };
