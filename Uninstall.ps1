# Removes Forever Claude Overlay cleanly: the program, its shortcuts, the WoW addon, the Apps entry
# and the temporary photos. Opens a small window that asks first. Nothing else on the PC is touched:
# only files FCO made are deleted, so a folder shared with other things stays safe.
#   Uninstall.ps1                    window (Settings > Apps, Start menu, Uninstall.cmd, FCO's right-click menu)
#   Uninstall.ps1 -Quiet             no questions, removes everything
#   Uninstall.ps1 -Quiet -KeepData   no questions, keeps chat, profiles and settings
param([switch]$Quiet, [switch]$KeepData)
$ErrorActionPreference = 'SilentlyContinue'
$dir = $PSScriptRoot
$info = $null; try { $info = Get-Content (Join-Path $dir 'install.json') -Raw | ConvertFrom-Json } catch {}

# What FCO puts in its folder. Program files always go; "your data" goes unless you keep it.
$progFiles = 'FCO.ahk', 'FCO.exe', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'README.txt', 'CHANGES.txt',
    'Update.ps1', 'Install.ps1', 'Install.cmd', 'Uninstall.cmd', 'install.json', 'errors.log', 'focus.png',
    'focus.png.rect', 'focus.txt', 'screen.png', 'screen.png.rect', 'status.txt', 'reply.txt', 'inbox.txt', 'listening.flag', '.claude', 'helper.pid', 'helper.log', 'autoclaude.setup', '.seen-inbox', '.seen-shots'
$userData = 'profiles', 'history.txt', 'settings.ini', 'position.ini', 'quick-prompts.txt', 'game-notes.md', 'mixes.ini'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
# ------------------------------------------------------------------ ask (window)
if (-not $Quiet) {
    [Windows.Forms.Application]::EnableVisualStyles()
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Uninstall Forever Claude Overlay'; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.ClientSize = New-Object Drawing.Size(440, 262); $f.Font = New-Object Drawing.Font('Segoe UI', 10)
    $f.BackColor = [Drawing.Color]::White
    try { $f.Icon = [Drawing.Icon]::ExtractAssociatedIcon((Join-Path $dir 'FCO.exe')) } catch {}
    $h = New-Object Windows.Forms.Label
    $h.Text = 'Remove FCO from this PC?'; $h.Font = New-Object Drawing.Font('Segoe UI Semibold', 13)
    $h.Location = '20,16'; $h.AutoSize = $true; $f.Controls.Add($h)
    $t = New-Object Windows.Forms.Label
    $t.Text = "This removes:`n  " + [char]0x2022 + "  the FCO program and its shortcuts`n  " + [char]0x2022 + "  the FCO addon in World of Warcraft`n  " + [char]0x2022 + "  FCO's entry in Settings > Apps and its temporary photos"
    $t.Location = '20,52'; $t.Size = '400,84'; $t.ForeColor = [Drawing.Color]::FromArgb(70, 70, 70); $f.Controls.Add($t)
    $k = New-Object Windows.Forms.CheckBox
    $k.Text = 'Keep my chat, profiles and settings (for reinstalling later)'
    $k.Location = '20,142'; $k.Size = '410,24'; $f.Controls.Add($k)
    $n = New-Object Windows.Forms.Label
    $n.Text = 'AutoHotkey (the free engine FCO runs on) stays installed. Remove it in Settings > Apps if nothing else uses it.'
    $n.Location = '20,172'; $n.Size = '400,36'; $n.Font = New-Object Drawing.Font('Segoe UI', 8.5)
    $n.ForeColor = [Drawing.Color]::Gray; $f.Controls.Add($n)
    $ok = New-Object Windows.Forms.Button
    $ok.Text = 'Uninstall'; $ok.Location = '232,218'; $ok.Size = '96,30'; $ok.DialogResult = 'OK'
    $ok.BackColor = [Drawing.Color]::FromArgb(196, 43, 28); $ok.ForeColor = [Drawing.Color]::White; $ok.FlatStyle = 'Flat'
    $no = New-Object Windows.Forms.Button
    $no.Text = 'Cancel'; $no.Location = '336,218'; $no.Size = '86,30'; $no.DialogResult = 'Cancel'
    $f.Controls.AddRange(@($ok, $no)); $f.AcceptButton = $no; $f.CancelButton = $no
    if ($f.ShowDialog() -ne 'OK') { exit 0 }
    $KeepData = $k.Checked
}

