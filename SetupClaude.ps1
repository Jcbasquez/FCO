# Gets Claude Code ready for FCO's background Claude (auto-Claude):
#   1) installs Claude Code if it's missing (the official installer from claude.ai)
#   2) opens it once in the FCO folder so you can log in and trust the folder.
# Run from FCO: Settings > Claude > SET UP CLAUDE (the FCO installer can run it too).
param([switch]$FromInstaller)
$Host.UI.RawUI.WindowTitle = 'FCO - Set up Claude'
$d = $PSScriptRoot
function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
function Find-Claude {
    $c = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    if (Test-Path $c) { return $c }
    return (Get-Command claude -ErrorAction SilentlyContinue).Source
}
function Done($code) { if (-not $FromInstaller) { Read-Host 'Press Enter to close' | Out-Null }; exit $code }

Say ''
Say '  Forever Claude Overlay - set up Claude' Yellow
Say '  Claude Code is the part of FCO that answers you. It needs a Claude account with a Pro or Max plan.'
Say ''
$claude = Find-Claude
if (-not $claude) {
    Say 'Installing Claude Code (official installer from claude.ai)...' Cyan
    try { powershell.exe -NoProfile -ExecutionPolicy Bypass -Command 'irm https://claude.ai/install.ps1 | iex' } catch { }
    $claude = Find-Claude
    if (-not $claude) {
        Say 'Claude Code did not install. You can get it from https://claude.com/claude-code and run this again.' Red
        Done 1
    }
}
Say "Claude Code: $claude" Green

if (Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')) {
    Say 'You are already logged in. Nothing else to do: FCO can start Claude in the background.' Green
    Done 0
}
Say ''
Say 'Claude opens in this window next. If it asks:' White
Say '  - log in with your Claude account (a browser page opens), and'
Say '  - choose Yes to trust the FCO folder.'
Say 'When you see the message box ( > ), type  /exit  and press Enter. That is all.' White
Read-Host 'Press Enter to open Claude' | Out-Null
Push-Location $d
try { & $claude } finally { Pop-Location }
Say ''
if (Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')) { Say 'Logged in. FCO can now start Claude in the background.' Green }
else { Say 'Not logged in yet? Run this again (FCO: Settings > Claude > SET UP CLAUDE).' DarkYellow }
Done 0
