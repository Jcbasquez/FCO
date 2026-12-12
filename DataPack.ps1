# FCO game data: downloads the open ForeverDB database (WoW: Forever items, drops, vendors, quests, NPCs, spells)
# and turns it into data\game-<build>.db, a search database FCO reads by itself (no Claude, no internet needed after).
# FCO runs this hidden, once a week at most. Nothing about you or your character is sent: it's a plain file download.
# Data: ForeverDB, https://github.com/foreverfraddons/forever-db, GPL-3.0 (data\LICENSE-DATA.txt has every source).
param([string]$Dir = $PSScriptRoot, [string]$File = '', [switch]$Force)
$ErrorActionPreference = 'Stop'
$data = Join-Path $Dir 'data'; New-Item -ItemType Directory -Force $data | Out-Null
$stateFile = Join-Path $data 'state.txt'; $lock = Join-Path $data 'building.flag'
function State($t) { [IO.File]::WriteAllText($stateFile, $t, (New-Object Text.UTF8Encoding $false)) }
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 20) { exit 0 }
Set-Content $lock $PID
$tmp = Join-Path $data 'download.tmp'; $new = Join-Path $data 'game.tmp'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $base = 'https://github.com/foreverfraddons/forever-db/releases/download/latest/'
    if (-not $File) {
        $tagFile = Join-Path $data 'source-tag.txt'; $tag = ''
        try { $h = Invoke-WebRequest ($base + 'forever.json.gz') -Method Head -UseBasicParsing; $tag = "$($h.Headers['Last-Modified'])|$($h.Headers['Content-Length'])" } catch { }
        if (-not $Force -and $tag -and (Test-Path $tagFile) -and (Get-Content $tagFile -Raw).Trim() -eq $tag -and (Get-ChildItem $data -Filter 'game-*.db')) {
            State "ok|already the newest"; exit 0
        }
        State 'busy|downloading'
        (New-Object Net.WebClient).DownloadFile($base + 'forever.json.gz', $tmp)
        try { (New-Object Net.WebClient).DownloadFile('https://raw.githubusercontent.com/foreverfraddons/forever-db/HEAD/LICENSE-DATA.txt', (Join-Path $data 'LICENSE-DATA.txt')) } catch { }
        $File = $tmp
    }
    State 'busy|building'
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
    static Regex junk = new Regex(@"deprecated|\(old\)|^old |\[ph\]|\bdnt\b|unused|^test |zzold|^monster - |placeholder|\btest\b.*\btest\b|\(test\)|^\[", RegexOptions.IgnoreCase);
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
                "map(id INTEGER PRIMARY KEY,name TEXT)", "inside(k TEXT,area INTEGER)", "dng(area INTEGER PRIMARY KEY,name TEXT,map INTEGER,x REAL,y REAL)", "makes(spell INTEGER,item INTEGER)", "note(k TEXT,t TEXT)", "gold(npc INTEGER PRIMARY KEY,avg INTEGER)", "classspell(id INTEGER PRIMARY KEY)" }) db.Run("CREATE TABLE " + q);
            var j = new Js(z); j.Eat('{');
            while (j.More('}')) {
                string t = j.Str(); j.Eat(':');
                if (" meta item loc iprice npc nfac nsvc quest qtext qrw qx spell obj drop odrop idrop skin vend rew world qg qe spz spm umap ind dng smake note gold sla ".IndexOf(" " + t + " ") < 0) { j.Skip(); continue; }
                var d = D(j.Val()); rows += d.Count;
                if (t == "meta") { build = Convert.ToString(d["build"]); continue; }
                if (t == "loc") { EnglishNames(db, d); continue; }
                if (t == "spz") { spz = d; continue; } if (t == "spm") { spm = d; continue; }
                if (t == "drop") { Sources(db, d, "npc", 25); continue; } if (t == "odrop") { Sources(db, d, "obj", 15); continue; } if (t == "idrop") { Sources(db, d, "item", 15); continue; } if (t == "skin") { Sources(db, d, "skin", 15); continue; }
                foreach (var kv in d) {
                    object v = kv.Value; double id; bool isN = double.TryParse(kv.Key, out id);
                    switch (t) {
                        case "item": { string nm = At(v, 0) as string; if (nm == null || junk.IsMatch(nm)) break; db.Run("INSERT INTO item VALUES(?,?,?,?,?,?,?,?)", id, nm, At(v, 1), At(v, 2), At(v, 3), At(v, 4), At(v, 5), At(v, 6)); Name(db, "item", kv.Key, nm); itemNames[kv.Key] = nm; break; }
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
                        case "note": db.Run("INSERT INTO note VALUES(?,?)", kv.Key, v); break;
                    }
                }
            }
            if (spm != null) Spots(db, spm, done); if (spz != null) Spots(db, spz, done);       // recorded spots first
            db.Run("DELETE FROM names WHERE kind='obj' AND 'o'||id NOT IN (SELECT k FROM loc) AND id NOT IN (SELECT sid FROM src WHERE kind='obj')");
            foreach (string q in new[] { "names(norm)", "src(item)", "src(sid,kind)", "qlink(quest)", "qlink(k)", "loc(k)", "inside(k)", "qpre(id)", "qpre(pre)", "makes(item)", "note(k)" }) db.Run("CREATE INDEX i_" + Regex.Replace(q, "[^a-z]", "_") + " ON " + q);
            db.Run("CREATE VIRTUAL TABLE fz USING fts5(norm, kind UNINDEXED, id UNINDEXED, tokenize='trigram', detail=none)");
            db.Run("INSERT INTO fz SELECT norm,kind,min(id) FROM names WHERE length(norm)>3 GROUP BY norm,kind");
            db.Run("INSERT INTO meta VALUES('build',?)", build); db.Run("INSERT INTO meta VALUES('schema','1')"); db.Run("INSERT INTO meta VALUES('source','ForeverDB (GPL-3.0)')");
            db.Run("COMMIT"); db.Run("ANALYZE");
        }
        return build;
    }
}
'@
    Remove-Item $new -ErrorAction SilentlyContinue
    $build = [Pack]::Build($File, $new)
    if ((Get-Item $new).Length -lt 5MB) { throw 'the finished database is too small' }
    $final = Join-Path $data ("game-$($build -replace '[^\d]', '')-$((Get-Date).ToString('HHmmss')).db")
    Move-Item $new $final -Force
    if ($tag) { Set-Content $tagFile $tag }
    State "ok|$build"
} catch {
    State "error|$($_.Exception.Message)"; Remove-Item $new -ErrorAction SilentlyContinue; Write-Output "ERROR: $($_.Exception.Message)"; exit 1
} finally { Remove-Item $tmp, $lock -ErrorAction SilentlyContinue }
