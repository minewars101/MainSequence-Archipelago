# Installs UE4SS v4.0.0 + MainSequenceAP Lua mods into the Main Sequence install.
# Adds only: Win64\dwmapi.dll and Win64\ue4ss\ . Undo with uninstall-mod.ps1.
#   -Mods  which mods from src\ue4ss to install and enable (default: the AP bridge only).
#          Add APSpike for the research/debug probes (Ctrl+F5..F10). Mods not listed are disabled.
#   -GameWin64  the game's Win64 folder; found through Steam when omitted (see find-game.ps1).
param(
    [string[]]$Mods = @('MainSequenceAP'),
    [string]$GameWin64 = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'find-game.ps1')
if (-not $GameWin64) { $GameWin64 = Find-MainSequenceWin64 }
if (-not $GameWin64) { throw 'Main Sequence not found in any Steam library. Pass -GameWin64 "<game folder>\Windows\MainSequence\Binaries\Win64".' }
$ue4ss = Join-Path $root 'tools\ue4ss-v4.0.0\extracted'
if (-not (Test-Path (Join-Path $ue4ss 'dwmapi.dll'))) { throw 'UE4SS is missing; run scripts\setup-dev.ps1 first.' }
$ourMods = @('MainSequenceAP', 'APSpike')
# 'powershell -File' passes "-Mods A,B" as one string; split it.
$Mods = @($Mods | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

if (-not (Test-Path (Join-Path $GameWin64 'MainSequence-Win64-Shipping.exe'))) { throw "Game exe not found in $GameWin64" }
if (Get-Process -Name 'MainSequence*' -ErrorAction SilentlyContinue) { throw 'Close the game first.' }
foreach ($m in $Mods) { if ($m -notin $ourMods) { throw "Unknown mod '$m'. Known: $($ourMods -join ', ')" } }

$proxy = Join-Path $GameWin64 'dwmapi.dll'
$dest = Join-Path $GameWin64 'ue4ss'
$marker = Join-Path $dest '.mainsequenceap-installed'
if ((Test-Path $proxy) -and -not (Test-Path $marker)) { throw "dwmapi.dll already exists and was not installed by this script; refusing to overwrite." }

Copy-Item (Join-Path $ue4ss 'dwmapi.dll') $proxy -Force
Copy-Item (Join-Path $ue4ss 'ue4ss') $GameWin64 -Recurse -Force

# Mod files (re-copied on every run so edits in src/ are picked up).
foreach ($m in $Mods) {
    $modDest = Join-Path $dest "Mods\$m"
    New-Item -ItemType Directory -Force $modDest | Out-Null
    if ($m -eq 'APSpike') { New-Item -ItemType Directory -Force (Join-Path $modDest 'out') | Out-Null }
    Copy-Item (Join-Path $root "src\ue4ss\$m\Scripts") $modDest -Recurse -Force
}

# mods.txt: enable listed mods, disable our other mods (entries must stay above the Keybinds line).
$modsTxt = Join-Path $dest 'Mods\mods.txt'
$pattern = '^\s*(' + ($ourMods -join '|') + ')\s*:'
$lines = @(Get-Content $modsTxt | Where-Object { $_ -notmatch $pattern })
$i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match 'Built-in keybinds' })
if ($i -lt 0) { $i = $lines.Count }
$entries = $ourMods | ForEach-Object { "$_ : $(if ($_ -in $Mods) { 1 } else { 0 })" }
$before = if ($i -gt 0) { @($lines[0..($i - 1)]) } else { @() }
$after = if ($i -lt $lines.Count) { @($lines[$i..($lines.Count - 1)]) } else { @() }
Set-Content -Path $modsTxt -Value ($before + $entries + $after) -Encoding ascii

Set-Content -Path $marker -Value "Installed by MainSequenceAP install-mod.ps1 on $(Get-Date -Format s)" -Encoding ascii
Write-Output "Installed UE4SS + $($Mods -join ', ') into $GameWin64"
