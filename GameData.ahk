; ============================================================================================
;  FCO game data: answers about items, drops, vendors, quests, NPCs and spells without Claude.
;  Reads data\game-*.db (made by DataPack.ps1 from the open ForeverDB database) with the search
;  engine that's part of Windows (winsqlite3.dll). Read only. Every lookup takes milliseconds.
;    GdAnswer(q)  -> FCO's own answer, or "" when the question needs thinking (then it's Claude's)
;    GdFacts(q)   -> short facts about the things named in a message, sent along to Claude so it
;                    doesn't have to search the web for them
; ============================================================================================
class Gd {
    static h := 0, file := "", build := "", tried := 0
    static Open() {
        if this.h
            return true
        if (this.tried && A_TickCount - this.tried < 5000)
            return false
        this.tried := A_TickCount, best := ""
        Loop Files DIR "\data\game-*.db"
            if (best = "" || StrCompare(A_LoopFileName, best) > 0)
                best := A_LoopFileName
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

; ---- keeping the data fresh (hidden, at most once a week; a plain download, nothing about you is sent) ----
GdState() {                                        ; ["ok"|"busy"|"error"|"", detail]
    try s := StrSplit(FileRead(DIR "\data\state.txt", "UTF-8"), "|", , 2)
    catch
        return ["", ""]
    return [s[1], s.Length > 1 ? Trim(s[2], "`r`n ") : ""]
}
GdReady() => Gd.Open() ? Gd.build : ""
GdUpdate(force := false) {
    if (!FileExist(DIR "\DataPack.ps1") || FileExist(DIR "\data\building.flag") && !force)
        return
    if (!force && FileExist(DIR "\data\state.txt") && DateDiff(A_Now, FileGetTime(DIR "\data\state.txt"), "Hours") < (GdState()[1] = "ok" ? 168 : 6))
        return
    Run 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' DIR '\DataPack.ps1"', DIR, "Hide"
    SetTimer GdWatch, 3000
}
GdWatch() {                                        ; switch to the new file when it's ready
    if FileExist(DIR "\data\building.flag")
        return
    SetTimer GdWatch, 0
    old := Gd.build, Gd.Close(), Gd.tried := 0
    if (Gd.Open() && Gd.build != old)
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
    src := GdItemSources(id, full ? 5 : 3)
    if (src != "")
        s .= "`n" src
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

; ---- FCO answers by itself ----------------------------------------------------------------------
; Only clear fact questions. "Should I", "best", "why", "compare" need thinking: those are Claude's.
GdAnswer(q) {
    if !Gd.Open()
        return ""
    t := RegExReplace(Trim(RegExReplace(StrLower(q), "[?!.]+$")), "\s+", " ")
    t := RegExReplace(t, "^(hey |ok |so |um |please |pls |can you |could you |tell me |do you know |claude,? )+")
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
        out .= (out = "" ? "" : " || ") (StrLen(f) > 420 ? SubStr(f, 1, 420) "…" : f)
    }
    return out = "" ? "" : " {game data, Forever client + player recordings, " Gd.build ": " RegExReplace(out, "[{}\r\n]", " ") "}"
}
