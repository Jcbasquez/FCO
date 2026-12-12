# FCO updater. FCO runs this (hidden) after you click UPDATE NOW. It shows a progress window, downloads
# the new version from GitHub, replaces only the program files and the WoW addon, keeps settings,
# profiles and chat, then starts FCO again.
param([Parameter(Mandatory)][string]$Url, [string]$Version = '', [string]$From = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dir = $PSScriptRoot
if (-not $From) { try { if ((Get-Content "$dir\FCO.ahk" -Raw) -match 'FCO_VERSION := "([\d.]+)"') { $From = $Matches[1] } } catch { } }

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

function Get-File($url, $out, [scriptblock]$onBytes) {        # download in pieces so the window stays responsive
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rq = [Net.HttpWebRequest]::Create($url); $rq.UserAgent = 'FCO-updater'; $rq.Timeout = 30000
    $rs = $rq.GetResponse(); $len = $rs.ContentLength; $in = $rs.GetResponseStream()
    $fs = [IO.File]::Create($out); $buf = New-Object byte[] 65536; $got = 0
    try { while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) { $fs.Write($buf, 0, $n); $got += $n; & $onBytes $got $len; Pump } }
    finally { $fs.Close(); $in.Close(); $rs.Close() }
}

$win = New-Window 'Updating Forever Claude Overlay' 520 250
Set-Head $win 'Updating FCO' $(if ($From) { "Version $From  " + [char]0x2192 + "  $Version" } else { "Installing version $Version" })
$step = New-Lbl $win.Body 'Getting ready...' 28 22 464 26 (Fnt 11.5 'Bold')
$detail = New-Lbl $win.Body '' 28 50 464 22 (Fnt 9.5) $UI.Dim
$bar = New-Bar $win.Body 28 84 464
$done = New-Btn $win.Foot 'Close' (520 - 24 - 120) 13 120 -Primary
$done.Visible = $false
$state = @{ busy = $true }
$done.Add_Click({ $win.Form.Close() })
$win.Form.Add_FormClosing({ param($s, $e) if ($state.busy) { $e.Cancel = $true } })
$win.Form.TopMost = $true
$win.Form.Show(); Pump
function Step($v, $text, $sub = '') { $step.Text = $text; $detail.Text = $sub; Set-Bar $bar $v }

$ok = $false
try {
    if ($Url -notmatch '^https://github\.com/[^/]+/[^/]+/releases/download/') { throw 'This is not a GitHub release link, so it was not downloaded.' }
    Step 0.03 'Closing FCO...'
    for ($i = 0; $i -lt 40 -and (Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" }); $i++) { Pump; Start-Sleep -Milliseconds 250 }
    Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" } | Stop-Process -Force
    $tmp = Join-Path $env:TEMP 'FCO-update'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    New-Item -ItemType Directory $tmp | Out-Null

    Step 0.08 'Downloading the update...'
    Get-File $Url "$tmp\fco.zip" {
        param($got, $len)
        if ($len -gt 0) { $bar.Tag.V = 0.08 + 0.67 * $got / $len; $bar.Invalidate()
            $detail.Text = '{0:N1} MB of {1:N1} MB' -f ($got / 1MB), ($len / 1MB) }
        else { $detail.Text = '{0:N1} MB' -f ($got / 1MB) }
    }
    Step 0.78 'Unpacking...'
    Expand-Archive "$tmp\fco.zip" "$tmp\x" -Force
    $src = "$tmp\x"
    if (-not (Test-Path "$src\FCO.ahk")) { $src = (Get-ChildItem "$tmp\x" -Directory | Select-Object -First 1).FullName }
    if (-not (Test-Path "$src\FCO.ahk")) { throw 'The download does not look like FCO.' }

    $state.copying = $true
    Step 0.86 'Installing the new version...' 'Your settings, profiles and chat stay as they are.'
    # everything the release brings (so new files in later versions arrive too), never the player's own files
    $mine = 'game-notes.md', 'settings.ini', 'install.json', 'history.txt'
    Get-ChildItem $src -File | Where-Object { $_.Extension -in '.ahk', '.ps1', '.txt', '.cmd', '.md' -and $_.Name -notin $mine } |
        ForEach-Object { Copy-Item $_.FullName $dir -Force }
    if (Test-Path "$src\.claude") { Copy-Item "$src\.claude" $dir -Recurse -Force }
    Get-ChildItem $dir -File | Unblock-File

    Step 0.93 'Updating the WoW addon...'
    $info = Get-Content "$dir\install.json" -Raw | ConvertFrom-Json
    foreach ($a in @($info.addons)) {
        if ($a -and (Test-Path (Split-Path $a))) { Copy-Item "$src\addon\FCO\*" $a -Recurse -Force }
    }
    Step 0.97 'Finishing up...'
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
    $ok = $true
} catch {
    $err = $_.Exception.Message
}

if ($ok) {
    Set-Head $win 'FCO is up to date' "Version $Version is installed."
    Step 1 ([string][char]0x2714 + "  Updated to version $Version") 'FCO is starting. In WoW, type /reload to load the new addon.'
    $step.ForeColor = $UI.Ok
    Start-Process "$dir\FCO.exe" -WorkingDirectory $dir
    $state.busy = $false
    $done.Text = 'Done'; $done.Visible = $true
    $t0 = Get-Date
    while ($win.Form.Visible -and ((Get-Date) - $t0).TotalSeconds -lt 6) { Pump; Start-Sleep -Milliseconds 50 }
} else {
    Set-Head $win 'Update not installed' $(if ($state.copying) { 'FCO starts again. If it misbehaves, install the update by hand.' } else { 'Nothing was changed. FCO starts with the version you have.' })
    $step.Text = 'The update could not be installed.'; $step.ForeColor = $UI.Bad
    $detail.Text = "$err`nYou can try again later, or download it from github.com/Jcbasquez/FCO."
    $detail.Height = 60; $bar.Visible = $false
    Start-Process "$dir\FCO.exe" -WorkingDirectory $dir
    $state.busy = $false
    $done.Visible = $true
    while ($win.Form.Visible) { Pump; Start-Sleep -Milliseconds 50 }
}
if ($win.Form.Visible) { $win.Form.Close() }
