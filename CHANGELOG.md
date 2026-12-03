# Changelog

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
