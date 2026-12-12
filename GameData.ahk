; ============================================================================================
;  FCO game data: answers about items, drops, vendors, quests, NPCs and spells without Claude.
;  Reads data\game-*.db (made by DataPack.ps1 from the open ForeverDB database) with the search
;  engine that's part of Windows (winsqlite3.dll). Read only. Every lookup takes milliseconds.
;    GdAnswer(q)  -> FCO's own answer, or "" when the question needs thinking (then it's Claude's)
;    GdFacts(q)   -> short facts about the things named in a message, sent along to Claude so it
;                    doesn't have to search the web for them
; ============================================================================================
class Gd {
    static h := 0, file := "", build := "", tried := 0, stats := "", v2 := false
    static Open() {
        if this.h
            return true
        if (this.tried && A_TickCount - this.tried < 5000)
            return false
        this.tried := A_TickCount, best := ""
        best := GdNewest("game")
        if (best = "" || !DllCall("LoadLibrary", "Str", "winsqlite3.dll", "Ptr"))
            return false
        p := DIR "\data\" best, u := Buffer(StrPut(p, "UTF-8")), StrPut(p, u, "UTF-8")
        if DllCall("winsqlite3\sqlite3_open_v2", "Ptr", u, "Ptr*", &h := 0, "Int", 1, "Ptr", 0) {    ; 1 = read only
            DllCall("winsqlite3\sqlite3_close", "Ptr", h)
            return false
        }
        this.h := h, this.file := p
        try this.build := this.Q("SELECT v FROM meta WHERE k='build'")[1][1]
        catch {                                    ; damaged file: forget it, the next check builds a new one
            this.Close()
            try FileDelete p
            return false
        }
        Loop Files DIR "\data\game-*.db"           ; older versions
            if (A_LoopFileName != best)
                try FileDelete A_LoopFileFullPath
        this.v2 := false, this.stats := ""
        try this.v2 := this.Q("SELECT v FROM meta WHERE k='schema'")[1][1] >= 2
        best := GdNewest("stats")                  ; item stats: a second file, joined in as "s"
        if (best != "") {
            try {
                this.Q("ATTACH ? AS s", DIR "\data\" best), this.stats := this.Q("SELECT v FROM s.info WHERE k='ver'")[1][1]
                Loop Files DIR "\data\stats-*.db"
                    if (A_LoopFileName != best)
                        try FileDelete A_LoopFileFullPath
            } catch
                this.stats := ""
        }
        return true
    }
    static Close() {
        if this.h
            DllCall("winsqlite3\sqlite3_close_v2", "Ptr", this.h), this.h := 0
    }
    ; Runs one query. ? marks are filled with the extra parameters, so nothing typed can change the query.
    static Q(sql, args*) {
        rows := []
        if DllCall("winsqlite3\sqlite3_prepare16_v2", "Ptr", this.h, "WStr", sql, "Int", -1, "Ptr*", &s := 0, "Ptr", 0)
            throw Error("game data: " DllCall("winsqlite3\sqlite3_errmsg16", "Ptr", this.h, "WStr"), , sql)
        for i, a in args {
            if (a is Integer)
                DllCall("winsqlite3\sqlite3_bind_int64", "Ptr", s, "Int", i, "Int64", a)
            else
                DllCall("winsqlite3\sqlite3_bind_text16", "Ptr", s, "Int", i, "WStr", String(a), "Int", -1, "Ptr", -1)
        }
        n := DllCall("winsqlite3\sqlite3_column_count", "Ptr", s)
        while (DllCall("winsqlite3\sqlite3_step", "Ptr", s) = 100) {
            row := []
            loop n {
                switch DllCall("winsqlite3\sqlite3_column_type", "Ptr", s, "Int", A_Index - 1) {
                    case 1: row.Push(DllCall("winsqlite3\sqlite3_column_int64", "Ptr", s, "Int", A_Index - 1, "Int64"))
                    case 2: row.Push(DllCall("winsqlite3\sqlite3_column_double", "Ptr", s, "Int", A_Index - 1, "Double"))
                    case 5: row.Push("")
                    default: row.Push(DllCall("winsqlite3\sqlite3_column_text16", "Ptr", s, "Int", A_Index - 1, "WStr"))
                }
            }
            rows.Push(row)
        }
        DllCall("winsqlite3\sqlite3_finalize", "Ptr", s)
        return rows
    }
}

GdNewest(kind) {                                   ; by date, not by name: the names start with the data's day, not its age
    best := "", at := ""
    Loop Files DIR "\data\" kind "-*.db"
        if (best = "" || StrCompare(A_LoopFileTimeModified A_LoopFileName, at) > 0)
            best := A_LoopFileName, at := A_LoopFileTimeModified A_LoopFileName
    return best
}
; ---- keeping the data fresh (hidden, at most once a week; a plain download, nothing about you is sent) ----
GdState() {                                        ; ["ok"|"busy"|"error"|"", detail]
    try s := StrSplit(FileRead(DIR "\data\state.txt", "UTF-8"), "|", , 2)
    catch
        return ["", ""]
    return [s[1], s.Length > 1 ? Trim(s[2], "`r`n ") : ""]
}
GdReady() => Gd.Open() ? Gd.build : ""
GdStatsVer() => Gd.Open() ? Gd.stats : ""
GdUpdate(force := false) {
    if (!FileExist(DIR "\DataPack.ps1") || FileExist(DIR "\data\building.flag") && !force)
        return
    old := Gd.Open() && (!Gd.v2 || Gd.stats = "")   ; made by an older FCO: no item stats yet
    if (!old && Gd.h && Gd.stats != "")             ; the game was patched: fetch the new numbers
        try old := RegExMatch(BotProf().Get("game", ""), "^(\S+) build (\d+)", &b) && Gd.stats != b[1] "." b[2]
    if (!force && FileExist(DIR "\data\state.txt") && DateDiff(A_Now, FileGetTime(DIR "\data\state.txt"), "Hours") < (GdState()[1] = "ok" && !old ? 168 : 6) && !(old && GdState()[1] = "ok" && !FileExist(DIR "\data\stats.txt")))
        return
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\DataPack.ps1"', DIR, "Hide"
    SetTimer GdWatch, 3000
}
GdWatch() {                                        ; switch to the new file when it's ready
    if FileExist(DIR "\data\building.flag")
        return
    SetTimer GdWatch, 0
    old := Gd.build, had := Gd.stats, Gd.Close(), Gd.tried := 0
    if (Gd.Open() && had = "" && Gd.stats != "" && old != "")
        AddHist("Note", "New: FCO now knows the real stats of every item. Try ``best helm for me``, ``is Ravager an upgrade`` or ``what enchants fit my boots``.")
    else if (Gd.h && Gd.build != old)
        AddHist("Note", old = "" ? "Game data is ready: ask FCO about any item, drop, vendor, quest, NPC or spell. It answers by itself, instantly." : "Game data updated (" Gd.build ").")
}

; ---- names --------------------------------------------------------------------------------------
GdNorm(s) {
    s := Trim(RegExReplace(RegExReplace(StrLower(s), "['’]"), "[^a-z0-9]+", " "))
    return SubStr(s, 1, 4) = "the " ? SubStr(s, 5) : s
}
GdDist(a, b) {                                     ; how many letters apart two words are
    prev := []
    loop StrLen(b) + 1
        prev.Push(A_Index - 1)
    loop StrLen(a) {
        i := A_Index, cur := [i], ca := SubStr(a, i, 1)
        loop StrLen(b)
            cur.Push(Min(prev[A_Index + 1] + 1, cur[A_Index] + 1, prev[A_Index] + (ca = SubStr(b, A_Index, 1) ? 0 : 1)))
        prev := cur
    }
    return prev[prev.Length]
}
; The thing a name stands for: {kind, id, name, guess}. kinds = which sorts of things make sense, best first.
GdFind(text, kinds, fuzzy := true) {
    n := GdNorm(text)
    if (StrLen(n) < 3)
        return ""
    for k in kinds
        if (r := GdExact(n, k))
            return r
    if (StrLen(n) > 4 && SubStr(n, -1) = "s")      ; "ravagers" -> "ravager"
        for k in kinds
            if (r := GdExact(SubStr(n, 1, -1), k))
                return r
    if (!fuzzy || StrLen(n) < 5)
        return ""
    tri := "", c := StrReplace(n, " ")
    for v in [n, c]
        loop StrLen(v) - 2
            tri .= (tri = "" ? "" : " OR ") '"' SubStr(v, A_Index, 3) '"'
    best := "", bd := 99, bk := 99
    for r in Gd.Q("SELECT norm,kind,id FROM fz WHERE fz MATCH ? ORDER BY rank LIMIT 25", tri) {
        ki := 0
        for i, k in kinds
            if (k = r[2])
                ki := i
        if !ki
            continue
        dd := GdDist(c, StrReplace(r[1], " "))     ; spaces don't count: "gan zulah" = "ganzulah"
        if (dd < bd || dd = bd && ki < bk)
            bd := dd, bk := ki, best := r
    }
    if (best = "" || bd > Max(1, StrLen(c) // 5))
        return ""
    r := GdExact(best[1], best[2])
    if r
        r.guess := bd > 0
    return r
}
GdExact(n, kind) {
    switch kind {                                  ; several things can share a name: take the one players mean
        case "spell": rows := Gd.Q("SELECT n.id,n.name FROM names n JOIN spell s ON s.id=n.id WHERE n.norm=? AND n.kind='spell' ORDER BY (n.id IN (SELECT id FROM classspell)) DESC, (s.lvl<=?) DESC, s.lvl DESC, length(s.d) DESC LIMIT 1", n, GdLevel())
        case "npc": rows := Gd.Q("SELECT n.id,n.name FROM names n WHERE n.norm=? AND n.kind='npc' ORDER BY ('c'||n.id IN (SELECT k FROM loc)) DESC, (SELECT count(*) FROM src WHERE sid=n.id) DESC LIMIT 1", n)
        case "item": rows := Gd.Q("SELECT n.id,n.name FROM names n WHERE n.norm=? AND n.kind='item' ORDER BY (SELECT count(*) FROM src WHERE item=n.id) DESC, n.id LIMIT 1", n)
        case "quest": rows := Gd.Q("SELECT n.id,n.name FROM names n WHERE n.norm=? AND n.kind='quest' ORDER BY (n.id IN (SELECT quest FROM qlink)) DESC, n.id LIMIT 1", n)
        case "obj": rows := Gd.Q("SELECT n.id,n.name FROM names n WHERE n.norm=? AND n.kind='obj' ORDER BY (SELECT sum(n) FROM loc WHERE k='o'||n.id) DESC LIMIT 1", n)
        default: rows := Gd.Q("SELECT id,name FROM names WHERE norm=? AND kind=? LIMIT 1", n, kind)
    }
    return rows.Length ? {kind: kind, id: rows[1][1], name: rows[1][2], guess: false} : ""
}
GdLevel() {
    try lv := BotProf().Get("level", "")
    catch
        lv := ""
    return IsInteger(lv) && lv > 1 ? lv + 0 : 60
}

GdSide() {                                         ; the player's side: "H" or "A" ("" = not known yet: show both)
    try return SubStr(BotProf().Get("faction", ""), 1, 1)
    return ""
}
GdMap() {                                          ; the zone the player was last seen in
    try z := Trim(StrSplit(BotProf().Get("zone", ""), "/")[1])
    catch
        return 0
    return (z != "" && (r := Gd.Q("SELECT id FROM names WHERE norm=? AND kind='zone'", GdNorm(z))).Length) ? r[1][1] : 0
}
; "where is the flight master in feralas", "nearest innkeeper", "warrior trainer in orgrimmar"
GdService(t) {
    static SK := Map("flight master", "f", "flight path", "f", "flightmaster", "f", "innkeeper", "i", "inn", "i", "bank", "b", "banker", "b", "auction house", "a", "auctioneer", "a", "ah", "a", "stable master", "s", "stable", "s", "repair", "r", "repairs", "r", "repair vendor", "r")
    if !RegExMatch(t, "^(?:where(?:'s|s| is| are| can i find)? |find |nearest |closest )?(?:the |a |an |my |nearest |closest )*(flight ?master|flight path|innkeeper|inn|bank|banker|auction house|auctioneer|ah|stable(?: master)?|repairs?(?: vendor)?|([a-z ]+?) trainer)(?: (?:in|at|near) (?:the )?(.+))?$", &m)
        return ""
    zh := m[3] != "" ? GdFind(m[3], ["zone"]) : ""
    mid := zh ? zh.id : m[3] = "" ? GdMap() : 0
    if !mid
        return m[3] != "" ? "" : "I don't know which zone you're in yet. Name it (``" m[1] " in Feralas``), or type ``/fco detect`` in WoW."
    zn := Gd.Q("SELECT name FROM map WHERE id=?", mid)[1][1]
    cond := m[2] != "" ? "n.sub LIKE ?" : "n.id IN (SELECT id FROM nsvc WHERE instr(s,?))"
    rows := Gd.Q("SELECT n.name,n.sub,l.x,l.y FROM loc l JOIN npc n ON 'c'||n.id=l.k LEFT JOIN nfac f ON f.id=n.id WHERE l.map=? AND " cond " AND (f.f IS NULL OR instr(f.f,?)) LIMIT 4", mid, m[2] != "" ? m[2] " Trainer%" : SK[m[1]], GdSide())
    if !rows.Length
        return "No " m[1] " for your side on record in **" zn "**."
    out := "**" BotTitle(m[1]) "** in " zn ":"
    for r in rows
        out .= "`n- " r[1] (r[2] != "" ? " <" r[2] ">" : "") " at **" Round(r[3]) ", " Round(r[4]) "**"
    return out
}

; ---- small pieces of an answer ------------------------------------------------------------------
GdMoney(c) {
    out := ""
    for p in [[10000, "g"], [100, "s"], [1, "c"]]
        if (n := c // p[1]) {
            out .= (out = "" ? "" : " ") n p[2]
            c := Mod(c, p[1])
        }
    return out = "" ? "0c" : out
}
GdPct(c) => c <= 0 ? "" : " (" (c >= 1000 ? Round(c / 100) : c >= 100 ? Round(c / 100, 1) : Round(c / 100, 2)) "%)"
GdWhere(k) {                                       ; "Stranglethorn Vale 23, 9"
    rows := Gd.Q("SELECT m.name,l.x,l.y,l.n FROM loc l JOIN map m ON m.id=l.map WHERE l.k=? ORDER BY l.n DESC LIMIT 2", k)
    out := ""
    for r in rows
        out .= (out = "" ? "" : "; ") r[1] " **" Round(r[2]) ", " Round(r[3]) "**" (r[4] > 3 ? " (" r[4] " spots)" : "")
    if (out = "" && (r := Gd.Q("SELECT d.name FROM inside i JOIN dng d ON d.area=i.area WHERE i.k=? LIMIT 1", k)).Length)
        out := "inside " r[1][1]
    return out
}
GdNpcLine(id, where := true) {
    r := Gd.Q("SELECT name,lo,hi,rank FROM npc WHERE id=?", id)
    if !r.Length
        return ""
    r := r[1], lv := r[2] ? " (" (r[2] = r[3] ? r[2] : r[2] "-" r[3]) (r[4] = 1 || r[4] = 2 ? " elite" : r[4] = 3 ? " boss" : r[4] = 4 ? " rare" : "") ")" : ""
    return r[1] lv (where && (w := GdWhere("c" id)) != "" ? ", " w : "")
}
GdKeyName(k) {                                     ; "c123" / "o45" -> its name and place
    id := SubStr(k, 2) + 0
    if (SubStr(k, 1, 1) = "c")
        return GdNpcLine(id)
    if (SubStr(k, 1, 1) = "i")
        return (r := Gd.Q("SELECT name FROM item WHERE id=?", id)).Length ? "the item " r[1][1] : ""
    r := Gd.Q("SELECT name FROM obj WHERE id=?", id)
    return r.Length ? r[1][1] ((w := GdWhere(k)) != "" ? ", " w : "") : ""
}

; ---- cards ----------------------------------------------------------------------------------------
GdItem(id, full := true) {
    static Q := ["Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary"], INV := Map(1, "Head", 2, "Neck", 3, "Shoulder", 5, "Chest", 6, "Waist", 7, "Legs", 8, "Feet", 9, "Wrist", 10, "Hands", 11, "Finger", 12, "Trinket", 13, "One-hand", 14, "Shield", 15, "Bow", 16, "Back", 17, "Two-hand", 18, "Bag", 20, "Chest", 21, "Main hand", 22, "Off hand", 23, "Held in off-hand", 25, "Thrown", 26, "Ranged", 28, "Relic")
        , ARM := Map(1, "Cloth", 2, "Leather", 3, "Mail", 4, "Plate"), WEP := Map(0, "Axe", 1, "Axe", 2, "Bow", 3, "Gun", 4, "Mace", 5, "Mace", 6, "Polearm", 7, "Sword", 8, "Sword", 10, "Staff", 13, "Fist", 15, "Dagger", 16, "Thrown", 18, "Crossbow", 19, "Wand")
    r := Gd.Q("SELECT i.name,ifnull(i.q,0),ifnull(i.req,0),ifnull(i.ilvl,0),ifnull(i.cls,-1),ifnull(i.sub,-1),ifnull(i.inv,0),ifnull(p.buy,0),ifnull(p.sell,0) FROM item i LEFT JOIN price p ON p.id=i.id WHERE i.id=?", id)[1]
    kind := INV.Get(r[7], ""), sort := r[5] = 4 ? ARM.Get(r[6], "") : r[5] = 2 ? WEP.Get(r[6], "") : ""
    s := "**" r[1] "**: " (r[2] >= 0 && r[2] < Q.Length ? Q[r[2] + 1] : "") (kind != "" ? ", " kind (sort != "" ? " " sort : "") : "")
        . (r[4] > 1 ? ", item level " r[4] : "") (r[3] > 1 ? ", needs level " r[3] : "")
    if (it := GdItemStats(id)) {
        if ((x := GdStatLine(it)) != "")
            s .= "`n- " x
        if (it.odd)
            s .= "`n- Plus a special bonus (see its tooltip)"
    }
    s .= GdEffects(id)
    if (GdHasStats() && (k := Gd.Q("SELECT t,slots FROM s.kit WHERE item=?", id)).Length && InStr(k[1][1], "+"))
        s .= "`n- Adds " k[1][1] " to: " StrReplace(Trim(k[1][2]), " ", ", ")
    if (full && it && (c := GdCompare({id: id}, "")) != "" && RegExMatch(c, "gives: (.*)", &df) && RegExMatch(c, "`n\*\*(.+?)\*\* \(you wear", &wn) && it.v["dps"] + it.v["armor"] + it.bud > 0 && !InStr(wn[1], r[1]))
        s .= "`n- Compared with your " wn[1] ": " df[1]
    src := GdItemSources(id, full ? 5 : 3)
    if (src != "")
        s .= "`n" src
    if (full && (x := GdAhText(id)) != "")
        s .= "`n- Price: " x
    if (full && r[9])
        s .= "`n- Sells to a vendor for " GdMoney(r[9])
    return s
}
GdItemSources(id, most := 5) {
    s := "", n := 0
    total := Gd.Q("SELECT count(*) FROM src WHERE item=? AND kind='npc'", id)[1][1]
    w := Gd.Q("SELECT lvl FROM world WHERE item=?", id)
    if (w.Length && total > 8)
        s .= "`n- World drop: many creatures around level " w[1][1] "+ (low chance, so check the auction house)"
    else
        for r in Gd.Q("SELECT sid,chance FROM src WHERE item=? AND kind='npc' ORDER BY chance DESC LIMIT " most, id)
            if ((l := GdNpcLine(r[1], A_Index <= 3)) != "")
                s .= "`n- Drops from " l GdPct(r[2]), n++
    if (total > most && !w.Length)
        s .= "`n- …and " total - most " more creatures"
    was := ""
    for r in Gd.Q("SELECT s.sid,s.chance,o.name FROM src s JOIN obj o ON o.id=s.sid WHERE s.item=? AND s.kind='obj' ORDER BY (s.chance>=5000) DESC, (SELECT sum(n) FROM loc WHERE k='o'||s.sid) DESC LIMIT 6", id)
        if (r[3] != was && (was := r[3]) != "" && n++ < most + 2)
            s .= "`n- Found in " GdKeyName("o" r[1]) GdPct(r[2])
    for r in Gd.Q("SELECT i.name,s.chance FROM src s JOIN item i ON i.id=s.sid WHERE s.item=? AND s.kind='item' ORDER BY s.chance DESC LIMIT 2", id)
        s .= "`n- Inside " r[1] GdPct(r[2])
    v := Gd.Q("SELECT s.sid FROM src s LEFT JOIN nfac f ON f.id=s.sid WHERE s.item=? AND s.kind='vend' AND (f.f IS NULL OR instr(f.f,?)) ORDER BY ('c'||s.sid IN (SELECT k FROM loc WHERE map=?)) DESC LIMIT 60", id, GdSide(), GdMap()), vs := ""
    for r in v
        if (A_Index <= 2 && (l := GdNpcLine(r[1])) != "")
            vs .= (vs = "" ? "" : "; ") l
    if (vs != "")
        s .= "`n- Sold by " vs (v.Length > 2 ? " (+" v.Length - 2 " more)" : "") ((p := Gd.Q("SELECT buy FROM price WHERE id=?", id)).Length && p[1][1] ? " for " GdMoney(p[1][1]) : "")
    for r in Gd.Q("SELECT q.name,ifnull(q.lvl,0) FROM src s JOIN quest q ON q.id=s.sid WHERE s.item=? AND s.kind='quest' LIMIT 3", id)
        s .= "`n- Quest reward: " r[1] (r[2] > 0 ? " (" r[2] ")" : "")
    for r in Gd.Q("SELECT s.name FROM makes m JOIN spell s ON s.id=m.spell WHERE m.item=? LIMIT 1", id)
        s .= "`n- Crafted: " r[1]
    if !InStr(s, "Crafted:")                        ; made by players: the recipe is an item of its own
        for r in Gd.Q("SELECT i.name FROM item i WHERE i.cls=9 AND i.name LIKE '%: '||(SELECT name FROM item WHERE id=?) LIMIT 1", id)
            s .= "`n- Crafted by players (" r[1] ")"
    return LTrim(s, "`n")
}
GdNpc(id, full := true) {
    static SVC := Map("v", "vendor", "r", "repairs", "i", "innkeeper", "t", "trainer", "b", "banker", "a", "auctioneer", "s", "stable master", "f", "flight master", "q", "quest giver")
    r := Gd.Q("SELECT n.name,n.sub,ifnull(n.lo,0),ifnull(n.hi,0),ifnull(n.rank,0),f.f,s.s FROM npc n LEFT JOIN nfac f ON f.id=n.id LEFT JOIN nsvc s ON s.id=n.id WHERE n.id=?", id)[1]
    s := "**" r[1] "**" (r[2] != "" ? " <" r[2] ">" : "") (r[3] && r[3] < 0 ? ": boss" : r[3] ? ": level " (r[3] = r[4] ? r[3] : r[3] "-" r[4]) : "") (r[5] = 1 || r[5] = 2 ? " elite" : r[5] = 3 && r[3] > 0 ? " boss" : r[5] = 4 ? " rare" : "")
    if (r[6] != "")
        s .= ", friendly to " (r[6] = "A" ? "Alliance" : r[6] = "H" ? "Horde" : "both sides")
    job := ""
    loop parse r[7]
        if SVC.Has(A_LoopField)
            job .= (job = "" ? "" : ", ") SVC[A_LoopField]
    w := GdWhere("c" id)
    s .= "`n- Where: " (w != "" ? w : "no map spot known (often means inside a dungeon)")
    if (n := Gd.Q("SELECT t FROM note WHERE k=?", "c" id)).Length
        s .= "`n- Tip: " n[1][1]
    if (job != "" && full)
        s .= "`n- Does: " job
    if full {
        d := GdNpcDrops(id, 5)
        if (d != "")
            s .= "`n- Best drops: " d
        q := ""
        for x in Gd.Q("SELECT DISTINCT q.name,ifnull(q.lvl,0) FROM qlink l JOIN quest q ON q.id=l.quest WHERE l.k=? AND l.kind='start' ORDER BY q.lvl LIMIT 6", "c" id)
            q .= (q = "" ? "" : ", ") x[1] (x[2] > 0 ? " (" x[2] ")" : "")
        if (q != "")
            s .= "`n- Gives quests: " q
    }
    return s
}
GdNpcDrops(id, most) {                             ; worthwhile loot first: quality, then chance
    d := ""
    for x in Gd.Q("SELECT i.name,s.chance FROM src s JOIN item i ON i.id=s.item WHERE s.sid=? AND s.kind='npc' AND s.item NOT IN (SELECT item FROM world) AND i.q>=1 AND (s.chance>=100 OR i.q>=3) ORDER BY (i.q>=2) DESC, i.q DESC, s.chance DESC LIMIT " most, id)
        d .= (d = "" ? "" : ", ") x[1] GdPct(x[2])
    return d
}
GdQuest(id, full := true) {
    r := Gd.Q("SELECT q.name,ifnull(q.lvl,0),ifnull(q.min,0),t.o,ifnull(w.money,0),ifnull(w.xp,0) FROM quest q LEFT JOIN qtext t ON t.id=q.id LEFT JOIN qrw w ON w.id=q.id WHERE q.id=?", id)[1]
    s := "**" r[1] "**: quest" (r[2] > 0 ? ", level " r[2] : "") (r[3] > 1 ? ", from level " r[3] : "")
    if (r[4] != "")
        s .= "`n- Do: " r[4]
    for kind in ["start", "end"]
        for x in Gd.Q("SELECT k FROM qlink WHERE quest=? AND kind=? LIMIT 2", id, kind)
            if ((l := GdKeyName(x[1])) != "")
                s .= "`n- " (kind = "start" ? "Starts at " : "Turn in to ") l
    if full {
        p := ""
        for x in Gd.Q("SELECT q.name FROM qpre p JOIN quest q ON q.id=p.pre WHERE p.id=? LIMIT 2", id)
            p .= (p = "" ? "" : " or ") x[1]
        if (p != "")
            s .= "`n- Do first: " p
        for x in Gd.Q("SELECT q.name FROM qpre p JOIN quest q ON q.id=p.id WHERE p.pre=? LIMIT 1", id)
            s .= "`n- Next: " x[1]
        rw := ""
        for x in Gd.Q("SELECT i.name FROM src s JOIN item i ON i.id=s.item WHERE s.sid=? AND s.kind='quest' LIMIT 6", id)
            rw .= (rw = "" ? "" : ", ") x[1]
        if (r[5] && r[5] > 0)
            rw .= (rw = "" ? "" : ", ") GdMoney(r[5])
        if (r[6] && r[6] > 0)
            rw .= (rw = "" ? "" : ", ") r[6] " XP"
        if (rw != "")
            s .= "`n- Rewards: " rw
    }
    return s
}
GdSpell(id) {
    r := Gd.Q("SELECT name,rank,d,ifnull(cd,0),ifnull([cast],0),ifnull(cost,0),ifnull(ptype,0),ifnull(lvl,0),ifnull(rmax,0) FROM spell WHERE id=?", id)[1]
    bits := ""
    if r[6]
        bits .= ", " (r[7] = 1 ? Round(r[6] / 10) " rage" : r[7] = 3 ? r[6] " energy" : r[6] " mana")
    bits .= r[5] > 0 ? ", " Round(r[5] / 1000, 1) " s cast" : ", instant"
    if (r[4] > 0)
        bits .= ", " (r[4] >= 60000 ? Round(r[4] / 60000, 1) " min" : Round(r[4] / 1000, 1) " s") " cooldown"
    if (r[9] > 5)
        bits .= ", " r[9] " yd"
    bits := StrReplace(bits, ".0 ", " ")
    return "**" r[1] "**" (r[2] != "" ? " (" r[2] (r[8] > 1 ? ", level " r[8] : "") ")" : "") ": " LTrim(bits, ", ") "`n- " r[3]
}
GdCard(x, full := true) {
    switch x.kind {
        case "item": return GdItem(x.id, full)
        case "npc": return GdNpc(x.id, full)
        case "quest": return GdQuest(x.id, full)
        case "spell": return GdSpell(x.id)
        case "obj": return "**" x.name "**" ((w := GdWhere("o" x.id)) != "" ? "`n- Where: " w : "")
        case "dungeon":
            r := Gd.Q("SELECT d.name,m.name,d.x,d.y FROM dng d LEFT JOIN map m ON m.id=d.map WHERE d.area=?", x.id)[1]
            return "**" r[1] "**: dungeon`n- Entrance: " r[2] " **" Round(r[3]) ", " Round(r[4]) "**"
    }
    return ""
}

; ---- gear: real item stats, upgrades, enchants -----------------------------------------------------
; Stats come from data\stats-*.db: the item records in WoW's own cache + the game's client tables (DataPack.ps1),
; worked out with the game's formula. Scores are a rough guide per class and role, and FCO says so.
class Gear {
    static COLS := ["str", "agi", "sta", "inte", "spi", "ap", "rap", "crit", "hit", "haste", "def", "dodge", "parry", "blk", "bval", "sp", "heal", "sdmg", "mp5", "hp5", "xarm"]
    static NAMES := Map("str", " Strength", "agi", " Agility", "sta", " Stamina", "inte", " Intellect", "spi", " Spirit", "ap", " Attack Power", "rap", " Ranged Attack Power", "crit", "% crit", "hit", "% hit", "haste", "% haste", "def", " Defense", "dodge", "% dodge", "parry", "% parry", "blk", "% block", "bval", " block value", "sp", " spell power", "heal", " healing", "sdmg", " spell damage", "mp5", " mana per 5 s", "hp5", " health per 5 s", "xarm", " bonus Armor", "armor", " Armor", "dps", " DPS")
    static BITS := Map("warrior", 1, "paladin", 2, "hunter", 4, "rogue", 8, "priest", 16, "shaman", 64, "mage", 128, "warlock", 256, "druid", 1024)
    static ARMOR := Map("warrior", 4, "paladin", 4, "hunter", 3, "shaman", 3, "rogue", 2, "druid", 2)     ; the heaviest kind at 40+
    static WEAPONS := Map("warrior", "0,1,2,3,4,5,6,7,8,10,13,15,16,18", "paladin", "0,1,4,5,6,7,8", "hunter", "0,1,2,3,6,7,8,10,13,15,16,18", "rogue", "2,3,4,7,13,15,16,18", "priest", "4,10,15,19", "shaman", "0,1,4,5,10,13,15", "mage", "7,10,15,19", "warlock", "7,10,15,19", "druid", "4,5,6,10,13,15")
    static W := Map(
        "melee damage", Map("str", 2, "agi", 1.1, "ap", 1, "crit", 22, "hit", 20, "haste", 18, "sta", 0.5, "armor", 0.02, "xarm", 0.02, "dps", 14),
        "agility damage", Map("str", 1, "agi", 2.1, "ap", 1, "crit", 22, "hit", 20, "haste", 18, "sta", 0.5, "armor", 0.02, "xarm", 0.02, "dps", 14),
        "feral damage", Map("str", 2, "agi", 1.6, "ap", 1, "crit", 22, "hit", 20, "haste", 10, "sta", 0.6, "armor", 0.04, "xarm", 0.04, "dps", 0),
        "ranged damage", Map("agi", 2.3, "ap", 0.1, "rap", 1, "crit", 24, "hit", 20, "haste", 14, "sta", 0.4, "inte", 0.3, "armor", 0.01, "dps", 14),
        "tanking", Map("sta", 2, "str", 0.9, "agi", 1.3, "ap", 0.3, "def", 2, "dodge", 22, "parry", 22, "blk", 12, "bval", 0.6, "hit", 10, "crit", 6, "armor", 0.12, "xarm", 0.12, "dps", 6),
        "spell damage", Map("sp", 1, "sdmg", 1, "crit", 9, "hit", 10, "haste", 10, "inte", 0.45, "spi", 0.25, "sta", 0.4, "mp5", 1, "armor", 0.01),
        "healing", Map("sp", 1, "heal", 0.55, "sdmg", 0.1, "crit", 5, "inte", 0.6, "spi", 0.6, "mp5", 2.2, "haste", 8, "sta", 0.3, "armor", 0.01))
    ; what a player calls it -> equipment type numbers, its line in the profile, its place in the enchant list
    static SLOTS := [["helms?|helmets?|head ?(?:slot|piece|gear)|hat|hood", "helm", "1", "Head", "head"], ["necklaces?|neck|amulets?|pendants?", "necklace", "2", "Neck", ""], ["shoulders?|shoulder ?pads?|pauldrons|spaulders", "shoulders", "3", "Shoulder", "shoulder"]
        , ["cloaks?|capes?|back ?(?:slot|piece)", "cloak", "16", "Back", "back"], ["chest|chest ?piece|robes?|breastplate|tunic", "chest", "5,20", "Chest", "chest"], ["bracers?|wrists?|vambraces", "bracers", "9", "Wrist", "wrist"], ["off ?-?hands?", "off-hand", "13,22,23,14", "OffHand", "weapon"], ["gloves?|hand ?slot|gauntlets?", "gloves", "10", "Hands", "hands"], ["belts?|waist|girdle", "belt", "6", "Waist", ""], ["legs?|leggings|pants|legplates", "legs", "7", "Legs", "legs"], ["boots?|feet|shoes", "boots", "8", "Feet", "feet"], ["rings?|fingers?", "ring", "11", "Finger1", "finger"], ["trinkets?", "trinket", "12", "Trinket1", ""]
        , ["shields?", "shield", "14", "OffHand", "shield"], ["2h|two ?-?hand(?:ed|er|ers)?(?: \w+)?|staff|staffs|staves|polearms?", "two-hander", "17", "MainHand", "2h"], ["ranged(?: weapon)?|bows?|guns?|crossbows?|wands?", "ranged weapon", "15,26,25", "Ranged", "ranged"]
        , ["weapons?|main ?-?hands?|one ?-?hand(?:ed|er|ers)?(?: \w+)?|1h|swords?|axes?|maces?|daggers?|fist weapons?", "weapon", "13,21", "MainHand", "weapon"]]
}
GdHasStats() => Gd.Open() && Gd.stats != ""
GdNum(v) => (v := Round(v + 0.0, 1), v = Round(v) ? String(Round(v)) : String(v))
GdSlotOf(t) {                                      ; the piece of gear a question is about
    for s in Gear.SLOTS
        if RegExMatch(t, "\b(?:" s[1] ")\b")
            return {name: s[2], inv: s[3], gear: s[4], kit: s[5]}
    return ""
}
GdClass() {
    try return StrLower(BotProf().Get("class", ""))
    return ""
}
GdRole(t := "") {                                  ; what the gear is for: named in the question, else from class + talents
    c := GdClass(), tl := ""
    try tl := BotProf().Get("talents.loadout", "") " " BotProf().Get("talents", "")
    if RegExMatch(t, "\b(tank|tanking|prot|protection)\b")
        return "tanking"
    if RegExMatch(t, "\b(heal|healing|healer|resto|restoration|holy)\b") && c != "warrior"
        return "healing"
    if RegExMatch(t, "\b(fury|arms|ret|retribution|enh|enhancement)\b")
        return "melee damage"
    if RegExMatch(t, "\b(shadow|elemental|balance|boomkin|caster|spell)\b")
        return "spell damage"
    switch c {
        case "warrior": return RegExMatch(tl, "Shield Slam|Last Stand|Defiance") ? "tanking" : "melee damage"
        case "paladin": return RegExMatch(tl, "Holy Shield|Redoubt") ? "tanking" : RegExMatch(tl, "Holy Shock|Illumination|Divine Favor") ? "healing" : "melee damage"
        case "rogue": return "agility damage"
        case "hunter": return "ranged damage"
        case "mage", "warlock": return "spell damage"
        case "priest": return RegExMatch(tl, "Shadowform|Mind Flay|Vampiric Embrace") ? "spell damage" : "healing"
        case "shaman": return RegExMatch(tl, "Mana Tide|Tidal Mastery|Healing Focus") ? "healing" : RegExMatch(tl, "Elemental Fury|Lightning Mastery|Elemental Focus") ? "spell damage" : "melee damage"
        case "druid": return RegExMatch(tl, "Swiftmend|Gift of Nature|Improved Healing Touch") ? "healing" : RegExMatch(tl, "Moonkin|Moonfury|Nature's Grace") ? "spell damage" : "feral damage"
    }
    return ""
}
GdWorn(slot) {                                     ; the equipped item: "Icemetal Barbute [43] q3 item:10763::::…" -> its real stats
    try v := BotProf().Get("gear." slot, "")
    catch
        return ""
    return RegExMatch(v, "^(.*?) \[.*?\] q\S* item:(\S+)$", &m) ? GdItemStats(StrSplit(m[2], ":")[1], StrSplit(m[2], ":"), m[1]) : ""
}
; One item's numbers. link = the pieces of its item link (enchant, random bonus), so "of the Bear" counts.
GdItemStats(id, link := "", name := "") {
    if (!GdHasStats() || !IsInteger(id))
        return ""
    cols := ""
    for c in Gear.COLS
        cols .= "," c
    r := Gd.Q("SELECT name,q,ilvl,req,inv,cls,sub,cmask,bud,spd,mn,mx,dps,armor,more,odd,iset" cols " FROM s.st WHERE id=?", id + 0)
    if !r.Length
        return ""
    r := r[1], o := {id: id + 0, name: name != "" ? name : r[1], q: r[2], ilvl: r[3], req: r[4], inv: r[5], cls: r[6], sub: r[7], cmask: r[8], bud: r[9], spd: r[10], mn: r[11], mx: r[12], more: r[15], odd: r[16], iset: r[17], ench: "", v: Map("dps", r[13], "armor", r[14])}
    for c in Gear.COLS
        o.v[c] := r[17 + A_Index]
    if (link is Array && link.Length >= 13 && IsInteger(link[13]))
        loop Min(link[13], link.Length - 13)
            if IsInteger(b := link[13 + A_Index])
                for x in Gd.Q("SELECT stat,pct FROM s.bonus WHERE id=?", b + 0)
                    GdAddStat(o, x[1], x[2])
    if (link is Array && link.Length >= 2 && IsInteger(link[2]) && (e := Gd.Q("SELECT t FROM s.ench WHERE id=?", link[2] + 0)).Length)
        o.ench := e[1][1]
    return o
}
GdAddStat(o, stat, pct) {
    static M := Map(4, ["str", 1], 3, ["agi", 1], 7, ["sta", 1], 5, ["inte", 1], 6, ["spi", 1], 38, ["ap", 1], 39, ["rap", 1], 32, ["crit", 14], 31, ["hit", 10], 36, ["haste", 10], 12, ["def", 1], 13, ["dodge", 12], 14, ["parry", 15], 15, ["blk", 5], 48, ["bval", 1], 45, ["sp", 1], 41, ["heal", 1], 42, ["sdmg", 1], 43, ["mp5", 1], 46, ["hp5", 1])
    if M.Has(stat)
        o.v[M[stat][1]] += Round(o.bud * pct / 10000) / M[stat][2]
}
GdScore(o, role, noDps := false) {
    s := 0
    for k, w in Gear.W[role]
        s += (noDps && k = "dps") ? 0 : w * o.v.Get(k, 0)
    return s
}
GdStatLine(o) {                                    ; "29.9 DPS (39-74, speed 1.9), +9 Strength, +3 Agility"
    s := ""
    if (o.v["dps"] > 0)
        s .= ", " GdNum(o.v["dps"]) " DPS (" o.mn "-" o.mx ", speed " RTrim(RTrim(Format("{:.2f}", o.spd), "0"), ".") ")"
    if (o.v["armor"] > 0)
        s .= ", " Round(o.v["armor"]) " armor"
    for c in Gear.COLS
        if (o.v[c] != 0)
            s .= ", " (o.v[c] > 0 ? "+" : "") GdNum(o.v[c]) Gear.NAMES[c]
    if (o.more != "")
        s .= ", " o.more
    return StrReplace(SubStr(s, 3), ".0,", ",")
}
GdDiff(a, b) {                                     ; what changes when you swap b for a
    s := ""
    for c in ["dps", "armor", Gear.COLS*] {
        d := Round(a.v.Get(c, 0) - b.v.Get(c, 0), 1)
        if (Abs(d) >= 0.1)
            s .= ", " (d > 0 ? "+" : "−") GdNum(Abs(d)) Gear.NAMES[c]
    }
    return s = "" ? "same stats" : SubStr(s, 3)
}
GdEffects(id) {                                    ; equip, use and chance-on-hit lines
    static T := ["Use", "Equip", "Chance on hit"]
    s := ""
    if !Gd.v2
        return ""
    for r in Gd.Q("SELECT e.trig,s.d FROM ieff e JOIN spell s ON s.id=e.spell WHERE e.item=? AND s.d<>'' AND (instr(s.d,'X')=0 OR instr(s.d,'$@')>0) LIMIT 3", id)
        if (r[1] >= 0 && r[1] <= 2)
            s .= "`n- " T[r[1] + 1] ": " (StrLen(d := Trim(RegExReplace(r[2], "\$@\w+\s*"))) > 190 ? SubStr(d, 1, 190) "…" : d)
    return s
}
GdAh(id) => Gd.v2 && (r := Gd.Q("SELECT price FROM ah WHERE item=? AND n>1", id)).Length ? r[1][1] : 0
GdAhText(id) => (p := GdAh(id)) ? "usually about " GdMoney(p >= 1000000 ? Round(p, -4) : p >= 10000 ? Round(p, -2) : p) " on the auction house" ((g := GdGold()) > 0 && p > g * 10000 ? ", more than your " Floor(g) "g" : "") : ""
; Where an item comes from, in one phrase. {t: text, lvl: how strong you need to be, 0 = unknown}; "" = no known way to get it
GdGetIt(id) {
    if (r := Gd.Q("SELECT n.name,ifnull(n.hi,0),ifnull(n.rank,0),s.chance,n.id FROM src s JOIN npc n ON n.id=s.sid WHERE s.item=? AND s.kind='npc' AND s.item NOT IN (SELECT item FROM world) ORDER BY s.chance DESC LIMIT 1", id)).Length && (r[1][4] >= 100 || r[1][4] = 0) {
        w := GdWhere("c" r[1][5]), p := InStr(w, ";")
        return {t: "drops from " r[1][1] (r[1][2] > 0 ? " (" r[1][2] (r[1][3] = 1 || r[1][3] = 2 ? " elite" : "") ")" : "") GdPct(r[1][4]) (w != "" ? ", " StrReplace(p ? SubStr(w, 1, p - 1) : w, "**") : ""), lvl: r[1][2] < 0 ? 62 : r[1][2], min: 0}
    }
    if (r := Gd.Q("SELECT q.name,ifnull(q.lvl,0),ifnull(q.min,0) FROM src s JOIN quest q ON q.id=s.sid WHERE s.item=? AND s.kind='quest' AND (?='' OR NOT EXISTS(SELECT 1 FROM qlink l JOIN nfac f ON 'c'||f.id=l.k WHERE l.quest=q.id AND l.kind='start') OR EXISTS(SELECT 1 FROM qlink l JOIN nfac f ON 'c'||f.id=l.k WHERE l.quest=q.id AND l.kind='start' AND instr(f.f,?))) ORDER BY q.lvl LIMIT 1", id, GdSide(), GdSide())).Length
        return {t: "quest reward: " r[1][1] (r[1][2] > 0 ? " (level " r[1][2] ")" : ""), lvl: Max(r[1][3], r[1][2] - 3), min: r[1][3]}
    if (r := Gd.Q("SELECT s.sid FROM src s LEFT JOIN nfac f ON f.id=s.sid WHERE s.item=? AND s.kind='vend' AND (f.f IS NULL OR instr(f.f,?)) LIMIT 1", id, GdSide())).Length && (l := GdNpcLine(r[1][1])) != ""
        return {t: "sold by " StrReplace(l, "**") ((p := Gd.Q("SELECT ifnull(p.buy,0),ifnull(i.q,0) FROM item i LEFT JOIN price p ON p.id=i.id WHERE i.id=?", id)).Length && p[1][2] >= 3 ? " (may need a special currency, rank or turn-in)" : p.Length && p[1][1] ? " for " GdMoney(p[1][1]) : ""), lvl: 0, min: 0}
    ah := GdAhText(id)
    if (ah != "")
        return {t: ah, lvl: 0, min: 0}
    if (r := Gd.Q("SELECT o.name,s.chance,o.id FROM src s JOIN obj o ON o.id=s.sid WHERE s.item=? AND s.kind='obj' ORDER BY s.chance DESC LIMIT 1", id)).Length && r[1][2] >= 100
        return {t: "in " r[1][1] GdPct(r[1][2]) ((w := GdWhere("o" r[1][3])) != "" ? ", " StrReplace(w, "**") : ""), lvl: 0, min: 0}
    if Gd.Q("SELECT 1 FROM makes WHERE item=? LIMIT 1", id).Length
        return {t: "crafted by players", lvl: 0, min: 0}
    if (r := Gd.Q("SELECT lvl FROM world WHERE item=?", id)).Length
        return {t: "rare world drop (level " r[1][1] "+ creatures)", lvl: 0, min: 0}
    return ""
}
GdGold() {
    try g := BotProf().Get("gold", 0)
    catch
        return 0
    return IsNumber(g) ? g + 0 : 0
}
GdNeedProfile() => "I don't know your gear yet. In WoW, type ``/fco detect`` and click Yes, then ask again."
; "best helm for me": things your class can wear at your level that beat what you have on, with where to get them
GdUpgrades(slot, t := "", most := 4, plain := false) {
    c := GdClass(), role := GdRole(t), lv := GdLevel()
    if (c = "" || role = "" || !Gear.BITS.Has(c))
        return plain ? "" : GdNeedProfile()
    if (slot.name = "trinket")
        return ""                                  ; a trinket is its effect, not its stats: Claude's job
    f := GdBetter(slot, role, most, t)
    if !f
        return ""
    cur := f.cur, out := ""
    for x in f.list
        out .= "`n" A_Index ". " GdBetterLine(x, cur)
    s := "**Upgrades: " slot.name "** for a level " lv " " BotProf().Get("class", "") " (" role "):"
    s .= cur ? "`nYou wear: " cur.name ", " GdStatLine(cur) : "`n(Your profile has nothing in that slot, so these are full stats.)"
    if (f.two && cur && cur.inv != 17 && (off := GdWorn("OffHand")))
        s .= "`nTwo-handed, so your off-hand goes too (" off.name ", " GdStatLine(off) ")."
    if !f.list.Length
        return s "`n- Nothing clearly better on record at your level. Keep it."
    return s out (plain ? "" : "`nChanges are against what you wear; the order is a rough score. Random greens (“of the Bear”) aren't listed.")
}
; The search behind it: {cur: what you wear, list: [{o: item, g: where from, gain: score}], two: two-handers}
GdBetter(slot, role, most, t := "") {
    static KIND := Map("swords?", "7,8", "axes?", "0,1", "maces?", "4,5", "daggers?", "15", "fist weapons?", "13", "sta(?:ff|ffs|ves)", "10", "polearms?", "6", "bows?", "2", "guns?", "3", "crossbows?", "18", "wands?", "19")
    c := GdClass(), lv := GdLevel(), two := slot.inv = "17", cur := GdWorn(slot.gear)
    if (slot.gear = "Finger1" && (b := GdWorn("Finger2")) && (!cur || GdScore(b, role) < GdScore(cur, role)))
        cur := b                                   ; the weaker ring is the one to replace
    inv := slot.inv
    if (slot.name = "weapon" && cur && cur.inv = 17 && !RegExMatch(t, "\b(one|1h|daggers?|fist|main)\b"))
        inv := "17", two := true
    if (slot.name = "ranged weapon" && !RegExMatch(c, "hunter|warrior|rogue|mage|priest|warlock") || slot.name = "shield" && !RegExMatch(c, "warrior|paladin|shaman"))
        return ""
    noDps := slot.name = "ranged weapon" && c != "hunter", sc := "", kinds := ""
    for k, w in Gear.W[role]
        if !(k = "dps" && noDps)                   ; a warrior's bow is only for pulling
            sc .= (sc = "" ? "" : "+") k "*" w
    for k, w in KIND
        if RegExMatch(t, "\b" k "\b")
            kinds .= (kinds = "" ? "" : ",") w
    arm := Gear.ARMOR.Get(c, 1), arm := lv < 40 && arm > 2 ? arm - 1 : arm
    sql := "SELECT id FROM s.st WHERE inv IN (" inv ") AND req<=? AND ilvl<=? AND q BETWEEN 2 AND 4 AND (cmask<=0 OR cmask&" Gear.BITS[c] ") AND ((cls=4 AND (sub<=" arm " OR sub=6 OR inv IN (2,11,16,23))) OR (cls=2 AND sub IN (" Gear.WEAPONS[c] ")" (kinds != "" ? " AND sub IN (" kinds ")" : "") "))"
        . " AND (id IN (SELECT item FROM src) OR id IN (SELECT item FROM world) OR id IN (SELECT item FROM makes)" (Gd.v2 ? " OR id IN (SELECT item FROM ah)" : "") ") ORDER BY " sc " DESC LIMIT 60"
    base := cur ? GdScore(cur, role, noDps) : 0, list := [], names := "|"
    for w in ["MainHand", "OffHand", "Finger1", "Finger2"]           ; don't suggest what's already on you
        if (o := GdWorn(w))
            names .= o.name "|"
    for r in Gd.Q(sql, lv, lv + 12) {
        o := GdItemStats(r[1])
        if (!o || InStr(names, "|" o.name "|") || cur && (o.id = cur.id || GdScore(o, role, noDps) <= base * 1.02))
            continue
        g := GdGetIt(o.id)
        if (!g || g.lvl > lv + 4 || g.min > lv || InStr(g.t, "special currency") && o.ilvl > lv + 5)   ; from something far above your level
            continue
        names .= o.name "|", list.Push({o: o, g: g, gain: GdScore(o, role, noDps) - base})
        if (list.Length = most)
            break
    }
    return {cur: cur, list: list, two: two}
}
GdBetterLine(x, cur) => "**" x.o.name "**" (x.o.req > 1 ? " (needs " x.o.req ")" : "") ": " (cur ? GdDiff(x.o, cur) : GdStatLine(x.o)) (x.o.more != "" ? ", " x.o.more : "") (x.o.odd ? ", plus a special bonus" : "") ". " StrUpper(SubStr(x.g.t, 1, 1)) SubStr(x.g.t, 2) "."
; "what should I upgrade": the biggest step per slot, over the whole character. A two-hander needs its own thinking, so it isn't mixed in.
GdBiggest(t := "", most := 5, plain := false) {
    c := GdClass(), role := GdRole(t), all := []
    if (c = "" || role = "" || !Gear.BITS.Has(c) || !GdHasGear())
        return plain ? "" : GdNeedProfile()
    main := GdWorn("MainHand")
    for s in Gear.SLOTS {
        slot := {name: s[2], inv: s[3], gear: s[4], kit: s[5]}
        if (slot.name = "trinket" || slot.name = "two-hander" || slot.name = "shield" && !((o := GdWorn("OffHand")) && o.inv = 14) || slot.name = "off-hand" && (main && main.inv = 17 || (o := GdWorn("OffHand")) && o.inv = 14))
            continue
        f := GdBetter(slot, role, 1)
        if (f && f.list.Length) {
            x := f.list[1], x.cur := f.cur, x.slot := slot.name
            if (slot.name = "off-hand")            ; the off hand hits for half
                x.gain /= 2
            all.Push(x)
        }
    }
    loop all.Length - 1
        loop all.Length - A_Index
            if (all[A_Index].gain < all[A_Index + 1].gain)
                h := all[A_Index], all[A_Index] := all[A_Index + 1], all[A_Index + 1] := h
    s := "**Your biggest upgrades** (level " GdLevel() " " BotProf().Get("class", "") ", " role "), most gain first:"
    for x in all
        if (A_Index <= most)
            s .= "`n" A_Index ". " StrUpper(SubStr(x.slot, 1, 1)) SubStr(x.slot, 2) (x.cur ? " (now " x.cur.name ")" : " (nothing in that slot)") ": " GdBetterLine(x, x.cur)
    if !all.Length
        return s "`n- Nothing clearly better on record at your level."
    return s (plain ? "" : "`nAsk ``best helm for me`` (or any slot) for more choices.")
}
GdWantsBiggest(t) => !GdSlotOf(t) && RegExMatch(t, "\bupgrad\w*\b") && RegExMatch(t, "\b(what|which|anything|any|items?|gear|equipment|character|first|next|biggest|damage|dps)\b") && !RegExMatch(t, "\b(talents?|skills?|spells?|build|him|her|them|friend|he|she|bags?|mount|professions?|fco|guild|kits?)\b|\[")
; "what can I put on my helm": kits, librams, enchants that fit the slot
GdKits(slot, t := "", most := 5) {
    if (slot.kit = "")
        return "Nothing can be put on a " slot.name " in the game data I have: no kit or enchant lists that slot."
    c := GdClass(), role := GdRole(t), lv := GdLevel(), cur := GdWorn(slot.gear), cols := "", list := []
    for k in Gear.COLS
        cols .= "," k
    only := RegExMatch(t, "\bkits?\b") ? "kit" : RegExMatch(t, "\b(enchant(er|ing|ment)?s?)\b") ? "ench" : ""
    for r in Gd.Q("SELECT item,name,t,ilmin,cmask,req,armor" cols " FROM s.kit WHERE instr(slots,?)" (slot.kit = "weapon" || slot.kit = "2h" ? " OR instr(slots,' weapon ')" : ""), " " slot.kit " ") {
        if (c != "" && r[5] > 0 && !(r[5] & Gear.BITS.Get(c, 0)) || r[6] > lv || cur && r[4] > cur.ilvl)
            continue
        o := {v: Map("armor", r[7], "dps", 0)}
        for k in Gear.COLS
            o.v[k] := r[7 + A_Index]
        isK := InStr(r[2], "Armor Kit") ? "kit" : SubStr(r[2], 1, 8) = "Enchant " ? "ench" : ""
        if (InStr(r[3], "resist") && !InStr(t, "resist"))
            continue
        g := isK = "ench" ? "" : GdGetIt(r[1]), late := g && g.min > lv
        list.Push({id: r[1], name: r[2], t: r[3], k: isK, g: g, late: late, s: (role != "" ? GdScore(o, role) : 0) - (late ? 1000 : 0)})
    }
    kits := 0, ready := 0
    for x in list
        kits += x.k = "kit", ready += !x.late
    loop list.Length - 1                           ; best first
        loop list.Length - A_Index
            if (list[A_Index].s < list[A_Index + 1].s)
                h := list[A_Index], list[A_Index] := list[A_Index + 1], list[A_Index + 1] := h
    s := (only = "kit" && !kits) ? "**No armor kit fits a " slot.name ".** Kits only go on chest, legs, gloves and boots. What does fit:" : "**What fits your " slot.name "**" (role != "" ? " (best for " role " first)" : "") ":"
    if (cur && cur.ench != "")
        s .= "`nOn it now: " cur.ench
    if (list.Length && !ready)
        s .= "`n**Nothing yet at your level (" lv ").** These need a higher level:"
    n := 0, seen := "|"
    for x in list {
        if (n = most)
            break
        key := x.name "/" x.t
        if InStr(seen, "|" key "|") || only = "ench" && x.k = "kit" || only = "kit" && kits && x.k != "kit"
            continue
        seen .= key "|", n++
        src := x.k = "ench" ? (GdAh(x.id) ? "scroll, " GdAhText(x.id) : "ask an enchanter") : (g := x.g) ? g.t (g.min > lv ? ", from level " g.min : "") : ""
        s .= "`n- **" x.name "**: " x.t (src != "" ? " (" src ")" : "")
    }
    return n ? s : "Nothing on record fits your " slot.name " at your level."
}
; two items side by side, or one against what you wear
GdCompare(a, b, t := "") {
    x := GdItemStats(a.id), y := b ? GdItemStats(b.id) : ""
    if (!x || b && !y)
        return ""
    if !b {
        slot := InStr(",13,21,17,", "," x.inv ",") ? "MainHand" : ""
        for s in Gear.SLOTS
            if (slot = "" && InStr("," s[3] ",", "," x.inv ","))
                slot := s[4]
        if (slot = "" || x.inv = 12)
            return ""
        y := GdWorn(slot)
        if (slot = "Finger1" && GdRole(t) != "" && (f := GdWorn("Finger2")) && y && GdScore(f, GdRole(t)) < GdScore(y, GdRole(t)))
            y := f
        if !y
            return GdHasGear() ? "" : GdNeedProfile()
    }
    if (!y || x.cls != y.cls)
        return ""
    role := GdRole(t), s := "**" x.name "**: " GdStatLine(x) "`n**" y.name "**" (b ? "" : " (you wear it)") ": " GdStatLine(y)
    s .= "`n- Switching to " x.name " gives: " GdDiff(x, y)
    if ((x.inv = 17) != (y.inv = 17))
        return s "`n- One is two-handed, so count your off-hand too before you decide."
    if (role != "" && !x.odd && !y.odd) {
        p := GdScore(x, role), q := GdScore(y, role)
        if (p + q > 0)
            s .= "`n- For " role ": " (Abs(p - q) < 0.04 * Max(p, q) ? "**about equal**" : "**" (p > q ? x.name : y.name) " is better**") " (rough score, effects not counted)"
    }
    if (x.req > GdLevel())
        s .= "`n- " x.name " needs level " x.req
    return s GdEffects(x.id)
}
GdHasGear() {
    try for k, v in BotProf()
        if (SubStr(k, 1, 5) = "gear.")
            return true
    return false
}
; Questions about gear FCO can settle with real numbers. Anything with a "why", or longer than a sentence, stays Claude's.
GdGearAnswer(t) {
    if (!GdHasStats() || StrSplit(t, " ").Length > 14 || RegExMatch(t, "\b(why|how|rip ?off|transmog|price|worth it|sell|craft|talents?|spec|rotation|macro|quest)\b"))
        return ""
    if GdOtherClass(t)
        return ""
    slot := GdSlotOf(t)
    if (slot && RegExMatch(t, "\b(kits?|enchant(?:s|ed|ment|ments|ing)?|arcanums?|librams?|scopes?|(?:put|goes?|use|add) on)\b") && !RegExMatch(t, "\b(give|stats of|what does)\b"))
        return GdKits(slot, t)
    if GdWantsBiggest(t)
        return GdBiggest(t)
    n := "(.+?)"
    if RegExMatch(t, "^(?:is |are |which is better,? |what(?:'s|s| is) better,? |compare |should i (?:use|wear|take|get|equip) )?(?:the |my )?" n "(?: (?:a |an )?(?:better|stronger|upgrade|good upgrade))?,? (?:or|vs\.?|versus|than|over|and|to|with) (?:the |my )?" n "$", &m) {
        a := GdFind(m[1], ["item"]), b := RegExMatch(m[2], "^(mine|what i (have|wear|use).*|current( one)?|this|it)$") ? "" : GdFind(m[2], ["item"])
        if (a && (b && b.id != a.id || RegExMatch(m[2], "^(mine|what i|current)")) && (r := GdCompare(a, b, t)) != "")
            return r
    }
    if RegExMatch(t, "^(?:is |are |would )?(?:the |an? )?" n " (?:be )?(?:an? )?(?:good |real )?(?:upgrade|better)(?: for me| for my \w+)?$|^should i (?:use|wear|equip|get|buy) (?:the |an? )?" n "(?: for me)?$", &m)
        if (a := GdFind(m[1] != "" ? m[1] : m[2], ["item"], !slot)) && (r := GdCompare(a, "", t)) != ""
            return r
    return slot && GdWantsUpgrade(t) ? GdUpgrades(slot, t) : ""
}
GdOtherClass(t) {                                  ; about somebody else's class
    for k in Gear.BITS
        if (RegExMatch(t, "\b" k "s?\b") && k != GdClass())
            return true
    return RegExMatch(t, "\b(him|her|his|he|she|friend|buddy)\b") > 0
}
; "best helm", "helm upgrade", "what boots should i get": yes. "best way back to Orgrimmar", "weapon skill": no.
GdWantsUpgrade(t) {
    static sl := ""
    if (sl = "") {
        for s in Gear.SLOTS
            sl .= (sl = "" ? "(?:" : "|") s[1]
        sl .= ")"
    }
    if RegExMatch(t, "\b(pvp|bis|raids?|at 60|level 60|ways?|places?|spots?|time|route|skills?|key|farm|thing|addon|bind|button|mount|bandages?)\b")
        return false
    return RegExMatch(t, "\b(?:best|better|good|next|new|stronger)\b(?: [\w']+){0,3}? " sl "(?: slot)?(?: (?:for|at|i|upgrades?|right|atm|now|out there|to (?:get|buy|wear|use|equip)|that i|than mine|than my)\b.*)?$")
        || RegExMatch(t, "\b" sl "(?: slot)? (?:upgrades?|replacement)\b|\bupgrades?(?: for| to)?(?: my| the)? " sl "(?: slot)?$|\breplac\w+ (?:for )?(?:my |the )?" sl "\b|\b" sl " (?:should|can|could) i (?:get|buy|wear|use|equip|replace)\b")
}
; for Claude: what the player wears in the slot the message is about, and the best swaps or enchants
GdGearFacts(q) {
    t := StrLower(q)
    if (!GdHasStats() || GdOtherClass(t))
        return ""
    if GdWantsBiggest(t)
        return StrReplace(StrReplace(GdBiggest(t, 5, true), "**"), "`n", "; ")
    if (!(slot := GdSlotOf(t)) || !RegExMatch(t, "\b(best|better|upgrades?|next|good|replace|should|worth|wear|equip|buy|get|kits?|enchant\w*|stats?)\b"))
        return ""
    s := RegExMatch(t, "\b(kits?|enchant\w*|arcanums?)\b") ? GdKits(slot, t, 5) : GdHasGear() && !RegExMatch(t, "\b(way|skill|farm|key|mount)\b") ? GdUpgrades(slot, t, 4, true) : ""
    return StrReplace(StrReplace(s, "**"), "`n", "; ")
}

; ---- FCO answers by itself ----------------------------------------------------------------------
; Only clear fact questions. "Should I", "best", "why", "compare" need thinking: those are Claude's.
GdAnswer(q) {
    if !Gd.Open()
        return ""
    t := RegExReplace(Trim(RegExReplace(StrLower(q), "[?!.]+$")), "\s+", " ")
    t := RegExReplace(t, "^(hey |ok |so |um |please |pls |can you |could you |tell me |do you know |claude,? )+")
    if ((s := GdGearAnswer(t)) != "")
        return s "`n{{Ask Claude|ask:" BotEnc(q) "}}"
    if RegExMatch(t, "\b(should|best|better|worth|why|versus|vs|compare|recommend|upgrade|rotation|build|spec|my|i have|instead|rip ?off)\b")
        return ""
    if ((s := GdService(t)) != "")
        return s "`n{{Ask Claude|ask:" BotEnc(q) "}}"
    th := "(?:the |a |an |some )?(.+?)"
    if RegExMatch(t, "^(?:what|which) (?:mobs?|npcs?|boss|creatures?|enem(?:y|ies)) drops? " th "$|^(?:who|what) drops? " th "$|^where (?:does|do|did) " th " (?:drop|come from)(?: from)?$|^where (?:can i |do i |do you |to )(?:get|farm|loot) " th "$|^how (?:can i |do i |do you |to )get " th "$", &m)
        kinds := ["item"], mode := "src"
    else if RegExMatch(t, "^(?:who|which vendor|what vendor) sells? " th "$|^where (?:can i |do i |to )buy " th "$", &m)
        kinds := ["item"], mode := "src"
    else if RegExMatch(t, "^what (?:does|do|can|could) " th " drops?$|^(?:loot|drops?|loot table) (?:of|from|for) " th "$|^" th " (?:loot|drops|loot table)$", &m)
        kinds := ["npc"], mode := "loot"
    else if RegExMatch(t, "^where(?:'s|s| is| are| can i find| do i find| to find| at is) " th "(?: at| located)?$|^(?:find|locate|location of) " th "$", &m)
        kinds := ["npc", "dungeon", "obj", "quest", "item"], mode := "card"
    else if RegExMatch(t, "^(?:where|who) (?:do i |to |can i )?(?:turn in|hand in|start|pick up|get) (?:the )?(?:quest )?" th "(?: quest)?$|^(?:quest|how (?:do i |to )(?:do|complete|finish)) " th "(?: quest)?$", &m)
        kinds := ["quest"], mode := "card"
    else if RegExMatch(t, "^what(?:'s|s| is| are) " th "$|^what does " th " do$|^who(?:'s|s| is) " th "$|^(?:look ?up|info on|tell me about|/wh|wowhead) " th "$", &m)
        kinds := SubStr(t, 1, 3) = "who" ? ["npc"] : ["spell", "item", "npc", "quest", "dungeon"], mode := "card"
    else if (StrSplit(t, " ").Length <= 6)         ; just a name: "truesilver gauntlets"
        kinds := ["item", "npc", "quest", "spell", "dungeon"], mode := "bare", m := [t]
    else
        return ""
    thing := ""
    if (mode = "bare")
        thing := t
    else
        loop m.Count
            if (m[A_Index] != "")
                thing := m[A_Index]
    if (thing = "" || StrSplit(thing, " ").Length > 8 || mode != "bare" && RegExMatch(thing, "^(it|that|this|he|she|they|them|him|her|one|there|here|you|up|going on|new|next)\b"))
        return ""
    x := GdFind(thing, kinds, mode != "bare")
    if !x
        return ""
    if (mode = "loot") {
        d := GdNpcDrops(x.id, 12)
        s := "**" x.name "** drops:`n" (d = "" ? "- nothing notable on record" : "- " StrReplace(d, "), ", ")`n- "))
    } else
        s := GdCard(x)
    if (s = "" || x.kind = "obj" && !InStr(s, "Where"))
        return ""
    return (x.guess ? "Closest match to `"" thing "`":`n" : "") s "`n{{Open on Wowhead|wh:" BotEnc(x.name) "}}   {{Ask Claude|ask:" BotEnc(q) "}}"
}

; ---- facts for Claude ----------------------------------------------------------------------------
; Finds the names in a message ("is Ravager better than Sword of Omen") and adds what FCO knows about them.
GdFacts(q) {
    if !Gd.Open()
        return ""
    w := StrSplit(GdNorm(RegExReplace(q, "\[[^\]]*\]|\{[^}]*\}")), " "), out := "", found := 0, i := 1
    static skip := 0
    if !skip {                                     ; everyday words that are also names of something
        skip := Map()
        for x in StrSplit("what where when which who this that they them there here have with from your mine some more most best good better first last next level quest quests item items weapon armor gold money talent talents spell rank build spec damage health mana rage energy food water buy sell drop drops farm kill boss mob group party guild raid dungeon horde alliance warrior paladin hunter rogue priest shaman mage warlock druid orc troll human dwarf gnome undead tauren skyborne fury arms protection holy macro help look show tell make need want know think test time place thing right left back head hands feet legs chest sword axe mace bow staff dagger shield ring neck trinket attack auto stop start run walk home map bag bags", " ")
            skip[x] := 1
    }
    while (i <= w.Length && found < 4) {
        hit := ""
        loop Min(6, w.Length - i + 1) {            ; longest name first
            n := Min(6, w.Length - i + 1) - A_Index + 1, s := ""
            loop n
                s .= (s = "" ? "" : " ") w[i + A_Index - 1]
            if (StrLen(s) < 4 || n = 1 && skip.Has(s))
                continue
            for k in (n = 1 ? ["spell", "item", "npc"] : ["item", "npc", "quest", "spell", "dungeon"])
                if ((x := GdExact(s, k)) && !(n = 1 && k = "spell" && !Gd.Q("SELECT 1 FROM classspell WHERE id=?", x.id).Length)) {
                    hit := x
                    break
                }
            if hit {
                i += n
                break
            }
        }
        if !hit {
            i++
            continue
        }
        found++
        f := StrReplace(StrReplace(GdCard(hit, false), "**"), "`n- ", "; ")
        out .= (out = "" ? "" : " || ") (StrLen(f) > 520 ? SubStr(f, 1, 520) "…" : f)
    }
    if ((x := GdGearFacts(q)) != "")
        out .= (out = "" ? "" : " || ") "REAL STATS: " SubStr(x, 1, 1500)
    return out = "" ? "" : " {game data, Forever client + player recordings, " Gd.build ": " RegExReplace(out, "[{}\r\n]", " ") "}"
}
