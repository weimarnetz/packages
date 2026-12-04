#!/bin/sh
# checks the module loader of the ucode engine with dummy modules:
# commit + services on success, revert and nothing else on failure
# runs inside an OpenWrt rootfs container, see tests/run.sh

PKG=/repo/utils/weimarnetz-ffwizard
M=/usr/share/ucode/weimarnetz/ffwizard
fail=0

mkdir -p /stubs $M /usr/lib/weimarnetz /usr/lib/ffwizard.d /var/run
cp $PKG/tests/stubs/* /stubs/
export PATH=/stubs:$PATH
cp $PKG/files/usr/sbin/ffwizard /usr/sbin/ffwizard
cp $PKG/files/usr/share/ucode/weimarnetz/*.uc /usr/share/ucode/weimarnetz/
cp $PKG/files/usr/lib/weimarnetz/* /usr/lib/weimarnetz/

cat > $M/10_a.uc <<'EOF'
'use strict';
import { writefile } from 'fs';
return {
	process: (ctx) => ctx.cursor.set('test', 'main', 'a', `${ctx.nodenumber} ${ctx.nets.lan} ${ctx.profile.ssid}`),
	services: (ctx) => writefile('/tmp/services_a', 'ran'),
};
EOF
cat > $M/20_b.uc <<'EOF'
'use strict';
import { access } from 'fs';
return {
	process: (ctx) => {
		ctx.cursor.set('test2', 'main', 'b', '1');
		if (access('/tmp/fail_b'))
			die('b failed on purpose');
		return true;
	},
};
EOF
echo 'echo "legacy $nodenumber $community" >> /tmp/legacy' > /usr/lib/ffwizard.d/50-test.sh

reset() {
	rm -rf /tmp/.uci /tmp/services_a /tmp/legacy /tmp/fail_b /tmp/stub.log
	printf "config node 'settings'\n\toption nodenumber '16'\n" > /etc/config/ffwizard
	printf "config public 'community'\n\toption name 'Weimar'\n" > /etc/config/freifunk
	printf "config community 'profile'\n\toption ssid 'Weimarnetz.Freifunk'\n" > /etc/config/profile_Weimar
	printf "config main 'main'\n" > /etc/config/test
	printf "config main 'main'\n" > /etc/config/test2
}
check() {
	if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; fail=1; fi
}

reset
ffwizard >/dev/null 2>&1; rc=$?
check "success: exit code" "$rc" 0
check "success: a committed" "$(uci -q get test.main.a)" "16 10.63.16.33/28 Weimarnetz.Freifunk"
check "success: b committed" "$(uci -q get test2.main.b)" 1
check "success: services ran" "$(cat /tmp/services_a 2>/dev/null)" ran
check "success: legacy ran" "$(cat /tmp/legacy 2>/dev/null)" "legacy 16 Weimar"
check "success: reload_config" "$(grep -c reload_config /tmp/stub.log)" 1

reset
touch /tmp/fail_b
ffwizard >/dev/null 2>&1; rc=$?
check "failure: exit code" "$rc" 1
check "failure: a reverted" "$(uci -q get test.main.a)" ""
check "failure: b reverted" "$(uci -q get test2.main.b)" ""
check "failure: no uncommitted changes" "$(uci changes | wc -l)" 0
check "failure: no services" "$(cat /tmp/services_a 2>/dev/null)" ""
check "failure: no legacy" "$(cat /tmp/legacy 2>/dev/null)" ""
check "failure: no reload_config" "$(cat /tmp/stub.log 2>/dev/null | grep -c reload_config)" 0

exit $fail
