# FCO live connection. One hidden Claude stays open for as long as FCO runs:
#   FCO -> inbox.txt -> here -> Claude's input      (FCO wakes this up, so it starts at once)
#   Claude's words -> live.txt -> FCO               (shown while Claude writes them)
#   the finished answer -> reply.txt + status.txt   (same files as before, so everything else keeps working)
# Saves usage: a short prompt of its own (live-prompt.txt) instead of Claude Code's big one, only 3 tools, pictures
# sent along directly (no extra step to open them), and a fresh conversation when the old one gets long or cold.
# Claude can only read and search here: it has no tool that can change a file. Log: helper.log.
param([string]$Dir = $PSScriptRoot, [int]$MaxContext = 45000, [int]$IdleMinutes = 50, [switch]$NoFcoCheck)
$ErrorActionPreference = 'Continue'
$d = $Dir; Set-Location $d
$utf8 = New-Object Text.UTF8Encoding $false
function P($n) { Join-Path $d $n }
$inbox = P 'inbox.txt'; $seen = P '.seen-inbox'; $flag = P 'listening.flag'; $pidFile = P 'helper.pid'; $log = P 'helper.log'
$reply = P 'reply.txt'; $status = P 'status.txt'; $live = P 'live.txt'; $cancel = P 'cancel.flag'; $notes = P 'game-notes.md'

function Log($t) {
    try {
        if ((Test-Path $log) -and (Get-Item $log).Length -gt 200KB) { Remove-Item $log -Force }
        [IO.File]::AppendAllText($log, ('{0:yyyy-MM-dd HH:mm:ss.fff}  {1}' -f (Get-Date), $t) + "`r`n", $utf8)
    } catch { }
}
function Put($file, $text) {                      # FCO may be reading it at that moment: try again
    for ($i = 0; $i -lt 10; $i++) { try { [IO.File]::WriteAllText($file, $text, $utf8); return } catch { Start-Sleep -Milliseconds 15 } }
}
function Say($text, $state, $summary) { Put $status "$state`n$summary"; Put $reply $text; Remove-Item $live -ErrorAction SilentlyContinue }
function FcoRunning { $NoFcoCheck -or ([Diagnostics.Process]::GetProcessesByName('FCO').Length -gt 0) }
function Setting($k, $def) {
    try { if ([IO.File]::ReadAllText((P 'settings.ini')) -match "(?m)^$k=(.*?)\s*$") { return $matches[1] } } catch { }
    $def
}

# ---- only one helper, and none while a Claude window already listens
if (Test-Path $pidFile) {
    $old = Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($old -and $old -ne "$PID" -and (Get-Process -Id $old -ErrorAction SilentlyContinue | Where-Object ProcessName -eq 'powershell')) { exit 0 }
}
if ((Test-Path $flag) -and ((Get-Date) - (Get-Item $flag).LastWriteTime).TotalSeconds -lt 5) {
    Log 'A Claude window is already listening to FCO: live connection not started.'; exit 0
}
[IO.File]::WriteAllText($pidFile, "$PID")
Remove-Item $live, $cancel -ErrorAction SilentlyContinue

$claude = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
if (-not (Test-Path $claude)) { $claude = (Get-Command claude.exe -ErrorAction SilentlyContinue).Source }
if (-not $claude) {
    Log 'Claude Code not found.'
    Say "Claude couldn't start: Claude Code isn't installed.`nIn FCO: Settings > Claude > **SET UP CLAUDE**." 'need' 'Claude Code is not installed'
    Remove-Item $pidFile -ErrorAction SilentlyContinue; exit 1
}

# ---- messages. Read by byte position, so a long inbox costs nothing.
if (-not (Test-Path $inbox)) { [IO.File]::WriteAllText($inbox, '') }
function Count-Lines { try { @([IO.File]::ReadAllLines($inbox)).Count } catch { 0 } }
$pos = (Get-Item $inbox).Length
$done0 = 0
if ([int]::TryParse((Get-Content $seen -ErrorAction SilentlyContinue | Select-Object -First 1), [ref]$done0)) {
    $n = Count-Lines                                             # sent while this was starting: still answered
    if ($n -gt $done0 -and $n - $done0 -le 3 -and ((Get-Date) - (Get-Item $inbox).LastWriteTime).TotalMinutes -lt 2) {
        $tail = (@([IO.File]::ReadAllLines($inbox))[$done0..($n - 1)] -join "`n") + "`n"
        $pos = [Math]::Max(0, $pos - $utf8.GetByteCount($tail))
    }
}
function NewMessages {
    $len = 0; try { $len = [IO.FileInfo]::new($inbox).Length } catch { }
    if ($len -lt $script:pos) { $script:pos = 0 }                # the inbox was reset
    if ($len -le $script:pos) { return @() }
    try {
        $fs = [IO.File]::Open($inbox, 'Open', 'Read', 'ReadWrite')
        [void]$fs.Seek($script:pos, 'Begin'); $b = New-Object byte[] ($len - $script:pos); $r = $fs.Read($b, 0, $b.Length); $fs.Close()
    } catch { return @() }
    $end = [Array]::LastIndexOf($b, [byte]10, [Math]::Max(0, $r - 1))
    if ($end -lt 0) { return @() }                               # FCO is still writing the line
    $script:pos += $end + 1
    Set-Content $seen (Count-Lines)
    @($utf8.GetString($b, 0, $end).TrimStart([char]0xFEFF) -split "`r?`n" | Where-Object { $_.Trim() })
}

