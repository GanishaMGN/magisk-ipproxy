# ip-proxy — semua trafik HP lewat SOCKS5 (root, Magisk)

TCP + UDP seluruh app dipaksa lewat satu proxy SOCKS5 tanpa auth, tanpa
setting per app. Bukan VPN: tidak memakai `VpnService`, jadi app yang
menolak VPN (deteksi `tun0`) tetap terproksi.

## Isi modul

| File | Fungsi |
| --- | --- |
| `common.sh` | inti: `apply`, `stop`, `is_on`, `cfg` |
| `service.sh` | jalan tiap boot, tunggu jaringan, pasang rule + watchdog |
| `ipproxy.sh` | CLI: `status`, `on`, `off`, `restart`, `check`, `log` |
| `selftest.sh` | cek dukungan ROM (iptables/nat/mangle/TPROXY/ip rule) |
| `bin/ipt2socks` | aarch64 static, v1.1.4 (musl) |
| `uninstall.sh` | lepas rule sebelum modul dihapus |
| `build.ps1` | bungkus jadi `ipproxy.zip` |

## Cara kerja

```
app (semua UID)
  ├─ TCP → nat OUTPUT → REDIRECT :60080 → ipt2socks (-R) ─┐
  └─ UDP → mangle OUTPUT → MARK 0x1f2                      │
              → ip rule fwmark 0x1f2 → table 100           │
              → route local dev lo → masuk PREROUTING       │
              → TPROXY :60080 → ipt2socks ─────────────────┴→ SOCKS5 proxy
```

- `--uid-owner 0` di-RETURN: koneksi ipt2socks sendiri ke proxy tidak dijebak.
- Trafik ke IP proxy juga di-RETURN, jadi tidak ada loop.
- `127.0.0.0/8` di-RETURN (adb, service lokal).
- Tabel policy routing **harus angka** (`100`); `ip` di Android menolak nama tabel.
- iptables **legacy** dipakai (ROM Android 11 umumnya tidak punya `iptables-nft`).

## Pasang

```powershell
cd a50s-root\ip-proxy
powershell -ExecutionPolicy Bypass -File build.ps1
adb push ipproxy.zip /sdcard/Download/
```

Lalu di HP: **Magisk → Modules → Install from storage → `ipproxy.zip` → Reboot**.

> Repo `GanishaMGN/magisk-ipproxy` saat ini **public**, jadi `update.json` dan
> URL release bisa diakses dan auto-update di app Magisk aktif. Kalau repo
> dijadikan private, keduanya balas 404, auto-update berhenti, dan
> `ipproxy.zip` harus diunduh manual.

Atau langsung tanpa zip (lebih cepat untuk uji):

```powershell
adb push . /data/local/tmp/ipproxy
adb shell su -c "rm -rf /data/adb/modules/ipproxy; cp -r /data/local/tmp/ipproxy /data/adb/modules/ipproxy; chmod 755 /data/adb/modules/ipproxy/*.sh /data/adb/modules/ipproxy/bin/ipt2socks; touch /data/adb/modules/ipproxy/update"
adb reboot
```

## Konfigurasi

`/data/adb/ipproxy/config` (dibuat otomatis dari `config.example`):

```sh
SOCKS_IP=10.10.11.50     # wajib. IP LAN, IP publik, atau hostname/DDNS
SOCKS_PORT=1080
UDP=1                    # 1 = UDP (QUIC/HTTP3) ikut diproxy, butuh UDP ASSOCIATE
BLOCK_IPV6=0             # 1 = tolak IPv6 keluar app (cegah bypass)
BYPASS_UIDS=             # UID yang TIDAK diproxy, mis: "1000 10123"
```

Setelah ubah config: `su -c "sh /data/adb/modules/ipproxy/ipproxy.sh restart"`.

Cari UID app: `su -c "pm list packages -U | grep nama.paket"`.

### IP publik

