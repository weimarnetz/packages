#!/bin/sh
# runs the shell modules of ffwizard, called by /usr/sbin/ffwizard, see README.md
# usage: ffwizard-legacy.sh <nodenumber> <randomnode> <community> <nodedata> <file>...

. /lib/functions.sh
. /usr/share/libubox/jshn.sh

log() {
	logger -s -t ffwizard "$@"
}

nodenumber="$1"
randomnode="$2"
community="$3"
nodedata="$4"
shift 4

for file in "$@"; do
	[ -f "$file" ] || continue
	log "procesing $file"
	. "$file"
done
# vim: set filetype=sh ai noet ts=4 sw=4 sts=4 :
