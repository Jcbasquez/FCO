# Forever Claude Overlay (FCO) setup for Windows 10/11.
# Double-click Install.cmd. A setup window walks you through it: welcome, where to install and which WoW
# gets the addon, options, install, done. Registers an uninstaller in Windows Settings > Apps.
# Quiet mode for scripts (no window):
#   Install.ps1 -Quiet [-InstallDir path] [-WowFlavors "path1;path2"] [-NoDesktop] [-NoStartMenu] [-Startup] [-NoLaunch] [-NoListenerShortcut] [-AutoClaude]
param(
    [switch]$Quiet, [string]$InstallDir = "", [string]$WowFlavors = "",
    [switch]$NoDesktop, [switch]$NoStartMenu, [switch]$Startup, [switch]$NoLaunch, [switch]$NoListenerShortcut, [switch]$AutoClaude
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$src = $PSScriptRoot
$ver = '0.0.0'
try { if ((Get-Content (Join-Path $src 'FCO.ahk') -Raw) -match 'FCO_VERSION := "([\d.]+)"') { $ver = $Matches[1] } } catch { }
$programFiles = 'FCO.ahk', 'GameData.ahk', 'Care.ahk', 'ClaudeLive.ps1', 'live-prompt.txt', 'DataPack.ps1', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'Uninstall.ps1',
    'README.txt', 'CHANGES.txt', 'LICENSE.txt', 'Update.ps1', 'Install.ps1', 'Install.cmd', 'Uninstall.cmd', 'game-notes.md'

# ================================================================ what's on this PC
function Find-Ahk {
    $c = @()
    foreach ($k in 'HKLM:\SOFTWARE\AutoHotkey', 'HKCU:\SOFTWARE\AutoHotkey', 'HKLM:\SOFTWARE\WOW6432Node\AutoHotkey') {
        try { $p = (Get-ItemProperty $k -ErrorAction Stop).InstallDir; if ($p) { $c += Join-Path $p 'v2\AutoHotkey64.exe' } } catch {}
    }
    $c += "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe", "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"
    foreach ($p in $c) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}
function Find-Claude {
    $c = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    if (Test-Path $c) { return $c }
    try { return (Get-Command claude -ErrorAction Stop).Source } catch { return $null }
}
function Find-Discord {          # Discord's launcher (stable, PTB or Canary), for FCO's Discord quick-join button
    foreach ($n in 'Discord', 'DiscordPTB', 'DiscordCanary') {
        foreach ($f in 'Update.exe', 'Discord.exe') { $p = Join-Path $env:LOCALAPPDATA "$n\$f"; if (Test-Path $p) { return $p } }
    }
    return $null
}
function Find-Wow {
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft', 'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {
        try { $p = (Get-ItemProperty $k -ErrorAction Stop).InstallPath; if ($p) { $roots.Add((Split-Path ($p.TrimEnd('\')) -Parent)); $roots.Add($p.TrimEnd('\')) } } catch {}
    }
    foreach ($drv in (Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -ne $null }).Root) {
        foreach ($rel in 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft', 'World of Warcraft', 'Games\World of Warcraft', 'Battle.net\World of Warcraft') { $roots.Add((Join-Path $drv $rel)) }
    }
    $found = @()
    foreach ($r in ($roots | Select-Object -Unique)) {
        if (-not (Test-Path $r)) { continue }
        foreach ($fd in Get-ChildItem $r -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^_.+_$') {
            if (Get-ChildItem $fd.FullName -Filter 'Wow*.exe' -ErrorAction SilentlyContinue) { $found += $fd.FullName }
        }
    }
    @($found | Select-Object -Unique)
}
function Check-Pc {              # $null = fine, else why setup can't continue
    $os = [Environment]::OSVersion.Version
    if ([Environment]::OSVersion.Platform -ne 'Win32NT' -or $os.Major -lt 10) { return 'FCO needs Windows 10 or 11.' }
    if ($PSVersionTable.PSVersion.Major -lt 5) { return 'FCO needs Windows PowerShell 5.1 or newer.' }
    foreach ($f in 'FCO.ahk', 'GameData.ahk', 'Care.ahk', 'ClaudeLive.ps1', 'live-prompt.txt', 'DataPack.ps1', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'Uninstall.ps1', 'addon\FCO\FCO.toc', 'addon\FCO\FCO.lua') {
        if (-not (Test-Path (Join-Path $src $f))) { return "Some setup files are missing ($f).`nUnzip the whole FCO download first, then run Install.cmd again." }
    }
    $null
}
function Test-Folder($d) {
    try { New-Item -ItemType Directory -Force $d | Out-Null; $probe = Join-Path $d '.write-test'; [IO.File]::WriteAllText($probe, 'x'); Remove-Item $probe; $true } catch { $false }
}

$pc = @{ ahk = Find-Ahk; claude = Find-Claude; discord = Find-Discord; wow = Find-Wow; problem = Check-Pc }
$pc.claudeApp = @("$env:LOCALAPPDATA\AnthropicClaude\claude.exe", "$env:LOCALAPPDATA\Programs\Claude\Claude.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$pc.loggedIn = Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')

# ================================================================ the install itself (window and quiet mode share it)
$script:report = $null                 # set by the window: report(fraction, text, kind)
function Report($v, $text, $kind = 'step') {
    if ($script:report) { & $script:report $v $text $kind }
    else { Write-Host $text -ForegroundColor $(switch ($kind) { 'ok' { 'Green' } 'warn' { 'Yellow' } 'bad' { 'Red' } default { 'Gray' } }) }
}
function Get-File($url, $out) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rq = [Net.HttpWebRequest]::Create($url); $rq.UserAgent = 'FCO-setup'; $rq.Timeout = 30000
    $rs = $rq.GetResponse(); $in = $rs.GetResponseStream(); $fs = [IO.File]::Create($out); $buf = New-Object byte[] 65536
    try { while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) { $fs.Write($buf, 0, $n); if (-not $Quiet) { Pump } } }
    finally { $fs.Close(); $in.Close(); $rs.Close() }
}
function Run-Hidden($exe, $argList, [switch]$Elevated) {
    $p = if ($Elevated) { Start-Process $exe -ArgumentList $argList -Verb RunAs -WindowStyle Hidden -PassThru }
         else { Start-Process $exe -ArgumentList $argList -WindowStyle Hidden -PassThru }
    if ($Quiet) { $p.WaitForExit() } else { Wait-Proc $p }
    $p
}

function Invoke-Install($o) {
    $warn = @()
    $dir = $o.dir
    Report 0.03 'Preparing...'
    Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" } | Stop-Process -Force

    $ahk = $pc.ahk
    if (-not $ahk) {
        Report 0.06 'Installing AutoHotkey v2, the free engine FCO runs on...'
        if (Get-Command winget -ErrorAction SilentlyContinue) {
            try { Run-Hidden 'winget' 'install --id AutoHotkey.AutoHotkey -e --silent --accept-package-agreements --accept-source-agreements' | Out-Null } catch { }
            $ahk = Find-Ahk
        }
        if (-not $ahk) {
            Report 0.15 'Downloading AutoHotkey v2 from autohotkey.com...'
            $setup = Join-Path $env:TEMP 'ahk-v2-setup.exe'
            try { Get-File 'https://www.autohotkey.com/download/ahk-v2.exe' $setup; Run-Hidden $setup '/silent' | Out-Null } catch { }
            Remove-Item $setup -ErrorAction SilentlyContinue
            $ahk = Find-Ahk
        }
        if (-not $ahk) { throw "AutoHotkey v2 could not be installed automatically.`nInstall it from autohotkey.com (Download v2.0), then run setup again. Nothing else was changed." }
        Report 0.3 'AutoHotkey v2 installed' 'ok'
    }

    Report 0.35 'Copying program files...'
    foreach ($f in $programFiles) {
        if ($f -eq 'game-notes.md' -and (Test-Path (Join-Path $dir $f))) { continue }      # keep Claude's research on reinstall
        if (Test-Path (Join-Path $src $f)) { Copy-Item (Join-Path $src $f) $dir -Force }
    }
    Copy-Item $ahk (Join-Path $dir 'FCO.exe') -Force          # FCO.exe runs FCO.ahk (same name) automatically
    if (Test-Path (Join-Path $src '.claude')) { Copy-Item (Join-Path $src '.claude') $dir -Recurse -Force }
    Get-ChildItem $dir -File | Unblock-File                    # files from a downloaded zip are marked "from the internet"
    Report 0.45 'Program files installed' 'ok'

    $addons = @()
    if ($o.wow.Count) { Report 0.48 'Installing the WoW addon...' }
    foreach ($c in $o.wow) {
        $ad = Join-Path $c 'Interface\AddOns'
        New-Item -ItemType Directory -Force $ad | Out-Null
        $dest = Join-Path $ad 'FCO'
        if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
        Copy-Item (Join-Path $src 'addon\FCO') $dest -Recurse -Force
        Get-ChildItem $dest -File | Unblock-File
        $addons += $dest
        Report 0.52 "Addon installed in $(Split-Path $c -Leaf)" 'ok'
    }
    if ($addons -and (Get-Process Wow* -ErrorAction SilentlyContinue)) { $warn += 'WoW is running: type /reload in game to load the FCO addon.' }

    $claude = $pc.claude
    if ($o.getClaude -and -not $claude) {
        Report 0.56 'Installing Claude Code (official installer from claude.ai)...'
        try { Run-Hidden 'powershell.exe' '-NoProfile -ExecutionPolicy Bypass -Command "irm https://claude.ai/install.ps1 | iex"' | Out-Null } catch { }
        $env:Path += ";$env:USERPROFILE\.local\bin"
        $claude = Find-Claude
        if ($claude) { Report 0.7 'Claude Code installed' 'ok' }
        else { $warn += 'Claude Code did not install. Get it later from claude.com/claude-code (FCO: Settings > Claude > Set up Claude).' }
    }
    $pc.claude = $claude

    Report 0.74 'Creating shortcuts...'
    $ws = New-Object -ComObject WScript.Shell
    function Lnk($path, $target, $args2, $desc, $icon) {
        New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
        $l = $ws.CreateShortcut($path); $l.TargetPath = $target; $l.Arguments = $args2; $l.WorkingDirectory = $dir
        $l.Description = $desc; if ($icon) { $l.IconLocation = $icon }; $l.Save()
    }
    $exe = Join-Path $dir 'FCO.exe'; $icon = "$env:SystemRoot\System32\shell32.dll,221"
    $links = @()
    $desk = [Environment]::GetFolderPath('Desktop'); $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Forever Claude Overlay'
    if ($o.desktop) { $p = Join-Path $desk 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay (Scroll Lock = show / hide)' $icon; $links += $p }
    if ($o.startMenu) {
        $p = Join-Path $menu 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay' $icon; $links += $p
        $p = Join-Path $menu 'Uninstall FCO.lnk'; Lnk $p 'powershell.exe' "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\Uninstall.ps1`"" 'Uninstall Forever Claude Overlay' "$env:SystemRoot\System32\shell32.dll,31"; $links += $p
    }
    if ($o.boot) { $p = Join-Path ([Environment]::GetFolderPath('Startup')) 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay' $icon; $links += $p }
    $auto = $o.auto -and $claude
    if (-not $auto -and $claude -and $o.listener) {
        $p = Join-Path $(if ($o.desktop) { $desk } else { $menu }) 'FCO - Start Claude.lnk'
        Lnk $p "$env:SystemRoot\System32\cmd.exe" "/k cd /d `"$dir`" && claude `"Read CLAUDE.md and start listening to the overlay.`"" 'Opens Claude ready to answer Forever Claude Overlay' "$env:SystemRoot\System32\shell32.dll,24"
        $links += $p
    }
    Report 0.8 'Shortcuts created' 'ok'

    if ($o.admin) {
        Report 0.83 'Setting FCO to start as administrator (Windows asks for permission)...'
        try { Run-Hidden 'powershell.exe' "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\AdminSetup.ps1`"" -Elevated | Out-Null } catch { }
        schtasks.exe /query /tn 'FCO Admin' 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { Report 0.86 'FCO starts as administrator' 'ok' }
        else { $warn += 'Run as administrator was not set up (permission not given). Turn it on any time: FCO > Settings > General.' }
    }
    if ($auto) { [IO.File]::WriteAllText((Join-Path $dir 'autoclaude.setup'), 'on') }   # FCO turns Settings > Claude on at its next start

    Report 0.9 'Registering FCO in Windows Settings > Apps...'
    $info = [ordered]@{ dir = $dir; addons = $addons; links = $links; version = $ver; installed = (Get-Date).ToString('s') }
    if ($pc.discord) { $info.discord = $pc.discord }      # the Discord button starts Discord from here
    $info | ConvertTo-Json | Set-Content (Join-Path $dir 'install.json') -Encoding UTF8
    $reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FCO'
    New-Item $reg -Force | Out-Null
    Set-ItemProperty $reg DisplayName 'Forever Claude Overlay'
    Set-ItemProperty $reg DisplayVersion $ver
    Set-ItemProperty $reg Publisher 'JB'
    Set-ItemProperty $reg InstallLocation $dir
    Set-ItemProperty $reg DisplayIcon $exe
    Set-ItemProperty $reg UninstallString "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\Uninstall.ps1`""
    Set-ItemProperty $reg QuietUninstallString "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\Uninstall.ps1`" -Quiet"
    Set-ItemProperty $reg EstimatedSize ([int]((Get-ChildItem $dir -Recurse -File | Measure-Object Length -Sum).Sum / 1KB)) -Type DWord
    Set-ItemProperty $reg NoModify 1 -Type DWord; Set-ItemProperty $reg NoRepair 1 -Type DWord
    Report 1 'Setup complete' 'ok'
    @{ warn = $warn; exe = $exe; dir = $dir; auto = $auto }
}

# ================================================================ quiet mode (no window)
if ($Quiet) {
    if ($pc.problem) { Write-Host $pc.problem -ForegroundColor Red; exit 1 }
    $d = [Environment]::ExpandEnvironmentVariables($(if ($InstallDir) { $InstallDir } else { Join-Path $env:LOCALAPPDATA 'Programs\FCO' }))
    if (-not (Test-Folder $d)) { Write-Host "Can't write to $d" -ForegroundColor Red; exit 1 }
    if ($WowFlavors) { $w = @($WowFlavors.Split(';') | Where-Object { $_ }) }
    else { $w = @($pc.wow | Where-Object { $_ -match 'forever' }); if (-not $w) { $w = @($pc.wow) } }
    try {
        $r = Invoke-Install @{ dir = $d; wow = @($w); desktop = -not $NoDesktop; startMenu = -not $NoStartMenu; boot = [bool]$Startup
            admin = $false; auto = [bool]$AutoClaude; listener = -not $NoListenerShortcut; getClaude = $false }
    } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
    foreach ($x in $r.warn) { Write-Host $x -ForegroundColor Yellow }
    if (-not $NoLaunch) { Start-Process $r.exe -WorkingDirectory $r.dir }
    exit 0
}

# ================================================================ the setup window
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

$WinW = 640; $WinH = 470
$win = New-Window 'Forever Claude Overlay Setup' $WinW $WinH
$f = $win.Form; $body = $win.Body
$Setup = @{ page = 0; busy = $false; done = $false; result = $null; wowPaths = New-Object System.Collections.ArrayList }
$fresh = -not (Test-Path (Join-Path ($(if ($InstallDir) { $InstallDir } else { Join-Path $env:LOCALAPPDATA 'Programs\FCO' })) 'settings.ini'))

function New-Page { $p = New-Object Windows.Forms.Panel; $p.Dock = 'Fill'; $p.BackColor = $UI.Bg; $p.Visible = $false; $body.Controls.Add($p); $p }
function Status-Line($parent, $y, $name, $state, $color, $text) {    # "AutoHotkey v2   ● Installed"
    New-Lbl $parent $name 40 $y 170 24 (Fnt 10 'Bold') | Out-Null
    New-Lbl $parent ([string][char]0x25CF) 214 ($y + 1) 18 22 (Fnt 9) $color | Out-Null
    New-Lbl $parent $state 232 $y 130 24 (Fnt 10) $color | Out-Null
    New-Lbl $parent $text 362 ($y + 2) 250 22 (Fnt 8.75) $UI.Dim | Out-Null
}

# ---------------- page 0: welcome
$p0 = New-Page
New-Lbl $p0 'Welcome' 40 26 560 36 (Fnt 18 'Regular' $UI.TitleFace) $UI.Gold | Out-Null
New-Lbl $p0 'Forever Claude Overlay is an in-game chat panel for World of Warcraft. Ask Claude about quests, gear, talents and macros without leaving the game.' 40 72 560 46 (Fnt 10.5) | Out-Null
New-Lbl $p0 'Setup will:' 40 132 560 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
$bul = [string][char]0x2022
New-Lbl $p0 "$bul   Install FCO on this PC`n$bul   Add the FCO addon to World of Warcraft`n$bul   Create shortcuts and an uninstaller (Windows Settings > Apps)" 52 158 540 70 (Fnt 10) | Out-Null
$p0warn = New-Lbl $p0 '' 40 236 560 60 (Fnt 10) $UI.Bad
New-Lbl $p0 'Takes about a minute. Click Next to continue.' 40 300 560 22 (Fnt 9.5) $UI.Dim | Out-Null

# ---------------- page 1: location + WoW
$p1 = New-Page
New-Lbl $p1 'Install folder' 40 20 300 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
$dirBox = New-Field $p1 ([Environment]::ExpandEnvironmentVariables($(if ($InstallDir) { $InstallDir } else { Join-Path $env:LOCALAPPDATA 'Programs\FCO' }))) 40 46 452
$browse = New-Btn $p1 'Browse...' 500 42 100
New-Lbl $p1 'FCO keeps its settings, profiles and chat here. The default is best for most people.' 40 76 560 20 (Fnt 8.75) $UI.Dim | Out-Null
New-Lbl $p1 'World of Warcraft' 40 112 300 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
New-Lbl $p1 'Tick the game versions that should get the FCO addon:' 40 136 450 20 (Fnt 9.5) | Out-Null
$wowList = New-Object Windows.Forms.CheckedListBox
$wowList.SetBounds(40, 160, 452, 110); $wowList.BackColor = $UI.Field; $wowList.ForeColor = $UI.Text; $wowList.BorderStyle = 'FixedSingle'
$wowList.CheckOnClick = $true; $wowList.Font = Fnt 10; $wowList.IntegralHeight = $false
$p1.Controls.Add($wowList)
$addWow = New-Btn $p1 'Add folder...' 500 160 100
$wowNote = New-Lbl $p1 '' 40 276 560 40 (Fnt 8.75) $UI.Dim
function Add-WowRow($path, $on) {
    [void]$Setup.wowPaths.Add($path)
    $name = Split-Path $path -Leaf
    $nice = switch -regex ($name) { 'forever' { 'WoW: Forever'; break } '^_retail_$' { 'Retail'; break } 'classic_era' { 'Classic Era'; break } 'classic' { 'Classic'; break } 'ptr|beta' { 'Test realm'; break } default { $name } }
    [void]$wowList.Items.Add("$nice   ($path)", $on)
}
$anyForever = @($pc.wow | Where-Object { $_ -match 'forever' }).Count -gt 0
foreach ($w in $pc.wow) { Add-WowRow $w ($(if ($anyForever) { $w -match 'forever' } else { $true })) }
$wowNote.Text = if ($pc.wow.Count) { 'Untick everything to skip the addon (FCO still works, without the character detection).' }
                else { 'No WoW install was found automatically. Click Add folder and pick your game folder (the one with Wow.exe, for example World of Warcraft\_forever_), or skip the addon.' }
$browse.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Choose where to install FCO'; $d.SelectedPath = $dirBox.Text
    if ($d.ShowDialog($f) -eq 'OK') { $dirBox.Text = Join-Path $d.SelectedPath 'FCO' }
})
$addWow.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Choose your WoW game folder (the one with Wow.exe, e.g. World of Warcraft\_forever_)'
    if ($d.ShowDialog($f) -ne 'OK') { return }
    $p = $d.SelectedPath
    if ($Setup.wowPaths -contains $p) { return }
    if (-not (Get-ChildItem $p -Filter 'Wow*.exe' -ErrorAction SilentlyContinue)) {
        if ((Show-Msg $f 'No Wow.exe there' "There's no Wow.exe in that folder:`n$p`n`nUse it anyway?" @('Use it', 'Cancel') 'warn') -ne 'Use it') { return }
    }
    Add-WowRow $p $true
})

# ---------------- page 2: components + options
$p2 = New-Page
New-Lbl $p2 'What FCO uses' 40 16 300 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
if ($pc.ahk) { Status-Line $p2 42 'AutoHotkey v2' 'Installed' $UI.Ok 'the engine FCO runs on' }
else { Status-Line $p2 42 'AutoHotkey v2' 'Will be installed' $UI.Gold 'free, from autohotkey.com' }
if ($pc.claude) { Status-Line $p2 68 'Claude Code' 'Installed' $UI.Ok 'the part that answers you' }
else { Status-Line $p2 68 'Claude Code' 'Not installed' $UI.Warn 'needs a Claude Pro or Max plan' }
if ($pc.discord) { Status-Line $p2 94 'Discord' 'Found' $UI.Ok 'for the quick-join button' }
else { Status-Line $p2 94 'Discord' 'Not found' $UI.Dim 'optional' }
New-Lbl $p2 'Options' 40 132 300 22 (Fnt 10 'Bold') $UI.Trim | Out-Null
$oy = 158
$cGet = $null
if (-not $pc.claude) { $cGet = New-Check $p2 'Install Claude Code now (official installer from claude.ai)' 40 $oy 560 $true; $oy += 28 }
$cAuto = New-Check $p2 'Start Claude in the background with FCO (recommended)' 40 $oy 560 $true; $oy += 28
$cDesk = New-Check $p2 'Create a desktop shortcut' 40 $oy 270 (-not $NoDesktop)
$cMenu = New-Check $p2 'Add to the Start menu' 330 $oy 270 (-not $NoStartMenu); $oy += 28
$cBoot = New-Check $p2 'Start FCO when Windows starts' 40 $oy 270 ([bool]$Startup)
$cAdmin = New-Check $p2 'Always run as administrator' 330 $oy 270 $true; $oy += 30
New-Lbl $p2 'Running as administrator lets the power menu restart or shut down your PC. Windows asks for permission once.' 40 $oy 560 36 (Fnt 8.75) $UI.Dim | Out-Null
function Sync-Claude { $can = [bool]$pc.claude -or ($cGet -and $cGet.Checked); $cAuto.Enabled = $can; if (-not $can) { $cAuto.Checked = $false } }
if ($cGet) { $cGet.Add_CheckedChanged({ Sync-Claude }) }
Sync-Claude

# ---------------- page 3: installing
$p3 = New-Page
$stepLbl = New-Lbl $p3 'Getting ready...' 40 28 560 26 (Fnt 11.5 'Bold')
$bar = New-Bar $p3 40 64 560
$log = New-Object Windows.Forms.ListBox
$log.SetBounds(40, 94, 560, 180); $log.BackColor = $UI.Field; $log.ForeColor = $UI.Dim; $log.BorderStyle = 'FixedSingle'
$log.Font = Fnt 9.25; $log.IntegralHeight = $false; $log.SelectionMode = 'None'
$p3.Controls.Add($log)

# ---------------- page 4: finished
$p4 = New-Page
$finTitle = New-Lbl $p4 '' 40 24 560 34 (Fnt 17 'Regular' $UI.TitleFace) $UI.Gold
$finText = New-Lbl $p4 '' 40 66 560 120 (Fnt 10)
$cLaunch = New-Check $p4 'Start FCO now' 40 196 400 $true
$cGuide = New-Check $p4 'Open the quick-start guide' 40 224 400 $fresh
$finNote = New-Lbl $p4 '' 40 258 560 60 (Fnt 9) $UI.Dim

# ---------------- buttons
$bBack = New-Btn $win.Foot '< Back' ($WinW - 24 - 3 * 112 - 16) 13 112
$bNext = New-Btn $win.Foot 'Next >' ($WinW - 24 - 2 * 112 - 8) 13 112 -Primary
$bCancel = New-Btn $win.Foot 'Cancel' ($WinW - 24 - 112) 13 112
New-Lbl $win.Foot "Version $ver" 24 22 200 20 (Fnt 8.75) $UI.Dim | Out-Null
$pages = @($p0, $p1, $p2, $p3, $p4)
$heads = @(
    @('Forever Claude Overlay', ("Setup  " + [char]0x00B7 + "  version $ver")),
    @('Install location', 'Choose where FCO lives and which WoW gets the addon.'),
    @('Components and options', 'Pick how FCO should start. You can change all of this later in FCO''s settings.'),
    @('Installing', 'Please wait while FCO is set up on your PC.'),
    @('Setup complete', 'FCO is ready.'))

function Show-Page($i) {
    $Setup.page = $i
    for ($k = 0; $k -lt $pages.Count; $k++) { $pages[$k].Visible = ($k -eq $i) }
    Set-Head $win $heads[$i][0] $heads[$i][1]
    $bBack.Visible = $i -in 1, 2
    $bNext.Text = switch ($i) { 2 { 'Install' } 4 { 'Finish' } default { 'Next >' } }
    $bNext.Enabled = -not ($i -eq 0 -and $pc.problem); $bNext.Visible = $i -ne 3
    $bCancel.Visible = $i -lt 3
    if ($i -eq 4) { $bNext.Left = $WinW - 24 - 112 }
    $bNext.Focus() | Out-Null
}

$script:report = {
    param($v, $text, $kind)
    Set-Bar $bar $v
    if ($kind -eq 'step') { $stepLbl.Text = $text }
    $mark = switch ($kind) { 'ok' { [string][char]0x2714 + '  ' } 'warn' { '!  ' } default { [string][char]0x2022 + '  ' } }
    [void]$log.Items.Add($mark + $text); $log.TopIndex = [Math]::Max(0, $log.Items.Count - 1)
    Pump
}

function Start-Install {
    $Setup.busy = $true
    Show-Page 3
    $o = @{ dir = $Setup.dir; wow = @($Setup.wow); desktop = $cDesk.Checked; startMenu = $cMenu.Checked; boot = $cBoot.Checked
        admin = $cAdmin.Checked; auto = $cAuto.Checked; listener = -not $NoListenerShortcut; getClaude = [bool]($cGet -and $cGet.Checked) }
    try {
        $Setup.result = Invoke-Install $o
        $finTitle.Text = if ($Setup.result.warn) { 'FCO is installed, with notes' } else { 'FCO is installed' }
        $t = "Press Scroll Lock to show or hide the overlay. Click the gear icon for settings.`n`nIn WoW: type /reload, then /fco detect and click Yes. Your character becomes a profile Claude knows."
        if ($Setup.result.warn) { $t += "`n`n" + (($Setup.result.warn | ForEach-Object { "!  $_" }) -join "`n"); $finText.Height = 128 }
        $finText.Text = $t
        if ($Setup.result.auto -and -not $pc.loggedIn) { $finNote.Text = 'Claude Code needs a one-time sign-in. A window for it opens when you click Finish.' }
        elseif (-not $pc.claude) { $finNote.Text = 'Claude Code isn''t installed, so FCO can''t answer yet. Set it up later: FCO > Settings > Claude.' }
        $Setup.done = $true
    } catch {
        $finTitle.Text = 'Setup could not finish'; $finTitle.ForeColor = $UI.Bad
        $finText.Text = $_.Exception.Message
        $cLaunch.Visible = $false; $cGuide.Visible = $false
        $heads[4] = @('Setup stopped', 'Something went wrong. Nothing you had is lost.')
    }
    $Setup.busy = $false
    Show-Page 4
}

$bBack.Add_Click({ if ($Setup.page -gt 0) { Show-Page ($Setup.page - 1) } })
$bNext.Add_Click({
    switch ($Setup.page) {
        0 { Show-Page 1 }
        1 {
            $d = [Environment]::ExpandEnvironmentVariables($dirBox.Text.Trim().Trim('"'))
            if (-not $d -or -not (Test-Folder $d)) { Show-Msg $f 'Pick another folder' "FCO can't save files in:`n$d`n`nPick a folder in your user profile, for example the default." @('OK') 'warn' | Out-Null; return }
            if ($d -like "$env:ProgramFiles*" -or $d -like "${env:ProgramFiles(x86)}*") {
                if ((Show-Msg $f 'Program Files' "Program Files can stop FCO from saving its settings. A folder in your user profile is safer.`n`nInstall there anyway?" @('Install there', 'Go back') 'warn') -ne 'Install there') { return }
            }
            $Setup.dir = $d
            $Setup.wow = @(foreach ($i in $wowList.CheckedIndices) { $Setup.wowPaths[$i] })
            Show-Page 2
        }
        2 { Start-Install }
        4 { $f.Close() }
    }
})
$bCancel.Add_Click({ $f.Close() })
$f.Add_FormClosing({
    param($s, $e)
    if ($Setup.busy) { $e.Cancel = $true; return }
    if ($Setup.page -lt 3 -and -not $Setup.leaving) {
        if ((Show-Msg $f 'Exit setup?' 'Setup isn''t finished. Nothing has been changed on your PC.' @('Exit setup', 'Keep going')) -ne 'Exit setup') { $e.Cancel = $true }
    }
})
$f.AcceptButton = $bNext

if ($pc.problem) { $p0warn.Text = $pc.problem }
Show-Page 0
$f.Add_Shown({ $f.Activate() })
[void]$f.ShowDialog()

# ---------------- after Finish
if ($Setup.done -and $Setup.page -eq 4) {
    $r = $Setup.result
    if ($r.auto -and -not $pc.loggedIn) {     # Claude Code's sign-in is interactive: it gets its own window
        Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($r.dir)\SetupClaude.ps1`"" -WorkingDirectory $r.dir
    }
    if ($cGuide.Checked) { Start-Process notepad.exe "`"$($r.dir)\README.txt`"" }
    if ($cLaunch.Checked -and -not $NoLaunch) { Start-Process $r.exe -WorkingDirectory $r.dir }
}
