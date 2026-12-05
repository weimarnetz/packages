#!/bin/sh 
# shellcheck disable=SC2039

. /lib/functions/network.sh

# changed: only if enabled, stop on an unknown service prints "Command failed: Not found"
if ls /etc/rc.d/S*olsrd6 >/dev/null 2>&1; then
	/etc/init.d/olsrd6 stop
	/etc/init.d/olsrd6 disable
fi

