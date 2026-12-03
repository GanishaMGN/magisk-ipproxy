#!/system/bin/sh
# Magisk uninstall: matikan dulu sebelum folder modul dihapus.
MODDIR=${0%/*}
. "$MODDIR/common.sh"
stop
