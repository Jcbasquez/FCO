#Requires AutoHotkey v2.0
#SingleInstance Off                                ; FCO handles it itself, below: only one FCO at a time
FCO_MUTEX := 0, KEEP_LIB := false
if !(A_Args.Length && A_Args[1] = "--selftest") {
    FCO_MUTEX := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "Local\ForeverClaudeOverlay", "Ptr")
    if (A_LastError = 183) {                       ; FCO is already running: bring that one up and quit
        DetectHiddenWindows true
        for h in WinGetList("ahk_class AutoHotkey ahk_exe " A_ScriptName = "FCO.ahk" ? "FCO.exe" : A_ScriptName)
            if (WinGetPID(h) != DllCall("GetCurrentProcessId"))
                PostMessage 0x8123, 0, 0, , h
        ExitApp
    }
    ; "Always start as administrator" is a Windows scheduled task ("FCO Admin", made by AdminSetup.ps1).
    ; Started the normal way? Hand over to the task (no Windows prompt) and quit. --fromtask = started
    ; by the task: never hand over again, so it can't loop.
    if (!A_IsAdmin && !(A_Args.Length && A_Args[1] = "--fromtask") && AdminTaskExists())
        RelaunchAdmin(false)
}
OnMessage(0x8123, (*) => (ShowPanel(), 0))         ; another start of FCO asks this one to show itself
if A_IsAdmin                                       ; let a normal (non-admin) start of FCO reach this one
    DllCall("ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", 0x8123, "UInt", 1, "Ptr", 0)
; VERSION: X.Y.Z, each a single digit, counted like an odometer: every release adds 1 to Z; 9 rolls over (1.9.9 -> 2.0.0).
; This line is the only place the version lives (the installer and updater read it from here).
FCO_VERSION := "2.0.3"
FCO_REPO := "jcbasquez/FCO"                     ; GitHub repo that hosts the releases
; ============================================================================================
;  Forever Claude Overlay (FCO)  -  a Blizzard-style chat panel for talking to Claude in WoW.
;
;  Scroll Lock light ON  = panel shows (the cursor jumps into the message box, if set).
;  Scroll Lock light OFF = panel hides.   Enter = send (keyboard goes back to the game), Esc = cancel.
;  Buttons: SEND, CAPTURE (adds a numbered photo to the library), LIBRARY (last 5 photos; click one
;  to add "[P#]" to your message), SNAP+ASK (photo + message in one go), WATCH (type a question,
;  draw a box: FCO watches it for 8 seconds and sends both to Claude), QUICK ACTIONS (questions, guide links, volume mixes).
;  Typed commands FCO runs itself (no Claude usage): [P2] = photo 2, [V1] or [Mix Name] = volume mix.
;  Title bar: person = profiles, gear = settings, - = fold, square = tall chat, x = hide.
;  In WoW (FCO addon): /fco detect = character data; /fco chat =
;  organize chat tabs. /fco detect reloads the UI once; FCO then reads the addon's saved data (WTF\...\SavedVariables\FCO.lua).
;
;  Claude side: see CLAUDE.md. Claude writes status.txt and reply.txt; messages go to inbox.txt.
; ============================================================================================

FileEncoding "UTF-8"
OnError LogError                                   ; errors go to errors.log, never a popup over the game
DIR := A_ScriptDir
F := {status: DIR "\status.txt", reply: DIR "\reply.txt", inbox: DIR "\inbox.txt", hist: DIR "\history.txt"
    , ini: DIR "\settings.ini", pos: DIR "\position.ini", quick: DIR "\quick-prompts.txt"
    , alive: DIR "\listening.flag", lib: A_Temp "\FCO-captures", profiles: DIR "\profiles", mixes: DIR "\mixes.ini"
    , live: DIR "\live.txt", botQA: DIR "\bot-answers.txt", botMac: DIR "\saved-macros.txt", botStats: DIR "\bot-stats.ini"}
if (A_Args.Length && A_Args[1] = "--selftest")       ; a test copy never touches the real photo library
    F.lib .= "-test"
DirCreate F.profiles
DirCreate F.lib                                    ; photos still here at start = FCO crashed: RecoverLibrary() brings them back
OnExit (*) => (KEEP_LIB ? 0 : CleanupLib(), 0)    ; photos are temporary: gone when FCO exits (kept when FCO restarts itself)
for fl in [F.inbox, F.status, F.reply]
    if !FileExist(fl)
        FileAppend "", fl

; Care.ahk (backups, check-up) is optional too. Damaged files are brought back before anything reads them.
#Include *i Care.ahk
CareCall(name, args*) {
    static have := FileExist(A_ScriptDir "\Care.ahk")
    if !have
        return ""
    try return %name%(args*)
    catch as e
        LogError(e, 0)
    return ""
}
CareCall("CareHeal")

; ---------------- settings ----------------
DEF := Map(
    "FollowScrollLock", 1, "OnlyOverWoW", 0, "TypeOnOpen", 1, "HideAfterSend", 0, "PopOnReply", 1, "FadeIdle", 1, "CheckUpdates", 1, "SkipVersion", "", "LastVersion", "", "LastCharTime", 0, "ProfileNames", "Full name",
    "MarkColor", "3CFF7A", "MarkOpacity", 90, "MarkGlow", 1, "MarkGlowSize", 3, "MarkFont", 10, "MarkTime", 60,
    "MarkEnd", "Fade out", "MarkThick", 3,
    "LockPos", 0, "CapsKeys", 0, "ShowKey", "Scroll Lock",
    "Theme", "Horde", "Opacity", 95, "Scale", "Normal", "Font", "Friz Quadrata TT", "FontSize", 10,
    "HistNormal", 250, "HistBig", 420, "PanelWidth", 440, "LibSize", "Medium",
    "Universal", 1, "UniFont", "Segoe UI", "UniSize", 11, "UniColor", "E8E8E8", "UniBg", "1C1C1C",
    "CAcc1", "8E1B12", "CAcc2", "3A0805", "CBg1", "1E1410", "CBg2", "0B0806", "CBtn1", "9A1A12", "CBtn2", "480A06",
    "CTrim", "E8C25A", "CGold", "FFD100", "CText", "EADFC4", "CInset", "0B0907", "CFont", "Friz Quadrata TT",
    "CaptureArea", "Full screen", "HideOnCapture", 1, "AutoAttach", 0,
    "Timestamps", 1, "KeepLines", 300, "Profile", "", "FirstRunDone", 0,
    "NoBrackets", 0, "SpotShots", 1, "RunAsAdmin", 0, "AutoCallSwitch", 0, "CallMix", "V2", "NoCallMix", "V1", "AutoClaude", 0, "LocalBot", 1, "SmartShots", 1, "CheapModel", 1, "BotIntro", 0, "LiveClaude", 1, "LiveModel", "Default", "LiveEffort", "Low", "GameData", 1, "AutoBackup", 1,
    "Discord1Name", "", "Discord1Link", "", "Discord2Name", "", "Discord2Link", "", "DiscordPath", "")
CHOICES := Map(
    "Theme", ["Horde", "Alliance", "Neutral", "Arcane", "Custom"],
    "Opacity", [60, 70, 80, 90, 95, 100],
    "Scale", ["Small", "Normal", "Large"],
    "PanelWidth", [380, 440, 500, 560, 640],
    "LiveModel", ["Default", "Opus", "Sonnet", "Haiku"], "LiveEffort", ["Low", "Medium", "High"],
    "LibSize", ["Small", "Medium", "Large", "Huge"],
    "ProfileNames", ["Full name", "First name"],
    "MarkOpacity", [100, 90, 80, 70, 60, 50, 40], "MarkGlowSize", [1, 2, 3, 4, 5], "MarkFont", [8, 9, 10, 11, 12, 14, 16, 18],
    "MarkTime", [10, 20, 30, 60, 120, 300], "MarkEnd", ["Fade out", "Wipe away", "Instant"], "MarkThick", [2, 3, 4, 5, 6],
    "ShowKey", ["Scroll Lock", "Ctrl + ``", "Ctrl + Space", "Alt + Z", "F12"],
    "UniSize", [9, 10, 11, 12, 13, 14, 16],
    "FontSize", [9, 10, 11, 12, 13],
    "HistNormal", [150, 200, 250, 320, 400],
    "HistBig", [300, 420, 520],
    "CaptureArea", ["Full screen", "WoW window"],
    "KeepLines", [100, 300, 1000],
    "CallMix", ["V1", "V2", "V3", "V4", "V5"], "NoCallMix", ["V1", "V2", "V3", "V4", "V5"])
S := Map()
for k, v in DEF {
    S[k] := IniRead(F.ini, "s", k, v)
    if !SettingOk(k, S[k])                         ; a damaged or hand-edited line must not break FCO: use how it came
        S[k] := v
}
SettingOk(k, v) {
    d := DEF[k]
    if RegExMatch(d, "i)^[0-9a-f]{6}$")            ; a color
        return RegExMatch(v, "i)^[0-9a-f]{6}$") > 0
    if IsInteger(d)
        return IsInteger(v) && (k != "Opacity" || (v >= 20 && v <= 100))
    if !CHOICES.Has(k)
        return true
    for c in CHOICES[k]
        if (c = v)
            return true
    return false
}
; Writes a file so it's either the old one or the new one, never half: a crash or power cut can't empty it.
SafeWrite(path, text) {
    fh := FileOpen(path ".new", "w", "UTF-8")
    fh.Write(text), DllCall("FlushFileBuffers", "Ptr", fh.Handle), fh.Close()
    if !DllCall("MoveFileEx", "Str", path ".new", "Str", path, "UInt", 9) {
        err := OSError()
        try FileDelete path ".new"
        throw err
    }
}

; GameData.ahk is optional: FCO still runs without it (older updaters don't know that file).
#Include *i GameData.ahk
GdCall(name, args*) {
    static have := FileExist(A_ScriptDir "\GameData.ahk")
    if (!have || !S["GameData"])
        return ""
    try return %name%(args*)
    catch as e
        LogError(e, 0)
    return ""
}

; ---------------- developer key ----------------
; FCO is restricted software: only its developer may change it. Changing FCO through FCO (the Ask Claude
; page, feature requests, Claude editing program files) needs the developer key, a file that exists only
; on the developer's PC. Only its SHA-256 fingerprint is here; the key itself can't be worked out from it.
DEV_KEY_FILE := EnvGet("APPDATA") "\FCO-Developer\dev.key"
DEV_KEY_HASH := "8b01cd0e681ca4d2bb45a1f304ab69cfe7feb8f5446519bb240a0649a8654086"
IsDev() {
    static ok := ""
    if (ok = "")
        try ok := FileExist(DEV_KEY_FILE) && Sha256(Trim(FileRead(DEV_KEY_FILE, "UTF-8"), " `t`r`n")) = DEV_KEY_HASH
        catch
            ok := false
    return ok
}
Sha256(text) {
    n := StrPut(text, "UTF-8") - 1, buf := Buffer(Max(n, 1)), StrPut(text, buf, "UTF-8")
    hash := Buffer(32, 0), alg := 0
    DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &alg, "WStr", "SHA256", "Ptr", 0, "UInt", 0)
    DllCall("bcrypt\BCryptHash", "Ptr", alg, "Ptr", 0, "UInt", 0, "Ptr", buf, "UInt", n, "Ptr", hash, "UInt", 32)
    DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", alg, "UInt", 0)
    hex := ""
    loop 32
        hex .= Format("{:02x}", NumGet(hash, A_Index - 1, "UChar"))
    return hex
}
; Claude Code's permissions for this folder. Without the key, Claude can't edit FCO's program files at all
; (deny rules can't be approved away); it may only write its answer and its game notes.
WriteClaudeSettings() {
    deny := ""
    if !IsDev()
        for p in ["./FCO.ahk", "./GameData.ahk", "./Care.ahk", "./backups/**", "./live-prompt.txt", "./data/**", "./FCO.exe", "./*.ps1", "./*.cmd", "./CLAUDE.md", "./README.txt", "./CHANGES.txt", "./LICENSE.txt"
            , "./install.json", "./settings.ini", "./.claude/**", "//**/Interface/AddOns/FCO/**"]
            for t in ["Edit", "Write"]
                deny .= (deny = "" ? "" : ",`n      ") '"' t "(" p ')"'
    js := '{`n  "permissions": {`n    "allow": [`n'
        . '      "Bash(powershell -NoProfile -ExecutionPolicy Bypass -File wait-next.ps1)",`n'
        . '      "PowerShell(powershell -NoProfile -ExecutionPolicy Bypass -File wait-next.ps1)",`n'
        . '      "Read(./**)",`n      "Edit(./reply.txt)",`n      "Edit(./status.txt)",`n      "Edit(./game-notes.md)",`n'
        . '      "Write(./reply.txt)",`n      "Write(./status.txt)",`n      "Write(./game-notes.md)",`n'
        . '      "WebSearch",`n      "WebFetch",`n'
        . '      "Read(~/AppData/Local/Temp/FCO-captures/**)"`n    ]'
        . (deny != "" ? ',`n    "deny": [`n      ' deny '`n    ]' : "") '`n  }`n}`n'
    try {
        DirCreate DIR "\.claude"
        f := DIR "\.claude\settings.json"
        if (!FileExist(f) || FileRead(f, "UTF-8") != js) {
            try FileDelete f
            FileAppend js, f, "UTF-8-RAW"
        }
    }
}
WriteClaudeSettings()

THEMES := Map(
    "Horde",    {acc1: 0xFF8E1B12, acc2: 0xFF3A0805, bg1: 0xFF1E1410, bg2: 0xFF0B0806, btn1: 0xFF9A1A12, btn2: 0xFF480A06, trim: 0xFFE8C25A, gold: "FFD100", text: "EADFC4", inset: "0B0907", font: "Friz Quadrata TT", watch: "6FE3FF"},
    "Alliance", {acc1: 0xFF1F3F86, acc2: 0xFF0A1536, bg1: 0xFF121826, bg2: 0xFF07090F, btn1: 0xFF23489A, btn2: 0xFF0D1C46, trim: 0xFFE8C25A, gold: "FFD100", text: "EADFC4", inset: "0B0907", font: "Friz Quadrata TT", watch: "FF9A3C"},
    "Neutral",  {acc1: 0xFF6B5428, acc2: 0xFF261D0C, bg1: 0xFF1A1712, bg2: 0xFF0A0907, btn1: 0xFF7A6030, btn2: 0xFF30250E, trim: 0xFFE8C25A, gold: "FFD100", text: "EADFC4", inset: "0B0907", font: "Friz Quadrata TT", watch: "8CF07A"},
    "Arcane",   {acc1: 0xFF5B2C8F, acc2: 0xFF200D38, bg1: 0xFF17121F, bg2: 0xFF09070E, btn1: 0xFF6A35A6, btn2: 0xFF281044, trim: 0xFFE8C25A, gold: "FFD100", text: "EADFC4", inset: "0B0907", font: "Friz Quadrata TT", watch: "5CF2C2"})
GOLD := "FFD100", PARCH := "EADFC4", INSET := "0B0907", TFONT := "Friz Quadrata TT"   ; set from the theme in ApplyLook

if !FileExist(F.quick)
    FileAppend "[shot] What should I do here?`n[shot] Is this item an upgrade for me?`n[shot] Read this quest and tell me what to do`nWhat should I spend my next talent point on?`nCheck my macros for problems", F.quick

st := {collapsed: false, big: IniRead(F.pos, "pos", "big", 0) + 0
    , sizeLock: IniRead(F.pos, "pos", "lock", 1) + 0, ratioFixed: IniRead(F.pos, "pos", "ratio", 1) + 0
    , cw: IniRead(F.pos, "pos", "w", 0) + 0, ch: IniRead(F.pos, "pos", "h", 0) + 0, shown: false, typing: false, waiting: false
    , capturing: false, menuOpen: false, popup: false, lastReply: "", unread: false, stamps: Map()
    , prevWin: 0, connT: "", histText: "", W: 410, H: 300, settings: 0, typeAt: 0, limitUntil: "", limitBack: false, limG: 0, marks: [], markStep: 0, focusNext: false, watchNext: false, frozen: false, upd: 0, dcWait: 0, tucked: []
    , photoNum: 0, photos: [], lib: 0, libBg: 0, detectMode: "", libIdx: 1, libW: 0, libH: 0, libPic: 0, libBadge: 0, libCount: 0
    , botForce: false, helperStop: false, livePos: 0, botPendingQ: "", botLastQ: ""
    , pal: 0, recall: 0, escText: "", tipAt: 0, tipOn: false}

; ---------------- the panel ----------------
g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +OwnDialogs", "Forever Claude Overlay")
; Icons come from the icon font built into Windows (Fluent on Windows 11, MDL2 on 10). Hover = what it does.
ICONF := FontExists("Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets"
TIPS := Map(), TIPCTL := Map()
FontExists(name) {
    for k in ["HKLM", "HKCU"]
        try {
            Loop Reg, k "\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
                if InStr(A_LoopRegName, name)
                    return true
        }
    return false
}
Hint(ctl, text) => (TIPS[ctl.Hwnd] := text, TIPCTL[ctl.Hwnd] := ctl)
OnMessage(0x200, HoverTip)                         ; WM_MOUSEMOVE: show the hint of the icon under the mouse
HoverTip(*) {
    static last := 0
    MouseGetPos ,,, &h, 2
    if st.pal
        PalHover(h)
    if (h = last)
        return
    if TIPCTL.Has(last)
        HoverStyle(last, false)
    last := h
    if (h && TIPS.Has(h)) {
        HoverStyle(h, true)
        if (A_TickCount - st.tipAt < 700)          ; already reading hints: the next one comes at once
            ShowHint()
        else
            HideHint(), SetTimer(ShowHint, -450)   ; just passing by shouldn't pop up text
        SetTimer HoverCheck, 150
    } else
        HideHint()
}
ShowHint() {
    MouseGetPos ,,, &h, 2
    if !(h && TIPS.Has(h) && TIPS[h] != "")
        return HideHint()
    tw := ToolTip(TIPS[h],,, 2), st.tipOn := true, st.tipAt := A_TickCount
    DllCall("uxtheme\SetWindowTheme", "Ptr", tw, "Str", "DarkMode_Explorer", "Ptr", 0)
}
HideHint() {
    SetTimer ShowHint, 0
    if st.tipOn
        ToolTip(,,, 2), st.tipOn := false
}
HoverCheck() {
    MouseGetPos ,,, &h, 2
    if st.tipOn
        st.tipAt := A_TickCount
    if !(h && TIPS.Has(h)) {
        HideHint()
        SetTimer HoverCheck, 0
        HoverTip()
    }
}
g.BackColor := "0B0806"
g.MarginX := 0, g.MarginY := 0
bg := g.AddPicture("x0 y0 w10 h10")                ; the frame art (drawn in code, see DrawFrame)
gem := g.AddText("BackgroundTrans Center 0x200", "•")
ttl := g.AddText("BackgroundTrans 0x200", "Forever Claude Overlay")
verTxt := g.AddText("BackgroundTrans 0x200", "v" FCO_VERSION)
bProf := g.AddText("BackgroundTrans Center 0x200", Chr(0xE77B))
bSet := g.AddText("BackgroundTrans Center 0x200", Chr(0xE713))
bHelp := g.AddText("BackgroundTrans Center 0x200", Chr(0xE897))
bLock := g.AddText("BackgroundTrans Center 0x200", "")
bHide := g.AddText("BackgroundTrans Center 0x200", Chr(0xE8BB))
bPower := g.AddText("BackgroundTrans Center 0x200", Chr(0xE7E8))
bAdmin := g.AddText("BackgroundTrans Center 0x200", Chr(0xE7BA))
DISCORD_ICO := DiscordIcon()                       ; Discord's own logo when Discord is installed, else a chat icon
bDiscord := DISCORD_ICO != "" ? g.AddPicture("BackgroundTrans w16 h16", DISCORD_ICO) : g.AddText("BackgroundTrans Center 0x200", Chr(0xE8F2))
bMore := g.AddText("BackgroundTrans Center 0x200", Chr(0xE712))    ; everything that isn't needed every minute
statusTxt := g.AddText("BackgroundTrans 0x4200", "")     ; one line, cut with … when too long
connTxt := g.AddText("BackgroundTrans 0x200", "")
profTxt := g.AddText("BackgroundTrans Right 0x4200", "")
DllCall("LoadLibrary", "Str", "msftedit.dll")
hist := g.Add("Custom", "ClassRICHEDIT50W 0x200844")    ; rich text chat: colored names, spacing, code blocks, links
SendMessage 0x445, 0, 0x04000000, hist                  ; EM_SETEVENTMASK: tell us about link clicks
SendMessage 0x45B, 1, 0, hist                           ; EM_AUTOURLDETECT
SendMessage 0x4CC, 0x20000, 0x20000, hist               ; EM_SETEDITSTYLE: hide table gridlines (code cards)
OnMessage(0x4E, ChatLink)
inp := g.AddEdit("-E0x200 -Multi Background" INSET, "")
bSend := g.AddText("BackgroundTrans Center 0x200", Chr(0xE724))
bCap := g.AddText("BackgroundTrans Center 0x200", Chr(0xE722))
bFocus := g.AddText("BackgroundTrans Center 0x200", Chr(0xE7E6))
bLib := g.AddText("BackgroundTrans Center 0x200", Chr(0xE8B9))
bSnap := g.AddText("BackgroundTrans Center 0x200", Chr(0xE8BD))
bWatch := g.AddText("BackgroundTrans Center 0x200", Chr(0xE714))   ; video highlighter
bQuick := g.AddText("BackgroundTrans Center 0x200", Chr(0xE945))
bShow := g.AddText("BackgroundTrans Center 0x200", Chr(0xE707))
bClearI := g.AddText("BackgroundTrans Right 0x200", Chr(0xE74D))   ; Clear chat: under the chat box, right side
bClear := g.AddText("BackgroundTrans 0x200", "Clear chat")
ROW := [bCap, bFocus, bWatch, bShow, bLib, bSnap, bQuick]
ROWLBL := []                                       ; a short name under every tool: no guessing what an icon does
for i, t in ["Photo", "Highlight", "Watch", "Show me", "Library", "Snap + ask", "Quick"] {
    lbl := g.AddText("BackgroundTrans Center 0x200", t), ROWLBL.Push(lbl)
    lbl.OnEvent("Click", ((k, *) => RowClick(k)).Bind(i))
}
RowClick(i) => [Capture, Highlighter, WatchClick, ShowMe, ToggleLibrary, SendChat.Bind(true), QuickMenu][i]()
BODY := [statusTxt, connTxt, profTxt, hist, inp, bSend, bCap, bFocus, bWatch, bShow, bLib, bSnap, bQuick]
for c in ROWLBL
    BODY.Push(c)
Hint(bMore, "More: guide, size, clear chat, Discord, power")
bMore.OnEvent("Click", (*) => MoreMenu())

Hint(bProf, "Profiles: switch character, auto-detect, links & notes"), Hint(bSet, "Settings"), Hint(bHelp, "How FCO works")
bHelp.OnEvent("Click", (*) => ShowGuide()), connTxt.OnEvent("Click", (*) => st.waiting ? CancelWait() : StartClaude())
Hint(bHide, "Hide (Scroll Lock off)"), Hint(bPower, "Power: exit FCO, exit WoW, restart or shut down your PC")
Hint(bAdmin, "FCO is not running as administrator. Click to fix (needed for Restart / Shut down)")
Hint(bDiscord, "Discord quick join: your 2 saved channels (set them in Settings > Discord)")
bDiscord.OnEvent("Click", (*) => DiscordMenu())
Hint(bSend, "Send (Enter)"), Hint(bCap, "Capture: take a photo for the library")
Hint(bFocus, "Highlighter: drag a box on your screen, Claude focuses there in your next message")
Hint(bLib, "Photo library: your last 5 photos"), Hint(bSnap, "Snap + ask: take a photo and send it with your message")
Hint(bShow, "Show me: instantly marks on your screen what Claude just talked about (click again to hide)")
Hint(bWatch, "Watch: type your question first, then click here and drag a box. FCO watches it for 8 seconds and sends both to Claude"), Hint(bQuick, "Quick actions: questions, guide links, volume mixes")
HOVGRP := Map(), TILES := Map()                    ; a tool's icon and its name light up as one button
for i, c in ROW {
    Hint(ROWLBL[i], TIPS[c.Hwnd])
    HOVGRP[c.Hwnd] := HOVGRP[ROWLBL[i].Hwnd] := [c, ROWLBL[i]]
    TILES[c.Hwnd] := TILES[ROWLBL[i].Hwnd] := "row"
}
for c in [bAdmin, bDiscord, bProf, bSet, bMore, bHide]
    if (c.Type = "Text")
        TILES[c.Hwnd] := "bar"
for c in [bClearI, bClear]
    Hint(c, "Clear the chat instantly (no Claude needed). Click Undo right after to bring it back."), c.OnEvent("Click", (*) => ClearChatBtn())
bProf.OnEvent("Click", (*) => ProfileMenu())
bSet.OnEvent("Click", (*) => OpenSettings())
bLock.OnEvent("Click", (*) => CycleSizeMode())
bHide.OnEvent("Click", (*) => HidePanel())
bPower.OnEvent("Click", (*) => PowerMenu())
bAdmin.OnEvent("Click", (*) => AdminFix())
gem.OnEvent("Click", (*) => st.collapsed ? ToggleFold() : 0)
bSend.OnEvent("Click", (*) => st.waiting && Trim(inp.Value) = "" ? CancelWait() : SendChat())
inp.OnEvent("Change", (*) => SendLook())
bCap.OnEvent("Click", (*) => Capture())
bFocus.OnEvent("Click", (*) => Highlighter())
bLib.OnEvent("Click", (*) => ToggleLibrary())
bSnap.OnEvent("Click", (*) => SendChat(true))
bWatch.OnEvent("Click", (*) => WatchClick())
bQuick.OnEvent("Click", (*) => QuickMenu())
bShow.OnEvent("Click", (*) => ShowMe())
for c in [bHelp, bProf, bSet, bLock, bPower, bHide, bAdmin, bDiscord, bSend, bCap, bFocus, bWatch, bShow, bLib, bSnap, bQuick, ROWLBL*]
    c.OnEvent("DoubleClick", (*) => 0)             ; a fast second click isn't lost as a double-click
DllCall("uxtheme\SetWindowTheme", "Ptr", hist.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)   ; dark scrollbar
SetCue(inp, "Ask anything, or press Ctrl+K")

ApplyLook()
x := IniRead(F.pos, "pos", "x", A_ScreenWidth - st.W - 20)
y := IniRead(F.pos, "pos", "y", 120)
if (x < 0 || y < 0 || x > A_ScreenWidth - 80 || y > A_ScreenHeight - 60)       ; off-screen = bring it back
    x := A_ScreenWidth - st.W - 20, y := 120
g.Show("x" x " y" y " w" st.W " h" st.H " NoActivate Hide")

LoadHistory()
Changed(F.reply), Changed(F.status)                ; don't replay old files as new
try st.lastReply := FileRead(F.reply)
ReadStatus()
ShowProfileName()

TraySetIcon "shell32.dll", 222
A_IconTip := "Forever Claude Overlay (Scroll Lock light = show / hide)"
A_TrayMenu.Delete()
A_TrayMenu.Add("Show panel", (*) => ShowPanel())
A_TrayMenu.Add("Settings…", (*) => OpenSettings())
A_TrayMenu.Add("Reset position", (*) => ResetPos())
A_TrayMenu.Add("Volume mixes…", (*) => OpenSettings("Volume"))
A_TrayMenu.Add()
A_TrayMenu.Add("Uninstall FCO…", (*) => UninstallFCO())
A_TrayMenu.Add("Exit FCO (deletes the photo library)", (*) => ClosePanel())
A_TrayMenu.Default := "Show panel"
FixUninstallEntry()

; Opens the uninstaller window (it asks first; Cancel changes nothing). It closes FCO itself.
UninstallFCO() {
    if !FileExist(DIR "\Uninstall.ps1")
        return AddHist("Note", "The uninstaller is missing. Use Windows Settings > Apps > Forever Claude Overlay.")
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\Uninstall.ps1"', DIR
}

; Installs from before 1.5.0 opened the uninstaller as a text window from Settings > Apps: point it at the window version.
FixUninstallEntry() {
    ukey := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\FCO"
    try cur := RegRead(ukey, "UninstallString")
    catch
        return
    if InStr(cur, "Hidden")
        return
    ucmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\Uninstall.ps1"'
    try RegWrite ucmd, "REG_SZ", ukey, "UninstallString"
    try RegWrite ucmd " -Quiet", "REG_SZ", ukey, "QuietUninstallString"
    lnk := A_Programs "\Forever Claude Overlay\Uninstall FCO.lnk"
    if FileExist(lnk)
        try FileCreateShortcut "powershell.exe", lnk, DIR, '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\Uninstall.ps1"', "Uninstall Forever Claude Overlay", A_WinDir "\System32\shell32.dll", , 32
}
A_TrayMenu.ClickCount := 1

try DllCall(DllCall("GetProcAddress", "Ptr", DllCall("LoadLibrary", "Str", "uxtheme", "Ptr"), "Ptr", 135, "Ptr"), "Int", 2)   ; dark menus
try DllCall(DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "uxtheme", "Ptr"), "Ptr", 136, "Ptr"))
OnMessage(0x202, ChatWordClick)                    ; click on "highlighter" in Claude's answer
OnMessage(0x20, EdgeCursor)                        ; WM_SETCURSOR: resize arrows when unlocked
OnMessage(0x201, LeftDown)                         ; left mouse down = drag a frame / start typing
OnMessage(0x204, RightMenu)                        ; right mouse down = menu
SetTimer CheckFiles, 150
SetTimer CheckLive, 60                             ; Claude's words while it writes them
if S["GameData"]
    SetTimer () => GdCall("GdUpdate"), -6000      ; game data: checked at most once a week
SetTimer Follow, 120
SetTimer UpdateConn, 600
SetTimer FadeTick, 50
RecoverLibrary()
SetTimer RenameForNaming, -800                    ; profile names follow Settings > Profile > Profile names
SetTimer CharWatch, 3000                          ; character data saved by the WoW addon (one timer only:
                                                  ; a 2nd SetTimer on the same function would replace this one)
