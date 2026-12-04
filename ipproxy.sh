#!/system/bin/sh
# CLI: ipproxy status | on | off | restart | check | publicip | log
MODDIR=${0%/*}
. "$MODDIR/common.sh"

# IP publik yang dipakai keluar. Kalau proxy aktif, ini IP proxy (egress).
# Kalau modul mati, ini IP sumber internet (GSM / ISP).
publicip() {
    if ! command -v curl >/dev/null; then
        echo "curl tidak ada di ROM"; return 1
    fi
    for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com; do
        ip=$(curl -s --max-time 8 "$u" 2>/dev/null | tr -d '\r\n ')
        case "$ip" in
            ""|*[!0-9.]*) continue ;;
        esac
        echo "$ip"; return 0
    done
    echo "gagal ambil IP publik (tidak ada internet?)"; return 1
}

case "$1" in
on)      apply ;;
off)     stop ;;
restart) stop; apply ;;
status)
    if is_on; then echo "AKTIF  proxy=$(cfg SOCKS_IP):$(cfg SOCKS_PORT) udp=$(cfg UDP) ipv6block=$(cfg BLOCK_IPV6)"
    else echo "MATI"; fi
    if [ -f "$DIR/resolved.ip" ]; then echo "proxy IP terpakai: $(cat "$DIR/resolved.ip")"; fi
    if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then
        echo "ipt2socks pid=$(cat "$PID")"
    else
        echo "ipt2socks tidak jalan"
    fi
    ;;
check)
    is_on || { echo "MATI"; exit 1; }
    echo "--- nat ipp_nat (TCP; counter naik = trafik diproxy)"
    iptables -t nat -L $CH_NAT -v -n
    if iptables -t mangle -L $CH_PRE -n >/dev/null 2>&1; then
        echo "--- mangle ipp_pre (UDP diproxy)"
        iptables -t mangle -L $CH_PRE -v -n
    fi
    echo "--- soket lokal :$PORT"
    if command -v ss >/dev/null; then ss -tln 2>/dev/null | grep ":$PORT "
    elif command -v netstat >/dev/null; then netstat -tln 2>/dev/null | grep ":$PORT "
    else echo "(ss/netstat tidak ada)"; fi
    echo "--- IP publik keluar sekarang"
    publicip
    echo "--- 5 log terakhir"
    tail -5 "$LOG" 2>/dev/null
    ;;
publicip) publicip ;;
log)      tail -50 "$LOG" ;;
*)        echo "pakai: $0 {status|on|off|restart|check|publicip|log}" ;;
esac
