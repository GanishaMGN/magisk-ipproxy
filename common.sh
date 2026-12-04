#!/system/bin/sh
# Shared helpers. Dipakai service.sh dan ipproxy.sh (start/stop/status).
#
# Desain:
#   TCP  -> nat OUTPUT REDIRECT ke ipt2socks -R  (paling tahan banting di Android)
#   UDP  -> mangle OUTPUT MARK + policy route ke lo, lalu TPROXY di PREROUTING
#           (QUIC/UDP443, DNS 5000-an). Bisa dimatikan lewat UDP=0.

DIR=/data/adb/ipproxy
CONF=$DIR/config
PID=$DIR/ipt2socks.pid
LOG=$DIR/ipproxy.log
PORT=60080                 # port lokal ipt2socks
MARK=0x1f2
TBL=100                    # tabel policy routing; di Android harus angka
CH_NAT=ipp_nat             # nat OUTPUT: TCP
CH_OUT=ipp_out             # mangle OUTPUT: mark UDP
CH_PRE=ipp_pre             # mangle PREROUTING: TPROXY UDP

log() { echo "$(date '+%F %T') $*" >>"$LOG"; }

cfg() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tr -d '\r' | tail -1; }

# SOCKS_IP boleh IP atau hostname/DDNS. Rule iptables butuh IP, jadi resolve
# dulu. Urutan: getent -> ping (toybox, ada di semua Android) -> nslookup.
resolve_ip() {
    h=$1
    case "$h" in
        ""|*[!0-9.]*) ;;                 # kosong / ada non-digit -> resolve
        *) echo "$h"; return 0 ;;
    esac
    ip=$(getent hosts "$h" 2>/dev/null | awk '{print $1; exit}')
    [ -n "$ip" ] ||
        ip=$(ping -c1 -W1 -q "$h" 2>/dev/null |
             sed -n 's/^PING [^(]*(\([0-9.]*\)).*/\1/p' | head -1)
    [ -n "$ip" ] ||
        ip=$(nslookup "$h" 2>/dev/null | sed -n 's/^Address: *//p' | tail -1)
    case "$ip" in
        ""|*[!0-9.]*) return 1 ;;
    esac
    echo "$ip"
}

# Ambil IP publik (IPv4).
#   fetch_ip direct -> keluar langsung, hasilnya IP sumber Wi-Fi/GSM.
#                      Hanya akurat kalau dipanggil sebagai root, karena
#                      rule modul mengecualikan uid 0.
#   fetch_ip via    -> lewat SOCKS5 di config, hasilnya IP egress proxy.
fetch_ip() {
    mode=$1
    command -v curl >/dev/null 2>&1 || return 1
    [ "$mode" = via ] && [ -z "$SOCKS_IP" ] && SOCKS_IP=$(cfg SOCKS_IP)
    for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com; do
        if [ "$mode" = via ]; then
            out=$(curl -s --max-time 10 --socks5-hostname "$SOCKS_IP:$SOCKS_PORT" "$u" 2>/dev/null)
        else
            out=$(curl -s --max-time 8 "$u" 2>/dev/null)
        fi
        out=$(printf '%s' "$out" | tr -d '\r\n ')
        case "$out" in
            ""|*[!0-9.]*) continue ;;
        esac
        printf '%s\n' "$out"; return 0
    done
    return 1
}

# Simpan IP sumber ke riwayat. Satu baris per PERUBAHAN; IP yang sama berurutan
# tidak ditulis ulang. Format: "YYYY-MM-DD HH:MM:SS IP".
# Catatan: ini hanya CATATAN. IP lama tidak bisa dipakai lagi setelah dilepas
# ISP/modem — lihat README.
record_ip_history() {
    ip=$1
    case "$ip" in ""|*[!0-9.]*) return 0 ;; esac
    hist=$DIR/public_ip_history
    last=$(tail -1 "$hist" 2>/dev/null | awk '{print $3}')
    [ "$ip" = "$last" ] && return 0
    printf '%s %s\n' "$(date '+%F %T')" "$ip" >>"$hist"
    log "IP publik sumber berubah: ${last:-?} -> $ip"
}