SetTimer LimitCheck, 10000                         ; out of Claude usage: grey-out + countdown to the reset
SetTimer LimitShow, 1000
Rounded(g)
SetCapsKeys(S["CapsKeys"])
ApplyShowKey()
SetTimer CallWatch, 2000                          ; voice-call volume switching (does nothing while it's off)
if FileExist(DIR "\autoclaude.setup") {            ; the installer asked for auto-Claude
    SetS("AutoClaude", 1)
    try FileDelete DIR "\autoclaude.setup"
}
if (S["AutoClaude"] && !(A_Args.Length && A_Args[1] = "--selftest"))
    SetTimer () => (ClaudeAlive() ? 0 : StartHelper(true)), -1500
if !(A_Args.Length && A_Args[1] = "--selftest")
    SetTimer KeepConnected, 10000
KeepConnected() {
    static tries := 0, upSince := 0
    if HelperPid() {
        upSince := upSince ? upSince : A_TickCount
        if (A_TickCount - upSince > 120000)
            tries := 0
        return
    }
    upSince := 0
    if (S["AutoClaude"] && !st.helperStop && !ClaudeAlive() && tries < 4)       ; keeps failing (not logged in?) = stop trying
        tries += 1, StartHelper(true)
}
; Updaters before 1.9.7 only copy the files they know, so the first start after such an update gets the new ones
; from the same GitHub release, then restarts FCO once.
FCO_PARTS := ["GameData.ahk", "Care.ahk", "ClaudeLive.ps1", "live-prompt.txt", "DataPack.ps1"]
if !(A_Args.Length && A_Args[1] = "--selftest") {
    SetTimer GetParts, -2500
    SetTimer () => CareCall("CareStart"), -6000
}
MissingParts() {
    for p in FCO_PARTS
        if !FileExist(DIR "\" p)
            return true
    return false
}
GetParts() {
    static t0 := 0
    if !t0 {
        if !MissingParts()
            return
        t0 := A_TickCount, list := ""
        for p in FCO_PARTS
            list .= (list = "" ? "" : ",") "'" p "'"
        AddHist("Note", "Finishing the update: getting " FCO_PARTS.Length " new files…")
        cmd := "$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';[Net.ServicePointManager]::SecurityProtocol=3072;"
             . "$d='" StrReplace(DIR, "'", "''") "';$t=Join-Path $env:TEMP 'FCO-parts';New-Item -ItemType Directory -Force $t|Out-Null;"
             . "foreach($f in " list "){Invoke-WebRequest -UseBasicParsing ('https://raw.githubusercontent.com/" FCO_REPO "/v" FCO_VERSION "/'+$f) -OutFile (Join-Path $t $f)};"
             . "foreach($f in " list "){Move-Item -Force (Join-Path $t $f) (Join-Path $d $f)}"
        Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "' cmd '"', DIR, "Hide"
    } else if !MissingParts() {
        StopHelper()
        Reload
        return
    } else if (A_TickCount - t0 > 90000) {
        AddHist("Note", "Some new files couldn't be downloaded, so the live connection and game data are off for now. FCO tries again at the next start.")
        return
    }
    SetTimer GetParts, -1500
}
if (A_Args.Length && A_Args[1] = "--selftest")       ; takes 2 photos and opens the library
    SetTimer () => (ShowPanel(), Capture(), Capture(), OpenLibrary(), TestMark()), -1500
else if !S["FirstRunDone"]
    SetTimer FirstRun, -1200
if (S["FirstRunDone"] && !S["BotIntro"] && !(A_Args.Length && A_Args[1] = "--selftest"))
    SetTimer () => (AddHist("Guide", "New: FCO's own helper now answers simple things instantly, without using Claude: controls, your character, saved macros, repeat questions, lookups and math. Type ``what can you do`` to see everything. Start a message with ! to always ask Claude."), SetS("BotIntro", 1)), -3000
else if S["CheckUpdates"]
    SetTimer CheckUpdate, -4000
if (S["LastVersion"] != FCO_VERSION) {             ; just installed or updated
    StopHelper()                                   ; a background Claude from the old version makes room for the new one
    if (S["LastVersion"] != "")
        SetTimer () => AddHist("Note", "FCO updated to " FCO_VERSION ". See CHANGES.txt in the FCO folder for what's new."), -1500
    SetS("LastVersion", FCO_VERSION)
}

~*ScrollLock Up::Follow()                         ; react the instant the light changes
#HotIf st.typing && WinActive("ahk_id " g.Hwnd)
Enter::SendChat()
NumpadEnter::SendChat()
Esc::(KeepDraft(), StopTyping())
Up::RecallMsg(-1)
Down::RecallMsg(1)
^k::OpenPalette()
#HotIf st.pal && WinActive("ahk_id " st.pal.gui.Hwnd)
Up::PalMove(-1)
Down::PalMove(1)
Tab::PalMove(1)
+Tab::PalMove(-1)
PgUp::PalMove(-PAL_ROWS)
PgDn::PalMove(PAL_ROWS)
Enter::PalRun()
NumpadEnter::PalRun()
Esc::PalClose()
^k::PalClose()
#HotIf st.settings && WinActive("ahk_id " st.settings.Hwnd) && !SettingsTyping()
Esc::CloseSettings()
#HotIf st.upd && WinActive("ahk_id " st.upd.Hwnd)
Esc::UpdateClose()
#HotIf

; Windows 11: rounded corners and shadow from Windows itself, with a thin border in the theme's trim color.
Rounded(w) {
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", w.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", w.Hwnd, "UInt", 34, "Int*", Swap(Hex6(Dk(Th().trim, 0.62))), "UInt", 4)
}

MoreMenu() {
    m := Menu()
    m.Add("Search everything…`tCtrl+K", (*) => SetTimer(OpenPalette, -50))
    m.Add("How FCO works", (*) => ShowGuide())
    m.Add(st.HasOwnProp("undoHist") && st.undoHist != "" ? "Undo clear chat" : "Clear chat", (*) => ClearChatBtn())
    m.Add("Copy Claude's last answer", (*) => CopyReply())
    m.Add()
    m.Add("Size: " (st.sizeLock ? "locked" : st.ratioFixed ? "drag an edge (fixed shape)" : "drag an edge (free)") "   (click to change)", (*) => CycleSizeMode())
    m.Add("Fold to the title bar", (*) => ToggleFold())
    m.Add("Discord quick join…", (*) => DiscordMenu())
    m.Add()
    m.Add("Check for updates  (version " FCO_VERSION ")", (*) => CheckUpdate(true))
    m.Add("Exit or power…", (*) => PowerMenu())
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
}

; ============================================================================================
;  Show / hide
; ============================================================================================
Follow() {
    if st.capturing
        return
    want := S["FollowScrollLock"] ? GetKeyState("ScrollLock", "T") : true
    if st.menuOpen {                               ; a menu is open: only Scroll Lock off matters (it closes the menu too)
        if want
            return
    } else if want && S["OnlyOverWoW"] && !(WinActive("ahk_exe Wow.exe") || WinActive("ahk_id " g.Hwnd))
        want := false
    if want && !st.shown {
        if st.HasOwnProp("opFull")                 ; come back at full strength (no faded flash)
            st.alpha := st.opFull, WinSetTransparent(st.alpha, g)
        g.Show("NoActivate")
        st.shown := true
        KeepOnScreen()
        for w in st.tucked                         ; windows hidden along with the panel come back with it
            try w.Show("NoActivate")
        st.tucked := []
        if S["TypeOnOpen"] && !st.popup && !st.collapsed
            StartTyping()
        st.popup := false
    } else if !want && st.shown {
        if st.menuOpen                             ; an open FCO menu closes with the panel
            DllCall("EndMenu"), st.menuOpen := false
        g.Hide()                                   ; hide first, then hand the keyboard back: no flash
        st.shown := false
        for w in [st.settings, st.upd]             ; settings / update window hide too (typed text is kept)
            if (w && DllCall("IsWindowVisible", "Ptr", w.Hwnd))
                w.Hide(), st.tucked.Push(w)
        if st.lib
            CloseLibrary()
        if st.pal
            PalClose(false)
        if st.typing
            StopTyping()
    }
    if (st.pal && A_TickCount - st.pal.at > 600 && !WinActive("ahk_id " st.pal.gui.Hwnd))    ; clicked somewhere else
        PalClose(false)
    if st.typing && A_TickCount - st.typeAt > 1000 && !WinActive("ahk_id " g.Hwnd) {   ; clicked away: stop typing, keep the text
        st.typing := false
        g.Opt("+E0x08000000")
    }
}

HidePanel() {
    if S["FollowScrollLock"]
        SetScrollLockState "Off"
    else
        ToggleFold()
}

ShowPanel() {
    if st.collapsed
        ToggleFold()
    if S["FollowScrollLock"]
        SetScrollLockState "On"
}

; ============================================================================================
;  Typing and sending
; ============================================================================================
StartTyping() {
    if st.collapsed
        ToggleFold()
    if !st.shown {
        st.popup := true                           ; Follow mustn't start a second typing session
        ShowPanel()
        g.Show("NoActivate")
        st.shown := true
    }
    a := WinExist("A")
    if (a && a != g.Hwnd && !(st.lib && a = st.lib.Hwnd))
        st.prevWin := a
    st.typeAt := A_TickCount
    st.typing := true
    g.Opt("-E0x08000000")                          ; allow keyboard focus while typing
    WinActivate g
    inp.Focus()
}

; Up / Down in the message box: your earlier messages, newest first. Esc drops a half-typed message, Up brings it back.
RecallMsg(dir) {
    if !st.recall {
        list := [], pos := 1
        while (pos := RegExMatch(st.histText, "m)^» (?:\[\d\d:\d\d\] )?You: (.+)$", &m, pos)) {
            pos += m.Len, q := Trim(m[1], " `r")
            if (!list.Length || list[list.Length] != q)
                list.Push(q)
        }
        if (st.escText != "" && st.escText != inp.Value)
            list.Push(st.escText)
        st.recall := {list: list, at: list.Length + 1, draft: inp.Value}
    }
    rc := st.recall, to := Max(1, Min(rc.list.Length + 1, rc.at + dir))
    if (to = rc.at)
        return
    if (rc.at > rc.list.Length)
        rc.draft := inp.Value
    rc.at := to
    inp.Value := to > rc.list.Length ? rc.draft : rc.list[to]
    CaretEnd()
}
KeepDraft() {
    if (Trim(inp.Value) != "")
        st.escText := inp.Value
    st.recall := 0
}
CaretEnd() => SendMessage(0xB1, StrLen(inp.Value), StrLen(inp.Value), inp)

; ============================================================================================
;  Command search (Ctrl+K): everything FCO can do in one box. Type a few letters, Enter.
; ============================================================================================
PAL_ROWS := 8
; Single settings the search finds, by the page they're on.
SETTING_AT := Map("General", "ShowKey FollowScrollLock OnlyOverWoW TypeOnOpen HideAfterSend PopOnReply LockPos FadeIdle CheckUpdates CapsKeys RunAsAdmin"
    , "Look", "Scale PanelWidth HistNormal LibSize Opacity", "Text", "Universal UniSize"
    , "Marks", "MarkOpacity MarkGlow MarkGlowSize MarkFont MarkThick MarkTime MarkEnd"
    , "Capture", "CaptureArea HideOnCapture AutoAttach SpotShots SmartShots", "Chat", "Timestamps NoBrackets KeepLines"
    , "Profile", "ProfileNames", "Claude", "AutoClaude LiveClaude LocalBot LiveModel LiveEffort"
    , "Game data", "GameData", "Backups", "AutoBackup", "Volume", "AutoCallSwitch CallMix NoCallMix")
PalItems() {
    out := []
    Put(icon, name, tag, fn, more := "") => out.Push({icon: icon, name: name, tag: tag, fn: fn, key: " " StrLower(RegExReplace(name " " more, "[^\w]+", " "))})
    hk := S["CapsKeys"]
    if st.waiting
        Put(0xE71A, "Stop Claude's answer", "", (*) => CancelWait(), "cancel")
    if !ClaudeAlive()
        Put(0xE768, "Start Claude", "", (*) => StartClaude(), "connect live")
    Put(0xE722, "Take a photo", hk ? "Home+C" : "", (*) => Capture(), "capture screenshot picture")
    Put(0xE7E6, "Highlight something on screen", "", (*) => Highlighter(), "box area focus")
    Put(0xE707, "Show me what Claude means", "", (*) => ShowMe(), "mark point spot")
    Put(0xE8B9, "Photo library", "", (*) => ToggleLibrary(), "pictures screenshots")
    Put(0xE8C8, "Copy Claude's last answer", "", (*) => CopyReply(), "macro clipboard")
    Put(0xE74D, st.HasOwnProp("undoHist") && st.undoHist != "" ? "Undo clear chat" : "Clear chat", "", (*) => ClearChatBtn(), "delete empty history")
    Put(0xE77B, "Update my character from WoW", "", (*) => StartDetect("update"), "detect profile gear addon")
    Put(0xE7C4, "Change how the panel resizes", hk ? "Home+M" : "", (*) => CycleSizeMode(), "size lock unlock bigger smaller")
    Put(0xE70E, "Fold to the title bar", hk ? "Home+H" : "", (*) => ToggleFold(), "minimize collapse")
    Put(0xE711, "Hide FCO", S["ShowKey"], (*) => HidePanel(), "close")
    Put(0xE81D, "Reset the panel's position", "", (*) => ResetPos(), "move lost corner")
    Put(0xE75C, "Clear screen marks", "", (*) => ClearMarks(), "remove box")
    Put(0xE895, "Check for updates", "v" FCO_VERSION, (*) => CheckUpdate(true), "version new")
    Put(0xE7E8, "Exit or power…", "", (*) => PowerMenu(), "quit restart shut down wow")
    if FileExist(DIR "\Care.ahk")
        Put(0xE81C, "Back up now", "", (*) => CareCall("CareNow"), "save copy settings profiles macros"), Put(0xE95E, "Copy a report for help", "", (*) => CareCall("CareCopyReport"), "problem error bug support")
    for q in LoadQuick()
        Put(0xE8BD, RegExReplace(q, "i)^\[shot\]\s*"), InStr(q, "[shot]") = 1 ? "Ask with photo" : "Ask", QuickPick.Bind(q), "question")
    macs := BotMacList(), seen := Map()
    loop macs.Length {                             ; newest first; the same question twice = only its newest macro
        q := macs[macs.Length + 1 - A_Index]
        if seen.Has(q.q)
            continue
        seen[q.q] := 1
        Put(0xE943, q.q, "Copy macro", ((m, *) => (A_Clipboard := m, Tip("Macro copied. Paste with Ctrl+V."))).Bind(q.m), "macro")
    }
    for q in ListProfiles()
        if (q != S["Profile"])
            Put(0xE77B, "Switch to " q, "Profile", SwitchProfile.Bind(q), "character profile")
    for q in GuideLinks()
        Put(0xE71B, q.label, "Guide", ((x, *) => OpenGuide(x)).Bind(q.url), "guide link web")
    loop 5
        if (q := LoadMix(A_Index))
            Put(0xE767, "Volume: " q.name, "V" A_Index, ((x, *) => ApplyMix(x)).Bind(A_Index), "mix sound")
    loop 2
        if (S["Discord" A_Index "Link"] != "")
            Put(0xE902, "Join " DiscordName(A_Index), "Discord", ((x, *) => DiscordJoin(x)).Bind(A_Index), "voice channel")
    for q in CHOICES["Theme"]
        if (q != S["Theme"])
            Put(0xE790, "Theme: " q, "Theme", PickTheme.Bind(q), "color look")
    for q in SETTING_PAGES
        Put(q[3], q[2], "Settings", OpenSettings.Bind(q[1]), "settings options " q[5])
    for pg, keys in SETTING_AT
        for k in StrSplit(keys, " ")
            Put(0xE713, (pg = "Marks" ? "Marks: " : "") LABELS[k], pg = "Look" ? "Appearance" : pg, OpenSettings.Bind(pg), "settings " k)
    for q in GUIDE_PAGES
        Put(q[3], q[2], "Guide", OpenSettings.Bind(q[1]), "help how " q[5])
    return out
}
; Every typed word must be in the item. Best: the name starts with it, then a word starts with it, then anywhere.
; What you use often comes first.
PalFilter(all, q) {
    q := StrLower(Trim(RegExReplace(q, "[^\w]+", " "))), words := StrSplit(q, " "), hits := []
    for it in all {
        sc := 0, nm := " " StrLower(RegExReplace(it.name, "[^\w]+", " "))
        if (q != "")
            for w in words {
                if !(at := InStr(it.key, w)) {
                    sc := -1
                    break
                }
                sc += InStr(nm, " " w) = 1 ? 40 : InStr(nm, " " w) ? 25 : InStr(it.key, " " w) ? 14 : InStr(nm, w) ? 8 : 2
            }
        if (sc >= 0)
            hits.Push({it: it, sc: sc * 1000 + Min(PalUses(it.name), 30) * 200 - A_Index})
    }
    loop hits.Length - 1 {                         ; small list: a simple insertion sort, best first
        x := hits[j := A_Index + 1]
        while (j > 1 && hits[j - 1].sc < x.sc)
            hits[j] := hits[j - 1], j--
        hits[j] := x
    }
    out := []
    for x in hits
        out.Push(x.it)
    return out
}
PalUses(name, add := 0) {
    static uses := 0
    if !uses {
        uses := Map(), uses.CaseSense := false
        try loop parse IniRead(F.pos, "used"), "`n", "`r"
            if RegExMatch(A_LoopField, "^(.+)=(\d+)$", &m)
                uses[m[1]] := m[2] + 0
    }
    k := Trim(RegExReplace(name, "[^\w ]+", " "))
    if add
        uses[k] := uses.Get(k, 0) + add, IniWrite(uses[k], F.pos, "used", k)
    return uses.Get(k, 0)
}
OpenPalette(*) {
    if st.pal
        return
    HideHint()
    a := WinExist("A")
    if (a && a != g.Hwnd && !(st.lib && a = st.lib.Hwnd) && !(st.settings && a = st.settings.Hwnd))
        st.prevWin := a
    sc := ScaleF(), Z(n) => Round(n * sc)
    W := Max(Z(420), Min(st.W, Z(520))), top := Z(46), rh := Z(32), H := top + Z(6) + PAL_ROWS * rh + Z(32)
    pg := Gui("+AlwaysOnTop -Caption +ToolWindow +Owner" g.Hwnd, "FCO command search")
    pg.BackColor := Hex6(Th().bg2), pg.MarginX := 0, pg.MarginY := 0
    p := {gui: pg, at: A_TickCount, all: PalItems(), hits: [], sel: 1, off: 0, rows: [], W: W, H: H, top: top, rh: rh, of: Map()}
    p.bg := pg.AddPicture("x0 y0 w" W " h" H)
    pg.SetFont("s" Round(11 * sc) " norm q4 c" GOLD, ICONF)
    pg.AddText("x" Z(16) " y" Z(9) " w" Z(22) " h" Z(30) " BackgroundTrans 0x200", Chr(0xE721))
    pg.SetFont("s" Round(11 * sc) " norm q2 c" UBright(), "Segoe UI")
    fh := Round(11 * sc * A_ScreenDPI / 72 * 1.36)
    p.inp := pg.AddEdit("x" Z(46) " y" Z(9) + (Z(30) - fh) // 2 " w" W - Z(62) " h" fh " -E0x200 -Multi Background" UFieldCol())
    SendMessage 0x1501, true, StrPtr("Type a command, a setting or a question"), p.inp
    p.inp.OnEvent("Change", (*) => PalFill())
    loop PAL_ROWS {
        y := top + Z(6) + (A_Index - 1) * rh
        pg.SetFont("s" Round(10 * sc) " norm q4 c" SoftCol(), ICONF)
        ic := pg.AddText("x" Z(20) " y" y " w" Z(22) " h" rh " BackgroundTrans 0x200")
        pg.SetFont("s" Round(10 * sc) " norm q2 c" UBright(), "Segoe UI")
        nm := pg.AddText("x" Z(48) " y" y " w" W - Z(48) - Z(116) " h" rh " BackgroundTrans 0x4200 0x80")
        pg.SetFont("s" Round(8 * sc) " norm c" UDim(), "Segoe UI")
        tg := pg.AddText("x" W - Z(112) " y" y " w" Z(92) " h" rh " BackgroundTrans Right 0x200 0x80")
        for c in [ic, nm, tg]
            p.of[c.Hwnd] := A_Index, c.OnEvent("Click", ((i, *) => PalRun(i)).Bind(A_Index)), c.OnEvent("DoubleClick", (*) => 0)
        p.rows.Push([ic, nm, tg])
    }
    pg.SetFont("q4")
    pg.AddText("x" Z(20) " y" H - Z(25) " w" W - Z(40) " h" Z(18) " BackgroundTrans 0x200", "↑ ↓  choose      Enter  run      Esc  back")
    MouseGetPos &mx, &my
    p.mx := mx, p.my := my, st.pal := p
    PalFill()
    g.GetPos(&gx, &gy)
    Rounded(pg)
    pg.Show("x" Max(0, Min(gx + (st.W - W) // 2, A_ScreenWidth - W)) " y" Max(0, Min(gy + Z(40), A_ScreenHeight - H)) " w" W " h" H)
    p.inp.Focus()
}
PalFill() {
    p := st.pal, q := Trim(p.inp.Value)
    p.hits := PalFilter(p.all, q), p.sel := 1, p.off := 0
    if (q != "") {                                 ; whatever was typed can also just be asked
        ask := {icon: 0xE724, name: "Ask: " q, tag: "Send", fn: (*) => (inp.Value := q, SendChat()), key: ""}
        if (p.hits.Length && !(SubStr(q, -1) = "?" || StrSplit(q, " ").Length > 4))
            p.hits.Push(ask)
        else
            p.hits.InsertAt(1, ask)
    }
    Frozen(p.gui, PalDraw)
}
PalDraw() {
    p := st.pal
    for i, r in p.rows {
        it := i + p.off <= p.hits.Length ? p.hits[i + p.off] : 0
        for k, v in it ? [Chr(it.icon), it.name, it.tag] : ["", "", ""]
            if (r[k].Value != v)
                r[k].Value := v
    }
    y := p.top + Round(6 * ScaleF()) + (p.sel - p.off - 1) * p.rh, m := Round(8 * ScaleF())
    p.bg.Value := "HBITMAP:" DrawFrame(p.W, p.H, 0, [[m, m, p.W - 2 * m, p.top - m - 2, "field"]], [[m, y, p.W - 2 * m, p.rh, "navon"]], Th())
    p.bg.Move(0, 0, p.W, p.H)
    DllCall("RedrawWindow", "Ptr", p.gui.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x485)
}
PalMove(d) {
    p := st.pal, n := p.hits.Length
    if !n
        return
    to := p.sel + d
    p.sel := Abs(d) > 1 ? Max(1, Min(n, to)) : to < 1 ? n : to > n ? 1 : to          ; one step past the end starts over
    p.off := Max(p.sel - PAL_ROWS, Min(p.off, p.sel - 1))
    Frozen(p.gui, PalDraw)
}
PalHover(h) {                                      ; a moving mouse picks the row under it
    p := st.pal
    MouseGetPos &mx, &my
    if (mx = p.mx && my = p.my || !p.of.Has(h))
        return
    p.mx := mx, p.my := my, i := p.of[h] + p.off
    if (i != p.sel && i <= p.hits.Length)
        p.sel := i, Frozen(p.gui, PalDraw)
}
PalRun(row := 0) {
    p := st.pal, i := row ? row + p.off : p.sel
    if (i > p.hits.Length)
        return
    it := p.hits[i], fn := it.fn
    PalClose(false)
    if (it.key != "")
        PalUses(it.name, 1)
    st.typing := false, g.Opt("+E0x08000000")
    BackToGame()                                   ; the game has the keyboard again before anything happens
    SetTimer () => fn(), -60
}
PalClose(back := true) {
    if !(p := st.pal)
        return
    st.pal := 0, was := st.prevWin
    if back                                        ; Esc: back to the message box, with what was typed there
        StartTyping(), st.prevWin := was, CaretEnd()
    p.gui.Destroy()
}

StopTyping(clear := true) {
    st.typing := false
    if clear
        inp.Value := ""
    g.Opt("+E0x08000000")
    BackToGame()
}

BackToGame() {
    if st.prevWin && WinExist("ahk_id " st.prevWin) {
        try WinActivate "ahk_id " st.prevWin
    } else if WinExist("ahk_exe Wow.exe") {
        try WinActivate "ahk_exe Wow.exe"
    }
}

SendChat(withShot := false) {
    ClearMarks()
    st.recall := 0
    text := Trim(StrReplace(StrReplace(inp.Value, "`r"), "`n", " "))
    force := st.botForce, st.botForce := false
    if (SubStr(text, 1, 1) = "!")                  ; ! = always ask Claude
        force := true, text := LTrim(SubStr(text, 2))
    if RegExMatch(text, "i)^/?clear( (the )?chat)?$") {   ; handled by FCO itself: no Claude usage
        inp.Value := ""
        return ClearHistory()
    }
    text := RunMixCommands(text, &didMix)          ; [V1] / [Game Mix]: switched here, never sent to Claude
    if (didMix && text = "" && !withShot) {
        StopTyping()
        if S["HideAfterSend"] && S["FollowScrollLock"]
            SetScrollLockState "Off"
        return
    }
    ; FCO's helper answers first (no Claude usage); Claude only gets what it can't handle
    if (!force && !withShot && S["LocalBot"] && text != "" && !st.focusNext && !st.watchNext && !RegExMatch(text, "i)\[\s*(?:photo|P)\s*#?\s*\d")) {
        try r := BotAnswer(text)
        catch as e
            r := "", LogError(e, 0)
        if r {
            inp.Value := ""
            StopTyping()
            if r.HasOwnProp("text") {
                AddHist("You", text), AddHist("FCO", r.text)
                st.lastReply := r.text
            }
            BotCount("fco")
            if r.HasOwnProp("act")
                r.act()
            return
        }
    }
    if Limited()
        return Tip("Claude is out of usage until " FormatTime(st.limitUntil, "h:mm tt") ". Your text is kept.")
    if (withShot || S["AutoAttach"]) {
        if st.typing                               ; give the screen back before the picture
            st.typing := false, g.Opt("+E0x08000000"), BackToGame()
        num := Capture()
        if num
            text := (text = "" ? "Look at this screenshot." : text) " [P" num "]"
    }
    if (text = "") {
        StopTyping()
        return
    }
    full := ResolvePhotos(text, &missing)
    if (missing != "") {
        Tip("Photo " missing " isn't in the library (it keeps your last 5). Fix the number, then send.")
        return
    }
    if (st.focusNext && FileExist(DIR "\focus.png")) {          ; the last highlight goes with this message, once
        full .= " {focus: the player highlighted an area = " DIR "\focus.png, box " Trim(FileRead(DIR "\focus.txt"), " `t`r`n") " (percent of that image)}"
        st.focusNext := false
    }
    if (st.watchNext && FileExist(DIR "\watch.jpg")) {         ; the last watch clip goes with this message, once
        full .= " {watch: FCO watched an area of the player's screen (" st.watchBox " percent of the screen) for " st.watchSecs " seconds = " DIR "\watch.jpg (one picture: " st.watchSecs " frames 1 second apart, numbered, left to right then the next row)}"
        st.watchNext := false
    }
    st.botLastQ := text                            ; what the helper learns from Claude's answer
    st.botPendingQ := (!withShot && !InStr(full, "{photo ") && !InStr(full, "{focus:") && !InStr(full, "{watch:") && !IsFollowUp(text) && BotWords(text).Count >= 2) ? text : ""
    BotCount("claude")
    StopTyping()                                   ; the game gets the keyboard back right away
    if (S["SpotShots"] && (!S["SmartShots"] || ScreenWorthy(text)) && !InStr(full, "{photo ") && !InStr(full, "{focus:") && !InStr(full, "{watch:") && (img := QuietShot()))
        full .= " {screen = " img " (quiet photo of the screen right now; open it only if your answer is about something on screen, to add a [spot])}"
    ToInbox(full GdCall("GdFacts", text), text)     ; what FCO knows about the things named goes along: no web search needed
    if S["HideAfterSend"] && S["FollowScrollLock"]
        SetScrollLockState "Off"
}

; A quiet photo of the screen with each message, so Claude can always save a hidden [spot] for the
; SHOW ME button. FCO's own windows are left out of the picture (no hiding, no flicker). It stays on
; this PC; Claude only opens it when its answer is about something on screen.
QuietShot() {
    img := DIR "\screen.jpg"
    try FileDelete img
    try FileDelete DIR "\screen.png"              ; from FCO 1.9.4 and older
    wins := [g.Hwnd]
    if st.lib
        wins.Push(st.lib.Hwnd)
    if st.settings
        wins.Push(st.settings.Hwnd)
    for h in wins
        DllCall("SetWindowDisplayAffinity", "Ptr", h, "UInt", 0x11)    ; WDA_EXCLUDEFROMCAPTURE
    Shot(img, 1568)                                ; 1568 px = the most Claude looks at anyway
    for h in wins
        DllCall("SetWindowDisplayAffinity", "Ptr", h, "UInt", 0)
    return FileExist(img) ? img : ""
}

; "[P3]" (or the old "[photo 3]") in a message gets the exact file attached for Claude, so it never
; guesses which picture. Claude sees "[photo 3] ... {photo 3 = path}". With "Commands without brackets"
; on, a plain P3 works too (a plain P9 with no photo #9 is left alone as normal text).
ResolvePhotos(text, &missing) {
    refs := "", missing := "", seen := Map(), out := "", pos := 1
    pat := "i)\[\s*(?:photo|P)\s*#?\s*(\d+)\s*\]" (S["NoBrackets"] ? "|(?<![\w\[#])P#?(\d+)\b" : "")
    while (p := RegExMatch(text, pat, &m, pos)) {
        br := m[1] != "", n := (br ? m[1] : m[2]) + 0
        out .= SubStr(text, pos, p - pos), pos := p + m.Len
        if (!br && !FileExist(PhotoPath(n))) {
            out .= m[0]
            continue
        }
        out .= "[photo " n "]"
        if !seen.Has(n) {
            seen[n] := 1
            if FileExist(PhotoPath(n))
                refs .= " {photo " n " = " PhotoPath(n) "}"
            else
                missing .= (missing = "" ? "#" : ", #") n
        }
    }
    return out SubStr(text, pos) refs
}

ToInbox(full, shown := "") {
    if !IsDev()                                    ; only the developer's FCO can send a feature request
        full := RegExReplace(full, "i)\[\s*FCO\s+FEATURE\s+REQUEST\s*\]", "(feature idea)")
    prof := S["Profile"] != "" ? "[profile: " S["Profile"] "] " : ""
    loop 5 {                                       ; retry if the file is busy for a moment
        try {
            FileAppend FormatTime(, "HH:mm:ss") " | " prof full "`n", F.inbox
            WakeHelper()
            break
        } catch {
            if (A_Index = 5)
                throw
            Sleep 100
        }
    }
    AddHist("You", shown = "" ? full : shown)
    if !ClaudeAlive() && !HelperPid() {
        if S["AutoClaude"] && StartHelper(true)
            AddHist("Note", "Starting background Claude. It answers in a moment.")
        else
            AddHist("Note", "Claude isn't running, so nobody is reading this yet. Click ▶ Start Claude (top left); it will answer once it's up.")
    }
    SetWaiting(true)
}

SetWaiting(on) {
    st.waiting := on
    SetTimer UnlockLate, on ? -240000 : 0
    if on
        SetGem("…", "E0C040"), SetTxt(statusTxt, "Sent. Click ✕ to cancel.")
    UpdateConn()
    if (!on && st.livePos)                         ; a half-written answer is still showing
        ShowHistory()
}

; Cancel: background Claude is stopped for real (no usage wasted). A Claude window can't be stopped from
; FCO; FCO just stops waiting, and a late answer still shows up quietly.
CancelWait() {
    if !st.waiting
        return
    SetTimer UnlockLate, 0
    st.waiting := false
    if HelperPid() {
        try FileAppend "", DIR "\cancel.flag"
        WakeHelper()
        AddHist("Note", "Cancelled. Background Claude stopped that answer.")
    } else
        AddHist("Note", "Stopped waiting. (A Claude window can't be stopped from FCO: if its answer still comes, it shows here.)")
    st.quietNext := true
    SetGem("•", "B0A080"), SetTxt(statusTxt, "Cancelled. Type your next message.")
    UpdateConn()
}

UnlockLate() {
    SetWaiting(false)
    AddHist("Note", HelperPid() ? "No answer after 4 minutes. Background Claude may still be working (big questions take longer); its answer shows up here when it's done."
        : "No answer after 4 minutes. Check the Claude window: it may be waiting for you to approve something.")
}

; ============================================================================================
;  Photo library (temporary, last 5, numbered)
; ============================================================================================
PhotoPath(n) => F.lib "\photo-" n ".png"

Capture() {
    st.capturing := true
    if S["HideOnCapture"] {
        g.Hide()
        if st.lib
            st.lib.Hide()
    }
    Sleep 150
    num := st.photos.Length + 1
    Shot(PhotoPath(num))
    if st.shown
        g.Show("NoActivate")
    st.capturing := false
    if !FileExist(PhotoPath(num)) {
        Tip("The capture didn't work. Try again.")
        if st.lib
            st.lib.Show("NoActivate")
        return 0
    }
    st.photos.Push(num)
    while (st.photos.Length > 5) {                 ; keep the last 5: the oldest goes
        n0 := st.photos.RemoveAt(1)
        try FileDelete PhotoPath(n0)
        try FileDelete PhotoPath(n0) ".rect"
    }
    num := Renumber()
    Tip("Photo #" num " saved to the library.")
    if st.lib {
        CloseLibrary()
        OpenLibrary()
    }
    return num
}

ToggleLibrary() => st.lib ? CloseLibrary() : OpenLibrary()

; ---------------- Watch (video highlighter): FCO watches a box for 8 seconds ----------------
; One frame a second for 8 seconds, put side by side in ONE picture (watch.jpg), so Claude sees what
; changed (cooldowns, buffs, timers, a mob moving) for the price of a single image. The colored frame
; around the box and the countdown are left out of the frames. Esc = cancel.
WatchCol() {                                       ; the video highlighter's own color in each theme
    T := Th()
    if T.HasOwnProp("watch")
        return T.watch
    c := T.btn1 & 0xFFFFFF                         ; your own theme: the opposite of its button color, bright
    r := 255 - ((c >> 16) & 255), gg := 255 - ((c >> 8) & 255), b := 255 - (c & 255)
    k := 255 / Max(r, gg, b, 1)
    return Format("{:02X}{:02X}{:02X}", Round(r * k), Round(gg * k), Round(b * k))
}

; The video camera button: the question comes first, so the watch ends by sending it (one step).
WatchClick() {
    if (Trim(inp.Value) = "") {
        AddHist("Note", "Video camera: type your question first (e.g. why does my rage drop?), then click the video camera and drag a box. FCO watches it for 8 seconds and sends both to Claude.")
        StartTyping()
        return
    }
    if Limited()
        return Tip("Claude is out of usage until " FormatTime(st.limitUntil, "h:mm tt") ". Your text is kept.")
    Highlighter(false, true)
}

WatchRun(x, y, w, h) {
    col := WatchCol(), secs := 8, frames := [], wins := []
    for r in [[x - 4, y - 4, w + 8, 3], [x - 4, y + h + 1, w + 8, 3], [x - 4, y - 1, 3, h + 2], [x + w + 1, y - 1, 3, h + 2]] {
        bar := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +E0x08000000", "FCO Watch")
        bar.BackColor := col
        bar.Show("x" r[1] " y" r[2] " w" r[3] " h" r[4] " NoActivate")
        DllCall("SetWindowDisplayAffinity", "Ptr", bar.Hwnd, "UInt", 0x11)
        wins.Push(bar)
    }
    lbl := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +E0x08000000", "FCO Watch")
    lbl.BackColor := "101010", lbl.MarginX := 8, lbl.MarginY := 3
    lbl.SetFont("s10 bold c" col, "Segoe UI")
    cnt := lbl.AddText("w300", "● Watching: 8 s left, then your question is sent")
    lbl.Show("x" x - 4 " y" (y - 36 < 0 ? y + h + 8 : y - 36) " NoActivate")
    DllCall("SetWindowDisplayAffinity", "Ptr", lbl.Hwnd, "UInt", 0x11)
    wins.Push(lbl)
    t0 := A_TickCount                              ; Esc doesn't stop it: in WoW, Esc closes windows
    loop secs {
        due := t0 + (A_Index - 1) * 1000
        while (A_TickCount < due)
            Sleep 15
        try frames.Push(GrabRect(x, y, w, h))
        catch as e
            LogError(e, 0)
        cnt.Value := "● Watching: " (secs - A_Index) " s left, then your question is sent"
    }
    for wn in wins
        wn.Destroy()
    if (frames.Length < 2) {
        for fb in frames
            DllCall("gdiplus\GdipDisposeImage", "Ptr", fb)
        AddHist("Note", "The watch failed: FCO couldn't take pictures of that spot. Your question wasn't sent; it's still in the box.")
        return false
    }
    try {
        WatchSheet(frames, w, h, DIR "\watch.jpg")
    } catch as e {
        LogError(e, 0)
        AddHist("Note", "The watch clip couldn't be saved. Your question wasn't sent; it's still in the box. Try again.")
        return false
    }
    st.watchNext := true, st.watchSecs := frames.Length
    st.watchBox := Format("x={:.1f} y={:.1f} w={:.1f} h={:.1f}", x * 100 / A_ScreenWidth, y * 100 / A_ScreenHeight, w * 100 / A_ScreenWidth, h * 100 / A_ScreenHeight)
    AddHist("Note", "Watched that spot for " frames.Length " seconds. Sending your question with the clip.")
    return true
}

GrabRect(x, y, w, h) {                             ; one frame of a screen area, as a GDI+ bitmap
    GdipStart()
    sdc := DllCall("GetDC", "Ptr", 0, "Ptr"), mdc := DllCall("CreateCompatibleDC", "Ptr", sdc, "Ptr")
    hbm := DllCall("CreateCompatibleBitmap", "Ptr", sdc, "Int", w, "Int", h, "Ptr")
    obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
    DllCall("BitBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", sdc, "Int", x, "Int", y, "UInt", 0x00CC0020)
    DllCall("SelectObject", "Ptr", mdc, "Ptr", obm), DllCall("DeleteDC", "Ptr", mdc), DllCall("ReleaseDC", "Ptr", 0, "Ptr", sdc)
    bmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", &bmp)
    DllCall("DeleteObject", "Ptr", hbm)
    if !bmp
        throw Error("Watch frame failed")
    return bmp
}

; The frames in a grid (4 across, or 2 across for a wide box), numbered "1 (0 s)", "2 (1 s)"...
; Small boxes are enlarged (up to 3x) so Claude can read them; the whole picture stays within 1568 px.
WatchSheet(frames, w, h, out) {
    n := frames.Length, cols := Min(w / h > 1.6 ? 2 : 4, n), rows := Ceil(n / cols), lab := 24, gap := 6
    k := Min(3, (1568 - (cols + 1) * gap) / (cols * w), (1568 - (rows + 1) * gap - rows * lab) / (rows * h))
    cw := Max(1, Floor(w * k)), ch := Max(1, Floor(h * k))
    sheetW := cols * cw + (cols + 1) * gap, sheetH := rows * (ch + lab) + (rows + 1) * gap
    sheet := 0, gr := 0, ff := 0, fnt := 0, br := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", sheetW, "Int", sheetH, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &sheet)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", sheet, "Ptr*", &gr)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", gr, "UInt", 0xFF101010)
    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", gr, "Int", 7)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gr, "Int", 4)
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff)
    DllCall("gdiplus\GdipCreateFont", "Ptr", ff, "Float", 14, "Int", 1, "Int", 2, "Ptr*", &fnt)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFFFFFFFF, "Ptr*", &br)
    rc := Buffer(16)
    for i, fb in frames {
        cx := gap + Mod(i - 1, cols) * (cw + gap), cy := gap + ((i - 1) // cols) * (ch + lab + gap)
        NumPut("Float", cx, "Float", cy + 1, "Float", cw, "Float", lab - 1, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", gr, "WStr", i " (" (i - 1) " s)", "Int", -1, "Ptr", fnt, "Ptr", rc, "Ptr", 0, "Ptr", br)
        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", gr, "Ptr", fb, "Int", cx, "Int", cy + lab, "Int", cw, "Int", ch)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", fb)
    }
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br), DllCall("gdiplus\GdipDeleteFont", "Ptr", fnt)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", ff), DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    static q := Buffer(4, 0)
    NumPut("UInt", 90, q), po := A_PtrSize = 8 ? 8 : 4
    ep := Buffer(po + 24 + A_PtrSize, 0), NumPut("UInt", 1, ep)
    DllCall("ole32\CLSIDFromString", "Str", "{1D5BE4B5-FA4A-452D-9CDD-5DB35105E7EB}", "Ptr", ep.Ptr + po, "HRESULT")
    NumPut("UInt", 1, ep, po + 16), NumPut("UInt", 4, ep, po + 20), NumPut("Ptr", q.Ptr, ep, po + 24)
    tmp := out ".part"
    try FileDelete tmp
    r := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", sheet, "WStr", tmp, "Ptr", GuidBuf("{557CF401-1A04-11D3-9A73-0000F81EF32E}"), "Ptr", ep.Ptr)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", sheet)
    if r
        throw Error("Saving the watch clip failed (" r ")")
    FileMove tmp, out, true
}

; Screen photo taken inside FCO (GDI): ~0.1 s instead of ~1.3 s for starting PowerShell, so pressing
; Enter no longer freezes FCO. Whole screen, or the WoW window (Settings > Capture). maxEdge > 0 = shrink
; to that size. A .jpg name saves a JPEG (quality 85), anything else a PNG. Also writes <file>.rect:
; where on the screen the photo was taken (FCO draws Claude's marks from it). Falls back to Capture.ps1.
Shot(out, maxEdge := 0) {
    try {
        ShotGdi(out, maxEdge)
        if FileExist(out)
            return true
    } catch as e
        LogError(e, 0)
    area := S["CaptureArea"] = "WoW window" ? " -WoW" : ""
    try RunWait 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\Capture.ps1" "' out '"' area,, "Hide"
    return FileExist(out) != ""
}

ShotGdi(out, maxEdge) {
    GdipStart()
    x := 0, y := 0, w := A_ScreenWidth, h := A_ScreenHeight
    if (S["CaptureArea"] = "WoW window" && (wowH := WowWin())) {
        WinGetPos &wx, &wy, &pw, &ph, wowH
        if (pw > 100 && ph > 100)
            x := wx, y := wy, w := pw, h := ph
    }
    sdc := DllCall("GetDC", "Ptr", 0, "Ptr"), mdc := DllCall("CreateCompatibleDC", "Ptr", sdc, "Ptr")
    hbm := DllCall("CreateCompatibleBitmap", "Ptr", sdc, "Int", w, "Int", h, "Ptr")
    obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
    DllCall("BitBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", sdc, "Int", x, "Int", y, "UInt", 0x00CC0020)
    DllCall("SelectObject", "Ptr", mdc, "Ptr", obm), DllCall("DeleteDC", "Ptr", mdc), DllCall("ReleaseDC", "Ptr", 0, "Ptr", sdc)
    bmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", &bmp)
    DllCall("DeleteObject", "Ptr", hbm)
    if !bmp
        throw Error("Screen photo failed")
    if (maxEdge && Max(w, h) > maxEdge) {
        k := maxEdge / Max(w, h), nw := Round(w * k), nh := Round(h * k), sm := 0, gr := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", nw, "Int", nh, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &sm)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", sm, "Ptr*", &gr)
        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", gr, "Int", 7)
        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", gr, "Ptr", bmp, "Int", 0, "Int", 0, "Int", nw, "Int", nh)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr), DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
        bmp := sm
    }
    jpg := (SubStr(out, -4) = ".jpg"), ep := 0
    if jpg {                                       ; EncoderParameters: 1 x Quality = 85
        static q := Buffer(4, 0)
        NumPut("UInt", 85, q), po := A_PtrSize = 8 ? 8 : 4
        ep := Buffer(po + 24 + A_PtrSize, 0), NumPut("UInt", 1, ep)
        DllCall("ole32\CLSIDFromString", "Str", "{1D5BE4B5-FA4A-452D-9CDD-5DB35105E7EB}", "Ptr", ep.Ptr + po, "HRESULT")
        NumPut("UInt", 1, ep, po + 16), NumPut("UInt", 4, ep, po + 20), NumPut("Ptr", q.Ptr, ep, po + 24)
    }
    enc := GuidBuf(jpg ? "{557CF401-1A04-11D3-9A73-0000F81EF32E}" : "{557CF406-1A04-11D3-9A73-0000F81EF32E}")
    tmp := out ".part"
    try FileDelete tmp
    r := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", bmp, "WStr", tmp, "Ptr", enc, "Ptr", ep ? ep.Ptr : 0)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
    if r
        throw Error("Saving the screen photo failed (" r ")")
    FileMove tmp, out, true                        ; Claude never opens a half-written picture
    try FileDelete out ".rect"
    FileAppend x " " y " " w " " h, out ".rect"
}

; The mouse pointer while highlighting: a yellow highlighter pen (from the Windows icon font), tip = click point.
PenCursor() {
    static cur := 0
    if cur
        return cur
    GdipStart()
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 32, "Int", 32, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gr, "Int", 4)
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", ICONF, "Ptr", 0, "Ptr*", &ff := 0)
    DllCall("gdiplus\GdipCreateFont", "Ptr", ff, "Float", 24, "Int", 0, "Int", 2, "Ptr*", &fnt := 0)
    rc := Buffer(16)
    for d in [[-1, 0, 0xFF000000], [1, 0, 0xFF000000], [0, -1, 0xFF000000], [0, 1, 0xFF000000], [0, 0, 0xFFFFE04A]] {
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", d[3], "Ptr*", &br := 0)
        NumPut("Float", 4 + d[1], "Float", 3 + d[2], "Float", 30, "Float", 30, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", gr, "WStr", Chr(0xE7E6), "Int", -1, "Ptr", fnt, "Ptr", rc, "Ptr", 0, "Ptr", br)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    }
    DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bmp, "Ptr*", &ico := 0)
    ii := Buffer(8 + A_PtrSize * 3, 0)
    DllCall("GetIconInfo", "Ptr", ico, "Ptr", ii)
    NumPut("Int", 0, "UInt", 15, "UInt", 29, ii)  ; a cursor, hotspot at the pen tip
    cur := DllCall("CreateIconIndirect", "Ptr", ii, "Ptr")
    DllCall("DeleteObject", "Ptr", NumGet(ii, 8 + A_PtrSize, "Ptr")), DllCall("DeleteObject", "Ptr", NumGet(ii, 8 + A_PtrSize * 2, "Ptr"))
    DllCall("DestroyIcon", "Ptr", ico)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", fnt), DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", ff)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr), DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
    if !cur
        cur := DllCall("LoadCursor", "Ptr", 0, "Ptr", 32515, "Ptr")   ; fallback: crosshair
    return cur
}

