# Forever Claude Overlay (FCO) installer for Windows 10/11.
# Run Install.cmd (double-click). Asks where to install, finds World of Warcraft, installs the
# FCO addon, makes FCO.exe and shortcuts, and registers an uninstaller in Windows "Apps".
# Quiet mode for scripts:  Install.ps1 -Quiet [-InstallDir path] [-WowFlavors "path1;path2"] [-NoDesktop] [-Startup] [-NoLaunch] [-AutoClaude]
param(
    [switch]$Quiet, [string]$InstallDir = "", [string]$WowFlavors = "",
    [switch]$NoDesktop, [switch]$NoStartMenu, [switch]$Startup, [switch]$NoLaunch, [switch]$NoListenerShortcut, [switch]$AutoClaude
)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$Host.UI.RawUI.WindowTitle = 'Forever Claude Overlay - Setup'

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
function Head($t) { Write-Host ''; Write-Host "== $t ==" -ForegroundColor Yellow }
function Ask($q, $def) {
    if ($Quiet) { return $def }
    $a = Read-Host "$q [$def]"; if ([string]::IsNullOrWhiteSpace($a)) { $def } else { $a.Trim('" ') }
}
function YesNo($q, [bool]$def) {
    if ($Quiet) { return $def }
    $d = if ($def) { 'Y/n' } else { 'y/N' }
    while ($true) {
        $a = Read-Host "$q ($d)"
        if ([string]::IsNullOrWhiteSpace($a)) { return $def }
        if ($a -match '^(y|yes)$') { return $true }; if ($a -match '^(n|no)$') { return $false }
    }
}
function Fail($t) { Say "`n$t" Red; if (-not $Quiet) { Read-Host 'Press Enter to close' | Out-Null }; exit 1 }

Say ''
Say '  Forever Claude Overlay (FCO) - Setup' Yellow
Say '  An in-game chat overlay that lets Claude help you while you play World of Warcraft.'
Say '  You can press Enter to accept the suggestion in [brackets].'

# ---------------------------------------------------------------- 1. system checks
Head 'Checking your PC'
if ([Environment]::OSVersion.Platform -ne 'Win32NT') { Fail 'FCO runs on Windows only (the WoW addon works anywhere, the overlay needs Windows).' }
$os = [Environment]::OSVersion.Version
if ($os.Major -lt 10) { Fail 'FCO needs Windows 10 or 11.' }
Say "Windows $($os.Major) build $($os.Build): OK" Green
if ($PSVersionTable.PSVersion.Major -lt 5) { Fail 'FCO needs Windows PowerShell 5.1 or newer.' }
foreach ($f in 'FCO.ahk', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'Uninstall.ps1', 'addon\FCO\FCO.toc', 'addon\FCO\FCO.lua') {
    if (-not (Test-Path (Join-Path $src $f))) { Fail "Setup files are missing ($f). Unzip the whole FCO package first, then run Install.cmd again." }
}

# AutoHotkey v2 (the engine FCO runs on)
function Find-Ahk {
    $c = @()
    foreach ($k in 'HKLM:\SOFTWARE\AutoHotkey', 'HKCU:\SOFTWARE\AutoHotkey', 'HKLM:\SOFTWARE\WOW6432Node\AutoHotkey') {
        try { $p = (Get-ItemProperty $k -ErrorAction Stop).InstallDir; if ($p) { $c += Join-Path $p 'v2\AutoHotkey64.exe' } } catch {}
    }
    $c += "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe", "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"
    foreach ($p in $c) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}
function Install-Ahk {
    # 1) winget (built into Windows 10/11)
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Say 'Installing AutoHotkey v2 with winget...' Cyan
        & winget install --id AutoHotkey.AutoHotkey -e --silent --accept-package-agreements --accept-source-agreements | Out-Host
        if (Find-Ahk) { return }
    }
    # 2) the official installer from autohotkey.com, run silently
    Say 'Downloading AutoHotkey v2 from autohotkey.com...' Cyan
    $setup = Join-Path $env:TEMP 'ahk-v2-setup.exe'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest 'https://www.autohotkey.com/download/ahk-v2.exe' -OutFile $setup -UseBasicParsing
        Say 'Running the AutoHotkey installer (Windows may ask for permission)...' Cyan
        Start-Process $setup -ArgumentList '/silent' -Wait
    } catch { Say "Download or install failed: $($_.Exception.Message)" Red }
    finally { Remove-Item $setup -ErrorAction SilentlyContinue }
}
$ahk = Find-Ahk
if (-not $ahk) {
    Say 'AutoHotkey v2 is not installed. FCO runs on it (free, open source, https://www.autohotkey.com).' DarkYellow
    if (YesNo 'Install AutoHotkey v2 now, automatically?' $true) { Install-Ahk; $ahk = Find-Ahk }
}
while (-not $ahk) {
    Say 'AutoHotkey v2 still not found.' Red
    Say '  Get it from https://www.autohotkey.com (choose "Download v2.0"), or run:  winget install AutoHotkey.AutoHotkey' Cyan
    if ($Quiet) { Fail 'AutoHotkey v2 missing.' }
    if (YesNo 'Open the AutoHotkey download page now?' $true) { Start-Process 'https://www.autohotkey.com/' }
    Read-Host 'Install AutoHotkey v2, then press Enter here to check again' | Out-Null
    $ahk = Find-Ahk
}
Say "AutoHotkey v2 found: $ahk" Green

