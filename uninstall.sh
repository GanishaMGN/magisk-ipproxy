#!/system/bin/sh
# Magisk uninstall: matikan dulu sebelum folder modul dihapus.
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
. "$MODDIR/common.sh"
stop
