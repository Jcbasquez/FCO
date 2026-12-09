# Removes Forever Claude Overlay: the program, its shortcuts, the WoW addon and the Apps entry.
# Profiles and chat history live in the program folder; you're asked before they're deleted.
param([switch]$Quiet)
$dir = $PSScriptRoot
$info = $null; try { $info = Get-Content (Join-Path $dir 'install.json') -Raw | ConvertFrom-Json } catch {}
Write-Host 'Forever Claude Overlay - Uninstall' -ForegroundColor Yellow
if (-not $Quiet) {
    $a = Read-Host 'Remove FCO from this PC? (y/N)'
    if ($a -notmatch '^(y|yes)$') { Write-Host 'Nothing removed.'; exit 0 }
}
Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" } | Stop-Process -Force
Start-Sleep -Milliseconds 500
if ($info) {
    foreach ($l in $info.links) { if (Test-Path $l) { Remove-Item $l -Force } }
    foreach ($ad in $info.addons) { if (Test-Path $ad) { Remove-Item $ad -Recurse -Force; Write-Host "Removed addon: $ad" } }
}
$menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Forever Claude Overlay'
if (Test-Path $menu) { Remove-Item $menu -Recurse -Force }
Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FCO' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $env:TEMP 'FCO-captures') -Recurse -Force -ErrorAction SilentlyContinue
$keep = $false
if (-not $Quiet -and (Test-Path (Join-Path $dir 'profiles'))) { $keep = (Read-Host 'Keep your profiles and chat history? (Y/n)') -notmatch '^(n|no)$' }
if ($keep) {
    Get-ChildItem $dir | Where-Object { $_.Name -notin 'profiles', 'history.txt', 'settings.ini' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "Kept profiles and history in $dir"
} else {
    # the folder holds this running script: delete it a moment after we exit
    Start-Process cmd.exe -ArgumentList "/c timeout /t 2 >nul & rmdir /s /q `"$dir`"" -WindowStyle Hidden
}
Write-Host 'FCO removed.' -ForegroundColor Green
if (-not $Quiet) { Read-Host 'Press Enter to close' | Out-Null }
