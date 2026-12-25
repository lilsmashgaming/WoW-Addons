# Update-Evertally.ps1: pulls the latest Evertally from GitHub and copies it into this PC's WoW AddOns folder.
# Run it on every PC you play on (double-click Update-Evertally.bat). Needs Git for Windows (https://git-scm.com/download/win).
# It also installs Evertally the first time. Run it again whenever you want the newest version.
param([string]$AddOns = "")
$ErrorActionPreference = "Stop"
$repoUrl = "https://github.com/lilsmashgaming/wow-addons.git"
$cache = Join-Path $env:LOCALAPPDATA "EvertallyUpdate\wow-addons"

# the WoW AddOns folder: the one used last time, else where Evertally already is, else the WoW Forever one.
# Looks where Blizzard's installer recorded WoW, then the usual folders on every drive this PC has
# (plain string paths: Join-Path stops with an error on a drive letter the PC does not have).
function Find-AddOns {
    if ($false) { $p = (Get-Content $saved -Raw).Trim(); if ($p -and (Test-Path $p)) { return $p } }
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($key in @("HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft", "HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft")) {
        try {
            $ip = (Get-ItemProperty -Path $key -ErrorAction Stop).InstallPath
            if ($ip) { $roots.Add((Split-Path ($ip.TrimEnd('\')) -Parent)); $roots.Add($ip.TrimEnd('\')) }
        } catch {}
    }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        if ($d.DriveType -ne "Fixed" -or -not $d.IsReady) { continue }
        foreach ($rel in @("Program Files (x86)\World of Warcraft", "Program Files\World of Warcraft", "World of Warcraft",
                           "Games\World of Warcraft", "Battle.net\World of Warcraft", "Program Files (x86)\Battle.net\World of Warcraft")) {
            $roots.Add($d.RootDirectory.FullName + $rel)
        }
    }
    $subs = @("_forever_", "_classic_era_", "_classic_", "_retail_")
    foreach ($r in $roots) { foreach ($s in $subs) { $p = "$r\$s\Interface\AddOns"; if (Test-Path -LiteralPath "$p\Evertally") { return $p } } }
    foreach ($r in $roots) { foreach ($s in $subs) { $p = "$r\$s\Interface\AddOns"; if (Test-Path -LiteralPath $p) { return $p } } }
    return $null
}

if (-not $AddOns) { $AddOns = Find-AddOns }
if (-not $AddOns) { $AddOns = Read-Host "Could not find WoW. Paste the full path of your ...\Interface\AddOns folder" }
$AddOns = "$AddOns".Trim().Trim('"')      # "Copy as path" in Explorer adds quotes
if (-not (Test-Path $AddOns)) { Write-Host "That folder does not exist: $AddOns" -ForegroundColor Red; exit 1 }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Host "Git is not installed. Get it from https://git-scm.com/download/win and run this again." -ForegroundColor Red; exit 1 }

Write-Host "Getting the latest Evertally..."
if (Test-Path (Join-Path $cache ".git")) {
    git -C $cache fetch --quiet origin main
    git -C $cache reset --hard --quiet origin/main
} else {
    New-Item -ItemType Directory -Force -Path (Split-Path $cache) | Out-Null
    git clone --quiet $repoUrl $cache
}
if ($LASTEXITCODE -ne 0) { Write-Host "Could not reach GitHub. Check that you are signed in." -ForegroundColor Red; exit 1 }

$src = Join-Path $cache "Evertally"
$dst = Join-Path $AddOns "Evertally"
if (-not (Test-Path (Join-Path $src "Evertally.toc"))) { Write-Host "The download has no Evertally folder." -ForegroundColor Red; exit 1 }

# mirror the addon; keep your own "Claude outputs" and tools folders, drop files that no longer exist upstream
robocopy $src $dst /MIR /XD "Claude outputs" "tools" ".git" /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Host "Copy failed (code $LASTEXITCODE). Try running as administrator." -ForegroundColor Red; exit 1 }

$ver = (Select-String -Path (Join-Path $dst "Evertally.toc") -Pattern "^## Version:\s*(.+)$").Matches.Groups[1].Value
$sha = (git -C $cache rev-parse --short HEAD)
Write-Host "Evertally $ver ($sha) is now in $dst" -ForegroundColor Green
Write-Host "In game, type /reload to load it."