**IP publik tidak pernah ada di interface HP.** `ip -4 addr` hanya menampilkan
IP privat (`192.168.x.x`, `10.x.x.x`, `172.20.10.x`) hasil DHCP dari router ISP
atau dari HP sumber tethering. IP publik adalah IP keluar (egress) milik
ISP/operator, dan hanya bisa **ditanyakan**.

Modul ini punya dua angka berbeda:

```sh
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh ip"
```
```
IP publik sumber Wi-Fi : 198.51.100.7     <- internet asli (GSM / ISP)
IP publik lewat proxy  : 203.0.113.9     <- egress proxy
status                 : BEDA (trafik benar-benar lewat proxy)
```

| Perintah | Arti |
| --- | --- |
| `ipproxy.sh ip` | tampilkan keduanya + status |
| `ipproxy.sh sourceip` | IP publik sumber Wi-Fi/GSM saja |
| `ipproxy.sh proxyip` | IP publik lewat SOCKS5 saja |

Kenapa bisa memisahkan keduanya: rule modul mengecualikan `--uid-owner 0`,
jadi `curl` yang dijalankan lewat `su` **selalu keluar langsung**. Query
`proxyip` memakai `curl --socks5-hostname` ke proxy di config, jadi hasilnya
egress proxy. Tidak perlu mematikan modul.

IP sumber juga dicatat otomatis tiap boot dan saat jaringan berubah:
`/data/adb/ipproxy/public_ip` (format `IP timestamp`).

Kalau proxy di VPS atau di rumah dengan port forwarding, `SOCKS_IP` diisi IP
publik itu (atau domain DDNS-nya). Catatan: operator GSM hampir selalu CGNAT,
jadi HP **tidak bisa** diakses dari luar tanpa tunnel — tapi HP tetap bisa
**menghubungi** IP publik mana pun.

### Beda IP publik per HP, Wi-Fi sama

IP publik ditentukan oleh **jalur keluar (proxy)**, bukan oleh Wi-Fi. Beberapa
HP di Wi-Fi yang sama bisa tampil dengan IP publik berbeda asal masing-masing
memakai proxy berbeda:

```
HP1 → SOCKS_IP=proxy-a  ┐
HP2 → SOCKS_IP=proxy-b  ├─ Wi-Fi rumah yang sama → IP publik A / B / C
HP3 → SOCKS_IP=proxy-c  ┘
```

Isi `config` di **tiap HP** dengan proxy yang berbeda, lalu
`ipproxy.sh restart`. Buktikan dengan `ipproxy.sh ip` — bagian
`IP publik lewat proxy` harus berbeda di tiap HP.

Satu sambungan ISP/GSM hanya memberi **satu** IP publik. IP tambahan harus
datang dari proxy (VPS, residential/mobile proxy, atau modem dengan SIM
berbeda). Tidak ada cara memperoleh banyak IP publik dari satu Wi-Fi tanpa itu.

### Riwayat IP publik

Setiap IP sumber yang terlihat dicatat otomatis (satu baris per perubahan):

```sh
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh history"
```

```
riwayat IP publik sumber (lama -> baru):
  198.51.100.7    3x  pertama 2026-12-04 08:10:11  terakhir 2026-12-04 11:02:45
  203.0.113.9     1x  pertama 2026-12-04 12:30:02  terakhir 2026-12-04 12:30:02
```

File: `/data/adb/ipproxy/public_ip_history`.

**Penting: IP lama tidak bisa "dipakai lagi".** Alamat IP publik bukan
setelan/kunci yang bisa disimpan lalu dipasang kembali. IP itu terikat pada
sesi WAN modem (PPPoE/DHCP dari ISP). Setelah modem restart dan ISP memberi IP
baru, IP lama sudah dialokasikan ke pelanggan lain dan tidak lagi dirutekan ke
Anda — menyimpannya hanya untuk catatan/audit.