# ------------------------------------------------------------------ 1. close FCO (only FCO's own processes)
$problems = @()
Get-Process FCO | Where-Object { $_.Path -like "$dir\*" } | Stop-Process -Force
Get-CimInstance Win32_Process | Where-Object {
    $_.ProcessId -ne $PID -and $_.CommandLine -and (
        $_.CommandLine -like "*$dir\FCO.ahk*" -or $_.CommandLine -like "*$dir\wait-next.ps1*" -or $_.CommandLine -like "*$dir\ClaudeHelper.ps1*")
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Milliseconds 600

# ------------------------------------------------------------------ 1b. "always start as administrator" task
schtasks.exe /delete /tn "FCO Admin" /f 2>$null | Out-Null
if (-not $Quiet -and (schtasks.exe /query /tn "FCO Admin" 2>$null)) {
    try { Start-Process schtasks.exe -ArgumentList '/delete', '/tn', '"FCO Admin"', '/f' -Verb RunAs -WindowStyle Hidden -Wait } catch { }
}

# ------------------------------------------------------------------ 2. shortcuts
$links = @(); if ($info) { $links += @($info.links) }
$ws = New-Object -ComObject WScript.Shell
$exe = Join-Path $dir 'FCO.exe'
$places = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Startup'),
    [Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonDesktopDirectory'))
foreach ($p in $places) {           # also finds shortcuts that were moved or made by hand (one folder deep)
    if (-not $p -or -not (Test-Path $p)) { continue }
    Get-ChildItem $p -Filter *.lnk -Recurse -Depth 1 | ForEach-Object {
        $l = $ws.CreateShortcut($_.FullName)
        if ($l.TargetPath -eq $exe -or ($l.Arguments -and $l.Arguments -like "*$dir*")) { $links += $_.FullName }
    }
}
foreach ($l in ($links | Select-Object -Unique)) {
    if ($l -and (Test-Path $l)) { Remove-Item $l -Force; if (Test-Path $l) { $problems += "Shortcut: $l" } }
}
$menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Forever Claude Overlay'
if (Test-Path $menu) { Remove-Item $menu -Recurse -Force }

# ------------------------------------------------------------------ 3. WoW addon (and its saved data)
$addons = @(); if ($info) { $addons += @($info.addons) | Where-Object { $_ } }
foreach ($a in $addons) {
    if (-not (Test-Path (Join-Path $a 'FCO.toc'))) { continue }        # only a folder that really is the FCO addon
    Remove-Item $a -Recurse -Force
    if (Test-Path $a) { $problems += "WoW addon (close WoW, then delete it by hand): $a" }
    if (-not $KeepData) {
        $flavor = Split-Path (Split-Path (Split-Path $a))                # ...\_forever_\Interface\AddOns\FCO -> ...\_forever_
        Get-ChildItem (Join-Path $flavor 'WTF\Account') -Directory | ForEach-Object {
            foreach ($sv in 'FCO.lua', 'FCO.lua.bak') { Remove-Item (Join-Path $_.FullName "SavedVariables\$sv") -Force }
        }
    }
}

# ------------------------------------------------------------------ 4. Apps entry and temporary photos
$reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FCO'
$loc = (Get-ItemProperty $reg).InstallLocation
if (-not $loc -or $loc.TrimEnd('\') -eq $dir.TrimEnd('\')) { Remove-Item $reg -Recurse -Force }   # only this copy's entry
if (-not (Get-Process FCO)) {        # photos are shared by any FCO copy: leave them if another one is still running
    foreach ($t in 'FCO-captures', 'FCO-captures-test', 'FCO-update') { Remove-Item (Join-Path $env:TEMP $t) -Recurse -Force }
}

# ------------------------------------------------------------------ 5. program folder (only FCO's own files)
$gone = $progFiles; if (-not $KeepData) { $gone += $userData }
foreach ($g in $gone) { $p = Join-Path $dir $g; if (Test-Path $p) { Remove-Item $p -Recurse -Force } }
# this script is still running: remove it, then the folder if nothing else is left in it
Start-Process cmd.exe -ArgumentList "/c timeout /t 2 /nobreak >nul & del /f /q `"$dir\Uninstall.ps1`" & rmdir `"$dir`" 2>nul" -WindowStyle Hidden

# ------------------------------------------------------------------ done
$msg = 'Forever Claude Overlay was removed.'
if ($KeepData) { $msg += "`n`nYour chat, profiles and settings were kept in:`n$dir`nReinstall FCO into that folder to get them back, or delete the folder." }
if (Get-Process Wow*) { $msg += "`n`nWoW is running: the addon is fully gone after you restart WoW or type /reload." }
if ($problems) { $msg += "`n`nCould not remove (delete by hand):`n" + ($problems -join "`n") }
if ($Quiet) { Write-Host $msg }
else { [Windows.Forms.MessageBox]::Show($msg, 'FCO uninstalled', 'OK', $(if ($problems) { 'Warning' } else { 'Information' })) | Out-Null }
