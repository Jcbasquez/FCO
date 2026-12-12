#Requires AutoHotkey v2.0
; ============================================================================================
;  FCO looks after itself: backups of everything that's yours, and a check-up that finds and fixes problems.
;  Works without Claude. Nothing here leaves the PC; the only download is "Repair" (FCO's own release).
;
;  backups\<date time kind>\  = copies of the player's files. Kinds: auto (once a day, when something changed),
;  manual, "before restore / reset / update" (a way back), "from file" (a backup loaded from another PC).
;  FCO.ahk calls this file through CareCall(), so FCO still starts when it's missing.
; ============================================================================================
CARE_ADDON := "1.2.1"                              ; the addon version that belongs to this FCO (same as addon\FCO\FCO.toc)
CARE_FILES := ["settings.ini", "position.ini", "quick-prompts.txt", "mixes.ini", "saved-macros.txt", "game-notes.md"
    , "bot-answers.txt", "bot-stats.ini", "history.txt"]
CARE_PROGRAM := ["FCO.exe", "FCO.ahk", "GameData.ahk", "Care.ahk", "ClaudeLive.ps1", "live-prompt.txt", "DataPack.ps1", "ClaudeHelper.ps1"
    , "SetupClaude.ps1", "AdminSetup.ps1", "Update.ps1", "Uninstall.ps1", "CLAUDE.md"]
CARE_KEEP := Map("auto", 14, "manual", 20, "from file", 5, "before restore", 5, "before reset", 5, "before update", 5)
CARE_HEALED := []                                  ; what the start of FCO had to bring back

CareRoot() => DIR "\backups"

; ---------------- making backups ----------------
CareList(base) {                                   ; the player's files that exist under a folder
    out := []
    for nm in CARE_FILES
        if FileExist(base "\" nm)
            out.Push(nm)
    loop files base "\profiles\*.txt"
        out.Push("profiles\" A_LoopFileName)
    return out
}

; A crash or power cut while Windows was writing leaves a file of zeros, or an empty one.
CareBroken(path) {
    if !FileExist(path)
        return false
    try raw := FileRead(path, "RAW")
    catch
        return false                               ; in use right now: that isn't broken
    skip := raw.Size >= 3 && NumGet(raw, 0, "UChar") = 0xEF && NumGet(raw, 1, "UChar") = 0xBB && NumGet(raw, 2, "UChar") = 0xBF ? 3 : 0       ; the mark text files start with
    if (raw.Size = skip)                           ; an empty quick-question list or chat is fine, these two never are
        return RegExMatch(path, "i)(\\settings\.ini|\\profiles\\[^\\]+\.txt)$") > 0
    loop Min(raw.Size - skip, 4096)
        if NumGet(raw, skip + A_Index - 1, "UChar")
            return false
    return true
}

CareSame(a, b) {
    if (!FileExist(a) || !FileExist(b) || FileGetSize(a) != FileGetSize(b))
        return false
    if !FileGetSize(a)
        return true
    x := FileRead(a, "RAW"), y := FileRead(b, "RAW")
    return x.Size = y.Size && DllCall("msvcrt\memcmp", "Ptr", x, "Ptr", y, "UPtr", x.Size, "CDecl Int") = 0
}

CareBackup(kind := "manual") {                     ; returns the backup's name, or "" when it didn't work
    nm := FormatTime(, "yyyy-MM-dd HHmmss") " " kind, to := CareRoot() "\" nm, tmp := CareRoot() "\unfinished"
    if DirExist(to)                                ; twice in one second: the first one is the same
        return nm
    try {
        if DirExist(tmp)
            DirDelete tmp, true
        DirCreate tmp "\profiles"
        n := 0
        for rel in CareList(DIR)
            if !CareBroken(DIR "\" rel)            ; a broken file must never push out a good copy
                FileCopy(DIR "\" rel, tmp "\" rel, true), n++
        if !n
            return ""
        DirMove tmp, to, "R"                       ; only a finished backup gets its real name
    } catch as e {
        LogError(e, 0)
        return ""
    }
    CarePrune(kind)
    return nm
}

CareBackups() {                                    ; newest first: {name, path, at, kind}
    names := "", out := []
    loop files CareRoot() "\*", "D"
        if RegExMatch(A_LoopFileName, "^\d{4}-\d\d-\d\d \d{6} [a-z ]+$")
            names .= A_LoopFileName "`n"
    if (names = "")
        return out
    for nm in StrSplit(Sort(RTrim(names, "`n"), "R"), "`n")
        out.Push({name: nm, path: CareRoot() "\" nm, at: StrReplace(SubStr(nm, 1, 10), "-") SubStr(nm, 12, 6), kind: SubStr(nm, 19)})
    return out
}

CarePrune(kind) {                                  ; old ones go, per kind, so automatic ones never push out yours
    n := 0, most := CARE_KEEP.Get(kind, 5)
    for b in CareBackups()
        if (b.kind = kind && ++n > most)
            try DirDelete b.path, true
}

; Once a day, and only when something really changed since the last backup.
CareAuto() {
    if !S["AutoBackup"]
        return ""
    all := CareBackups()
    for b in all
        if (b.kind = "auto" && SubStr(b.at, 1, 8) = SubStr(A_Now, 1, 8))
            return ""
    if all.Length {
        changed := false
        for rel in CareList(DIR)
            if (rel != "position.ini" && rel != "bot-stats.ini" && !CareSame(DIR "\" rel, all[1].path "\" rel)) {
                changed := true
                break
            }
        if !changed
            return ""
    }
    return CareBackup("auto")
}

; ---------------- getting things back ----------------
; Runs before FCO reads its settings. Only touches files that are really broken (see CareBroken).
CareHeal() {
    bad := []
    for rel in CareList(DIR)
        if CareBroken(DIR "\" rel)
            bad.Push(rel)
    if !bad.Length
        return 0
    all := CareBackups(), fixed := 0
    for rel in bad {
        got := ""
        for b in all
            if (FileExist(b.path "\" rel) && !CareBroken(b.path "\" rel)) {
                try FileCopy(b.path "\" rel, DIR "\" rel, true), got := CareWhen(b.at)
                break
            }
        if (got = "" && rel = "settings.ini")      ; no copy to bring back: start clean, zeros can't be read
            try FileDelete DIR "\" rel
        if (got != "")
            fixed++
        CARE_HEALED.Push(CareNice(rel) (got != "" ? ": brought back from your backup of " got : ": no backup had it"))
    }
    return fixed
}

CareNice(rel) {
    static nms := Map("settings.ini", "your settings", "position.ini", "the panel's position", "quick-prompts.txt", "your quick questions", "mixes.ini", "your volume mixes"
        , "saved-macros.txt", "your saved macros", "game-notes.md", "the game notes", "bot-answers.txt", "saved answers", "bot-stats.ini", "the usage counts", "history.txt", "the chat")
    return nms.Has(rel) ? nms[rel] : "the profile " RegExReplace(rel, "i)^profiles\\|\.txt$")
}

CareRestore(b, ask := true) {
    has := CareList(b.path)
    if !has.Length
        return Tip("That backup is empty.")
    if (ask && !AskYes("Go back to your backup of " CareWhen(b.at) "?`n`nSettings, chat, macros and profiles become what they were then. Profiles you made later stay.`n`nFCO first backs up how things are now, so you can undo this. It restarts for a second.", "Restore", "Cancel", true, "Restore a backup"))
        return false
    if (CareBackup("before restore") = "") {
        Tip("FCO couldn't back up how things are now, so nothing was changed.")
        return false
    }
    StopHelper()
    missed := ""
    for rel in has {
        if CareBroken(b.path "\" rel)
            continue
        try CareCopy(b.path "\" rel, DIR "\" rel)
        catch as e
            LogError(e, 0), missed .= (missed = "" ? "" : ", ") CareNice(rel)
    }
    IniWrite 1, F.ini, "s", "FirstRunDone"
    IniWrite FCO_VERSION, F.ini, "s", "LastVersion"
    IniWrite "Restored your backup of " CareWhen(b.at) "." (missed != "" ? " Not restored: " missed "." : "") " To undo it: Settings > Backups, and pick the one from just before.", F.ini, "s", "CareNote"
    CareRestart()
    return true
}

CareCopy(from, to) {                               ; whole or not at all
    FileCopy from, to ".new", true
    if !DllCall("MoveFileEx", "Str", to ".new", "Str", to, "UInt", 9)
        throw OSError()
}

CareRestart() {
    global FCO_MUTEX, KEEP_LIB
    KEEP_LIB := true                               ; photos stay: the new FCO picks them up
    if FCO_MUTEX                                   ; or the new FCO thinks this one is still running
        DllCall("CloseHandle", "Ptr", FCO_MUTEX), FCO_MUTEX := 0
    Reload
}

CareStart() {                                      ; a moment after FCO opened
    if CARE_HEALED.Length {
        t := ""
        for x in CARE_HEALED
            t .= "`n- " x
        AddHist("Note", "Some files were damaged, probably by a crash or power cut:" t)
        CARE_HEALED.Length := 0
    }
    if ((nt := IniRead(F.ini, "s", "CareNote", "")) != "") {
        try IniDelete F.ini, "s", "CareNote"
        AddHist("Note", nt)
    }
    SetTimer CareAuto, 3600000
    CareAuto()
}

; ---------------- a backup as one file: for another PC, or a safe place ----------------
CareRunPs(cmd) {
    try return RunWait('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$ErrorActionPreference=' "'Stop';Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem;" cmd '"', A_Temp, "Hide") = 0
    return false
}
CareQ(path) => "'" StrReplace(path, "'", "''") "'"

CareZip(fromDir, zip) {
    try {
        if FileExist(zip)
            FileDelete zip
    } catch
        return false
    return CareRunPs("[IO.Compression.ZipFile]::CreateFromDirectory(" CareQ(fromDir) "," CareQ(zip) ")") && FileExist(zip) != ""
}

; The file may come from anywhere: only files FCO knows are taken out, by name, and nothing that could start a program.
CareUnzip(zip) {
    nm := FormatTime(, "yyyy-MM-dd HHmmss") " from file", tmp := CareRoot() "\unfinished", okList := ""
    try {
        if DirExist(tmp)
            DirDelete tmp, true
        DirCreate tmp "\profiles"
    } catch
        return 0
    for rel in CARE_FILES
        okList .= (A_Index = 1 ? "" : ",") CareQ(rel)
    done := CareRunPs("$z=[IO.Compression.ZipFile]::OpenRead(" CareQ(zip) ");$ok=@(" okList ");$n=0;"
        . "try{foreach($e in $z.Entries){$r=$e.FullName.Replace('/','\');if($n -lt 200 -and $e.Length -lt 20MB -and ($ok -contains $r -or $r -match '^profiles\\[^\\:]+\.txt$')){"
        . "[IO.Compression.ZipFileExtensions]::ExtractToFile($e,(Join-Path " CareQ(tmp) " $r),$true);$n++}}}finally{$z.Dispose()}")
    if (!done || !CareList(tmp).Length) {
        try DirDelete tmp, true
        return 0
    }
    if FileExist(tmp "\settings.ini")
        for k in ["DiscordPath", "RunAsAdmin", "CareNote"]           ; these belong to the other PC
            try IniDelete tmp "\settings.ini", "s", k
    try DirMove tmp, CareRoot() "\" nm, "R"
    catch
        return 0
    CarePrune("from file")
    for b in CareBackups()
        if (b.name = nm)
            return b
    return 0
}

CareSaveFile(*) {
    try st.settings.Opt("+OwnDialogs")
    zip := FileSelect("S16", A_Desktop "\FCO backup " FormatTime(, "yyyy-MM-dd") ".zip", "Save your FCO backup", "FCO backup (*.zip)")
    if (zip = "")
        return
    if !RegExMatch(zip, "i)\.zip$")
        zip .= ".zip"
    nm := CareBackup("manual")
    Tip(nm != "" && CareZip(CareRoot() "\" nm, zip) ? "Saved. It also holds your chat and Discord links, so keep it to yourself." : "That didn't work. Try another folder.")
    CareRedraw()
}

CareLoadFile(*) {
    try st.settings.Opt("+OwnDialogs")
    zip := FileSelect(1, A_Desktop, "Pick an FCO backup", "FCO backup (*.zip)")
    if (zip = "")
        return
    if !(b := CareUnzip(zip))
        return Tip("That isn't an FCO backup.")
    CareRedraw()
    CareRestore(b)
}

CareNow(*) {
    Tip(CareBackup("manual") != "" ? "Backed up." : "The backup didn't work. Settings > Check-up may show why.")
    CareRedraw()
}

CareRedraw() {                                     ; show the page again with what's true now
    if (st.settings && (st.curPage = "Backups" || st.curPage = "Check-up"))
        RebuildSettings()
}

CareWhen(at) {
    today := SubStr(A_Now, 1, 8), that := SubStr(at, 1, 8)
    return (that = today ? "today" : that = SubStr(DateAdd(A_Now, -1, "Days"), 1, 8) ? "yesterday" : FormatTime(at, "MMM d")) ", " FormatTime(at, "HH:mm")
}

CareWhat(b) {                                      ; "Automatic · 2 profiles, 5 macros"
    static nms := Map("auto", "Automatic", "manual", "Made by you", "from file", "Loaded from a file", "before restore", "Before you restored a backup"
        , "before reset", "Before you reset all settings", "before update", "Before an update")
    p := 0, m := 0
    loop files b.path "\profiles\*.txt"
        p++
    try StrReplace(FileRead(b.path "\saved-macros.txt", "UTF-8"), "`n", , , &m)
    return nms.Get(b.kind, b.kind) " · " p (p = 1 ? " profile, " : " profiles, ") m (m = 1 ? " macro" : " macros")
}

; ---------------- the pages in Settings ----------------
PageBackups(u) {
    UCard(u)
    UToggle(u, "AutoBackup", "Once a day, when something changed. The newest 14 are kept.")
    UEnd(u)
    UButtons(u, [["Back up now", CareNow, "main"], ["Save to a file…", CareSaveFile], ["Load from a file…", CareLoadFile], ["Open folder", (*) => (DirCreate(CareRoot()), Run('explorer.exe "' CareRoot() '"'))]], 14)
    UCaption(u, "Your backups"), UCard(u)
    all := CareBackups()
    if !all.Length
        URow(u, "None yet. FCO makes the first one by itself soon.")
    loop Min(all.Length, 6) {
        b := all[A_Index], w := CareWhen(b.at)
        UAction(u, StrUpper(SubStr(w, 1, 1)) SubStr(w, 2), CareWhat(b), "Restore…", ((x, *) => CareRestore(x)).Bind(b))
    }
    UEnd(u, 10)
    UNote(u, (all.Length > 6 ? all.Length - 6 " older in the folder. " : "") "A backup holds your settings, profiles, saved macros, quick questions, volume mixes, game notes and chat. It stays on this PC unless you save it to a file.")
}

PageCheckup(u) {
    list := CareChecks(), bad := 0
    for c in list
        bad += c.ok = 0
    UCaption(u, bad ? (bad = 1 ? "1 thing needs a look" : bad " things need a look") : "Everything works"), UCard(u)
    for c in list {
        ULine(u)
        bw := c.HasOwnProp("btn") ? TextWidth(c.btn, 9, "Segoe UI Semibold") + 30 : 0
        UText(u, Chr(c.ok = 1 ? 0xE73E : c.ok = 0 ? 0xE7BA : 0xE946), u.x + 14, u.y + 11, 22, "s11 c" (c.ok = 1 ? "6FCF7C" : c.ok = 0 ? "FFB74D" : UDim()), ICONF, "h22 0x200")
        UText(u, c.name, u.x + 46, u.y + 5, u.w - 74 - bw, "s9 c" UBright(), "Segoe UI Semibold")
        d := UText(u, c.text, u.x + 46, u.y + 21, u.w - 74 - bw, "s8 c" UDim())
        h := Max(42, 21 + UHeight(d) + 6)
        if bw
            UButton(u, c.btn, u.x + u.w - 14 - bw, u.y + h // 2 - 14, c.fn, c.ok = 0 ? "main" : "", bw)
        u.y += h
    }
    UEnd(u, 10)
    UButtons(u, [["Check again", (*) => CareRedraw()], ["Copy report", CareCopyReport]], 8)
    UNote(u, "The report is for asking for help with FCO. Your character, chat, links and Windows name aren't in it.")
}

; ---------------- the check-up ----------------
; ok: 1 = fine, 0 = needs a look, -1 = off or not used (your choice). rep = what the report says instead of text.
CareChecks() {
    out := []
    Put(ok, name, text, btn := "", fn := 0, rep := "") {
        c := {ok: ok, name: name, text: text, rep: rep != "" ? rep : text}
        if (btn != "")
            c.btn := btn, c.fn := fn
        out.Push(c)
    }
    for fnc in [CareChkProgram, CareChkFiles, CareChkClaude, CareChkData, CareChkAddon, CareChkChar, CareChkErrors, CareChkBackup] {
        try fnc(Put)
        catch as e
            LogError(e, 0), Put(0, "Check-up", "One check itself failed: " e.Message)
    }
    return out
}

CareChkProgram(Put) {
    gone := ""
    for nm in CARE_PROGRAM
        if (!FileExist(DIR "\" nm) || !FileGetSize(DIR "\" nm))
            gone .= (gone = "" ? "" : ", ") nm
    if (gone = "")
        Put(1, "FCO's program files", "All there (version " FCO_VERSION ")")
    else
        Put(0, "FCO's program files", "Missing: " gone, "Repair", CareRepair)
}

CareChkFiles(Put) {
    bad := ""
    for rel in CareList(DIR)
        if CareBroken(DIR "\" rel)
            bad .= (bad = "" ? "" : ", ") CareNice(rel)
    probe := DIR "\write-test.tmp", canWrite := false, free := 999999
    try {
        FileAppend "x", probe
        canWrite := FileExist(probe) != ""
        FileDelete probe
    }
    try free := DriveGetSpaceFree(DIR)
    if !canWrite
        Put(0, "Saving your things", "Windows doesn't let FCO write in its own folder, so nothing is saved.", "Open folder", (*) => Run('explorer.exe "' DIR '"'))
    else if (bad != "")
        Put(0, "Saving your things", "Damaged: " bad, "Bring back", CareBringBack, "damaged files")
    else if (free < 1024)
        Put(0, "Saving your things", "The drive is almost full: " free " MB left.")
    else
        Put(1, "Saving your things", "Settings, profiles and chat are fine")
}
CareBringBack(*) {
    n := CareHeal(), CARE_HEALED.Length := 0
    Tip(n ? "Brought back from your backups." : "No backup has a good copy.")
    CareRedraw()
}

CareChkClaude(Put) {
    setUp(*) => SetupClaude()
    if ClaudeAlive()
        Put(1, "Claude", "Connected")
    else if !ClaudeExe()
        Put(-1, "Claude", "Not set up. FCO's own answers, photos and tools work without it.", "Set up", setUp)
    else if !(FileExist(EnvGet("USERPROFILE") "\.claude\.credentials.json") || EnvGet("ANTHROPIC_API_KEY") != "")
        Put(0, "Claude", "Installed, but not logged in", "Log in", setUp)
    else if !S["AutoClaude"]
        Put(-1, "Claude", "Not connected. Turn on 'Keep Claude connected' to start it with FCO.", "Open", (*) => ShowPage("Claude"))
    else
        Put(0, "Claude", HelperPid() ? "Starting…" : "Should be connected, but isn't", "Start", (*) => (st.helperStop := false, StartHelper(), SetTimer(CareRedraw, -3000)))
}

CareChkData(Put) {
    upd(*) => (GdCall("GdUpdate", true), SetTimer(CareRedraw, -2000))
    if !S["GameData"]
        return Put(-1, "Game data", "Turned off", "Open", (*) => ShowPage("Game data"))
    now_ := GdCall("GdState"), have := GdCall("GdReady"), how := now_ is Array ? now_[1] : ""
    if (how = "busy")
        Put(-1, "Game data", "Downloading now…")
    else if (have = "")
        Put(0, "Game data", "Not downloaded yet, so FCO can't answer about items, quests and drops", "Download", upd)
    else if (how = "error")
        Put(0, "Game data", "Works, but the last update failed", "Try again", upd)
    else
        Put(1, "Game data", "Ready, from " have)
}

CareAddons() {                                     ; the addon folders the installer wrote down
    out := []
    try js := FileRead(DIR "\install.json", "UTF-8")
    catch
        return out
    pos := 1
    while RegExMatch(js, '"([^"]+?\\\\Interface\\\\AddOns\\\\FCO)"', &m, pos)
        pos := m.Pos + m.Len, out.Push(StrReplace(m[1], "\\", "\"))
    return out
}
CareChkAddon(Put) {
    all := CareAddons(), old := "", gone := 0
    if !all.Length
        return Put(-1, "WoW addon", "Not installed. Run Install.cmd again to add it: it gives FCO your gear and stats.")
    for p in all {
        try toc := FileRead(p "\FCO.toc", "UTF-8")
        catch {
            gone++
            continue
        }
        v := RegExMatch(toc, "m)^## Version:\s*(\S+)", &m) ? m[1] : "?"
        if (v != CARE_ADDON)
            old := v
    }
    if gone
        Put(0, "WoW addon", "It's gone from the game's AddOns folder", "Repair", CareRepair)
    else if (old != "")
        Put(0, "WoW addon", "Version " old " is installed, this FCO needs " CARE_ADDON, "Repair", CareRepair)
    else
        Put(1, "WoW addon", "Installed (version " CARE_ADDON ")")
}

CareChkChar(Put) {
    if (S["Profile"] = "")
        return Put(-1, "Your character", "No profile yet. In WoW, type /fco detect.")
    chr := ReadProfile(S["Profile"]).char
    if (Trim(chr) = "")
        return Put(-1, "Your character", S["Profile"] " has no game data yet. In WoW, type /fco detect.", , , "profile without game data")
    lvl := RegExMatch(chr, "m)^level=(\d+)", &m) ? ", level " m[1] : ""
    if !CharComplete(chr)
        return Put(0, "Your character", S["Profile"] lvl ": gear or stats are missing. In WoW, type /fco detect.", , , "gear or stats missing")
    Put(1, "Your character", S["Profile"] lvl ": gear and stats are known", , , "complete")
}

CareErrors() {                                     ; this version's errors of the last 7 days
    out := []
    try t := FileRead(DIR "\errors.log", "UTF-8")
    catch
        return out
    since := FormatTime(DateAdd(A_Now, -7, "Days"), "yyyy-MM-dd HH:mm:ss")
    for line in StrSplit(t, "`n", "`r")
        if (RegExMatch(line, "^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) \| v(\S+) \| ", &m) && m[2] = FCO_VERSION && StrCompare(m[1], since) >= 0)
            out.Push(line)
    return out
}
CareChkErrors(Put) {
    all := CareErrors()
    if !all.Length
        return Put(1, "Errors", "None this week")
    Put(0, "Errors", all.Length " this week. Copy the report and send it to whoever helps you with FCO.", "Copy report", CareCopyReport)
}

CareChkBackup(Put) {
    all := CareBackups()
    if !all.Length
        return Put(0, "Backups", "None yet", "Back up now", CareNow)
    Put(S["AutoBackup"] ? 1 : -1, "Backups", "Last one: " CareWhen(all[1].at) (S["AutoBackup"] ? "" : ". Automatic backups are off."), "Open", (*) => ShowPage("Backups"))
}

; Puts this version's program files and addon back, with the normal updater.
CareRepair(*) {
    if !AskYes("FCO downloads its own version " FCO_VERSION " again and puts every program file and the WoW addon back.`n`nYour settings, profiles and chat stay. FCO restarts.", "Repair", "Cancel", , "Repair FCO")
        return
    if !FileExist(DIR "\Update.ps1")
        return OpenUrl("https://github.com/" FCO_REPO "/releases/latest")
    UpdateGo(FCO_VERSION, "https://github.com/" FCO_REPO "/releases/download/v" FCO_VERSION "/FCO-" FCO_VERSION ".zip")
}

CareReport() {
    t := "FCO " FCO_VERSION " report, " FormatTime(, "yyyy-MM-dd HH:mm") "`n"
       . "Windows " A_OSVersion ", screen " A_ScreenWidth "x" A_ScreenHeight " at " Round(A_ScreenDPI / 96 * 100) "%, administrator: " (A_IsAdmin ? "yes" : "no") "`n`n"
    for c in CareChecks()
        t .= (c.ok = 1 ? "[ok]   " : c.ok = 0 ? "[LOOK] " : "[off]  ") c.name ": " c.rep "`n"
    own := ""
    for k, v in DEF
        if (S[k] != v && !RegExMatch(k, "^(Discord|Profile$|LastCharTime|LastVersion|FirstRunDone|BotIntro|SkipVersion)"))
            own .= (own = "" ? "" : ", ") k "=" S[k]
    t .= "`nChanged settings: " (own = "" ? "none" : own) "`n"
    errs := CareErrors()
    if errs.Length
        t .= "`nNewest errors (" errs.Length " this week):`n"
    loop Min(errs.Length, 8)
        t .= SubStr(errs[errs.Length - A_Index + 1], 1, 600) "`n"
    t := StrReplace(t, EnvGet("USERPROFILE"), "%USERPROFILE%")
    for nm in ListProfiles()
        t := StrReplace(t, nm, "(profile)")
    return StrLen(A_UserName) > 2 ? StrReplace(t, A_UserName, "(user)") : t
}
CareCopyReport(*) {
    A_Clipboard := CareReport()
    Tip("Report copied. Paste it with Ctrl+V.")
}

; What the message box understands: "back up", "check fco", "something is wrong with fco"
CareAnswer(t) {
    if RegExMatch(t, "^(make a |do a )?(back ?up)( now| fco| my (stuff|things|settings|profiles|macros))?$")
        return {act: () => CareNow()}
    if RegExMatch(t, "^(open |show )?(my |the )?backups$|^restore( a| my)? backup$")
        return {act: () => OpenSettings("Backups")}
    if RegExMatch(t, "^(fco )?(check-?up|self ?test|diagnostics?)$|^(check|repair|fix|diagnose) fco$|^(is )?(something|anything) (is )?(wrong|broken) with fco$|^fco (is )?(broken|not working|doesn'?t work)$")
        return {act: () => OpenSettings("Check-up")}
    return ""
}