; Highlighter: the player drags a box on the screen. FCO keeps one picture of the screen + that box
; (focus.png / focus.txt, replaced each time), and the next message asks Claude to look there.
Highlighter(autoAsk := false, watch := false) {
    static busy := false
    if busy
        return
    busy := true
    if st.typing
        st.typing := false, g.Opt("+E0x08000000")
    g.Hide()
    if st.lib
        st.lib.Hide()
    CoordMode "Mouse", "Screen"
    sw := A_ScreenWidth, sh := A_ScreenHeight
    cover := Gui("+AlwaysOnTop -Caption +ToolWindow", "FCO Highlighter")   ; catches the drag so it never reaches the game
    st.hlCover := cover.Hwnd
    cover.BackColor := "000000"
    cover.Show("x0 y0 w" sw " h" sh " NoActivate")
    WinSetTransparent 1, cover
    DllCall("SetCursor", "Ptr", PenCursor())
    ToolTip watch ? "Drag a box around what FCO should watch for 8 seconds. Then your question is sent.   Esc = cancel" : "Drag a box around what Claude should look at.   Esc = cancel", sw // 2 - 170, 40, 3
    KeyWait "LButton"
    t0 := A_TickCount, x1 := y1 := 0, ok := false
    loop {
        if GetKeyState("Escape", "P") || (A_TickCount - t0 > 60000)
            break
        if GetKeyState("LButton", "P") {
            MouseGetPos &x1, &y1
            ok := true
            break
        }
        DllCall("SetCursor", "Ptr", PenCursor())
        Sleep 10
    }
    box := 0, rx := ry := rw := rh := 0
    if ok {
        box := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20", "FCO Highlight")
        box.BackColor := watch ? WatchCol() : S["MarkColor"]
        hole := box.AddText("x3 y3 w10 h10 Background010101")
        WinSetTransColor "010101", box
        while GetKeyState("LButton", "P") {
            DllCall("SetCursor", "Ptr", PenCursor())
            MouseGetPos &x2, &y2
            rx := Min(x1, x2), ry := Min(y1, y2), rw := Abs(x2 - x1), rh := Abs(y2 - y1)
            if (rw > 6 && rh > 6) {
                hole.Move(3, 3, rw - 6, rh - 6)
                box.Show("x" rx " y" ry " w" rw " h" rh " NoActivate")
            }
            if GetKeyState("Escape", "P") {
                ok := false
                break
            }
            Sleep 10
        }
    }
    ToolTip , , , 3
    st.hlCover := 0
    cover.Destroy()
    if box
        box.Destroy()
    watched := false
    if (ok && rw > 8 && rh > 8 && watch)
        watched := WatchRun(rx, ry, rw, rh)
    else if (ok && rw > 8 && rh > 8) {
        Sleep 120                                  ; let the box vanish before the picture
        img := DIR "\focus.png"
        Shot(img)
        px := 0, py := 0, pw := sw, ph := sh
        try {
            r := StrSplit(Trim(FileRead(img ".rect"), " `t`r`n"), " ")
            px := r[1], py := r[2], pw := r[3], ph := r[4]
        }
        pct := Format("x={:.1f} y={:.1f} w={:.1f} h={:.1f}", (rx - px) * 100 / pw, (ry - py) * 100 / ph, rw * 100 / pw, rh * 100 / ph)
        try FileDelete DIR "\focus.txt"
        FileAppend pct, DIR "\focus.txt"
        st.focusNext := true
        if autoAsk {                               ; opened from Claude's answer: send it right away
            st.focusNext := false
            shown := "(Here's the highlight you asked for.)"
            ToInbox(shown " {focus: the player highlighted an area = " img ", box " pct " (percent of that image)}", shown)
        } else
            AddHist("Note", "Highlight saved. Your next message asks Claude to focus on it.")
    } else if watch
        AddHist("Note", "Watch cancelled before it started (no box drawn). Your question is still in the box.")
    else
        Tip("Highlight cancelled.")
    if st.shown
        g.Show("NoActivate")
    if st.lib
        st.lib.Show("NoActivate")
    BackToGame()
    busy := false
    if watched                                     ; the question was typed first: send it with the clip
        SendChat()
}

; One big photo at a time, newest first, with arrows and a (position/total) counter.
OpenLibrary() {
    if !st.photos.Length {
        Tip("No photos yet. Press CAPTURE first.")
        return
    }
    iw := Min(1400, Round(A_ScreenWidth * Map("Small", 0.35, "Medium", 0.45, "Large", 0.55, "Huge", 0.7)[S["LibSize"]])), iw := Max(iw, 620), ih := Round(iw * 9 / 16)
    pad := 12, tH := 28, bh := 28
    W := iw + 2 * pad, H := tH + 10 + ih + 10 + bh + 14
    lg := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +OwnDialogs +Owner" g.Hwnd, "FCO Library")
    lg.BackColor := "0B0806", lg.MarginX := 0, lg.MarginY := 0
    lbg := lg.AddPicture("x0 y0 w" W " h" H)
    lg.SetFont("s10 bold c" GOLD, TFONT)
    lg.AddText("x12 y4 w300 h20 BackgroundTrans 0x200", "Photo Library")
    lg.SetFont("s10 norm c" GOLD, ICONF)
    lx := lg.AddText("x" W - 28 " y5 w20 h20 BackgroundTrans Center 0x200", Chr(0xE8BB)), Hint(lx, "Close the library")
    lx.OnEvent("Click", (*) => CloseLibrary())
    st.libPic := lg.AddPicture("x" pad + 1 " y" tH + 11 " w" iw - 2 " h" ih - 2)
    st.libPic.OnEvent("Click", (*) => PickPhoto(CurPhoto()))
    st.libPic.OnEvent("DoubleClick", (*) => Enlarge(CurPhoto()))
    lg.SetFont("s11 bold cFFFFFF", TFONT)
    lg.SetFont("s9 norm cFFFFFF", "Segoe UI")
    st.libTime := lg.AddText("x" pad + 8 " y" tH + 10 + ih - 32 " w280 h24 0x200 Background000000", "")
    lg.SetFont("s11 bold cFFFFFF", TFONT)
    st.libBadge := lg.AddText("x" pad + iw - 62 " y" tH + 16 " w54 h24 Center 0x200 Background8E1B12", "")
    y := tH + 10 + ih + 10
    lg.SetFont("s13 norm c" GOLD, ICONF)
    bPrev := lg.AddText("x" pad " y" y " w44 h" bh " BackgroundTrans Center 0x200", Chr(0xE76B)), Hint(bPrev, "Newer photo")
    bNext := lg.AddText("x" pad + 146 " y" y " w44 h" bh " BackgroundTrans Center 0x200", Chr(0xE76C)), Hint(bNext, "Older photo")
    lg.SetFont("s9 norm c" UBright(), "Segoe UI")
    st.libCount := lg.AddText("x" pad + 48 " y" y " w94 h" bh " BackgroundTrans Center 0x200", "")
    lg.SetFont("s13 norm c" GOLD, ICONF)
    bOpen := lg.AddText("x" W - pad - 44 " y" y " w44 h" bh " BackgroundTrans Center 0x200", Chr(0xE740))
    st.libAdd := bAdd := lg.AddText("x" W - pad - 96 " y" y " w44 h" bh " BackgroundTrans Center 0x200", Chr(0xE723))
    bDel := lg.AddText("x" W - pad - 164 " y" y " w44 h" bh " BackgroundTrans Center 0x200", Chr(0xE74D))
    st.libDel := bDel, st.libOpen := bOpen
    bDel.OnEvent("Click", (*) => DeletePhoto(CurPhoto()))
    bPrev.OnEvent("Click", (*) => LibNav(-1)), bNext.OnEvent("Click", (*) => LibNav(1))
    bAdd.OnEvent("Click", (*) => PickPhoto(CurPhoto())), bOpen.OnEvent("Click", (*) => Enlarge(CurPhoto()))
    for c in [bPrev, bNext, bAdd, bOpen, bDel]
        c.OnEvent("DoubleClick", (*) => 0)
    bPrev.OnEvent("DoubleClick", (*) => LibNav(-1)), bNext.OnEvent("DoubleClick", (*) => LibNav(1))
    buttons := [[pad, y, 44, bh], [pad + 146, y, 44, bh], [W - pad - 44, y, 44, bh], [W - pad - 96, y, 44, bh], [W - pad - 164, y, 44, bh]]
    lbg.Value := "HBITMAP:" DrawFrame(W, H, tH, [[pad, tH + 10, iw, ih]], buttons, FrameT())
    lbg.Move(0, 0, W, H)
    st.libW := iw - 2, st.libH := ih - 2, st.libIdx := st.photos.Length   ; opens on the newest
    st.lib := lg, st.libBg := lbg
    LibShow()
    g.GetPos(&px, &py)
    lx2 := px - W - 6 >= 0 ? px - W - 6 : (A_ScreenWidth - W) // 2
    lg.Show("x" lx2 " y" Max(0, Min(py, A_ScreenHeight - H)) " w" W " h" H " NoActivate")
}

DeletePhoto(num) {
    if !AskYes("Delete photo #" num "?", "Delete", "Keep it", , "Photo library")
        return
    try FileDelete PhotoPath(num)
    try FileDelete PhotoPath(num) ".rect"
    for i, n in st.photos
        if (n = num) {
            st.photos.RemoveAt(i)
            break
        }
    Renumber()
    keep := st.libIdx
    CloseLibrary()
    if !st.photos.Length
        return Tip("Photo #" num " deleted. The library is empty.")
    OpenLibrary()
    st.libIdx := Min(keep, st.photos.Length)
    LibShow()
    Tip("Photo #" num " deleted.")
}

CurPhoto() => st.photos[st.libIdx]                ; photo #1 = oldest, so (2/5) is photo #2

; Photos are always #1..#N, oldest first, no gaps: files are renamed down after a delete or when the oldest drops off.
Renumber() {
    for i, n in st.photos
        if (n != i) {
            try FileMove PhotoPath(n), PhotoPath(i), true
            try FileMove PhotoPath(n) ".rect", PhotoPath(i) ".rect", true
            st.photos[i] := i
        }
    st.photoNum := st.photos.Length
    return st.photoNum
}

