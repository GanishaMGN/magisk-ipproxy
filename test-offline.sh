#!/bin/sh
# Harness uji offline: jalankan apply/stop dengan iptables/ip tiruan,
# lalu periksa perintah yang dihasilkan. Tidak menyentuh kernel/HP.

SRC=${1:-.}
T=$(mktemp -d)
MODDIR=$T/mod
mkdir -p "$T/bin" "$MODDIR/bin" "$T/data"
export LOG=$T/log

cat >"$T/bin/iptables" <<'EOF'
#!/bin/sh
echo "iptables $*" >>"$LOG"
case " $* " in *" -C "*) exit 1;; esac
EOF
cat >"$T/bin/ip6tables" <<'EOF'
#!/bin/sh
echo "ip6tables $*" >>"$LOG"
case " $* " in *" -C "*) exit 1;; esac
EOF
cat >"$T/bin/ip" <<'EOF'
#!/bin/sh
echo "ip $*" >>"$LOG"
R=$LOG.rule
case "$1 $2" in
  "route get")
      case "$3" in
        1.1.1.1) echo "1.1.1.1 via 10.64.64.64 dev rmnet_data0 src 10.0.0.5" ;;
        *) echo "10.1.1.9 via 10.1.1.254 dev wlan0 src 10.1.1.9" ;;
      esac ;;
  "route show")
      if [ "$3" = default ] && [ "$(cat "$STATE" 2>/dev/null)" != off ]; then
          echo "default via 10.64.64.64 dev rmnet_data0"
      fi ;;
  "rule show") [ -f "$R" ] && echo "100: from all fwmark 0x1f2 lookup 100";;
  "rule add") : >"$R";;
  "rule del") rm -f "$R";;
esac
EOF
cat >"$T/bin/svc" <<'EOF'
#!/bin/sh
echo "svc $*" >>"$LOG"
case "$1 $2" in
  "data disable") echo off >"$STATE" ;;
  "data enable")  echo on  >"$STATE"; echo "203.0.113.77" >"$IPSTATE" ;;
esac
EOF
cat >"$MODDIR/bin/ipt2socks" <<'EOF'
#!/bin/sh
echo "ipt2socks $*" >>"$LOG"
exec sleep 30
EOF
cat >"$T/bin/curl" <<'EOF'
#!/bin/sh
case " $* " in
  *"--socks5-hostname"*) echo "203.0.113.9" ;;   # egress proxy
  *) cat "$IPSTATE" 2>/dev/null || echo "198.51.100.7" ;;  # egress langsung
esac
EOF
chmod +x "$T/bin/"* "$MODDIR/bin/ipt2socks"
export PATH=$T/bin:/usr/bin:/bin
export STATE=$T/radio IPSTATE=$T/ipstate
echo on >"$STATE"
echo 198.51.100.7 >"$IPSTATE"

# common.sh punya DIR/CONF tetap -> arahkan ke tmp.
sed -e "s|^DIR=/data/adb/ipproxy|DIR=$T/data|" "$SRC/common.sh" >"$MODDIR/common.sh"

run() {
    rm -f "$LOG" "$LOG.rule"
    printf '%s\n' "$1" >"$T/data/config"
    apply; echo "RC=$?" >>"$LOG"
    stop
}

. "$MODDIR/common.sh"
run 'SOCKS_IP=10.1.1.1
SOCKS_PORT=1080
UDP=1
BLOCK_IPV6=1
BYPASS_UIDS=1000 10123'
mv "$LOG" "$LOG.1"

run 'SOCKS_IP=10.1.1.1
SOCKS_PORT=1080
UDP=0
BLOCK_IPV6=0'
mv "$LOG" "$LOG.2"

# Skenario 3: proxy tidak reachable -> tidak boleh pasang rule apa pun.
rm -f "$LOG"
printf 'SOCKS_IP=\n' >"$T/data/config"
apply; echo "RC=$?" >>"$LOG"
mv "$LOG" "$LOG.3"

# Skenario 4: SOCKS_IP berupa hostname/DDNS -> harus di-resolve ke IP.
cat >"$T/bin/getent" <<'EOF'
#!/bin/sh
echo "203.0.113.9  proxy.contoh.com"
EOF
chmod +x "$T/bin/getent"
run 'SOCKS_IP=proxy.contoh.com
SOCKS_PORT=1080
UDP=1'
mv "$LOG" "$LOG.4"
rm -f "$T/bin/getent"

