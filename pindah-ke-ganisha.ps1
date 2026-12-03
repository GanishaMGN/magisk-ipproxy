<#
  Salin repo magisk-ipproxy dari akun ini ke akun GanishaMGN.

  Pakai:
      powershell -ExecutionPolicy Bypass -File pindah-ke-ganisha.ps1
      powershell -ExecutionPolicy Bypass -File pindah-ke-ganisha.ps1 -Force   # kalau repo tujuan sudah ada isinya

  Saat git minta login, masuk sebagai GanishaMGN (browser terbuka otomatis
  lewat Git Credential Manager). Tidak perlu membuat token.

  Prasyarat: repo tujuan WAJIB sudah ada (buat di github.com/new, private,
  tanpa README). Transfer otomatis tidak bisa: GitHub menolak dengan
  "Repository has already been taken" untuk akun ini.

  Setelah push berhasil, jalankan 3 perintah di akhir untuk memindahkan
  release + tag + issue.
#>
param([switch]$Force)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$target = 'https://github.com/GanishaMGN/magisk-ipproxy.git'
$repo   = 'GanishaMGN/magisk-ipproxy'

# 0. sanity
if (-not (Test-Path 'module.prop')) { throw "jalankan dari folder repo (module.prop tidak ada)" }
$zip = 'ipproxy.zip'
if (-not (Test-Path $zip)) { throw "$zip belum ada - jalankan build.ps1 dulu" }

# 1. remote sementara
git remote remove ganisha 2>$null
git remote add ganisha $target

# 2. push branch + tag
$pushArgs = @('push', 'ganisha', 'main')
if ($Force) { $pushArgs += '--force' }
Write-Host "== push commit ke $repo ==" -ForegroundColor Cyan
Write-Host "   login sebagai GanishaMGN kalau diminta." -ForegroundColor Yellow
& git @pushArgs
if ($LASTEXITCODE -ne 0) {
    throw "push ditolak. Kalau repo tujuan sudah berisi commit lain, ulangi dengan -Force."
}

Write-Host "== push tag ==" -ForegroundColor Cyan
& git push ganisha --tags
if ($LASTEXITCODE -ne 0) { Write-Warning "tag gagal; ulangi: git push ganisha --tags" }

Write-Host ""
Write-Host "SELESAI untuk kode. Sisa 3 langkah (butuh gh login sebagai GanishaMGN):" -ForegroundColor Green
Write-Host "  gh release create v1.0 $zip --repo $repo --title 'v1.0 - proxy SOCKS5 transparan (belum dites di perangkat)' --notes-file TESTING.md --prerelease"
Write-Host "  gh issue create --repo $repo --title 'Belum teruji end-to-end di perangkat' --body-file TESTING.md"
Write-Host ""
Write-Host "Jangan lupa: module.prop + update.json masih menunjuk abdrsalbayan-ra." -ForegroundColor Yellow
Write-Host "Ganti 'abdrsalbayan-ra' -> 'GanishaMGN', rebuild zip, lalu upload ulang aset release."