LibShow() {
    n := CurPhoto()
    st.libPic.Value := "*w" st.libW " *h" st.libH " " PhotoPath(n)
    st.libBadge.Value := "#" n
    try {
        tk := FileGetTime(PhotoPath(n), "M"), ago := DateDiff(A_Now, tk, "Minutes")
        SetTxt(st.libTime, "  Taken " FormatTime(tk, "h:mm tt") "  ·  " (ago < 1 ? "just now" : ago < 60 ? ago " min ago" : ago // 60 " h " Mod(ago, 60) " min ago"))
    }
    Hint(st.libAdd, "Attach photo #" n " to your message"), Hint(st.libDel, "Delete photo #" n), Hint(st.libOpen, "Enlarge photo #" n)
    SetTxt(st.libCount, st.libIdx " of " st.photos.Length)
}

LibNav(d) {
    if !st.lib
        return
    len := st.photos.Length
    st.libIdx := Mod(st.libIdx - 1 + d + len, len) + 1
    LibShow()
}
CloseLibrary() {
    if st.lib
        st.lib.Destroy()
    st.lib := 0
}

PickPhoto(num, *) {
    if !st.typing
        StartTyping()
    cur := RTrim(inp.Value)
    inp.Value := cur (cur = "" ? "" : " ") "[P" num "] "
    len := StrLen(inp.Value)
    SendMessage 0xB1, len, len, inp                ; caret to the end
}

OpenPhoto(num, *) {
    if FileExist(PhotoPath(num))
        Run PhotoPath(num)
}

CleanupLib() {
    try DirDelete F.lib, true
}

; ============================================================================================
;  Copy, quick prompts
; ============================================================================================
CopyReply() {
    t := st.lastReply
    if (t = "") {
        Tip("Nothing to copy yet.")
        return
    }
    if RegExMatch(t, "s)``````[^\n]*\n(.*?)``````", &m)     ; the first ``` code block, if there is one
        t := m[1], what := "Code copied"
    else
        what := "Answer copied"
    A_Clipboard := RTrim(t, "`r`n ")
    Tip(what "! Paste with Ctrl+V (works in the WoW macro window).")
}

LoadQuick() {
    out := []
    try for line in StrSplit(FileRead(F.quick), "`n", "`r")
        if Trim(line) != ""
            out.Push(Trim(line))
    return out
}

; Quick actions: ready-made questions, the profile's guide links (open in your browser), volume mixes.
QuickMenu() {
    Amp(t) => StrReplace(t, "&", "&&")
    q := Menu()
    for p in LoadQuick()
        q.Add(Amp(p), QuickPick.Bind(p))
    q.Add()
    q.Add("Edit quick questions…", (*) => OpenSettings("Chat"))
    gm := Menu(), links := GuideLinks()
    for i, l in links
        gm.Add(i "  " Amp(l.label), ((u, *) => OpenGuide(u)).Bind(l.url))
    if links.Length {
        gm.Add()
        gm.Add("Open all " links.Length " guides", (*) => OpenAllGuides())
    } else
        gm.Add("(no guide links in " (S["Profile"] = "" ? "a profile" : Amp(S["Profile"])) " yet)", (*) => 0), gm.Disable("1&")
    gm.Add("Add or edit guide links…", (*) => OpenSettings("Profile"))
    vm := Menu()
    loop 5 {
        mx := LoadMix(A_Index)
        it := "V" A_Index "  " (mx ? Amp(mx.name) : "(empty)")
        vm.Add(it, ((n, *) => ApplyMix(n)).Bind(A_Index))
        if !mx
            vm.Disable(it)
    }
    vm.Add()
    vm.Add("Save / edit volume mixes…", (*) => OpenSettings("Volume"))
    m := Menu()
    m.Add("Quick questions", q)
    m.Add("Quick guides", gm)
    m.Add("Volume mixes", vm)
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
}

; Guide links from the current profile's LINKS: one per line, "https://..." or "Name - https://...".
GuideLinks() {
    out := []
    if (S["Profile"] = "")
        return out
    for line in StrSplit(ReadProfile(S["Profile"]).links, "`n", "`r") {
        if !RegExMatch(line, "i)(https?://\S+|www\.\S+)", &u)
            continue
        url := RTrim(u[1], ".,;)"), url := RegExMatch(url, "i)^www\.") ? "https://" url : url
        lab := Trim(StrReplace(line, u[1]), " `t-–:|•*")
        if (lab = "")                              ; no name given: show the site and page
            lab := RegExReplace(RegExReplace(url, "i)^https?://(www\.)?"), "[?#].*$")
        out.Push({url: url, label: StrLen(lab) > 60 ? SubStr(lab, 1, 57) "…" : lab})
    }
    return out
}

OpenGuide(url) {
    try OpenUrl(url)
    catch
        Tip("Couldn't open " url)
}

OpenAllGuides() {
    links := GuideLinks()
    if !links.Length
        return Tip(S["Profile"] = "" ? "Pick a profile first (person icon)." : "No guide links in this profile yet. Add them in Settings > Profile.")
    for l in links {
        OpenGuide(l.url)
        Sleep 350                                  ; one tab at a time, in order
    }
    Tip("Opened " links.Length " guide" (links.Length > 1 ? "s" : "") " in your browser.")
}

QuickPick(p, *) {
    shot := RegExMatch(p, "i)^\[shot\]\s*")
    inp.Value := RegExReplace(p, "i)^\[shot\]\s*")
    SendChat(shot)
}

; ============================================================================================
;  Profiles (one per character: data from the game, guide links, notes)
; ============================================================================================
SafeName(n) => Trim(RegExReplace(n, '[\\/:*?"<>|]', "_"))
ProfilePath(name) => F.profiles "\" SafeName(name) ".txt"

ListProfiles() {
    out := []
    loop files F.profiles "\*.txt"
        out.Push(SubStr(A_LoopFileName, 1, -4))
    return out
}

ReadProfile(name) {
    p := {char: "", links: "", notes: ""}, sec := ""
    try t := FileRead(ProfilePath(name))
    catch
        return p
    for line in StrSplit(t, "`n", "`r") {
        if RegExMatch(line, "^=== (CHARACTER|LINKS|NOTES) ===$", &m) {
            sec := m[1] = "CHARACTER" ? "char" : StrLower(m[1])
            continue
        }
        if (sec != "")
            p.%sec% .= line "`n"
    }
    p.char := Trim(p.char, "`n"), p.links := Trim(p.links, "`n"), p.notes := Trim(p.notes, "`n")
    return p
}

WriteProfile(name, p) {
    t := "FCO profile: " name "`n"
       . "(For Claude: CHARACTER comes from the game via the FCO addon. LINKS are guides the player wants you to use. NOTES are the player's own.)`n"
       . "=== CHARACTER ===`n" p.char "`n=== LINKS ===`n" p.links "`n=== NOTES ===`n" p.notes "`n"
    SafeWrite(ProfilePath(name), t)
}

SetProfile(name) {
    S["Profile"] := name
    IniWrite name, F.ini, "s", "Profile"
    ShowProfileName()
}

ShowProfileName() {
    SetTxt(profTxt, S["Profile"] = "" ? "no profile" : "👤 " S["Profile"])
}

ProfileMenu() {
    m := Menu(), cur := S["Profile"], list := ListProfiles()
    head := "Profile: " (cur = "" ? "(none)" : StrReplace(cur, "&", "&&"))
    m.Add(head, (*) => 0), m.Disable(head)
    m.Add()
    for name in list {
        m.Add(StrReplace(name, "&", "&&"), SwitchProfile.Bind(name))
        if (name = cur)
            m.Check(StrReplace(name, "&", "&&"))
    }
    if list.Length
        m.Add()
    m.Add("Auto-detect && update this character", (*) => StartDetect("update"))
    m.Add("Auto-detect && create new character profile", (*) => StartDetect("new"))
    m.Add("Create new empty profile…", (*) => NewProfile())
    m.Add("Edit links && notes…", (*) => OpenSettings("Profile"))
    m.Add("Open all guide links", (*) => OpenAllGuides())
    m.Add("Rename this profile…", (*) => RenameProfile())
    m.Add("Delete this profile…", (*) => DeleteProfile())
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
}

SwitchProfile(name, *) {
    SetProfile(name)
    AddHist("Note", "Switched to profile " name ".")
}

NewProfile() {
    name := SafeName(AskText("Name for the new profile (usually the character's name):", , "New profile"))
    if (name = "")
        return
    if !FileExist(ProfilePath(name))
        WriteProfile(name, {char: "", links: "", notes: ""})
    SetProfile(name)
    OpenSettings("Profile")
}

RenameProfile() {
    cur := S["Profile"]
    if (cur = "")
        return Tip("No profile selected.")
    name := SafeName(AskText("New name for " cur ":", cur, "Rename profile"))
    if (name = "" || name = cur)
        return
    try FileMove ProfilePath(cur), ProfilePath(name)
    SetProfile(name)
}

DeleteProfile() {
    cur := S["Profile"]
    if (cur = "")
        return Tip("No profile selected.")
    if !AskYes("Delete the profile " cur "?`n`nIts links and notes are deleted too. This can't be undone.", "Delete", "Keep it", true, "Delete profile")
        return
    try FileDelete ProfilePath(cur)
    SetProfile("")
}

StartDetect(mode) {
    st.detectMode := (mode = "update" && S["Profile"] = "") ? "new" : mode
    ShowPanel()
    SetGem("✗", "FF5050")
    SetTxt(statusTxt, "In WoW type /fco detect and click Yes.")
    AddHist("Note", "Waiting for your character: in WoW type /fco detect and click Yes. Your game UI reloads for a moment, then your character shows up here. (Needs the FCO addon.)")
}

FirstRun() {
    S["FirstRunDone"] := 1
    IniWrite 1, F.ini, "s", "FirstRunDone"
    ShowPanel()
    AddHist("Guide", "Welcome to Forever Claude Overlay! Type a question and press Enter: Claude answers right here. Hover any icon to see what it does. New here? {{Open the guide|set:" BotEnc("?Start") "}}")
    if !ClaudeAlive() && AskYes("FCO needs Claude running in the background to answer you.`n`nStart Claude now?", "Start Claude", "Not now")
        StartClaude()
    if AskYes("Let FCO read your WoW character, so answers fit your gear, talents and level?", "Yes, set it up", "Not now")
        StartDetect("new")
}

; Profile name for a character: "Teen Titans" (full) or "Teen" (first name), per Settings > Profile.
CharProfileName(name, realm) => SafeName(S["ProfileNames"] = "First name" || realm = "" ? name : name " " realm)

; Switching the naming style renames existing character profiles (links and notes are kept).
RenameForNaming() {
    for pn in ListProfiles() {
        pr := ReadProfile(pn)
        if !RegExMatch(pr.char, "m)^name=(.+)$", &a)
            continue
        realm := RegExMatch(pr.char, "m)^realm=(.+)$", &b) ? Trim(b[1], " `r") : ""
        want := CharProfileName(Trim(a[1], " `r"), realm)
        if (want = pn || FileExist(ProfilePath(want)))
            continue
        try FileMove ProfilePath(pn), ProfilePath(want)
        if (S["Profile"] = pn)
            SetProfile(want)
    }
    if st.HasOwnProp("profHead") && st.settings
        try SetTxt(st.profHead, "Profile: " (S["Profile"] = "" ? "(none)" : S["Profile"]))
}

ImportChar(who, body, quiet := false) {
    name := RegExMatch(body, "m)^name=(.+)$", &m) ? Trim(m[1], " `r") : StrSplit(who, "-")[1]
    realm := RegExMatch(body, "m)^realm=(.+)$", &rm) ? Trim(rm[1], " `r") : ""
    want := CharProfileName(name, realm), other := SafeName(want = SafeName(name) ? name " " realm : name)
    if (realm != "" && !FileExist(ProfilePath(want)) && FileExist(ProfilePath(other)))
        try FileMove ProfilePath(other), ProfilePath(want)   ; same character, other naming style: keep its links & notes
    target := (st.detectMode = "update" && S["Profile"] != "" && S["Profile"] != other) ? S["Profile"] : want
    isNew := !FileExist(ProfilePath(target))
    p := ReadProfile(target)
    if (!CharComplete(body) && CharComplete(p.char))
        return                                     ; WoW had already unloaded the character: keep the good report
    p.char := "detected=" FormatTime(, "yyyy-MM-dd HH:mm") "`n" Trim(StrReplace(body, "`r"), "`n ")
    WriteProfile(target, p)
    SetProfile(target)
    st.detectMode := ""
    SetGem("✓", "50E070")
    SetTxt(statusTxt, "Character " target " is up to date.")
    if quiet
        return
    ; you asked for it: fresh chat, then a clear "it worked" message
    lv := RegExMatch(body, "m)^level=(\d+)", &a) ? "level " a[1] " " : "", cl := RegExMatch(body, "m)^class=(.+)$", &b) ? Trim(b[1], " `r") : ""
    st.histText := ""
    try FileDelete F.hist
    st.popup := true                               ; show it, but don't steal the keyboard from WoW
    ShowPanel()
    AddHist("Guide", "✓ Profile " target (isNew ? " created" : " updated") " and ready to use (" lv cl ").")
    AddHist("Guide", "Claude now knows this character's gear, talents, stats, spells, action bars, macros, bags, reputation and quests, and reads them with every message. It refreshes by itself each time you log out or /reload.")
    AddHist("Guide", "Profiles (person icon): one per character. Add guide LINKS and NOTES there (Edit links & notes) so Claude follows your build and goals. Switch characters from the same menu.")
    AddHist("Guide", "New to FCO? {{Open the guide|set:" BotEnc("?Start") "}}. Settings are under the gear icon. Ask your first question below!")
}

; ---------------- character data from the WoW addon ----------------
; WoW saves the addon's data to WTF\Account\<account>\SavedVariables\FCO.lua on /reload or logout.
; FCO checks that file's time every few seconds (no Claude usage) and imports a newer report.
SVFiles() {
    static list := [], at := 0
    if (at && A_TickCount - at < 60000)
        return list
    at := A_TickCount, list := []
    try js := FileRead(DIR "\install.json", "UTF-8")
    catch
        return list
    pos := 1
    while RegExMatch(js, '"([^"]+?)\\\\Interface\\\\AddOns\\\\FCO"', &m, pos) {
        pos := m.Pos + m.Len
        Loop Files StrReplace(m[1], "\\", "\") "\WTF\Account\*", "D"
            if FileExist(A_LoopFileFullPath "\SavedVariables\FCO.lua")
                list.Push(A_LoopFileFullPath "\SavedVariables\FCO.lua")
    }
    return list
}

; At logout older FCO addons saved a half-empty report: no stats, no gear, no bags.
CharComplete(body) => RegExMatch(body, "m)^stats=Str [1-9]") && !RegExMatch(body, "m)^bags=0 of 0")

CharWatch() {
    static seen := Map()
    for f in SVFiles() {
        try tm := FileGetTime(f, "M")
        catch
            continue
        if (seen.Has(f) && seen[f] = tm)
            continue
        seen[f] := tm
        try txt := FileRead(f, "UTF-8")
        catch
            continue
        if !RegExMatch(txt, '\["charTime"\]\s*=\s*(\d+)', &ct) || (ct[1] + 0 <= S["LastCharTime"] + 0 && (S["Profile"] = "" || CharComplete(ReadProfile(S["Profile"]).char)))
            continue
        known := ct[1] + 0 <= S["LastCharTime"] + 0        ; seen before, but the profile is broken: only a whole report helps
        if !RegExMatch(txt, 's)\["char"\]\s*=\s*"((?:[^"\\]++|\\.)*+)"', &cm)
            continue
        SetS("LastCharTime", ct[1])
        body := LuaUnescape(cm[1])
        if !CharComplete(body) {                   ; WoW keeps the save before this one: use it when it's the same character and whole
            try old := FileRead(f ".bak", "UTF-8")
            catch
                old := ""
            if (RegExMatch(old, 's)\["char"\]\s*=\s*"((?:[^"\\]++|\\.)*+)"', &om) && CharComplete(ob := LuaUnescape(om[1]))
                && RegExMatch(ob, "m)^name=.*$", &n1) && RegExMatch(body, "m)^name=.*$", &n2) && n1[0] = n2[0])
                body := ob
        }
        if (known && (!CharComplete(body) || !RegExMatch(body, "m)^name=(.*)$", &n1) || !RegExMatch(ReadProfile(S["Profile"]).char, "m)^name=(.*)$", &n2) || Trim(n1[1]) != Trim(n2[1])))
            continue
        ImportChar("", body, !RegExMatch(txt, '\["charManual"\]\s*=\s*true'))
    }
}

LuaUnescape(s) {
    s := StrReplace(s, "\\", Chr(1))
    s := StrReplace(s, "\`n", "`n"), s := StrReplace(s, "\n", "`n"), s := StrReplace(s, "\r", "")
    s := StrReplace(s, "\t", "`t"), s := StrReplace(s, '\"', '"')
    return StrReplace(s, Chr(1), "\")
}

; ============================================================================================
;  Files from Claude
; ============================================================================================
CheckFiles() {
    if Changed(F.status)
        ReadStatus()
    if Changed(F.reply) {
        try text := RTrim(FileRead(F.reply), "`r`n")
        catch
            return
        if (text = "")
            return
        hadMark := InStr(text, "[mark") || InStr(text, "[spot")
        ShowMarks(&text)                           ; [mark ...] = draw a box on screen (nothing goes to the game)
        st.lastReply := text
        AddHist("Claude", text)
        try BotLearn(text, hadMark)
        SetWaiting(false)
        if st.collapsed
            SetUnread(true)
        quiet := st.HasOwnProp("quietNext") && st.quietNext, st.quietNext := false
        if !quiet && !st.shown && S["PopOnReply"] && S["FollowScrollLock"] {
            st.popup := true                       ; popped up by a reply: don't grab the keyboard
            SetScrollLockState "On"
        }
    }
}

ReadStatus() {
    lines := ReadLines(F.status)
    state := lines.Length ? StrLower(Trim(lines.RemoveAt(1))) : ""
    rest := Join(lines)
    switch state {
        case "need": SetGem("✗", "FF5050"), SetTxt(statusTxt, rest)
        case "done": SetGem("✓", "50E070"), SetTxt(statusTxt, rest)
        case "busy": SetGem("…", "E0C040"), SetTxt(statusTxt, rest)
        default:     SetGem("•", "B0A080"), SetTxt(statusTxt, rest = "" ? "Press Scroll Lock, type, Enter." : rest)
    }
}

ClaudeAlive() {
    return FileExist(F.alive) && DateDiff(A_Now, FileGetTime(F.alive, "M"), "Seconds") <= 15
}

UpdateConn() {
    if st.waiting
        t := "✕  " (st.HasOwnProp("livePos") && st.livePos ? "Writing" : "Thinking") SubStr("...", 1, Mod(A_TickCount // 600, 3) + 1), c := "E0C040"
    else if ClaudeAlive()
        t := S["AutoClaude"] && S["LiveClaude"] ? "●  Claude live" : "●  Claude ready", c := "6FD88A"
    else
        t := "▶  Start Claude", c := "FF8A70"
    if (t != st.connT) {
        connTxt.SetFont("c" c)
        SetTxt(connTxt, t)
        st.connT := t
    }
    SendLook()
}
SendLook() {                                       ; while Claude works and nothing is typed, Send is a Stop button
    stop := st.waiting && Trim(inp.Value) = "", ic := Chr(stop ? 0xEE95 : 0xE724)
    if (bSend.Value != ic)
        SetTxt(bSend, ic), TIPS[bSend.Hwnd] := stop ? "Stop: Claude drops this answer" : "Send (Enter)"
}

Changed(file) {
    if !FileExist(file)
        return false
    try t := FileGetTime(file, "M") FileGetSize(file)
    catch                                          ; busy while Claude writes it: try next time
        return false
    if st.stamps.Has(file) && st.stamps[file] = t
        return false
    st.stamps[file] := t
    return true
}

; ============================================================================================
;  Chat history
; ============================================================================================
LoadHistory() {
    try st.histText := FileRead(F.hist)
    ShowHistory()
}

AddHist(who, text) {
    ts := S["Timestamps"] ? "[" FormatTime(, "HH:mm") "] " : ""
    mark := who = "You" ? "» " : who = "Note" ? "  · " : ""
    was := Trim(st.histText, " `n`r")
    new := (st.histText = "" ? "" : "`n") mark ts who ": " text "`n"
    st.histText .= new
    cut := TrimHist()
    try {
        if (cut || was = "" || !FileExist(F.hist))
            SafeWrite(F.hist, st.histText)
        else
            FileAppend new, F.hist, "UTF-8"
    }
    if (cut || was = "" || !st.HasOwnProp("chat"))
        ShowHistory()
    else {                                         ; only the new message is drawn: quick however long the chat is
        DrawEnd(new), st.livePos := 0
        SendMessage 0xB, 1, 0, hist
        DllCall("InvalidateRect", "Ptr", hist.Hwnd, "Ptr", 0, "Int", 0)
    }
}

; Old messages go once the chat is a quarter over Settings > Chat > lines to keep (not at every message, that would
; mean a full redraw each time). The cut is always at the start of a message, never inside a macro.
TrimHist() {
    h := st.histText, keep := S["KeepLines"] + 0
    StrReplace(h, "`n", "`n", , &n)
    if (n <= keep * 1.25)
        return false
    p := InStr(h, "`n", , , -keep) + 1
    q := RegExMatch(h, "m)^(?:» |  · )?(?:\[\d\d:\d\d\] )?(?:You|Claude|FCO|Note|Guide): ", , p)
    st.histText := SubStr(h, q ? q : p)
    return true
}

; The chat is drawn as rich text: bold colored names, dim timestamps, roomy spacing,
; code/macro blocks in a monospace font on a darker strip, clickable links.
ShowHistory() {
    if !st.HasOwnProp("chat")
        return
    st.livePos := 0
    SetRtf(ChatRtf(Trim(st.histText, " `n`r") = "" ? EmptyChat() : st.histText), 0)
    SendMessage 0x115, 7, 0, hist                  ; scroll to the newest message
}

EmptyChat() {                                      ; a first look that shows what FCO can do: tap a line to try it
    p := BotProf(), cls := p.Get("class", ""), lv := p.Get("level", "")
    out := "§h|" (p.Get("name", "") != "" ? "What do you need, " p["name"] "?" : "What do you need?")
        . "`n§s|" (cls != "" ? "Answers fit your level " lv " " cls ". " : "") "Tap one to try it."
    ; icon | question | who answers it
    out .= GdCall("GdHasGear") ? "`n§c|E74A|What should I upgrade first?|instant`n§c|E945|What enchants fit my boots?|instant"
        : "`n§c|E707|Where is the flight master in Feralas?|instant`n§c|E945|What does Bloodthirst do?|instant"
    out .= "`n§c|E721|Who drops The Rockpounder?|instant"
    out .= "`n§c|E943|" (cls != "" ? "Write me a good " StrLower(cls) " macro" : "Write me a good opener macro") "|Claude"
    return out "`n§s|Instant = from FCO's own game data, free."
}
EmptyLine(line, tw, fs2) {                         ; one line of that first screen as rich text
    q := StrSplit(line, "|")
    switch q[1] {
        case "§h": return "\pard\sb60\sa0\b\cf2\fs" (fs2 + 5) " " RtfEsc(q[2]) "\b0\cf1\fs" fs2 "\par "
        case "§s": return "\pard\sb40\sa90\cf4\f3\fs" (fs2 - 4) " " RtfEsc(q[2]) "\f0\cf1\fs" fs2 "\par "
    }
    b := "\brdrs\brdrw10\brdrcf15", mid := tw - 1050
    return "\trowd\trgaph160\trleft60\clvertalc\clbrdrl" b "\clbrdrt" b "\clbrdrb" b "\cellx" mid "\clvertalc\clbrdrr" b "\clbrdrt" b "\clbrdrb" b "\cellx" tw
        . "\pard\intbl\ql\sb50\sa50\f2\cf2\fs" (fs2 - 1) " \u" (Integer("0x" q[2]) - 65536) "?\f0\fs" (fs2 - 1) "   "
        . '{\field{\*\fldinst{HYPERLINK "fco:act:try:' BotEnc(q[3]) '"}}{\fldrslt{\cf1 ' RtfEsc(q[3]) "}}}\cell"
        . "\pard\intbl\qr\sb50\sa50\f3\cf" (q[4] = "Claude" ? 3 : 13) "\fs" (fs2 - 5) " " q[4] "\f0\cf1\cell\row\pard\sb0\sa0\fs8\par\fs" fs2 " "
}

SetRtf(rtf, how) {                                 ; how: 0 = replace the whole chat, 2 = replace the selection
    buf := Buffer(StrPut(rtf, "CP0")), StrPut(rtf, buf, "CP0")
    stx := Buffer(8, 0), NumPut("UInt", how, stx)
    SendMessage 0x461, stx.Ptr, buf.Ptr, hist      ; EM_SETTEXTEX
}

; Claude's words while it writes them (live.txt, from the live connection). Only the end of the chat is
; redrawn, so it stays smooth however long the chat is. The finished answer replaces it through reply.txt.
CheckLive() {
    static last := ""
    if (!st.waiting || !FileExist(F.live)) {
        last := ""
        return
    }
    try txt := FileRead(F.live, "UTF-8")
    catch
        return
    if (txt = last && st.livePos || Trim(txt, " `r`n") = "")
        return
    last := txt
    txt := RegExReplace(txt, "s)\s*\[(mark|spot|note)\b[^\]]*(\]|$)")          ; tags are for FCO, not for reading
    if !st.livePos {
        st.livePos := ChatEnd(), st.livePar := LastLineEmpty() ? 1 : 2, st.liveBoxes := st.codeBlocks.Length
        st.liveTs := S["Timestamps"] ? "[" FormatTime(, "HH:mm") "] " : ""
    }
    DrawEnd(st.liveTs "Claude: " txt " ▌")
    SendMessage 0xB, 1, 0, hist
    DllCall("InvalidateRect", "Ptr", hist.Hwnd, "Ptr", 0, "Int", 0)
}
ChatEnd() {
    sel := Buffer(8), NumPut("Int", -1, "Int", -1, sel)
    SendMessage(0x437, 0, sel.Ptr, hist), SendMessage(0x434, 0, sel.Ptr, hist)      ; EM_EXSETSEL, EM_EXGETSEL
    return Max(1, NumGet(sel, 0, "Int"))
}
LastLineEmpty() => SendMessage(0xC1, ChatEnd(), 0, hist) = 0       ; EM_LINELENGTH
; Draws text at the end of the chat, in place of the half-written answer if there is one.
; Leaves drawing switched off (no flicker): the caller switches it on again.
DrawEnd(text) {
    SendMessage 0xB, 0, 0, hist                    ; WM_SETREDRAW off
    if st.livePos
        while (st.codeBlocks.Length > st.liveBoxes)
            st.codeBlocks.Pop()
    how := st.livePos ? st.livePar : LastLineEmpty() ? 1 : 2
    sel := Buffer(8), NumPut("Int", st.livePos ? st.livePos : ChatEnd(), "Int", -1, sel)
    SendMessage(0x437, 0, sel.Ptr, hist)
    SetRtf(rtf := ChatRtf(text, how), 2)
    if (SubStr(rtf, -6) = "\par }") {              ; that leaves an empty line at the end: take it away, but keep the spacing of the line before it
        e := ChatEnd(), pf := Buffer(188, 0), NumPut("UInt", 188, pf)                  ; PARAFORMAT2
        NumPut("Int", e - 1, "Int", e - 1, sel), SendMessage(0x437, 0, sel.Ptr, hist), SendMessage(0x43D, 0, pf.Ptr, hist)
        NumPut("Int", e - 1, "Int", e, sel), SendMessage(0x437, 0, sel.Ptr, hist), SendMessage(0xC2, 0, StrPtr(""), hist)
        ChatEnd(), SendMessage(0x447, 0, pf.Ptr, hist)
    }
    SendMessage 0x115, 7, 0, hist                  ; scroll to the newest message
}

ChatRtf(chatText, adding := false) {
    c := st.chat, fs2 := c.size * 2
    ; colors: 1 text, 2 gold, 3 Claude, 4 dim, 5 code, 6 box, 7 bright gold, 8 box border,
    ;         9 box header, 10 macro [conditions], 11 macro #directive, 12 macro text, 13 gain, 14 loss, 15 card border
    rtf := "{\rtf1\ansi\deff0{\fonttbl{\f0 " RtfEsc(c.font) ";}{\f1 Consolas;}{\f2 " ICONF ";}{\f3 Segoe UI;}}{\colortbl `;"
        . RtfCol(c.color) RtfCol(GOLD) RtfCol("E8926A") RtfCol(Mix(c.color, c.bg, 0.56)) RtfCol("A6D8FF") RtfCol(Mix("000000", c.bg, 0.55)) RtfCol("FFD866")
        . RtfCol(Mix(GOLD, c.bg, 0.30)) RtfCol(Mix(GOLD, Mix("000000", c.bg, 0.3), 0.10)) RtfCol("7FC8C0") RtfCol("C9A0FF") RtfCol("ECECEC") RtfCol("7BD88F") RtfCol("F2857A") RtfCol(Mix("FFFFFF", c.bg, 0.17)) "}"
        . "\f0\fs" fs2 "\cf1 " (adding = 2 ? "\par " : "")      ; 2 = the line above isn't empty, so start a new one
    ; Every ``` block is drawn as a "Copy window": a header strip with that label and a Copy link on the
    ; right, then the text (macros in editor colors), thin gold border.
    ; The Copy link's hidden address is fco:copy:N, so a click copies exactly block N (CopyBlock).
    hist.GetPos(, , &hw)
    tw := Max(1500, Round((hw - 2 * Round(8 * ScaleF()) - 10) * 1440 / A_ScreenDPI))   ; card width in twips
    half := tw * 3 // 5
    brd := "\brdrs\brdrw10\brdrcf8"
    Cell(bg, l, r, t, b, x) => (bg ? "\clcbpat" bg : "") (l ? "\clbrdrl" brd : "") (r ? "\clbrdrr" brd : "") (t ? "\clbrdrt" brd : "") (b ? "\clbrdrb" brd : "") "\cellx" x
    CardRow(last := false) => "\trowd\trgaph200\trleft60" Cell(0, 1, 1, 0, last, tw)   ; no shading: Windows' rich text turns text in shaded cells white
    if !adding
        st.codeBlocks := []
    code := false, card := false, cur := [], top := !adding      ; top = nothing drawn yet
    lines := StrSplit(RegExReplace(StrReplace(chatText, "`r"), "m)^((?:\[\d\d:\d\d\] )?(?:Claude|FCO):) ?(``````)", "$1`n$2"), "`n")
    for li, line in lines {
        if RegExMatch(line, "i)^\s*``````\s*(\w*)\s*(.*)$", &fm) {
            if !code {
                code := true, cur := [], first := true, card := true
                if card {
                    rtf .= "\pard\sb100\sa0\fs4\par "
                        . "\trowd\trgaph200\trleft60" Cell(9, 1, 0, 1, 1, half) Cell(9, 0, 1, 1, 1, tw)
                        . "\pard\intbl\ql\sb50\sa50\f3\fs" (fs2 - 3) "\b\cf7\expndtw10 Copy window\expndtw0\b0\f0\cell"
                        . "\pard\intbl\qr\sb50\sa50\f3\fs" (fs2 - 5) '{\field{\*\fldinst{HYPERLINK "fco:copy:' (st.codeBlocks.Length + 1)
                        . '"}}{\fldrslt{\cf7\f2 \u-5944?\f3  Copy}}}\f0\cf1\fs' fs2 "\cell\row "
                }
            } else {
                code := false
                if card {                          ; the card ends: bottom padding + border
                    st.codeBlocks.Push(Join(cur))
                    rtf .= CardRow(true) "\pard\intbl\sb0\sa0\fs8 \cell\row \pard\fs" fs2 " "
                }
            }
            continue
        }
        if (code && RegExMatch(line, "^(?:» |  · )?\[\d\d:\d\d\] (?:You|Claude|FCO|Note|Guide): ")) {      ; a macro box that was never closed ends with its message
            code := false, st.codeBlocks.Push(Join(cur))
            rtf .= CardRow(true) "\pard\intbl\sb0\sa0\fs8 \cell\row \pard\fs" fs2 " "
        }
        if code {
            cur.Push(line)
            if card
                rtf .= CardRow() "\pard\intbl\ql" (first ? "\sb110" : "\sb10") "\sa10\f1\fs" (fs2 - 1) " " CodeLine(line) "\f0\fs" fs2 "\cf1\cell\row "
            else
                rtf .= "\pard\li200\sb0\sa0\f1\fs" (fs2 - 2) "\cf5\highlight6  " RtfEsc(line) " \highlight0\f0\fs" fs2 "\cf1\par "
            first := false
            continue
        }
        if (Trim(line) = "")
            continue
        if (SubStr(line, 1, 1) = "§" && RegExMatch(line, "^§[hsc]\|")) {
            rtf .= EmptyLine(line, tw, fs2)
            continue
        }
        if RegExMatch(line, "^(?:» |\s+· )?(\[\d\d:\d\d\] )?(You|Claude|FCO|Note|Guide): ?(.*)$", &m) {
            col := m[2] = "You" ? 2 : m[2] = "Claude" ? 3 : m[2] = "FCO" ? 10 : 4
            ts := m[1] != "" ? "\cf4\fs" (fs2 - 4) " " RtfEsc(Trim(m[1], "[] ")) "  \fs" fs2 : ""
            body := m[2] = "Note" ? "\i\cf4 " RtfEsc(m[3]) "\i0" : "\cf1 " (m[2] = "You" ? Md(RtfEsc(m[3])) : HlLink(Md(RtfEsc(m[3]))))
            rtf .= "\pard\sb" Round(c.size * (top ? 4 : m[2] = "You" ? 24 : 9)) "\sa0\sl276\slmult1 " ts "\b\cf" col " " m[2] "\b0   " body "\cf1\par ", top := false
        } else if RegExMatch(line, "^\s*[-•*]\s+(.*)$", &bm)                ; bullet
            rtf .= "\pard\li340\fi-200\sb30\sa0\sl276\slmult1\b\cf3 \u8226?\b0\cf1   " HlLink(Md(RtfEsc(bm[1]))) "\par "
        else if RegExMatch(line, "^\s*(\d+)[.)]\s+(.*)$", &nm)             ; numbered step
            rtf .= "\pard\li340\fi-260\sb50\sa0\sl276\slmult1\b\cf3 " nm[1] ".\b0\cf1  " HlLink(Md(RtfEsc(nm[2]))) "\par "
        else if RegExMatch(line, "^[^:]{2,48}:$")                          ; short heading
            rtf .= "\pard\sb100\sa0\sl276\slmult1\b\cf7 " RtfEsc(line) "\b0\cf1\par "
        else
            rtf .= "\pard\sb40\sa0\sl276\slmult1\cf1 " HlLink(Md(RtfEsc(line))) "\par "
    }
    if code && card                                ; an unfinished macro (no closing ```) still gets its bottom edge
        st.codeBlocks.Push(Join(cur)), rtf .= CardRow(true) "\pard\intbl\sb0\sa0\fs8 \cell\row \pard "
    rtf .= "}"
    return rtf
}

ChatWordClick(wParam, lParam, msg, hwnd) {         ; the chat box: did the click land on the "highlighter" link?
    if (hwnd != hist.Hwnd)
        return
    pt := Buffer(8), NumPut("Int", lParam << 48 >> 48, "Int", lParam << 32 >> 48, pt)
    idx := SendMessage(0xD7, 0, pt.Ptr, hist)      ; EM_CHARFROMPOS
    a := Max(0, idx - 12), b := idx + 12
    txt := Buffer((b - a + 2) * 2, 0), tr := Buffer(16, 0)
    NumPut("Int", a, "Int", b, tr), NumPut("Ptr", txt.Ptr, tr, 8)
    SendMessage 0x44B, 0, tr.Ptr, hist             ; EM_GETTEXTRANGE
    s := StrGet(txt), rel := idx - a + 1, pos := 1
    while (pos := RegExMatch(s, "i)highlighter", &m, pos)) {
        if (rel >= m.Pos && rel <= m.Pos + m.Len) {
            cr := Buffer(8), NumPut("Int", idx, "Int", idx + 1, cr)
            SendMessage 0x437, 0, cr.Ptr, hist     ; EM_EXSETSEL: look at that letter
            cf := Buffer(116, 0), NumPut("UInt", 116, cf), NumPut("UInt", 0x20, cf, 4)
            SendMessage 0x43A, 1, cf.Ptr, hist     ; EM_GETCHARFORMAT: is it a link?
            NumPut("Int", -1, "Int", -1, cr), SendMessage(0x437, 0, cr.Ptr, hist)
            if (NumGet(cf, 8, "UInt") & 0x20)
                SetTimer () => Highlighter(true), -30
            return
        }
        pos := m.Pos + m.Len
    }
}

; One line of a code card, colored like a code editor for WoW macros:
; #showtooltip = violet, /cast = gold, [conditions] = teal, spell names = bright white.
CodeLine(line) {
    if (line = "")
        return "\~"
    if RegExMatch(line, "^(\s*)(#\S+)(.*)$", &m)
        return RtfEsc(m[1]) "\cf11 " RtfEsc(m[2]) "\cf12 " RtfEsc(m[3])
    if !RegExMatch(line, "^(\s*)(/\S+)(.*)$", &m)
        return "\cf5 " RtfEsc(line)
    out := RtfEsc(m[1]) "\b\cf7 " RtfEsc(m[2]) "\b0\cf12 "
    rest := m[3], pos := 1
    while RegExMatch(rest, "\[[^\]]*\]", &c2, pos) {
        out .= RtfEsc(SubStr(rest, pos, c2.Pos - pos)) "\cf10 " RtfEsc(c2[0]) "\cf12 "
        pos := c2.Pos + c2.Len
    }
    return out RtfEsc(SubStr(rest, pos))
}

HlLink(s) {                                        ; "highlighter" in Claude's answer = a link that opens the highlighter
    return ActLinks(RegExReplace(s, "i)\bhighlighter\b", '{\field{\*\fldinst{HYPERLINK "fco:highlight"}}{\fldrslt{\ul\b $0\b0\ulnone}}}'))
}

Md(s) {                                            ; **bold** = gold bold, `code` = code font
    ; gear changes: gains green, losses red, and a number never gets torn from its sign or its name
    if RegExMatch(s, "\\u8722\?\d|gives: |Compared with your |\. (?:Drops from|Quest reward|Usually about|Sold by|Crafted by) ")
        s := RegExReplace(RegExReplace(s, "\\u8722\?(\d[\d.]*%?) ", "{\cf14 \_$1}\~"), "\+(\d[\d.]*%?) ", "{\cf13 +\u8288?$1}\~")
    s := RegExReplace(s, "\*\*(.+?)\*\*", "\b\cf7 $1\cf1\b0 ")
    return RegExReplace(s, "``([^``]+)``", "\f1\cf5 $1\f0\cf1 ")
}

RtfEsc(s) {
    s := StrReplace(StrReplace(StrReplace(s, "\", "\\"), "{", "\{"), "}", "\}")
    out := ""
    Loop Parse s {
        n := Ord(A_LoopField)
        out .= n < 128 ? A_LoopField : "\u" (n > 32767 ? n - 65536 : n) "?"
    }
    return out
}
RtfCol(hex) => "\red" Integer("0x" SubStr(hex, 1, 2)) "\green" Integer("0x" SubStr(hex, 3, 2)) "\blue" Integer("0x" SubStr(hex, 5, 2)) ";"
Mix(a, b, f) {                                     ; blend two RRGGBB colors (f = share of a)
    out := ""
    loop 3 {
        x := Integer("0x" SubStr(a, A_Index * 2 - 1, 2)), y := Integer("0x" SubStr(b, A_Index * 2 - 1, 2))
        out .= Format("{:02X}", Round(x * f + y * (1 - f)))
    }
    return out
}
Lt(c, f) => 0xFF000000 | (Min(255, Round(((c >> 16) & 255) * f + 12)) << 16) | (Min(255, Round(((c >> 8) & 255) * f + 12)) << 8) | Min(255, Round((c & 255) * f + 12))

ChatPad(px) {                                      ; breathing room inside the chat box
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", hist.Hwnd, "Ptr", rc)
    NumPut("Int", px, "Int", px // 2 + 2, "Int", NumGet(rc, 8, "Int") - px, "Int", NumGet(rc, 12, "Int") - 2, rc)
    SendMessage 0xB3, 0, rc.Ptr, hist              ; EM_SETRECT
}

ChatLink(wp, lp, *) {                              ; click a link in the chat = open it
    if (NumGet(lp, 0, "Ptr") != hist.Hwnd || NumGet(lp, A_PtrSize * 2, "UInt") != 0x070B)
        return
    o := A_PtrSize * 3
    if (NumGet(lp, o, "UInt") != 0x202)            ; only on mouse-up
        return
    ; Windows packs this structure to 4 bytes: message (4), wParam, lParam, then where the link starts and ends
    a := NumGet(lp, o + 4 + A_PtrSize * 2, "Int"), b := NumGet(lp, o + 8 + A_PtrSize * 2, "Int")
    if (a < 0 || b <= a)                           ; links inside a table can report an odd range
        a := Max(0, a), b := a + 80
    txt := Buffer((b - a + 2) * 2, 0), tr := Buffer(16, 0)
    NumPut("Int", a, "Int", b, tr), NumPut("Ptr", txt.Ptr, tr, 8)
    SendMessage 0x44B, 0, tr.Ptr, hist             ; EM_GETTEXTRANGE
    if RegExMatch(StrGet(txt), "i)^(https?://|www\.)\S+", &um) {       ; a web address: open it in the browser
        u := RTrim(um[0], ".,;:!?)>]'`"")
        try OpenUrl(InStr(u, "www.") = 1 ? "https://" u : u)
        catch
            Tip("Couldn't open your browser for that link.")
        return
    }
    if RegExMatch(StrGet(txt), "fco:act:([A-Za-z0-9%:_.\-]+)", &am)    ; a helper link ("Ask Claude anyway", ...)
        return BotAction(am[1])
    if ((act := BotLinkAt(a)) != "")
        return BotAction(act)
    if RegExMatch(StrGet(txt), "i)fco:highlight|highlighter")   ; handled by ChatWordClick
        return
    if InStr(StrGet(txt), "fco:copy") || InStr(StrGet(txt), Chr(0xE8C8))   ; a code box's Copy link
        return CopyBlock(a)
}

; The Copy link at chat position a: which box? Its hidden address (fco:copy:N) sits just before or at a.
CopyBlock(a) {
    b := Max(a, 0) + 40
    all := Buffer((b + 2) * 2, 0), tr := Buffer(16, 0)
    NumPut("Int", 0, "Int", b, tr), NumPut("Ptr", all.Ptr, tr, 8)
    SendMessage 0x44B, 0, tr.Ptr, hist             ; EM_GETTEXTRANGE
    s := StrGet(all), n := 0, pos := 1
    while (pos := RegExMatch(s, "fco:copy:(\d+)", &m, pos)) {
        if (m.Pos - 1 > a + 2)
            break
        n := m[1] + 0, pos += m.Len
    }
    if !(n && st.HasOwnProp("codeBlocks") && n <= st.codeBlocks.Length)
        return Tip("Couldn't find that code box. Right-click FCO > Copy Claude's last answer instead.")
    A_Clipboard := RTrim(st.codeBlocks[n], "`r`n ")
    Tip("Copied! Paste it with Ctrl+V.")
}

; Icons light up under the mouse; the bottom buttons also get a glowing face.
HoverStyle(h, on) {
    if !TIPCTL.Has(h)
        return
    for c in HOVGRP.Has(h) ? HOVGRP[h] : [TIPCTL[h]]
        try {                                      ; only the button itself repaints: no blinking
            c.SetFont("c" (on ? GOLD : RestCol(c)))
            if TILES.Has(h)
                c.Opt(on ? "Background" TileCol(TILES[h]) : "BackgroundTrans")
            c.Redraw()
        }
}
RestCol(c) => c.HasOwnProp("uOff") ? c.uOff : c = bAdmin ? "FFA726" : c = bWatch ? WatchCol() : c = bSend ? "FFFFFF" : SoftCol()
TileCol(kind) => kind = "bar" ? Mix("FFFFFF", Mix(Hex6(Th().acc1), Hex6(Th().acc2), 0.45), 0.14) : Mix("FFFFFF", Hex6(Th().bg2), 0.11)
; Cuts a control to soft corners (top / bottom = only that half, so an icon and its name form one tile).
SoftTile(ctl, half := "") {
    static was := Map()
    ctl.GetPos(, , &cw, &ch), d := Round(10 * ScaleF())
    if (was.Get(ctl.Hwnd, "") = cw "x" ch "x" d)   ; same size: already cut
        return
    was[ctl.Hwnd] := cw "x" ch "x" d
    rgn := DllCall("CreateRoundRectRgn", "Int", 0, "Int", half = "bottom" ? -d : 0, "Int", cw + 1, "Int", (half = "top" ? ch + d : ch) + 1, "Int", d, "Int", d, "Ptr")
    DllCall("SetWindowRgn", "Ptr", ctl.Hwnd, "Ptr", rgn, "Int", 0)
}

; Fades the panel back while you play; full strength when the mouse is on it, while typing, or on a new reply.
FadeTick() {
    if !st.shown || !st.HasOwnProp("opFull")
        return
    MouseGetPos ,, &w
    lib := st.lib ? st.lib.Hwnd : -1
    active := !S["FadeIdle"] || st.typing || st.unread || st.menuOpen || st.settings || st.pal || w = g.Hwnd || w = lib
    target := active ? st.opFull : Round(st.opFull * 0.72)
    if (st.alpha = target)
        return
    st.alpha := target > st.alpha ? Min(target, st.alpha + 45) : Max(target, st.alpha - 10)
    WinSetTransparent(st.alpha, g)
}

ClearHistory() {
    st.histText := ""
    try FileDelete F.hist
    ShowHistory()
    Tip("Chat history cleared.")
}

; The "Clear chat" link under the chat box: clears at once; for 8 seconds it turns into "Undo".
ClearChatBtn() {
    if st.HasOwnProp("undoHist") && st.undoHist != "" {           ; Undo
        st.histText := st.undoHist, st.undoHist := ""
        try FileDelete F.hist
        FileAppend st.histText, F.hist, "UTF-8"
        ShowHistory(), ClearBtnReset()
        return Tip("Chat restored.")
    }
    if (Trim(st.histText, " `r`n") = "")
        return Tip("The chat is already empty.")
    st.undoHist := st.histText
    try FileCopy F.hist, F.hist ".cleared", true                ; a copy stays in the FCO folder too
    st.histText := ""
    try FileDelete F.hist
    ShowHistory()
    Tip("Chat cleared. ⋯ > Undo clear chat brings it back.")
    SetTimer ClearBtnReset, -60000
}

ClearBtnReset() {
    st.undoHist := ""
}

; ============================================================================================
;  Look: fonts, sizes, frame art
; ============================================================================================
SoftCol() => Mix(PARCH, "808080", 0.8)             ; icons at rest: calm, gold only under the mouse
ScaleF() => Map("Small", 0.9, "Normal", 1.0, "Large", 1.2)[S["Scale"]]

; Rebuilds the panel's look while its painting is on hold, then shows the finished result in one go
; (otherwise every font change and the new frame art paint one by one: the panel blinks and text vanishes).
ApplyLook() {
    Frozen(g, ApplyLookNow)
    ShowHistory()
}

; Runs fn while the window doesn't paint, then paints it once, complete. Only for a window already on screen.
; (LockWindowUpdate, not WM_SETREDRAW: that one briefly takes a see-through window off the screen.)
Frozen(gw, fn) {
    vis := DllCall("IsWindowVisible", "Ptr", gw.Hwnd)
    locked := vis && DllCall("LockWindowUpdate", "Ptr", gw.Hwnd)
    st.frozen := vis
    try fn()
    finally {
        st.frozen := false
        if locked
            DllCall("LockWindowUpdate", "Ptr", 0)  ; on again, then one complete repaint
        if vis
            DllCall("RedrawWindow", "Ptr", gw.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x585)
    }
}

ApplyLookNow() {
    global GOLD, PARCH, INSET, TFONT
    T := Th(), GOLD := T.gold, PARCH := T.text, INSET := T.inset, TFONT := T.font
    sc := ScaleF()
    if S["Universal"]                              ; easy-reading text, whatever the theme
        fnt := S["UniFont"], fs := Round(S["UniSize"] * sc), fc := S["UniColor"], fb := S["UniBg"]
    else
        fnt := TFONT, fs := Round(S["FontSize"] * sc), fc := PARCH, fb := INSET
    ttl.SetFont("s" Round(9 * sc) " bold c" GOLD, TFONT)
    verTxt.SetFont("s" Round(7 * sc) " norm c" Mix(GOLD, "000000", 0.55), "Segoe UI")
    gem.SetFont("s" Round(10 * sc) " bold", "Segoe UI Symbol")
    for c in [bHelp, bProf, bSet, bLock, bPower, bHide, bAdmin, bMore]
        c.SetFont("s" Round(10 * sc) " norm q4 c" SoftCol(), ICONF)
    if (bDiscord.Type = "Text")
        bDiscord.SetFont("s" Round(10 * sc) " norm q4 c" GOLD, ICONF)
    bAdmin.SetFont("cFFA726")                          ; the not-admin warning stays amber
    statusTxt.SetFont("s" Round(8 * sc) " norm c" Mix(SoftCol(), Hex6(T.bg1), 0.75), "Segoe UI")
    connTxt.SetFont("s" Round(8 * sc) " norm", "Segoe UI Semibold")
    profTxt.SetFont("s" Round(8 * sc) " norm c" SoftCol(), "Segoe UI")
    bClearI.SetFont("s" Round(8 * sc) " norm c" Mix(GOLD, "000000", 0.75), ICONF)
    bClear.SetFont("s" Round(8 * sc) " norm c" Mix(GOLD, "000000", 0.75), TFONT)
    st.chat := {font: fnt, size: fs, color: fc, bg: fb}
    SendMessage 0x443, 0, Swap(fb), hist               ; EM_SETBKGNDCOLOR
    inp.SetFont("s" fs " norm c" fc, fnt), inp.Opt("Background" fb)
    for c in [bSend, bCap, bFocus, bWatch, bShow, bLib, bSnap, bQuick]
        c.SetFont("s" Round((c = bSend ? 11 : 12) * sc) " norm q4 c" (c = bSend ? "FFFFFF" : SoftCol()), ICONF)
    st.lblSize := 0                                ; Layout picks the size that fits
    for c in ROWLBL
        c.uOff := Mix(SoftCol(), Hex6(T.bg2), 0.75), c.SetFont("s" Round(7 * sc) " norm c" c.uOff, "Segoe UI")
    Rounded(g)
    bWatch.SetFont("c" WatchCol())                 ; the video highlighter has its own color
    op := S["Opacity"] + 0
    st.opFull := Round(Min(op, 100) * 2.55), st.alpha := st.opFull
    WinSetTransparent(st.alpha, g)
    st.connT := ""
    Layout()
    UpdateConn()
}

Layout() {
    sc := ScaleF()
    Z(n) => Round(n * sc)
    W := st.cw ? Max(MinPanelW(), st.cw) : Max(MinPanelW(), Z(S["PanelWidth"])), pad := Z(12), tH := Z(34)
    gem.Move(Z(10), Z(7), Z(16), Z(20))
    tw := Max(TextWidth("Forever Claude Overlay", Round(9 * sc), TFONT, true), TextWidth("✦ New reply from Claude", Round(9 * sc), TFONT, true)) + 4
    ttl.Move(Z(30), Z(7), tw, Z(20))
    for c in [bPower, bLock, bHelp, verTxt, bClear, bClearI]         ; these live in the ⋯ menu now
        c.Visible := false
    bDiscord.Visible := S["Discord1Link"] != "" || S["Discord2Link"] != "", bAdmin.Visible := !A_IsAdmin
    bx := W - Z(6)
    for c in [bHide, bMore, bSet, bProf, bDiscord, bAdmin] {
        if (c = bDiscord && !(S["Discord1Link"] != "" || S["Discord2Link"] != "") || c = bAdmin && A_IsAdmin)
            continue
        bx -= Z(26)
        if (c = bDiscord && c.Type = "Pic")
            c.Move(bx + Z(5), Z(9), Z(16), Z(16))
        else
            c.Move(bx, Z(5), Z(25), Z(24)), SoftTile(c)
    }
    boxes := [], buttons := []
    if st.collapsed {
        H := tH + Z(4)
        for c in BODY
            c.Visible := false
    } else {
        y := tH + Z(7), cw := Z(100), pw := Z(130)
        connTxt.Move(pad, y, cw, Z(18))                     ; one quiet line: connection, what's going on, character
        statusTxt.Move(pad + cw + Z(4), y, W - 2 * pad - cw - pw - Z(10), Z(18))
        profTxt.Move(W - pad - pw, y, pw, Z(18))
        y += Z(24)
        ih := Z(36), rh := Z(42), tail := Z(8) + ih + Z(6) + rh + Z(6)
        hh := st.ch ? Max(Z(90), st.ch - y - tail) : Z(S["HistNormal"])
        boxes.Push([pad, y, W - 2 * pad, hh])
        hist.Move(pad + 3, y + 3, W - 2 * pad - 6, hh - 6)
        ChatPad(Z(8))
        y += hh + Z(8)
        boxes.Push([pad, y, W - 2 * pad, ih])               ; the message box, with Send inside it
        fh := Round((S["Universal"] ? S["UniSize"] : S["FontSize"]) * sc * A_ScreenDPI / 72 * 1.36)
        inp.Move(pad + Z(11), y + (ih - fh) // 2, W - 2 * pad - Z(60), fh)
        buttons.Push([W - pad - Z(40), y + Z(4), Z(36), ih - 2 * Z(4), "main"])
        bSend.Move(W - pad - Z(40), y + Z(4), Z(36), ih - 2 * Z(4))
        y += ih + Z(6)
        bw := (W - 2 * pad) // ROW.Length, gap := Z(1)
        static need := Map()                                ; the widest name at this scale
        if !need.Has(sc)
            need[sc] := TextWidth("Snap + ask", 8 * sc, "Segoe UI")
        lblSize := Round((need[sc] <= bw - 2 * gap ? 8 : 7) * sc)
        if (!st.HasOwnProp("lblSize") || st.lblSize != lblSize) {
            st.lblSize := lblSize
            for c in ROWLBL
                c.SetFont("s" lblSize)
        }
        for i, c in ROW {
            bxx := pad + (i - 1) * bw + gap
            c.Move(bxx, y, bw - 2 * gap, Z(24)), ROWLBL[i].Move(bxx, y + Z(24), bw - 2 * gap, Z(17))
            SoftTile(c, "top"), SoftTile(ROWLBL[i], "bottom")
        }
        H := y + rh + Z(6)
        for c in BODY
            c.Visible := true
    }
    bg.Move(0, 0, W, H)
    st.frame := {W: W, H: H, tH: tH, boxes: boxes, buttons: buttons}, st.hov := 0
    bg.Value := "HBITMAP:" DrawFrame(W, H, tH, boxes, buttons, FrameT())
    bg.Move(0, 0, W, H)
    st.W := W, st.H := H
    if (st.shown && !st.frozen) {
        g.Show("NoActivate w" W " h" H)
        KeepOnScreen()
    } else
        g.Move(, , W, H)
    DllCall("RedrawWindow", "Ptr", g.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x485)
}

KeepOnScreen() {
    g.GetPos(&px, &py, &pw, &ph)
    nx := Max(0, Min(px, A_ScreenWidth - pw)), ny := Max(0, Min(py, A_ScreenHeight - ph))
    if (nx != px || ny != py)
        g.Move(nx, ny)
}

ToggleFold() {
    st.collapsed := !st.collapsed
    if !st.collapsed
        SetUnread(false)
    Layout()
}

; Size lock (title bar), one click steps through: locked -> unlocked free form -> unlocked fixed shape -> locked.
CycleSizeMode() {
    if st.sizeLock
        st.sizeLock := 0, st.ratioFixed := 0
    else if !st.ratioFixed
        st.ratioFixed := 1
    else
        st.sizeLock := 1
    IniWrite st.sizeLock, F.pos, "pos", "lock"
    IniWrite st.ratioFixed, F.pos, "pos", "ratio"
    Tip(st.sizeLock ? "Size locked." : st.ratioFixed ? "Unlocked, fixed shape: drag an edge, keeps the proportions." : "Unlocked, free form: drag the right or bottom edge.")
    Layout()
}

ToggleSizeLock() {
    st.sizeLock := !st.sizeLock
    IniWrite st.sizeLock, F.pos, "pos", "lock"
    Tip(st.sizeLock ? "Size locked." : "Unlocked: drag the right or bottom edge to resize, then click the lock.")
    Layout()
}

ToggleRatio() {
    st.ratioFixed := !st.ratioFixed
    IniWrite st.ratioFixed, F.pos, "pos", "ratio"
    Tip(st.ratioFixed ? "Fixed shape: resizing keeps the same proportions." : "Free form: width and height change separately.")
    Layout()
}

EdgeAt(&edge) {                                    ; which resize edge the mouse is on (unlocked only)
    edge := ""
    if (st.sizeLock || st.collapsed || !st.shown)
        return false
    CoordMode "Mouse", "Screen"
    MouseGetPos &mx, &my
    g.GetPos(&gx, &gy, &gw, &gh)
    e := ScaleF() * 9
    r := mx >= gx + gw - e && mx < gx + gw + 2 && my >= gy && my < gy + gh
    b := my >= gy + gh - e && my < gy + gh + 2 && mx >= gx && mx < gx + gw
    edge := (r ? "R" : "") (b ? "B" : "")
    return edge != ""
}

EdgeCursor(wParam, lParam, msg, hwnd) {            ; WM_SETCURSOR: resize arrows on the edges
    if (st.HasOwnProp("hlCover") && st.hlCover && hwnd = st.hlCover) {   ; highlighter mode: pen cursor
        DllCall("SetCursor", "Ptr", PenCursor())
        return true
    }
    if (DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != g.Hwnd) || !EdgeAt(&edge)
        return
    DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", edge = "RB" ? 32642 : edge = "R" ? 32644 : 32645, "Ptr"))
    return true
}

ResizeDrag(edge) {
    CoordMode "Mouse", "Screen"
    MouseGetPos &sx, &sy
    g.GetPos(, , &w0, &h0)
    ratio := h0 / w0, minW := MinPanelW(), minH := Round(275 * ScaleF())   ; never so small that text gets cut off
    lw := w0, lh := h0
    cur := edge = "RB" ? 32642 : edge = "R" ? 32644 : 32645
    while GetKeyState("LButton", "P") {
        DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", cur, "Ptr"))
        MouseGetPos &mx, &my
        nw := InStr(edge, "R") ? w0 + mx - sx : w0
        nh := InStr(edge, "B") ? h0 + my - sy : h0
        if st.ratioFixed {                         ; keep the shape: follow whichever side moved more
            if (edge = "B")
                nw := nh / ratio
            else if (edge = "R" || Abs(mx - sx) * ratio >= Abs(my - sy))
                nh := nw * ratio
            else
                nw := nh / ratio
        }
        nw := Round(Max(minW, Min(nw, A_ScreenWidth))), nh := Round(Max(minH, Min(nh, A_ScreenHeight)))
        if st.ratioFixed && (nw = minW || nh = minH)
            nw := Max(nw, Round(nh / ratio)), nh := Max(nh, Round(nw * ratio))
        if (nw != lw || nh != lh) {
            st.cw := nw, st.ch := nh, lw := nw, lh := nh
            Frozen(g, Layout)                      ; all parts move at once, then one repaint: no blinking
        }
        Sleep 16
    }
    IniWrite st.cw, F.pos, "pos", "w"
    IniWrite st.ch, F.pos, "pos", "h"
    ShowHistory()                                  ; re-wrap the chat (macro cards) to the new width
}

; The narrowest the panel may get: the title, the title-bar icons, the banner and the buttons must all fit.
MinPanelW() {
    sc := ScaleF()
    tw := Max(TextWidth("Forever Claude Overlay", Round(9 * sc), TFONT, true), TextWidth("✦ New reply from Claude", Round(9 * sc), TFONT, true)) + 4
    return Max(Round(380 * sc), Round(30 * sc) + tw + Round(6 * 26 * sc) + Round(16 * sc))
}

ToggleBig() => ToggleSizeLock()                    ; old "tall chat" shortcut (Caps+M) now toggles the size lock

SetUnread(on) {
    st.unread := on
    ttl.SetFont(on ? "c50E070" : "c" GOLD)
    SetTxt(ttl, on ? "✦ New reply from Claude" : "Forever Claude Overlay")
    verTxt.Visible := !on
}

SetGem(sym, color) {
    gem.SetFont("c" color)
    SetTxt(gem, sym)
}

; Transparent text must repaint the frame behind it, or new text draws over the old.
SetTxt(ctrl, text) {
    if (ctrl.Value != text) {
        ctrl.Value := text
        ctrl.Redraw()
    }
}

; ---------------- GDI+ frame art: stone panel, gold trim, theme-colored title bar and buttons ----------------
GdipStart() {
    static tok := 0
    if tok
        return
    DllCall("LoadLibrary", "Str", "gdiplus")
    si := Buffer(24, 0), NumPut("UInt", 1, si)
    DllCall("gdiplus\GdiplusStartup", "Ptr*", &tok, "Ptr", si, "Ptr", 0)
}

; The look: dark, quiet surfaces with soft corners. Color is saved for what matters: the title bar and the one
; main button. Button styles (5th value): "main" = the main action, "nav" / "navon" = a page in a list, none = normal.
DrawFrame(W, H, tH, boxes, buttons, T, hov := 0) {
    GdipStart()
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", W, "Int", H, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", gr, "Int", 3)
    Grad(gr, 0, 0, W, H, T.bg1, T.bg2)
    Grad(gr, 0, 0, W, tH, Dk(T.acc1, 0.88), T.acc2)
    Ln(gr, 0x2AFFFFFF, 0, 0, W, 0)                              ; light catching the top edge
    GradH(gr, 0, tH, W // 2, 1, Dk(T.trim, 0.25), T.trim)       ; the gold line, brightest in the middle
    GradH(gr, W // 2, tH, W - W // 2, 1, T.trim, Dk(T.trim, 0.25))
    Grad(gr, 0, tH + 1, W, 7, 0x60000000, 0x00000000)           ; soft shadow under the title bar
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", gr, "Int", 4)
    if tH                                                       ; (a window without a title bar has no gem)
        Diamond(gr, W // 2, tH, 4, T.trim)
    for b in boxes {
        if (b.Length >= 5 && Type(b[5]) = "String") {
            UShape(gr, b, T)
            continue
        }
        if (b.Length >= 5) {                                    ; banner (update window)
            Round_(gr, b[1], b[2], b[3], b[4], 6, Dk(T.acc1, 0.62), Dk(T.acc2, 0.55), Dk(T.trim, 0.5))
            Fill(gr, b[1] + 1, b[2] + 6, 3, b[4] - 12, T.trim)
            continue
        }
        c := Argb(T.inset)
        Round_(gr, b[1], b[2], b[3], b[4], 6, c, c, Dk(T.trim, 0.30))
    }
    for i, b in buttons {
        k := b.Length >= 5 ? b[5] : ""
        if (k = "nav")
            continue
        if (k = "navon") {
            Round_(gr, b[1], b[2], b[3], b[4], 5, 0x22FFFFFF, 0x16FFFFFF, 0)
            Fill(gr, b[1], b[2] + 5, 3, b[4] - 10, T.trim)
        } else if (k = "main")
            Round_(gr, b[1], b[2], b[3], b[4], 5, Lt(T.btn1, 1.12), T.btn1, Dk(T.trim, 0.75))
        else {
            bgc := Hex6(T.bg2)
            Round_(gr, b[1], b[2], b[3], b[4], 5, Argb(Mix("FFFFFF", bgc, 0.15)), Argb(Mix("FFFFFF", bgc, 0.10)), Argb(Mix("FFFFFF", bgc, 0.26)))
        }
    }
    if (VerCompare(A_OSVersion, "10.0.22000") < 0)              ; Windows 10 draws no border of its own
        Box(gr, Dk(T.trim, 0.62), 0, 0, W - 1, H - 1)
    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bmp, "Ptr*", &hbm := 0, "UInt", 0xFF000000)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
    return hbm
}
; The shapes Settings and the pop-ups are made of: side bar, card, thin line, text field, theme preview.
UShape(gr, b, T) {
    x := b[1], y := b[2], w := b[3], h := b[4], bgc := Hex6(T.bg2)
    switch b[5] {
        case "side":
            Fill(gr, x, y, w, h, 0x38000000), Fill(gr, x + w, y, 1, h, 0x14FFFFFF)
        case "card":
            c := Argb(Mix("FFFFFF", bgc, 0.055)), Round_(gr, x, y, w, h, 7, c, c, Argb(Mix("FFFFFF", bgc, 0.13)))
        case "line":
            Fill(gr, x, y, w, h, 0x12FFFFFF)
        case "field":
            c := Argb(Mix("000000", bgc, 0.45)), Round_(gr, x, y, w, h, 5, c, c, Argb(Mix("FFFFFF", bgc, 0.20)))
        case "theme":
            ThemeArt(gr, x, y, w, h, Th(b[6]), b[6] != "" && b[6] = S["Theme"], T)
    }
}
; A little FCO panel in a theme's colors.
ThemeArt(gr, x, y, w, h, P, picked, T) {
    big := w > 200, bar := big ? 20 : 11, m := big ? 14 : 7
    Round_(gr, x, y, w, h, 6, P.bg1, P.bg2, picked ? T.trim : Argb(Mix("FFFFFF", Hex6(T.bg2), 0.22)))
    if picked
        Round_(gr, x - 2, y - 2, w + 4, h + 4, 8, 0, 0, T.trim)
    Grad(gr, x + 2, y + 2, w - 5, bar, P.acc1, P.acc2), Fill(gr, x + 2, y + 2 + bar, w - 5, 1, P.trim)
    gc := Argb(P.gold), tc := Argb(P.text), k := big ? 2 : 1
    Fill(gr, x + m, y + 2 + bar // 2 - k, big ? 120 : 30, 2 * k, gc)
    by := y + bar + (big ? 12 : 7), bh := h - bar - (big ? 46 : 24)
    Round_(gr, x + m, by, w - 2 * m, bh, 4, Argb(P.inset), Argb(P.inset), Dk(P.trim, 0.4))
    loop big ? 3 : 2 {
        ly := by + (big ? 10 : 5) + (A_Index - 1) * (big ? 11 : 7)
        if (ly + 2 * k > by + bh - 3)
            break
        Fill(gr, x + m + (big ? 10 : 5), ly, big ? 34 : 9, 2 * k, A_Index = 2 ? 0xFFE8926A : gc)
        Fill(gr, x + m + (big ? 52 : 18), ly, (big ? [190, 260, 130] : [26, 34])[A_Index], 2 * k, tc)
    }
    fy := y + h - (big ? 26 : 13), fh := big ? 16 : 7
    Round_(gr, x + m, fy, w - 2 * m - (big ? 62 : 22), fh, big ? 4 : 2, Argb(P.inset), Argb(P.inset), Dk(P.trim, 0.4))
    Round_(gr, x + w - m - (big ? 54 : 18), fy, big ? 54 : 18, fh, big ? 4 : 2, Lt(P.btn1, 1.12), P.btn2, Dk(P.trim, 0.75))
}
Round_(gr, x, y, w, h, rad, c1, c2, edge) {                     ; a box with soft corners (edge 0 = no outline)
    d := rad * 2, w -= 1, h -= 1
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &pt := 0)
    for a in [[x, y, 180], [x + w - d, y, 270], [x + w - d, y + h - d, 0], [x, y + h - d, 90]]
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pt, "Float", a[1], "Float", a[2], "Float", d, "Float", d, "Float", a[3], "Float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", pt)
    rc := Buffer(16), NumPut("Int", x, "Int", y - 1, "Int", w + 1, "Int", h + 3, rc)
    DllCall("gdiplus\GdipCreateLineBrushFromRectI", "Ptr", rc, "UInt", c1, "UInt", c2, "Int", 1, "Int", 0, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillPath", "Ptr", gr, "Ptr", br, "Ptr", pt), DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    if edge {
        DllCall("gdiplus\GdipCreatePen1", "UInt", edge, "Float", 1, "Int", 2, "Ptr*", &pen := 0)
        DllCall("gdiplus\GdipDrawPath", "Ptr", gr, "Ptr", pen, "Ptr", pt), DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    }
    DllCall("gdiplus\GdipDeletePath", "Ptr", pt)
}
GradH(gr, x, y, w, h, c1, c2) {                                 ; left to right
    rc := Buffer(16), NumPut("Int", x - 1, "Int", y, "Int", w + 2, "Int", h, rc)
    DllCall("gdiplus\GdipCreateLineBrushFromRectI", "Ptr", rc, "UInt", c1, "UInt", c2, "Int", 0, "Int", 0, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillRectangleI", "Ptr", gr, "Ptr", br, "Int", x, "Int", y, "Int", w, "Int", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
}
Grad(gr, x, y, w, h, c1, c2) {
    r := Buffer(16), NumPut("Int", x, "Int", y - 1, "Int", w, "Int", h + 2, r)
    DllCall("gdiplus\GdipCreateLineBrushFromRectI", "Ptr", r, "UInt", c1, "UInt", c2, "Int", 1, "Int", 0, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillRectangleI", "Ptr", gr, "Ptr", br, "Int", x, "Int", y, "Int", w, "Int", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
}
Hatch(gr, x, y, w, h, style, c) {
    DllCall("gdiplus\GdipCreateHatchBrush", "Int", style, "UInt", c, "UInt", 0, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillRectangleI", "Ptr", gr, "Ptr", br, "Int", x, "Int", y, "Int", w, "Int", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
}
Fill(gr, x, y, w, h, c) {
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", c, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillRectangleI", "Ptr", gr, "Ptr", br, "Int", x, "Int", y, "Int", w, "Int", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
}
Box(gr, c, x, y, w, h) {
    DllCall("gdiplus\GdipCreatePen1", "UInt", c, "Float", 1, "Int", 2, "Ptr*", &pen := 0)
    DllCall("gdiplus\GdipDrawRectangleI", "Ptr", gr, "Ptr", pen, "Int", x, "Int", y, "Int", w, "Int", h)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}
Ln(gr, c, x1, y1, x2, y2) {
    DllCall("gdiplus\GdipCreatePen1", "UInt", c, "Float", 1, "Int", 2, "Ptr*", &pen := 0)
    DllCall("gdiplus\GdipDrawLineI", "Ptr", gr, "Ptr", pen, "Int", x1, "Int", y1, "Int", x2, "Int", y2)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}
Diamond(gr, cx, cy, r, col) {
    p := Buffer(32)
    NumPut("Int", cx, "Int", cy - r, "Int", cx + r, "Int", cy, "Int", cx, "Int", cy + r, "Int", cx - r, "Int", cy, p)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", col, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillPolygonI", "Ptr", gr, "Ptr", br, "Ptr", p, "Int", 4, "Int", 0)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    DllCall("gdiplus\GdipCreatePen1", "UInt", 0xFF3A2808, "Float", 1, "Int", 2, "Ptr*", &pen := 0)
    DllCall("gdiplus\GdipDrawPolygonI", "Ptr", gr, "Ptr", pen, "Ptr", p, "Int", 4)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}

; ============================================================================================
;  Settings window
; ============================================================================================
LABELS := Map(
    "NoBrackets", "Commands without brackets",
    "SpotShots", "Quiet photo with each message",
    "RunAsAdmin", "Always start as administrator (for Restart and Shut down)",
    "AutoCallSwitch", "Auto-switch when a voice call starts / ends",
    "CallMix", "In a call, use", "NoCallMix", "After the call, use",
    "AutoClaude", "Keep Claude connected while FCO runs",
    "LiveClaude", "Show the answer while Claude writes it",
    "LiveModel", "Claude model", "LiveEffort", "How hard Claude thinks",
    "GameData", "Answer from FCO's own game data",
    "AutoBackup", "Back up by itself",
    "LocalBot", "FCO answers simple things itself",
    "CheapModel", "Simple questions use Claude's cheaper model",
    "SmartShots", "Only when the message is about your screen",
    "FollowScrollLock", "Scroll Lock light shows / hides the panel",
    "OnlyOverWoW", "Only show the panel over WoW",
    "TypeOnOpen", "Jump into the message box when it opens",
    "HideAfterSend", "Hide the panel after sending",
    "PopOnReply", "Pop the panel up when Claude replies",
    "LockPos", "Lock the panel in place (no dragging)",
    "FadeIdle", "Fade when not in use",
    "CheckUpdates", "Check for updates when FCO starts",
    "ProfileNames", "Profile names",
    "MarkOpacity", "Opacity", "MarkGlow", "Glow around the mark", "MarkGlowSize", "Glow strength",
    "MarkFont", "Label text size", "MarkTime", "Stays on screen for", "MarkEnd", "How it disappears",
    "MarkThick", "Line thickness",
    "CapsKeys", "Home-key shortcuts (Home + C / Enter / H / M)", "ShowKey", "Show / hide key",
    "Theme", "Theme", "Opacity", "Panel opacity", "Scale", "Overall size", "FontSize", "Text size",
    "PanelWidth", "Panel width", "LibSize", "Photo library size", "UniSize", "Text size",
    "Universal", "Easy-reading text",
    "HistNormal", "Chat height", "HistBig", "Chat height (tall mode)",
    "CaptureArea", "Photo area", "HideOnCapture", "Hide the panel in photos",
    "AutoAttach", "Attach a photo to every message",
    "Timestamps", "Show times in the chat", "KeepLines", "Chat history to keep")

; ============================================================================================
;  Settings and the guide: one window, two sets of pages
; ============================================================================================
; A page is [key, title, icon, group above it, line under the title, the function that fills it].
; Pages are filled the first time they're opened, so the window opens right away.
SETTING_PAGES := [
    ["General", "General", 0xE713, "", "How FCO opens, and how it behaves on your PC", PageGeneral],
    ["Look", "Appearance", 0xE790, "LOOK", "Themes and sizes", PageLook],
    ["Theme", "Colors", 0xEF3C, "", "Make the theme your own: click a color to change it", PageColors],
    ["Text", "Text", 0xE8D2, "", "The font in the chat and the message box", PageText],
    ["Marks", "Marks", 0xE707, "", "The glowing box Claude can draw around something on your screen", PageMarks],
    ["Chat", "Chat", 0xE8BD, "YOU AND CLAUDE", "The chat window and your ready-made questions", PageChat],
    ["Capture", "Capture", 0xE722, "", "Photos of your screen, for questions about what you see", PageCapture],
    ["Profile", "Profile", 0xE77B, "", "What Claude knows about your character", PageProfile],
    ["Claude", "Claude", 0xE99A, "CONNECTIONS", "The live connection to Claude", PageClaude],
    ["Game data", "Game data", 0xE8F1, "", "FCO's own WoW: Forever database", PageGameData],
    ["Volume", "Volume", 0xE767, "", "Save your Windows volume mixer and switch with one click", PageVolume],
    ["Discord", "Discord", 0xE902, "", "Jump to your voice channels from FCO's title bar", PageDiscord]]
if FileExist(A_ScriptDir "\Care.ahk")
    SETTING_PAGES.InsertAt(2, ["Check-up", "Check-up", 0xE95E, "", "FCO checks itself and fixes what it can", (u) => CareCall("PageCheckup", u)]
        , ["Backups", "Backups", 0xE81C, "", "Copies of everything that's yours, so nothing gets lost", (u) => CareCall("PageBackups", u)])
if IsDev()                                         ; changing FCO itself: developer only
    SETTING_PAGES.Push(["Developer", "Developer", 0xE943, "DEVELOPER", "Developer key found on this PC", PageDeveloper])
GUIDE_PAGES := [
    ["?Start", "Getting started", 0xE946, "", "FCO is a chat window over WoW. This is all you need to begin", GuideStart],
    ["?Buttons", "Buttons", 0xE815, "", "What every icon does", GuideButtons],
    ["?Ask", "What you can ask", 0xE8BD, "", "FCO answers simple things itself. Harder ones go to Claude", GuideAsk],
    ["?WoW", "In WoW", 0xE7FC, "", "The FCO addon and its commands", GuideWoW],
    ["?Tips", "Tips", 0xE735, "", "Small things that save time", GuideTips]]
ShowGuide() => OpenSettings("?Start")

OpenSettings(page := "General", px := "", py := "") {
    pages := SubStr(page, 1, 1) = "?" ? GUIDE_PAGES : SETTING_PAGES
    if (st.settings && st.pageSet = pages) {
        st.settings.Show()
        ShowPage(page)
        return
    }
    old := st.settings
    if old
        old.GetPos(&px, &py)
    W := 660, H := 640, barH := 36
    ; Built completely while hidden and shown once at the end: no flash of all pages drawn on top of each other.
    sg := Gui("+AlwaysOnTop -Caption +ToolWindow +OwnDialogs", pages = GUIDE_PAGES ? "FCO Guide" : "FCO Settings")
    sg.BackColor := Hex6(Th().bg2), sg.MarginX := 0, sg.MarginY := 0
    sbg := sg.AddPicture("x0 y0 w" W " h" H)
    sg.SetFont("s11 bold c" GOLD, TFONT)
    sg.AddText("x16 y7 w460 h22 BackgroundTrans 0x200", pages = GUIDE_PAGES ? "How FCO works" : "Settings")
    sg.SetFont("s9 norm q4 c" SoftCol(), ICONF)
    sx := sg.AddText("x" W - 34 " y4 w30 h28 BackgroundTrans Center 0x200", Chr(0xE8BB))
    sx.OnEvent("Click", (*) => CloseSettings())

    ForgetTips()
    st.pageSet := pages, st.navs := Map(), st.navAt := Map(), st.built := Map(), st.pages := Map(), st.pageBtns := Map(), st.pageBoxes := Map()
    st.cycleVals := Map(), st.swatches := Map(), st.switches := Map(), st.mixLbls := Map()
    for k in ["acStatus", "gdStatus", "dcPath", "profHead", "uniFontLbl", "cFontLbl"]
        if st.HasOwnProp(k)
            st.DeleteProp(k)
    UHover(sx, SoftCol())
    y := barH + 12
    for p in pages {
        if (p[4] != "") {
            sg.SetFont("s7 bold q2 c" Mix(UDim(), Hex6(Th().bg2), 0.85), "Segoe UI")
            y += 7, sg.AddText("x22 y" y " w130 h16 BackgroundTrans 0x200", p[4]), y += 18
        }
        sg.SetFont("s10 norm q4 c" SoftCol(), ICONF)
        ic := sg.AddText("x22 y" y " w22 h28 BackgroundTrans 0x200", Chr(p[3]))
        sg.SetFont("s9 norm q2 c" SoftCol(), "Segoe UI")
        n := sg.AddText("x50 y" y " w108 h28 BackgroundTrans 0x200", p[2])
        fn := ShowPage.Bind(p[1])
        for c in [ic, n]
            c.OnEvent("Click", fn), c.OnEvent("DoubleClick", fn)
        UHover(n, SoftCol())
        st.navs[p[1]] := [n, ic], st.navAt[p[1]] := y
        st.pages[p[1]] := [], st.pageBtns[p[1]] := [], st.pageBoxes[p[1]] := []
        y += 29
    }
    sg.SetFont("s8 norm q2 c" UDim(), "Segoe UI")
    sg.AddText("x22 y" H - 28 " w140 h18 BackgroundTrans 0x200", "FCO " FCO_VERSION)
    st.settings := sg, st.sFrame := {W: W, H: H, tH: barH, bg: sbg}
    if !old {
        a := WinExist("A")
        st.settingsPrev := (a && a != g.Hwnd) ? a : st.prevWin
    }
    if (px = "") {
        g.GetPos(&gx, &gy)
        px := gx - W - 10 < 0 ? gx + st.W + 10 : gx - W - 10, py := Max(0, Min(gy, A_ScreenHeight - H))
    }
    SetTimer AdminSwitch, -40                      ; asking Windows takes a moment: the window doesn't wait for it
    ShowPage(page)                                 ; pick the page while still hidden...
    Rounded(sg)
    sg.Show("x" px " y" py " w" W " h" H)          ; ...then appear, finished
    if old
        old.Destroy()
}

AdminSwitch() {                                    ; the switch shows whether the Windows task really exists
    has := AdminTaskExists() ? 1 : 0
    if (has != S["RunAsAdmin"])
        S["RunAsAdmin"] := has, SetSwitch("RunAsAdmin")
}

; The theme's own colors changed: build the window again in the same place (typed text is kept).
RebuildSettings() {
    if !st.settings
        return
    st.drafts := Map()
    if st.built.Has("Profile")
        st.drafts["linksEdit"] := st.linksEdit.Value, st.drafts["notesEdit"] := st.notesEdit.Value
    if st.built.Has("Chat")
        st.drafts["quickEdit"] := st.quickEdit.Value
    st.pageSet := 0
    OpenSettings(st.curPage)
}
Draft(k, text) {                                   ; text that was typed but not saved yet wins, once
    if (st.HasOwnProp("drafts") && st.drafts.Has(k))
        text := st.drafts[k], st.drafts.Delete(k)
    return text
}

; Redraws the window's art for the visible page (its cards, fields and buttons differ per page).
DrawSettingsFrame(page) {
    fr := st.sFrame
    boxes := [[0, fr.tH + 1, 168, fr.H - fr.tH - 1, "side"]]
    for b in st.pageBoxes[page]
        boxes.Push(b)
    buttons := [[12, st.navAt[page], 146, 28, "navon"]]
    for b in st.pageBtns[page]
        buttons.Push(b)
    fr.bg.Value := "HBITMAP:" DrawFrame(fr.W, fr.H, fr.tH, boxes, buttons, Th())
    fr.bg.Move(0, 0, fr.W, fr.H)
    DllCall("RedrawWindow", "Ptr", st.settings.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x485)
}

ShowPage(page, *) {
    if !st.pages.Has(page)
        page := st.pageSet[1][1]
    Frozen(st.settings, ShowPageNow.Bind(page))     ; switch pages without painting the half-done steps
    if (page = "Claude")
        HelperStatus()
    if (page = "Game data")
        GameDataStatus()
}

ShowPageNow(page) {
    st.curPage := page
    if !st.built.Has(page) {
        st.built[page] := true
        for p in st.pageSet
            if (p[1] = page) {
                u := {g: st.settings, p: page, x: 190, w: 448, y: st.sFrame.tH + 16, card: 0}
                UText(u, p[2], u.x, u.y, u.w, "s14 norm c" GOLD, TFONT), u.y += 25
                UText(u, p[5], u.x, u.y, u.w, "s9 norm c" UDim()), u.y += 29
                p[6].Call(u)
            }
    }
    for p, ctrls in st.pages
        if st.built.Has(p)
            for c in ctrls
                c.Visible := (p = page)
    for p, n in st.navs
        for c in n
            c.SetFont("c" (c.uOff := p = page ? "FFFFFF" : SoftCol()))
    DrawSettingsFrame(page)
}

; ---------------- building blocks (u = the page being filled; u.y moves down as things are added) ----------------
UBright() => Mix(PARCH, "FFFFFF", 0.55)
UDim() => Mix(Mix(PARCH, "9A9A9A", 0.4), Hex6(Th().bg2), 0.78)
UCardCol() => Mix("FFFFFF", Hex6(Th().bg2), 0.055)
UFieldCol() => Mix("000000", Hex6(Th().bg2), 0.45)

UHover(ctl, off) {                                 ; lights up under the mouse
    ctl.uOff := off, TIPCTL[ctl.Hwnd] := ctl
    if !TIPS.Has(ctl.Hwnd)
        TIPS[ctl.Hwnd] := ""
    st.setTips.Push(ctl.Hwnd)
}
ForgetTips() {                                     ; the window is gone: so are its hover effects
    if st.HasOwnProp("setTips")
        for h in st.setTips {
            if TIPS.Has(h)
                TIPS.Delete(h)
            if TIPCTL.Has(h)
                TIPCTL.Delete(h)
        }
    st.setTips := []
}
UText(u, text, x, y, w, font, face := "Segoe UI", opt := "") {
    u.g.SetFont("norm"), u.g.SetFont(font (face = ICONF ? " q4" : " q2"), face)
    c := u.g.AddText("x" x " y" y " w" w " BackgroundTrans " opt, text)
    st.pages[u.p].Push(c)
    return c
}
UHeight(c) {
    c.GetPos(, , , &h)
    return h
}
UCaption(u, text) {
    UText(u, text, u.x + 2, u.y, u.w, "s9 c" Mix(GOLD, UBright(), 0.75), "Segoe UI Semibold"), u.y += 21
}
UNote(u, text, gap := 10) {
    c := UText(u, text, u.x + 2, u.y, u.w - 4, "s8 c" UDim()), u.y += UHeight(c) + gap
}
UCard(u) => u.card := {y: u.y, at: st.pageBoxes[u.p].Length + 1, n: 0}
UEnd(u, gap := 14) {
    st.pageBoxes[u.p].InsertAt(u.card.at, [u.x, u.card.y, u.w, u.y - u.card.y, "card"])
    u.card := 0, u.y += gap
}
ULine(u) {                                         ; a thin line between two rows of a card
    if u.card.n++
        st.pageBoxes[u.p].Push([u.x + 14, u.y, u.w - 28, 1, "line"])
}
; One row of a card: the name on the left (a small line under it if needed), room for a control on the right.
URow(u, label, desc := "", ctlW := 60, h := 35) {
    ULine(u)
    w := u.w - 38 - ctlW
    if (desc = "")
        lab := UText(u, label, u.x + 14, u.y, w, "s9 c" UBright(), , "h" h " 0x200")
    else {
        lab := UText(u, label, u.x + 14, u.y + 7, w, "s9 c" UBright())
        d := UText(u, desc, u.x + 14, u.y + 24, w, "s8 c" UDim())
        h := Max(h, 24 + UHeight(d) + 8)
    }
    r := {y: u.y, h: h, lab: lab, mid: u.y + h // 2}
    u.y += h
    return r
}
UToggle(u, key, desc := "") {
    r := URow(u, LABELS[key], desc)
    c := u.g.AddPicture("x" u.x + u.w - 52 " y" r.mid - 10 " w38 h20", "HBITMAP:" SwitchBmp(S[key]))
    st.pages[u.p].Push(c), st.switches[key] := c
    fn := ToggleSetting.Bind(key)
    for k in [c, r.lab]
        k.OnEvent("Click", fn), k.OnEvent("DoubleClick", fn)
}
SetSwitch(key) {
    if (st.settings && st.HasOwnProp("switches") && st.switches.Has(key))
        try st.switches[key].Value := "HBITMAP:" SwitchBmp(S[key])
}
SwitchBmp(on) {
    GdipStart(), T := Th()
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 38, "Int", 20, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", gr, "UInt", Argb(UCardCol()))
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", gr, "Int", 4)
    if on
        Round_(gr, 0, 0, 38, 20, 9, Dk(T.trim, 0.95), Dk(T.trim, 0.78), 0)
    else
        Round_(gr, 0, 0, 38, 20, 9, 0xFF2C2A28, 0xFF2C2A28, 0xFF6A645C)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", on ? 0xFFFFFFFF : 0xFFA79F94, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillEllipse", "Ptr", gr, "Ptr", br, "Float", on ? 20 : 4, "Float", on ? 2.5 : 4, "Float", on ? 14 : 11, "Float", on ? 14 : 11)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bmp, "Ptr*", &hbm := 0, "UInt", 0xFF000000)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr), DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
    return hbm
}
UStep(u, key, desc := "", fw := 156) {             ; < value >
    r := URow(u, LABELS[key], desc, fw), x := u.x + u.w - 14 - fw, y := r.mid - 13
    st.pageBoxes[u.p].Push([x, y, fw, 26, "field"])
    val := UText(u, CycleText(key), x + 26, y, fw - 52, "s9 cFFFFFF", , "h26 Center 0x200")
    dn := UText(u, Chr(0xE76B), x, y, 26, "s7 c" SoftCol(), ICONF, "h26 Center 0x200")
    up := UText(u, Chr(0xE76C), x + fw - 26, y, 26, "s7 c" SoftCol(), ICONF, "h26 Center 0x200")
    st.cycleVals[key] := val
    UHover(dn, SoftCol()), UHover(up, SoftCol())
    for i, c in [dn, up, val, r.lab] {
        fn := CycleSetting.Bind(key, val, i = 1 ? -1 : 1)
        c.OnEvent("Click", fn), c.OnEvent("DoubleClick", fn)
    }
}
UButton(u, text, x, y, fn, kind := "", w := 0) {   ; returns its width. kind: "main" = the important one
    w := w ? w : TextWidth(text, 9, "Segoe UI Semibold") + 30
    off := kind = "main" ? "FFFFFF" : UBright()
    c := UText(u, text, x, y, w, "s9 c" off, "Segoe UI Semibold", "h28 Center 0x200")
    c.OnEvent("Click", fn), c.OnEvent("DoubleClick", (*) => 0)
    UHover(c, off)
    st.pageBtns[u.p].Push([x, y, w, 28, kind])
    return w
}
UButtons(u, list, gap := 14) {                     ; a line of buttons: [text, function, kind]
    x := u.x
    for b in list
        x += UButton(u, b[1], x, u.y, b[2], b.Length > 2 ? b[3] : "") + 8
    u.y += 28 + gap
}
UAction(u, label, desc, btn, fn, kind := "") {     ; a row with a button on the right
    w := TextWidth(btn, 9, "Segoe UI Semibold") + 30, r := URow(u, label, desc, w, 42)
    UButton(u, btn, u.x + u.w - 14 - w, r.mid - 14, fn, kind, w)
    return r.lab
}
USwatch(u, key, label, x, w, y) {
    lab := UText(u, label, x, y, w - 60, "s9 c" UBright(), , "h34 0x200")
    st.pageBoxes[u.p].Push([x + w - 50, y + 6, 50, 22, "field"])
    sw := u.g.AddText("x" x + w - 47 " y" y + 9 " w43 h15 Background" SwatchHex(key), "")
    fn := PickSetting.Bind(key, sw)
    lab.OnEvent("Click", fn), sw.OnEvent("Click", fn)
    st.pages[u.p].Push(sw), st.swatches[key] := sw
}
USwatchRow(u, key, label) {
    ULine(u), USwatch(u, key, label, u.x + 14, u.w - 28, u.y), u.y += 35
}
UEdit(u, x, y, w, h, text, cue := "") {            ; a text box (one line when it has a hint)
    st.pageBoxes[u.p].Push([x, y, w, h, "field"])
    u.g.SetFont("s9 norm c" UBright(), "Segoe UI")
    if (cue != "") {
        e := u.g.AddEdit("x" x + 8 " y" y + (h - 17) // 2 " w" w - 16 " h17 -E0x200 -Multi Background" UFieldCol(), text)
        SetCue(e, cue)
    } else {
        e := u.g.AddEdit("x" x + 8 " y" y + 6 " w" w - 11 " h" h - 12 " -E0x200 Multi WantReturn -VScroll Background" UFieldCol(), text)
        DllCall("uxtheme\SetWindowTheme", "Ptr", e.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)   ; dark scrollbar
    }
    st.pages[u.p].Push(e)
    return e
}
UInfo(u, icon, title, text) {                      ; guide: an icon, a name and what it does
    ULine(u)
    tx := icon ? 48 : 14
    if icon
        UText(u, Chr(icon), u.x + 14, u.y + 9, 26, "s13 c" Mix(GOLD, UBright(), 0.8), ICONF, "h24 0x200")
    UText(u, title, u.x + tx, u.y + 6, u.w - tx - 14, "s9 c" UBright(), "Segoe UI Semibold")
    d := UText(u, text, u.x + tx, u.y + 22, u.w - tx - 14, "s8 c" UDim())
    u.y += 22 + UHeight(d) + 7
}

; ---------------- the pages ----------------
PageGeneral(u) {
    UCaption(u, "Showing and hiding"), UCard(u)
    UStep(u, "ShowKey")
    for k in ["FollowScrollLock", "TypeOnOpen", "HideAfterSend", "PopOnReply", "FadeIdle", "OnlyOverWoW"]
        UToggle(u, k)
    UEnd(u, 10)
    UCaption(u, "On this PC"), UCard(u)
    for k in ["LockPos", "CapsKeys", "CheckUpdates", "RunAsAdmin"]
        UToggle(u, k)
    UAction(u, "Reset all settings", "", "Reset…", (*) => ResetSettings())
    UEnd(u)
}
PageLook(u) {
    UCaption(u, "Theme")
    names := CHOICES["Theme"], tw := (u.w - 4 * 10) // 5, y := u.y
    for i, n in names {
        x := u.x + (i - 1) * (tw + 10)
        st.pageBoxes[u.p].Push([x, y, tw, 62, "theme", n])
        c := UText(u, n, x, y + 62, tw, "s9 c" UBright(), , "h24 Center 0x200")
        hit := UText(u, "", x, y, tw, "s9", , "h62")
        for k in [c, hit]
            k.OnEvent("Click", PickTheme.Bind(n))
        UHover(c, UBright())
    }
    u.y += 62 + 24 + 10
    UCaption(u, "Size"), UCard(u)
    for k in ["Scale", "PanelWidth", "HistNormal", "LibSize"]
        UStep(u, k)
    UEnd(u, 12)
    UCaption(u, "See-through"), UCard(u), UStep(u, "Opacity"), UEnd(u, 10)
    UButtons(u, [["Change the colors…", (*) => ShowPage("Theme")]], 8)
    UNote(u, "You can also drag the panel's edges: ⋯ > panel size.")
}
PickTheme(name, *) {
    if (S["Theme"] = name)
        return
    SetS("Theme", name), ApplyLook(), RebuildSettings()
}
PageColors(u) {
    st.pageBoxes[u.p].Push([u.x, u.y, u.w, 112, "theme", ""]), u.y += 124        ; a live preview of your theme
    UCard(u), y := u.y, w := (u.w - 28 - 28) // 2
    for i, c in [["CAcc1", "Title bar, top"], ["CAcc2", "Title bar, bottom"], ["CBg1", "Panel, top"], ["CBg2", "Panel, bottom"]
        , ["CBtn1", "Buttons, top"], ["CBtn2", "Buttons, bottom"], ["CTrim", "Trim and switches"], ["CGold", "Titles"]
        , ["CText", "Text"], ["CInset", "Text boxes"]]
        USwatch(u, c[1], c[2], u.x + 14 + Mod(i - 1, 2) * (w + 28), w, y + 4 + ((i - 1) // 2) * 34)
    u.y += 5 * 34 + 8
    UEnd(u)
    UCard(u)
    st.cFontLbl := UAction(u, "Title font: " Th().font, "", "Change…", (*) => ChooseThemeFont())
    UEnd(u, 10)
    UNote(u, "The built-in themes always stay as they are: your first change makes a copy called Custom.")
}
PageText(u) {
    UCard(u)
    UToggle(u, "Universal", "A calm font and colors in the chat, the same in every theme. Off: the chat uses the theme's own font.")
    UEnd(u)
    UCaption(u, "Easy-reading text"), UCard(u)
    st.uniFontLbl := UAction(u, "Font: " S["UniFont"] ", " S["UniSize"], "", "Change…", (*) => ChooseUniFont())
    UStep(u, "UniSize")
    USwatchRow(u, "UniColor", "Text color"), USwatchRow(u, "UniBg", "Background")
    UEnd(u)
    UCaption(u, "When easy-reading text is off"), UCard(u), UStep(u, "FontSize"), UEnd(u)
    UButtons(u, [["Back to the standard text", (*) => ResetText()]])
}
PageMarks(u) {
    UCaption(u, "How it looks"), UCard(u)
    USwatchRow(u, "MarkColor", "Color")
    for k in ["MarkOpacity", "MarkThick", "MarkFont"]
        UStep(u, k)
    UToggle(u, "MarkGlow"), UStep(u, "MarkGlowSize")
    UEnd(u)
    UCaption(u, "How long it stays"), UCard(u), UStep(u, "MarkTime"), UStep(u, "MarkEnd"), UEnd(u)
    UButtons(u, [["Show a test mark", (*) => TestMark()]], 8)
    UNote(u, "A mark is only a picture on top of your screen. Nothing is sent to WoW.")
}
PageCapture(u) {
    UCaption(u, "Photos"), UCard(u)
    UStep(u, "CaptureArea")
    UToggle(u, "HideOnCapture"), UToggle(u, "AutoAttach")
    UAction(u, "Photo library", "Your last 5 photos. They're deleted when FCO closes.", "Open", (*) => (CloseSettings(), OpenLibrary()))
    UEnd(u)
    UCaption(u, "Show me"), UCard(u)
    UToggle(u, "SpotShots", "FCO takes a quiet photo when you send a message, so Show me can point at things at once.")
    UToggle(u, "SmartShots", "Saves your Claude plan: other messages go without a photo.")
    UEnd(u, 10)
    UNote(u, "Type [P3] in a message, or click a photo in the library, and Claude gets exactly that picture.")
}
PageChat(u) {
    UCard(u)
    UToggle(u, "Timestamps")
    UToggle(u, "NoBrackets", "Type P2, V1 or a mix name without [ ] around it.")
    UStep(u, "KeepLines")
    UAction(u, "Chat history", "", "Clear chat", (*) => ClearChatBtn())
    UEnd(u)
    UCaption(u, "Quick questions")
    st.quickEdit := UEdit(u, u.x, u.y, u.w, 132, Draft("quickEdit", StrReplace(Join(LoadQuick()), "`n", "`r`n"))), u.y += 142
    UButtons(u, [["Save questions", (*) => SaveQuick(), "main"]], 8)
    UNote(u, "One per line. They're in the Quick menu (lightning). Start a line with [shot] to send a photo along.")
}
PageProfile(u) {
    pr := ReadProfile(S["Profile"])
    UCard(u)
    st.profHead := UAction(u, "Profile: " (S["Profile"] = "" ? "(none yet)" : S["Profile"]), "", "Update from WoW", (*) => (CloseSettings(), StartDetect("update")))
    UStep(u, "ProfileNames")
    UEnd(u)
    UCaption(u, "Guides Claude should follow (one link per line)")
    st.linksEdit := UEdit(u, u.x, u.y, u.w, 92, Draft("linksEdit", StrReplace(pr.links, "`n", "`r`n"))), u.y += 104
    UCaption(u, "Notes for Claude (goals, play style, anything)")
    st.notesEdit := UEdit(u, u.x, u.y, u.w, 92, Draft("notesEdit", StrReplace(pr.notes, "`n", "`r`n"))), u.y += 104
    UButtons(u, [["Save", (*) => SaveProfileEdits(), "main"], ["Open all guides", (*) => OpenAllGuides()]], 8)
    UNote(u, "Switch, add or delete characters with the person icon in FCO's title bar.")
}
PageClaude(u) {
    UCard(u)
    UToggle(u, "AutoClaude", "Claude starts hidden with FCO and stays ready. It only uses your plan when you send a message.")
    UToggle(u, "LiveClaude")
    UToggle(u, "LocalBot", "Simple questions are answered at once, without using your Claude plan.")
    UEnd(u)
    UCard(u)
    UStep(u, "LiveModel", "Default = the model of your plan. Sonnet and Haiku use less of it.")
    UStep(u, "LiveEffort", "More thinking is better for hard questions, but slower.")
    UEnd(u)
    UCaption(u, "Status"), UCard(u)
    st.acStatus := UText(u, "", u.x + 14, u.y + 8, u.w - 28, "s9 c" UBright(), , "h34"), u.y += 50
    UEnd(u, 10)
    UButtons(u, [["Set up Claude", (*) => SetupClaude()], ["Start", (*) => (st.helperStop := false, StartHelper(), SetTimer(HelperStatus, -1500))]
        , ["Stop", (*) => (st.helperStop := true, StopHelper(), HelperStatus())]], 8)
    UNote(u, "Claude can read, search the web and write answers here. It can't change files or run programs.")
}
PageGameData(u) {
    UCard(u)
    UToggle(u, "GameData", "Items with real stats, drops, vendors, quests, NPCs, spells and map spots. Instant, and free.")
    UEnd(u)
    UCaption(u, "Status"), UCard(u)
    st.gdStatus := UText(u, "", u.x + 14, u.y + 8, u.w - 28, "s9 c" UBright(), , "h34"), u.y += 50
    UEnd(u, 10)
    UButtons(u, [["Update now", (*) => (GdCall("GdUpdate", true), SetTimer(GameDataStatus, -1200))]], 8)
    UNote(u, "Checked once a week: a plain download of about 24 MB. Nothing about you or your character is sent.", 16)
    UCaption(u, "Where the data comes from")
    UNote(u, "ForeverDB by foreverfraddons (GPL-3.0), merged from QuestieDB, AllTheThings, VMaNGOS, cMaNGOS, pfQuest, Drop Tables (CC BY-SA 4.0) and players' recordings. Item stats: the records WoW keeps on this PC and the game's tables from wago.tools. Every source and license: data\LICENSE-DATA.txt.`n`nWorld of Warcraft is a trademark of Blizzard Entertainment. FCO isn't affiliated with them.")
}
PageVolume(u) {
    UCard(u)
    loop 5 {
        n := A_Index, ULine(u)
        UText(u, "V" n, u.x + 14, u.y, 28, "s10 c" GOLD, "Segoe UI Semibold", "h40 0x200")
        lb := UText(u, "", u.x + 46, u.y, 190, "s9 c" UBright(), , "h40 0x200")
        lb.OnEvent("Click", ((k, *) => RenameMix(k)).Bind(n))
        st.mixLbls[n] := lb
        x := u.x + u.w - 14 - 176
        UButton(u, "Save", x, u.y + 6, ((k, *) => SaveMix(k)).Bind(n), , 56)
        UButton(u, "Use", x + 62, u.y + 6, ((k, *) => ApplyMix(k)).Bind(n), , 52)
        UButton(u, "Clear", x + 120, u.y + 6, ((k, *) => ClearMix(k)).Bind(n), , 56)
        u.y += 40
    }
    UEnd(u, 8)
    UNote(u, "Save copies your volume mixer as it is now (main volume and every app). Click a name to rename it. Switch with Use, the Quick menu, or by typing [V1] or [its name].", 12)
    UCaption(u, "Voice calls"), UCard(u)
    UToggle(u, "AutoCallSwitch", "A call = Discord, Teams, Zoom, Skype, TeamSpeak, Mumble or Slack uses your microphone.")
    UStep(u, "CallMix"), UStep(u, "NoCallMix")
    UEnd(u)
    loop 5
        MixRow(A_Index)
}
PageDiscord(u) {
    st.dcName := Map(), st.dcLink := Map()
    loop 2 {
        n := A_Index
        UCaption(u, "Quick join " n), UCard(u)
        st.dcName[n] := UEdit(u, u.x + 14, u.y + 12, 120, 28, S["Discord" n "Name"], "Name (Raid voice)")
        st.dcLink[n] := UEdit(u, u.x + 142, u.y + 12, u.w - 156 - 64, 28, S["Discord" n "Link"], "Paste a channel link or invite")
        UButton(u, "Join", u.x + u.w - 14 - 56, u.y + 12, ((k, *) => (SaveDiscord(true), DiscordJoin(k))).Bind(n), , 56)
        u.y += 52
        UEnd(u)
    }
    UButtons(u, [["Save", (*) => SaveDiscord(), "main"], ["Find Discord…", (*) => FindDiscord()]], 8)
    st.dcPath := UText(u, "", u.x + 2, u.y, u.w, "s8 c" UDim(), , "h18"), u.y += 28
    DiscordPathText()
    UCaption(u, "Getting a link"), UCard(u)
    UInfo(u, 0, "Channel link", "In Discord, right-click a channel > Copy Channel Link.")
    UInfo(u, 0, "Invite link", "Right-click the server > Invite People.")
    UEnd(u, 10)
    UNote(u, "A new server asks you to click Join once, and a voice channel still needs Join Voice: Discord's own rules.")
}
PageDeveloper(u) {
    UCaption(u, "Describe a change to FCO")
    st.askEdit := UEdit(u, u.x, u.y, u.w, 180, ""), u.y += 192
    UButtons(u, [["Send to Claude", (*) => AskFeature(), "main"]], 8)
    UNote(u, "Claude edits the program, then FCO restarts with the change.")
}

GuideStart(u) {
    UCard(u)
    UInfo(u, 0xE92E, "Show or hide FCO", "Press " S["ShowKey"] ". You can pick another key in Settings > General.")
    UInfo(u, 0xE8BD, "Ask something", "Type it and press Enter. Your keyboard goes straight back to the game. Esc cancels.")
    UInfo(u, 0xE945, "Simple things are instant", "Items, drops, quests, gear upgrades and your character are answered by FCO itself, without Claude.")
    UInfo(u, 0xE99A, "Everything else goes to Claude", "You see the answer while it's written. Top left says Claude live when it's connected. Says Start Claude? Click it.")
    UInfo(u, 0xE77B, "Let it know your character", "In WoW, type /fco detect and click Yes. FCO then knows your gear, talents, stats and quests.")
    UEnd(u, 14)
    UButtons(u, [["Open Settings", (*) => OpenSettings("General")], ["Claude settings", (*) => OpenSettings("Claude")]])
}
GuideButtons(u) {
    UCaption(u, "Under the message box"), UCard(u)
    for r in [[0xE722, "Photo", "Takes a photo of your screen for the library (the last 5 are kept)."]
        , [0xE7E6, "Highlight", "Drag a box on your screen: your next message is about what's inside."]
        , [0xE714, "Watch", "Type your question, click this, drag a box. FCO watches for 8 seconds and sends both."]
        , [0xE707, "Show me", "Marks on your screen what Claude just talked about."]
        , [0xE8B9, "Library", "Look at, attach or delete your photos."]
        , [0xE8BD, "Snap + ask", "Takes a photo and sends it with your message."]
        , [0xE945, "Quick", "Ready-made questions, your guide links and volume mixes."]]
        UInfo(u, r*)
    UEnd(u, 12)
    UCaption(u, "Title bar"), UCard(u)
    UInfo(u, 0xE712, "More", "This guide, clear chat, panel size, Discord, updates and power.")
    UInfo(u, 0xE7BA, "Warning sign", "Only there when FCO isn't running as administrator. Click it to fix that.")
    UEnd(u)
}
GuideAsk(u) {
    UCaption(u, "Answered by FCO itself, at once"), UCard(u)
    UInfo(u, 0, "The game", "who drops Ravager  ·  flight master in Feralas  ·  what does Bloodthirst do")
    UInfo(u, 0, "Gear", "what should I upgrade first  ·  best helm for me  ·  is Ravager an upgrade  ·  what enchants fit my boots")
    UInfo(u, 0, "Your character", "my level  ·  my gold  ·  my quests  ·  my rep with Orgrimmar  ·  my macros")
    UInfo(u, 0, "Math", "12*4+3  ·  40 ap or 15 str")
    UEnd(u, 12)
    UCaption(u, "For Claude"), UCard(u)
    UInfo(u, 0, "Advice, macros and pictures", "how do I beat this boss  ·  write me a charge macro  ·  is this item good (with a photo)")
    UInfo(u, 0, "Always ask Claude", "Start your message with !")
    UEnd(u, 10)
    UNote(u, "Type  what can you do  in the chat for everything FCO answers itself.")
}
GuideWoW(u) {
    UCaption(u, "Type these in WoW's chat"), UCard(u)
    UInfo(u, 0, "/fco detect", "Sends your character (gear, talents, stats, quests) to your profile. Click Yes: your game UI reloads for a moment.")
    UInfo(u, 0, "/fco chat", "Sorts your game chat into tabs: General, Combat Log, Whispers, Trade, LFG.")
    UEnd(u, 12)
    UCaption(u, "Good to know"), UCard(u)
    UInfo(u, 0xE72C, "It keeps itself up to date", "After the first time, your character refreshes by itself every time you log out or type /reload.")
    UInfo(u, 0xE72E, "It never plays for you", "FCO never types or clicks in your game. It only reads what the addon saves, and draws on top of your screen.")
    UEnd(u)
}
GuideTips(u) {
    UCard(u)
    UInfo(u, 0xE721, "Find anything: Ctrl+K", "In the message box. Type a few letters of a command, setting, macro or guide, then Enter.")
    UInfo(u, 0xE70E, "Your earlier messages: ↑", "Press ↑ in the message box. It also brings back a message you dropped with Esc.")
    UInfo(u, 0xE722, "Attach a photo", "Type [P2] to send photo 2 along.")
    UInfo(u, 0xE767, "Switch your volume", "Type [V1] or the name of a mix. Save mixes in Settings > Volume; they can also switch by themselves in calls.")
    UInfo(u, 0xE71B, "Guides", "Add guide links in Settings > Profile. Claude follows them in its answers.")
    UInfo(u, 0xE740, "Size", "⋯ > panel size unlocks the edges, so you can drag the panel bigger or smaller.")
    UInfo(u, 0xE74D, "Photos are temporary", "They're deleted when you close FCO.")
    UEnd(u)
}

GameDataStatus() {
    if !(st.settings && st.HasOwnProp("gdStatus"))
        return
    s2 := GdCall("GdState"), ok := GdCall("GdReady")
    t := ok ? "Ready. Data from " ok ((sv := GdCall("GdStatsVer")) != "" ? "`nItem stats for game version " sv : "`nNo item stats yet") : S["GameData"] ? "Not downloaded yet" : "Off"
    if (s2 is Array && s2[1] = "busy")
        t := "Updating now (" s2[2] ")…`n" StrSplit(t, "`n")[1], SetTimer(GameDataStatus, -2000)
    else if (s2 is Array && s2[1] = "error")
        t := StrSplit(t, "`n")[1] "`nThe last update failed: " SubStr(s2[2], 1, 50)
    try SetTxt(st.gdStatus, t)
}

; ---------------- questions and messages in FCO's own look (instead of Windows' white boxes) ----------------
; AskYes returns true / false. AskText returns what was typed, or "" when cancelled.
; danger = Enter means No, so nothing bad happens by accident.
AskYes(text, yes := "Yes", no := "Cancel", danger := false, title := "Forever Claude Overlay") => AskBox(text, title, yes, no, danger)
AskText(text, start := "", title := "Forever Claude Overlay") => AskBox(text, title, "OK", "Cancel", false, start)
SayBox(text, title := "Forever Claude Overlay") => AskBox(text, title, "OK", "")
AskBox(text, title, yes, no, danger := false, start?) {
    typing := IsSet(start), W := 420, barH := 34, p := {done: false, res: typing ? "" : false}, e := 0
    ag := Gui("+AlwaysOnTop -Caption +ToolWindow +Owner" Owner(), title)
    ag.BackColor := Hex6(Th().bg2), ag.MarginX := 0, ag.MarginY := 0
    abg := ag.AddPicture("x0 y0 w" W " h100")
    ag.SetFont("s10 bold c" GOLD, TFONT)
    ag.AddText("x16 y6 w" W - 60 " h22 BackgroundTrans 0x200", title)
    ag.SetFont("s10 norm c" UBright(), "Segoe UI")
    c := ag.AddText("x24 y" barH + 20 " w" W - 48 " BackgroundTrans", text)
    y := barH + 20 + UHeight(c) + 18, boxes := [], btns := []
    if typing {
        boxes.Push([24, y, W - 48, 32, "field"])
        e := ag.AddEdit("x34 y" y + 7 " w" W - 68 " h18 -E0x200 -Multi Background" UFieldCol(), start), y += 50
    }
    finish(r) => (p.res := typing ? (r ? Trim(e.Value) : "") : r, p.done := true)
    x := W - 24
    for b in [[yes, true], [no, false]] {
        if (b[1] = "")
            continue
        bw := Max(84, TextWidth(b[1], 9, "Segoe UI Semibold") + 32), x -= bw
        ag.SetFont("s9 norm c" (b[2] ? "FFFFFF" : UBright()), "Segoe UI Semibold")
        bt := ag.AddText("x" x " y" y " w" bw " h30 BackgroundTrans Center 0x200", b[1])
        bt.OnEvent("Click", ((r, *) => finish(r)).Bind(b[2])), bt.OnEvent("DoubleClick", (*) => 0)
        btns.Push([x, y, bw, 30, b[2] ? "main" : ""]), x -= 8
    }
    H := y + 30 + 18
    def := ag.AddButton("x-200 y-200 w10 h10 Default", "OK"), def.OnEvent("Click", (*) => finish(!danger))
    ag.OnEvent("Escape", (*) => finish(false)), ag.OnEvent("Close", (*) => finish(false))
    abg.Value := "HBITMAP:" DrawFrame(W, H, barH, boxes, btns, Th()), abg.Move(0, 0, W, H)
    Rounded(ag)
    ag.Show("w" W " h" H " Center Hide")
    st.askWin := ag, st.askBg := abg
    if typing
        e.Focus(), SendMessage(0xB1, 0, -1, e)     ; all selected: typing replaces it
    else
        def.Focus()
    ag.Show()
    while !p.done
        Sleep 20
    if (st.askWin = ag)
        st.askWin := 0
    ag.Destroy()
    return p.res
}

ToggleSetting(key, *) {
    SetS(key, S[key] ? 0 : 1)
    SetSwitch(key)
    if (key = "CapsKeys")
        SetCapsKeys(S[key])
    if (key = "FollowScrollLock" && S[key] && !GetKeyState("ScrollLock", "T"))
        SetScrollLockState "On"                    ; keep the panel visible while you're in settings
    if (key = "LiveClaude" && HelperPid())         ; switch to the other kind of background Claude right away
        StopHelper(), SetTimer(() => StartHelper(true), -600), SetTimer(HelperStatus, -2500)
    if (key = "GameData" && S[key])
        GdCall("GdUpdate"), GameDataStatus()
    if (key = "AutoClaude") {
        if S[key] {
            if !StartHelper()                      ; not ready yet (no Claude Code): leave the box unticked
                SetS(key, 0), SetSwitch(key)
        } else
            StopHelper()
        SetTimer HelperStatus, -1500
        HelperStatus()
    }
    if (key = "RunAsAdmin") {                      ; the setting is really the "FCO Admin" task: make / remove it
        want := S[key]
        S[key] := A_IsAdmin && AdminTaskExists() ? 1 : 0, IniWrite(S[key], F.ini, "s", key)
        SetSwitch(key)
        if want
            AdminFix()
        else
            AdminOff(), S[key] := AdminTaskExists() ? 1 : 0, SetSwitch(key)
    }
    if (key = "AutoCallSwitch")
        Tip(S[key] ? "Auto-switch on: " MixName(S["CallMix"]) " in a call, " MixName(S["NoCallMix"]) " after." : "Auto-switch off.")
}

CycleText(key) {
    static unit := Map("Opacity", "%", "MarkOpacity", "%", "MarkTime", " seconds", "PanelWidth", " px", "HistNormal", " px", "KeepLines", " lines"
        , "MarkThick", " px", "UniSize", " pt", "FontSize", " pt", "MarkFont", " pt", "MarkGlowSize", " of 5")
    return (key = "CallMix" || key = "NoCallMix") ? MixName(S[key], 13) : S[key] (unit.Has(key) ? unit[key] : "")
}

CycleSetting(key, val, dir, *) {
    list := CHOICES[key], i := 1
    for n, v in list
        if (v "" = S[key] "")
            i := n
    nums := true
    for v in list
        if !IsNumber(v)
            nums := false
    if nums                                        ; numbers stop at the smallest / biggest
        i := Max(1, Min(list.Length, i + dir))
    else                                           ; names (themes, modes) go round
        i := Mod(i - 1 + dir + list.Length, list.Length) + 1
    S[key] := list[i]
    IniWrite S[key], F.ini, "s", key
    val.Value := CycleText(key)
    val.Redraw()
    if (key = "PanelWidth" || key = "HistNormal")         ; picking a size here replaces a dragged size
        st.cw := 0, st.ch := 0, IniWrite(0, F.pos, "pos", "w"), IniWrite(0, F.pos, "pos", "h")
    if (key = "ShowKey")
        ApplyShowKey()
    if (key = "ProfileNames")
        RenameForNaming()
    ; Only redo what this setting changes. (Rebuilding the whole panel on every click made it blink.)
    if (key = "Opacity") {
        st.opFull := Round(Min(S["Opacity"] + 0, 100) * 2.55), st.alpha := st.opFull
        WinSetTransparent(st.alpha, g)
    } else if (key = "Theme" || key = "Scale" || key = "FontSize" || key = "UniSize" || key = "PanelWidth" || key = "HistNormal" || key = "HistBig")
        ApplyLook()
}

; ---------------- themes, colors, fonts ----------------
Th(name := "") {
    if (name = "")
        name := S["Theme"]
    if (name = "Custom")
        return {acc1: Argb(S["CAcc1"]), acc2: Argb(S["CAcc2"]), bg1: Argb(S["CBg1"]), bg2: Argb(S["CBg2"])
            , btn1: Argb(S["CBtn1"]), btn2: Argb(S["CBtn2"]), trim: Argb(S["CTrim"]), gold: S["CGold"]
            , text: S["CText"], inset: S["CInset"], font: S["CFont"]}
    return THEMES.Has(name) ? THEMES[name] : THEMES["Horde"]
}
FrameT() {                                         ; the theme, with the text boxes in the content color
    t := Th().Clone()
    if S["Universal"]
        t.inset := S["UniBg"]
    return t
}
Argb(hex) => 0xFF000000 | Integer("0x" hex)
Hex6(argb) => Format("{:06X}", argb & 0xFFFFFF)
Dk(c, f) => 0xFF000000 | (Round(((c >> 16) & 255) * f) << 16) | (Round(((c >> 8) & 255) * f) << 8) | Round((c & 255) * f)
Swap(v) {                                          ; RGB <-> Windows BGR
    if (Type(v) = "String")
        v := Integer("0x" v)
    return ((v & 0xFF) << 16) | (v & 0xFF00) | ((v >> 16) & 0xFF)
}
Owner() => st.settings ? st.settings.Hwnd : g.Hwnd

; FCO's own color picker: a hue wheel + brightness bar, WoW's own colors one click away, your recent
; colors, a hex box and an eyedropper (pick any color off the screen). Returns "RRGGBB" or "" if
; cancelled. onChange(hex) runs when you let go of the wheel or click a color: a live preview.
PickColor(hex, onChange := 0) {
    static open := false
    if open
        return ""
    open := true
    if !RegExMatch(hex, "^[0-9A-Fa-f]{6}$")
        hex := "FFFFFF"
    hsv := HexToHsv(hex)
    p := {h: hsv.h, s: hsv.s, v: hsv.v, D: 200, res: "", done: false, old: StrUpper(hex), cur: StrUpper(hex)
        , onChange: onChange, tips: [], quiet: false}
    bgHex := Hex6(Th().bg2)
    pk := Gui("+AlwaysOnTop -Caption +ToolWindow +Owner" Owner(), "FCO Color")
    p.gui := pk, p.bgHex := bgHex
    pk.BackColor := bgHex, pk.MarginX := 0, pk.MarginY := 0
    p.title := pk.AddPicture("x0 y0 w592 h350")     ; the window's art; also what you drag it by
    pk.SetFont("s11 bold c" GOLD, TFONT)
    pk.AddText("x16 y6 w240 h22 BackgroundTrans 0x200", "Pick a color")
    p.wheel := pk.AddPicture("x14 y50 w208 h208")
    p.bar := pk.AddPicture("x228 y50 w24 h208")
    ; WoW's own colors, then the ones you used last
    px := 270, py := 46
    for grp in WowColors() {
        pk.SetFont("s8 norm c" UBright(), "Segoe UI")
        pk.AddText("x" px " y" py " w300 h15 BackgroundTrans", grp[1])
        py += 15
        for i, c in grp[2] {
            sq := pk.AddText("x" px + (i - 1) * 21 " y" py " w18 h18 Border Background" c[2])
            sq.OnEvent("Click", PickerSet.Bind(p, c[2], c[1]))
            TIPS[sq.Hwnd] := c[1] "   #" c[2], p.tips.Push(sq.Hwnd)
        }
        py += 23
    }
    pk.SetFont("s8 norm c" UBright(), "Segoe UI")
    pk.AddText("x" px " y" py " w300 h15 BackgroundTrans", "Your recent colors")
    py += 15
    rc := IniRead(F.ini, "s", "RecentColors", ""), recent := rc = "" ? [] : StrSplit(rc, ",")
    if !recent.Length
        pk.AddText("x" px " y" py " w300 h18 BackgroundTrans c8A8070", "(none yet)")
    for i, c in recent {
        if (i > 14)
            break
        sq := pk.AddText("x" px + (i - 1) * 21 " y" py " w18 h18 Border Background" c)
        sq.OnEvent("Click", PickerSet.Bind(p, c, "Recent"))
        TIPS[sq.Hwnd] := "#" c, p.tips.Push(sq.Hwnd)
    }
    ; bottom row: before / after, hex, eyedropper, name, OK, Cancel
    y := 284
    pk.SetFont("s8 norm c" UDim(), "Segoe UI")
    pk.AddText("x14 y" y - 2 " w44 h14 BackgroundTrans Center", "before")
    pk.AddText("x60 y" y - 2 " w44 h14 BackgroundTrans Center", "now")
    oldSq := pk.AddText("x14 y" y + 12 " w44 h26 Border Background" p.old)
    oldSq.OnEvent("Click", PickerSet.Bind(p, p.old, "Before"))
    TIPS[oldSq.Hwnd] := "Click to go back to the color you had", p.tips.Push(oldSq.Hwnd)
    p.now := pk.AddText("x60 y" y + 12 " w44 h26 Border Background" p.cur)
    pk.SetFont("s10 norm cFFFFFF", "Consolas")
    p.hexBox := pk.AddEdit("x120 y" y + 16 " w78 h18 -Multi -VScroll -E0x200 Background" UFieldCol() " Limit7", "#" p.cur)
    p.hexBox.OnEvent("Change", PickerHex.Bind(p))
    TIPS[p.hexBox.Hwnd] := "Type or paste a color code, like #FFD100", p.tips.Push(p.hexBox.Hwnd)
    pk.SetFont("s11 norm c" UBright(), ICONF)
    drop := pk.AddText("x208 y" y + 12 " w44 h26 Center 0x200 BackgroundTrans", Chr(0xEF3C))
    drop.OnEvent("Click", (*) => PickerDropper(p))
    TIPS[drop.Hwnd] := "Eyedropper: click anywhere on your screen to take that color (Esc or right-click = cancel)", p.tips.Push(drop.Hwnd)
    pk.SetFont("s9 norm c" UBright(), "Segoe UI")
    p.name := pk.AddText("x270 y" y + 16 " w140 h20 BackgroundTrans 0x200", "")
    pk.SetFont("s9 norm cFFFFFF", "Segoe UI Semibold")
    ok := pk.AddText("x502 y" y + 10 " w76 h30 Center 0x200 BackgroundTrans", "OK")
    ok.OnEvent("Click", (*) => (p.res := p.cur, p.done := true))
    pk.SetFont("c" UBright())
    cancel := pk.AddText("x418 y" y + 10 " w76 h30 Center 0x200 BackgroundTrans", "Cancel")
    cancel.OnEvent("Click", (*) => (p.res := "", p.done := true))
    pk.OnEvent("Escape", (*) => (p.res := "", p.done := true))
    pk.OnEvent("Close", (*) => (p.res := "", p.done := true))
    flat := Th().Clone(), flat.bg1 := flat.bg2     ; one even background, so the wheel sits on it without a box around it
    p.title.Value := "HBITMAP:" DrawFrame(592, y + 58, 34, [[112, y + 10, 90, 30, "field"]], [[208, y + 10, 44, 30], [418, y + 10, 76, 30], [502, y + 10, 76, 30, "main"]], flat)
    p.title.Move(0, 0, 592, y + 58)
    Rounded(pk)
    st.picker := p
    OnMessage(0x201, PickerDown)
    PickerUpdate(p, "open")
    pk.Show("w592 h" y + 58)
    while !p.done
        Sleep 30
    OnMessage(0x201, PickerDown, 0)
    for h in p.tips
        if TIPS.Has(h)
            TIPS.Delete(h)
    ToolTip ,,, 2
    st.picker := 0
    pk.Destroy()
    open := false
    if (p.res != "") {                             ; remember it for "Your recent colors"
        keep := [p.res]
        for c in recent
            if (c != p.res && keep.Length < 14)
                keep.Push(c)
        IniWrite Join2(keep, ","), F.ini, "s", "RecentColors"
    }
    return p.res
}

Join2(arr, sep) {
    out := ""
    for i, item in arr
        out .= (i > 1 ? sep : "") item
    return out
}

; WoW's own colors, exact (from the game's interface code: item quality, class, chat, power bar,
; quest level and faction colors).
WowColors() {
    static c := [
        ["Item quality", [["Poor", "9D9D9D"], ["Common", "FFFFFF"], ["Uncommon", "1EFF00"], ["Rare", "0070DD"], ["Epic", "A335EE"]
            , ["Legendary", "FF8000"], ["Artifact", "E6CC80"], ["Heirloom", "00CCFF"]]],
        ["Classes", [["Warrior", "C69B6D"], ["Paladin", "F48CBA"], ["Hunter", "AAD372"], ["Rogue", "FFF468"], ["Priest", "FFFFFF"]
            , ["Shaman", "0070DD"], ["Mage", "3FC7EB"], ["Warlock", "8788EE"], ["Druid", "FF7C0A"], ["Death Knight", "C41E3A"]
            , ["Monk", "00FF98"], ["Demon Hunter", "A330C9"], ["Evoker", "33937F"]]],
        ["Chat", [["Say", "FFFFFF"], ["Yell", "FF4040"], ["Whisper", "FF80FF"], ["Battle.net whisper", "00FAF6"], ["Party", "AAAAFF"]
            , ["Party leader", "76C8FF"], ["Raid", "FF7F00"], ["Raid warning", "FF4800"], ["Guild", "40FF40"], ["Officer", "40C040"]
            , ["Emote", "FF8040"], ["Channel (General, Trade)", "FFC0C0"], ["System", "FFFF00"], ["Loot / money", "00AA00"]]],
        ["Health and power bars", [["Health", "00FF00"], ["Mana", "0000FF"], ["Rage", "FF0000"], ["Energy", "FFFF00"], ["Focus", "FF8040"]
            , ["Runic power", "00D1FF"]]],
        ["Quest levels, UI and factions", [["Grey quest (trivial)", "808080"], ["Green quest (easy)", "40C040"], ["Yellow quest (normal)", "FFD100"]
            , ["Orange quest (hard)", "FF8040"], ["Red quest (very hard)", "FF1A1A"], ["Blizzard gold text", "FFD100"], ["Error red", "FF2020"]
            , ["Horde", "E60D12"], ["Alliance", "4A54E8"]]]]
    return c
}

; ---- color math (h = 0-360, s and v = 0-1) ----
HsvToRgb(h, s, v) {
    h := Mod(Mod(h, 360) + 360, 360), cc := v * s, x := cc * (1 - Abs(Mod(h / 60, 2) - 1)), m := v - cc
    i := Floor(h / 60)
    if (i = 0)
        r := cc, gg := x, b := 0
    else if (i = 1)
        r := x, gg := cc, b := 0
    else if (i = 2)
        r := 0, gg := cc, b := x
    else if (i = 3)
        r := 0, gg := x, b := cc
    else if (i = 4)
        r := x, gg := 0, b := cc
    else
        r := cc, gg := 0, b := x
    return (Round((r + m) * 255) << 16) | (Round((gg + m) * 255) << 8) | Round((b + m) * 255)
}
HsvToHex(h, s, v) => Format("{:06X}", HsvToRgb(h, s, v))
HexToHsv(hex) {
    n := Integer("0x" hex), r := ((n >> 16) & 255) / 255, gg := ((n >> 8) & 255) / 255, b := (n & 255) / 255
    mx := Max(r, gg, b), mn := Min(r, gg, b), d := mx - mn, h := 0
    if d {
        if (mx = r)
            h := 60 * Mod((gg - b) / d + 6, 6)
        else if (mx = gg)
            h := 60 * ((b - r) / d + 2)
        else
            h := 60 * ((r - gg) / d + 4)
    }
    return {h: h, s: mx ? d / mx : 0, v: mx}
}
ArcTan2(y, x) {
    static pi := 3.141592653589793
    if (x > 0)
        return ATan(y / x)
    if (x < 0)
        return ATan(y / x) + (y >= 0 ? pi : -pi)
    return y > 0 ? pi / 2 : y < 0 ? -pi / 2 : 0
}

; The hue wheel at full brightness, made once (hue = angle, saturation = distance from the middle).
WheelBitmap(D) {
    static bmp := 0, buf := 0
    if bmp
        return bmp
    GdipStart()
    buf := Buffer(D * D * 4, 0), R := D / 2, pi := 3.141592653589793
    loop D {
        yy := R - (A_Index - 0.5), row := (A_Index - 1) * D * 4
        loop D {
            xx := (A_Index - 0.5) - R, dist := Sqrt(xx * xx + yy * yy)
            if (dist > R + 0.5)
                continue
            a := dist > R - 0.5 ? Round((R + 0.5 - dist) * 255) : 255      ; soft edge
            NumPut("UInt", (a << 24) | HsvToRgb(ArcTan2(yy, xx) * 180 / pi, Min(1, dist / R), 1), buf, row + (A_Index - 1) * 4)
        }
    }
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", D, "Int", D, "Int", D * 4, "Int", 0x26200A, "Ptr", buf.Ptr, "Ptr*", &bmp)
    return bmp
}

; Redraw the wheel (dimmed to the brightness, with a ring on the color), the brightness bar and the rest.
PickerUpdate(p, why, exact := "") {
    D := p.D, R := D / 2, pi := 3.141592653589793, bgc := 0xFF000000 | Integer("0x" p.bgHex)
    p.cur := exact != "" ? StrUpper(exact) : HsvToHex(p.h, p.s, p.v)   ; exact = keep a picked code as is
    ; wheel
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", D + 8, "Int", D + 8, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &cv := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", cv, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", gr, "UInt", bgc)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", gr, "Int", 4)
    DllCall("gdiplus\GdipDrawImageRectI", "Ptr", gr, "Ptr", WheelBitmap(D), "Int", 4, "Int", 4, "Int", D, "Int", D)
    if (p.v < 1) {
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", Round((1 - p.v) * 255) << 24, "Ptr*", &br := 0)
        DllCall("gdiplus\GdipFillEllipse", "Ptr", gr, "Ptr", br, "Float", 4, "Float", 4, "Float", D, "Float", D)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    }
    mx := 4 + R + Cos(p.h * pi / 180) * p.s * R, my := 4 + R - Sin(p.h * pi / 180) * p.s * R
    for pen in [[0xFF000000, 4], [0xFFFFFFFF, 2]] {
        DllCall("gdiplus\GdipCreatePen1", "UInt", pen[1], "Float", pen[2], "Int", 2, "Ptr*", &pn := 0)
        DllCall("gdiplus\GdipDrawEllipse", "Ptr", gr, "Ptr", pn, "Float", mx - 6, "Float", my - 6, "Float", 12, "Float", 12)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pn)
    }
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", cv, "Ptr*", &hb := 0, "UInt", bgc)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", cv)
    p.wheel.Value := "HBITMAP:" hb
    ; brightness bar: full color at the top, black at the bottom
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 24, "Int", D + 8, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &cv := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", cv, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", gr, "UInt", bgc)
    p1 := Buffer(8), p2 := Buffer(8)
    NumPut("Int", 0, "Int", 3, p1), NumPut("Int", 0, "Int", D + 5, p2)
    DllCall("gdiplus\GdipCreateLineBrushI", "Ptr", p1, "Ptr", p2, "UInt", 0xFF000000 | HsvToRgb(p.h, p.s, 1), "UInt", 0xFF000000, "Int", 0, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillRectangleI", "Ptr", gr, "Ptr", br, "Int", 4, "Int", 4, "Int", 16, "Int", D)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    ly := 4 + Round((1 - p.v) * D)
    for pen in [[0xFF000000, 5], [0xFFFFFFFF, 2]] {
        DllCall("gdiplus\GdipCreatePen1", "UInt", pen[1], "Float", pen[2], "Int", 2, "Ptr*", &pn := 0)
        DllCall("gdiplus\GdipDrawLineI", "Ptr", gr, "Ptr", pn, "Int", 1, "Int", ly, "Int", 22, "Int", ly)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pn)
    }
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", cv, "Ptr*", &hb := 0, "UInt", bgc)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", cv)
    p.bar.Value := "HBITMAP:" hb
    ; preview, hex box
    p.now.Opt("Background" p.cur), p.now.Redraw()
    if (why != "typed") {
        p.quiet := true
        p.hexBox.Value := "#" p.cur
        p.quiet := false
    }
    if (why != "open" && why != "drag" && p.onChange)
        p.onChange.Call(p.cur)
}

