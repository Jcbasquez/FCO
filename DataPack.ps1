# FCO game data: downloads the open ForeverDB database (WoW: Forever items, drops, vendors, quests, NPCs, spells)
# and turns it into data\game-<build>.db, a search database FCO reads by itself (no Claude, no internet needed after).
# FCO runs this hidden, once a week at most. Nothing about you or your character is sent: it's a plain file download.
# Item stats (data\stats-*.db) come from the player's own WoW folder (the item records WoW keeps in Cache\ADB) plus the same
# game version's public client tables at wago.tools. They are worked out with the game's own formula, so they match the tooltips.
# Data: ForeverDB, https://github.com/foreverfraddons/forever-db, GPL-3.0 (data\LICENSE-DATA.txt has every source).
param([string]$Dir = $PSScriptRoot, [string]$File = '', [string]$Wow = '', [switch]$Force)
$ErrorActionPreference = 'Stop'
$data = Join-Path $Dir 'data'; New-Item -ItemType Directory -Force $data | Out-Null
$stateFile = Join-Path $data 'state.txt'; $lock = Join-Path $data 'building.flag'
function State($t) { [IO.File]::WriteAllText($stateFile, $t, (New-Object Text.UTF8Encoding $false)) }
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 20) { exit 0 }
Set-Content $lock $PID
$tmp = Join-Path $data 'download.tmp'; $new = Join-Path $data 'game.tmp'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Add-Type -ReferencedAssemblies System.Core -TypeDefinition @'
using System; using System.IO; using System.IO.Compression; using System.Text; using System.Collections.Generic;
using System.Globalization; using System.Runtime.InteropServices; using System.Text.RegularExpressions;
public class Js {                                         // reads the JSON as a stream, one table at a time
    Stream s; byte[] b = new byte[1 << 18]; int n, p; MemoryStream m = new MemoryStream();
    public Js(Stream x) { s = x; }
    int Pk() { if (p >= n) { n = s.Read(b, 0, b.Length); p = 0; if (n <= 0) throw new Exception("the file ended early"); } return b[p]; }
    int Nx() { int c = Pk(); p++; return c; }
    public int Ws() { while (Pk() <= 32) p++; return b[p]; }
    public bool More(char end) { int c = Ws(); if (c == ',') { p++; c = Ws(); } if (c == end) { p++; return false; } return true; }
    public void Eat(char c) { if (Ws() != c) throw new Exception("unexpected data"); p++; }
    public string Str() {
        Eat('"'); m.SetLength(0); StringBuilder sb = null;
        while (true) {
            int c = Nx();
            if (c == '"') break;
            if (c != '\\') { m.WriteByte((byte)c); continue; }
            c = Nx();
            if (c == 'u') {
                int v = 0; for (int i = 0; i < 4; i++) v = v * 16 + Convert.ToInt32(((char)Nx()).ToString(), 16);
                if (sb == null) sb = new StringBuilder();
                sb.Append(Encoding.UTF8.GetString(m.GetBuffer(), 0, (int)m.Length)); m.SetLength(0); sb.Append((char)v);
            } else m.WriteByte((byte)(c == 'n' ? 10 : c == 't' ? 9 : c == 'r' ? 13 : c == 'b' ? 8 : c == 'f' ? 12 : c));
        }
        string t = Encoding.UTF8.GetString(m.GetBuffer(), 0, (int)m.Length);
        return sb == null ? t : sb.Append(t).ToString();
    }
    public object Val() {
        int c = Ws();
        if (c == '"') return Str();
        if (c == '{') { p++; var d = new Dictionary<string, object>(); while (More('}')) { string k = Str(); Eat(':'); d[k] = Val(); } return d; }
        if (c == '[') { p++; var l = new List<object>(); while (More(']')) l.Add(Val()); return l; }
        var sb = new StringBuilder(); while ((c = Pk()) > 32 && c != ',' && c != ']' && c != '}') { sb.Append((char)c); p++; }
        string t = sb.ToString(); if (t == "null") return null; if (t == "true") return 1.0; if (t == "false") return 0.0;
        return double.Parse(t, CultureInfo.InvariantCulture);
    }
    public void Skip() {
        int c = Ws(); if (c != '{' && c != '[') { if (c == '"') SkipStr(); else while ((c = Pk()) > 32 && c != ',' && c != ']' && c != '}') p++; return; }
        int depth = 0;
        while (true) { c = Pk(); if (c == '"') { SkipStr(); continue; } p++; if (c == '{' || c == '[') depth++; else if (c == '}' || c == ']') { if (--depth == 0) return; } }
    }
    void SkipStr() { p++; while (true) { int c = Nx(); if (c == '\\') Nx(); else if (c == '"') return; } }
}
public class Db : IDisposable {
    const string L = "winsqlite3.dll"; IntPtr h;
    [DllImport(L)] static extern int sqlite3_open16([MarshalAs(UnmanagedType.LPWStr)] string f, out IntPtr h);
    [DllImport(L)] static extern int sqlite3_prepare16_v2(IntPtr h, [MarshalAs(UnmanagedType.LPWStr)] string q, int n, out IntPtr st, IntPtr t);
    [DllImport(L)] static extern int sqlite3_step(IntPtr st);
    [DllImport(L)] static extern int sqlite3_reset(IntPtr st);
    [DllImport(L)] static extern int sqlite3_finalize(IntPtr st);
    [DllImport(L)] static extern int sqlite3_close(IntPtr h);
    [DllImport(L)] static extern IntPtr sqlite3_errmsg16(IntPtr h);
    [DllImport(L)] static extern int sqlite3_bind_text16(IntPtr st, int i, [MarshalAs(UnmanagedType.LPWStr)] string v, int n, IntPtr d);
    [DllImport(L)] static extern int sqlite3_bind_double(IntPtr st, int i, double v);
    [DllImport(L)] static extern int sqlite3_bind_int64(IntPtr st, int i, long v);
    [DllImport(L)] static extern int sqlite3_bind_null(IntPtr st, int i);
    [DllImport(L)] static extern int sqlite3_column_count(IntPtr st);
    [DllImport(L)] static extern int sqlite3_column_type(IntPtr st, int i);
    [DllImport(L)] static extern double sqlite3_column_double(IntPtr st, int i);
    [DllImport(L)] static extern IntPtr sqlite3_column_text16(IntPtr st, int i);
    Dictionary<string, IntPtr> cache = new Dictionary<string, IntPtr>();
    public Db(string f) { if (sqlite3_open16(f, out h) != 0) throw new Exception("can't create the database"); }
    void Fail(string q) { throw new Exception(Marshal.PtrToStringUni(sqlite3_errmsg16(h)) + " in " + q); }
    public void Run(string q, params object[] a) {
        IntPtr st;
        if (!cache.TryGetValue(q, out st)) { if (sqlite3_prepare16_v2(h, q, -1, out st, IntPtr.Zero) != 0) Fail(q); cache[q] = st; }
        for (int i = 0; i < a.Length; i++) {
            object v = a[i];
            if (v == null) sqlite3_bind_null(st, i + 1);
            else if (v is string) sqlite3_bind_text16(st, i + 1, (string)v, -1, new IntPtr(-1));
            else { double x = Convert.ToDouble(v); if (x == Math.Floor(x)) sqlite3_bind_int64(st, i + 1, (long)x); else sqlite3_bind_double(st, i + 1, x); }
        }
        int r = sqlite3_step(st); sqlite3_reset(st); if (r != 100 && r != 101) Fail(q);
    }
    public List<object[]> Rows(string q) {
        IntPtr st; if (sqlite3_prepare16_v2(h, q, -1, out st, IntPtr.Zero) != 0) Fail(q);
        var l = new List<object[]>(); int n = sqlite3_column_count(st);
        while (sqlite3_step(st) == 100) { var r = new object[n]; for (int i = 0; i < n; i++) { int t = sqlite3_column_type(st, i); r[i] = t == 5 ? null : t == 3 ? (object)Marshal.PtrToStringUni(sqlite3_column_text16(st, i)) : sqlite3_column_double(st, i); } l.Add(r); }
        sqlite3_finalize(st); return l;
    }
    public void Dispose() { foreach (var s in cache.Values) sqlite3_finalize(s); sqlite3_close(h); }
}
public static class Pack {
    static object At(object l, int i) { var x = l as List<object>; return x != null && i < x.Count ? x[i] : null; }
    static double Num(object o) { return o is double ? (double)o : 0; }
    static Dictionary<string, object> D(object o) { return o as Dictionary<string, object> ?? new Dictionary<string, object>(); }
    static List<object> Ls(object o) { return o as List<object> ?? new List<object>(); }
    public static string Norm(string s) {
        s = Regex.Replace(s.ToLowerInvariant().Replace("'", "").Replace("\u2019", ""), "[^a-z0-9]+", " ").Trim();
        return s.StartsWith("the ") && s.Length > 4 ? s.Substring(4) : s;
    }
    static Regex junk = new Regex(@"deprecated|\(old\)|^old |\[ph\]|\bdnt\b|unused|^test |^martin thunder|zzold|^monster - |placeholder|\btest\b.*\btest\b|\(test\)|^\[", RegexOptions.IgnoreCase), junk2 = new Regex("^OLD[A-Z]");
    static Dictionary<string, int> seen = new Dictionary<string, int>();
    static void Name(Db db, string kind, string id, string name) { string n = Norm(name); if (n.Length > 1) db.Run("INSERT INTO names VALUES(?,?,?,?)", kind, double.Parse(id), name, n); }
    static string Clean(string t) {                        // spell text: ${50/10} -> 5, unknown values -> "X"
        if (t == null) return null;
        t = Regex.Replace(t, @"\$\{\s*([\d.]+(?:\s*[*/]\s*[\d.]+)*)\s*\}", delegate (Match m) {
            double v = 0; char op = '='; foreach (Match q in Regex.Matches(m.Groups[1].Value, @"[*/]|[\d.]+")) {
                if (q.Value == "*" || q.Value == "/") { op = q.Value[0]; continue; }
                double x = double.Parse(q.Value, CultureInfo.InvariantCulture); v = op == '=' ? x : op == '*' ? v * x : v / x; }
            return Math.Round(v, 2).ToString(CultureInfo.InvariantCulture); });
        t = Regex.Replace(t, @"\$[*/]\d+;[a-zA-Z]\d*", "X"); t = Regex.Replace(t, @"\$l([^:;]*):([^;]*);", "$2"); t = Regex.Replace(t, @"\$\{[^}]*\}|\$[a-zA-Z0-9]+", "X");
        t = Regex.Replace(t, @"\|c[0-9a-fA-F]{8}|\|r", ""); return Regex.Replace(t, @"\s+", " ").Trim();
    }
    static string QText(string t) { if (t == null) return null; t = Regex.Replace(t, @"\$[Bb]", " "); t = Regex.Replace(t, @"\$[Nn]", "you"); t = Regex.Replace(t, @"\$[CcRr]", "adventurer"); t = Regex.Replace(t, @"\$[Gg]([^:;]*):[^;]*;", "$1"); return Regex.Replace(t, @"\s+", " ").Trim(); }
    static void Sources(Db db, Dictionary<string, object> t, string kind, int keep) {
        foreach (var kv in t) { var rows = Ls(kv.Value); rows.Sort(delegate (object a, object b) { return Num(At(b, 1)).CompareTo(Num(At(a, 1))); });
            for (int i = 0; i < rows.Count; i++) { double c = Num(At(rows[i], 1)); if (i >= keep && c < 100) break; db.Run("INSERT INTO src VALUES(?,?,?,?)", double.Parse(kv.Key), kind, At(rows[i], 0), c); } }
    }
    static void Spots(Db db, Dictionary<string, object> t, HashSet<string> done) {
        foreach (var kv in t) { if (done != null && !done.Add(kv.Key)) continue;
            foreach (var z in D(kv.Value)) { var p = Ls(z.Value); int n = p.Count / 2; if (n == 0) continue;
                double mx = 0, my = 0; for (int i = 0; i < n; i++) { mx += Num(p[2 * i]); my += Num(p[2 * i + 1]); } mx /= n; my /= n;
                int best = 0; double bd = 1e18; for (int i = 0; i < n; i++) { double dx = Num(p[2 * i]) - mx, dy = Num(p[2 * i + 1]) - my, d = dx * dx + dy * dy; if (d < bd) { bd = d; best = i; } }
                db.Run("INSERT INTO loc VALUES(?,?,?,?,?)", kv.Key, double.Parse(z.Key), Num(p[2 * best]) / 10, Num(p[2 * best + 1]) / 10, n); } }
    }
    // A few items carry another language's name in the English list (Magiestoff = Mageweave Cloth): use the client's English one.
    static void EnglishNames(Db db, Dictionary<string, object> langs) {
        object o; if (!langs.TryGetValue("enUS", out o)) return;
        object eo; if (!D(o).TryGetValue("item", out eo)) return; var en = D(eo); var fix = new Dictionary<string, string>();
        foreach (var l in langs) { if (l.Key == "enUS") continue; object io; if (!D(l.Value).TryGetValue("item", out io)) continue;
            foreach (var kv in D(io)) { object e; string n; if (en.TryGetValue(kv.Key, out e) && (string)e != (string)kv.Value && itemNames.TryGetValue(kv.Key, out n) && n == (string)kv.Value) fix[kv.Key] = (string)e; } }
        foreach (var kv in fix) { db.Run("UPDATE item SET name=? WHERE id=?", kv.Value, double.Parse(kv.Key)); db.Run("DELETE FROM names WHERE kind='item' AND id=?", double.Parse(kv.Key)); Name(db, "item", kv.Key, kv.Value); }
    }
    static Dictionary<string, string> itemNames = new Dictionary<string, string>();
    public static string Build(string gz, string outFile) {
        string build = ""; var done = new HashSet<string>(); int rows = 0; Dictionary<string, object> spz = null, spm = null;
        using (var fs = File.OpenRead(gz)) using (var z = new GZipStream(fs, CompressionMode.Decompress)) using (var db = new Db(outFile)) {
            db.Run("PRAGMA journal_mode=OFF"); db.Run("PRAGMA synchronous=OFF"); db.Run("BEGIN");
            foreach (string q in new[] { "meta(k TEXT PRIMARY KEY,v TEXT)", "names(kind TEXT,id INTEGER,name TEXT,norm TEXT)",
                "item(id INTEGER PRIMARY KEY,name TEXT,q INTEGER,req INTEGER,ilvl INTEGER,cls INTEGER,sub INTEGER,inv INTEGER)", "price(id INTEGER PRIMARY KEY,buy INTEGER,sell INTEGER)",
                "npc(id INTEGER PRIMARY KEY,name TEXT,sub TEXT,lo INTEGER,hi INTEGER,rank INTEGER)", "nfac(id INTEGER PRIMARY KEY,f TEXT)", "nsvc(id INTEGER PRIMARY KEY,s TEXT)",
                "quest(id INTEGER PRIMARY KEY,name TEXT,lvl INTEGER,min INTEGER)", "qtext(id INTEGER PRIMARY KEY,o TEXT,d TEXT)", "qrw(id INTEGER PRIMARY KEY,money INTEGER,xp INTEGER)", "qpre(id INTEGER,pre INTEGER)",
                "spell(id INTEGER PRIMARY KEY,name TEXT,rank TEXT,d TEXT,cd INTEGER,cast INTEGER,cost INTEGER,ptype INTEGER,lvl INTEGER,rmax INTEGER,dur INTEGER)", "obj(id INTEGER PRIMARY KEY,name TEXT)",
                "src(item INTEGER,kind TEXT,sid INTEGER,chance INTEGER)", "world(item INTEGER PRIMARY KEY,lvl INTEGER)", "qlink(quest INTEGER,kind TEXT,k TEXT)", "loc(k TEXT,map INTEGER,x REAL,y REAL,n INTEGER)",
                "map(id INTEGER PRIMARY KEY,name TEXT)", "inside(k TEXT,area INTEGER)", "dng(area INTEGER PRIMARY KEY,name TEXT,map INTEGER,x REAL,y REAL)", "makes(spell INTEGER,item INTEGER)", "note(k TEXT,t TEXT)", "gold(npc INTEGER PRIMARY KEY,avg INTEGER)", "classspell(id INTEGER PRIMARY KEY)",
                "ieff(item INTEGER,spell INTEGER,trig INTEGER)", "iset(id INTEGER PRIMARY KEY,name TEXT,items INTEGER)", "isb(id INTEGER,n INTEGER,spell INTEGER)", "ah(item INTEGER PRIMARY KEY,price INTEGER,n INTEGER)" }) db.Run("CREATE TABLE " + q);
            var j = new Js(z); j.Eat('{');
            while (j.More('}')) {
                string t = j.Str(); j.Eat(':');
                if (" meta item loc iprice npc nfac nsvc quest qtext qrw qx spell obj drop odrop idrop skin vend rew world qg qe spz spm umap ind dng smake note gold sla ieff iset ahprice ".IndexOf(" " + t + " ") < 0) { j.Skip(); continue; }
                var d = D(j.Val()); rows += d.Count;
                if (t == "meta") { build = Convert.ToString(d["build"]); continue; }
                if (t == "ahprice") {                      // typical auction price: the middle one of all scanned realms
                    var all = new Dictionary<string, List<double>>();
                    foreach (var rl in d.Values) foreach (var kv in D(rl)) { double c = Num(At(kv.Value, 1)); if (c <= 0) continue; List<double> l; if (!all.TryGetValue(kv.Key, out l)) all[kv.Key] = l = new List<double>(); l.Add(c); }
                    foreach (var kv in all) { double id; if (!double.TryParse(kv.Key, out id)) continue; kv.Value.Sort(); db.Run("INSERT OR IGNORE INTO ah VALUES(?,?,?)", id, kv.Value[kv.Value.Count / 2], kv.Value.Count); }
                    continue; }
                if (t == "loc") { EnglishNames(db, d); continue; }
                if (t == "spz") { spz = d; continue; } if (t == "spm") { spm = d; continue; }
                if (t == "drop") { Sources(db, d, "npc", 25); continue; } if (t == "odrop") { Sources(db, d, "obj", 15); continue; } if (t == "idrop") { Sources(db, d, "item", 15); continue; } if (t == "skin") { Sources(db, d, "skin", 15); continue; }
                foreach (var kv in d) {
                    object v = kv.Value; double id; bool isN = double.TryParse(kv.Key, out id);
                    switch (t) {
                        case "item": { string nm = At(v, 0) as string; if (nm == null || junk.IsMatch(nm) || junk2.IsMatch(nm)) break; db.Run("INSERT INTO item VALUES(?,?,?,?,?,?,?,?)", id, nm, At(v, 1), At(v, 2), At(v, 3), At(v, 4), At(v, 5), At(v, 6)); Name(db, "item", kv.Key, nm); itemNames[kv.Key] = nm; break; }
                        case "npc": { string nm = At(v, 0) as string; if (nm == null || junk.IsMatch(nm)) break; db.Run("INSERT INTO npc VALUES(?,?,?,?,?,?)", id, nm, At(v, 1), At(v, 2), At(v, 3), At(v, 4)); Name(db, "npc", kv.Key, nm); break; }
                        case "quest": { string nm = At(v, 0) as string; if (nm == null || junk.IsMatch(nm)) break; db.Run("INSERT INTO quest VALUES(?,?,?,?)", id, nm, At(v, 1), At(v, 2)); Name(db, "quest", kv.Key, nm); break; }
                        case "obj": { string nm = At(v, 0) as string; if (nm == null || junk.IsMatch(nm)) break; db.Run("INSERT INTO obj VALUES(?,?)", id, nm); Name(db, "obj", kv.Key, nm); break; }
                        case "spell": { var s = D(v); object nm, x; Func<string, object> g = delegate (string k) { object o; return s.TryGetValue(k, out o) ? o : null; };
                            nm = g("n"); x = g("d"); if (!(nm is string) || !(x is string) || junk.IsMatch((string)nm)) break;
                            double cd = Math.Max(Num(g("cd")), Num(g("ccd")));
                            db.Run("INSERT INTO spell VALUES(?,?,?,?,?,?,?,?,?,?,?)", id, nm, g("r"), Clean((string)x), cd, g("cast"), g("cost") ?? (object)null, g("ptype"), g("lvl"), At(g("rng"), 1), g("dur")); Name(db, "spell", kv.Key, (string)nm); break; }
                        case "sla": { foreach (object r in Ls(v)) if (Num(At(r, 5)) > 0) { db.Run("INSERT OR IGNORE INTO classspell VALUES(?)", id); break; } break; }
                        case "umap": db.Run("INSERT INTO map VALUES(?,?)", id, At(v, 0)); Name(db, "zone", kv.Key, (string)At(v, 0)); break;
                        case "iprice": db.Run("INSERT INTO price VALUES(?,?,?)", id, At(v, 0), At(v, 1)); break;
                        case "nfac": db.Run("INSERT INTO nfac VALUES(?,?)", id, v); break;
                        case "nsvc": db.Run("INSERT INTO nsvc VALUES(?,?)", id, v); break;
                        case "gold": db.Run("INSERT INTO gold VALUES(?,?)", id, At(v, 0)); break;
                        case "qtext": { var s = D(v); object o, dd; s.TryGetValue("o", out o); s.TryGetValue("d", out dd); string ds = QText(dd as string); if (ds != null && ds.Length > 400) ds = ds.Substring(0, 400); db.Run("INSERT INTO qtext VALUES(?,?,?)", id, QText(o as string), ds); break; }
                        case "qrw": db.Run("INSERT INTO qrw VALUES(?,?,?)", id, At(v, 0), At(v, 1)); break;
                        case "qx": { foreach (object q in Ls(At(v, 2))) db.Run("INSERT INTO qpre VALUES(?,?)", id, q); foreach (object q in Ls(At(v, 3))) db.Run("INSERT INTO qpre VALUES(?,?)", id, q); break; }
                        case "vend": foreach (object q in Ls(v)) db.Run("INSERT INTO src VALUES(?,'vend',?,0)", id, q); break;
                        case "rew": foreach (object q in Ls(v)) db.Run("INSERT INTO src VALUES(?,'quest',?,0)", id, q); break;
                        case "world": db.Run("INSERT INTO world VALUES(?,?)", id, v); break;
                        case "qg": case "qe": foreach (object q in Ls(v)) db.Run("INSERT INTO qlink VALUES(?,?,?)", id, t == "qg" ? "start" : "end", q); break;
                        case "ind": foreach (object q in Ls(v)) db.Run("INSERT INTO inside VALUES(?,?)", kv.Key, q); break;
                        case "dng": { var p = Ls(At(v, 2)); db.Run("INSERT INTO dng VALUES(?,?,?,?,?)", id, At(v, 0), At(p, 0), Num(At(p, 1)) / 10, Num(At(p, 2)) / 10); Name(db, "dungeon", kv.Key, (string)At(v, 0)); break; }
                        case "smake": db.Run("INSERT INTO makes VALUES(?,?)", id, v); break;
                        case "ieff": foreach (object q in Ls(v)) db.Run("INSERT INTO ieff VALUES(?,?,?)", id, At(q, 0), At(q, 1)); break;
                        case "iset": { var s = D(v); object o; s.TryGetValue("n", out o); object its; s.TryGetValue("items", out its); db.Run("INSERT INTO iset VALUES(?,?,?)", id, o, Ls(its).Count); object bo; s.TryGetValue("bonus", out bo); foreach (object q in Ls(bo)) db.Run("INSERT INTO isb VALUES(?,?,?)", id, At(q, 0), At(q, 1)); break; }
                        case "note": db.Run("INSERT INTO note VALUES(?,?)", kv.Key, v); break;
                    }
                }
            }
            if (spm != null) Spots(db, spm, done); if (spz != null) Spots(db, spz, done);       // recorded spots first
            db.Run("DELETE FROM names WHERE kind='obj' AND 'o'||id NOT IN (SELECT k FROM loc) AND id NOT IN (SELECT sid FROM src WHERE kind='obj')");
            foreach (string q in new[] { "names(norm)", "src(item)", "src(sid,kind)", "qlink(quest)", "qlink(k)", "loc(k)", "inside(k)", "qpre(id)", "qpre(pre)", "makes(item)", "note(k)", "ieff(item)", "ieff(spell)", "isb(id)" }) db.Run("CREATE INDEX i_" + Regex.Replace(q, "[^a-z]", "_") + " ON " + q);
            db.Run("CREATE VIRTUAL TABLE fz USING fts5(norm, kind UNINDEXED, id UNINDEXED, tokenize='trigram', detail=none)");
            db.Run("INSERT INTO fz SELECT norm,kind,min(id) FROM names WHERE length(norm)>3 GROUP BY norm,kind");
            db.Run("INSERT INTO meta VALUES('build',?)", build); db.Run("INSERT INTO meta VALUES('schema','2')"); db.Run("INSERT INTO meta VALUES('source','ForeverDB (GPL-3.0)')");
            db.Run("COMMIT"); db.Run("ANALYZE");
        }
        return build;
    }
}
public static class Stats {                              // item stats, worked out the way the game does it
    public static string[] Tables = { "ItemSparse", "Item", "RandPropPoints", "ItemArmorTotal", "ItemArmorQuality", "ItemArmorShield", "ArmorLocation", "ItemDamageOneHand", "ItemDamageTwoHand", "ItemDamageRanged", "ItemDamageThrown", "ItemDamageWand", "ItemBonus", "SpellItemEnchantment", "SpellEffect" };
    // column, stat number, divisor (ratings -> percent)
    static readonly object[][] C = { new object[]{"str",4,1.0}, new object[]{"agi",3,1.0}, new object[]{"sta",7,1.0}, new object[]{"inte",5,1.0}, new object[]{"spi",6,1.0}, new object[]{"ap",38,1.0}, new object[]{"rap",39,1.0}, new object[]{"crit",32,14.0}, new object[]{"hit",31,10.0},
        new object[]{"haste",36,10.0}, new object[]{"def",12,1.0}, new object[]{"dodge",13,12.0}, new object[]{"parry",14,15.0}, new object[]{"blk",15,5.0}, new object[]{"bval",48,1.0}, new object[]{"sp",45,1.0}, new object[]{"heal",41,1.0}, new object[]{"sdmg",42,1.0}, new object[]{"mp5",43,1.0}, new object[]{"hp5",46,1.0}, new object[]{"xarm",50,1.0} };
    static readonly Dictionary<int, string> X = new Dictionary<int, string> { {51,"Fire Resistance"},{52,"Frost Resistance"},{54,"Shadow Resistance"},{55,"Nature Resistance"},{56,"Arcane Resistance"},{47,"spell penetration"},{85,"Fire spell damage"},{86,"Nature spell damage"},{87,"Frost spell damage"},{88,"Shadow spell damage"},{89,"Arcane spell damage"},{84,"Holy spell damage"} };
    class Rec { public string name; public double vr; public int[] st = new int[10], pc = new int[10]; public int delay, ilvl, inv, q, req, cm, set, bond; }
    static double N(string s) { double v; return double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : 0; }
    static IEnumerable<string[]> Csv(string f) {
        using (var fs = File.OpenRead(f)) using (var z = new GZipStream(fs, CompressionMode.Decompress)) using (var r = new StreamReader(z, Encoding.UTF8)) {
            var row = new List<string>(); var sb = new StringBuilder(); bool q = false; int c;
            while ((c = r.Read()) >= 0) {
                if (q) { if (c == '"') { if (r.Peek() == '"') { r.Read(); sb.Append('"'); } else q = false; } else sb.Append((char)c); continue; }
                if (c == '"') { q = true; continue; }
                if (c == ',') { row.Add(sb.ToString()); sb.Length = 0; continue; }
                if (c == '\r') continue;
                if (c == '\n') { row.Add(sb.ToString()); sb.Length = 0; yield return row.ToArray(); row.Clear(); continue; }
                sb.Append((char)c);
            }
            if (sb.Length > 0 || row.Count > 0) { row.Add(sb.ToString()); yield return row.ToArray(); }
        }
    }
    static string dir;
    static IEnumerable<Func<string, string>> T(string t) {
        Dictionary<string, int> ix = null;
        foreach (var r in Csv(Path.Combine(dir, t + ".csv.gz"))) {
            if (ix == null) { ix = new Dictionary<string, int>(); for (int i = 0; i < r.Length; i++) ix[r[i]] = i; continue; }
            var row = r; yield return delegate (string k) { int i; if (!ix.TryGetValue(k, out i)) throw new Exception("table " + t + " has no " + k); return i < row.Length ? row[i] : ""; };
        }
    }
    static Dictionary<int, double[]> Grid(string t, string key, params string[] cols) {
        var d = new Dictionary<int, double[]>(); foreach (var r in T(t)) { var v = new double[cols.Length]; for (int i = 0; i < v.Length; i++) v[i] = N(r(cols[i])); d[(int)N(r(key))] = v; } return d;
    }
    static string[] Q7(string p) { var s = new string[7]; for (int i = 0; i < 7; i++) s[i] = p + i; return s; }
    const uint SPARSE = 0x919BE54E; const int FIXED = 302;
    static int cacheRead, cacheBad;
    static void Cache(byte[] b, Dictionary<int, Rec> R) {   // WoW's DBCache.bin: the item records the server sent to this PC
        cacheRead = cacheBad = 0; if (b == null || b.Length < 100 || BitConverter.ToInt32(b, 0) != 0x48544658) return;
        int p = 44; var got = new Dictionary<int, Rec>(); var gone = new HashSet<int>(); var at = new Dictionary<int, int>();
        while (p + 32 <= b.Length && BitConverter.ToInt32(b, p) == 0x48544658) {
            int push = BitConverter.ToInt32(b, p + 8), id = BitConverter.ToInt32(b, p + 20), sz = BitConverter.ToInt32(b, p + 24); byte ok = b[p + 28]; int s = p + 32; p = s + sz;
            if (sz < 0 || p > b.Length) break; if (BitConverter.ToUInt32(b, s - 16) != SPARSE) continue;
            int was; if (at.TryGetValue(id, out was) && was > push) continue;
            if (ok == 2) { at[id] = push; got.Remove(id); gone.Add(id); continue; } if (ok != 1 || sz < FIXED) continue;
            int e = s; string name = ""; for (int i = 0; i < 5 && e < p; i++) { int z = Array.IndexOf(b, (byte)0, e, p - e); if (z < 0) { e = p; break; } name = Encoding.UTF8.GetString(b, e, z - e); e = z + 1; }
            if (p - e != FIXED) { cacheBad++; continue; }   // another layout (a future patch): don't guess
            var r = new Rec { name = name, vr = BitConverter.ToSingle(b, e + 4) };
            for (int i = 0; i < 10; i++) { r.pc[i] = BitConverter.ToInt32(b, e + 76 + 4 * i); r.st[i] = BitConverter.ToInt32(b, e + 116 + 4 * i); }
            r.q = (sbyte)b[p - 2]; r.inv = (sbyte)b[p - 3]; r.req = (sbyte)b[p - 4]; r.bond = b[p - 9];
            r.cm = BitConverter.ToInt16(b, p - 20); r.ilvl = BitConverter.ToUInt16(b, p - 22); r.delay = BitConverter.ToUInt16(b, p - 30); r.set = BitConverter.ToUInt16(b, p - 36);
            got[id] = r; at[id] = push; gone.Remove(id); cacheRead++;
        }
        if (cacheBad > cacheRead / 20) { cacheRead = 0; return; }
        foreach (int g in gone) R.Remove(g); foreach (var kv in got) R[kv.Key] = kv.Value;
    }
    static int Slot(int inv) { switch (inv) { case 1: case 5: case 20: case 7: case 17: return 0; case 3: case 10: case 6: case 8: case 12: return 1; case 2: case 9: case 11: case 16: case 14: case 23: return 2; case 13: case 21: case 22: return 3; case 15: case 25: case 26: case 28: return 4; } return -1; }
    static string F(double v) { v = Math.Round(v, 1); return v.ToString("0.#", CultureInfo.InvariantCulture); }
    static string Where(string t) {
        t = t.ToLowerInvariant(); string o = " ";
        string[][] w = { new[]{"head","\\b(head|helm|helmet)\\b"}, new[]{"shoulder","\\bshoulders?\\b"}, new[]{"back","\\b(cloak|cape)\\b"}, new[]{"chest","\\bchest\\b"}, new[]{"wrist","\\bbracers?\\b|\\bwrists?\\b"}, new[]{"hands","\\bhands\\b|\\bgloves\\b"}, new[]{"legs","\\blegs?\\b|\\bleggings\\b"}, new[]{"feet","\\bfeet\\b|\\bboots\\b"}, new[]{"finger","\\bring\\b"}, new[]{"shield","\\bshield\\b(?! value| block)"}, new[]{"ranged","\\bbow or gun\\b|\\bbow, gun\\b|\\branged weapon\\b"} };
        foreach (var x in w) if (Regex.IsMatch(t, x[1])) o += x[0] + " ";
        if (o == " " || !Regex.IsMatch(t, "worn on|slot item")) { if (Regex.IsMatch(t, "two.handed|\\b2h\\b")) o += "2h "; else if (!o.Contains("ranged") && Regex.IsMatch(t, "\\bweapon\\b")) o += "weapon "; }
        return o;
    }
    public static string Build(string game, byte[] cache, string tables, string outFile, string ver) {
        dir = tables; var R = new Dictionary<int, Rec>();
        foreach (var r in T("ItemSparse")) {
            var x = new Rec { name = r("Display_lang"), vr = N(r("DmgVariance")), delay = (int)N(r("ItemDelay")), ilvl = (int)N(r("ItemLevel")), inv = (int)N(r("InventoryType")), q = (int)N(r("OverallQualityID")), req = (int)N(r("RequiredLevel")), cm = (int)N(r("AllowableClass")), set = (int)N(r("ItemSet")), bond = (int)N(r("Bonding")) };
            for (int i = 0; i < 10; i++) { x.st[i] = (int)N(r("StatModifier_bonusStat_" + i)); x.pc[i] = (int)N(r("StatPercentEditor_" + i)); }
            R[(int)N(r("ID"))] = x;
        }
        int table = R.Count; Cache(cache, R);
        var kind = new Dictionary<int, int[]>(); foreach (var r in T("Item")) kind[(int)N(r("ID"))] = new[] { (int)N(r("ClassID")), (int)N(r("SubclassID")) };
        var bud = Grid("RandPropPoints", "ID", "GoodF_0", "GoodF_1", "GoodF_2", "GoodF_3", "GoodF_4", "SuperiorF_0", "SuperiorF_1", "SuperiorF_2", "SuperiorF_3", "SuperiorF_4", "EpicF_0", "EpicF_1", "EpicF_2", "EpicF_3", "EpicF_4");
        var aT = Grid("ItemArmorTotal", "ItemLevel", "Cloth", "Leather", "Mail", "Plate"); var aQ = Grid("ItemArmorQuality", "ID", Q7("Qualitymod_")); var aS = Grid("ItemArmorShield", "ItemLevel", Q7("Quality_")); var aL = Grid("ArmorLocation", "ID", "Clothmodifier", "Leathermodifier", "Chainmodifier", "Platemodifier");
        var d1 = Grid("ItemDamageOneHand", "ItemLevel", Q7("Quality_")); var d2 = Grid("ItemDamageTwoHand", "ItemLevel", Q7("Quality_")); var dr = Grid("ItemDamageRanged", "ItemLevel", Q7("Quality_")); var dt = Grid("ItemDamageThrown", "ItemLevel", Q7("Quality_")); var dw = Grid("ItemDamageWand", "ItemLevel", Q7("Quality_"));
        int n = 0, kits = 0;
        using (var db = new Db(outFile)) {
            db.Run("PRAGMA journal_mode=OFF"); db.Run("PRAGMA synchronous=OFF"); db.Run("ATTACH '" + game.Replace("'", "''") + "' AS g"); db.Run("BEGIN");
            foreach (var r in db.Rows("SELECT id,cls,sub FROM g.item WHERE cls IS NOT NULL")) kind[Convert.ToInt32(r[0])] = new[] { Convert.ToInt32(r[1]), Convert.ToInt32(r[2] ?? 0.0) };
            string cols = ""; foreach (var c in C) cols += "," + c[0] + " REAL";
            db.Run("CREATE TABLE st(id INTEGER PRIMARY KEY,name TEXT,q INTEGER,ilvl INTEGER,req INTEGER,inv INTEGER,cls INTEGER,sub INTEGER,cmask INTEGER,iset INTEGER,bond INTEGER,bud REAL,spd REAL,mn INTEGER,mx INTEGER,dps REAL,armor INTEGER,more TEXT,odd INTEGER" + cols + ")");
            db.Run("CREATE TABLE bonus(id INTEGER,stat INTEGER,pct INTEGER)"); db.Run("CREATE TABLE ench(id INTEGER PRIMARY KEY,t TEXT)"); db.Run("CREATE TABLE info(k TEXT PRIMARY KEY,v TEXT)");
            db.Run("CREATE TABLE kit(spell INTEGER,item INTEGER,name TEXT,t TEXT,slots TEXT,ilmin INTEGER,cmask INTEGER,req INTEGER,armor INTEGER" + cols + ")");
            string ins = "INSERT INTO st VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?"; foreach (var c in C) ins += ",?"; ins += ")";
            foreach (var kv in R) {
                var r = kv.Value; int[] k; if (!kind.TryGetValue(kv.Key, out k) || (k[0] != 2 && k[0] != 4) || r.ilvl < 1 || r.q < 0 || r.q > 6 || Regex.IsMatch(r.name, "^Monster -|\\b[Tt]est\\b|TEST|^OLD[A-Z]|[Dd]eprecated|DEPRECATED")) continue; int sl = Slot(r.inv); if (sl < 0) continue;
                double[] g; double bd = bud.TryGetValue(r.ilvl, out g) ? g[(r.q >= 4 ? 10 : r.q == 3 ? 5 : 0) + sl] : 0;
                var v = new double[C.Length]; string more = ""; int odd = 0;
                for (int i = 0; i < 10; i++) { if (r.st[i] <= 0 || r.pc[i] == 0) continue; double a = Math.Round(bd * r.pc[i] / 10000, MidpointRounding.AwayFromZero); if (a == 0) continue; bool hit = false;
                    for (int c = 0; c < C.Length; c++) if ((int)C[c][1] == r.st[i]) { v[c] += a / (double)C[c][2]; hit = true; }
                    string xn; if (!hit) { if (X.TryGetValue(r.st[i], out xn)) more += (more == "" ? "" : ", ") + "+" + F(a) + " " + xn; else odd = 1; } }
                double arm = 0, dps = 0, mn = 0, mx = 0; double[] t1, t2, t3;
                if (k[0] == 4 && k[1] >= 1 && k[1] <= 4 && aL.TryGetValue(r.inv, out t3) && aT.TryGetValue(r.ilvl, out t1) && aQ.TryGetValue(r.ilvl, out t2)) arm = t1[k[1] - 1] * t2[r.q] * t3[k[1] - 1];
                if (k[0] == 4 && r.inv == 14 && aS.TryGetValue(r.ilvl, out t1)) arm = t1[r.q];
                if (k[0] == 2 && r.delay > 0) { var tb = k[1] == 19 ? dw : r.inv == 25 ? dt : r.inv == 15 || r.inv == 26 ? dr : r.inv == 17 ? d2 : d1; if (tb.TryGetValue(r.ilvl, out t1)) { dps = t1[r.q]; double av = dps * r.delay / 1000; mn = Math.Max(1, Math.Floor(av * (1 - r.vr / 2))); mx = Math.Ceiling(av * (1 + r.vr / 2)); } }
                var p = new List<object> { kv.Key, r.name, r.q, r.ilvl, r.req, r.inv, k[0], k[1], r.cm, r.set, r.bond, bd, r.delay / 1000.0, mn, mx, Math.Round(dps, 1), Math.Round(arm), more == "" ? null : more, odd };
                for (int c = 0; c < C.Length; c++) p.Add(Math.Round(v[c], 2)); db.Run(ins, p.ToArray()); n++;
            }
            foreach (var r in T("ItemBonus")) if (r("Type") == "2") db.Run("INSERT INTO bonus VALUES(?,?,?)", N(r("ParentItemBonusListID")), N(r("Value_0")), N(r("Value_1")));
            // what can be put on gear: armor kits, enchants, librams
            var en = new Dictionary<int, Func<string, string>>(); foreach (var r in T("SpellItemEnchantment")) en[(int)N(r("ID"))] = r;
            var kitIns = "INSERT INTO kit VALUES(?,?,?,?,?,?,?,?,?"; foreach (var c in C) kitIns += ",?"; kitIns += ")";
            var by = new Dictionary<int, object[]>(); foreach (var r in db.Rows("SELECT e.spell,i.id,i.name,s.d,i.req FROM g.ieff e JOIN g.item i ON i.id=e.item JOIN g.spell s ON s.id=e.spell WHERE i.cls<>9 ORDER BY i.id DESC")) by[Convert.ToInt32(r[0])] = r;
            foreach (var r in T("SpellEffect")) {
                if (r("Effect") != "53") continue; int sp = (int)N(r("SpellID")), eid = (int)N(r("EffectMiscValue_0")); object[] it; Func<string, string> e; if (!by.TryGetValue(sp, out it) || !en.TryGetValue(eid, out e) || it[3] == null || Regex.IsMatch((string)it[2], "\\btest\\b|^QA", RegexOptions.IgnoreCase)) continue;
                var v = new double[C.Length]; string t = ""; double arm = 0; bool all = true;
                for (int i = 0; i < 3; i++) { int ef = (int)N(e("Effect_" + i)), ar = (int)N(e("EffectArg_" + i)); double a = N(e("EffectPointsMin_" + i)); if (ef == 0) continue;
                    if (ef == 4 && ar == 0) { arm += a; t += ", +" + F(a) + " Armor"; continue; }
                    string label = null; if (ef == 5) for (int c = 0; c < C.Length; c++) if ((int)C[c][1] == ar) { v[c] += a / (double)C[c][2]; label = Label((string)C[c][0], a / (double)C[c][2]); }
                    if (label == null) { all = false; continue; } t += ", " + label; }
                string ds = Regex.Replace(((string)it[3]).Trim(), @"\s*(Does not stack|Only usable|Requires a level)[^.]*\.", "");
                if (!all) { int found = FromText(ds, v, ref arm); if (found > 0) { t = ""; if (arm > 0) t += ", +" + F(arm) + " Armor"; for (int c = 0; c < C.Length; c++) if (v[c] != 0) t += ", " + Label((string)C[c][0], v[c]); all = found < 99 && found >= Regex.Matches(ds, @"(?<![\w.])\d+%?").Count; } ds = Regex.Replace(ds, "^Permanently (\\w)", delegate (Match m) { return m.Groups[1].Value.ToUpper(); }); }
                string slots = Where((string)it[3]); if (slots == " ") slots = Where((string)it[2]); if (slots == " ") continue;
                string text = all && t != "" ? t.Substring(2) : ds; Rec rr; int rq = 0, cm = -1; if (R.TryGetValue(Convert.ToInt32(it[1]), out rr)) { rq = rr.req; cm = rr.cm; }
                var p = new List<object> { sp, it[1], it[2], text, slots, N(e("ItemLevelMin")), cm, rq, arm }; for (int c = 0; c < C.Length; c++) p.Add(Math.Round(v[c], 2)); db.Run(kitIns, p.ToArray()); kits++;
                db.Run("INSERT OR IGNORE INTO ench VALUES(?,?)", eid, all && t != "" ? t.Substring(2) : (string)it[2]);
            }
            db.Run("CREATE INDEX s_inv ON st(inv,req)"); db.Run("CREATE INDEX s_bon ON bonus(id)"); db.Run("CREATE INDEX s_kit ON kit(item)");
            db.Run("INSERT INTO info VALUES('ver',?)", ver); db.Run("INSERT INTO info VALUES('own',?)", cacheRead.ToString());
            db.Run("COMMIT"); db.Run("ANALYZE main");
        }
        if (n < 3000) throw new Exception("only " + n + " items have stats");
        return n + " items, " + kits + " enchants, " + cacheRead + " records from WoW's cache, " + ver;
    }
    static readonly string[][] W = { new[]{"str","strength"}, new[]{"agi","agility"}, new[]{"sta","stamina"}, new[]{"inte","intellect"}, new[]{"spi","spirit"}, new[]{"ap","attack power"}, new[]{"crit","(?:chance to )?crit\\w*(?: strike)?"}, new[]{"hit","(?:chance to )?hit\\b(?! points)"}, new[]{"haste","haste"}, new[]{"dodge","(?:chance to )?dodge"}, new[]{"blk","chance to block"}, new[]{"def","defense"}, new[]{"armor","armor"} };
    static int FromText(string d, double[] v, ref double arm) {   // "adds 8 strength", "Spirit by 3", "+5 Defense"
        int found = 0; d = d.ToLowerInvariant(); if (d.Contains("ranged attack power") || d.Contains("chance to inflict")) return 0;
        foreach (var w in W) {
            var m = Regex.Match(d, "(\\d+)%? (?:additional )?(?:to )?(?:your )?(?:points of )?" + w[1]); if (!m.Success) m = Regex.Match(d, w[1] + "(?: skill| value)?(?: of the wearer)?(?: is increased)? by (?:up to )?(\\d+)"); if (!m.Success) continue;
            double a = N(m.Groups[1].Value); found++;
            if (w[0] == "armor") { arm = a; continue; } for (int c = 0; c < C.Length; c++) if ((string)C[c][0] == w[0]) v[c] = a;
        }
        var al = Regex.Match(d, "\\+(\\d+) to all stats|all stats by (\\d+)"); if (al.Success) { double a = N(al.Groups[1].Value + al.Groups[2].Value); for (int c = 0; c < 5; c++) v[c] = a; found += 99; }
        return found;
    }
    public static string Label(string c, double a) {
        string s = "+" + F(a); switch (c) { case "str": return s + " Strength"; case "agi": return s + " Agility"; case "sta": return s + " Stamina"; case "inte": return s + " Intellect"; case "spi": return s + " Spirit"; case "ap": return s + " Attack Power"; case "rap": return s + " Ranged Attack Power"; case "crit": return s + "% crit"; case "hit": return s + "% hit"; case "haste": return s + "% haste"; case "def": return s + " Defense"; case "dodge": return s + "% dodge"; case "parry": return s + "% parry"; case "blk": return s + "% block"; case "bval": return s + " block value"; case "sp": return s + " spell power"; case "heal": return s + " healing"; case "sdmg": return s + " spell damage"; case "mp5": return s + " mana per 5 s"; case "hp5": return s + " health per 5 s"; case "xarm": return s + " bonus Armor"; } return s;
    }
}

