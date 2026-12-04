#!/system/bin/sh
# CLI: ipproxy status | on | off | restart | check | ip | sourceip | proxyip | log
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
. "$MODDIR/common.sh"

# Tampilkan IP publik sumber Wi-Fi dan IP publik lewat proxy.
# Modul mengecualikan uid 0, jadi query "direct" dari sini selalu keluar
# langsung walau modul sedang aktif.
show_ips() {
    src=$(fetch_ip direct) || src="tidak diketahui"
    px=$(fetch_ip via) || px="tidak diketahui"
    echo "IP publik sumber Wi-Fi : $src"
    echo "IP publik lewat proxy  : $px"
    case "$src:$px" in
        *tidak*) ;;
        "$src:$src") echo "status                 : SAMA (proxy tidak aktif / egress sama)" ;;
        *) echo "status                 : BEDA (trafik benar-benar lewat proxy)" ;;
    esac
}

case "$1" in
on)      apply ;;
off)     stop ;;
restart) stop; apply ;;
status)
    if is_on; then echo "AKTIF  proxy=$(cfg SOCKS_IP):$(cfg SOCKS_PORT) udp=$(cfg UDP) ipv6block=$(cfg BLOCK_IPV6)"
    else echo "MATI"; fi
    if [ -f "$DIR/resolved.ip" ]; then echo "proxy IP terpakai: $(cat "$DIR/resolved.ip")"; fi
    if [ -f "$DIR/public_ip" ]; then
        echo "IP publik sumber (terakhir): $(cut -d' ' -f1 "$DIR/public_ip")"
    fi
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
    echo "--- IP publik"
    show_ips
    echo "--- 5 log terakhir"
    tail -5 "$LOG" 2>/dev/null
    ;;
ip|publicip) show_ips ;;
sourceip)    fetch_ip direct ;;
proxyip)     fetch_ip via ;;
log)         tail -50 "$LOG" ;;
*)           echo "pakai: $0 {status|on|off|restart|check|ip|sourceip|proxyip|log}" ;;
esac
