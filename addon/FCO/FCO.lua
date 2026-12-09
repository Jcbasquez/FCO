-- FCO: the in-game half of Forever Claude Overlay (version 2).
-- WoW addons can only write to disk when the UI reloads or you log out (SavedVariables).
-- So: /fco detect builds a full character report, saves it and reloads the UI; the overlay on your PC
-- sees the saved file change and imports it. Every logout / reload also refreshes it automatically.
--   /fco detect     send your character to FCO (UI reloads for a few seconds)
--   /fco <message>  send a message to Claude (copy window: press Ctrl+C)
--   /fco chat       split your chat into tabs (asks first)
--   /fco            help
FCODB = FCODB or {}

local function try(f, ...) local ok, a, b, c, d, e = pcall(f, ...); if ok then return a, b, c, d, e end end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100FCO:|r " .. msg) end
-- newer game versions moved these into C_Item / C_Spell
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local GetSpellInfo = GetSpellInfo or (C_Spell and C_Spell.GetSpellName)
local function clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n]+", " / ")) end

---------------------------------------------------------------------------------------------
-- Character report: one "key=value" per line, lists joined with ", ".
-- Every part is protected, so a missing game function only skips that part.
---------------------------------------------------------------------------------------------
local SLOTS = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands",
  "Finger1", "Finger2", "Trinket1", "Trinket2", "Back", "MainHand", "OffHand", "Ranged", "Tabard" }
local SCHOOLS = { [2] = "Holy", [3] = "Fire", [4] = "Nature", [5] = "Frost", [6] = "Shadow", [7] = "Arcane" }
local RESIST = { [1] = "Fire", [2] = "Nature", [3] = "Frost", [4] = "Shadow", [5] = "Arcane" }

local function ItemName(link)
  local n = try(GetItemInfo, link)
  return n or (link and link:match("%[(.-)%]")) or "?"
end