PickerSet(p, hex, name, *) {
    hsv := HexToHsv(hex)
    p.h := hsv.h, p.s := hsv.s, p.v := hsv.v
    PickerUpdate(p, "set", hex)
    p.name.Value := name = "Recent" ? "" : name
}

PickerHex(p, *) {
    if p.quiet
        return
    if !RegExMatch(Trim(p.hexBox.Value), "^#?([0-9A-Fa-f]{6})$", &m)
        return
    hsv := HexToHsv(m[1])
    p.h := hsv.h, p.s := hsv.s, p.v := hsv.v
    PickerUpdate(p, "typed", m[1])
    p.name.Value := ""
}

; Left mouse down inside the picker: drag on the wheel / the bar, or move the window by its background.
PickerDown(wParam, lParam, msg, hwnd) {
    p := st.HasOwnProp("picker") ? st.picker : 0
    if !p
        return
    if (hwnd = p.gui.Hwnd || hwnd = p.title.Hwnd) {
        PostMessage 0xA1, 2, , , "ahk_id " p.gui.Hwnd
        return 0
    }
    if (hwnd != p.wheel.Hwnd && hwnd != p.bar.Hwnd)
        return
    CoordMode "Mouse", "Screen"
    WinGetPos &ox, &oy, , , hwnd
    onWheel := hwnd = p.wheel.Hwnd, lastX := "", lastY := "", R := p.D / 2
    if (onWheel && p.v < 0.15)                     ; picking a hue on black: make it visible
        p.v := 1
    loop {
        MouseGetPos &mx, &my
        if (mx != lastX || my != lastY) {
            lastX := mx, lastY := my
            if onWheel {
                dx := mx - ox - 4 - R, dy := R - (my - oy - 4)
                p.h := Mod(ArcTan2(dy, dx) * 180 / 3.141592653589793 + 360, 360), p.s := Min(1, Sqrt(dx * dx + dy * dy) / R)
            } else
                p.v := Max(0, Min(1, 1 - (my - oy - 4) / p.D))
            p.name.Value := ""
            PickerUpdate(p, "drag")
        }
        if !GetKeyState("LButton", "P")
            break
        Sleep 15
    }
    PickerUpdate(p, "let go")
    return 0
}

