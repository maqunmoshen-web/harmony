# Renders design/preview.html to design/preview.png with an installed Chromium browser.
param(
  [string]$Out = (Join-Path $PSScriptRoot 'preview.png')
)

$ErrorActionPreference = 'Stop'

$candidates = @(
  "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
  "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
)
$browser = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $browser) {
  throw 'No Chromium browser found. Install Microsoft Edge or Google Chrome, or open design/preview.html manually.'
}

$html = Join-Path $PSScriptRoot 'preview.html'
if (-not (Test-Path $html)) {
  throw "Missing design source: $html"
}

$uri = ([System.Uri]$html).AbsoluteUri
& $browser --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 `
  --window-size=1500,1180 --virtual-time-budget=2500 "--screenshot=$Out" $uri | Out-Null

if (-not (Test-Path $Out)) {
  throw "Screenshot was not created: $Out"
}
$file = Get-Item $Out
Write-Host "Rendered $($file.FullName) ($($file.Length) bytes)"
