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
$progFiles = 'FCO.ahk', 'GameData.ahk', 'Care.ahk', 'ClaudeLive.ps1', 'live-prompt.txt', 'DataPack.ps1', 'data', 'live.txt', 'FCO.exe', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'README.txt', 'CHANGES.txt', 'LICENSE.txt',
    'Update.ps1', 'Install.ps1', 'Install.cmd', 'Uninstall.cmd', 'install.json', 'errors.log', 'errors.old.log', 'focus.png',
    'focus.png.rect', 'focus.txt', 'screen.png', 'screen.png.rect', 'screen.jpg', 'screen.jpg.rect', 'cancel.flag', 'watch.jpg', 'status.txt', 'reply.txt', 'inbox.txt', 'listening.flag', '.claude', 'helper.pid', 'helper.log', 'autoclaude.setup', '.seen-inbox', '.seen-shots'
$userData = 'profiles', 'history.txt', 'history.txt.cleared', 'settings.ini', 'position.ini', 'quick-prompts.txt', 'game-notes.md', 'mixes.ini',
    'bot-answers.txt', 'saved-macros.txt', 'bot-stats.ini', 'backups'

# ---------------------------------------------------------------- FCO window style (same in Install, Update, Uninstall)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
try {
    Add-Type -Namespace FCOUI -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int ExtractIconEx(string f, int i, System.IntPtr[] big, System.IntPtr[] small, int n);
'@
} catch { }
function Rgb($r, $g, $b) { [Drawing.Color]::FromArgb($r, $g, $b) }
$UI = @{
    Bg = Rgb 24 19 16; Card = Rgb 32 26 22; Field = Rgb 14 11 9; Line = Rgb 74 58 40
    Text = Rgb 234 223 196; Dim = Rgb 165 150 124; Gold = Rgb 255 209 0; Trim = Rgb 232 194 90
    Red1 = Rgb 142 27 18; Red2 = Rgb 52 7 4; Btn = Rgb 154 26 18; BtnHi = Rgb 192 44 30; Btn2 = Rgb 48 39 33; Btn2Hi = Rgb 70 57 47
    Ok = Rgb 126 206 120; Warn = Rgb 255 182 64; Bad = Rgb 240 100 86
}
$UI.TitleFace = if ((New-Object Drawing.Text.InstalledFontCollection).Families.Name -contains 'Friz Quadrata TT') { 'Friz Quadrata TT' } else { 'Segoe UI Semibold' }
function Fnt($size, $style = 'Regular', $face = 'Segoe UI') { New-Object Drawing.Font($face, [single]$size, [Drawing.FontStyle]$style) }
function Pump { [Windows.Forms.Application]::DoEvents() }
function Wait-Proc($p) { while (-not $p.HasExited) { Pump; Start-Sleep -Milliseconds 40 } }
function Brand-Icon {
    try { $big = New-Object IntPtr[] 1; $sm = New-Object IntPtr[] 1
        [void][FCOUI.Native]::ExtractIconEx("$env:SystemRoot\System32\shell32.dll", 221, $big, $sm, 1)
        if ($big[0] -ne [IntPtr]::Zero) { return [Drawing.Icon]::FromHandle($big[0]) } } catch { }
    $null
}

