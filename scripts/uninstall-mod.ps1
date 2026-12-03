# Removes what install-mod.ps1 added. Copies APSpike output, dumps and UE4SS.log to backups\ first.
#   -GameWin64  the game's Win64 folder; found through Steam when omitted (see find-game.ps1).
param(
    [string]$GameWin64 = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'find-game.ps1')
if (-not $GameWin64) { $GameWin64 = Find-MainSequenceWin64 }
if (-not $GameWin64) { throw 'Main Sequence not found in any Steam library. Pass -GameWin64 "<game folder>\Windows\MainSequence\Binaries\Win64".' }
$dest = Join-Path $GameWin64 'ue4ss'
if (-not (Test-Path (Join-Path $dest '.mainsequenceap-installed'))) { throw 'No install marker found; nothing removed.' }
if (Get-Process -Name 'MainSequence*' -ErrorAction SilentlyContinue) { throw 'Close the game first.' }

$keep = Join-Path $root ("backups\spike-output-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $keep | Out-Null
$out = Join-Path $dest 'Mods\APSpike\out'
if (Test-Path $out) { Copy-Item "$out\*" $keep -Recurse }
Get-ChildItem $GameWin64 -Recurse -File -Include *.usmap, *.jmap, UE4SS.log -ErrorAction SilentlyContinue |
    ForEach-Object { Copy-Item $_.FullName $keep }
Write-Output "Saved spike output to $keep"
Remove-Item (Join-Path $GameWin64 'dwmapi.dll') -Force
Remove-Item $dest -Recurse -Force
Write-Output 'UE4SS removed; game folder restored.'