'@
    $base = 'https://github.com/foreverfraddons/forever-db/releases/download/latest/'; $SCHEMA = 'v2'
    $game = Get-ChildItem $data -Filter 'game-*.db' | Sort-Object LastWriteTime, Name | Select-Object -Last 1
    $tagFile = Join-Path $data 'source-tag.txt'; $tag = ''; $newest = $false; $build = ''
    if (-not $File) {
        try { $h = Invoke-WebRequest ($base + 'forever.json.gz') -Method Head -UseBasicParsing; $tag = "$SCHEMA|$($h.Headers['Last-Modified'])|$($h.Headers['Content-Length'])" } catch { if (-not $game) { throw } }
        $have = if (Test-Path $tagFile) { (Get-Content $tagFile -Raw).Trim() } else { '' }
        $newest = $game -and -not $Force -and ((-not $tag) -or $have -eq $tag -or ($have -like "$SCHEMA|*" -and ((Get-Date) - $game.LastWriteTime).TotalDays -lt 6))
        if (-not $newest) {
            State 'busy|downloading'
            (New-Object Net.WebClient).DownloadFile($base + 'forever.json.gz', $tmp)
            try { (New-Object Net.WebClient).DownloadFile('https://raw.githubusercontent.com/foreverfraddons/forever-db/HEAD/LICENSE-DATA.txt', (Join-Path $data 'LICENSE-DATA.txt')) } catch { }
            $File = $tmp
        }
    }
    if (-not $newest) {
        State 'busy|building'
        Remove-Item $new -ErrorAction SilentlyContinue
        $build = [Pack]::Build($File, $new)
        if ((Get-Item $new).Length -lt 5MB) { throw 'the finished database is too small' }
        $final = Join-Path $data ("game-$($build -replace '[^\d]', '')-$((Get-Date).ToString('HHmmss')).db")
        Move-Item $new $final -Force; $game = Get-Item $final
        if ($tag) { Set-Content $tagFile $tag }
    }
    # ---- item stats. A problem here never takes the rest of the data away: FCO then just shows items without stats.
    try {
        State 'busy|reading item stats'
        if (-not $Wow) {
            $j = Join-Path $Dir 'install.json'
            if (Test-Path $j) { foreach ($m in [regex]::Matches([IO.File]::ReadAllText($j), '"([^"]+?)\\\\Interface\\\\AddOns\\\\FCO"')) { $w = $m.Groups[1].Value -replace '\\\\', '\'; if (-not $Wow -or (Test-Path "$w\Cache\ADB")) { $Wow = $w } } }
        }
        $cache = if ($Wow -and (Test-Path "$Wow\Cache\ADB")) { Get-ChildItem "$Wow\Cache\ADB\*\DBCache.bin" -ErrorAction SilentlyContinue | Sort-Object { $_.Directory.Name -ne 'enUS' }, { -$_.LastWriteTime.Ticks } | Select-Object -First 1 }
        $ver = ''; try { $ver = (Invoke-RestMethod 'https://wago.tools/api/builds/wowf/latest' -UserAgent 'FCO-data' -TimeoutSec 30).version } catch { }
        $copy = Join-Path $data 'cache.tmp'; $bytes = $null
        if ($cache) {                                  # WoW may be writing it right now: work on a copy
            Copy-Item $cache.FullName $copy -Force; $bytes = [IO.File]::ReadAllBytes($copy); Remove-Item $copy -Force
            $b = [BitConverter]::ToInt32($bytes, 8); if ($b -gt 60000 -and $ver -notlike "*.$b") { try { $v2 = @((Invoke-RestMethod 'https://wago.tools/api/builds' -UserAgent 'FCO-data' -TimeoutSec 30).wowf | Where-Object { $_.version -like "*.$b" }); if ($v2.Count) { $ver = $v2[0].version } } catch { } }
        }
        $tdir = if ($ver) { Join-Path $data "tables-$ver" } else { (Get-ChildItem $data -Directory -Filter 'tables-*' | Sort-Object LastWriteTime | Select-Object -Last 1).FullName }
        if (-not $tdir) { throw 'the item tables could not be reached' }
        New-Item -ItemType Directory -Force $tdir | Out-Null
        foreach ($t in [Stats]::Tables) {              # once per game version; kept after that
            $f = Join-Path $tdir "$t.csv.gz"; if (Test-Path $f) { continue }
            $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'FCO-data'; $raw = $wc.DownloadData("https://wago.tools/db2/$t/csv?version=$ver")
            if ($raw.Length -lt 500) { throw "table $t is empty" }
            $o = [IO.File]::Create("$f.tmp"); $g = New-Object IO.Compression.GZipStream $o, ([IO.Compression.CompressionMode]::Compress); $g.Write($raw, 0, $raw.Length); $g.Dispose(); $o.Dispose(); Move-Item "$f.tmp" $f -Force
            Start-Sleep -Milliseconds 300
        }
        Get-ChildItem $data -Directory -Filter 'tables-*' | Where-Object { $_.FullName -ne $tdir } | Remove-Item -Recurse -Force
        $snew = Join-Path $data 'stats.tmp'; Remove-Item $snew -ErrorAction SilentlyContinue
        $info = [Stats]::Build($game.FullName, $bytes, $tdir, $snew, $ver)
        Move-Item $snew (Join-Path $data "stats-$((Get-Date).ToString('yyyyMMddHHmmss')).db") -Force
        [IO.File]::WriteAllText((Join-Path $data 'stats.txt'), "ok|$info"); Write-Output "stats: $info"
    } catch {
        [IO.File]::WriteAllText((Join-Path $data 'stats.txt'), "error|$($_.Exception.Message)"); Write-Output "stats ERROR: $($_.Exception.Message)"; Remove-Item (Join-Path $data 'stats.tmp'), (Join-Path $data 'cache.tmp') -ErrorAction SilentlyContinue
    }
    State $(if ($build) { "ok|$build" } else { 'ok|already the newest' })
} catch {
    State "error|$($_.Exception.Message)"; Remove-Item $new -ErrorAction SilentlyContinue; Write-Output "ERROR: $($_.Exception.Message)"; exit 1
} finally { Remove-Item $tmp, $lock -ErrorAction SilentlyContinue }
