#!/bin/sh
# shell wrapper around weimarnetz.ipsystem, see README.md

# kept for scripts that source this file to get jshn
. /usr/share/libubox/jshn.sh

# print the networks of a node as JSON, return 1 if the nodenumber is out of range
node2nets_json()
{
	ucode -e '
		let n = require("weimarnetz.ipsystem").node2nets(ARGV[0]);
		if (!n) exit(1);
		n.roaming_dhcp_offset = "" + n.roaming_dhcp_offset;
		printf("%J\n", n);
	' "$1"
}
# vim: set filetype=sh ai noet ts=4 sw=4 sts=4 :