# Skenario 5: hostname tidak bisa di-resolve -> menolak aktif.
cat >"$T/bin/getent" <<'EOF'
#!/bin/sh
exit 2
EOF
cat >"$T/bin/ping" <<'EOF'
#!/bin/sh
exit 1
EOF
cat >"$T/bin/nslookup" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$T/bin/getent" "$T/bin/ping" "$T/bin/nslookup"
rm -f "$LOG"
printf 'SOCKS_IP=proxy.mati\n' >"$T/data/config"
apply; echo "RC=$?" >>"$LOG"
mv "$LOG" "$LOG.5"
rm -f "$T/bin/getent" "$T/bin/ping" "$T/bin/nslookup"

fail=0
chk() { # chk <file> <desc> <pola>; awalan ! = harus TIDAK ada
    f=$1; d=$2; p=$3; neg=0
    case "$p" in '!'*) neg=1; p=${p#!};; esac
    if grep -q -- "$p" "$f"; then got=1; else got=0; fi
    if [ "$got" = "$([ $neg = 1 ] && echo 0 || echo 1)" ]; then
        echo "PASS  $d"; else echo "FAIL  $d"; fail=$((fail+1))
    fi
}

echo "== skenario 1: UDP=1, BLOCK_IPV6=1, BYPASS_UIDS =="
chk "$LOG.1" "ipt2socks dipanggil dengan -R"          "ipt2socks -s 10.1.1.1 -p 1080 .*-R"
chk "$LOG.1" "nat chain dibuat"                       "iptables -t nat -N ipp_nat"
chk "$LOG.1" "TCP REDIRECT ke 60080"                  "nat -A ipp_nat -p tcp -j REDIRECT --to-ports 60080"
chk "$LOG.1" "uid 0 (ipt2socks) dikecualikan"         "nat -A ipp_nat -m owner --uid-owner 0 -j RETURN"
chk "$LOG.1" "proxy sendiri dikecualikan"             "nat -A ipp_nat -d 10.1.1.1/32 -j RETURN"
chk "$LOG.1" "BYPASS_UIDS 1000 dipakai"               "nat -A ipp_nat -m owner --uid-owner 1000 -j RETURN"
chk "$LOG.1" "BYPASS_UIDS 10123 dipakai"              "mangle -A ipp_out -m owner --uid-owner 10123 -j RETURN"
chk "$LOG.1" "nat OUTPUT dipasang"                    "nat -A OUTPUT -j ipp_nat"
chk "$LOG.1" "UDP di-MARK"                            "mangle -A ipp_out -p udp -j MARK --set-mark 0x1f2"
chk "$LOG.1" "DNS tidak diproxy (anti-mati)"          "mangle -A ipp_out -p udp --dport 53 -j RETURN"
chk "$LOG.1" "TPROXY UDP dipasang"                    "TPROXY --on-ip 127.0.0.1 --on-port 60080 --tproxy-mark 0x1f2"
chk "$LOG.1" "ip rule fwmark"                         "ip rule add fwmark 0x1f2 lookup 100 pref 100"
chk "$LOG.1" "route local dev lo"                     "ip route replace local 0.0.0.0/0 dev lo table 100"
chk "$LOG.1" "mangle PREROUTING dipasang"             "mangle -A PREROUTING -j ipp_pre"
chk "$LOG.1" "IPv6 app diblokir"                      "ip6tables -A ipp_out6 -j REJECT"
chk "$LOG.1" "IPv6 loopback tetap boleh"              "ip6tables -A ipp_out6 -d ::1/128 -j RETURN"
chk "$LOG.1" "apply sukses"                           "RC=0"
chk "$LOG.1" "stop melepas TPROXY"                    "mangle -D PREROUTING -j ipp_pre"
chk "$LOG.1" "stop hapus ip rule"                     "ip rule del fwmark 0x1f2 lookup 100 pref 100"
chk "$LOG.1" "stop hapus nat chain"                   "nat -X ipp_nat"
chk "$LOG.1" "stop kill ipt2socks tidak error"        "berhenti"

