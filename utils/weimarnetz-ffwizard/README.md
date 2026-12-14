# weimarnetz-ffwizard

## registrator

Gets and keeps the nodenumber (Knotennummer) of a router from the
[registrator server](https://github.com/weimarnetz/registrator). The router
identifies itself by the MAC address of its LAN device (WAN if there is no LAN).

| File | Purpose |
|---|---|
| `/usr/share/ucode/weimarnetz/registrator.uc` | logic |
| `/usr/sbin/registrator` | CLI, cron runs `registrator heartbeat` hourly |
| `/usr/libexec/rpcd/registrator` | ubus object `registrator` (rpcd exec plugin) |

Configuration:

- `freifunk.community.registrator`: server URL, default `https://reg.weimarnetz.de`
- `ffwizard.settings.ipschema`: network on the server, default `ffweimar`
- `ffwizard.settings.nodenumber`: local nodenumber, `-1` after installation

### Commands

The CLI and ubus offer the same commands:

| Command | What it does |
|---|---|
| `status` | Asks the server which nodenumber belongs to this MAC. |
| `heartbeat` | Keeps the registration alive and fixes the local nodenumber (see below). |
| `register` | Gets the number the server has for this MAC, or the next free one, and stores it. |
| `given_number <n>` | Registers number `n` (2–1000) for this MAC and stores it. ubus takes `{"nodenumber": n}`. `heartbeat <n>` is an alias kept for compatibility. |

Every command returns the same JSON object. LuCI, owm and luci-app-owm read it,
so the format must stay as it is:

```json
{ "success": true, "code": 200, "message": "…", "nodenumber": 42 }
```

`nodenumber` is `-1` if there is none. The CLI exits with 1 if `success` is false.

### Heartbeat

1. Look up the MAC on the server. If the server cannot be reached, nothing changes.
2. If the server knows the MAC, its number wins. A different local number is overwritten.
   Then send a heartbeat (PUT) for that number.
3. If the server does not know the MAC and the local number is valid, claim the local
   number again with a PUT.
4. If that number belongs to another router now (401), or there is no valid local
   number, register a new one with a POST.

After the local nodenumber changes, `reload_config` makes ffwizard apply it.

### Server API

Paths are below `<server>/<ipschema>/`. The responses below were read from
`RegistratorController.kt`:

| Request | Response |
|---|---|
| `GET knotenByMac?mac=M` | 200 with the node, or 404 with an empty body |
| `POST knoten?mac=M` | 201 for a new node, or 303 with the existing node if M is already registered |
| `PUT knoten/N?mac=M` | 201 if N was free and M was unknown<br>200 if N belongs to M<br>401 if N belongs to another MAC (`result` is that node)<br>401 if M is registered with another number (`result` is null)<br>500 with an empty body if N is out of range (2–1000) |

The node is in `result`, its number in `result.number`. The server does not
check a password, and it does not expire entries: `lease-days` is never applied.

## weimarnetz.http

A small blocking HTTP(S) client on top of libuclient (`ucode-mod-uclient`).
The registrator and owm use it.

```js
let http = require('weimarnetz.http');

let res = http.request('PUT', url, {
	body: '{"a":1}',                                  // optional
	headers: { 'Content-Type': 'application/json' },  // optional
	user_agent: 'owm',                                // default 'weimarnetz'
	timeout: 10000,                                   // ms, default 15000
	ca_file: '/etc/ssl/certs/ca-certificates.crt'     // default
});
// { status: 200, body: '…' } or { status: 0, body: '', error: '…' }

let r = http.request_json('GET', url);  // also sets r.data: the parsed JSON, or null
```

- HTTPS needs `ca-bundle` and a `libustream-*` package. Certificates are verified.
- Redirects are not followed, the 3xx response is returned as it is.
- The timeout applies to connect (via `set_timeout`, otherwise libuclient blocks for
  30s) and to the whole request.
- Each call runs its own uloop, so it does not work inside a running uloop, for
  example in an rpcd ucode plugin. That is why the registrator is an rpcd exec plugin.

## ffwizard

`/usr/sbin/ffwizard` applies the ffwizard config to the system. procd runs it
on every change of `/etc/config/ffwizard` (`/etc/init.d/ffwizard reload`).

1. Marks the current ffwizard config as seen in `/var/run/config.md5`, so the
   `reload_config` at the end does not start ffwizard a second time.
2. Without a valid nodenumber it stores a temporary random one (1001–1019).
3. Runs the ucode modules in `/usr/share/ucode/weimarnetz/ffwizard/*.uc` in
   order, also those of other packages. All changes go into one uci cursor. If
   a module fails, everything is reverted and ffwizard stops with exit code 1,
   without touching anything else.
   Otherwise all changes are committed, and then each module's `services()` runs.
   One exception: `20_network` commits `wireless` early, because `wifi config`
   only sees the committed file.
4. Calls `ubus call uci reload_config`.

A ucode module looks like this:

```js
'use strict';

return {
	// stage uci changes; return false or die() to revert everything
	process: (ctx) => {
		ctx.cursor.set('system', '@system[0]', 'zonename', 'Europe/Berlin');
		return true;
	},
	// optional: start/stop services after the commit
	services: (ctx) => {},
};
```

`ctx` has:

| Key | Content |
|---|---|
| `cursor` | the shared uci cursor |
| `log(msg)` | logs to syslog and stderr with tag `ffwizard` |
| `nodenumber` | int |
| `random` | true if the nodenumber is a temporary random one |
| `nets` | `ipsystem.node2nets(nodenumber)`, null if out of range |
| `nets6` | `ipsystem.node2nets6(nodenumber, profile.ula_prefix)`, null if out of range or no `ula_prefix` |
| `community` | `freifunk.community.name`, default `Weimar` |
| `profile` | the `profile` section of `profile_<community>` |

Modules in this package:

| Module | What it does |
|---|---|
| `10_system` | hostname (only if it is `OpenWrt`, `LEDE`, empty or a random one: `ff<community>-<nr>`, e.g. `ffWeimar-42`), timezone, location; services: sysctl panic settings, cron |
| `20_network` | wifi: keeps a custom AP ssid (`ap_ssid`) and sets `roaming` in ffwizard, re-detects the radios with `wifi config`, replaces all wifi-ifaces. Per enabled wifi section: channel and htmode from the profile, 11s mesh iface (`<section>_11s`), `vap` and `roam` APs with bridge interfaces. Static IPs for ether sections. Removes old interfaces (`intercity*`, `wlan`, `wlanadhoc`, `wlanRADIO*`) OWE: with `ffwizard.settings.owe` set to `1`, the `vap` of every radio gets a hidden OWE twin in transition mode (`wifinet<idx>_vapowe`, ssid `<ap ssid> OWE` cut to 32 bytes, `ieee80211w 2`, ifnames `vap<idx>`/`vapowe<idx>` linked by `owe_transition_ifname`). Only if `hostapd -vowe` says OWE is built in (`wpad-mbedtls`, not `wpad-mesh-mbedtls`), otherwise it is logged and skipped. `roam` stays open |
| `30_olsrd` | olsrd for IPv4: interfaces for enabled ether/wifi sections with `olsr_mesh`, HNA for the node network and custom `hna4` sections, base settings, all plugins found in `/usr/lib`. Without any mesh the olsrd config is left alone. Services: enable/restart or stop/disable olsrd, olsrd6 always off |
| `35_babel` | babeld for IPv6 inside the mesh, only if `/etc/init.d/babeld` exists and the profile has `ula_prefix` (see `docs/babel.md`). Replaces all `general`, `interface` and `filter` sections of `/etc/config/babeld` (own additions go into `/etc/babeld.conf`): ether and wifi sections with `olsr_mesh` by device name, the 11s wifi-iface gets the fixed ifname `mesh<idx>` for that. Announces only the own /60 and accepts only routes from the /48, no default route. Network: `babel_node` (node address on `lo`) and the route6 `babel_unreachable` for the /60, both removed again without babeld. Firewall untouched. Services: enables babeld, then `reload` if it runs, else `restart` (not via `reload_config`, which skips configs that are new since its last run, as right after installing babeld) |
| `60_dhcp` | dnsmasq (DNS servers, `.olsr` domain, olsr hosts if any enabled ether/wifi meshes), odhcpd not as main DHCP, DHCP pools for ether sections, `vap` and `roam`, none on `wan`; services: `/etc/hosts.ff` |

Modules from other packages:

| Module | Package | What it does |
|---|---|---|
| `40_fastd` | `weimarnetz-fastd-config` | fastd instance `vpn` and peer `server` (key and remotes from the `vpn` section `fastd` of the profile, else of ffwizard), network interface `fastd`, olsrd interface `fastd`; services: `generate_key`, fastd stays disabled (started by hotplug on wan) |
| `40_metrics` | `weimarnetz-metrics-exporter` | node exporter listens on `*` if `ffwizard.prometheus.expose_to_public` is `1`, else on `loopback` |

The shell modules in `/usr/lib/ffwizard.d/` are gone; files left there are ignored.

## weimarnetz.ipsystem

Derives all networks of a node from its nodenumber (2–1020, `10.63.x.y`).

```js
let ipsystem = require('weimarnetz.ipsystem');

let nets = ipsystem.node2nets(16);   // null if out of range
// { node_net: '10.63.16.1/26', wifi: '10.63.16.1/27', lan: '10.63.16.33/28',
//   radio0_mesh: '10.63.16.48/32', radio1_mesh: …, radio0_11s: …, radio1_11s: …,
//   vpn_ip: '10.63.16.62/16', roaming_block: '100.64.0.1/10',
//   roaming_net: '100.65.14.0/24', roaming_gw: '100.64.0.1',
//   roaming_dhcp_offset: 69119 }

ipsystem.cidr('10.63.16.33/28');
// { ip, prefix: 28, netmask, network, broadcast, size: 16 }, replaces ipcalc.sh
```

Nodes above 255 continue in the next /26 of the fourth octet (256 → `10.63.1.65/26`).
Every node gets its own /24 for roaming DHCP, starting at `100.65.0.0/24` for node 2.

IPv6 (for Babel, see `docs/babel.md`): every node gets a /60 from the
community's ULA /48 (option `ula_prefix` in the profile), with the nodenumber
as three hex nibbles.

```js
ipsystem.node2nets6(52, 'fd12:3456:789a::/48');   // null if out of range or no ULA /48
// { ula_net6: 'fd12:3456:789a::/48', node_net6: 'fd12:3456:789a:340::/60',
//   wifi6: 'fd12:3456:789a:340::/64', lan6: 'fd12:3456:789a:341::/64',
//   node_ip6: 'fd12:3456:789a:34f::1/128' }
```

## Tests

`tests/run.sh <test> [image...]` runs a test in OpenWrt rootfs containers
(Docker), by default 24.10 and 25.12. It exits with 1 if a test fails.

```sh
sh utils/weimarnetz-ffwizard/tests/run.sh engine.sh
sh utils/weimarnetz-ffwizard/tests/run.sh ipsystem.sh openwrt/rootfs:x86-64-25.12.0
```

The workflow `.github/workflows/ffwizard-tests.yml` runs all tests on both
releases for pushes and pull requests that touch ffwizard or the ffwizard
modules of fastd and metrics. If a test fails, `tests/out/` is uploaded as an
artifact. `tests/old/` holds the shell versions that the ucode ports are compared
with, including `40-fastd.sh` and `40-metrics.sh` from the other packages. Intended behaviour changes are applied there too, marked with `# changed:`.

| Test | What it checks |
|---|---|
| `ipsystem.sh` | `node2nets` against the old shell code for all nodenumbers and invalid input, `cidr` against `ipcalc.sh`, `node2nets6` examples, invalid input and unique /60s |
| `engine.sh` | golden test: old shell engine and new engine on the same `fixtures/`, then compares the configs (`uci export`), `/etc/hosts.ff`, `sysctl.conf`, `config.md5`, `/etc/rc.d` and the calls of the stubs |
| `modules.sh` | module loader: commit and services on success, revert and nothing else on failure |
| `babel.sh` | `35_babel` with the real babeld package (needs network): uci config, the file the package's init script generates from it, babeld accepts it, cleanup after removing babeld |
| `owe.sh` | OWE in `20_network` with a hostapd stub: transition pair, SSID length, OWE ssid never becomes `ap_ssid`, no OWE without hostapd support, with `vap` off or by default |

For `engine.sh`, `stubs/` replaces ubus (iwinfo, board), `wifi config`, `iw`,
`sysctl` and the init scripts. Each fixture can provide `wifi-detect` (uci batch
for `wifi config`), `hwmodes.phyN`, `iw.phyN` and `enabled-services` (init scripts enabled before the run). The stub calls are compared sorted, because ucode modules start services after the commit. `run.sh` writes the results to
`tests/out/` and shows a diff if old and new differ.
