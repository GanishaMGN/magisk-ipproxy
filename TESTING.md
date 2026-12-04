# STATUS — apa yang sudah & belum terbukti

Terakhir diperbarui: 2026-12-03

Modul ini **belum pernah dijalankan end-to-end di HP** dengan proxy hidup.
Yang sudah terbukti baru: dukungan kernel/ROM, kebenaran susunan rule
(lewat harness offline), dan syntax shell. Baca bagian *Belum teruji*
sebelum memasang di HP yang dipakai sehari-hari.

## Sudah terverifikasi

| # | Item | Cara | Hasil |
| --- | --- | --- | --- |
| 1 | Target `TPROXY` ada di kernel | `grep TPROXY /proc/net/ip_tables_targets` di A50s | 2 entri (IPv4+IPv6) |
| 2 | Match `owner` ada | `grep ^owner /proc/net/ip_tables_matches` | ada |
| 3 | Target `REDIRECT` ada | `/proc/net/ip_tables_targets` | ada |
| 4 | `iptables` = legacy 1.8.10 | `iptables --version` | legacy, bukan nft |
| 5 | `ipt2socks` aarch64 static jalan | `bin/ipt2socks -V` di HP | `v1.1.4` |
| 6 | `ipt2socks` start & bind port | jalankan manual | proses hidup, tidak crash |
| 7 | `ip rule add fwmark … pref 100` | `su` di A50s | rc=0 |
| 8 | `ip route add local 0.0.0.0/0 dev lo table 100` | idem | rc=0 |
| 9 | Susunan rule `apply`/`stop` | `test-offline.sh` (iptables tiruan) | 47 cek PASS, 7 skenario |
| 10 | Skenario config kosong tidak memasang rule | idem | PASS |
| 11 | Syntax semua script | `sh -n` | bersih |

## Belum teruji (perlu HP + proxy hidup)

- [ ] `apply` sungguhan ke kernel: `ipproxy.sh on` lalu cek `iptables -t nat -L ipp_nat -v` — counter harus naik.
- [ ] Trafik TCP app benar-benar keluar lewat proxy: `curl -s https://ifconfig.me` harus IP proxy.
- [ ] UDP/QUIC: YouTube, Instagram Reels, atau `curl --http3`. Kalau macet → `UDP=0`.
- [ ] DNS masih resolve setelah rule aktif (rule `udp --dport 53 -j RETURN`).
- [ ] Reboot hangat + cold boot: rule terpasang otomatis oleh `service.sh`.
- [ ] Watchdog: `kill $(cat /data/adb/ipproxy/ipt2socks.pid)` → rule harus lepas sendiri dalam 30 detik.
- [ ] `BYPASS_UIDS`: app yang dikecualikan tetap pakai IP asli.
- [ ] `BLOCK_IPV6=1`: tidak ada lagi app yang lolos lewat IPv6.
- [ ] Tidak ada kebocoran: `iptables -t nat -L -v` setelah 10 menit pemakaian.
- [ ] Pengaruh ke Samsung: `Secure Wi-Fi`, `Smart Switch`, Knox, atau app yang deteksi penyadapan.

## Kenapa belum dites

`apply` butuh `su`, dan `su` tidak bisa dipanggil dari sesi `adb shell` di HP uji
(SM-A507FN, Magisk 31.1):

```
$ adb shell su -c id
/system/bin/sh: su: inaccessible or not found

$ adb shell /debug_ramdisk/su -c id
Permission denied
```

`magiskd` hidup dan mount `magisk` ada, tapi shell (`uid 2000`) tidak
mendapat akses ke `/debug_ramdisk`. Jadi pengujian harus dijalankan manual
dari **Termux** (`su -c …`) atau dari terminal di app Magisk, lalu outputnya
ditempel ke issue.

## Cara mengetes (untuk kontributor berikutnya)

```sh
# 1. dukungan ROM - semua harus PASS
su -c "sh /data/adb/modules/ipproxy/selftest.sh"

# 2. isi proxy
su -c "vi /data/adb/ipproxy/config"

# 3. nyalakan
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh restart"
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh check"

# 4. bukti keluar lewat proxy
su -c "curl -s --max-time 8 https://ifconfig.me; echo"
ip -4 addr show wlan0 | grep inet        # IP asli, harus BEDA

# 5. reboot, ulangi langkah 3-4 tanpa menyentuh apa pun
```

Kalau internet mati setelah langkah 3: `su -c "sh …/ipproxy.sh off"`.
Kalau HP tidak bisa masuk Android sama sekali, hapus
`/data/adb/modules/ipproxy` lewat TWRP atau `adb shell` di recovery.

## Bug yang sudah ditemukan & dibetulkan

| Bug | Gejala | Perbaikan |
| --- | --- | --- |
| Nama tabel policy routing (`ipproxy`) | `ip rule add … lookup ipproxy` → `invalid table ID`; rule tak pernah terpasang, UDP mati | pakai tabel numerik `100` |
| `while ip rule del …; do :; done` | loop tanpa akhir saat `stop` (toybox `ip` balik 0 walau gagal) | cek `ip rule show` dulu, hapus sekali |
| TPROXY di `OUTPUT` | TPROXY tidak boleh dipakai di chain OUTPUT | pakai REDIRECT untuk TCP, TPROXY hanya di PREROUTING |
| UDP keluar tanpa `UDP=0` | QUIC lolos langsung kalau UDP dimatikan | `REJECT` UDP non-DNS saat `UDP=0` |
| Config CRLF dari Windows | nilai `cfg` jadi `10.1.1.1\r`, `ip route get` gagal | `tr -d '\r'` di `cfg()` |

## Catatan desain

- TCP sengaja lewat `nat OUTPUT REDIRECT` + `ipt2socks -R`, bukan TPROXY:
  TPROXY di OUTPUT tidak didukung, dan REDIRECT lebih jarang diblokir ROM.
- UDP tetap TPROXY karena REDIRECT tidak bisa menangani UDP.
- `--uid-owner 0` di-RETURN supaya koneksi ipt2socks sendiri ke proxy tidak
  ikut dijebak (loop).
- DNS tidak diproxy supaya tidak total mati kalau proxy menolak UDP.
  Ini kebocoran yang disengaja; hapus rule-nya kalau mau DNS ikut proxy.