# ---- pictures go along inside the message, shrunk to the size Claude looks at anyway
Add-Type -AssemblyName System.Drawing
function ImageBlock($path) {
    try {
        $img = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))))
        $k = [Math]::Min(1.0, 1568 / [Math]::Max($img.Width, $img.Height))
        $bmp = New-Object Drawing.Bitmap ([int]($img.Width * $k)), ([int]($img.Height * $k))
        $g = [Drawing.Graphics]::FromImage($bmp); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($img, 0, 0, $bmp.Width, $bmp.Height); $g.Dispose()
        $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
        $ep = New-Object Drawing.Imaging.EncoderParameters 1
        $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]88)
        $ms = New-Object IO.MemoryStream; $bmp.Save($ms, $enc, $ep); $bmp.Dispose(); $img.Dispose()
        @{ type = 'image'; source = @{ type = 'base64'; media_type = 'image/jpeg'; data = [Convert]::ToBase64String($ms.ToArray()) } }
    } catch { Log "Picture not sent ($path): $($_.Exception.Message)"; $null }
}

# ---- the profile goes along once, and again only when it changed
$script:profSent = ''
function ProfileText($msg) {
    if ($msg -notmatch '\[profile: ([^\]]+)\]') { return '' }
    $f = P "profiles\$($matches[1]).txt"
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    $t = [IO.File]::ReadAllText($f)
    $key = ($t -replace '(?m)^(detected|updated|xp|zone|health|power|durabilityLowest%|gold|buffs|party)=.*$', '').GetHashCode().ToString() + $f
    if ($key -eq $script:profSent) { return '' }
    $script:profSent = $key
    if ($t.Length -gt 9000) { $t = ($t -replace '(?m)^macro\..*\r?\n', '') }
    if ($t.Length -gt 9000) { $t = $t.Substring(0, 9000) }
    "<player profile>`n$t`n</player profile>`n"
}

# ---- the Claude process
$script:p = $null; $script:read = $null; $script:ctx = 0; $script:last = Get-Date; $script:recent = New-Object Collections.ArrayList
function StartClaude {
    $a = '-p --verbose --input-format stream-json --output-format stream-json --include-partial-messages --no-session-persistence' +
        ' --system-prompt-file "' + (P 'live-prompt.txt') + '" --tools Read,WebSearch,WebFetch' +
        ' --allowedTools "Read(./screen.jpg),Read(./game-notes.md),WebSearch,WebFetch"' +
        ' --strict-mcp-config --setting-sources "" --disable-slash-commands --effort ' + (Setting 'LiveEffort' 'low').ToLower()
    $m = (Setting 'LiveModel' 'Default').ToLower()
    if ($m -match '^(opus|sonnet|haiku)$') { $a += " --model $m" }
    $si = New-Object Diagnostics.ProcessStartInfo $claude, $a
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.WorkingDirectory = $d
    $si.RedirectStandardInput = $true; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true
    $si.StandardOutputEncoding = $utf8; $si.StandardErrorEncoding = $utf8
    $script:p = [Diagnostics.Process]::Start($si)
    $script:read = $script:p.StandardOutput.ReadLineAsync(); $script:errText = $script:p.StandardError.ReadToEndAsync()
    $script:ctx = 0; $script:profSent = ''; $script:fresh = $true; $script:model = $m; $script:effort = Setting 'LiveEffort' 'low'
    Log "Claude started (pid $($script:p.Id), model $m)."
}
function StopClaude { if ($script:p) { try { if (-not $script:p.HasExited) { $script:p.Kill() } } catch { }; $script:p = $null } }
function SendJson($o) {
    $b = $utf8.GetBytes(($o | ConvertTo-Json -Depth 8 -Compress) + "`n")
    $s = $script:p.StandardInput.BaseStream; $s.Write($b, 0, $b.Length); $s.Flush()
}

