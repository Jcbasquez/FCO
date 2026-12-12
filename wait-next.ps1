# FCO listener for Claude. Waits (for free, no time limit) until the overlay gets a new message,
# prints it, and exits. Exiting is what wakes Claude, so Claude only spends tokens on real messages.
# Remembers what was handled in .seen-inbox, so messages sent while Claude is busy are not lost.
# Touches listening.flag every second: the overlay shows "Claude listening" while it is fresh.
$ErrorActionPreference = 'SilentlyContinue'
$d = $PSScriptRoot
$inbox = Join-Path $d 'inbox.txt'; $seen = Join-Path $d '.seen-inbox'; $flag = Join-Path $d 'listening.flag'
$ini = try { [IO.File]::ReadAllText((Join-Path $d 'settings.ini')) } catch { '' }
if ($ini -match '(?m)^AutoClaude=1' -and $ini -notmatch '(?m)^LiveClaude=0' -and (Test-Path (Join-Path $d 'ClaudeLive.ps1'))) {
    'FCO LIVE CONNECTION IS ON: FCO talks to its own hidden Claude, so this window has nothing to listen for. Do not start wait-next.ps1 again. You can be used normally.'
    exit 0
}
if (-not (Test-Path $inbox)) { [IO.File]::WriteAllText($inbox, '') }
function Count-Lines { try { @([IO.File]::ReadAllLines($inbox)).Count } catch { -1 } }
if (-not (Test-Path $seen)) { Set-Content $seen (Count-Lines) }
$done = [int](Get-Content $seen)
while ($true) {
    [IO.File]::WriteAllText($flag, '')
    $n = Count-Lines
    if ($n -gt $done) {
        Start-Sleep -Milliseconds 800
        $all = @([IO.File]::ReadAllLines($inbox))
        for ($i = $done; $i -lt $all.Count; $i++) { 'PANEL CHAT: ' + $all[$i] }
        Set-Content $seen $all.Count
        exit 0
    }
    Start-Sleep -Seconds 1
}