local function BuildReport()
  local L = {}
  local function add(k, v) if v ~= nil and v ~= "" then L[#L + 1] = k .. "=" .. clean(v) end end
  local skipped = {}
  local function part(f, name) local ok = pcall(f); if not ok then skipped[#skipped + 1] = name or "?" end end

  add("format", "FCO character report v2. gear: slot=name [ilvl] q(quality 0-6) item:id:enchant:gems. talents.build = ranks per tree in tier/column order")
  part(function()
    local v, b, _, iface = GetBuildInfo(); add("game", (v or "?") .. " build " .. (b or "?") .. " interface " .. (iface or "?") .. " " .. (GetLocale() or ""))
  end)
  part(function()
    local name, realm = UnitFullName("player")
    add("name", name); add("realm", realm or GetRealmName())
    add("level", UnitLevel("player")); add("race", UnitRace("player")); add("class", UnitClass("player"))
    add("faction", UnitFactionGroup("player")); add("sex", ({ "?", "male", "female" })[UnitSex("player") or 1])
    add("xp", UnitXP("player") .. "/" .. UnitXPMax("player") .. (GetXPExhaustion() and (" rested " .. GetXPExhaustion()) or ""))
    add("gold", string.format("%.2f", GetMoney() / 10000))
    local g, rank = GetGuildInfo("player"); if g then add("guild", g .. " (" .. (rank or "?") .. ")") end
  end)
  part(function()
    local where = (GetRealZoneText() or "") .. " / " .. (GetSubZoneText() or "")
    if C_Map and C_Map.GetBestMapForUnit then
      local m = C_Map.GetBestMapForUnit("player"); local p = m and C_Map.GetPlayerMapPosition(m, "player")
      if p then local x, y = p:GetXY(); where = where .. string.format(" @ %.1f,%.1f", x * 100, y * 100) end
    end
    add("zone", where)
  end)
  part(function()
    add("health", UnitHealthMax("player")); add("power", UnitPowerMax("player") .. " " .. (select(2, UnitPowerType("player")) or ""))
    local names, out = { "Str", "Agi", "Sta", "Int", "Spi" }, {}
    for i = 1, 5 do local base, eff = UnitStat("player", i); out[#out + 1] = names[i] .. " " .. (eff or "?") .. (base and eff and eff ~= base and (" (base " .. base .. ")") or "") end
    add("stats", table.concat(out, ", "))
    local _, armor = UnitArmor("player"); add("armor", armor)
    local r = {}; for i, n in pairs(RESIST) do local _, tot = try(UnitResistance, "player", i + 1); if tot and tot > 0 then r[#r + 1] = n .. " " .. tot end end
    if #r > 0 then add("resist", table.concat(r, ", ")) end
  end)
  part(function()
    local b, p, n = UnitAttackPower("player"); local lo, hi = UnitDamage("player"); local s1, s2 = UnitAttackSpeed("player")
    add("melee", string.format("AP %d, damage %.0f-%.0f, speed %.2f%s, crit %.2f%%", b + p + n, lo or 0, hi or 0, s1 or 0, s2 and string.format("/%.2f", s2) or "", GetCritChance() or 0))
    local hit = try(GetHitModifier); if hit then add("hitBonus%", hit) end
  end)
  part(function()
    if UnitRangedDamage then
      local sp, lo, hi = UnitRangedDamage("player")
      if sp and sp > 0 then local b, p, n = UnitRangedAttackPower("player"); add("ranged", string.format("AP %d, damage %.0f-%.0f, speed %.2f, crit %.2f%%", b + p + n, lo, hi, sp, try(GetRangedCritChance) or 0)) end
    end
  end)
  part(function()
    local best = 0; for i = 2, 7 do best = math.max(best, try(GetSpellBonusDamage, i) or 0) end
    local heal = try(GetSpellBonusHealing) or 0
    if best > 0 or heal > 0 or UnitPowerType("player") == 0 then
      add("spell", string.format("bonus damage %d, healing %d, crit %.2f%%, mana regen %s", best, heal, try(GetSpellCritChance, 2) or 0, tostring(try(GetManaRegen) or "?")))
    end
  end)
  part(function()
    local d = {}
    local base, mod = try(UnitDefense, "player"); if base then d[#d + 1] = "defense " .. (base + (mod or 0)) end
    for _, x in ipairs({ { "dodge", GetDodgeChance }, { "parry", GetParryChance }, { "block", GetBlockChance } }) do
      local v = x[2] and try(x[2]); if v then d[#d + 1] = string.format("%s %.2f%%", x[1], v) end
    end
    local sb = GetShieldBlock and try(GetShieldBlock); if sb and sb > 0 then d[#d + 1] = "shield block " .. sb end
    if #d > 0 then add("defense", table.concat(d, ", ")) end
  end, "defense")

  -- gear, with durability
  part(function()
    local low = 100
    for s = 1, 19 do
      local link = GetInventoryItemLink("player", s)
      if link then
        local _, _, q, ilvl = try(GetItemInfo, link)
        q = q or try(GetInventoryItemQuality, "player", s)
        if ItemLocation and C_Item and C_Item.GetCurrentItemLevel then   -- reads the equipped item directly, no item cache needed
          local loc = try(ItemLocation.CreateFromEquipmentSlot, ItemLocation, s)
          if loc then
            ilvl = ilvl or try(C_Item.GetCurrentItemLevel, loc)
            q = q or (C_Item.GetItemQuality and try(C_Item.GetItemQuality, loc))
          end
        end
        local d = try(GetDetailedItemLevelInfo, link)
        local istr = link:match("item:([%-%d:]+)") or "?"
        istr = istr:gsub(":+$", "")
        add("gear." .. SLOTS[s], ItemName(link) .. " [" .. (d or ilvl or "?") .. "] q" .. (q or "?") .. " item:" .. istr)
        local cur, max = try(GetInventoryItemDurability, s); if cur and max and max > 0 then low = math.min(low, math.floor(cur / max * 100)) end
      end
    end
    add("durabilityLowest%", low)
  end)

  -- talents (classic trees + build string, then the modern loadout system)
  part(function()
    if GetNumTalentTabs and GetNumTalentTabs() > 0 then
      for t = 1, GetNumTalentTabs() do
        local a, b, c = GetTalentTabInfo(t)
        local tab = type(a) == "string" and a or b or ("Tree" .. t)
        local list, picked, spent = {}, {}, 0
        for i = 1, (GetNumTalents(t) or 0) do
          local n, _, tier, col, rank, max = GetTalentInfo(t, i)
          if n then
            list[#list + 1] = { tier or 0, col or 0, rank or 0 }
            if rank and rank > 0 then picked[#picked + 1] = n .. " " .. rank .. "/" .. max; spent = spent + rank end
          end
        end
        table.sort(list, function(x, y) if x[1] ~= y[1] then return x[1] < y[1] end return x[2] < y[2] end)
        local digits = {}; for _, v in ipairs(list) do digits[#digits + 1] = tostring(math.min(v[3], 9)) end
        add("talents." .. tab, spent .. " points: " .. (#picked > 0 and table.concat(picked, ", ") or "none"))
        add("talents.build." .. tab, (table.concat(digits):gsub("0+$", "")))
      end
      add("talents.unspent", try(UnitCharacterPoints, "player"))
    end
  end)
  part(function()
    if C_ClassTalents and C_Traits and C_ClassTalents.GetActiveConfigID then
      local cfg = C_ClassTalents.GetActiveConfigID(); if not cfg then return end
      add("talents.import", try(C_Traits.GenerateImportString, cfg))
      local info, picked = C_Traits.GetConfigInfo(cfg), {}
      for _, tree in ipairs(info and info.treeIDs or {}) do
        for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
          local ni = C_Traits.GetNodeInfo(cfg, node)
          if ni and ni.ranksPurchased and ni.ranksPurchased > 0 and ni.activeEntry then
            local e = C_Traits.GetEntryInfo(cfg, ni.activeEntry.entryID)
            local def = e and C_Traits.GetDefinitionInfo(e.definitionID)
            local sn = def and (def.overrideName or (def.spellID and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(def.spellID) or GetSpellInfo(def.spellID))))
            if sn then picked[#picked + 1] = sn .. " " .. ni.ranksPurchased .. "/" .. (ni.maxRanks or "?") end
          end
        end
      end
      if #picked > 0 then add("talents.loadout", table.concat(picked, ", ")) end
    end
  end)

  -- spells known, highest rank only
  part(function()
    local order, best = {}, {}
    local function seen(n, sub)
      if not n then return end
      local r = tonumber((sub or ""):match("(%d+)")) or 0
      if not best[n] then order[#order + 1] = n; best[n] = r elseif r > best[n] then best[n] = r end
    end
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then          -- newer game versions
      local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
      for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info then
          for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
            local it = C_SpellBook.GetSpellBookItemInfo(i, bank)
            if it and it.name and it.itemType ~= (Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell) then seen(it.name, it.subName) end
          end
        end
      end
    else
      for t = 1, (GetNumSpellTabs and GetNumSpellTabs() or 0) do
        local _, _, offset, num = GetSpellTabInfo(t)
        for i = offset + 1, offset + num do seen(GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")) end
      end
    end
    local out = {}; for _, n in ipairs(order) do out[#out + 1] = n .. (best[n] > 0 and (" R" .. best[n]) or "") end
    if #out > 0 then add("spells", table.concat(out, ", ")) end
  end, "spells")

  -- action bars and macros (helps Claude write macros that fit your setup)
  part(function()
    local out = {}
    for slot = 1, 120 do
      local kind, id = GetActionInfo(slot)
      if kind then
        local n
        if kind == "spell" then n = try(GetSpellInfo, id)
        elseif kind == "macro" then n = "macro " .. (try(GetMacroInfo, id) or "?")
        elseif kind == "item" then n = "item " .. (try(GetItemInfo, id) or id) end
        out[#out + 1] = slot .. ":" .. (n or kind)
      end
    end
    if #out > 0 then add("actionbars", table.concat(out, ", ")) end
  end)
  part(function()
    local g, c = GetNumMacros()
    local first = (MAX_ACCOUNT_MACROS or 36) + 1
    local function one(i) local n, _, body = GetMacroInfo(i); if n then add("macro." .. n, body) end end
    for i = 1, g or 0 do one(i) end
    for i = first, first + (c or 0) - 1 do one(i) end
  end)

  -- bags (item totals) and free space
  part(function()
    local CN = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    local free, total, count, order = 0, 0, {}, {}
    for bag = 0, 4 do
      for s = 1, (CN(bag) or 0) do
        total = total + 1
        local link, n
        if C_Container and C_Container.GetContainerItemInfo then
          local info = C_Container.GetContainerItemInfo(bag, s); if info then link, n = info.hyperlink, info.stackCount end
        else
          local _, cnt = GetContainerItemInfo(bag, s); link, n = GetContainerItemLink(bag, s), cnt
        end
        if link then local nm = ItemName(link); if not count[nm] then order[#order + 1] = nm; count[nm] = 0 end; count[nm] = count[nm] + (n or 1)
        else free = free + 1 end
      end
    end
    local out = {}; for _, nm in ipairs(order) do out[#out + 1] = nm .. (count[nm] > 1 and (" x" .. count[nm]) or "") end
    add("bags", free .. " of " .. total .. " slots free: " .. table.concat(out, ", "))
  end)

  -- professions / skills, reputation, quests, buffs, pet, group, pvp
  part(function()
    local out = {}
    if GetNumSkillLines and GetSkillLineInfo then
      for i = 1, GetNumSkillLines() do
        local n, header, _, rank, _, _, max = GetSkillLineInfo(i)
        if n and not header then out[#out + 1] = n .. " " .. (rank or "?") .. "/" .. (max or "?") end
      end
    end
    if #out == 0 and GetProfessions then                                    -- newer game versions
      for _, idx in ipairs({ GetProfessions() }) do
        if idx then local n, _, rank, max = GetProfessionInfo(idx); if n then out[#out + 1] = n .. " " .. (rank or "?") .. "/" .. (max or "?") end end
      end
    end
    if #out > 0 then add("skills", table.concat(out, ", ")) else add("skills", "none found") end
  end, "skills")
  part(function()
    local out = {}
    local function one(n, standing, lo, hi, val)
      out[#out + 1] = n .. " " .. (_G["FACTION_STANDING_LABEL" .. standing] or standing) .. " " .. ((val or 0) - (lo or 0)) .. "/" .. ((hi or 0) - (lo or 0))
    end
    if C_Reputation and C_Reputation.GetFactionDataByIndex then             -- newer game versions
      for i = 1, C_Reputation.GetNumFactions() do
        local f = C_Reputation.GetFactionDataByIndex(i)
        if f and f.name and (not f.isHeader or f.isHeaderWithRep) and f.reaction then
          one(f.name, f.reaction, f.currentReactionThreshold, f.nextReactionThreshold, f.currentStanding)
        end
      end
    elseif GetNumFactions then
      for i = 1, GetNumFactions() do
        local n, _, standing, lo, hi, val, _, _, header, _, hasRep = GetFactionInfo(i)
        if n and (not header or hasRep) and standing then one(n, standing, lo, hi, val) end
      end
    end
    if #out > 0 then add("reputation", table.concat(out, ", ")) end
  end, "reputation")
  part(function()
    local out = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
      for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local q = C_QuestLog.GetInfo(i)
        if q and not q.isHeader then out[#out + 1] = q.title .. " (" .. (q.level or "?") .. ")" .. ((q.questID and C_QuestLog.IsComplete and C_QuestLog.IsComplete(q.questID)) and " [done]" or "") end
      end
    elseif GetNumQuestLogEntries then
      for i = 1, GetNumQuestLogEntries() do
        local title, level, _, header, _, complete = GetQuestLogTitle(i)
        if title and not header then out[#out + 1] = title .. " (" .. (level or "?") .. ")" .. (complete == 1 and " [done]" or "") end
      end
    end
    if #out > 0 then add("quests", table.concat(out, "; ")) end
  end)
  part(function()
    local out = {}
    for i = 1, 40 do
      local n
      if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL"); n = a and a.name
      else n = UnitBuff("player", i) end
      if not n then break end
      out[#out + 1] = n
    end
    if #out > 0 then add("buffs", table.concat(out, ", ")) end
  end)
  part(function()
    if UnitExists("pet") then add("pet", (UnitName("pet") or "?") .. ", level " .. (UnitLevel("pet") or "?") .. " " .. (UnitCreatureFamily("pet") or "")) end
  end)
  part(function()
    local out = {}
    for i = 1, 4 do local u = "party" .. i; if UnitExists(u) then out[#out + 1] = (UnitName(u) or "?") .. " " .. (UnitLevel(u) or "?") .. " " .. (UnitClass(u) or "") end end
    if #out > 0 then add("party", table.concat(out, ", ")) end
  end)
  part(function()
    local hk, _, rank = try(GetPVPLifetimeStats); if hk then add("pvp", "lifetime honorable kills " .. hk .. (rank and rank > 0 and (", highest rank " .. rank) or "")) end
  end)

  if #skipped > 0 then add("skipped", "these parts failed on this game version: " .. table.concat(skipped, ", ")) end
  add("updated", date("%Y-%m-%d %H:%M"))
  return table.concat(L, "\n")
end

-- Saves the report. The overlay reads it from SavedVariables after the next reload / logout.
local function Save(manual)
  local ok, text = pcall(BuildReport)
  if ok and text then
    FCODB.char, FCODB.charTime, FCODB.charManual = text, time(), manual and true or false
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGOUT")          -- also fires on /reload: keeps FCO's profile current
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGOUT" then
    Save(FCODB.pending)
  elseif FCODB.pending then
    FCODB.pending = nil
    say("|cff40ff40your character was sent to Forever Claude Overlay.|r Claude knows your gear, talents, stats, bags, macros and more.")
  end
end)

StaticPopupDialogs["FCO_DETECT"] = {
  text = "FCO: send your character to Claude?\n\nYour game UI reloads for a few seconds (that's how WoW lets addons save data). Forever Claude Overlay must be running on your PC.",
  button1 = YES or "Yes", button2 = NO or "No",
  OnAccept = function() FCODB.pending = true; ReloadUI() end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

---------------------------------------------------------------------------------------------
-- Message window (for /fco <message>): WoW can't put text on your clipboard by itself,
-- so the message is shown highlighted and you press Ctrl+C. Enter explains that.
---------------------------------------------------------------------------------------------
local win
local function CopyWindow(text)
  if not win then
    win = CreateFrame("Frame", "FCOCopyFrame", UIParent, "BackdropTemplate")
    win:SetSize(460, 170); win:SetPoint("CENTER", 0, 120); win:SetFrameStrata("DIALOG")
    win:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18); title:SetText("Send to Claude")
    win.hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    win.hint:SetPoint("TOP", 0, -44)
    local eb = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    eb:SetSize(380, 24); eb:SetPoint("TOP", 0, -78); eb:SetAutoFocus(true); eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function() win:Hide() end)
    eb:SetScript("OnEnterPressed", function(self)
      win.hint:SetText("|cffff5050Not Enter:|r press |cffffd100Ctrl+C|r to send"); self:HighlightText()
    end)
    eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(win.text); self:HighlightText() end end)
    eb:SetScript("OnKeyDown", function(self, key)
      if key == "C" and IsControlKeyDown() then
        C_Timer.After(0.15, function() win:Hide(); say("message copied, FCO is sending it to Claude.") end)
      end
    end)
    win.edit = eb
    local note = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    note:SetPoint("BOTTOM", 0, 22); note:SetText("Esc = cancel. Tip: the FCO window on your screen is quicker for chatting.")
    tinsert(UISpecialFrames, "FCOCopyFrame")
  end
  win.text = text
  win.hint:SetText("Press |cffffd100Ctrl+C|r to send it")
  win:Show()
  win.edit:SetText(text); win.edit:SetFocus(); win.edit:HighlightText(); win.edit:SetCursorPosition(0); win.edit:HighlightText()
end

local function Header(kind)
  local name, realm = UnitFullName("player")
  return "FCO1|" .. kind .. "|" .. (name or "?") .. "-" .. (realm or GetRealmName() or "?")
end

---------------------------------------------------------------------------------------------
-- Chat tabs:  General (everything but Trade) | Combat Log | Channels (/1 /2 /3) | Local |
--             Party | Whispers | Loot (gathering, levels, money, skills + local + party)
---------------------------------------------------------------------------------------------
local LOCAL = { "SAY", "YELL", "EMOTE", "TEXT_EMOTE" }
local PARTY = { "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "RAID_WARNING", "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER" }
local WHISPER = { "WHISPER", "BN_WHISPER", "IGNORED" }
local LOOT = { "LOOT", "MONEY", "CURRENCY", "SKILL", "TRADESKILLS", "OPENING", "COMBAT_XP_GAIN", "COMBAT_HONOR_GAIN",
  "COMBAT_FACTION_CHANGE", "COMBAT_MISC_INFO", "PET_INFO" }

local function Groups(frame, list) for _, gname in ipairs(list) do try(ChatFrame_AddMessageGroup, frame, gname) end end

local function NewTab(name)
  local f = try(FCF_OpenNewWindow, name)
  if f then try(ChatFrame_RemoveAllMessageGroups, f); try(ChatFrame_RemoveAllChannels, f) end
  return f
end

local function SetupChat()
  -- close FCO-made or extra docked tabs (3 and up), keep General (1) and Combat Log (2)
  for i = NUM_CHAT_WINDOWS or 10, 3, -1 do
    local f = _G["ChatFrame" .. i]
    if f and (f.isDocked or f:IsShown()) then try(FCF_Close, f) end
  end
  local chans = {}
  for i = 1, 3 do local _, cname = GetChannelName(i); if cname then chans[#chans + 1] = cname end end

  local f = NewTab("Channels")
  if f then for _, c in ipairs(chans) do try(ChatFrame_AddChannel, f, c) end end
  f = NewTab("Local");    if f then Groups(f, LOCAL) end
  f = NewTab("Party");    if f then Groups(f, PARTY) end
  f = NewTab("Whispers"); if f then Groups(f, WHISPER) end
  f = NewTab("Loot");     if f then Groups(f, LOOT); Groups(f, LOCAL); Groups(f, PARTY) end

  -- General: everything except the Trade channel
  local gen = ChatFrame1
  for _, list in ipairs({ LOCAL, PARTY, WHISPER, LOOT, { "SYSTEM", "GUILD", "OFFICER", "GUILD_ACHIEVEMENT",
      "ACHIEVEMENT", "MONSTER_SAY", "MONSTER_YELL", "MONSTER_EMOTE", "MONSTER_WHISPER", "MONSTER_BOSS_EMOTE",
      "MONSTER_BOSS_WHISPER", "BG_HORDE", "BG_ALLIANCE", "BG_NEUTRAL", "ERRORS", "AFK", "DND", "CHANNEL" } }) do
    Groups(gen, list)
  end
  for _, c in ipairs(chans) do
    if c:lower():find("trade") then try(ChatFrame_RemoveChannel, gen, c) else try(ChatFrame_AddChannel, gen, c) end
  end
  try(FCF_SelectDockFrame, gen)
  say("chat tabs ready: General, Combat Log, Channels, Local, Party, Whispers, Loot.")
end

StaticPopupDialogs["FCO_CHAT_SETUP"] = {
  text = "FCO: organize your chat into tabs?\n\nGeneral (all but Trade), Combat Log, Channels (/1 /2 /3), Local, Party, Whispers, Loot.\n\nYour extra chat tabs (3 and up) are replaced.",
  button1 = YES or "Yes", button2 = NO or "No",
  OnAccept = SetupChat, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

---------------------------------------------------------------------------------------------
-- Slash commands (errors are caught, so a problem never leaves your text stuck in the chat box)
---------------------------------------------------------------------------------------------
local function Slash(msg)
  msg = strtrim(msg or "")
  local cmd = msg:lower()
  if cmd == "" or cmd == "help" then
    say("|cffffffff/fco detect|r = send your character to Claude  ·  |cffffffff/fco your question|r = ask Claude  ·  |cffffffff/fco chat|r = organize chat tabs")
  elseif cmd == "detect" then
    StaticPopup_Show("FCO_DETECT")
  elseif cmd == "chat" then
    StaticPopup_Show("FCO_CHAT_SETUP")
  else
    CopyWindow(Header("MSG") .. "|" .. msg)
  end
end

SLASH_FCO1 = "/fco"
SLASH_FCO2 = "/claude"
SlashCmdList["FCO"] = function(msg)
  local ok, err = pcall(Slash, msg)
  if not ok then say("|cffff5050something went wrong:|r " .. tostring(err)) end
end