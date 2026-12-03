#!/system/bin/sh
# Magisk service.sh - late_start service, jalan tiap boot.
MODDIR=${0%/*}
. "$MODDIR/common.sh"

# Tunggu jaringan siap. Rule TPROXY sebelum ada default route = blackhole.
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    [ -n "$(cfg SOCKS_IP)" ] && ip route get "$(cfg SOCKS_IP)" >/dev/null 2>&1 && break
    sleep 2
done

apply || { log "boot: tidak aktif"; exit 0; }

# Watchdog: kalau ipt2socks mati (proxy drop), lepas rule supaya internet
# kembali langsung. Lebih baik bocor sebentar daripada HP tanpa internet.
(
    while sleep 30; do
        [ -f "$PID" ] || break
        kill -0 "$(cat "$PID")" 2>/dev/null || { log "watchdog: ipt2socks mati, stop"; stop; break; }
        [ -f "$MODDIR/disable" ] && { log "watchdog: modul di-disable, stop"; stop; break; }
    done
) &