# A window with FCO's title band (header) on top, a content area (Body) and a button bar (Foot).
function New-Window($title, $w, $h) {
    $f = New-Object Windows.Forms.Form
    $f.Text = $title; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedSingle'
    $f.MaximizeBox = $false; $f.ClientSize = New-Object Drawing.Size($w, $h)
    $f.BackColor = $UI.Bg; $f.ForeColor = $UI.Text; $f.Font = Fnt 9.75; $f.ShowIcon = $true
    $ic = Brand-Icon; if ($ic) { $f.Icon = $ic }
    $f.Add_HandleCreated({ $v = 1; try { [void][FCOUI.Native]::DwmSetWindowAttribute($this.Handle, 20, [ref]$v, 4) } catch { } })   # dark title bar
    $body = New-Object Windows.Forms.Panel; $body.Dock = 'Fill'; $body.BackColor = $UI.Bg
    $ft = New-Object Windows.Forms.Panel; $ft.Dock = 'Bottom'; $ft.Height = 60; $ft.BackColor = $UI.Card
    $ft.Add_Paint({ param($s, $e) $e.Graphics.DrawLine((New-Object Drawing.Pen($UI.Line)), 0, 0, $s.Width, 0) })
    $hd = New-Object Windows.Forms.Panel; $hd.Dock = 'Top'; $hd.Height = 78
    $hd.Tag = @{ Head = $title; Sub = '' }
    $hd.Add_Paint({
        param($s, $e)
        $gr = $e.Graphics; $r = $s.ClientRectangle
        $gr.SmoothingMode = 'AntiAlias'; $gr.TextRenderingHint = 'ClearTypeGridFit'
        $br = New-Object Drawing.Drawing2D.LinearGradientBrush($r, $UI.Red1, $UI.Red2, [single]90)
        $gr.FillRectangle($br, $r); $br.Dispose()
        $gr.FillRectangle((New-Object Drawing.SolidBrush($UI.Trim)), 0, $r.Height - 2, $r.Width, 2)
        $gr.FillRectangle((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(110, 0, 0, 0))), 0, $r.Height - 3, $r.Width, 1)
        # emblem: a gold diamond with a dark core
        $cx = 38; $cy = [int]($r.Height / 2) - 1
        foreach ($d in @(@(17, $UI.Trim), @(13, (Rgb 40 10 6)), @(6, $UI.Gold))) {
            $k = $d[0]; $pts = [Drawing.Point[]]@((New-Object Drawing.Point($cx, ($cy - $k))), (New-Object Drawing.Point(($cx + $k), $cy)), (New-Object Drawing.Point($cx, ($cy + $k))), (New-Object Drawing.Point(($cx - $k), $cy)))
            $gr.FillPolygon((New-Object Drawing.SolidBrush($d[1])), $pts)
        }
        $gr.DrawString($s.Tag.Head, (Fnt 15 'Regular' $UI.TitleFace), (New-Object Drawing.SolidBrush($UI.Gold)), 68, 14)
        $gr.DrawString($s.Tag.Sub, (Fnt 9.25), (New-Object Drawing.SolidBrush((Rgb 236 214 190))), 70, 45)
    })
    $f.Controls.Add($body); $f.Controls.Add($ft); $f.Controls.Add($hd)
    @{ Form = $f; Head = $hd; Body = $body; Foot = $ft }
}
function Set-Head($win, $head, $sub) { $win.Head.Tag = @{ Head = $head; Sub = $sub }; $win.Head.Invalidate(); Pump }