# ---------------------------------------------------------------- 2. install folder
Head 'Where to install'
$defDir = if ($InstallDir) { $InstallDir } else { Join-Path $env:LOCALAPPDATA 'Programs\FCO' }
while ($true) {
    $dir = [Environment]::ExpandEnvironmentVariables((Ask 'Install folder (FCO keeps its settings and chat here)' $defDir))
    try {
        New-Item -ItemType Directory -Force $dir | Out-Null
        $probe = Join-Path $dir '.write-test'; [IO.File]::WriteAllText($probe, 'x'); Remove-Item $probe
        if ($dir -like "$env:ProgramFiles*" -or $dir -like "${env:ProgramFiles(x86)}*") { Say 'Note: Program Files may need admin rights to save settings. A folder in your user profile is safer.' DarkYellow }
        break
    } catch { Say "Can't write to $dir. Pick another folder." Red; if ($Quiet) { Fail 'Install folder not writable.' } }
}

# ---------------------------------------------------------------- 3. World of Warcraft
Head 'Finding World of Warcraft'
$roots = New-Object System.Collections.Generic.List[string]
foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft', 'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {
    try { $p = (Get-ItemProperty $k -ErrorAction Stop).InstallPath; if ($p) { $roots.Add((Split-Path ($p.TrimEnd('\')) -Parent)); $roots.Add($p.TrimEnd('\')) } } catch {}
}
foreach ($drv in (Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -ne $null }).Root) {
    foreach ($rel in 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft', 'World of Warcraft', 'Games\World of Warcraft', 'Battle.net\World of Warcraft') { $roots.Add((Join-Path $drv $rel)) }
}
$flavors = @()
foreach ($r in ($roots | Select-Object -Unique)) {
    if (-not (Test-Path $r)) { continue }
    foreach ($fd in Get-ChildItem $r -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^_.+_$') {
        if (Get-ChildItem $fd.FullName -Filter 'Wow*.exe' -ErrorAction SilentlyContinue) { $flavors += $fd.FullName }
    }
}
$flavors = @($flavors | Select-Object -Unique)
$chosen = @()
if ($WowFlavors) { $chosen = $WowFlavors.Split(';') | Where-Object { $_ } }
elseif ($flavors.Count -eq 0) {
    Say 'No WoW install found automatically.' DarkYellow
    $p = Ask 'Paste your WoW game folder (the one with Wow.exe, e.g. ...\World of Warcraft\_forever_), or leave empty to skip the addon' ''
    if ($p) { $chosen = @($p) }
} else {
    Say 'Found these WoW versions:'
    for ($i = 0; $i -lt $flavors.Count; $i++) { Say ("  {0}) {1}" -f ($i + 1), $flavors[$i]) White }
    $def = @(); for ($i = 0; $i -lt $flavors.Count; $i++) { if ($flavors[$i] -match 'forever') { $def += ($i + 1) } }
    if (-not $def) { $def = 1..$flavors.Count }
    $pick = Ask 'Install the FCO addon into which? (numbers separated by commas, "all", "none", or a folder path)' ($def -join ',')
    if ($pick -match '^\s*all\s*$') { $chosen = $flavors }
    elseif ($pick -match '^\s*none\s*$') { $chosen = @() }
    elseif (Test-Path $pick) { $chosen = @($pick) }
    else { foreach ($n in $pick.Split(',')) { $x = 0; if ([int]::TryParse($n.Trim(), [ref]$x) -and $x -ge 1 -and $x -le $flavors.Count) { $chosen += $flavors[$x - 1] } } }
}
foreach ($c in $chosen) { if (-not (Get-ChildItem $c -Filter 'Wow*.exe' -ErrorAction SilentlyContinue)) { Say "Warning: no Wow.exe in $c (installing there anyway)." DarkYellow } }
if ((Get-Process Wow* -ErrorAction SilentlyContinue) -and $chosen) { Say 'WoW is running: type /reload in game after setup (or restart WoW) to load the addon.' DarkYellow }

# ---------------------------------------------------------------- 4. options
Head 'Options'
$optDesktop = if ($NoDesktop) { $false } else { YesNo 'Desktop shortcut?' $true }
$optStart = if ($NoStartMenu) { $false } else { YesNo 'Start menu shortcut?' $true }
$optBoot = if ($Startup) { $true } else { YesNo 'Start FCO automatically when Windows starts?' $false }
$claude = (Get-Command claude -ErrorAction SilentlyContinue).Source
$claudeApp = @("$env:LOCALAPPDATA\AnthropicClaude\claude.exe", "$env:LOCALAPPDATA\Programs\Claude\Claude.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($claude) { Say "Claude Code found: $claude" Green }
elseif ($claudeApp) { Say 'Claude desktop app found. Use its Claude Code mode, opened in the FCO folder (see README).' Green }
else {
    Say ''
    Say 'Claude Code was not found.' Yellow
    Say '  FCO is the window you type in; Claude Code is the part that actually answers.'
    Say '  It needs a Claude account with a Pro or Max plan (or an API key). Info: https://claude.com/claude-code'
    if (-not $Quiet -and (YesNo 'Install Claude Code now (official installer from claude.ai)?' $true)) {
        try {
            powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm https://claude.ai/install.ps1 | iex"
            $env:Path += ";$env:USERPROFILE\.local\bin"
            $claude = (Get-Command claude -ErrorAction SilentlyContinue).Source
        } catch { }
        if ($claude) { Say "Claude Code installed: $claude" Green }
        else { Say 'Claude Code did not install. You can install it later from https://claude.com/claude-code' DarkYellow }
    }
}
$optAuto = $false
if ($AutoClaude) { $optAuto = $true }
elseif ($claude -and -not $Quiet) {
    Say ''
    Say 'Auto-Claude activator (recommended): FCO starts Claude by itself, hidden in the background, every time FCO' White
    Say 'starts, and stops it when FCO closes. No Claude window to keep open, FCO can always answer.'
    Say 'It only uses your Claude plan when you send a message. Change it any time: FCO > Settings > Claude.'
    $optAuto = YesNo 'Install the auto-Claude activator?' $true
}
$optListener = if ($NoListenerShortcut -or $optAuto) { $false } elseif ($claude) { YesNo 'Make a "FCO - Start Claude" shortcut (opens Claude ready to answer the overlay)?' $true } else { $false }
$optAdmin = if ($Quiet) { $false } else { YesNo 'Always start FCO as administrator? Needed for Restart / Shut down in its power menu (Windows asks permission once now).' $true }
$fontOk = (Test-Path "$env:WINDIR\Fonts\FRIZQT__.TTF") -or (Test-Path "$env:LOCALAPPDATA\Microsoft\Windows\Fonts\FRIZQT__.TTF")
if (-not $fontOk) { Say 'Tip: FCO uses the Friz Quadrata font (WoW''s UI font) if you have it installed; otherwise Windows picks a similar font.' DarkGray }

# ---------------------------------------------------------------- 5. confirm
Head 'Ready to install'
Say "  Program folder : $dir" White
Say ("  WoW addon into : " + $(if ($chosen) { ($chosen | ForEach-Object { Join-Path $_ 'Interface\AddOns\FCO' }) -join "`n                   " } else { '(skip)' })) White
Say "  Shortcuts      : desktop=$optDesktop  start menu=$optStart  start with Windows=$optBoot  Claude shortcut=$optListener" White
Say "  Auto-Claude    : $optAuto" White
Say "  Run as admin   : $optAdmin" White
if (-not (YesNo 'Install now?' $true)) { Fail 'Setup cancelled. Nothing was changed.' }

# ---------------------------------------------------------------- 6. install
$ver = if ((Get-Content (Join-Path $src 'FCO.ahk') -Raw) -match 'FCO_VERSION := "([\d.]+)"') { $Matches[1] } else { '0.0.0' }
Head 'Installing'
Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" } | Stop-Process -Force
foreach ($f in 'FCO.ahk', 'Capture.ps1', 'wait-next.ps1', 'ClaudeHelper.ps1', 'SetupClaude.ps1', 'AdminSetup.ps1', 'CLAUDE.md', 'Uninstall.ps1', 'README.txt', 'CHANGES.txt', 'Update.ps1', 'Install.ps1', 'Install.cmd', 'Uninstall.cmd', 'game-notes.md') {
    if ($f -eq 'game-notes.md' -and (Test-Path (Join-Path $dir $f))) { continue }   # keep Claude's research on reinstall
    if (Test-Path (Join-Path $src $f)) { Copy-Item (Join-Path $src $f) $dir -Force }
}
Copy-Item $ahk (Join-Path $dir 'FCO.exe') -Force           # FCO.exe runs FCO.ahk (same name) automatically
# Lets Claude listen and answer without stopping to ask permission while you're in game (only these files).
if (Test-Path (Join-Path $src '.claude')) { Copy-Item (Join-Path $src '.claude') $dir -Recurse -Force }
Get-ChildItem $dir -File | Unblock-File                     # files from a downloaded zip are marked "from the internet"
Say 'Program files copied.' Green

$addons = @()
foreach ($c in $chosen) {
    $ad = Join-Path $c 'Interface\AddOns'
    New-Item -ItemType Directory -Force $ad | Out-Null
    $dest = Join-Path $ad 'FCO'
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    Copy-Item (Join-Path $src 'addon\FCO') $dest -Recurse -Force
    Get-ChildItem $dest -File | Unblock-File
    $addons += $dest
    Say "Addon installed: $dest" Green
}

$ws = New-Object -ComObject WScript.Shell
function Lnk($path, $target, $args2, $desc, $icon) {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    $l = $ws.CreateShortcut($path); $l.TargetPath = $target; $l.Arguments = $args2; $l.WorkingDirectory = $dir
    $l.Description = $desc; if ($icon) { $l.IconLocation = $icon }; $l.Save()
}
$exe = Join-Path $dir 'FCO.exe'; $icon = "$env:SystemRoot\System32\shell32.dll,221"
$links = @()
$desk = [Environment]::GetFolderPath('Desktop'); $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Forever Claude Overlay'
if ($optDesktop) { $p = Join-Path $desk 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay (Scroll Lock = show / hide)' $icon; $links += $p }
if ($optStart) {
    $p = Join-Path $menu 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay' $icon; $links += $p
    $p = Join-Path $menu 'Uninstall FCO.lnk'; Lnk $p 'powershell.exe' "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\Uninstall.ps1`"" 'Uninstall Forever Claude Overlay' "$env:SystemRoot\System32\shell32.dll,31"; $links += $p
}
if ($optBoot) { $p = Join-Path ([Environment]::GetFolderPath('Startup')) 'Forever Claude Overlay.lnk'; Lnk $p $exe '' 'Forever Claude Overlay' $icon; $links += $p }
if ($optListener) {
    $target = if ($optDesktop) { $desk } else { $menu }
    $p = Join-Path $target 'FCO - Start Claude.lnk'
    Lnk $p "$env:SystemRoot\System32\cmd.exe" "/k cd /d `"$dir`" && claude `"Read CLAUDE.md and start listening to the overlay.`"" 'Opens Claude ready to answer Forever Claude Overlay' "$env:SystemRoot\System32\shell32.dll,24"
    $links += $p
}

if ($optAdmin) {
    try { Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$dir\AdminSetup.ps1`"" -Verb RunAs -WindowStyle Hidden -Wait } catch { }
    if (schtasks.exe /query /tn 'FCO Admin' 2>$null) { Say 'FCO will always start as administrator.' Green } else { Say 'Run-as-admin was not set up (permission not given). FCO > power button > fix, any time.' DarkYellow }
}
if ($optAuto) {
    [IO.File]::WriteAllText((Join-Path $dir 'autoclaude.setup'), 'on')   # FCO turns Settings > Claude on at its next start
    Say 'Auto-Claude activator installed.' Green
    if (-not $Quiet -and -not (Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json'))) {
        Say 'Claude Code needs you to log in once. It opens in this window now.' Cyan
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'SetupClaude.ps1') -FromInstaller
    }
}

# record what was installed (the uninstaller reads this)
@{ dir = $dir; addons = $addons; links = $links; version = $ver; installed = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content (Join-Path $dir 'install.json') -Encoding UTF8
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
Say 'Registered in Windows Settings > Apps (for uninstalling).' Green

# ---------------------------------------------------------------- 7. done
Head 'Done!'
Say 'How to use it:' White
Say '  1. Start "Forever Claude Overlay". Press Scroll Lock to show / hide it (another key can be picked in its settings).'
if ($optAuto) {
    Say '  2. Claude starts by itself in the background whenever FCO starts (top right shows "Claude listening").'
} else {
    Say '  2. If it says "Start Claude" (top right), click it: it starts Claude for you. Keep that Claude window open (minimized is fine).'
    Say '     The first time, Claude asks you to trust the FCO folder: choose Yes. (Or turn on auto-Claude: Settings > Claude.)'
}
Say '  3. In WoW: /reload, then /fco detect and click Yes (your character becomes a profile). /fco chat = chat tabs.'
Say "  Program folder: $dir"
if (-not $Quiet) { Start-Process notepad.exe """$dir\README.txt""" }   # the setup guide + manual
if (-not $NoLaunch -and (YesNo 'Start FCO now?' $true)) { Start-Process $exe -WorkingDirectory $dir }
if (-not $Quiet) { Read-Host 'Press Enter to close' | Out-Null }
