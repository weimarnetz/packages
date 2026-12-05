#!/bin/sh
# runs a test script in OpenWrt rootfs containers
# usage: tests/run.sh <test.sh> [image...]
set -u

repo=$(cd "$(dirname "$0")/../../.." && pwd)
test=$1; shift
images=${*:-openwrt/rootfs:x86-64-24.10.4 openwrt/rootfs:x86-64-25.12.0}

rc=0
for img in $images; do
	echo "== $img"
	# tests write result pairs <name>.old/<name>.new here, compared below
	out="$repo/utils/weimarnetz-ffwizard/tests/out/$(echo "$img" | tr -c 'a-zA-Z0-9.\n-' _)"
	rm -rf "$out"; mkdir -p "$out"
	# fixed hostname and random bytes, so both engines see the same input
	docker run --rm --hostname fftest \
		-v "$repo:/repo:ro" -v "$out:/out" \
		-v "$repo/utils/weimarnetz-ffwizard/tests/fixtures/urandom:/dev/urandom:ro" \
		"$img" sh "/repo/utils/weimarnetz-ffwizard/tests/$(basename "$test")" || rc=1
	for old in "$out"/*.old; do
		[ -f "$old" ] || continue
		new="${old%.old}.new"
		if diff -u "$old" "$new" > "${old%.old}.diff"; then
			echo "$(basename "${old%.old}"): same ($(grep -c . "$new") lines)"
		else
			echo "$(basename "${old%.old}"): DIFFERENT"; cat "${old%.old}.diff"; rc=1
		fi
	done
done
exit $rc
