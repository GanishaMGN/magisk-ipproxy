#!/system/bin/sh
# Magisk service.sh - late_start service, jalan tiap boot.
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
. "$MODDIR/common.sh"

# Catat IP publik sumber internet (Wi-Fi/GSM) ke $DIR/public_ip.
# Dijalankan sebagai root, jadi keluar langsung tanpa lewat proxy.
record_src_ip() {
    s=$(fetch_ip direct) || return 0
    echo "$s $(date +%s)" >"$DIR/public_ip"
    record_ip_history "$s"
    log "IP publik sumber: $s"
}

# Tunggu default route ada. TPROXY sebelum jaringan siap = blackhole.
# Dicek dari route, bukan dari SOCKS_IP: config boleh berisi hostname/DDNS.
i=0
while [ $i -lt 20 ]; do
    ip route show default 2>/dev/null | grep -q '^default' && break
    i=$((i+1)); sleep 2
done
[ $i -ge 20 ] && log "boot: default route belum ada setelah 40 detik"

apply || { log "boot: tidak aktif"; exit 0; }
record_src_ip

# Watchdog:
#  - ipt2socks mati -> lepas rule, internet kembali langsung
#  - SOCKS_IP berupa hostname -> re-resolve; kalau IP berubah, apply ulang
#  - jaringan pindah (default route berubah) -> apply ulang + catat IP baru
LAST_ROUTE=$(ip route show default 2>/dev/null | head -1)
(
    n=0
    while sleep 30; do
        [ -f "$PID" ] || break
        if ! kill -0 "$(cat "$PID")" 2>/dev/null; then
            log "watchdog: ipt2socks mati, stop"; stop; break
        fi
        [ -f "$MODDIR/disable" ] && { log "watchdog: modul di-disable, stop"; stop; break; }

        n=$((n+1))

        # re-resolve DDNS tiap 10 menit (20 x 30 detik)
        if [ $((n % 20)) -eq 0 ]; then
            cur=$(resolve_ip "$(cfg SOCKS_IP)")
            old=$(cat "$DIR/resolved.ip" 2>/dev/null)
            if [ -n "$cur" ] && [ "$cur" != "$old" ]; then
                log "watchdog: proxy -> $cur (dulu $old), apply ulang"
                stop; apply
                LAST_ROUTE=$(ip route show default 2>/dev/null | head -1)
                record_src_ip
            fi
        fi

        # jaringan pindah (Wi-Fi lain / tethering <-> ISP)
        cur_route=$(ip route show default 2>/dev/null | head -1)
        if [ "$cur_route" != "$LAST_ROUTE" ]; then
            log "watchdog: default route berubah, apply ulang"
            LAST_ROUTE=$cur_route
            stop; apply
            record_src_ip
        fi
    done
) &
