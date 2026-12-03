# Builds a player release into dist\MainSequenceAP-<version>\ and dist\MainSequenceAP-<version>.zip:
#   mainsequence.apworld          (official "Build APWorlds" component)
#   Main Sequence.yaml            (official options template)
#   MainSequenceAP-mod-<v>.zip    (UE4SS 4.0.0 + MainSequenceAP bridge; extract into Win64)
#   SETUP.md                      (apworld\mainsequence\docs\setup_en.md, also the website guide)
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\package.ps1 [-SkipTests]
param([switch]$SkipTests)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$ap = Join-Path $root 'tools\archipelago-src\Archipelago'
$py = Join-Path $ap '.venv\Scripts\python.exe'
$ue4ss = Join-Path $root 'tools\ue4ss-v4.0.0\extracted'
if (-not (Test-Path $py)) { throw "Archipelago venv missing: run scripts\setup-dev.ps1 first." }

# PS 5.1 Compress-Archive writes '\' into entry names, which some extractors turn into flat
# file names. Build zips with .NET and '/' separators instead.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
function New-ZipFromFolder([string]$Folder, [string]$ZipPath) {
    if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
    $base = (Resolve-Path $Folder).Path.TrimEnd('\') + '\'
    $zip = [IO.Compression.ZipFile]::Open($ZipPath, 'Create')
    try {
        Get-ChildItem $Folder -Recurse -File | ForEach-Object {
            $name = $_.FullName.Substring($base.Length).Replace('\', '/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $name, 'Optimal')
        }
    } finally { $zip.Dispose() }
}

$version = (Get-Content (Join-Path $root 'apworld\mainsequence\archipelago.json') -Raw | ConvertFrom-Json).world_version
$modVersion = (Select-String -Path (Join-Path $root 'src\ue4ss\MainSequenceAP\Scripts\main.lua') -Pattern 'MOD_VERSION = "([^"]+)"').Matches[0].Groups[1].Value
if ($modVersion -ne $version) { throw "Version mismatch: apworld $version, mod $modVersion. Bump both." }

if (-not $SkipTests) {
    & powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'test-apworld.ps1') -E2E
    if ($LASTEXITCODE) { throw 'Tests failed; not packaging.' }
}

$out = Join-Path $root "dist\MainSequenceAP-$version"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null

# 1. apworld + options template, built by Archipelago itself.
$dest = Join-Path $ap 'worlds\mainsequence'
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
Copy-Item (Join-Path $root 'apworld\mainsequence') $dest -Recurse
Get-ChildItem $dest -Recurse -Directory -Filter '__pycache__' | Remove-Item -Recurse -Force
$tmpl = Join-Path $root 'dist\_templates'
if (Test-Path $tmpl) { Remove-Item $tmpl -Recurse -Force }
$env:SKIP_REQUIREMENTS_UPDATE = '1'
Push-Location $ap
try {
    $ErrorActionPreference = 'Continue'   # other worlds print import errors on stderr
    $buildPy = @"
import sys
import worlds
from worlds.LauncherComponents import components
next(c for c in components if c.display_name == 'Build APWorlds').func('Main Sequence', '--skip_open_folder')
from Options import generate_yaml_templates
generate_yaml_templates(sys.argv[1], False)
"@
    & $py -c $buildPy $tmpl 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
} finally { Pop-Location }
Copy-Item (Join-Path $ap 'build\apworlds\mainsequence.apworld') $out
Copy-Item (Join-Path $tmpl 'Main Sequence.yaml') $out
Remove-Item $tmpl -Recurse -Force

# 2. Game mod zip: contents go straight into ...\Binaries\Win64\
$stage = Join-Path $root 'dist\_modstage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item (Join-Path $ue4ss 'dwmapi.dll') $stage
Copy-Item (Join-Path $ue4ss 'ue4ss') $stage -Recurse
$modDest = Join-Path $stage 'ue4ss\Mods\MainSequenceAP'
New-Item -ItemType Directory -Force $modDest | Out-Null
Copy-Item (Join-Path $root 'src\ue4ss\MainSequenceAP\Scripts') $modDest -Recurse
$modsTxt = Join-Path $stage 'ue4ss\Mods\mods.txt'
$lines = @(Get-Content $modsTxt)
$i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match 'Built-in keybinds' })
Set-Content -Path $modsTxt -Encoding ascii -Value (@($lines[0..($i - 1)]) + 'MainSequenceAP : 1' + @($lines[$i..($lines.Count - 1)]))
Set-Content -Path (Join-Path $stage 'MainSequenceAP-README.txt') -Encoding ascii -Value @(
    "MainSequenceAP $version - extract into: <Main Sequence>\Windows\MainSequence\Binaries\Win64\",
    'so that dwmapi.dll and the ue4ss folder sit next to MainSequence-Win64-Shipping.exe.',
    'Uninstall: delete dwmapi.dll and the ue4ss folder. See SETUP.md in the release for the full guide.',
    'Includes RE-UE4SS 4.0.0 (MIT licence, see ue4ss\LICENSE): https://github.com/UE4SS-RE/RE-UE4SS')
New-ZipFromFolder $stage (Join-Path $out "MainSequenceAP-mod-$version.zip")
Remove-Item $stage -Recurse -Force

# 3. Guide + single release zip.
Copy-Item (Join-Path $root 'apworld\mainsequence\docs\setup_en.md') (Join-Path $out 'SETUP.md')
Copy-Item (Join-Path $root 'DISCLOSURE.md') (Join-Path $out 'DISCLOSURE.md')
Copy-Item (Join-Path $root 'LICENSE') (Join-Path $out 'LICENSE.txt')
$zip = Join-Path $root "dist\MainSequenceAP-$version.zip"
New-ZipFromFolder $out $zip
Get-ChildItem $out | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Output
Write-Output "Release: $zip"
