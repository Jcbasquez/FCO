# FCO updater. FCO runs this after you say Yes to an update. It downloads the new version from
# GitHub, replaces only the program files and the WoW addon, and keeps settings, profiles and chat.
param([Parameter(Mandatory)][string]$Url, [string]$Version = '')
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot
if ($Url -notmatch '^https://github\.com/[^/]+/[^/]+/releases/download/') { Write-Host 'Refusing: not a GitHub release link.' -ForegroundColor Red; Start-Sleep 5; exit 1 }
Write-Host "Updating Forever Claude Overlay to $Version..." -ForegroundColor Cyan
try {
    # wait for FCO to close
    for ($i = 0; $i -lt 40 -and (Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" }); $i++) { Start-Sleep -Milliseconds 250 }
    Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" } | Stop-Process -Force
    $tmp = Join-Path $env:TEMP 'FCO-update'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    New-Item -ItemType Directory $tmp | Out-Null
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest $Url -OutFile "$tmp\fco.zip" -UseBasicParsing
    Expand-Archive "$tmp\fco.zip" "$tmp\x" -Force
    $src = "$tmp\x"
    if (-not (Test-Path "$src\FCO.ahk")) { $src = (Get-ChildItem "$tmp\x" -Directory | Select-Object -First 1).FullName }
    if (-not (Test-Path "$src\FCO.ahk")) { throw 'The download does not look like FCO.' }
    foreach ($f in 'FCO.ahk', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'Uninstall.ps1', 'README.txt', 'CHANGES.txt', 'Update.ps1', 'Install.ps1', 'Install.cmd', 'Uninstall.cmd') {
        if (Test-Path "$src\$f") { Copy-Item "$src\$f" $dir -Force }
    }
    if (Test-Path "$src\.claude") { Copy-Item "$src\.claude" $dir -Recurse -Force }
    Get-ChildItem $dir -File | Unblock-File
    $info = Get-Content "$dir\install.json" -Raw | ConvertFrom-Json
    foreach ($a in @($info.addons)) {
        if ($a -and (Test-Path (Split-Path $a))) { Copy-Item "$src\addon\FCO\*" $a -Recurse -Force; Write-Host "Addon updated: $a" }
    }
    $info.version = $Version
    $info | ConvertTo-Json | Set-Content "$dir\install.json" -Encoding UTF8
    $reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FCO'
    $un = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\Uninstall.ps1`""
    try {
        Set-ItemProperty $reg DisplayVersion $Version
        Set-ItemProperty $reg UninstallString "powershell.exe $un"
        Set-ItemProperty $reg QuietUninstallString "powershell.exe $un -Quiet"
    } catch { }
    # older installs opened the uninstaller as a text window: point the Start menu shortcut at the new one
    $lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Forever Claude Overlay\Uninstall FCO.lnk'
    if (Test-Path $lnk) { try { $l = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); $l.Arguments = $un; $l.Save() } catch { } }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "Done. FCO $Version is starting. In WoW, type /reload to load the new addon." -ForegroundColor Green
} catch {
    Write-Host "Update failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'FCO will start with the version you had. You can also download the update by hand from GitHub.'
    Start-Sleep 8
}
Start-Process "$dir\FCO.exe" -WorkingDirectory $dir
Start-Sleep 3