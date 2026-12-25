# Install-Evertally.ps1: install or update Evertally with one double-click (Install-Evertally.bat).
#   It shows the version you have and the newest one on GitHub, and asks before changing anything.
#   Nothing runs in the background; run it again whenever you want to check for an update.
# Needs nothing installed (no Git, no GitHub account). Works only while the GitHub repository is public.
param([string]$AddOns = "")
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"          # the download progress bar makes Invoke-WebRequest very slow
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$zipUrl = "https://github.com/lilsmashgaming/WoW-Addons/archive/refs/heads/main.zip"
$tocUrl = "https://raw.githubusercontent.com/lilsmashgaming/WoW-Addons/main/Evertally/Evertally.toc"
$saved  = Join-Path $env:LOCALAPPDATA "EvertallyUpdate\addons-folder.txt"

function Done($code) { Write-Host ""; Read-Host "Press Enter to close" | Out-Null; exit $code }

# the version written in a .toc file's "## Version:" line ("" when missing)
function TocVersion($text) {
    $m = [regex]::Match($text, "(?m)^## Version:\s*(.+?)\s*$")
    if ($m.Success) { return $m.Groups[1].Value } else { return "" }
}

# the WoW AddOns folder: the one used last time, else where Evertally already is, else the WoW Forever one
function Find-AddOns {
    if (Test-Path $saved) { $p = (Get-Content $saved -Raw).Trim(); if ($p -and (Test-Path $p)) { return $p } }
    $roots = @("C:\Program Files (x86)\World of Warcraft", "C:\Program Files\World of Warcraft", "D:\World of Warcraft",
               "D:\Games\World of Warcraft", "E:\World of Warcraft", "D:\Program Files (x86)\World of Warcraft")
    $subs = @("_forever_", "_classic_era_", "_classic_", "_retail_")
    foreach ($r in $roots) { foreach ($s in $subs) { $p = Join-Path $r "$s\Interface\AddOns"; if (Test-Path (Join-Path $p "Evertally")) { return $p } } }
    foreach ($r in $roots) { foreach ($s in $subs) { $p = Join-Path $r "$s\Interface\AddOns"; if (Test-Path $p) { return $p } } }
    return $null
}

Write-Host "Evertally installer" -ForegroundColor Yellow
Write-Host ""

if (-not $AddOns) { $AddOns = Find-AddOns }
if (-not $AddOns) { $AddOns = Read-Host "Could not find World of Warcraft. Paste the full path of your ...\_forever_\Interface\AddOns folder" }
if (-not (Test-Path $AddOns)) { Write-Host "That folder does not exist: $AddOns" -ForegroundColor Red; Done 1 }
New-Item -ItemType Directory -Force -Path (Split-Path $saved) | Out-Null
Set-Content -Path $saved -Value $AddOns
$dst = Join-Path $AddOns "Evertally"

# what you have, and what is newest (only the small .toc file is read for this)
$have = ""
if (Test-Path (Join-Path $dst "Evertally.toc")) { $have = TocVersion (Get-Content (Join-Path $dst "Evertally.toc") -Raw) }
try { $newest = TocVersion (Invoke-WebRequest -Uri $tocUrl -UseBasicParsing).Content }
catch { Write-Host "Could not reach GitHub. Check your internet connection." -ForegroundColor Red; Done 1 }

Write-Host ("WoW folder:     " + $AddOns)
Write-Host ("You have:       " + $(if ($have) { $have } else { "not installed" }))
Write-Host ("Newest version: " + $newest)
Write-Host ""

if (-not $have) { $ask = "Install Evertally $newest now? (Y/N)" }
elseif ($have -ne $newest) { $ask = "Update to $newest now? (Y/N)" }
else { Write-Host "You already have the newest version." -ForegroundColor Green; $ask = "Reinstall it anyway (repairs missing or changed files)? (Y/N)" }
if ((Read-Host $ask) -notmatch "^[Yy]") { Write-Host "Nothing changed."; Done 0 }

try {
    # download and unpack the newest version
    $tmp = Join-Path $env:TEMP ("evertally-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $zip = Join-Path $tmp "main.zip"
    Write-Host "Downloading..."
    Invoke-WebRequest -Uri $zipUrl -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $src = Get-ChildItem -Path $tmp -Directory | ForEach-Object { Join-Path $_.FullName "Evertally" } |
        Where-Object { Test-Path (Join-Path $_ "Evertally.toc") } | Select-Object -First 1
    if (-not $src) { throw "the download has no Evertally folder" }

    # copy it in: identical files are skipped, files removed in the new version are removed here too
    robocopy $src $dst /MIR /XD "Claude outputs" "tools" ".git" /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "copying failed (code $LASTEXITCODE): try right-clicking Install-Evertally.bat > Run as administrator" }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
} catch {
    Write-Host ("Failed: " + $_.Exception.Message) -ForegroundColor Red
    Done 1
}

Write-Host ""
Write-Host "Evertally $newest is installed in $dst" -ForegroundColor Green
Write-Host "In game, type /reload (or restart the game) to load it."
Done 0
