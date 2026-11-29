// weimarnetz.http - minimal HTTP(S) client on top of libuclient
//
//   let http = require('weimarnetz.http');
//   let res = http.request('PUT', 'https://example.org/x', {
//           body: '{"a":1}',
//           headers: { 'Content-Type': 'application/json' },
//           timeout: 10000
//   });
//   // => { status: 200, body: '...' }  or  { status: 0, body: '', error: '...' }
//
// The call blocks until the response is complete or the timeout hits. It
// runs its own uloop, so do not use it from inside a running uloop (e.g. an
// rpcd ucode plugin); exec plugins and CLI scripts are fine.
// Redirects are not followed, the 3xx response is returned as is.
//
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

	// connect() blocks; without this it waits for libuclient's default of 30s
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

	// overall limit for the whole response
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

// Like request(), additionally parses the body: res.data is the decoded JSON,
// or null for an empty or non-JSON body.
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
