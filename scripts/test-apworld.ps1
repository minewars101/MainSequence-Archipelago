# Copies apworld/mainsequence into the local Archipelago checkout and runs its tests
# (plus Archipelago's generic world tests for it).
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\test-apworld.ps1 [-Build] [-E2E] [-PytestArgs "-k name"]
#   -E2E  also runs scripts/e2e_client_test.py (real server + client, fake mod)
param([switch]$Build, [switch]$E2E, [string]$PytestArgs = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$ap = Join-Path $root 'tools\archipelago-src\Archipelago'
$py = Join-Path $ap '.venv\Scripts\python.exe'
if (-not (Test-Path $py)) { throw "Archipelago venv missing: run scripts\setup-dev.ps1 first." }

if ($Build) { & python -I (Join-Path $root 'scripts\build_logic.py'); if ($LASTEXITCODE) { exit $LASTEXITCODE } }

# A packaged copy in custom_worlds would register "Main Sequence" twice.
Remove-Item (Join-Path $ap 'custom_worlds\mainsequence.apworld') -ErrorAction SilentlyContinue
$dest = Join-Path $ap 'worlds\mainsequence'
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
Copy-Item (Join-Path $root 'apworld\mainsequence') $dest -Recurse

$env:SKIP_REQUIREMENTS_UPDATE = '1'   # else ModuleUpdate (imported by WebHost) tries to pip-install
Push-Location $ap
try {
    # Archipelago's website tests (docs, option presets, descriptions) check every world,
    # ours included; they need the WebHostLib requirements (setup-dev.ps1 installs them).
    $pyArgs = @('-m', 'pytest', '-q', 'worlds/mainsequence/test', 'test/webhost/test_docs.py',
        'test/webhost/test_descriptions.py', 'test/webhost/test_option_presets.py')
    if ($PytestArgs) { $pyArgs += $PytestArgs.Split(' ') }
    & $py @pyArgs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    if ($E2E) {
        $ErrorActionPreference = 'Continue'  # PS 5.1 turns native stderr lines into errors under 'Stop'
        $out = & $py (Join-Path $root 'scripts\e2e_client_test.py') 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
        # Other worlds in the checkout print import errors for their own missing deps; hide them.
        $out | Select-String '^(generated|connected|after|all |different|rank|\d+ tree|E2E|FAIL|client log)|Error: (?!No module)' | ForEach-Object Line
        exit $code
    }
    exit 0
} finally { Pop-Location }
