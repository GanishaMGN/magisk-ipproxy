#!/system/bin/sh
# Magisk installer: izin file + buat config dari contoh kalau belum ada.

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/bin/ipt2socks" 0 0 0755
set_perm "$MODPATH"/*.sh 0 0 0755

DIR=/data/adb/ipproxy
mkdir -p "$DIR"
if [ ! -f "$DIR/config" ]; then
    cp "$MODPATH/config.example" "$DIR/config"
    ui_print "- Config dibuat: $DIR/config (isi SOCKS_IP dulu)"
fi
