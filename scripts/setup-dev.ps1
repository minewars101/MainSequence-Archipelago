# Sets up the developer tools that are not in the repository (tools\ is git-ignored):
#   tools\archipelago-src\Archipelago   Archipelago 0.6.8 source + .venv (Python 3.12, headless + WebHost + pytest)
#   tools\ue4ss-v4.0.0\extracted        RE-UE4SS v4.0.0 (for install-mod.ps1 and package.ps1)
# Needs uv (https://docs.astral.sh/uv/). Safe to rerun: finished parts are skipped.
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\setup-dev.ps1
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is very slow with the progress bar
$root = Split-Path $PSScriptRoot -Parent
$tools = Join-Path $root 'tools'

$AP_VERSION = '0.6.8'
$AP_URL = "https://github.com/ArchipelagoMW/Archipelago/archive/refs/tags/$AP_VERSION.zip"
$UE4SS_URL = 'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip'
# GUI and Windows-only packages the tests and the nogui client do not need.
$SKIP_REQUIREMENTS = 'kivy|kivymd|pyshortcuts|Pymem'

if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { throw 'uv is not installed: https://docs.astral.sh/uv/getting-started/installation/' }

function Get-Download($url, $file) {
    if (Test-Path $file) { return }
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    Write-Output "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile "$file.part" -UseBasicParsing
    Move-Item "$file.part" $file
}

# 1. Archipelago source.
$apDir = Join-Path $tools 'archipelago-src'
$ap = Join-Path $apDir 'Archipelago'
if (-not (Test-Path (Join-Path $ap 'Generate.py'))) {
    $zip = Join-Path $apDir "ap-$AP_VERSION.zip"
    Get-Download $AP_URL $zip
    $tmp = Join-Path $apDir '_extract'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    Expand-Archive $zip $tmp
    $top = Get-ChildItem $tmp -Directory | Select-Object -First 1   # e.g. Archipelago-0.6.8
    Move-Item $top.FullName $ap
    Remove-Item $tmp -Recurse -Force
}

# 2. Python environment (headless requirements + pytest).
$py = Join-Path $ap '.venv\Scripts\python.exe'
if (-not (Test-Path $py)) {
    Push-Location $ap
    try {
        uv venv .venv --python 3.12
        $req = Join-Path $ap '.venv\requirements-headless.txt'
        Get-Content (Join-Path $ap 'requirements.txt') |
            Where-Object { $_ -notmatch "^\s*($SKIP_REQUIREMENTS)\b" } |
            Set-Content $req -Encoding ascii
        uv pip install --python $py -r $req -r (Join-Path $ap 'WebHostLib\requirements.txt') pytest
    } finally { Pop-Location }
}

# 3. UE4SS.
$ue4ssDir = Join-Path $tools 'ue4ss-v4.0.0'
$extracted = Join-Path $ue4ssDir 'extracted'
if (-not (Test-Path (Join-Path $extracted 'dwmapi.dll'))) {
    $zip = Join-Path $ue4ssDir 'UE4SS_v4.0.0.zip'
    Get-Download $UE4SS_URL $zip
    Expand-Archive $zip $extracted -Force
}

Write-Output "Archipelago $AP_VERSION : $ap"
Write-Output "UE4SS v4.0.0      : $extracted"
Write-Output 'Next: powershell -ExecutionPolicy Bypass -File .\scripts\test-apworld.ps1 -E2E'