$script:busy = $false; $script:text = ''; $script:shown = ''; $script:cancelled = $false
function Ask($lines) {
    $cold = ((Get-Date) - $script:last).TotalMinutes -gt $IdleMinutes
    $changed = $script:model -ne (Setting 'LiveModel' 'Default').ToLower() -or $script:effort -ne (Setting 'LiveEffort' 'low')
    if (-not $script:busy -and ($script:ctx -gt $MaxContext -or ($cold -and $script:ctx -gt 8000) -or $changed)) {
        Log "Fresh conversation (context $($script:ctx), idle $([int]((Get-Date) - $script:last).TotalMinutes) min)."
        StopClaude
    }
    if (-not $script:p -or $script:p.HasExited) { StartClaude }
    $msg = ($lines | ForEach-Object { $_ -replace '^\d\d:\d\d:\d\d \| ', '' }) -join "`n"
    $content = New-Object Collections.ArrayList
    $pre = ProfileText $msg
    if ($script:fresh -and $script:recent.Count) {
        $pre += "<earlier in this chat>`n" + ($script:recent -join "`n") + "`n</earlier in this chat>`n"
    }
    $script:fresh = $false
    $files = [regex]::Matches($msg, '\{(?:photo \d+|focus|watch)[^}]*?= (?<f>[A-Za-z]:\\[^}]*?\.(?:png|jpg))')
    foreach ($m in $files) { $b = ImageBlock $m.Groups['f'].Value; if ($b) { [void]$content.Add($b) } }
    if ($files.Count) { $msg += "`n(The picture(s) above are the ones named in this message, in that order. No need to open them.)" }
    [void]$content.Add(@{ type = 'text'; text = $pre + $msg })
    $script:q = $msg -replace '\{(photo|focus|watch|screen|game data)[^}]*\}', '' -replace '\[profile: [^\]]*\] ?', ''
    if (-not $script:busy) { $script:text = ''; $script:shown = ''; $script:t0 = Get-Date; $script:tFirst = $null }
    $script:busy = $true; $script:cancelled = $false; $script:last = Get-Date
    Remove-Item $cancel -ErrorAction SilentlyContinue
    try { SendJson @{ type = 'user'; message = @{ role = 'user'; content = $content } } }
    catch { Log "Send failed: $($_.Exception.Message)"; $script:busy = $false; StopClaude; Say "The connection to Claude dropped. Send that again." 'need' 'Connection dropped'; return }
    Put $status "busy`nClaude is thinking"
    Log "Message ($($files.Count) pictures): $($script:q.Substring(0, [Math]::Min(120, $script:q.Length)))"
}
function SaveNotes($t) {
    foreach ($m in [regex]::Matches($t, '\[note: ([^\]]{5,400})\]')) {
        $l = "- $($m.Groups[1].Value.Trim())"
        try {
            $cur = if (Test-Path $notes) { [IO.File]::ReadAllText($notes) } else { "# WoW: Forever game notes`r`n" }
            $h = "## $(Get-Date -Format 'yyyy-MM-dd') (from the overlay)"
            if (-not $cur.Contains($l)) {
                if (-not $cur.Contains($h)) { $cur = $cur.TrimEnd() + "`r`n`r`n$h`r`n" }
                [IO.File]::WriteAllText($notes, $cur.TrimEnd() + "`r`n$l`r`n", $utf8)
            }
        } catch { }
    }
    ($t -replace '\s*\[note: [^\]]*\]', '').Trim()
}
function Handle($line) {
    try { $e = $line | ConvertFrom-Json } catch { return }
    if ($e.type -eq 'stream_event') {
        if ($e.parent_tool_use_id) { return }
        $v = $e.event
        if ($v.type -eq 'content_block_delta' -and $v.delta.type -eq 'text_delta') {
            if (-not $script:tFirst) { $script:tFirst = Get-Date }
            $script:text += $v.delta.text
        }
        elseif ($v.type -eq 'message_start') {
            $u = $v.message.usage; $script:ctx = [int]$u.input_tokens + [int]$u.cache_read_input_tokens + [int]$u.cache_creation_input_tokens
            $script:text = ''                                    # words before a search ("let me check") don't stay
        }
        elseif ($v.type -eq 'content_block_start' -and $v.content_block.type -match 'tool_use') {
            $w = switch -Regex ($v.content_block.name) { 'WebSearch' { 'Searching the web' } 'WebFetch' { 'Reading a web page' } 'Read' { 'Looking at your screen' } default { 'Working' } }
            Put $status "busy`n$w"; Log "  $w ($([int]((Get-Date) - $script:t0).TotalMilliseconds) ms)"
        }
    }
    elseif ($e.type -eq 'result') {
        $ms = [int]((Get-Date) - $script:t0).TotalMilliseconds; $u = $e.usage
        $f = if ($script:tFirst) { [int]($script:tFirst - $script:t0).TotalMilliseconds } else { 0 }
        Log "Answered: first word $f ms, done $ms ms, context $($script:ctx), new $($u.input_tokens + $u.cache_creation_input_tokens), cached $($u.cache_read_input_tokens), out $($u.output_tokens)."
        $script:busy = $false; $script:last = Get-Date
        if ($script:cancelled) { $script:cancelled = $false; Remove-Item $live -ErrorAction SilentlyContinue; return }
        $t = if ($e.result) { [string]$e.result } else { $script:text }
        if ($e.is_error -or -not $t.Trim()) {
            $hint = if ($t -match '(?i)log ?in|authenticat|api key|credential') { "`nIn FCO: Settings > Claude > **SET UP CLAUDE** to log in." } else { '' }
            Log "Problem: $t"; Say ("Claude couldn't answer." + $(if ($t.Trim()) { "`n$t" }) + $hint) 'need' 'Claude could not answer'
            return
        }
        $t = SaveNotes $t
        [void]$script:recent.Add("Player: $($script:q.Trim())`nYou: $(if ($t.Length -gt 500) { $t.Substring(0, 500) + '...' } else { $t })")
        while ($script:recent.Count -gt 3) { $script:recent.RemoveAt(0) }
        Say $t 'done' ('Answered in {0:0.0} s' -f ($ms / 1000))
    }
}

