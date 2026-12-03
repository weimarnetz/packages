#!/bin/sh
# runs a test script in OpenWrt rootfs containers
# usage: tests/run.sh <test.sh> [image...]
set -u

dir=$(cd "$(dirname "$0")/.." && pwd)
test=$1; shift
images=${*:-openwrt/rootfs:x86-64-24.10.4 openwrt/rootfs:x86-64-25.12.0}

rc=0
for img in $images; do
	echo "== $img"
	docker run --rm -v "$dir:/pkg:ro" "$img" sh "/pkg/tests/$(basename "$test")" || rc=1
done
exit $rc
