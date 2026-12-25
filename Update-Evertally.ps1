# Update-Evertally.ps1: pulls the latest Evertally from GitHub and copies it into this PC's WoW AddOns folder.
# Run it on every PC you play on (double-click Update-Evertally.bat). Needs Git for Windows (https://git-scm.com/download/win).
# It also installs Evertally the first time. Run it again whenever you want the newest version.
param([string]$AddOns = "")
$ErrorActionPreference = "Stop"
$repoUrl = "https://github.com/lilsmashgaming/wow-addons.git"
$cache = Join-Path $env:LOCALAPPDATA "EvertallyUpdate\wow-addons"

function Find-AddOns {
    $roots = @("C:\Program Files (x86)\World of Warcraft", "C:\Program Files\World of Warcraft", "D:\World of Warcraft", "D:\Games\World of Warcraft", "E:\World of Warcraft")
    foreach ($r in $roots) {
        foreach ($sub in @("_forever_", "_classic_era_", "_classic_", "_retail_")) {
            $p = Join-Path $r "$sub\Interface\AddOns"
            if (Test-Path (Join-Path $p "Evertally")) { return $p }
        }
    }
    # first install: no Evertally yet, so take the WoW Forever AddOns folder (or the first game folder that has one)
    foreach ($r in $roots) {
        foreach ($sub in @("_forever_", "_classic_era_", "_classic_", "_retail_")) {
            $p = Join-Path $r "$sub\Interface\AddOns"
            if (Test-Path $p) { return $p }
        }
    }
    return $null
}

if (-not $AddOns) { $AddOns = Find-AddOns }
if (-not $AddOns) { $AddOns = Read-Host "Could not find WoW. Paste the full path of your ...\Interface\AddOns folder" }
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
