# Changelog

## v1.5 (2026-12-04)

- Repo pindah ke **`GanishaMGN/magisk-ipproxy`**. `module.prop` + `update.json`
  sekarang menunjuk ke owner baru, jadi auto-update Magisk mengikuti repo baru.
- `zipUrl` menunjuk aset versi (`.../releases/download/v1.5/ipproxy.zip`), bukan
  `/releases/latest/...`, karena v1.5 masih **prerelease** dan `latest` hanya
  berlaku untuk release stabil.
- Tidak ada perubahan perilaku modul dibanding v1.4.

## v1.4 (2026-12-04)

- `ipproxy.sh rotate` — toggle data seluler (off → jeda → on) untuk memicu IP
  publik baru, lalu bandingkan IP sebelum/sesudah dan catat ke riwayat.
- Menolak jalan kalau egress ternyata Wi-Fi (`--force` untuk memaksa), karena
  toggle data tidak mengubah IP publik lewat Wi-Fi.
- Mendeteksi kalau egress berpindah interface (mis. seluler → Wi-Fi).
- Kalau modul sedang aktif, rule/ipt2socks dipasang ulang setelah data kembali.
- Opsi `config`: `ROTATE_DELAY` (10), `ROTATE_TIMEOUT` (60), `ROTATE_SETTLE` (3).
- Harness: 5 cek baru untuk rotate (total 52 cek PASS).

## v1.3 (2026-12-04)

- `ipproxy.sh history` — riwayat IP publik sumber yang pernah terlihat,
  dikelompokkan per IP (jumlah kemunculan, pertama & terakhir).
- `record_ip_history()` menyimpan satu baris per **perubahan** ke
  `/data/adb/ipproxy/public_ip_history`; IP sama berurutan tidak ditulis ulang.
- `ipproxy.sh ip` juga mencatat riwayat, bukan hanya saat boot.
- `status` menampilkan daftar IP sumber yang pernah terlihat.
- README: penjelasan bahwa IP lama **tidak** bisa dipakai ulang; restart modem
  mengganti IP untuk semua perangkat sekaligus, restart sinyal hanya untuk
  seluler HP itu.
- Harness: 4 cek baru untuk riwayat (total 47 cek PASS).

## v1.2 (2026-12-04)

- `ipproxy.sh ip` — tampilkan **IP publik sumber Wi-Fi/GSM** dan **IP publik
  lewat proxy** sekaligus, plus status SAMA/BEDA sebagai bukti trafik lewat proxy.
- `ipproxy.sh sourceip` / `proxyip` — versi satu angka untuk skrip.
- `fetch_ip direct` memanfaatkan pengecualian `--uid-owner 0`: query dari `su`
  selalu keluar langsung walau modul aktif, jadi IP sumber bisa dibaca kapan saja.
- `service.sh` mencatat IP publik sumber tiap boot dan setiap jaringan berubah
  ke `/data/adb/ipproxy/public_ip`.
- `ipproxy.sh status` menampilkan IP sumber terakhir.
- Perbaikan: `MODDIR=${0%/*}` rusak bila script dipanggil tanpa path
  (`sh ipproxy.sh`); sekarang jatuh ke `.`.
- Harness: 2 cek baru (direct vs via proxy) — total 43 cek PASS.

## v1.1 (2026-12-04)

- `SOCKS_IP` boleh **hostname/DDNS**, bukan hanya IP. Di-resolve saat `apply`
  (`getent` → `ping` → `nslookup`), hasilnya disimpan di `resolved.ip`.
- Watchdog me-resolve ulang tiap 10 menit; kalau IP proxy berubah, rule
  dipasang ulang otomatis.
- Watchdog mendeteksi **default route berubah** (pindah Wi-Fi, tethering ⇄ ISP)
  lalu `apply` ulang, tidak perlu `restart` manual.
- `ipproxy.sh publicip` — cetak IP publik yang dipakai keluar; juga muncul di
  `check`.
- `service.sh` menunggu `default route`, bukan menunggu IP proxy bisa di-ping.
- 11 cek harness baru: resolve DDNS berhasil & gagal.

## v1.0 (2026-12-03)

Rilis pertama. **Belum diuji end-to-end di HP** — lihat `TESTING.md`.

- Transparan untuk semua app: TCP lewat `nat OUTPUT` + `REDIRECT` ke
  `ipt2socks -R`; UDP (QUIC) lewat `mangle OUTPUT` + `MARK` + `TPROXY`.
- `ipt2socks` v1.1.4 aarch64 static (musl), tanpa auth.
- `service.sh` menunggu jaringan siap sebelum memasang rule, plus watchdog
  yang melepas rule kalau `ipt2socks` mati.
- `ipproxy.sh`: `status`, `on`, `off`, `restart`, `check`, `log`.
- `selftest.sh` untuk memeriksa dukungan ROM.
- Config: `SOCKS_IP`, `SOCKS_PORT`, `UDP`, `BLOCK_IPV6`, `BYPASS_UIDS`.
- Bebas dari nama tabel policy routing non-numerik (bug Android).
