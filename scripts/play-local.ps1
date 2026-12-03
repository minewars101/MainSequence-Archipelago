# One-command local playtest: generate a solo seed, start an AP server, open the client.
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\play-local.ps1 [-Yaml config\MainSequence.yaml] [-Port 38281] [-Seed 0]
# Then install the mod (install-mod.ps1), start the game and load a NEW save for AP.
# Close the two console windows to stop. Seeds are kept in tools\local-seeds\.
param(
    [string]$Yaml = 'config\MainSequence.yaml',
    [int]$Port = 38281,
    [int]$Seed = 0
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$ap = Join-Path $root 'tools\archipelago-src\Archipelago'
$py = Join-Path $ap '.venv\Scripts\python.exe'
if (-not (Test-Path $py)) { throw "Archipelago venv missing: run scripts\setup-dev.ps1 first." }
if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) { throw "Port $Port is already in use." }

# Fresh copy of the world into the checkout (and no packaged duplicate in custom_worlds).
Remove-Item (Join-Path $ap 'custom_worlds\mainsequence.apworld') -ErrorAction SilentlyContinue
$dest = Join-Path $ap 'worlds\mainsequence'
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
Copy-Item (Join-Path $root 'apworld\mainsequence') $dest -Recurse

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$work = Join-Path $root "tools\local-seeds\$stamp"
New-Item -ItemType Directory -Force (Join-Path $work 'players') | Out-Null
Copy-Item (Join-Path $root $Yaml) (Join-Path $work 'players')

$env:SKIP_REQUIREMENTS_UPDATE = '1'
$genArgs = @('Generate.py', '--player_files_path', (Join-Path $work 'players'), '--outputpath', $work, '--spoiler', '2')
if ($Seed) { $genArgs += @('--seed', "$Seed") }
Push-Location $ap
try {
    $ErrorActionPreference = 'Continue'   # other worlds print import errors on stderr
    & $py @genArgs 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
    $zip = Get-ChildItem $work -Filter 'AP_*.zip' | Select-Object -First 1
    if (-not $zip) { throw "Generation failed; see $ap\logs" }
    Write-Output "Seed: $($zip.FullName)"

    Start-Process -FilePath $py -WorkingDirectory $ap -ArgumentList @('MultiServer.py', '--host', '127.0.0.1', '--port', "$Port", "`"$($zip.FullName)`"")
    Start-Sleep -Seconds 4
    $name = (Select-String -Path (Join-Path $root $Yaml) -Pattern '^name:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    Start-Process -FilePath $py -WorkingDirectory $ap -ArgumentList @('-c', '"import sys; from worlds.mainsequence.client import launch; launch(*sys.argv[1:])"', '--connect', "127.0.0.1:$Port", '--name', $name, '--nogui')
    Write-Output "Server and client started (slot '$name', port $Port). Spoiler log is in $work."
} finally { Pop-Location }