echo "== skenario 2: UDP=0, BLOCK_IPV6=0 =="
chk "$LOG.2" "ipt2socks -T (UDP dimatikan)"           "ipt2socks .*-T"
chk "$LOG.2" "UDP tidak di-MARK"                      "!MARK --set-mark"
chk "$LOG.2" "UDP lain diblokir"                      "mangle -A ipp_out -p udp -j REJECT"
chk "$LOG.2" "DNS tetap langsung"                     "mangle -A ipp_out -p udp --dport 53 -j RETURN"
chk "$LOG.2" "TPROXY tidak dipasang"                  "!mangle -A ipp_pre -m mark"
chk "$LOG.2" "PREROUTING tidak disentuh"              "!mangle -A PREROUTING"
chk "$LOG.2" "ip rule tidak dipasang"                 "!ip rule add"
chk "$LOG.2" "IPv6 tidak dipasangi rule"              "!ip6tables -A"
chk "$LOG.2" "TCP tetap REDIRECT"                     "nat -A ipp_nat -p tcp -j REDIRECT --to-ports 60080"
chk "$LOG.2" "apply sukses"                           "RC=0"

echo "== skenario 3: SOCKS_IP kosong =="
chk "$LOG.3" "tidak pasang rule"                      "!iptables "
chk "$LOG.3" "tidak start ipt2socks"                  "!ipt2socks "
chk "$LOG.3" "apply menolak"                          "RC=1"

echo "== skenario 4: SOCKS_IP hostname/DDNS =="
chk "$LOG.4" "resolve dicatat di log"                 "resolve proxy.contoh.com -> 203.0.113.9"
chk "$LOG.4" "rule pakai IP hasil resolve"            "nat -A ipp_nat -d 203.0.113.9/32 -j RETURN"
chk "$LOG.4" "ipt2socks dapat IP, bukan hostname"     "ipt2socks -s 203.0.113.9"
chk "$LOG.4" "apply sukses"                           "RC=0"

echo "== skenario 5: hostname tidak bisa di-resolve =="
chk "$LOG.5" "tidak pasang rule"                      "!iptables "
chk "$LOG.5" "alasan dicatat"                         "gagal resolve proxy.mati"
chk "$LOG.5" "apply menolak"                          "RC=1"

echo "== skenario 6: ambil IP publik (direct vs via proxy) =="
printf 'SOCKS_IP=10.1.1.1\nSOCKS_PORT=1080\n' >"$T/data/config"
d=$(fetch_ip direct)
v=$(fetch_ip via)
[ "$d" = "198.51.100.7" ] && echo "PASS  IP sumber Wi-Fi (direct)" \
    || { echo "FAIL  IP sumber Wi-Fi (direct) = '$d'"; fail=$((fail+1)); }
[ "$v" = "203.0.113.9" ] && echo "PASS  IP lewat proxy (via)" \
    || { echo "FAIL  IP lewat proxy (via) = '$v'"; fail=$((fail+1)); }

echo "== skenario 7: riwayat IP sumber =="
H="$T/data/public_ip_history"
rm -f "$H"
record_ip_history 198.51.100.7
record_ip_history 198.51.100.7   # duplikat berurutan -> tidak ditulis
record_ip_history 203.0.113.9
record_ip_history 198.51.100.7   # muncul lagi setelah IP lain -> ditulis
n=$(wc -l <"$H" | tr -d ' ')
[ "$n" = "3" ] && echo "PASS  duplikat berurutan digabung (3 baris)" \
    || { echo "FAIL  riwayat = $n baris, harus 3"; fail=$((fail+1)); }
chk "$H" "IP lama tetap tercatat"                       "198.51.100.7"
chk "$H" "IP baru tercatat"                             "203.0.113.9"
chk "$H" "format tanggal + IP"                          "^[0-9-]* [0-9:]* [0-9.]*$"

echo "== skenario 8: rotate data seluler =="
printf 'SOCKS_IP=10.1.1.1\nROTATE_DELAY=0\nROTATE_TIMEOUT=5\nROTATE_SETTLE=0\n' \
    >"$T/data/config"
rm -f "$LOG"
out=$(rotate_ip 2>&1); rc=$?
printf '%s\n' "$out" | sed 's/^/  /'
[ $rc -eq 0 ] && echo "PASS  rotate selesai" \
    || { echo "FAIL  rotate rc=$rc"; fail=$((fail+1)); }
case "$out" in
    *"IP BERUBAH"*) echo "PASS  IP berubah terdeteksi" ;;
    *) echo "FAIL  IP berubah tidak terdeteksi"; fail=$((fail+1)) ;;
esac
chk "$LOG" "data dimatikan"                             "svc data disable"
chk "$LOG" "data dinyalakan"                            "svc data enable"
chk "$T/data/public_ip_history" "IP baru masuk riwayat" "203.0.113.77"

echo ""
[ $fail -eq 0 ] && echo "HASIL: semua PASS" || echo "HASIL: $fail FAIL"
rm -rf "$T"
[ $fail -eq 0 ]