function New-Btn($parent, $text, $x, $y, $w = 112, [switch]$Primary) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.SetBounds($x, $y, $w, 34); $b.FlatStyle = 'Flat'; $b.Cursor = 'Hand'
    $b.Font = Fnt 9.75 'Bold'; $b.UseVisualStyleBackColor = $false; $b.TabStop = $true
    if ($Primary) { $b.BackColor = $UI.Btn; $b.ForeColor = $UI.Gold; $b.FlatAppearance.BorderColor = $UI.Trim; $b.FlatAppearance.MouseOverBackColor = $UI.BtnHi }
    else { $b.BackColor = $UI.Btn2; $b.ForeColor = $UI.Text; $b.FlatAppearance.BorderColor = $UI.Line; $b.FlatAppearance.MouseOverBackColor = $UI.Btn2Hi }
    $b.FlatAppearance.MouseDownBackColor = $UI.Red2
    $parent.Controls.Add($b); $b
}
function New-Lbl($parent, $text, $x, $y, $w, $h, $font = $null, $color = $null) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.SetBounds($x, $y, $w, $h); $l.BackColor = [Drawing.Color]::Transparent
    $l.ForeColor = if ($color) { $color } else { $UI.Text }
    if ($font) { $l.Font = $font }
    $parent.Controls.Add($l); $l
}
function New-Check($parent, $text, $x, $y, $w, $on) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $text; $c.SetBounds($x, $y, $w, 26); $c.Checked = $on; $c.Cursor = 'Hand'
    $c.FlatStyle = 'Flat'; $c.FlatAppearance.BorderColor = $UI.Trim; $c.FlatAppearance.CheckedBackColor = $UI.Field
    $c.ForeColor = $UI.Text; $c.BackColor = $parent.BackColor     # (see-through makes the box white and hides the tick)
    $parent.Controls.Add($c); $c
}
function New-Field($parent, $text, $x, $y, $w) {
    $t = New-Object Windows.Forms.TextBox
    $t.Text = $text; $t.SetBounds($x, $y, $w, 26); $t.BorderStyle = 'FixedSingle'
    $t.BackColor = $UI.Field; $t.ForeColor = $UI.Text; $t.Font = Fnt 10
    $parent.Controls.Add($t); $t
}
# Progress bar in FCO's colors (Windows' own is always green). Tag.V = 0..1
function New-Bar($parent, $x, $y, $w) {
    $p = New-Object Windows.Forms.Panel
    $p.SetBounds($x, $y, $w, 12); $p.Tag = @{ V = 0.0 }
    $p.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'NonPublic,Instance').SetValue($p, $true, $null)
    $p.Add_Paint({
        param($s, $e)
        $gr = $e.Graphics; $bw = $s.Width; $bh = $s.Height
        $gr.Clear($UI.Field)
        $fw = [int](($bw - 2) * [Math]::Max(0.0, [Math]::Min(1.0, [double]$s.Tag.V)))
        if ($fw -gt 0) {
            $rc = New-Object Drawing.Rectangle(1, 1, $fw, ($bh - 2))
            $br = New-Object Drawing.Drawing2D.LinearGradientBrush($rc, $UI.Gold, (Rgb 196 120 20), [single]90)
            $gr.FillRectangle($br, $rc); $br.Dispose()
            $gr.FillRectangle((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(70, 255, 255, 255))), 1, 1, $fw, 2)
        }
        $gr.DrawRectangle((New-Object Drawing.Pen($UI.Line)), 0, 0, $bw - 1, $bh - 1)
    })
    $parent.Controls.Add($p); $p
}
function Set-Bar($bar, $v) { $bar.Tag.V = [double]$v; $bar.Invalidate(); Pump }
# A short message box in FCO's style. Returns the text of the button that was clicked.
function Show-Msg($owner, $title, $text, [string[]]$buttons = @('OK'), $tone = 'info') {
    $th = [Windows.Forms.TextRenderer]::MeasureText($text, (Fnt 10), (New-Object Drawing.Size(412, 0)), [Windows.Forms.TextFormatFlags]::WordBreak).Height + 6
    $m = New-Window $title 460 (54 + 18 + $th + 22 + 60)
    Set-Head $m $title ''
    $m.Head.Height = 54
    $l = New-Lbl $m.Body $text 24 18 412 $th (Fnt 10)
    if ($tone -eq 'warn') { $l.ForeColor = $UI.Warn } elseif ($tone -eq 'bad') { $l.ForeColor = $UI.Bad }
    $m.Form.Tag = $null; $x = 460 - 24
    for ($i = $buttons.Count - 1; $i -ge 0; $i--) {
        $x -= 112; $b = New-Btn $m.Foot $buttons[$i] $x 13 104 -Primary:($i -eq 0)
        $b.Tag = $buttons[$i]; $b.Add_Click({ $this.FindForm().Tag = $this.Tag; $this.FindForm().Close() }); $x -= 8
    }
    $m.Form.TopMost = $true
    if ($owner) { [void]$m.Form.ShowDialog($owner) } else { [void]$m.Form.ShowDialog() }
    if ($m.Form.Tag) { $m.Form.Tag } else { $buttons[-1] }
}
# ---------------------------------------------------------------- end of window style
# ------------------------------------------------------------------ ask (window)
if (-not $Quiet) {
    $win = New-Window 'Uninstall Forever Claude Overlay' 520 330
    Set-Head $win 'Uninstall FCO' 'Remove Forever Claude Overlay from this PC.'
    $bul = [string][char]0x2022
    New-Lbl $win.Body 'This removes:' 32 18 460 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
    New-Lbl $win.Body "$bul   the FCO program and its shortcuts`n$bul   the FCO addon in World of Warcraft`n$bul   FCO's entry in Settings > Apps and its temporary photos" 44 42 460 66 (Fnt 10) | Out-Null
    $k = New-Check $win.Body 'Keep my chat, profiles and settings (to reinstall later)' 32 114 460 $false
    New-Lbl $win.Body 'AutoHotkey (the free engine FCO runs on) stays installed. Remove it in Settings > Apps if nothing else uses it.' 32 146 460 40 (Fnt 8.75) $UI.Dim | Out-Null
    $ok = New-Btn $win.Foot 'Uninstall' (520 - 24 - 2 * 112 - 8) 13 112 -Primary
    $no = New-Btn $win.Foot 'Cancel' (520 - 24 - 112) 13 112
    $ok.DialogResult = 'OK'; $no.DialogResult = 'Cancel'
    $win.Form.AcceptButton = $no; $win.Form.CancelButton = $no; $win.Form.TopMost = $true
    $win.Form.Add_Shown({ $no.Focus() | Out-Null })
    if ($win.Form.ShowDialog() -ne 'OK') { exit 0 }
    $KeepData = $k.Checked
}
# ------------------------------------------------------------------ 1. close FCO (only FCO's own processes)
$problems = @()
Get-Process FCO | Where-Object { $_.Path -like "$dir\*" } | Stop-Process -Force
Get-CimInstance Win32_Process | Where-Object {
    $_.ProcessId -ne $PID -and $_.CommandLine -and (
        $_.CommandLine -like "*$dir\FCO.ahk*" -or $_.CommandLine -like "*$dir\wait-next.ps1*" -or $_.CommandLine -like "*$dir\ClaudeHelper.ps1*" -or $_.CommandLine -like "*$dir\ClaudeLive.ps1*" -or $_.CommandLine -like "*$dir\DataPack.ps1*")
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
else { Show-Msg $null $(if ($problems) { 'FCO removed, with notes' } else { 'FCO was removed' }) $msg @('Close') $(if ($problems) { 'warn' } else { 'info' }) | Out-Null }
