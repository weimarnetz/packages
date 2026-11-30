import { cursor } from 'uci';

let ctx = cursor();

const fw = ubus.call("wnfirmware", "description");
let firmware = fw.description;

let client_count = 0;
const show_client_count = ctx.get("ffwizard", "prometheus", "enable_client_count");
if (show_client_count == 1) {
    const dnsmasq = ubus.call("dnsmasq", "metrics");
    client_count = dnsmasq.leases_allocated_4 - dnsmasq.leases_pruned_4;
}

// olsrinfo may be missing (neither luci-app-olsr nor weimarnetz-olsrinfo)
function olsr_table(t) {
	const r = ubus.call("olsrinfo", "getjsondata", {otable: t, v4_port: 9090, v6_port: 9090});
	return (r?.jsonreq4 ? json(r.jsonreq4)?.[t] : null) || [];
}
const olsr_link_number = length(olsr_table("links"));
const is_gateway = length(filter(olsr_table("hna"), x => x.destination == "0.0.0.0" && x.validityTime == 0)) != 0;

const node = ctx.get_first("ffwizard", "node", "nodenumber") || "unknown";
const hostname = ctx.get_first("system", "system", "hostname") || "unknown";
const profile = ctx.get("freifunk", "community", "name") || "unknown";
const community = ctx.get_first("profile_" + profile, "community", "name") || "unknown";

const lat = ctx.get_first("ffwizard", "node", "latitude") || 0;
const lon = ctx.get_first("ffwizard", "node", "longitude") || 0;

gauge("weimarnetz_info")({
	hostname:	hostname,
        firmware:       firmware,
        lat:            lat,
        lon:            lon,
        node:           node,
        profile:        profile,
        community:      community,
}, 1);
gauge("weimarnetz_dhcp_clients")({hostname: hostname}, client_count);
gauge("weimarnetz_olsr_links")({hostname: hostname}, olsr_link_number);
gauge("weimarnetz_provides_internet")({hostname: hostname}, is_gateway ?? 1 ?? 0);
