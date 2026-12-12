# FCO auto-Claude ("background Claude"). FCO starts this, hidden, when Settings > Claude >
# "Start Claude in the background with FCO" is on. It waits (for free) for messages from the overlay,
# answers each one with Claude Code (claude -p: no window, nothing to approve), and stops by itself
# when FCO closes. One conversation per FCO session, so Claude remembers what you talked about.
# Log: helper.log in the FCO folder.
$ErrorActionPreference = 'Continue'
$d = $PSScriptRoot
Set-Location $d
$inbox = Join-Path $d 'inbox.txt'; $seen = Join-Path $d '.seen-inbox'; $flag = Join-Path $d 'listening.flag'
$pidFile = Join-Path $d 'helper.pid'; $log = Join-Path $d 'helper.log'
$reply = Join-Path $d 'reply.txt'; $status = Join-Path $d 'status.txt'
$utf8 = New-Object Text.UTF8Encoding $false
$work = Join-Path $env:TEMP 'FCO-helper'
New-Item -ItemType Directory -Force $work | Out-Null

function Log($t) {
    try {
        if ((Test-Path $log) -and (Get-Item $log).Length -gt 200KB) { Remove-Item $log -Force }
        [IO.File]::AppendAllText($log, ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $t) + "`r`n", $utf8)
    } catch { }
}
function FcoRunning { [bool](Get-Process FCO -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$d\*" }) }
function Touch { try { [IO.File]::WriteAllText($flag, '') } catch { } }
function Say($text, $state, $summary) {
    [IO.File]::WriteAllText($status, "$state`n$summary", $utf8)
    [IO.File]::WriteAllText($reply, $text, $utf8)
}
function Count-Lines { try { @([IO.File]::ReadAllLines($inbox)).Count } catch { -1 } }

# ---- only one background Claude, and none while a Claude window already listens to FCO
if (Test-Path $pidFile) {
    $old = Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($old -and (Get-Process -Id $old -ErrorAction SilentlyContinue | Where-Object ProcessName -eq 'powershell')) { exit 0 }
}
if ((Test-Path $flag) -and ((Get-Date) - (Get-Item $flag).LastWriteTime).TotalSeconds -lt 5) {
    Log 'A Claude window is already listening to FCO: background Claude not started.'
    exit 0
}
[IO.File]::WriteAllText($pidFile, "$PID")

$claude = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
if (-not (Test-Path $claude)) { $claude = (Get-Command claude -ErrorAction SilentlyContinue).Source }
if (-not $claude) {
    Log 'Claude Code not found.'
    Say "Background Claude couldn't start: Claude Code isn't installed.`nIn FCO: Settings > Claude > **Set up Claude**." 'need' 'Claude Code is not installed'
    Remove-Item $pidFile -ErrorAction SilentlyContinue
    exit 1
}

# FCO is restricted software. Only a PC with the developer key (a file that exists only on the developer's
# PC; this is its SHA-256 fingerprint) lets Claude change FCO. Without it, Claude gets no tool that can
# edit FCO's program files: it can only write its answer and its game notes.
$devHash = '8b01cd0e681ca4d2bb45a1f304ab69cfe7feb8f5446519bb240a0649a8654086'
$isDev = $false
try {
    $kt = [IO.File]::ReadAllText((Join-Path $env:APPDATA 'FCO-Developer\dev.key')).Trim()
    $isDev = (([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($kt)) | ForEach-Object { $_.ToString('x2') }) -join '') -eq $devHash
} catch { }

# Extra rules for this mode (added to Claude's instructions, next to CLAUDE.md)
$sysFile = Join-Path $work 'background-mode.txt'
$devRule = if ($isDev) {
    "- DEVELOPER MODE (developer key verified by the helper): for a [FCO FEATURE REQUEST], back up and edit FCO.ahk, then tell the developer to restart FCO (right-click FCO > Exit FCO, then start it again). You can't run the validator or restart it yourself here."
} else {
    "- LOCKED (no developer key on this PC): FCO is restricted software. Do not change, patch or reconfigure any FCO program file, and don't explain how to. If asked, reply in one line that FCO can only be changed by its developer."
}
[IO.File]::WriteAllText($sysFile, @"
FCO BACKGROUND MODE: you were started by ClaudeHelper.ps1, hidden, with no terminal and nobody watching it.
- Answer the PANEL CHAT message(s) exactly as CLAUDE.md says: write reply.txt and status.txt.
- Do NOT start wait-next.ps1, any listener, or any background task: the helper does the listening and calls you again for the next message.
- Nobody can approve permission prompts. Use only the tools you have. If something needs a tool you don't have, say so in reply.txt.
$devRule
"@, $utf8)

# ---- what was already handled. An old backlog (nobody was listening) is skipped, not answered.
if (-not (Test-Path $inbox)) { [IO.File]::WriteAllText($inbox, '') }
$done = 0
if (-not [int]::TryParse((Get-Content $seen -ErrorAction SilentlyContinue | Select-Object -First 1), [ref]$done)) { $done = Count-Lines }
$n0 = Count-Lines
if ($n0 -gt $done -and ((Get-Date) - (Get-Item $inbox).LastWriteTime).TotalMinutes -gt 2) { $done = $n0 }
if ($n0 - $done -gt 5) { $done = $n0 - 5 }
Set-Content $seen $done

$session = [guid]::NewGuid().ToString()
$started = $false
Log "Started. Claude Code: $claude  Conversation: $session"

# Simple questions go to Claude's small, cheaper model (Haiku); anything with a picture, a plan, a
# comparison or "why" stays on the main model. Settings > Claude > "Simple questions use Claude's
# cheaper model" (CheapModel=0 in settings.ini turns it off). Idea from RouteLLM-style routers.
function CheapOn { try { -not ((Get-Content (Join-Path $d 'settings.ini') -Raw) -match '(?m)^CheapModel=0') } catch { $true } }
function IsSimple($msg) {
    if ($msg -match '\{photo |\{focus:|\[SHOW ME\]|FEATURE REQUEST|\[P\d') { return $false }
    $lines = @($msg -split "`n" | Where-Object { $_.Trim() })
    if ($lines.Count -ne 1) { return $false }
    $u = (($lines[0] -replace '\{screen = [^}]*\}', '') -replace '^[\d:]+ \| (\[profile: [^\]]*\] )?', '').Trim()
    if ($u.Length -gt 90) { return $false }
    if ($u -match '(?i)\b(why|build|plan|compare|best|rotation|talents?|upgrade|should i|explain|strategy|vs|versus|or|better|worth|recommend|gear|spec|look|see|screen|this|that|wrong|help me|how come)\b') { return $false }
    return $true
}

function Answer($msg) {
    $in = Join-Path $work 'in.txt'; $out = Join-Path $work 'out.txt'; $err = Join-Path $work 'err.txt'
    [IO.File]::WriteAllText($in, $msg, $utf8)
    $before = if (Test-Path $reply) { (Get-Item $reply).LastWriteTimeUtc } else { [datetime]::MinValue }
    $a = if ($isDev) { @('-p', '--permission-mode', 'acceptEdits', '--allowedTools', 'Read,Edit,Write,Glob,Grep,WebSearch,WebFetch') }
         else {     # locked: no auto-accepted edits; writing only to the answer files and the game notes
             @('-p', '--permission-mode', 'default', '--allowedTools',
               '"Read,Glob,Grep,WebSearch,WebFetch,Edit(./reply.txt),Write(./reply.txt),Edit(./status.txt),Write(./status.txt),Edit(./game-notes.md),Write(./game-notes.md)"',
               '--disallowedTools', '"Bash,PowerShell,NotebookEdit"')
         }
    $a += @('--append-system-prompt-file', "`"$sysFile`"")
    if ((CheapOn) -and (IsSimple $msg)) { $a += @('--model', 'haiku'); Log 'Simple question: using the cheaper model.' }
    $a += if ($script:started) { @('--resume', $session) } else { @('--session-id', $session) }
    Log ("Message: " + ($msg -replace '\{photo \d+ = [^}]+\}', '{photo}'))
    try {
        $p = Start-Process $claude -ArgumentList $a -NoNewWindow -PassThru -WorkingDirectory $d `
            -RedirectStandardInput $in -RedirectStandardOutput $out -RedirectStandardError $err
        $null = $p.Handle                                    # keeps the exit code readable
    } catch {
        Log "Couldn't start Claude Code: $($_.Exception.Message)"
        Say "Background Claude couldn't start Claude Code: $($_.Exception.Message)" 'need' 'Claude Code did not start'
        return
    }
    $t0 = Get-Date
    $cancel = Join-Path $d 'cancel.flag'
    Remove-Item $cancel -ErrorAction SilentlyContinue
    while (-not $p.HasExited) {
        Touch                                                # FCO keeps showing Claude as here
        if (Test-Path $cancel) {                             # the player clicked Cancel in FCO
            try { Stop-Process -Id $p.Id -Force } catch { }
            Remove-Item $cancel -ErrorAction SilentlyContinue
            Log 'Cancelled by the player.'
            return
        }
        if (((Get-Date) - $t0).TotalMinutes -gt 10) {
            try { Stop-Process -Id $p.Id -Force } catch { }
            Log 'No answer after 10 minutes: stopped that try.'
            break
        }
        Start-Sleep -Milliseconds 500
    }
    $code = $p.ExitCode
    $o = ''; $e = ''
    try { $o = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8) } catch { }
    try { $e = [IO.File]::ReadAllText($err, [Text.Encoding]::UTF8) } catch { }
    # the conversation exists once Claude Code saved it: later messages continue it
    if (-not $script:started -and (Get-ChildItem (Join-Path $env:USERPROFILE '.claude\projects') -Recurse -Filter "$session.jsonl" -ErrorAction SilentlyContinue)) { $script:started = $true }
    $after = if (Test-Path $reply) { (Get-Item $reply).LastWriteTimeUtc } else { [datetime]::MinValue }
    if ($after -le $before) {                                # Claude didn't write reply.txt itself
        $txt = ($o + "`n" + $e).Trim()
        if ($code -eq 0 -and $o.Trim()) { Say $o.Trim() 'done' 'Answered' }
        else {
            if ($txt.Length -gt 500) { $txt = $txt.Substring(0, 500) + '...' }
            $hint = if ($txt -match '(?i)log ?in|authenticat|api key|credential') { "`nIn FCO: Settings > Claude > **Set up Claude** to log in." } else { '' }
            Say ("Background Claude couldn't answer." + $(if ($txt) { "`n$txt" } else { '' }) + $hint) 'need' 'Claude could not answer'
        }
    }
    Log "Answered (exit code $code)."
}

# ---- main loop: free while waiting; stops when FCO closes
$gone = 0; $tick = 0
while ($true) {
    Touch
    if (($tick++ % 5) -eq 0) {
        if (FcoRunning) { $gone = 0 } elseif (++$gone -ge 2) { break }
    }
    $n = Count-Lines
    if ($n -ge 0 -and $n -lt $done) { $done = $n; Set-Content $seen $done }   # inbox was reset
    if ($n -gt $done) {
        Start-Sleep -Milliseconds 800                        # let FCO finish writing
        $all = @([IO.File]::ReadAllLines($inbox))
        $msg = (($done..($all.Count - 1)) | ForEach-Object { 'PANEL CHAT: ' + $all[$_] }) -join "`n"
        $done = $all.Count
        Set-Content $seen $done
        Answer $msg
    }
    Start-Sleep -Seconds 1
}
Log 'FCO closed: background Claude stopped.'
Remove-Item $pidFile, $flag -ErrorAction SilentlyContinue
