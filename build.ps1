<#
  Build zip modul Magisk ip-proxy.
  Unduh ipt2socks aarch64 (musl, static) sekali, lalu bungkus jadi .zip.

  pakai: powershell -ExecutionPolicy Bypass -File build.ps1
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$bin  = Join-Path $here 'bin\ipt2socks'
$url  = 'https://github.com/zfl9/ipt2socks/releases/download/v1.1.4/ipt2socks%40aarch64-linux-musl%40generic%2Bv8a'

New-Item -ItemType Directory -Force (Join-Path $here 'bin') | Out-Null
if (-not (Test-Path $bin)) {
    Write-Host "unduh ipt2socks..."
    Invoke-WebRequest -Uri $url -OutFile $bin -UseBasicParsing
}
$size = (Get-Item $bin).Length
if ($size -lt 100000) { throw "ipt2socks tidak valid ($size byte)" }
$sha = (Get-FileHash $bin -Algorithm SHA256).Hash
Write-Host "ipt2socks: $size byte  sha256 $sha"

$out = Join-Path $here 'ipproxy.zip'
if (Test-Path $out) { Remove-Item $out }

# Zip dengan isi di root (bukan folder pembungkus) - syarat Magisk.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::Open($out, 'Create')
try {
    Get-ChildItem $here -Recurse -File | Where-Object {
        $_.Name -notin @('ipproxy.zip', 'build.ps1', 'README.md', 'test-offline.sh')
    } | ForEach-Object {
        $name = $_.FullName.Substring($here.Length + 1).Replace('\', '/')
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $name) | Out-Null
    }
} finally { $zip.Dispose() }

Write-Host "OK: $out ($((Get-Item $out).Length) byte)"
