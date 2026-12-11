# Starts NeuroLink for Connect (two laptops talking to each other).
#
#   .\start_neurolink.ps1            -> this laptop + other laptops on the same Wi-Fi
#   .\start_neurolink.ps1 -Public    -> also prints a public https:// link (Cloudflare)
#
# Why -Public: browsers only allow the microphone and camera on https:// pages
# or on localhost. A second laptop opening http://192.168.x.x can use Deaf mode
# (text) but NOT Vocal mode (mic) or EyeUnlock (camera). The https link fixes that.
param(
  [int]$Port = 8765,
  [switch]$Public,
  [switch]$Build
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

if ($Build -or -not (Test-Path (Join-Path $root 'build\web\index.html'))) {
  Write-Host 'Building the web app (flutter build web)...'
  Push-Location $root
  flutter build web --release
  Pop-Location
}

$server = Start-Process python -ArgumentList @("`"$root\server\neurolink_server.py`"", '--port', $Port) -PassThru -NoNewWindow
Start-Sleep -Seconds 1
Write-Host ''
Write-Host "NeuroLink is running:  http://localhost:$Port" -ForegroundColor Green

if ($Public) {
  $cf = Get-Command cloudflared -ErrorAction SilentlyContinue
  if (-not $cf) {
    $guess = 'C:\Program Files (x86)\cloudflared\cloudflared.exe'
    if (Test-Path $guess) { $cf = $guess } else { $cf = $null }
  } else { $cf = $cf.Source }
  if (-not $cf) {
    Write-Host 'cloudflared is not installed: winget install Cloudflare.cloudflared' -ForegroundColor Yellow
  } else {
    Write-Host 'Starting a public https link (look for https://....trycloudflare.com below).' -ForegroundColor Cyan
    Write-Host 'Open THAT link on both laptops, then use Connect.' -ForegroundColor Cyan
    & $cf tunnel --url "http://localhost:$Port"
  }
}

Write-Host 'Press Ctrl+C to stop.'
try { Wait-Process -Id $server.Id } finally { if (-not $server.HasExited) { Stop-Process -Id $server.Id } }
