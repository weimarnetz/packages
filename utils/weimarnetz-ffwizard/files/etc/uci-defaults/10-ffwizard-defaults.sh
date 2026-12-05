#!/bin/sh 

. /lib/functions.sh 

uci -m import ffwizard < /dev/null
uci_add ffwizard node "settings"

uci_set ffwizard settings ipschema "$(uci_get ffwizard settings ipschema 'ffweimar')"
uci_set ffwizard settings restrict "$(uci_get ffwizard settings restrict '1')"
uci_set ffwizard settings block_wan_port "$(uci_get ffwizard settings block_wan_port '0')"
# no longer used
uci_remove ffwizard settings blockWanPort
uci_remove ffwizard settings ipv6
uci_remove ffwizard settings ipv6prefix
uci_remove ffwizard settings roaming
uci_remove ffwizard settings legacy
uci_commit ffwizard

# vim: set filetype=sh ai noet ts=4 sw=4 sts=4 :