# Toggle data seluler untuk memicu IP publik baru.
# Hanya berguna kalau egress memang seluler. Kalau egress Wi-Fi, toggle data
# tidak mengubah IP publik (router yang pegang sesi WAN), jadi menolak kecuali
# dipanggil dengan --force.
rotate_ip() {
    arg=$1
    command -v svc >/dev/null 2>&1 ||
        { echo "svc tidak ada di ROM; tidak bisa toggle data"; return 1; }

    dev=$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -1)
    [ -n "$dev" ] || { echo "tidak ada default route; sambungkan internet dulu"; return 1; }
    case "$dev" in
        wlan*|eth*)
            if [ "$arg" != "--force" ] && [ "$arg" != "-f" ]; then
                echo "egress sekarang lewat '$dev', bukan seluler."
                echo "Toggle data seluler TIDAK akan mengubah IP publik."
                echo "Kalau tetap mau coba: ipproxy.sh rotate --force"
                return 1
            fi ;;
    esac
    if ip route show default 2>/dev/null | grep -q ' dev wlan'; then
        echo "catatan: Wi-Fi juga terhubung; setelah data off, egress bisa pindah ke Wi-Fi."
    fi

    delay=$(cfg ROTATE_DELAY); delay=${delay:-10}
    tmo=$(cfg ROTATE_TIMEOUT); tmo=${tmo:-60}
    settle=$(cfg ROTATE_SETTLE); settle=${settle:-3}

    old=$(fetch_ip direct) || old="tidak diketahui"
    [ "$old" = "tidak diketahui" ] || record_ip_history "$old"
    was_on=0; is_on && was_on=1
    echo "egress        : $dev"
    echo "IP sebelum    : $old"
    echo "data off, tunggu ${delay}s..."
    svc data disable

    n=0
    while [ $n -lt 15 ]; do
        ip route show default 2>/dev/null | grep -q '^default' || break
        n=$((n+1)); sleep 1
    done
    sleep "$delay"

    echo "data on..."
    svc data enable

    n=0
    while [ $n -lt "$tmo" ]; do
        ip route show default 2>/dev/null | grep -q '^default' && break
        n=$((n+1)); sleep 1
    done
    if [ $n -ge "$tmo" ]; then
        echo "data belum kembali setelah ${tmo}s"
        [ $was_on = 1 ] && { echo "menerapkan ulang rule..."; apply; }
        return 1
    fi

    [ "$settle" = 0 ] || sleep "$settle"
    newdev=$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -1)
    [ "$newdev" != "$dev" ] && echo "catatan: egress pindah '$dev' -> '$newdev'"
    new=$(fetch_ip direct) || new="tidak diketahui"
    echo "IP sesudah    : $new"
    if [ "$old" = "tidak diketahui" ] || [ "$new" = "tidak diketahui" ]; then
        echo "tidak bisa membandingkan (fetch IP gagal)"
    elif [ "$old" = "$new" ]; then
        echo "IP TIDAK berubah (ISP/operator menahan IP atau CGNAT). Coba lagi nanti."
    else
        echo "IP BERUBAH."
    fi

    record_ip_history "$new"
    if [ $was_on = 1 ]; then
        echo "menerapkan ulang rule proxy..."
        apply || echo "apply ulang gagal; cek: ipproxy.sh log"
    fi
}