# ---- main loop
Log "Live connection started. Claude Code: $claude"
StartClaude                                                      # warm and waiting before the first question
$gone = 0; $shownAt = Get-Date; $clock = [Diagnostics.Stopwatch]::StartNew(); $nextFlag = 0; $nextCheck = 0
# Sleeps until FCO sent something (the wake event) or Claude wrote something; looks by itself once a second in case a wake-up got lost.
$wake = New-Object Threading.EventWaitHandle $false, 'AutoReset', 'Local\FCO-wake'
while ($true) {
    $now = $clock.ElapsedMilliseconds
    if ($now -ge $nextFlag) { $nextFlag = $now + 3000; try { [IO.File]::WriteAllText($flag, '') } catch { } }
    if ($now -ge $nextCheck) { $nextCheck = $now + 8000; if (FcoRunning) { $gone = 0 } elseif (++$gone -ge 2) { break } }
    $new = @(NewMessages)
    if ($new.Count) { Ask $new }
    if ($script:busy -and (Test-Path $cancel)) {
        Remove-Item $cancel -ErrorAction SilentlyContinue
        $script:cancelled = $true; Log 'Cancelled by the player.'
        try { SendJson @{ type = 'control_request'; request_id = [guid]::NewGuid().ToString(); request = @{ subtype = 'interrupt' } } } catch { StopClaude; $script:busy = $false }
        Remove-Item $live -ErrorAction SilentlyContinue
    }
    $k = 0
    while ($script:read -and $script:read.IsCompleted -and $k++ -lt 200) {
        $line = $script:read.Result
        if ($null -eq $line) { $script:read = $null; break }
        $script:read = $script:p.StandardOutput.ReadLineAsync()
        Handle $line
    }
    if ($script:busy -and -not $script:cancelled -and $script:text -ne $script:shown -and ((Get-Date) - $shownAt).TotalMilliseconds -ge 90) {
        Put $live $script:text; $script:shown = $script:text; $shownAt = Get-Date
    }
    if ($script:p -and $script:p.HasExited -and $null -eq $script:read) {
        $err = ''; try { $err = $script:errText.Result } catch { }
        Log "Claude stopped (code $($script:p.ExitCode)). $err"
        $script:p = $null
        if ($script:busy) {
            $script:busy = $false
            $hint = if ($err -match '(?i)log ?in|authenticat|credential') { "`nIn FCO: Settings > Claude > **SET UP CLAUDE** to log in." } else { '' }
            Say "Claude stopped before it could answer. Send that again.$hint" 'need' 'Claude stopped'
        }
    }
    if ($script:busy -and ((Get-Date) - $script:t0).TotalMinutes -gt 5) {
        Log 'No answer after 5 minutes: restarted Claude.'; StopClaude; $script:busy = $false
        Say "That took over 5 minutes, so FCO stopped it. Try again, or ask a smaller question." 'need' 'Took too long'
    }
    $ms = 1000
    if ($script:busy -and -not $script:cancelled -and $script:text -ne $script:shown) { $ms = [int][Math]::Max(1, 90 - ((Get-Date) - $shownAt).TotalMilliseconds) }
    if ($script:read) { [void][Threading.WaitHandle]::WaitAny([Threading.WaitHandle[]]@($wake, ([IAsyncResult]$script:read).AsyncWaitHandle), $ms) } else { [void]$wake.WaitOne($ms) }
}
StopClaude
Log 'FCO closed: live connection stopped.'
Remove-Item $pidFile, $flag, $live -ErrorAction SilentlyContinue
