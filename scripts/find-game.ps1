# Finds Main Sequence's Win64 folder (the one with MainSequence-Win64-Shipping.exe).
# Dot-source it, then call Find-MainSequenceWin64. Order:
#   1. the MAINSEQUENCE_WIN64 environment variable, if set;
#   2. every Steam library listed in Steam's libraryfolders.vdf (Steam path from the registry).
# Returns $null when the game is not found; callers then ask for -GameWin64.

function Find-MainSequenceWin64 {
    $rel = 'steamapps\common\Main Sequence\Windows\MainSequence\Binaries\Win64'
    $exe = 'MainSequence-Win64-Shipping.exe'

    if ($env:MAINSEQUENCE_WIN64 -and (Test-Path (Join-Path $env:MAINSEQUENCE_WIN64 $exe))) {
        return $env:MAINSEQUENCE_WIN64
    }

    $steamRoots = @()
    foreach ($key in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $p = Get-ItemProperty -Path $key -ErrorAction Stop
            foreach ($name in 'SteamPath', 'InstallPath') {
                if ($p.$name) { $steamRoots += ($p.$name -replace '/', '\') }
            }
        } catch {}
    }

    $libraries = @()
    foreach ($root in ($steamRoots | Select-Object -Unique)) {
        $libraries += $root
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libraries += ($m.Groups[1].Value -replace '\\\\', '\')
            }
        }
    }

    foreach ($lib in ($libraries | Select-Object -Unique)) {
        $candidate = Join-Path $lib $rel
        if (Test-Path (Join-Path $candidate $exe)) { return $candidate }
    }
    return $null
}