apply() {
    SOCKS_HOST=$(cfg SOCKS_IP)
    SOCKS_PORT=$(cfg SOCKS_PORT); SOCKS_PORT=${SOCKS_PORT:-1080}
    UDP=$(cfg UDP); UDP=${UDP:-1}
    BLOCK_IPV6=$(cfg BLOCK_IPV6); BLOCK_IPV6=${BLOCK_IPV6:-0}
    BYPASS_UIDS=$(cfg BYPASS_UIDS)

    [ -n "$SOCKS_HOST" ] || { log "SOCKS_IP kosong, modul diam"; return 1; }
    SOCKS_IP=$(resolve_ip "$SOCKS_HOST") ||
        { log "gagal resolve $SOCKS_HOST (DNS?), modul diam"; return 1; }
    [ "$SOCKS_HOST" = "$SOCKS_IP" ] || log "resolve $SOCKS_HOST -> $SOCKS_IP"
    echo "$SOCKS_IP" >"$DIR/resolved.ip" 2>/dev/null
    ip route get "$SOCKS_IP" >/dev/null 2>&1 ||
        { log "proxy $SOCKS_IP tidak reachable, modul diam"; return 1; }
    command -v iptables >/dev/null || { log "iptables tidak ada di ROM"; return 1; }

    log "mulai: proxy=$SOCKS_IP:$SOCKS_PORT udp=$UDP ipv6block=$BLOCK_IPV6"

    # --- 1. ipt2socks (TCP selalu mode REDIRECT, UDP tetap TPROXY) ---
    if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then
        log "ipt2socks sudah jalan pid=$(cat "$PID")"
    else
        OPTS="-s $SOCKS_IP -p $SOCKS_PORT -b 127.0.0.1 -l $PORT -j 2 -n 65535 -R"
        [ "$UDP" = "1" ] || OPTS="$OPTS -T"
        "$MODDIR/bin/ipt2socks" $OPTS </dev/null >>"$LOG" 2>&1 &
        echo $! >"$PID"
        sleep 1
        kill -0 "$(cat "$PID")" 2>/dev/null ||
            { log "GAGAL start ipt2socks"; rm -f "$PID"; return 1; }
        log "ipt2socks pid=$(cat "$PID")"
    fi

    # --- 2. TCP: REDIRECT di nat OUTPUT ---
    iptables -t nat -N $CH_NAT 2>/dev/null
    iptables -t nat -F $CH_NAT
    iptables -t nat -A $CH_NAT -d "$SOCKS_IP/32" -j RETURN        # proxy sendiri
    iptables -t nat -A $CH_NAT -m owner --uid-owner 0 -j RETURN   # ipt2socks (root)
    iptables -t nat -A $CH_NAT -d 127.0.0.0/8 -j RETURN
    for u in $BYPASS_UIDS; do
        iptables -t nat -A $CH_NAT -m owner --uid-owner "$u" -j RETURN
    done
    iptables -t nat -A $CH_NAT -p tcp -j REDIRECT --to-ports $PORT
    iptables -t nat -C OUTPUT -j $CH_NAT 2>/dev/null ||
        iptables -t nat -A OUTPUT -j $CH_NAT

    # --- 3. UDP: mark, lalu TPROXY lewat loopback ---
    iptables -t mangle -N $CH_OUT 2>/dev/null
    iptables -t mangle -F $CH_OUT
    iptables -t mangle -A $CH_OUT -d "$SOCKS_IP/32" -j RETURN
    iptables -t mangle -A $CH_OUT -m owner --uid-owner 0 -j RETURN
    iptables -t mangle -A $CH_OUT -d 127.0.0.0/8 -j RETURN
    for u in $BYPASS_UIDS; do
        iptables -t mangle -A $CH_OUT -m owner --uid-owner "$u" -j RETURN
    done
    # DNS tidak diproxy: kalau proxy tolak UDP, seluruh browsing ikut mati.
    # Bocor nama DNS itu harga yang wajar. Hapus baris ini kalau mau diproxy.
    iptables -t mangle -A $CH_OUT -p udp --dport 53 -j RETURN
    if [ "$UDP" = "1" ]; then
        iptables -t mangle -A $CH_OUT -p udp -j MARK --set-mark $MARK
    else
        # QUIC tidak diproxy -> tolak supaya app turun ke TCP, bukan bypass.
        iptables -t mangle -A $CH_OUT -p udp -j REJECT
    fi
    iptables -t mangle -C OUTPUT -p udp -j $CH_OUT 2>/dev/null ||
        iptables -t mangle -A OUTPUT -p udp -j $CH_OUT

    iptables -t mangle -N $CH_PRE 2>/dev/null
    iptables -t mangle -F $CH_PRE
    if [ "$UDP" = "1" ]; then
        iptables -t mangle -A $CH_PRE -m mark --mark $MARK -p udp \
            -j TPROXY --on-ip 127.0.0.1 --on-port $PORT --tproxy-mark $MARK
        # apply bisa dipanggil ulang tanpa stop: jangan dobel ip rule
        ip rule show 2>/dev/null | grep -q "fwmark $MARK lookup $TBL" ||
            ip rule add fwmark $MARK lookup $TBL pref 100 2>/dev/null
        # route local ke lo: paket balik masuk lewat PREROUTING -> TPROXY
        ip route replace local 0.0.0.0/0 dev lo table $TBL 2>/dev/null ||
            ip route replace 0.0.0.0/0 dev lo table $TBL 2>/dev/null
        iptables -t mangle -C PREROUTING -j $CH_PRE 2>/dev/null ||
            iptables -t mangle -A PREROUTING -j $CH_PRE
    fi

    # --- 4. IPv6: cegah bypass total ---
    if [ "$BLOCK_IPV6" = "1" ] && command -v ip6tables >/dev/null; then
        ip6tables -N ipp_out6 2>/dev/null
        ip6tables -F ipp_out6 2>/dev/null
        ip6tables -A ipp_out6 -d ::1/128 -j RETURN
        ip6tables -A ipp_out6 -m owner --uid-owner 0 -j RETURN
        ip6tables -A ipp_out6 -j REJECT
        ip6tables -C OUTPUT -j ipp_out6 2>/dev/null ||
            ip6tables -A OUTPUT -j ipp_out6
        log "IPv6 dari app ditolak"
    fi

    log "aktif"
}

stop() {
    iptables -t nat -D OUTPUT -j $CH_NAT 2>/dev/null
    iptables -t nat -F $CH_NAT 2>/dev/null
    iptables -t nat -X $CH_NAT 2>/dev/null

    iptables -t mangle -D OUTPUT -p udp -j $CH_OUT 2>/dev/null
    iptables -t mangle -F $CH_OUT 2>/dev/null
    iptables -t mangle -X $CH_OUT 2>/dev/null

    iptables -t mangle -D PREROUTING -j $CH_PRE 2>/dev/null
    iptables -t mangle -F $CH_PRE 2>/dev/null
    iptables -t mangle -X $CH_PRE 2>/dev/null

    ip rule show 2>/dev/null | grep -q "fwmark $MARK lookup $TBL" &&
        ip rule del fwmark $MARK lookup $TBL pref 100 2>/dev/null
    ip route flush table $TBL 2>/dev/null

    if command -v ip6tables >/dev/null; then
        ip6tables -D OUTPUT -j ipp_out6 2>/dev/null
        ip6tables -F ipp_out6 2>/dev/null
        ip6tables -X ipp_out6 2>/dev/null
    fi

    [ -f "$PID" ] && { kill "$(cat "$PID")" 2>/dev/null; rm -f "$PID"; }
    log "berhenti"
}

is_on() {
    iptables -t nat -C OUTPUT -j $CH_NAT 2>/dev/null || ip rule show 2>/dev/null | grep -q "fwmark $MARK"
}
