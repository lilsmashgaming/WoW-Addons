@echo off
rem Evertally installer: install or update Evertally with one double-click. This one file is all you need.
rem It shows the version you have and the newest one, and asks before changing anything. Nothing runs in the background.
rem The lines below the #PSSTART# marker are PowerShell; the two lines here hand them to PowerShell.
set "ET_SELF=%~f0"
set "ET_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t = Get-Content -LiteralPath $env:ET_SELF -Raw; $i = $t.IndexOf([char]10 + '#PSSTART#'); Invoke-Expression $t.Substring($i + 10)"
rem an unexpected PowerShell error ends with a non-zero code: keep the window open so it can be read
if errorlevel 1 pause
exit /b
#PSSTART#
# ---- PowerShell from here on ----
$AddOns = ""
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"          # the download progress bar makes Invoke-WebRequest very slow
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$zipUrl = "https://github.com/lilsmashgaming/WoW-Addons/archive/refs/heads/main.zip"
$tocUrl = "https://raw.githubusercontent.com/lilsmashgaming/WoW-Addons/main/Evertally/Evertally.toc"
$saved  = Join-Path $env:LOCALAPPDATA "EvertallyUpdate\addons-folder.txt"

# every normal ending pauses here so the window can be read; exit 0 tells the .bat not to pause a second time
function Done($code) { Write-Host ""; Read-Host "Press Enter to close" | Out-Null; exit 0 }

# the version written in a .toc file's "## Version:" line ("" when missing)
function TocVersion($text) {
    $m = [regex]::Match($text, "(?m)^## Version:\s*(.+?)\s*$")
    if ($m.Success) { return $m.Groups[1].Value } else { return "" }
}

# the WoW AddOns folder: the one used last time, else where Evertally already is, else the WoW Forever one.
# Looks where Blizzard's installer recorded WoW, then the usual folders on every drive this PC has
# (plain string paths: Join-Path stops with an error on a drive letter the PC does not have).
function Find-AddOns {
    if ($saved -and (Test-Path $saved)) { $p = (Get-Content $saved -Raw).Trim(); if ($p -and (Test-Path $p)) { return $p } }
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

Write-Host "Evertally installer" -ForegroundColor Yellow
Write-Host ""

if (-not $AddOns) { $AddOns = Find-AddOns }
if (-not $AddOns) { $AddOns = Read-Host "Could not find World of Warcraft. Paste the full path of your ...\_forever_\Interface\AddOns folder" }
$AddOns = "$AddOns".Trim().Trim('"')      # "Copy as path" in Explorer adds quotes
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
if ($env:ET_ARGS -match "elevated") { Write-Host "$ask  Y (running as administrator)" }
elseif ((Read-Host $ask) -notmatch "^[Yy]") { Write-Host "Nothing changed."; Done 0 }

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
    $code = $LASTEXITCODE
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    if ($code -ge 8) {
        # usually Windows not letting this account write into Program Files: offer to run again as administrator
        Write-Host "Windows did not allow copying into the WoW folder (code $code)." -ForegroundColor Red
        $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $admin -and (Read-Host "Try again as administrator? (Y/N)") -match "^[Yy]") {
            Start-Process -FilePath $env:ET_SELF -ArgumentList "elevated" -Verb RunAs
            exit 0
        }
        Done 1
    }
} catch {
    Write-Host ("Failed: " + $_.Exception.Message) -ForegroundColor Red
    Done 1
}

Write-Host ""
Write-Host "Evertally $newest is installed in $dst" -ForegroundColor Green
Write-Host "In game, type /reload (or restart the game) to load it."
Done 0
