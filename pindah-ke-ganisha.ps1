<#
  Salin repo magisk-ipproxy ke akun GanishaMGN.

  Pakai:
      powershell -ExecutionPolicy Bypass -File pindah-ke-ganisha.ps1
      powershell -ExecutionPolicy Bypass -File pindah-ke-ganisha.ps1 -Force

  Saat git minta login, masuk sebagai GanishaMGN (browser terbuka otomatis
  lewat Git Credential Manager). Tidak perlu token.

  Prasyarat: repo tujuan sebaiknya sudah ada (github.com/new, private, tanpa
  README). Kalau gh CLI sudah login sebagai GanishaMGN, script ini membuatnya
  sendiri.

  Catatan: transfer otomatis ditolak GitHub untuk akun ini
  ("Repository has already been taken"), jadi jalurnya push, bukan transfer.
#>
param([switch]$Force)

# Native command (git/gh) menulis ke stderr saat gagal. Di PS 5.1 itu jadi
# ErrorRecord, dan 'Stop' membuat script mati sebelum kita bisa memberi pesan
# yang berguna. Jadi native error ditangani manual lewat $LASTEXITCODE.
$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot

if (-not (Test-Path 'module.prop')) { throw "jalankan dari folder repo (module.prop tidak ada)" }
if (-not (Test-Path 'ipproxy.zip')) { throw "ipproxy.zip belum ada - jalankan build.ps1 dulu" }

$target = 'https://github.com/GanishaMGN/magisk-ipproxy.git'
$repo   = 'GanishaMGN/magisk-ipproxy'

function Run([string]$exe, [string[]]$argv) {
    $text = (& $exe @argv 2>&1 | Out-String).Trim()
    $code = $LASTEXITCODE
    return [pscustomobject]@{ Code = $code; Text = $text }
}

# --- 0. sudah di repo git? ---
$r = Run 'git' @('rev-parse', '--is-inside-work-tree')
if ($r.Code -ne 0) { throw "bukan folder git: $($r.Text)" }

# --- 1. remote sementara ---
$r = Run 'git' @('remote')
if ($r.Code -ne 0) { throw "git remote gagal: $($r.Text)" }
if (($r.Text -split "`r?`n") -contains 'ganisha') {
    Run 'git' @('remote', 'remove', 'ganisha') | Out-Null
}
$r = Run 'git' @('remote', 'add', 'ganisha', $target)
if ($r.Code -ne 0) { throw "gagal menambah remote: $($r.Text)" }

# --- 2. kalau gh login sebagai GanishaMGN, buat repo kalau belum ada ---
$me = Run 'gh' @('api', 'user')
if ($me.Code -eq 0) {
    $login = ($me.Text | ConvertFrom-Json).login
    if ($login -eq 'GanishaMGN') {
        $chk = Run 'gh' @('repo', 'view', $repo)
        if ($chk.Code -ne 0) {
            Write-Host "== membuat repo $repo (private) ==" -ForegroundColor Cyan
            $mk = Run 'gh' @('repo', 'create', $repo, '--private')
            if ($mk.Code -ne 0) { throw "gagal membuat repo: $($mk.Text)" }
        }
    } else {
        Write-Host "catatan: gh login sebagai '$login', bukan GanishaMGN." -ForegroundColor Yellow
    }
}

# --- 3. push commit ---
$pushArgs = @('push', 'ganisha', 'main')
if ($Force) { $pushArgs += '--force' }
Write-Host "== push main ke $repo ==" -ForegroundColor Cyan
Write-Host "   login sebagai GanishaMGN kalau diminta." -ForegroundColor Yellow
$r = Run 'git' $pushArgs
Write-Host $r.Text
if ($r.Code -ne 0) {
    if ($r.Text -match 'not found|does not exist|Repository not found|403|denied') {
        Write-Host ""
        Write-Host "Repo tujuan belum ada atau akun tidak punya izin." -ForegroundColor Red
        Write-Host "  1. login sebagai GanishaMGN, buat https://github.com/new -> nama magisk-ipproxy, Private, TANPA README"
        Write-Host "  2. login gh ke akun itu:  gh auth login"
        Write-Host "  3. ulangi script ini"
    } elseif ($r.Text -match 'rejected|non-fast-forward|fetch first') {
        Write-Host ""
        Write-Host "Repo tujuan sudah berisi commit lain. Ulangi dengan -Force:" -ForegroundColor Red
        Write-Host "  powershell -ExecutionPolicy Bypass -File pindah-ke-ganisha.ps1 -Force"
    }
    throw "push gagal (exit $($r.Code))"
}

# --- 4. push tag ---
Write-Host "== push tag ==" -ForegroundColor Cyan
$r = Run 'git' @('push', 'ganisha', '--tags')
Write-Host $r.Text
if ($r.Code -ne 0) { Write-Warning "tag gagal. Ulangi manual: git push ganisha --tags" }

# --- 5. sisa langkah ---
Write-Host ""
Write-Host "KODE SUDAH PINDAH." -ForegroundColor Green
Write-Host ""
Write-Host "Sisa 2 langkah (jalankan setelah 'gh auth login' sebagai GanishaMGN):" -ForegroundColor Cyan
Write-Host "  gh release create v1.0 ipproxy.zip --repo $repo --title `"v1.0 - proxy SOCKS5 transparan (belum dites di perangkat)`" --notes-file TESTING.md --prerelease"
Write-Host "  gh issue create --repo $repo --title `"Belum teruji end-to-end di perangkat`" --body-file TESTING.md"
Write-Host ""
Write-Host "Terakhir: module.prop + update.json masih menunjuk abdrsalbayan-ra." -ForegroundColor Yellow
Write-Host "Ganti ke GanishaMGN, rebuild (build.ps1), lalu upload ulang aset release:"
Write-Host "  gh release upload v1.0 ipproxy.zip --repo $repo --clobber"
