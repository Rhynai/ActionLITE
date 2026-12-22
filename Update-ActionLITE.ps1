# ActionLITE updater: downloads the latest version from GitHub and installs it
# into WoW Forever's AddOns folder. Only the ActionLITE folder is replaced;
# settings (WTF folder) are never touched.
$ErrorActionPreference = 'Stop'
$Repo   = 'Rhynai/ActionLITE'
$Branch = 'main'

function Find-AddOnsFolder {
    $candidates = @()
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft',
                     'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {
        try { $p = (Get-ItemProperty $key -ErrorAction Stop).InstallPath; if ($p) { $candidates += (Split-Path $p -Parent) } } catch {}
    }
    $candidates += 'C:\Program Files (x86)\World of Warcraft', 'C:\Program Files\World of Warcraft',
                   'D:\World of Warcraft', 'D:\Games\World of Warcraft', 'C:\Games\World of Warcraft'
    foreach ($root in ($candidates | Select-Object -Unique)) {
        $addons = Join-Path $root '_forever_\Interface\AddOns'
        if (Test-Path (Join-Path $root '_forever_')) {
            if (-not (Test-Path $addons)) { New-Item -ItemType Directory -Path $addons -Force | Out-Null }
            return $addons
        }
    }
    return $null
}

Write-Host 'ActionLITE updater' -ForegroundColor Cyan
$addons = Find-AddOnsFolder
if (-not $addons) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Select your World of Warcraft\_forever_\Interface\AddOns folder'
    if ($dlg.ShowDialog() -ne 'OK') { Write-Host 'Cancelled.'; exit 1 }
    $addons = $dlg.SelectedPath
}
Write-Host "AddOns folder: $addons"

# Program Files often needs admin rights: test write access first, relaunch elevated if needed
$probe = Join-Path $addons ('.al_write_test_' + $PID)
try { [IO.File]::WriteAllText($probe, 'x'); Remove-Item $probe -Force }
catch {
    Write-Host 'No permission to write to the WoW folder, asking for administrator rights...' -ForegroundColor Yellow
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

$tmp = Join-Path $env:TEMP ('ActionLITE_update_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $zip = Join-Path $tmp 'repo.zip'
    $url = "https://github.com/$Repo/archive/refs/heads/$Branch.zip"
    Write-Host "Downloading $url ..."
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $src = Get-ChildItem -Path $tmp -Directory -Recurse -Filter 'ActionLITE' |
        Where-Object { Test-Path (Join-Path $_.FullName 'ActionLITE.toc') } | Select-Object -First 1
    if (-not $src) { throw 'ActionLITE folder not found in the download.' }
    $dest = Join-Path $addons 'ActionLITE'
    if (Test-Path $dest) { Remove-Item -Path $dest -Recurse -Force }
    Copy-Item -Path $src.FullName -Destination $dest -Recurse -Force
    Write-Host 'ActionLITE updated. Restart WoW (or /reload if only files changed).' -ForegroundColor Green
} catch {
    Write-Host ('Update failed: ' + $_.Exception.Message) -ForegroundColor Red
} finally {
    Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Read-Host 'Press Enter to close'