; Eyedropper: a see-through cover catches the click (it never reaches the game); a small lens next to
; the mouse shows the color under it. Click = take it, Esc or right-click = cancel.
PickerDropper(p) {
    p.gui.Hide()
    cover := Gui("+AlwaysOnTop -Caption +ToolWindow", "FCO Eyedropper")
    cover.BackColor := "000000"
    cover.Show("x0 y0 w" A_ScreenWidth " h" A_ScreenHeight " NoActivate")
    WinSetTransparent 1, cover
    lens := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border", "FCO Eyedropper")
    lens.BackColor := "101010", lens.MarginX := 0, lens.MarginY := 0
    sq := lens.AddText("x4 y4 w34 h34 Border Background000000")
    lens.SetFont("s10 norm cFFFFFF", "Consolas")
    lab := lens.AddText("x44 y4 w84 h16", "")
    lens.SetFont("s8 norm cAAAAAA", "Segoe UI")
    lens.AddText("x44 y22 w84 h16", "click = take it")
    for wn in [cover, lens]
        DllCall("SetWindowDisplayAffinity", "Ptr", wn.Hwnd, "UInt", 0x11)   ; never in the color it reads
    lens.Show("x0 y0 w132 h42 NoActivate")
    CoordMode "Mouse", "Screen"
    CoordMode "Pixel", "Screen"
    cross := DllCall("LoadCursor", "Ptr", 0, "Ptr", 32515, "Ptr")
    KeyWait "LButton"
    got := "", t0 := A_TickCount, last := ""
    loop {
        MouseGetPos &mx, &my
        DllCall("SetCursor", "Ptr", cross)
        try hx := SubStr(PixelGetColor(mx, my), 3)
        catch
            hx := "000000"
        if (hx != last) {
            last := hx
            sq.Opt("Background" hx), sq.Redraw()
            lab.Value := "#" hx
        }
        lx := mx + 24 + 132 > A_ScreenWidth ? mx - 24 - 132 : mx + 24
        ly := my + 24 + 42 > A_ScreenHeight ? my - 24 - 42 : my + 24
        lens.Move(lx, ly)
        if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P") || A_TickCount - t0 > 60000)
            break
        if GetKeyState("LButton", "P") {
            got := hx
            KeyWait "LButton"
            break
        }
        Sleep 16
    }
    cover.Destroy(), lens.Destroy()
    p.gui.Show()
    if (got != "")
        PickerSet(p, got, "From your screen")
}