Hal yang sama untuk "restart sinyal HP" (airplane mode / data off-on): itu
hanya mengubah koneksi **seluler HP itu**. Kalau HP sedang tersambung Wi-Fi,
egress-nya tidak berubah. Restart modem mengubah IP untuk **seluruh** perangkat
di rumah sekaligus, bukan per HP. Untuk IP publik berbeda **serentak** per HP,
tetap perlu proxy/egress berbeda per HP.

### Rotasi IP publik (khusus seluler)

```sh
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh rotate"
```

Perintah ini mematikan data seluler, menunggu, menyalakan lagi, lalu
membandingkan IP sebelum/sesudah:

```
egress        : rmnet_data0
IP sebelum    : 198.51.100.7
data off, tunggu 10s...
data on...
IP sesudah    : 203.0.113.9
IP BERUBAH.
```

Kalau egress ternyata Wi-Fi, perintah **menolak** karena toggle data tidak akan
mengubah IP publik. `--force` hanya untuk memaksa coba (biasanya tetap sama).

- Tidak dijamin dapat IP baru: banyak operator memakai CGNAT atau menahan IP.
- Kalau modul sedang aktif, rule dipasang ulang otomatis setelah data kembali.
- Setelan di `config`:
  `ROTATE_DELAY=10` (lama data mati), `ROTATE_TIMEOUT=60` (tunggu data kembali),
  `ROTATE_SETTLE=3` (jeda sebelum cek IP).



## Uji di HP

```sh
su -c "sh /data/adb/modules/ipproxy/selftest.sh"        # dukungan ROM, semua harus PASS
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh status"  # AKTIF / MATI
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh check"   # counter TPROXY + soket + log
su -c "cat /data/adb/ipproxy/ipproxy.log"               # log lengkap
```

Bukti trafik benar-benar lewat proxy:

```sh
su -c "sh /data/adb/modules/ipproxy/ipproxy.sh check"   # counter harus naik
curl -s --max-time 8 https://ifconfig.me                # harus IP proxy, bukan IP HP
curl -s --max-time 8 https://ifconfig.me                # kosong/hang = proxy mati
```

## Kalau bermasalah

| Gejala | Sebab | Perbaikan |
| --- | --- | --- |
| Internet mati total setelah reboot | proxy tidak reachable / mati | `ipproxy.sh off`, cek `SOCKS_IP`, cek proxy hidup |
| Web jalan, video/YouTube muter terus | proxy tidak dukung UDP | set `UDP=0` lalu `restart` |
| Sebagian app tetap pakai IP asli | app pakai IPv6 | set `BLOCK_IPV6=1` lalu `restart` |
| App tertentu (bank/Grab) curiga VPN | deteksi ada penyadapan | memang tidak bisa disembunyikan; pakai `BYPASS_UIDS` |
| Semua app mati, `status` MATI | `SOCKS_IP` kosong / proxy tidak di jaringan | isi config, `restart` |

Modul ini **tidak** bisa mem-bootloop HP: kalau `apply` gagal, `service.sh`
keluar tanpa memasang rule apa pun. Watchdog juga melepas rule kalau
ipt2socks mati, jadi koneksi kembali normal.

Kalau tetap tidak bisa masuk Android: `adb shell su -c "rm -rf /data/adb/modules/ipproxy && reboot"`
dari recovery, atau hapus folder itu lewat TWRP File Manager.

## Batasan

- Hanya IPv4. IPv6 app tetap langsung kecuali `BLOCK_IPV6=1`.
- Trafik dari proses **uid 0** (su, shell root) tidak diproxy.
- Trafik broadcast/multicast LAN (DLNA, cast) tetap lokal.
- Belum menyentuh hotspot/tethering: perangkat lain di jaringan HP tidak diproxy.
- `ipt2socks` tanpa auth. Proxy butuh login → jalankan proxy lokal tanpa auth
  di HP, atau tambah `-a/-k` di `common.sh` (dua flag, satu baris).
