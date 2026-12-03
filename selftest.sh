say "== 3. rulset (chain sementara) =="
T=ipp_selftest
iptables -t nat -N $T 2>/dev/null
iptables -t nat -A $T -p tcp -j REDIRECT --to-ports 60080 2>/dev/null \
    && ok "nat REDIRECT bisa dipasang" || bad "nat REDIRECT ditolak"
iptables -t nat -F $T 2>/dev/null
iptables -t nat -X $T 2>/dev/null
iptables -t mangle -N $T 2>/dev/null
iptables -t mangle -A $T -p udp -j MARK --set-mark 0x1f2 2>/dev/null \
    && ok "mangle MARK --set-mark bisa dipasang" || bad "mangle MARK ditolak"
iptables -t mangle -A $T -m mark --mark 0x1f2 -j TPROXY --on-ip 127.0.0.1 --on-port 60080 --tproxy-mark 0x1f2 2>/dev/null \
    && ok "mangle TPROXY bisa dipasang" || bad "mangle TPROXY ditolak"
iptables -t mangle -A $T -m owner --uid-owner 1000 -j RETURN 2>/dev/null \
    && ok "match owner --uid-owner bisa dipakai" || bad "match owner --uid-owner ditolak"
iptables -t mangle -A $T -p udp --dport 53 -j RETURN 2>/dev/null \
    && ok "rule udp dport bisa dipasang" || bad "rule udp dport ditolak"
iptables -t mangle -F $T 2>/dev/null
iptables -t mangle -X $T 2>/dev/null
iptables -t mangle -L $T -n >/dev/null 2>&1 && bad "chain uji gagal dihapus" || ok "chain uji bersih"