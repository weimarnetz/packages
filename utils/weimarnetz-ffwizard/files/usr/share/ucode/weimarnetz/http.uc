// weimarnetz.http - blocking HTTP(S) client on libuclient, see README.md
// SPDX-License-Identifier: GPL-2.0-only

'use strict';

let uloop = require('uloop');
let uclient = require('uclient');

const DEFAULT_TIMEOUT_MS = 15000;
const DEFAULT_USER_AGENT = 'weimarnetz';
const CA_BUNDLE = '/etc/ssl/certs/ca-certificates.crt';

function request(method, url, opts) {
	opts ??= {};

	let res = { status: 0, body: '' };
	let uc;

	uloop.init();
	uc = uclient.new(url, null, {
		header_done: () => { res.status = uc.status()?.status ?? 0; },
		data_read: () => {
			let d;
			while (length(d = uc.read()) > 0)
				res.body += d;
		},
		data_eof: () => uloop.end(),
		error: (cb, code) => {
			res.error = `connection error ${code}`;
			uloop.end();
		}
	});
	if (!uc)
		return { ...res, error: 'invalid URL' };

	let timeout = opts.timeout ?? DEFAULT_TIMEOUT_MS;

	// connect() blocks, by default for 30s
	uc.set_timeout(timeout);

	if (match(url, /^https:/) &&
	    !uc.ssl_init({ ca_files: [ opts.ca_file ?? CA_BUNDLE ], verify: true })) {
		uc.free();
		return { ...res, error: 'cannot initialize TLS (is libustream-* installed?)' };
	}

	let headers = { 'User-Agent': opts.user_agent ?? DEFAULT_USER_AGENT };
	for (let k, v in opts.headers)
		headers[k] = v;

	let req = { headers };
	if (opts.body != null)
		req.post_data = opts.body;

	let timer = uloop.timer(timeout, () => {
		res.error = 'timeout';
		uloop.end();
	});

	if (!uc.connect())
		res.error = 'cannot connect';
	else if (!uc.request(method, req))
		res.error = 'cannot send request';
	else
		uloop.run();

	timer.cancel();
	uc.free();
	return res;
}

// like request(), plus res.data: parsed JSON body or null
function request_json(method, url, opts) {
	let res = request(method, url, opts);
	res.data = null;
	if (length(trim(res.body))) {
		try {
			res.data = json(res.body);
		}
		catch (e) {
			res.data = null;
		}
	}
	return res;
}

return { request, request_json };