; Windows' own font picker: any font installed on this PC. Returns {face, size, color} or "".
PickFont(face, size, colorHex := "") {
    lf := Buffer(92, 0)
    NumPut("Int", -Round(size * A_ScreenDPI / 72), lf, 0)
    StrPut(face, lf.Ptr + 28, 32, "UTF-16")
    cf := Buffer(A_PtrSize = 8 ? 104 : 60, 0)
    NumPut("UInt", cf.Size, cf, 0)
    NumPut("Ptr", Owner(), cf, A_PtrSize)
    NumPut("Ptr", lf.Ptr, cf, A_PtrSize * 3)
    NumPut("UInt", 0x1 | 0x40 | 0x800000 | (colorHex != "" ? 0x100 : 0), cf, A_PtrSize * 4 + 4)
    if (colorHex != "")
        NumPut("UInt", Swap(colorHex), cf, A_PtrSize * 4 + 8)
    if !DllCall("comdlg32\ChooseFontW", "Ptr", cf)
        return ""
    return {face: StrGet(lf.Ptr + 28, 32, "UTF-16"), size: Max(6, NumGet(cf, A_PtrSize * 4, "Int") // 10)
        , color: colorHex != "" ? Format("{:06X}", Swap(NumGet(cf, A_PtrSize * 4 + 8, "UInt"))) : ""}
}

SetS(key, val) {
    S[key] := val
    IniWrite val, F.ini, "s", key
}


; The color a swatch shows: a theme color shows the current theme's (built-in themes included).
SwatchHex(key) {
    static props := Map("CAcc1", "acc1", "CAcc2", "acc2", "CBg1", "bg1", "CBg2", "bg2", "CBtn1", "btn1", "CBtn2", "btn2"
        , "CTrim", "trim", "CGold", "gold", "CText", "text", "CInset", "inset")
    if (!props.Has(key) || S["Theme"] = "Custom")
        return S[key]
    v := Th().%props[key]%
    return Type(v) = "Integer" ? Hex6(v) : v
}

PickSetting(key, sw, *) {
    madeCustom := false
    if (SubStr(key, 1, 1) = "C" && S["Theme"] != "Custom")   ; built-in themes stay as they are: work on a copy
        CustomizeQuiet(), madeCustom := true
    old := S[key]
    live(hx) {                                     ; preview while the picker is open (saved only on OK)
        S[key] := hx
        try sw.Opt("Background" hx), sw.Redraw()
        ApplyLook()
        if st.settings
            DrawSettingsFrame(st.curPage)
    }
    hex := PickColor(old, live)
    if (hex = "") {
        live(old)
        if madeCustom
            RebuildSettings()
        return
    }
    SetS(key, hex)
    live(hex)
    if (SubStr(key, 1, 1) = "C" && !madeCustom)    ; titles, switches and text show the new color too
        RebuildSettings()
    if madeCustom {                                ; the page now shows the Custom theme
        RebuildSettings()
        Tip("Your theme was copied into a Custom theme, so the built-in one stays as it was.")
    }
}

ChooseUniFont() {
    r := PickFont(S["UniFont"], S["UniSize"], S["UniColor"])
    if !r
        return
    SetS("UniFont", r.face), SetS("UniSize", r.size), SetS("UniColor", r.color)
    SetS("Universal", 1)
    SetTxt(st.uniFontLbl, "Font: " r.face ", " r.size)
    if st.swatches.Has("UniColor")
        st.swatches["UniColor"].Opt("Background" r.color), st.swatches["UniColor"].Redraw()
    if st.cycleVals.Has("UniSize")
        SetTxt(st.cycleVals["UniSize"], CycleText("UniSize"))
    ApplyLook()
}

ChooseThemeFont() {
    if (S["Theme"] != "Custom")
        CustomizeQuiet()
    r := PickFont(S["CFont"], 12)
    if !r
        return
    SetS("CFont", r.face)
    ApplyLook(), RebuildSettings()
}

ResetText() {
    for k in ["Universal", "UniFont", "UniSize", "UniColor", "UniBg", "FontSize"]
        SetS(k, DEF[k])
    ApplyLook(), RebuildSettings()
}

; Copies the current theme into the editable Custom theme.
CustomizeQuiet() {                                 ; copy the current theme into the Custom theme
    t := Th()
    for k, v in Map("CAcc1", t.acc1, "CAcc2", t.acc2, "CBg1", t.bg1, "CBg2", t.bg2, "CBtn1", t.btn1, "CBtn2", t.btn2, "CTrim", t.trim)
        SetS(k, Hex6(v))
    SetS("CGold", t.gold), SetS("CText", t.text), SetS("CInset", t.inset), SetS("CFont", t.font)
    SetS("Theme", "Custom")
    ApplyLook()
}


; A big view of one photo inside FCO. Click anywhere (or Esc) to close it.
Enlarge(num, *) {
    if !FileExist(PhotoPath(num))
        return
    w := Round(A_ScreenWidth * 0.9), h := Round(A_ScreenHeight * 0.9)
    if (w * 9 / 16 > h)
        w := Round(h * 16 / 9)
    else
        h := Round(w * 9 / 16)
    eg := Gui("+AlwaysOnTop -Caption +ToolWindow +Border", "FCO Photo")
    eg.BackColor := "000000", eg.MarginX := 0, eg.MarginY := 0
    pic := eg.AddPicture("x0 y0 w" w " h" h, PhotoPath(num))
    eg.SetFont("s12 bold cFFFFFF", TFONT)
    badge := eg.AddText("x" w - 70 " y8 w60 h26 Center 0x200 Background8E1B12", "#" num)
    closeIt := (*) => eg.Destroy()
    pic.OnEvent("Click", closeIt), badge.OnEvent("Click", closeIt), eg.OnEvent("Escape", closeIt)
    eg.Show("w" w " h" h " Center")
}

; ---------------- help, Claude, show key ----------------

ClaudeExe() {
    if FileExist(EnvGet("USERPROFILE") "\.local\bin\claude.exe")
        return true
    try return RunWait(A_ComSpec ' /c where claude >nul 2>nul',, "Hide") = 0
    return false
}

StartClaude() {
    if ClaudeAlive()
        return Tip("Claude is already listening.")
    if S["AutoClaude"]                             ; auto-Claude is on: (re)start the background one, no window
        return StartHelper() ? Tip("Starting background Claude…") : 0
    if !ClaudeExe() {
        if AskYes("Claude Code isn't installed on this PC. It's the part that answers you (needs a Claude Pro or Max plan).`n`nOpen the Claude Code page to install it?", "Open the page", "Not now")
            OpenUrl("https://claude.com/claude-code")
        return
    }
    Run A_ComSpec ' /k title FCO - Claude (keep this open) && cd /d "' DIR '" && claude "Read CLAUDE.md and start listening to the overlay."', DIR
    Tip("Starting Claude. The first time it asks to trust this folder: choose Yes.")
}

ApplyShowKey() {
    static cur := ""
    keys := Map("Ctrl + ``", "^SC029", "Ctrl + Space", "^Space", "Alt + Z", "!z", "F12", "F12")
    if (cur != "")
        try Hotkey cur, "Off"
    cur := keys.Has(S["ShowKey"]) ? keys[S["ShowKey"]] : ""
    if (cur != "")
        Hotkey cur, (*) => (SetScrollLockState(GetKeyState("ScrollLock", "T") ? "Off" : "On"), Follow()), "On"
}

; ---------------- out of Claude usage: grey the panel out and count down to the reset ----------------
; Claude can't speak once its limit is hit, so FCO reads Claude Code's own log on this PC instead.
Limited() => st.limitUntil != "" && DateDiff(st.limitUntil, A_Now, "Seconds") > 0

LimitCheck() {
    static lastFile := "", lastSize := -1
    newest := "", nt := ""
    Loop Files EnvGet("USERPROFILE") "\.claude\projects\*", "D"
        Loop Files A_LoopFileFullPath "\*.jsonl"
            if (nt = "" || A_LoopFileTimeModified > nt)    ; the first file has nothing to compare with
                nt := A_LoopFileTimeModified, newest := A_LoopFileFullPath
    if (newest = "")
        return
    sz := FileGetSize(newest)
    if (newest = lastFile && sz = lastSize)
        return
    lastFile := newest, lastSize := sz
    was := Limited()
    st.limitUntil := ""
    try {
        fh := FileOpen(newest, "r", "UTF-8"), fh.Pos := Max(0, sz - 262144), tail := fh.Read(), fh.Close()
    } catch
        return
    lines := StrSplit(tail, "`n"), i := lines.Length
    while (i >= 1) {
        ln := lines[i--]
        if !InStr(ln, '"type":"assistant"')
            continue
        if InStr(ln, '"error":"rate_limit"') {
            if RegExMatch(ln, '"resetsAt":(\d{9,11})', &ra)          ; exact reset time (Unix seconds, UTC)
                st.limitUntil := DateAdd(DateAdd("19700101000000", ra[1] + 0, "Seconds"), DateDiff(A_Now, A_NowUTC, "Minutes"), "Minutes")
            else if RegExMatch(ln, '"timestamp":"([^"]+)"', &ts)
                && RegExMatch(ln, 'resets (?:([A-Z][a-z]{2}) (\d{1,2}),? )?(\d{1,2})(?::(\d\d))?\s*(am|pm)', &r)
                st.limitUntil := ResetTime(ts[1], r)
        }
        break                                      ; only Claude's latest answer counts
    }
    if (was && !Limited())
        st.limitBack := false                      ; Claude answered again: all good
    LimitShow()
}

ResetTime(iso, r) {
    utc := RegExReplace(SubStr(iso, 1, 19), "[-T:]")
    loc := DateAdd(utc, Round(DateDiff(A_Now, A_NowUTC, "Seconds") / 60), "Minutes")
    h := Mod(r[3] + 0, 12) + (r[5] = "pm" ? 12 : 0), mi := r[4] != "" ? r[4] + 0 : 0
    if (r[1] != "") {
        mon := (InStr("JanFebMarAprMayJunJulAugSepOctNovDec", r[1]) - 1) // 3 + 1, y := SubStr(loc, 1, 4) + 0
        t := Format("{:04}{:02}{:02}{:02}{:02}00", y, mon, r[2], h, mi)
        return t < loc ? Format("{:04}", y + 1) SubStr(t, 5) : t
    }
    t := SubStr(loc, 1, 8) Format("{:02}{:02}00", h, mi)
    return t <= loc ? DateAdd(t, 1, "Days") : t
}

LimitShow() {
    if Limited() {
        st.limitBack := true                       ; when the timer ends, offer to resume
        s := DateDiff(st.limitUntil, A_Now, "Seconds")
        LimitDraw("Claude is out of usage", Format("{}:{:02}:{:02}", s // 3600, Mod(s, 3600) // 60, Mod(s, 60))
            , "Back at " FormatTime(st.limitUntil, "h:mm tt") ". Your chat and photos are safe.")
    } else if (st.limitBack && !ClaudeAlive())
        LimitDraw("Claude has usage again", "Ready", "Click here to wake Claude up")
    else {
        st.limitBack := false
        if st.limG
            st.limG.Hide()
    }
}

LimitDraw(top, big, small) {
    if !st.shown || st.collapsed {
        if st.limG
            st.limG.Hide()
        return
    }
    if !st.limG {
        lw := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner" g.Hwnd, "FCO Limit")
        lw.BackColor := "141414", lw.MarginX := 0, lw.MarginY := 0
        lw.SetFont("s11 norm cC8C8C8", "Segoe UI")
        st.limT1 := lw.AddText("x0 y0 w10 h24 Center BackgroundTrans", "")
        lw.SetFont("s30 bold cFFFFFF", "Segoe UI")
        st.limT2 := lw.AddText("x0 y0 w10 h56 Center BackgroundTrans", "")
        lw.SetFont("s9 norm c9A9A9A", "Segoe UI")
        st.limT3 := lw.AddText("x0 y0 w10 h40 Center BackgroundTrans", "")
        for c in [st.limT1, st.limT2, st.limT3]
            c.OnEvent("Click", LimitClick)
        st.limG := lw
    }
    g.GetPos(&x, &y, &w, &h)
    tH := Round(30 * ScaleF()), lw := st.limG, cy := (h - tH) // 2 - 60
    st.limT1.Move(0, cy, w - 8), st.limT2.Move(0, cy + 26, w - 8), st.limT3.Move(10, cy + 86, w - 28)
    SetTxt(st.limT1, top), SetTxt(st.limT2, big), SetTxt(st.limT3, small)
    lw.Show("x" x + 4 " y" y + tH + 2 " w" w - 8 " h" h - tH - 6 " NoActivate")
    WinSetTransparent 225, lw
}

LimitClick(*) {
    if Limited()
        return
    st.limitBack := false, st.limG.Hide()
    StartClaude()
}

; ---------------- volume mixes (Windows volume mixer: main volume + each app) ----------------
; Up to 5 saved mixes in mixes.ini: [V1] Name=Game Mix, Master=80, MasterMute=0, Apps=Wow.exe=100/0|Discord.exe=35/0
; Talks to Windows' own audio (Core Audio) directly: nothing is sent to any game, no Claude usage.
GuidBuf(s) {
    static cache := Map()
    if !cache.Has(s)
        cache[s] := Buffer(16), DllCall("ole32\CLSIDFromString", "Str", s, "Ptr", cache[s], "HRESULT")
    return cache[s]
}
AudioEnum() => ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")

MasterVol() {                                      ; the main volume of the default playback device
    ComCall(4, AudioEnum(), "Int", 0, "Int", 0, "Ptr*", &dev := 0)
    dev := ComValue(13, dev)
    ComCall(3, dev, "Ptr", GuidBuf("{5CDF2C82-841E-4546-9722-0CF74078229A}"), "UInt", 23, "Ptr", 0, "Ptr*", &ev := 0)
    return ComValue(13, ev)
}

; Every app's audio session on every active playback (flow 0) or recording (flow 1) device.
AudioSessions(flow := 0) {
    out := []
    ComCall(3, AudioEnum(), "Int", flow, "UInt", 1, "Ptr*", &col := 0)
    col := ComValue(13, col)
    ComCall(3, col, "UInt*", &nd := 0)
    loop nd {
        try {
            ComCall(4, col, "UInt", A_Index - 1, "Ptr*", &dev := 0)
            dev := ComValue(13, dev)
            ComCall(3, dev, "Ptr", GuidBuf("{77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F}"), "UInt", 23, "Ptr", 0, "Ptr*", &mgr := 0)
            mgr := ComValue(13, mgr)
            ComCall(5, mgr, "Ptr*", &se := 0)
            se := ComValue(13, se)
            ComCall(3, se, "Int*", &ns := 0)
            loop ns {
                try {
                    ComCall(4, se, "Int", A_Index - 1, "Ptr*", &ctl := 0)
                    ctl := ComValue(13, ctl)
                    c2 := ComObjQuery(ctl, "{bfb7ff88-7239-4fc9-8fa2-07c950be9c6d}")
                    isSys := ComCall(15, c2, "Int") = 0
                    ComCall(14, c2, "UInt*", &pid := 0, "Int")
                    exe := isSys ? "System sounds" : ""
                    if (!isSys && pid)
                        try exe := ProcessGetName(pid)
                    if (exe = "")
                        continue
                    ComCall(3, ctl, "Int*", &state := 0)      ; 0 inactive, 1 active (sound flowing), 2 gone
                    out.Push({exe: exe, state: state, sv: ComObjQuery(ctl, "{87CE5498-68D6-44E5-9215-6DA47EF883D8}")})
                }
            }
        }
    }
    return out
}

MixerSnapshot() {
    try {
        ev := MasterVol()
        ComCall(9, ev, "Float*", &mv := 0), ComCall(15, ev, "Int*", &mm := 0)
        apps := Map(), apps.CaseSense := false
        for s in AudioSessions(0) {
            if (s.state = 2 || apps.Has(s.exe))
                continue
            ComCall(4, s.sv, "Float*", &v := 0), ComCall(6, s.sv, "Int*", &mu := 0)
            apps[s.exe] := {v: Round(v * 100), m: mu ? 1 : 0}
        }
        return {master: Round(mv * 100), mute: mm ? 1 : 0, apps: apps}
    } catch as e {
        LogError(e, 0)
        return 0
    }
}

LoadMix(n) {
    sec := "V" n
    name := IniRead(F.mixes, sec, "Name", "")
    if (name = "")
        return 0
    return {n: n, name: name, master: IniRead(F.mixes, sec, "Master", 50) + 0, mute: IniRead(F.mixes, sec, "MasterMute", 0) + 0
        , apps: IniRead(F.mixes, sec, "Apps", ""), saved: IniRead(F.mixes, sec, "Saved", "")}
}

MixApps(s) {                                       ; "Wow.exe=100/0|..." -> Map(exe -> {v, m})
    out := Map(), out.CaseSense := false
    for part in StrSplit(s, "|")
        if RegExMatch(part, "^(.+)=(\d+)/(\d)$", &m)
            out[m[1]] := {v: m[2] + 0, m: m[3] + 0}
    return out
}

MixName(n, maxLen := 0) {                          ; "V2 Discord Call" (or "V2 (empty)")
    n := RegExReplace(n, "\D") + 0
    mx := LoadMix(n), t := mx ? mx.name : "(empty)"
    if (maxLen && StrLen(t) > maxLen)
        t := SubStr(t, 1, maxLen - 1) "…"
    return "V" n " " t
}

MixRow(n) {                                        ; refresh one row on the Volume settings page
    if !(st.settings && st.HasOwnProp("mixLbls") && st.mixLbls.Has(n))
        return
    mx := LoadMix(n), lb := st.mixLbls[n]
    lb.SetFont(mx ? "c" GOLD : "c8A7A60")
    SetTxt(lb, mx ? mx.name : "(empty)")
    tip := "Click to rename"
    if mx {
        tip := mx.name "   (saved " mx.saved ")`nMain volume " mx.master "%" (mx.mute ? " (muted)" : "")
        for exe, a in MixApps(mx.apps)
            tip .= "`n" RegExReplace(exe, "i)\.exe$") "  " a.v "%" (a.m ? " (muted)" : "")
        tip .= "`n`nType [V" n "] or [" mx.name "] to use it.  Click the name to rename."
    }
    Hint(lb, tip), lb.uOff := mx ? GOLD : "8A7A60", st.setTips.Push(lb.Hwnd)
    for k in ["CallMix", "NoCallMix"]
        if st.cycleVals.Has(k)
            try SetTxt(st.cycleVals[k], CycleText(k))
}

BadMixName(name) => RegExMatch(name, "i)^(?:[PV]\s*#?\s*\d+|photo.*|shot|clear.*|profile.*|mark.*)$")

AskMixName(n, cur) {
    loop {
        name := Trim(RegExReplace(AskText("Name for this mix, for example Game Mix or Discord Call.`n`nType [V" n "] or [its name] in FCO to switch to it.", cur = "" ? "Mix " n : cur, "Volume mix V" n), "[\[\]|=\r\n]"))
        if (name = "")
            return ""
        if BadMixName(name) {
            SayBox("`"" name "`" is a command FCO already uses. Pick another name.", "Volume mix"), cur := name
            continue
        }
        taken := 0
        loop 5
            if (A_Index != n && (o := LoadMix(A_Index)) && o.name = name)
                taken := A_Index
        if taken {
            SayBox("V" taken " is already called `"" name "`". Pick another name.", "Volume mix"), cur := name
            continue
        }
        return name
    }
}

SaveMix(n) {
    old := LoadMix(n)
    if old && !AskYes("Replace V" n " `"" old.name "`" with your volume mixer as it is now?", "Replace", "Cancel", , "Volume mix")
        return
    name := AskMixName(n, old ? old.name : "")
    if (name = "")
        return
    snap := MixerSnapshot()
    if !snap
        return Tip("Couldn't read the Windows volume mixer. Nothing saved.")
    apps := ""
    for exe, a in snap.apps
        apps .= (apps = "" ? "" : "|") exe "=" a.v "/" a.m
    sec := "V" n
    IniWrite name, F.mixes, sec, "Name"
    IniWrite snap.master, F.mixes, sec, "Master"
    IniWrite snap.mute, F.mixes, sec, "MasterMute"
    IniWrite apps, F.mixes, sec, "Apps"
    IniWrite FormatTime(, "yyyy-MM-dd HH:mm"), F.mixes, sec, "Saved"
    MixRow(n)
    Tip("Saved V" n " " name ": main volume " snap.master "% + " snap.apps.Count " app" (snap.apps.Count = 1 ? "" : "s") ".")
}

RenameMix(n) {
    mx := LoadMix(n)
    if !mx
        return SaveMix(n)                          ; empty slot: clicking the name saves one
    name := AskMixName(n, mx.name)
    if (name = "" || name = mx.name)
        return
    IniWrite name, F.mixes, "V" n, "Name"
    MixRow(n)
}

ClearMix(n) {
    mx := LoadMix(n)
    if !mx || !AskYes("Clear V" n " `"" mx.name "`"?", "Clear", "Keep it", , "Volume mix")
        return
    IniDelete F.mixes, "V" n
    MixRow(n)
}

ApplyMix(n, why := "") {
    n := RegExReplace(n, "\D") + 0
    mx := LoadMix(n)
    if !mx {
        Tip("V" n " is empty. Save it first: Settings > Volume.")
        return false
    }
    want := MixApps(mx.apps), hit := Map(), hit.CaseSense := false
    try {
        ev := MasterVol()
        ComCall(7, ev, "Float", mx.master / 100, "Ptr", 0)
        ComCall(14, ev, "Int", mx.mute, "Ptr", 0)
        for s in AudioSessions(0)
            if (s.state != 2 && want.Has(s.exe)) {
                a := want[s.exe]
                ComCall(3, s.sv, "Float", a.v / 100, "Ptr", 0), ComCall(5, s.sv, "Int", a.m, "Ptr", 0)
                hit[s.exe] := 1
            }
    } catch as e {
        LogError(e, 0)
        Tip("Couldn't change the Windows volume mixer.")
        return false
    }
    AddHist("Note", "🔊 Volume: V" n " " mx.name (why != "" ? " (" why ")" : "") ". Main " mx.master "%, " hit.Count " of " want.Count " saved apps set (apps that aren't open are skipped).")
    Tip("🔊 " mx.name)
    return true
}

; [V2], [Game Mix] (and with "Commands without brackets": V2 anywhere, or a whole message that is a mix name).
; Switches the mix and takes the command out of the message; whatever text is left still goes to Claude.
RunMixCommands(text, &did) {
    did := false
    names := Map(), names.CaseSense := false
    loop 5
        if (mx := LoadMix(A_Index))
            names[mx.name] := A_Index
    if (S["NoBrackets"] && names.Has(Trim(text, " .!"))) {
        did := ApplyMix(names[Trim(text, " .!")]) || true
        return ""
    }
    pat := "i)\[\s*([^\[\]]{1,40}?)\s*\]" (S["NoBrackets"] ? "|(?<![\w\[#])V#?([1-5])\b" : "")
    out := "", pos := 1
    while (p := RegExMatch(text, pat, &m, pos)) {
        out .= SubStr(text, pos, p - pos), pos := p + m.Len
        n := 0
        if (m[1] != "") {
            if RegExMatch(m[1], "i)^V\s*#?\s*([1-5])$", &v)
                n := v[1] + 0
            else if names.Has(m[1])
                n := names[m[1]]
        } else
            n := m[2] + 0
        if !n {
            out .= m[0]                            ; not a volume command ([P2], [profile...]): keep it
            continue
        }
        ApplyMix(n), did := true
    }
    return did ? Trim(RegExReplace(out SubStr(text, pos), " {2,}", " ")) : text
}

; Voice calls: an app on the list has an ACTIVE microphone session = you're in a call.
CallApps() => "|discord.exe|discordptb.exe|discordcanary.exe|teams.exe|ms-teams.exe|zoom.exe|skype.exe|ts3client_win64.exe|teamspeak.exe|mumble.exe|slack.exe|"
InVoiceCall() {
    try for s in AudioSessions(1)
        if (s.state = 1 && InStr(CallApps(), "|" StrLower(s.exe) "|"))
            return true
    return false
}

CallWatch() {
    static inCall := -1, last := -1, same := 0
    if !S["AutoCallSwitch"] {
        inCall := -1, last := -1, same := 0
        return
    }
    now := InVoiceCall()
    same := now = last ? same + 1 : 1, last := now
    if (same < 2 || now = inCall)                  ; must hold for 2 checks (about 4 s): no flip-flopping
        return
    first := inCall = -1, inCall := now
    if (first && !now)                             ; FCO just started outside a call: leave the volume alone
        return
    ApplyMix(now ? S["CallMix"] : S["NoCallMix"], now ? "voice call started" : "voice call ended")
}

; ---------------- auto-Claude: a background Claude that starts and stops with FCO ----------------
HelperPid() {
    try pid := Trim(FileRead(DIR "\helper.pid"), " `t`r`n")
    catch
        return 0
    try return (IsInteger(pid) && ProcessExist(pid) && ProcessGetName(pid) = "powershell.exe") ? pid + 0 : 0
    return 0
}

StartHelper(quiet := false) {
    if HelperPid()
        return true
    live := S["LiveClaude"] && FileExist(DIR "\ClaudeLive.ps1") && FileExist(DIR "\live-prompt.txt")
    if (!live && !FileExist(DIR "\ClaudeHelper.ps1")) {
        if !quiet
            Tip("ClaudeHelper.ps1 is missing from the FCO folder. Update or reinstall FCO.")
        return false
    }
    if !ClaudeExe() {
        if !quiet && AskYes("The live connection needs Claude Code. It's the part that answers you (needs a Claude Pro or Max plan).`n`nSet it up now?", "Set it up", "Not now")
            SetupClaude()
        return false
    }
    if ClaudeAlive() {                             ; a Claude window is already listening: don't answer twice
        if !quiet
            Tip("A Claude window is already listening to FCO, so background Claude isn't needed right now.")
        return true
    }
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR (live ? '\ClaudeLive.ps1"' : '\ClaudeHelper.ps1"'), DIR, "Hide"
    return true
}

StopHelper() {
    if (pid := HelperPid()) {
        try for p in ComObjGet("winmgmts:").ExecQuery("SELECT ProcessId FROM Win32_Process WHERE ParentProcessId=" pid)
            try ProcessClose p.ProcessId           ; the Claude that may be answering right now
        try ProcessClose pid
    }
    try FileDelete DIR "\helper.pid"
    try FileDelete F.alive                         ; "Claude listening" goes off right away
}

HelperStatus() {
    if !(st.settings && st.HasOwnProp("acStatus"))
        return
    inst := ClaudeExe()
    logged := FileExist(EnvGet("USERPROFILE") "\.claude\.credentials.json") || EnvGet("ANTHROPIC_API_KEY") != ""
    run := HelperPid()
    t := "Claude Code: " (!inst ? "not installed (press Set up Claude)" : logged ? "installed, logged in" : "installed, not logged in (press Set up Claude)")
       . "`nConnection: " (run ? (ClaudeAlive() ? "running, listening" : "starting…") : ClaudeAlive() ? "not needed (a Claude window is listening)" : "stopped")
    try SetTxt(st.acStatus, t)
}

SetupClaude() {
    if !FileExist(DIR "\SetupClaude.ps1")
        return Tip("SetupClaude.ps1 is missing from the FCO folder. Update or reinstall FCO.")
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' DIR '\SetupClaude.ps1"', DIR
}

; ---------------- power menu + running as administrator ----------------
AdminTaskExists() {
    try return RunWait('schtasks.exe /query /tn "FCO Admin"',, "Hide") = 0
    return false
}

; Starts FCO again through the "FCO Admin" task (as administrator, no Windows prompt) and quits this one.
RelaunchAdmin(save := true) {
    global FCO_MUTEX, KEEP_LIB
    if save
        try SavePos()
    if FCO_MUTEX
        DllCall("CloseHandle", "Ptr", FCO_MUTEX), FCO_MUTEX := 0      ; let the new FCO start
    ok := false
    try ok := RunWait('schtasks.exe /run /tn "FCO Admin"',, "Hide") = 0
    if ok {
        KEEP_LIB := true                           ; photos stay: the new FCO picks them up
        ExitApp
    }
    FCO_MUTEX := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "Local\ForeverClaudeOverlay", "Ptr")
    return false
}

; Makes FCO always start as administrator (one Windows prompt now, none later), or restarts it as admin.
AdminFix(reason := "") {
    if A_IsAdmin {                                 ; already admin (e.g. Run as administrator): just make it stick
        if !AdminTaskExists() && FileExist(DIR "\AdminSetup.ps1")
            try RunWait 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\AdminSetup.ps1"', DIR, "Hide"
        return Tip(AdminTaskExists() ? "FCO runs as administrator and will always start that way." : "FCO is running as administrator.")
    }
    head := reason != "" ? reason "`n`n" : ""
    if AdminTaskExists() {
        if AskYes(head "Restart FCO as administrator now? Windows won't ask for permission.", "Restart FCO", "Not now", , "Administrator")
            RelaunchAdmin() || Tip("Couldn't restart FCO as administrator.")
        return
    }
    if !AskYes(head "FCO isn't running as administrator. Restart and Shut down in the power menu need it.`n`nSet FCO to always start as administrator? Windows asks for permission once now; after that FCO starts as admin by itself, no prompts.`n`nTurn it off any time: Settings > General.", "Set it up", "Not now", , "Administrator")
        return
    if !FileExist(DIR "\AdminSetup.ps1")
        return Tip("AdminSetup.ps1 is missing. Update or reinstall FCO.")
    try RunWait '*RunAs powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\AdminSetup.ps1"', DIR, "Hide"
    catch
        return Tip("Cancelled: Windows permission wasn't given.")
    if !AdminTaskExists()
        return Tip("Setting up admin didn't work. Try again, or start FCO with right-click > Run as administrator.")
    SetS("RunAsAdmin", 1)
    RelaunchAdmin()
}

AdminOff() {
    if !AdminTaskExists()
        return
    try {
        if A_IsAdmin
            RunWait 'schtasks.exe /delete /tn "FCO Admin" /f',, "Hide"
        else
            RunWait '*RunAs powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\AdminSetup.ps1" -Remove', DIR, "Hide"
    }
    Tip(AdminTaskExists() ? "Couldn't turn it off (Windows permission wasn't given)." : "FCO starts normally from now on (not as administrator).")
}

; Links open in your normal browser. (From an admin FCO, Run would start the browser as admin too.)
OpenUrl(url) {
    if A_IsAdmin && RegExMatch(url, "i)^(https?://|www\.)")
        Run 'explorer.exe "' url '"'
    else
        Run url
}

; ============================================================================================
;  Discord quick join: the Discord button opens one of 2 saved channels (Settings > Discord).
;  Discord is started first if it isn't running. FCO only opens links: joining a new server and
;  joining voice are still the player's own clicks inside Discord (Discord requires that).
; ============================================================================================
DiscordFind() {                                    ; Discord's launcher: settings > installer's note > usual places
    p := S["DiscordPath"]
    if (p != "" && FileExist(p))
        return p
    try {
        js := FileRead(DIR "\install.json", "UTF-8")
        if (RegExMatch(js, '"discord"\s*:\s*"([^"]+)"', &m) && FileExist(q := StrReplace(m[1], "\\", "\")))
            return q
    }
    for n in ["Discord", "DiscordPTB", "DiscordCanary"]
        for f in ["Update.exe", "Discord.exe"]
            if FileExist(q := EnvGet("LOCALAPPDATA") "\" n "\" f)
                return q
    return ""
}

DiscordFlavor(p) => InStr(p, "DiscordCanary") ? "DiscordCanary" : InStr(p, "DiscordPTB") ? "DiscordPTB" : "Discord"

DiscordIcon() {
    p := DiscordFind()
    if (p != "" && FileExist(ico := RegExReplace(p, "[^\\]+$") "app.ico"))
        return ico
    return ""
}

DiscordName(n) => S["Discord" n "Name"] != "" ? S["Discord" n "Name"] : "Quick join " n

; A pasted link -> the link that opens inside the Discord app ("" = not a Discord link).
DiscordUrl(link, proto) {
    link := Trim(link)
    if RegExMatch(link, "i)^discord(ptb|canary)?://")
        return link
    if RegExMatch(link, "i)discord(?:app)?\.com/channels/(@me|\d+)/(\d+)(?:/(\d+))?", &m)
        return proto "-/channels/" m[1] "/" m[2] (m[3] != "" ? "/" m[3] : "")
    if RegExMatch(link, "i)(?:discord\.gg|discord(?:app)?\.com/invite)/([\w-]+)", &m)
        return proto "-/invite/" m[1]
    return ""
}

DiscordMenu() {
    if (S["Discord1Link"] = "" && S["Discord2Link"] = "")
        return OpenSettings("Discord")
    m := Menu()
    loop 2 {
        n := A_Index
        m.Add(S["Discord" n "Link"] = "" ? "Quick join " n ":  not set up" : "Join  " StrReplace(DiscordName(n), "&", "&&"), ((k, *) => DiscordJoin(k)).Bind(n))
    }
    m.Add()
    m.Add("Set up quick join…", (*) => OpenSettings("Discord"))
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
}

DiscordJoin(n) {
    link := S["Discord" n "Link"]
    if (link = "")
        return OpenSettings("Discord")
    exe := DiscordFind()
    fl := DiscordFlavor(exe)
    url := DiscordUrl(link, StrLower(fl) "://")
    if (url = "")
        return Tip("Quick join " n " isn't a Discord link. Fix it in Settings > Discord.")
    if ProcessExist(fl ".exe") {                   ; already running (even in the tray): it opens the channel itself
        DiscordOpen(url)
        return Tip("Opening " DiscordName(n) " in Discord…")
    }
    if (exe = "" && !DiscordProtocol(fl))
        return Tip("Discord isn't installed, or FCO can't find it. Settings > Discord > Find Discord.")
    DiscordStart(exe, fl)
    Tip("Starting Discord, then opening " DiscordName(n) "…")
    st.dcWait := {url: url, fl: fl, t: A_TickCount, ready: 0}
    SetTimer DiscordWaitTick, 400
}

DiscordProtocol(fl) {
    try return RegRead("HKCU\Software\Classes\" StrLower(fl) "\shell\open\command") != ""
    try return RegRead("HKLM\Software\Classes\" StrLower(fl) "\shell\open\command") != ""
    return false
}

; Started through Windows' link handler so Discord never inherits FCO's administrator rights.
DiscordStart(exe, fl) {
    if DiscordProtocol(fl)
        return DiscordOpen(StrLower(fl) "://")
    if A_IsAdmin
        Run 'explorer.exe "' exe '"'
    else if InStr(exe, "Update.exe")
        Run '"' exe '" --processStart ' fl '.exe'
    else
        Run '"' exe '"'
}

DiscordOpen(url) {
    if A_IsAdmin
        Run 'explorer.exe "' url '"'
    else
        Run url
}

DiscordWaitTick() {                                ; Discord is starting: open the channel once its main window is up
    w := st.dcWait
    if !w
        return SetTimer(DiscordWaitTick, 0)
    up := false
    for h in WinGetList("ahk_exe " w.fl ".exe")
        try {
            WinGetPos , , &ww, &wh, h
            if (ww >= 600 && wh >= 400 && !InStr(WinGetTitle(h), "Updat"))
                up := true
        }
    if (up && !w.ready)
        w.ready := A_TickCount
    if ((w.ready && A_TickCount - w.ready > 2500) || A_TickCount - w.t > 45000) {
        SetTimer DiscordWaitTick, 0
        st.dcWait := 0
        DiscordOpen(w.url)
    }
}

SaveDiscord(quiet := false) {
    bad := ""
    loop 2 {
        n := A_Index
        lk := Trim(st.dcLink[n].Value), nm := Trim(RegExReplace(st.dcName[n].Value, "[\r\n|]"))
        if (lk != "" && DiscordUrl(lk, "discord://") = "")
            bad .= (bad = "" ? "" : ", ") n
        SetS("Discord" n "Name", nm), SetS("Discord" n "Link", lk)
    }
    if (bad != "")
        return Tip("Quick join " bad ": that isn't a Discord channel or invite link.")
    if !quiet
        Tip("Discord quick join saved.")
}

FindDiscord() {
    st.settings.Opt("-AlwaysOnTop")
    f := FileSelect(3, EnvGet("LOCALAPPDATA") "\Discord", "Find Discord (Discord.exe or Update.exe)", "Discord (*.exe)")
    st.settings.Opt("+AlwaysOnTop")
    if (f = "")
        return
    if RegExMatch(f, "i)^(.*\\Discord(?:PTB|Canary)?)\\app-[^\\]+\\", &m) && FileExist(m[1] "\Update.exe")
        f := m[1] "\Update.exe"                    ; the versioned app folder changes on every Discord update: use the launcher
    SetS("DiscordPath", f)
    DiscordPathText()
}

DiscordPathText() {
    p := DiscordFind()
    try st.dcPath.Value := p = "" ? "Discord: not found. Use Find Discord if it's installed." : "Discord: " RegExReplace(p, "\\[^\\]+$")
}

PowerMenu() {
    m := Menu()
    m.Add("Exit FCO", (*) => ClosePanel())
    m.Add("Exit WoW Forever", (*) => ExitWoW())
    if !WowWin()
        m.Disable("Exit WoW Forever")
    m.Add()
    m.Add("Restart my computer…", (*) => PowerPC("restart"))
    m.Add("Shut down my computer…", (*) => PowerPC("shutdown"))
    if !A_IsAdmin {
        m.Add()
        m.Add("⚠  Not running as administrator: fix…", (*) => AdminFix())
    }
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
}

WowWin() => WinExist("ahk_exe Wow.exe") || WinExist("ahk_exe WowClassic.exe")

; Closes WoW the way its own window X / Alt+F4 does (a normal close request, no keys sent to the game).
ExitWoW() {
    if !(h := WowWin())
        return Tip("WoW isn't running.")
    if !AskYes("Close WoW now? You log out right away, like Alt+F4.", "Close WoW", "Cancel", true, "Power")
        return
    pid := WinGetPID("ahk_id " h)
    try WinClose "ahk_id " h
    if ProcessWaitClose(pid, 10)                   ; still open after 10 s
        if AskYes("WoW didn't close. Force it closed?", "Force close", "Cancel", true, "Power")
            try ProcessClose pid
}

PowerPC(kind) {
    if !A_IsAdmin
        return AdminFix("Restart and Shut down from FCO need FCO to run as administrator.")
    word := kind = "restart" ? "Restart" : "Shut down"
    if !AskYes(word " your computer now?`n`nSave your work first: open programs will close" (WowWin() ? ", including WoW." : "."), word, "Cancel", true, "Power")
        return
    SavePos()
    Run 'shutdown.exe ' (kind = "restart" ? "/r" : "/s") ' /t 0',, "Hide"   ; /t 0: apps with unsaved work can still ask
}

; ---------------- updates (free, from GitHub Releases; costs no Claude usage) ----------------
VerNewer(a, b) {                                   ; true if version a is newer than b
    pa := StrSplit(LTrim(a, "vV"), "."), pb := StrSplit(LTrim(b, "vV"), ".")
    loop 3 {
        x := pa.Length >= A_Index ? pa[A_Index] + 0 : 0, y := pb.Length >= A_Index ? pb[A_Index] + 0 : 0
        if (x != y)
            return x > y
    }
    return false
}

CheckUpdate(manual := false) {
    static req := 0, isManual := false
    if !req {
        try {
            req := ComObject("WinHttp.WinHttpRequest.5.1")
            req.Open("GET", "https://api.github.com/repos/" FCO_REPO "/releases/latest", true)
            req.SetRequestHeader("User-Agent", "FCO-updater")
            req.Send()
        } catch {
            req := 0
            return manual ? Tip("Couldn't reach the update server.") : 0
        }
        isManual := manual
        SetTimer CheckUpdate, 500                  ; checks back without freezing FCO
        return
    }
    try {
        if !req.WaitForResponse(0)
            return
    }
    SetTimer CheckUpdate, 0
    r := req, req := 0
    try body := r.Status = 200 ? r.ResponseText : ""
    catch
        body := ""
    if !(RegExMatch(body, '"tag_name"\s*:\s*"([^"]+)"', &tg) && RegExMatch(body, '"browser_download_url"\s*:\s*"([^"]+\.zip)"', &zu))
        return isManual ? Tip("No update info found yet.") : 0
    new := LTrim(tg[1], "vV")
    if !VerNewer(new, FCO_VERSION)
        return isManual ? Tip("FCO " FCO_VERSION " is the newest version.") : 0
    if (!isManual && S["SkipVersion"] = new)
        return
    notes := RegExMatch(body, '"body"\s*:\s*"((?:[^"\\]|\\.)*)"', &bd) ? JsonText(bd[1]) : ""
    UpdateDialog(new, notes, zu[1])
}

JsonText(s) {                                      ; a JSON string's text (\n, \", \\, \uXXXX)
    s := StrReplace(StrReplace(s, "\r"), "\n", "`n")
    while RegExMatch(s, "\\u([0-9a-fA-F]{4})", &u)
        s := StrReplace(s, u[0], Chr(Integer("0x" u[1])))
    return StrReplace(StrReplace(StrReplace(s, '\"', '"'), "\/", "/"), "\\", "\")
}

NotesText(md) {                                    ; release notes (Markdown) as clean, readable lines
    out := ""
    for ln in StrSplit(md, "`n") {
        ln := RTrim(ln)
        if (out = "" && RegExMatch(ln, "i)^#*\s*what'?s new\s*:?$"))     ; the window already says WHAT'S NEW
            continue
        ln := RegExReplace(ln, "^#+\s*")                       ; headings
        ln := RegExReplace(ln, "^\s*[-*]\s+", "  •  ")         ; bullets
        ln := RegExReplace(ln, "\*\*(.+?)\*\*", "$1")          ; bold
        ln := RegExReplace(ln, "``([^``]+)``", "$1")           ; code
        ln := RegExReplace(ln, "\[([^\]]+)\]\([^)]+\)", "$1")  ; links
        out .= ln "`r`n"
    }
    return Trim(RegExReplace(out, "(\r\n){3,}", "`r`n`r`n"), "`r`n")
}

; The "update available" window, in FCO's own style.
UpdateDialog(new, notes, url) {
    if st.upd
        try st.upd.Destroy()
    W := 470, H := 380, barH := 30
    ug := Gui("+AlwaysOnTop -Caption +ToolWindow", "FCO update")
    st.upd := ug
    ug.BackColor := "0B0806", ug.MarginX := 0, ug.MarginY := 0
    ubg := ug.AddPicture("x0 y0 w" W " h" H)
    st.updBg := ubg
    ug.SetFont("s11 bold c" GOLD, TFONT)
    ug.AddText("x16 y5 w400 h22 BackgroundTrans 0x200", "Update available")
    ug.SetFont("s10 bold c" GOLD, "Segoe UI Symbol")
    ux := ug.AddText("x" W - 30 " y5 w20 h20 BackgroundTrans Center 0x200", "✕")
    ux.OnEvent("Click", (*) => UpdateClose())
    ug.SetFont("s13 bold cFFFFFF", TFONT)
    ug.AddText("x24 y" barH + 16 " w420 h26 BackgroundTrans", "Forever Claude Overlay " new)
    ug.SetFont("s9 norm c" PARCH, "Segoe UI")
    ug.AddText("x24 y" barH + 44 " w420 h20 BackgroundTrans", "You have version " FCO_VERSION ".  Your settings, profiles and chat are kept.")
    ug.SetFont("s9 norm c" GOLD, "Segoe UI Semibold")
    ug.AddText("x24 y" barH + 74 " w420 h16 BackgroundTrans", "What's new")
    boxY := barH + 94, boxH := H - boxY - 66
    ug.SetFont("s9 norm c" (S["Universal"] ? S["UniColor"] : PARCH), "Segoe UI")
    ed := ug.AddEdit("x" 27 " y" boxY + 3 " w" W - 54 " h" boxH - 6 " -E0x200 ReadOnly Multi -WantReturn VScroll Background" INSET
        , notes != "" ? NotesText(notes) : "Fixes and improvements.")
    DllCall("uxtheme\SetWindowTheme", "Ptr", ed.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
    by := H - 48
    btns := [[W - 24 - 150, by, 150, 30, "Update now", (*) => UpdateGo(new, url)]
        , [W - 24 - 150 - 8 - 90, by, 90, 30, "Later", (*) => UpdateClose()]
        , [24, by, 160, 30, "Skip this version", (*) => (SetS("SkipVersion", new), UpdateClose())]]
    frameBtns := []
    for b in btns {
        ug.SetFont("s9 norm c" (A_Index = 1 ? "FFFFFF" : UBright()), "Segoe UI Semibold")
        t := ug.AddText("x" b[1] " y" b[2] " w" b[3] " h" b[4] " BackgroundTrans Center 0x200", b[5])
        t.OnEvent("Click", b[6])
        frameBtns.Push([b[1], b[2], b[3], b[4], A_Index = 1 ? "main" : ""])
    }
    ubg.Value := "HBITMAP:" DrawFrame(W, H, barH, [[24, boxY, W - 48, boxH]], frameBtns, Th())
    ux2 := (A_ScreenWidth - W) // 2, uy := (A_ScreenHeight - H) // 2
    ug.Show("x" ux2 " y" uy " w" W " h" H)
    SendMessage 0xB1, 0, 0, ed                     ; EM_SETSEL: nothing selected
    DllCall("HideCaret", "Ptr", ed.Hwnd)
    for w in [ug]
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", w.Hwnd, "UInt", 33, "Int*", 3, "UInt", 4)
}

UpdateClose() {
    if st.upd
        try st.upd.Destroy()
    st.upd := 0
}

UpdateGo(new, url) {
    UpdateClose()
    CareCall("CareBackup", "before update")
    ; The updater shows its own progress window (no console text).
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\Update.ps1" -Url "' url '" -Version "' new '" -From "' FCO_VERSION '"', DIR, "Hide"
    SavePos()
    ExitApp
}

TextWidth(txt, size, face, bold := false) {        ; pixel width of a text, to place things right after it
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    hf := DllCall("CreateFont", "Int", -Round(size * A_ScreenDPI / 72), "Int", 0, "Int", 0, "Int", 0, "Int", bold ? 700 : 400
        , "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 5, "UInt", 0, "Str", face, "Ptr")
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", hf, "Ptr")
    sz := Buffer(8, 0)
    DllCall("GetTextExtentPoint32", "Ptr", hdc, "Str", txt, "Int", StrLen(txt), "Ptr", sz)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old), DllCall("DeleteObject", "Ptr", hf), DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
    return NumGet(sz, 0, "Int")
}

; ---------------- screen marks ----------------
; Claude can point at something in a photo:  [mark 3: x=41.5 y=62 w=4 h=6 Buy this ring]
; (percent of photo 3: top-left corner and size). FCO draws a glowing box with the label over your
; screen at that spot. It's only a picture on top: click-through, nothing is sent to WoW.
; [spot screen: ...] / [spot 3: ...] is the same, but hidden: FCO only saves it for the SHOW ME button.
ShowMarks(&text) {
    ClearMarks()
    st.lastMarks := []                             ; SHOW ME always means "Claude's LATEST answer"
    n := 0, pos := 1
    while RegExMatch(text, "i)\[(mark|spot)\s+(\d+|screen)\s*:\s*x=([\d.]+)%?\s+y=([\d.]+)%?\s+w=([\d.]+)%?\s+h=([\d.]+)%?\s*([^\]]*)\]", &m, pos) {
        pos := m.Pos + m.Len
        rc := [0, 0, A_ScreenWidth, A_ScreenHeight]
        try {
            r := StrSplit(Trim(FileRead((m[2] = "screen" ? DIR "\screen.jpg" : PhotoPath(m[2])) ".rect"), " `r`n"), " ")
            if (r.Length = 4)
                rc := [r[1] + 0, r[2] + 0, r[3] + 0, r[4] + 0]
        }
        mk := [Round(rc[1] + rc[3] * m[3] / 100), Round(rc[2] + rc[4] * m[4] / 100)
            , Max(14, Round(rc[3] * m[5] / 100)), Max(14, Round(rc[4] * m[6] / 100)), Trim(m[7])]
        st.lastMarks.Push(mk)
        if (m[1] = "mark")
            DrawMark(mk*), n++
    }
    text := Trim(RegExReplace(text, "i)[ \t]*\[(?:mark|spot)\s+(?:\d+|screen)\s*:[^\]]*\]"), " `n")
    if !n
        return
    text .= "`n(Marked " n " spot" (n > 1 ? "s" : "") " on your screen. They go away after " S["MarkTime"] " seconds; change marks in Settings > Marks.)"
    SetTimer EndMarks, -(S["MarkTime"] * 1000)
}

; SHOW ME button: instantly draws the spot(s) Claude saved with its latest answer (no waiting on Claude).
; Press again to hide them. If that answer saved no spot, FCO asks Claude with a fresh photo instead.
ShowMe() {
    if st.marks.Length                             ; marks on screen: the button hides them
        return ClearMarks()
    if (st.HasOwnProp("lastMarks") && st.lastMarks.Length) {
        for mk in st.lastMarks
            DrawMark(mk*)
        SetTimer EndMarks, -(S["MarkTime"] * 1000)
        return
    }
    AskShowMe(true)
}

; Asks Claude to point at what it talked about, using a fresh photo (takes a few seconds).
AskShowMe(fallback := false) {
    if Limited()
        return Tip("Claude is out of usage until " FormatTime(st.limitUntil, "h:mm tt") ".")
    if (st.lastReply = "")
        return Tip("Ask Claude something first. SHOW ME points at what Claude just talked about.")
    ClearMarks()
    if st.typing                                   ; give the screen back before the picture
        st.typing := false, g.Opt("+E0x08000000"), BackToGame()
    num := Capture()
    if !num
        return
    if fallback
        Tip("Claude didn't save a spot with that answer, so it's looking now (a few seconds).")
    ToInbox("[SHOW ME] Point at what your last answer talked about on this screenshot. [photo " num "] {photo " num " = " PhotoPath(num) "}"
        , "📍 Show me where (photo #" num ")")
}

; A mark is a see-through window drawn with real transparency: soft glow, lines, label.
DrawMark(x, y, w, h, label) {
    GdipStart()
    col := Integer("0x" S["MarkColor"]) & 0xFFFFFF
    th := S["MarkThick"] + 0, gl := S["MarkGlow"] ? (S["MarkGlowSize"] + 0) * 4 : 0, pad := 3, fs := S["MarkFont"] + 0
    lw := 0, lh := 0
    if (label != "")
        lw := TextWidth(label, fs, "Segoe UI", true) + 16, lh := Round(fs * 2.1)
    m := gl + th + pad
    BW := w + 2 * m, BH := h + 2 * m, winW := Max(BW, gl + lw + 2), winH := BH + lh
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    bi := Buffer(40, 0), NumPut("UInt", 40, "Int", winW, "Int", -winH, "UShort", 1, "UShort", 32, bi)
    hbm := DllCall("CreateDIBSection", "Ptr", hdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    DllCall("gdiplus\GdipCreateFromHDC", "Ptr", hdc, "Ptr*", &gr := 0)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", gr, "Int", 4)
    by := lh
    loop gl {                                      ; glow: soft rings, outside and inside the lines
        i := A_Index, a := Round(120 * ((gl - i + 1) / gl) ** 2)
        Box(gr, (a << 24) | col, gl - i, by + gl - i, BW - 2 * (gl - i) - 1, BH - 2 * (gl - i) - 1)
        Box(gr, ((a // 2) << 24) | col, gl + th + i - 1, by + gl + th + i - 1, BW - 2 * (gl + th + i - 1) - 1, BH - 2 * (gl + th + i - 1) - 1)
    }
    loop th                                        ; the line itself
        k := A_Index - 1, Box(gr, 0xFF000000 | col, gl + k, by + gl + k, BW - 2 * (gl + k) - 1, BH - 2 * (gl + k) - 1)
    if (label != "") {
        Fill(gr, gl, 0, lw, lh - 2, 0xF0000000 | col)
        lum := ((col >> 16) & 255) * 0.3 + ((col >> 8) & 255) * 0.59 + (col & 255) * 0.11
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff := 0)
        DllCall("gdiplus\GdipCreateFont", "Ptr", ff, "Float", fs, "Int", 1, "Int", 3, "Ptr*", &fnt := 0)
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", lum > 140 ? 0xFF000000 : 0xFFFFFFFF, "Ptr*", &br := 0)
        rc := Buffer(16), NumPut("Float", gl + 7, "Float", Round(lh * 0.12), "Float", lw, "Float", lh, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", gr, "WStr", label, "Int", -1, "Ptr", fnt, "Ptr", rc, "Ptr", 0, "Ptr", br)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", br), DllCall("gdiplus\GdipDeleteFont", "Ptr", fnt), DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", ff)
    }
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", gr)
    mg := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x80020 +E0x08000000", "FCO Mark")   ; see-through + click-through
    gx := x - m, gy := Max(0, y - m - lh)
    mg.Show("x" gx " y" gy " w" winW " h" winH " NoActivate")
    mk := {g: mg, hdc: hdc, hbm: hbm, obm: obm, w: winW, h: winH, x: gx, y: gy}
    st.marks.Push(mk)
    MarkAlpha(mk, Round(S["MarkOpacity"] * 2.55))
}

MarkAlpha(mk, a) {
    pt := Buffer(8), NumPut("Int", mk.x, "Int", mk.y, pt), sz := Buffer(8), NumPut("Int", mk.w, "Int", mk.h, sz), src := Buffer(8, 0)
    DllCall("UpdateLayeredWindow", "Ptr", mk.g.Hwnd, "Ptr", 0, "Ptr", pt, "Ptr", sz, "Ptr", mk.hdc, "Ptr", src, "UInt", 0
        , "UInt*", (Max(0, Min(255, a)) << 16) | (1 << 24), "UInt", 2)
}

EndMarks() {                                       ; time's up: fade out, wipe away or vanish (Settings > Marks)
    if (S["MarkEnd"] = "Instant" || !st.marks.Length)
        return ClearMarks()
    st.markStep := 0
    SetTimer MarkAnim, 25
}

MarkAnim() {
    st.markStep += 1, k := st.markStep, n := 18
    if (k >= n || !st.marks.Length) {
        SetTimer MarkAnim, 0
        return ClearMarks()
    }
    for mk in st.marks
        if (S["MarkEnd"] = "Fade out")
            MarkAlpha(mk, Round(S["MarkOpacity"] * 2.55 * (1 - k / n)))
        else
            DllCall("SetWindowRgn", "Ptr", mk.g.Hwnd, "Ptr", DllCall("CreateRectRgn", "Int", Round(mk.w * k / n), "Int", 0, "Int", mk.w, "Int", mk.h, "Ptr"), "Int", 1)
}

ClearMarks(*) {
    SetTimer MarkAnim, 0
    for mk in st.marks {
        try mk.g.Destroy()
        DllCall("SelectObject", "Ptr", mk.hdc, "Ptr", mk.obm), DllCall("DeleteObject", "Ptr", mk.hbm), DllCall("DeleteDC", "Ptr", mk.hdc)
    }
    st.marks := []
}

TestMark() {
    ClearMarks()
    DrawMark(A_ScreenWidth // 2 - 110, A_ScreenHeight // 2 - 40, 220, 80, "Test mark")
    SetTimer EndMarks, -(S["MarkTime"] * 1000)
}

; Photos still in the library folder when FCO starts = it didn't close normally (crash, power cut).
; Bring back the newest 5 (younger than 3 days); anything else is removed, so it never piles up.
RecoverLibrary() {
    list := ""
    Loop Files F.lib "\photo-*.png" {
        if !RegExMatch(A_LoopFileName, "^photo-(\d+)\.png$", &m)
            continue
        if (DateDiff(A_Now, A_LoopFileTimeModified, "Days") >= 3) {
            try FileDelete A_LoopFileFullPath
            try FileDelete A_LoopFileFullPath ".rect"
            continue
        }
        list .= m[1] "`n"
    }
    if (list = "")
        return
    nums := StrSplit(Sort(RTrim(list, "`n"), "N"), "`n")
    while (nums.Length > 5) {
        n0 := nums.RemoveAt(1)
        try FileDelete PhotoPath(n0)
        try FileDelete PhotoPath(n0) ".rect"
    }
    for n in nums
        st.photos.Push(n + 0)
    Renumber()
    SetTimer () => AddHist("Note", "FCO didn't close normally last time, so your " st.photos.Length " photo(s) were recovered. They're in the library."), -2500
}
SettingsTyping() {
    try return st.settings.FocusedCtrl && st.settings.FocusedCtrl.Type = "Edit"
    return false
}

SaveQuick() {
    SafeWrite(F.quick, StrReplace(st.quickEdit.Value, "`r"))
    Tip("Quick questions saved.")
}

SaveProfileEdits() {
    if (S["Profile"] = "")
        return Tip("Make or pick a profile first (👤 menu).")
    p := ReadProfile(S["Profile"])
    p.links := Trim(StrReplace(st.linksEdit.Value, "`r"), "`n ")
    p.notes := Trim(StrReplace(st.notesEdit.Value, "`r"), "`n ")
    WriteProfile(S["Profile"], p)
    Tip("Profile " S["Profile"] " saved. Claude uses it from your next message on.")
}

AskFeature() {
    if !IsDev()
        return Tip("FCO is restricted software: only its developer can change it.")
    t := Trim(StrReplace(StrReplace(st.askEdit.Value, "`r"), "`n", " "))
    if (t = "")
        return
    ToInbox("[FCO FEATURE REQUEST] " t)
    st.askEdit.Value := ""
    Tip("Sent to Claude.")
}

ResetSettings() {
    if !AskYes("Put every setting back to how FCO came: colors, sizes, switches and your Discord links.`n`nYour profiles, quick questions, volume mixes and chat stay. FCO makes a backup first (Settings > Backups).", "Reset", "Cancel", true, "Reset all settings")
        return
    CareCall("CareBackup", "before reset")
    keepProf := S["Profile"]
    try FileDelete F.ini
    IniWrite 1, F.ini, "s", "FirstRunDone"
    IniWrite keepProf, F.ini, "s", "Profile"
    Reload
}

CloseSettings() {
    if !st.settings
        return
    st.settings.Destroy()
    st.settings := 0
    if st.settingsPrev && WinExist("ahk_id " st.settingsPrev)
        try WinActivate "ahk_id " st.settingsPrev
}

; ============================================================================================
;  Mouse, menus, keys, misc
; ============================================================================================
LeftDown(wParam, lParam, msg, hwnd) {
    root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
    if (st.settings && root = st.settings.Hwnd) {   ; settings: drag by any empty spot
        if (hwnd = root || hwnd = st.sFrame.bg.Hwnd)
            PostMessage 0xA1, 2, , , "ahk_id " root
        return
    }
    if (st.pal && root = st.pal.gui.Hwnd) {
        if (hwnd = root || hwnd = st.pal.bg.Hwnd)
            PostMessage 0xA1, 2, , , "ahk_id " root
        return
    }
    if (st.HasOwnProp("askWin") && st.askWin && root = st.askWin.Hwnd) {   ; a question: drag by the frame
        if (hwnd = root || hwnd = st.askBg.Hwnd)
            PostMessage 0xA1, 2, , , "ahk_id " root
        return
    }
    if (st.upd && root = st.upd.Hwnd) {             ; update window: drag by the frame
        if (hwnd = root || hwnd = st.updBg.Hwnd)
            PostMessage 0xA1, 2, , , "ahk_id " root
        return
    }
    if (st.lib && root = st.lib.Hwnd) {             ; library: drag by the frame
        if (hwnd = root || hwnd = st.libBg.Hwnd)
            PostMessage 0xA1, 2, , , "ahk_id " root
        return
    }
    if (root != g.Hwnd)
        return
    if (hwnd = inp.Hwnd) {
        if !st.typing
            StartTyping()
        return
    }
    if !(hwnd = g.Hwnd || hwnd = bg.Hwnd || hwnd = ttl.Hwnd || hwnd = statusTxt.Hwnd || hwnd = connTxt.Hwnd || hwnd = profTxt.Hwnd)
        return                                     ; buttons and the chat box handle their own clicks
    if (hwnd = ttl.Hwnd && st.collapsed) {         ; click the folded title bar = open it
        ToggleFold()
        return
    }
    if EdgeAt(&edge)                               ; unlocked: the right/bottom edge resizes
        return ResizeDrag(edge)
    if S["LockPos"]
        return
    PostMessage 0xA1, 2, , , g                     ; let Windows move the panel
    SetTimer SavePos, -400
}

RightMenu(wParam, lParam, msg, hwnd) {
    if (DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != g.Hwnd)
        return
    m := Menu()
    m.Add("Settings…", (*) => OpenSettings())
    m.Add("Profiles…", (*) => ProfileMenu())
    m.Add("Photo library", (*) => ToggleLibrary())
    m.Add(st.collapsed ? "Open  (Caps+H)" : "Fold to title bar  (Caps+H)", (*) => ToggleFold())
    m.Add(st.sizeLock ? "Unlock size (resize)  (Caps+M)" : "Lock size  (Caps+M)", (*) => ToggleSizeLock())
    m.Add("Reset size", (*) => (st.cw := 0, st.ch := 0, IniWrite(0, F.pos, "pos", "w"), IniWrite(0, F.pos, "pos", "h"), Layout()))
    m.Add("Copy Claude's last answer", (*) => CopyReply())
    m.Add("Hide  (Scroll Lock)", (*) => HidePanel())
    m.Add()
    m.Add("Reset position", (*) => ResetPos())
    m.Add("Clear chat", (*) => ClearHistory())
    m.Add("Ask Claude to point at it (new photo)", (*) => AskShowMe())
    m.Add("Clear screen marks", (*) => ClearMarks())
    m.Add("Check for updates (version " FCO_VERSION ")", (*) => CheckUpdate(true))
    m.Add("Uninstall FCO…", (*) => UninstallFCO())
    m.Add("Exit FCO (deletes the photo library)", (*) => ClosePanel())
    st.menuOpen := true
    m.Show()
    st.menuOpen := false
    return 0
}

SetCapsKeys(on) {
    static keys := Map("~Home & c", (*) => Capture(), "~Home & Enter", (*) => StartTyping()
        , "~Home & h", (*) => ToggleFold(), "~Home & m", (*) => ToggleBig())
    for k, fn in keys
        Hotkey k, fn, on ? "On" : "Off"
}

SavePos() {
    g.GetPos(&px, &py)
    IniWrite px, F.pos, "pos", "x"
    IniWrite py, F.pos, "pos", "y"
}

ResetPos() {
    g.Move(A_ScreenWidth - st.W - 20, 120)
    SavePos()
    ShowPanel()
}

ClosePanel(*) {
    SavePos()
    ExitApp                                        ; OnExit deletes the photo library
}

Tip(text) {
    ToolTip text
    SetTimer () => ToolTip(), -3000
}

SetCue(ctrl, text) {
    SendMessage 0x1501, true, StrPtr(text), ctrl   ; EM_SETCUEBANNER: grey hint text
}

ReadLines(file) {
    try text := FileRead(file)
    catch
        return []
    return StrSplit(RTrim(text, "`r`n"), "`n", "`r")
}

Join(arr) {
    out := ""
    for i, item in arr
        out .= (i > 1 ? "`n" : "") item
    return out
}

WakeHelper() {                                     ; taps the live connection on the shoulder: it sleeps until something happens
    if (h := DllCall("OpenEvent", "UInt", 2, "Int", 0, "Str", "Local\FCO-wake", "Ptr"))
        DllCall("SetEvent", "Ptr", h), DllCall("CloseHandle", "Ptr", h)
}

LogError(err, mode) {
    try if (FileGetSize(A_ScriptDir "\errors.log") > 300000)       ; never grows without end
        FileMove A_ScriptDir "\errors.log", A_ScriptDir "\errors.old.log", true
    try FileAppend FormatTime(, "yyyy-MM-dd HH:mm:ss") " | v" FCO_VERSION " | " err.Message " | " err.What " | line " err.Line
        . " | " StrReplace(StrReplace(Trim(err.Stack, "`r`n "), "`r"), "`n", " <- ") "`n", A_ScriptDir "\errors.log"
    return 1                                       ; 1 = don't show the error box
}

; ============================================================================================
;  FCO helper: answers what it can by itself, so Claude is only used when it's really needed.
;  Built on what hybrid chatbots do (Rasa, GPTCache / MeanCache, ContextCache, RouteLLM):
;  - sure    = FCO answers or acts by itself (controls, your character, math)
;  - maybe   = FCO shows what it has + "Ask Claude anyway" (saved macros, saved answers, lookups, notes)
;  - no idea = the message goes to Claude, as before
;  "Did you mean" choices when two things fit; saved answers are reused only for the same question,
;  never for follow-ups ("and for prot?"), and expire after 1 day (patches change the game).
;  Start a message with ! to always ask Claude. Counts per day in bot-stats.ini ("usage").
; ============================================================================================
BotAnswer(q) {
    t := RegExReplace(Trim(RegExReplace(StrLower(q), "[?!.]+$")), "\s+", " ")
    ask := "{{Ask Claude anyway|ask:" BotEnc(q) "}}"
    ; --- 1. FCO controls (sure)
    if RegExMatch(t, "^(open |show )?(the |my )?(fco )?settings$")
        return {act: () => OpenSettings()}
    if RegExMatch(t, "^(open |show )?(the |my )?(photos?|pictures?|screenshots?|(photo )?library)$")
        return {act: () => OpenLibrary()}
    if RegExMatch(t, "^(open |show )?(the )?(help|guide|fco guide|fco help|how does fco work)$")
        return {act: () => ShowGuide()}
    if RegExMatch(t, "^(clear|remove|hide) (the )?(screen )?(marks|boxes|highlights)$")
        return {act: () => ClearMarks()}
    if RegExMatch(t, "^copy( (it|that|this|macro|the macro|last|the last( reply| answer)?|the answer))?$")
        return {act: () => CopyReply()}
    if RegExMatch(t, "^(fco )?(usage|stats|statistics|my usage|claude usage|how much claude( have i used)?( today)?)$")
        return {text: BotStats()}
    if RegExMatch(t, "^(what can (you|fco|the helper) do|fco helper|helper|commands|what commands)$")
        return {text: BotHelpText()}
    if RegExMatch(t, "^(detect|update|refresh) (my )?(character|profile|char|gear|toon)$")
        return {text: "In WoW, type ``/fco detect`` and click Yes. Your game UI reloads for a moment, then FCO updates your profile by itself."}
    if (r := CareCall("CareAnswer", t))
        return r
    if (r := BotDiscord(t))
        return r
    if (r := BotMixCmd(t))
        return r
    if (r := BotProfileCmd(t))
        return r
    ; --- 2. math (sure)
    if ((r := BotMath(t)) != "")
        return {text: r}
    ; --- 3. your character, from the profile (sure)
    if ((r := BotProfileFact(t)) != "")
        return {text: r}
    ; --- 4. your saved macros (maybe)
    if ((r := BotMacros(t, ask)) != "")
        return {text: r}
    if IsFollowUp(t)                               ; depends on the conversation: only Claude knows
        return ""
    ; --- 5. items, drops, vendors, quests, NPCs, spells, services (FCO's own game data)
    if ((r := GdCall("GdAnswer", q)) != "")
        return {text: r}
    ; --- the same question as before (maybe)
    if ((r := BotRepeat(q, ask)) != "")
        return {text: r}
    ; --- 6. quick lookups (maybe)
    if ((r := BotLookup(t, ask)) != "")
        return {text: r}
    ; --- 7. Claude's earlier research in game-notes.md (maybe)
    if ((r := BotNotes(q, ask)) != "")
        return {text: r}
    return ""
}

BotHelpText() {
    return "I'm FCO's built-in helper: I answer simple things instantly, without using Claude.`n"
        . "- **Controls:** settings, photos, guide, copy, clear chat, clear marks, join discord, a volume mix name, switch to <profile>`n"
        . "- **Your character:** my level, my gold, my rep with Orgrimmar, my quests, my guides`n"
        . "- **Macros:** every macro Claude writes is saved. Ask ``my charge macro`` or ``my macros```n"
        . "- **Repeat questions:** the same question within 24 hours shows Claude's earlier answer`n"
        . "- **Game data:** where is Deadmire, who drops Ravager, what does Bloodthirst do, flight master in Feralas, any item, quest or NPC name`n"
        . "- **Gear:** best helm for me, is Ravager an upgrade, Ravager or The Rockpounder, what enchants fit my boots`n"
        . "- **Math:** 40 ap or 15 str, 12*4+3`n"
        . "- ``usage``: how much I answered vs Claude`n"
        . "Start a message with ``!`` to always ask Claude."
}

; ---- small tools ----------------------------------------------------------------------------
BotWords(s) {                                      ; the meaningful words of a text (lowercase, rough singular)
    static stop := 0
    if !stop {
        stop := Map(), stop.CaseSense := false
        for w in StrSplit("a an the is are was were be been am i im me my mine you your yours u ur he him his she her it its we our they them their this that these those to of in on at for from with by and or but so if then than as do does did doing have has had can could would should will shall may might must what whats how why when where who whom which there here just about into over up down out also any some all very really please pls thanks thank ok okay hey hi yo get got need want like know tell show give make me", " ")
            stop[w] := 1
    }
    out := Map(), out.CaseSense := false, pos := 1, s := StrLower(s)
    while (pos := RegExMatch(s, "[a-z0-9']+", &m, pos)) {
        pos += m.Len
        w := Trim(m[0], "'")
        if (StrLen(w) < 2 || stop.Has(w))
            continue
        if (StrLen(w) > 4 && SubStr(w, -1) = "s" && SubStr(w, -2) != "ss")
            w := SubStr(w, 1, -1)
        out[w] := 1
    }
    return out
}

BotShared(a, b) {
    n := 0
    for w in a
        if b.Has(w)
            n++
    return n
}

IsFollowUp(t) {                                    ; "and for prot?", "now do it for option 2"
    t := Trim(StrLower(t))
    if RegExMatch(t, "^(and|but|also|what about|how about|ok|okay|so|then|same|again|instead|now)\b")
        return true
    return StrSplit(t, " ").Length <= 10 && RegExMatch(t, "\b(it|that|this|him|her|them|those|these|he|she|they|there|option|above|previous)\b")
}

BotEnc(s) {                                        ; text -> safe for a link address (%XX for anything else)
    buf := Buffer(StrPut(s, "UTF-8")), StrPut(s, buf, "UTF-8"), out := ""
    loop buf.Size - 1 {
        b := NumGet(buf, A_Index - 1, "UChar")
        out .= (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) ? Chr(b) : Format("%{:02X}", b)
    }
    return out
}

BotDec(s) {
    bytes := Buffer(StrLen(s) + 1, 0), n := 0, i := 1
    while (i <= StrLen(s)) {
        c := SubStr(s, i, 1)
        if (c = "%" && i + 2 <= StrLen(s))
            NumPut("UChar", Integer("0x" SubStr(s, i + 1, 2)), bytes, n), i += 3
        else
            NumPut("UChar", Ord(c) & 0xFF, bytes, n), i += 1
        n++
    }
    return StrGet(bytes, n, "UTF-8")
}

BotFlat(s) => StrReplace(StrReplace(StrReplace(s, "`r"), "`t", " "), "`n", " ⏎ ")
BotUnflat(s) => StrReplace(s, " ⏎ ", "`n")
BotTitle(s) => RegExReplace(s, "(^|\s)(\w)", "$1$U2")
BotShortQ(q) => StrLen(q) > 50 ? SubStr(q, 1, 47) "…" : q

; ---- what FCO does with the answer ---------------------------------------------------------
; Links in FCO's chat lines are written {{label|action}} and drawn as links (ActLinks).
ActLinks(s) => RegExReplace(s, "\\\{\\\{(.+?)\|([A-Za-z0-9%:_.\-]+)\\\}\\\}", '{\field{\*\fldinst{HYPERLINK "fco:act:$2"}}{\fldrslt{\ul\cf10 $1\ulnone}}}')

BotAction(act) {
    p := InStr(act, ":"), kind := p ? SubStr(act, 1, p - 1) : act, arg := p ? BotDec(SubStr(act, p + 1)) : ""
    switch kind {
        case "ask":                                ; send the question to Claude after all
            prev := inp.Value, st.botForce := true, inp.Value := arg
            SendChat()
            if (prev != "" && prev != arg)
                inp.Value := prev
        case "try": inp.Value := arg, SendChat()   ; an example question: answered like a typed one
        case "wh": OpenUrl("https://www.wowhead.com/classic/search?q=" BotEnc(arg))
        case "dc": DiscordJoin(arg + 0)
        case "mix": ApplyMix(arg + 0)
        case "prof": SwitchProfile(arg)
        case "set": OpenSettings(arg)
    }
}

; The {{link}} under the mouse: its address sits just before the link's text in the chat.
BotLinkAt(a) {
    from := Max(0, a - 600), b := a + 60
    all := Buffer((b - from + 2) * 2, 0), tr := Buffer(16, 0)
    NumPut("Int", from, "Int", b, tr), NumPut("Ptr", all.Ptr, tr, 8)
    SendMessage 0x44B, 0, tr.Ptr, hist             ; EM_GETTEXTRANGE
    s := StrGet(all), act := "", pos := 1, best := 99
    while (pos := RegExMatch(s, "fco:act:([A-Za-z0-9%:_.\-]+)", &m, pos)) {
        e := from + m.Pos - 1 + m.Len              ; where the address ends; the link text follows right after
        if (Abs(a - e) <= 24 && (act = "" || Abs(a - e) < best))
            act := m[1], best := Abs(a - e)
        pos += m.Len
    }
    return act
}

BotCount(who) {
    d := FormatTime(, "yyyyMMdd")
    try IniWrite IniRead(F.botStats, d, who, 0) + 1, F.botStats, d, who
}

BotStats() {
    Pct(a, b) => a + b ? Round(100 * a / (a + b)) : 0
    d := FormatTime(, "yyyyMMdd"), nf := IniRead(F.botStats, d, "fco", 0) + 0, nc := IniRead(F.botStats, d, "claude", 0) + 0
    wf := 0, wc := 0
    loop 7 {
        dd := FormatTime(DateAdd(A_Now, 1 - A_Index, "Days"), "yyyyMMdd")
        wf += IniRead(F.botStats, dd, "fco", 0), wc += IniRead(F.botStats, dd, "claude", 0)
    }
    return "**Today:** FCO answered " nf ", Claude " nc " (" Pct(nf, nc) "% without Claude).`n**Last 7 days:** FCO " wf ", Claude " wc " (" Pct(wf, wc) "%)."
}

; ---- 1. controls ------------------------------------------------------------------------------
BotDiscord(t) {
    if !RegExMatch(t, "^(join |open |start )?(the )?discord( (channel|server|call|voice|vc))?( (1|2|one|two))?$", &m) {
        loop 2                                     ; "join <quick-join name>"
            if (S["Discord" A_Index "Name"] != "" && t = "join " StrLower(S["Discord" A_Index "Name"]))
                return {act: DiscordJoin.Bind(A_Index)}
        return ""
    }
    n := (m[6] = "1" || m[6] = "one") ? 1 : (m[6] = "2" || m[6] = "two") ? 2 : 0
    if n
        return {act: DiscordJoin.Bind(n)}
    have := []
    loop 2
        if (S["Discord" A_Index "Link"] != "")
            have.Push(A_Index)
    if (have.Length = 1)
        return {act: DiscordJoin.Bind(have[1])}
    if !have.Length
        return {act: () => OpenSettings("Discord")}
    return {text: "Which one?   {{Join " DiscordName(1) "|dc:1}}    {{Join " DiscordName(2) "|dc:2}}"}
}

BotMixCmd(t) {
    mixes := []
    loop 5
        if (mx := LoadMix(A_Index))
            mixes.Push({n: A_Index, name: mx.name})
    if RegExMatch(t, "^(volume|volumes|mix|mixes|volume mix|volume mixes|sound|audio)$") {
        if !mixes.Length
            return {act: () => OpenSettings("Volume")}
        s := "Which volume mix?"
        for x in mixes
            s .= "   {{V" x.n " " x.name "|mix:" x.n "}}"
        return {text: s}
    }
    if RegExMatch(t, "^(?:switch to |use |set |change to |load |go to )?(?:the )?(.+?)(?: mix| volume)?$", &m)
        for x in mixes
            if (m[1] = StrLower(x.name) || m[1] " mix" = StrLower(x.name) || t = StrLower(x.name))
                return {act: ApplyMix.Bind(x.n)}
    return ""
}

BotProfileCmd(t) {
    if !RegExMatch(t, "^(?:switch|change|swap|use|load)(?: to)?(?: (?:my )?(profile|character|char|toon))?(?: to)?(?: (.+))?$", &m)
        return ""
    want := Trim(m[2]), list := ListProfiles()
    if (want = "") {
        if (m[1] = "" || !list.Length)
            return ""
        s := "Which profile?"
        for name in list
            s .= "   {{" name "|prof:" BotEnc(name) "}}"
        return {text: s}
    }
    if (StrLen(want) < 3)
        return ""
    for name in list
        if (StrLower(name) = want || InStr(StrLower(name), want) = 1)
            return {act: SwitchProfile.Bind(name)}
    return ""
}

; ---- 2. math ----------------------------------------------------------------------------------
BotMath(t) {
    if RegExMatch(t, "(\d+)\s*(?:ap|attack power)\b", &a) && RegExMatch(t, "(\d+)\s*(?:str|strength)\b", &s) {
        cls := StrLower(BotProf().Get("class", ""))
        r := RegExMatch(cls, "rogue|hunter") ? 1 : 2
        sAP := s[1] * r
        win := sAP > a[1] + 0 ? "**+" s[1] " Strength**" : sAP < a[1] + 0 ? "**+" a[1] " Attack Power**" : "either one, they're equal"
        return "For a " (cls = "" ? "warrior" : cls) ", 1 Strength = " r " attack power, so +" s[1] " Str = " sAP " AP vs +" a[1] " AP. Better: " win "."
            . (r = 2 ? "`n(Strength also adds a little shield block, which only matters with a shield.)" : "")
    }
    if RegExMatch(t, "^(?:what(?:'s| is) |calc(?:ulate)? |= ?)?([\d\s.+\-*/x()]+?)\s*=?$", &m) && RegExMatch(m[1], "\d\s*[+\-*/x]\s*[\d(]") {
        try {
            v := BotCalc(StrReplace(m[1], "x", "*"))
            return Trim(m[1]) " = **" (Abs(v - Round(v)) < 0.000001 ? Round(v) : Round(v, 2)) "**"
        }
    }
    return ""
}

BotCalc(s) {
    s := RegExReplace(s, "\s"), i := 1
    v := CalcSum(s, &i)
    if (i <= StrLen(s))
        throw Error("not math")
    return v
}
CalcSum(s, &i) {
    v := CalcProd(s, &i)
    while (i <= StrLen(s) && InStr("+-", c := SubStr(s, i, 1))) {
        i++, w := CalcProd(s, &i)
        v := c = "+" ? v + w : v - w
    }
    return v
}
CalcProd(s, &i) {
    v := CalcAtom(s, &i)
    while (i <= StrLen(s) && InStr("*/", c := SubStr(s, i, 1))) {
        i++, w := CalcAtom(s, &i)
        if (c = "/" && w = 0)
            throw Error("divide by zero")
        v := c = "*" ? v * w : v / w
    }
    return v
}
CalcAtom(s, &i) {
    c := SubStr(s, i, 1)
    if (c = "-") {
        i++
        return -CalcAtom(s, &i)
    }
    if (c = "(") {
        i++, v := CalcSum(s, &i)
        if (SubStr(s, i, 1) != ")")
            throw Error("missing )")
        i++
        return v
    }
    if !RegExMatch(s, "\G\d+(?:\.\d+)?", &m, i)
        throw Error("not a number")
    i += m.Len
    return m[0] + 0
}

; ---- 3. your character --------------------------------------------------------------------
BotProf() {                                        ; the current profile's key=value lines (cached)
    static cache := Map(), stamp := ""
    path := S["Profile"] != "" ? ProfilePath(S["Profile"]) : ""
    if (path = "" || !FileExist(path))
        return Map()
    t := path FileGetTime(path) FileGetSize(path)
    if (t = stamp)
        return cache
    cache := Map(), cache.CaseSense := false, stamp := t, sect := ""
    for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
        if RegExMatch(line, "^=== (\w+) ===", &h) {
            sect := h[1]
            continue
        }
        if (sect = "LINKS" && RegExMatch(line, "^\s*(https?://\S+)", &u))
            cache["links"] := cache.Get("links", "") "`n- " u[1]
        else if (sect = "CHARACTER" && RegExMatch(line, "^([\w.]+)=(.*)$", &kv))
            cache[kv[1]] := Trim(kv[2])
    }
    return cache
}

BotProfileFact(t) {
    if !RegExMatch(t, "\b(my|am i|do i have|have i|how much)\b")
        return ""
    ; only short, plain questions about a fact. Anything that asks for advice goes to Claude.
    if (StrSplit(t, " ").Length > 9 || RegExMatch(t, "\b(should|worth|better|best|good|bad|why|when|how (do|can|to)|can i|could|would|next|upgrade|replace|compare|vs|versus|or|macro|write|make|build|talents?|rotation|need|for my|with my)\b"))
        return ""
    p := BotProf()
    if !p.Count
        return ""
    when := " (from your profile, " p.Get("detected", "?") ". In WoW, ``/fco detect`` refreshes it.)"
    if RegExMatch(t, "\b(level|lvl)\b") && p.Get("level", "") != ""
        return "You're level **" p["level"] "** " p.Get("race", "") " " p.Get("class", "") "." when
    if RegExMatch(t, "\b(gold|money|copper|silver)\b") {
        g := p.Get("gold", "")
        return (g = "" || g + 0 = 0) ? "Your profile doesn't have your gold yet. In WoW, type ``/fco detect``." : "You have **" g " gold**." when
    }
    if RegExMatch(t, "\b(class|race)\b") && p.Get("class", "") != ""
        return "You're a **" p.Get("race", "") " " p["class"] "**, level " p.Get("level", "?") "." when
    if RegExMatch(t, "\b(rep|reps|reputation|reputations|standing)\b") && p.Get("reputation", "") != "" {
        reps := StrSplit(p["reputation"], ", ")
        if RegExMatch(t, "\b(?:with|for|in|at) (?:the )?(.+)$", &f) {
            for r in reps
                if InStr(StrLower(r), Trim(f[1]))
                    return "**" r "**" when
            return "No reputation with `"" f[1] "`" in your profile yet." when
        }
        s := "Your reputations:"
        for r in reps
            s .= "`n- " r
        return s "`n" when
    }
    if RegExMatch(t, "\bquests?\b") && p.Get("quests", "") != "" {
        qs := StrSplit(p["quests"], "; "), s := "You have **" qs.Length " quests**:"
        for x in qs
            if (A_Index <= 12)
                s .= "`n- " RegExReplace(x, "\s*\(\d+\)$")
        return s (qs.Length > 12 ? "`n…and " qs.Length - 12 " more (your quest log has them all)." : "") "`n" when
    }
    if RegExMatch(t, "\b(guides?|links?)\b") && p.Get("links", "") != ""
        return "Your guide links:" p["links"]
    return ""
}

; ---- 4. saved macros ------------------------------------------------------------------------
BotMacList() {
    static list := 0, stamp := ""
    t := FileExist(F.botMac) ? FileGetTime(F.botMac) FileGetSize(F.botMac) : "none"
    if (list && t = stamp)
        return list
    list := [], stamp := t
    if FileExist(F.botMac)
        for line in StrSplit(FileRead(F.botMac, "UTF-8"), "`n", "`r")
            if ((p := StrSplit(line, "`t")).Length >= 3)
                list.Push({t: p[1], q: p[2], m: BotUnflat(p[3])})
    return list
}

BotSaveMacro(q, mac) {
    for x in BotMacList()
        if (x.m = mac)
            return
    try FileAppend FormatTime(, "yyyyMMddHHmm") "`t" BotFlat(q = "" ? "macro" : q) "`t" BotFlat(mac) "`n", F.botMac, "UTF-8"
}

BotMacros(t, ask) {
    if !RegExMatch(t, "\bmacros?\b")
        return ""
    list := BotMacList()
    if RegExMatch(t, "^(?:show |list |open |all )*(?:(?:my|saved|all) )+macros$") {
        if !list.Length
            return "No saved macros yet. Every macro Claude writes for you gets saved here by itself."
        s := "Your saved macros (newest first):"
        loop Min(5, list.Length) {
            x := list[list.Length - A_Index + 1]
            s .= "`n" BotShortQ(x.q) ":`n```````n" x.m "`n``````"
        }
        return s
    }
    if (!list.Length || RegExMatch(t, "\b(new|different|another|better|change|fix|edit|improve)\b"))
        return ""                                  ; they want a new one: that's Claude's job
    qw := BotWords(t)
    for w in ["macro", "write", "create", "good", "best"]
        if qw.Has(w)
            qw.Delete(w)
    if !qw.Count
        return ""
    best := "", bs := 0
    for x in list {
        sc := BotShared(qw, BotWords(x.q " " x.m)) / qw.Count
        if (sc > bs)
            bs := sc, best := x
    }
    if (bs < 0.5)
        return ""
    return "Your saved macro from " FormatTime(best.t, "MMM d") " (" BotShortQ(best.q) "):`n```````n" best.m "`n```````n" ask
}

; ---- 5. same question as before ------------------------------------------------------------
BotQA() {                                          ; Claude's answers from the last 24 hours
    static list := 0
    if list
        return list
    list := []
    if !FileExist(F.botQA)
        return list
    keep := "", cut := DateAdd(A_Now, -1, "Days")
    for line in StrSplit(FileRead(F.botQA, "UTF-8"), "`n", "`r") {
        p := StrSplit(line, "`t")
        if (p.Length < 3 || p[1] < SubStr(cut, 1, 12))
            continue
        list.Push({t: p[1], q: p[2], a: BotUnflat(p[3])}), keep .= line "`n"
    }
    try FileDelete F.botQA
    try FileAppend keep, F.botQA, "UTF-8"
    return list
}

BotRepeat(q, ask) {
    qw := BotWords(q)
    if (qw.Count < 2)
        return ""
    best := "", bs := 0
    for x in BotQA() {
        xw := BotWords(x.q), sh := BotShared(qw, xw)
        sc := sh / (qw.Count + xw.Count - sh)
        if (sc >= bs)
            bs := sc, best := x
    }
    if (bs < 0.8)
        return ""
    return "You asked this on " FormatTime(best.t, "MMM d, h:mm tt") ". Claude said:`n" best.a "`n" ask
}

; Claude answered: keep its macros and (when it's a stand-alone question) the answer itself.
BotLearn(reply, hadMark) {
    q := st.botPendingQ, st.botPendingQ := ""
    pos := 1
    while (pos := RegExMatch(reply, "s)``````[^\n]*\n(.*?)``````", &m, pos)) {
        pos += m.Len
        mac := RTrim(m[1], "`r`n ")
        if RegExMatch(mac, "m)^\s*(/\w|#show)")
            BotSaveMacro(st.botLastQ, mac)
    }
    if (q = "" || hadMark || InStr(reply, "🔍") || RegExMatch(reply, "i)couldn't answer|isn't running|restricted software"))
        return
    BotQA().Push({t: FormatTime(, "yyyyMMddHHmm"), q: q, a: reply})
    try FileAppend FormatTime(, "yyyyMMddHHmm") "`t" BotFlat(q) "`t" BotFlat(reply) "`n", F.botQA, "UTF-8"
}

; ---- 6. quick lookups ---------------------------------------------------------------------
BotLookup(t, ask) {
    if !RegExMatch(t, "^(?:/wh|wowhead|look ?up|where (?:is|are|can i find|do i find|to find)|where's|wheres|who drops|what drops|what mob drops|which mob drops)\s+(?:the |a |an )?(.+?)(?:\s+(?:drop|drops|located|spawn|spawns|from|at|come from|found))?$", &m)
        return ""
    thing := Trim(m[1])
    if (thing = "" || StrSplit(thing, " ").Length > 6 || RegExMatch(thing, "\b(i|my|me|it|that|this|he|she|they|them|we|you)\b"))
        return ""
    s := "**" BotTitle(thing) "**:   {{Open on Wowhead|wh:" BotEnc(thing) "}}"
    if ((n := BotNotesFor(BotWords(thing), 1.0)) != "")
        s .= "`nFrom your game notes:`n" n
    return s "`n" ask
}

; ---- 7. game notes ------------------------------------------------------------------------
BotNotesFor(qw, need, most := 3) {
    if (!qw.Count || !FileExist(DIR "\game-notes.md"))
        return ""
    hits := []
    for line in StrSplit(FileRead(DIR "\game-notes.md", "UTF-8"), "`n", "`r") {
        if !RegExMatch(line, "^\s*-\s+(.+)", &lm)
            continue
        sh := BotShared(qw, BotWords(lm[1]))
        if (sh / qw.Count >= need && sh >= Min(3, qw.Count))
            hits.Push({s: sh, t: lm[1]})
    }
    out := ""
    loop Min(most, hits.Length) {                  ; best matches first
        bi := 1
        for i, h in hits
            if (h.s > hits[bi].s)
                bi := i
        out .= (out = "" ? "" : "`n") "- " hits[bi].t
        hits.RemoveAt(bi)
    }
    return out
}

BotNotes(q, ask) {
    qw := BotWords(q)
    if (qw.Count < 2)
        return ""
    n := BotNotesFor(qw, 0.6)
    return n = "" ? "" : "From your game notes (Claude's earlier research):`n" n "`n" ask
}

; The quiet screen photo only goes along when the message could be about something on screen
; (pictures are the most expensive part of a message for Claude).
ScreenWorthy(t) => RegExMatch(t, "i)\b(this|that|these|those|here|screen|see|look|looking|shown|showing|button|icon|bar|talents?|tooltip|items?|bags?|gear|equip|equipped|quest|map|where|which|wearing|weapon|highlight|spot|point|mark|show|ui|window|frame|addon|error|stance|minimap|tracker|target|him|her|he|she|it|npc|mob|boss|loot)\b")
