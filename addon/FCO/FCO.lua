-- FCO: the in-game half of Forever Claude Overlay.
-- WoW addons can't write files while you play, so FCO shows the data in a window with the text
-- already highlighted. You press Ctrl+C; the overlay on your PC picks it up from the clipboard
-- (it starts with "FCO1|") and clears it again. The window closes by itself after the copy.
--   /fco <message>  send a message to Claude
--   /fco detect     send your character (stats, gear, talents, skills, quests) for your profile
--   /fco chat       split your chat into tabs (asks first)
--   /fco            help
FCODB = FCODB or {}

local function try(f, ...) local ok, a, b, c = pcall(f, ...); if ok then return a, b, c end end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100FCO:|r " .. msg) end

---------------------------------------------------------------------------------------------
-- The copy window
---------------------------------------------------------------------------------------------
local win
local function CopyWindow(title, text)
  if not win then
    win = CreateFrame("Frame", "FCOCopyFrame", UIParent, "BackdropTemplate")
    win:SetSize(520, 250); win:SetPoint("CENTER"); win:SetFrameStrata("DIALOG")
    win:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    win.title:SetPoint("TOP", 0, -18)
    win.hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    win.hint:SetPoint("TOP", 0, -42)
    win.hint:SetText("Press |cffffd100Ctrl+C|r now. The overlay takes it from there.")
    local sf = CreateFrame("ScrollFrame", "FCOCopyScroll", win, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 22, -66); sf:SetPoint("BOTTOMRIGHT", -40, 44)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); eb:SetMaxLetters(0); eb:SetAutoFocus(true)
    eb:SetFontObject(ChatFontNormal); eb:SetWidth(440)
    sf:SetScrollChild(eb)
    eb:SetScript("OnEscapePressed", function() win:Hide() end)
    eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(win.text); self:HighlightText() end end)
    eb:SetScript("OnKeyDown", function(self, key)       -- Ctrl+C copies natively; close right after
      if key == "C" and IsControlKeyDown() then C_Timer.After(0.15, function() win:Hide() end) end
    end)
    win.edit = eb
    local close = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    close:SetSize(100, 22); close:SetPoint("BOTTOM", 0, 16); close:SetText(CLOSE or "Close")
    close:SetScript("OnClick", function() win:Hide() end)
    tinsert(UISpecialFrames, "FCOCopyFrame")             -- Esc closes it
  end
  win.text = text
  win.title:SetText(title)
  win:Show()
  win.edit:SetText(text); win.edit:SetFocus(); win.edit:HighlightText()
  FCODB.last = text                                       -- backup: also saved on /reload or logout
end

local function Header(kind)
  local name, realm = UnitFullName("player")
  return "FCO1|" .. kind .. "|" .. (name or "?") .. "-" .. (realm or GetRealmName() or "?")
end

---------------------------------------------------------------------------------------------
-- Character data (every part is protected: a missing API just skips that part)
---------------------------------------------------------------------------------------------
local SLOTS = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands",
  "Finger1", "Finger2", "Trinket1", "Trinket2", "Back", "MainHand", "OffHand", "Ranged", "Tabard" }

local function CharacterText()
  local L = {}
  local function add(k, v) if v ~= nil and v ~= "" then L[#L + 1] = k .. "=" .. tostring(v) end end
  local name, realm = UnitFullName("player")
  add("name", name); add("realm", realm or GetRealmName())
  add("level", UnitLevel("player")); add("race", UnitRace("player")); add("class", UnitClass("player"))
  add("faction", UnitFactionGroup("player"))
  add("xp", UnitXP("player") .. "/" .. UnitXPMax("player"))
  add("gold", string.format("%.2f", GetMoney() / 10000))
  add("zone", (GetRealZoneText() or "") .. " / " .. (GetSubZoneText() or ""))
  add("health", UnitHealthMax("player")); add("power", UnitPowerMax("player"))
  local stat = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }
  for i = 1, 5 do local _, eff = UnitStat("player", i); add("stat." .. stat[i], eff) end
  try(function() local _, a = UnitArmor("player"); add("armor", a) end)
  try(function() local b, p, n = UnitAttackPower("player"); add("attackPower", b + p + n) end)
  try(function() add("crit%", string.format("%.2f", GetCritChance())) end)
  try(function() add("dodge%", string.format("%.2f", GetDodgeChance())) end)
  try(function() add("parry%", string.format("%.2f", GetParryChance())) end)
  try(function() add("block%", string.format("%.2f", GetBlockChance())) end)

  -- gear
  for s = 1, 19 do
    local link = GetInventoryItemLink("player", s)
    if link then
      local iname, _, q, ilvl = GetItemInfo(link)
      local d = try(GetDetailedItemLevelInfo, link)
      local id = link:match("item:(%d+)")
      add("gear." .. SLOTS[s], (iname or link) .. " | ilvl " .. (d or ilvl or "?") .. " | q" .. (q or "?") .. " | id " .. (id or "?"))
    end
  end

  -- talents: classic-style trees first, then the modern loadout system
  try(function()
    if GetNumTalentTabs and GetNumTalentTabs() > 0 then
      for t = 1, GetNumTalentTabs() do
        local a, b = GetTalentTabInfo(t)
        local tab = type(a) == "string" and a or b or ("Tree" .. t)
        local picked = {}
        for i = 1, (GetNumTalents(t) or 0) do
          local n, _, _, _, rank, max = GetTalentInfo(t, i)
          if n and rank and rank > 0 then picked[#picked + 1] = n .. " " .. rank .. "/" .. max end
        end
        if #picked > 0 then add("talents." .. tab, table.concat(picked, ", ")) end
      end
    end
  end)
  try(function()
    if C_ClassTalents and C_Traits then
      local cfg = C_ClassTalents.GetActiveConfigID()
      if not cfg then return end
      add("talents.import", try(C_Traits.GenerateImportString, cfg))
      local info = C_Traits.GetConfigInfo(cfg)
      local picked = {}
      for _, tree in ipairs(info and info.treeIDs or {}) do
        for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
          local ni = C_Traits.GetNodeInfo(cfg, node)
          if ni and ni.ranksPurchased and ni.ranksPurchased > 0 and ni.activeEntry then
            local e = C_Traits.GetEntryInfo(cfg, ni.activeEntry.entryID)
            local def = e and C_Traits.GetDefinitionInfo(e.definitionID)
            local sname = def and (def.overrideName or (def.spellID and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(def.spellID) or GetSpellInfo(def.spellID))))
            if sname then picked[#picked + 1] = sname .. " " .. ni.ranksPurchased .. "/" .. (ni.maxRanks or "?") end
          end
        end
      end
      if #picked > 0 then add("talents.loadout", table.concat(picked, ", ")) end
    end
  end)

  -- skills / professions
  try(function()
    if GetNumSkillLines then
      local out = {}
      for i = 1, GetNumSkillLines() do
        local n, header, _, rank, _, _, max = GetSkillLineInfo(i)
        if n and not header then out[#out + 1] = n .. " " .. (rank or "?") .. "/" .. (max or "?") end
      end
      if #out > 0 then add("skills", table.concat(out, ", ")) end
    end
  end)

  -- spells known (names only, deduplicated)
  try(function()
    local out, seen = {}, {}
    local tabs = GetNumSpellTabs and GetNumSpellTabs() or 0
    for t = 1, tabs do
      local _, _, offset, num = GetSpellTabInfo(t)
      for i = offset + 1, offset + num do
        local n = GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")
        if n and not seen[n] then seen[n] = true; out[#out + 1] = n end
      end
    end
    if #out > 0 then add("spells", table.concat(out, ", ")) end
  end)

  -- quests in the log
  try(function()
    local out = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
      for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local q = C_QuestLog.GetInfo(i)
        if q and not q.isHeader then out[#out + 1] = q.title .. (q.level and (" (" .. q.level .. ")") or "") end
      end
    elseif GetNumQuestLogEntries then
      for i = 1, GetNumQuestLogEntries() do
        local title, level, _, header = GetQuestLogTitle(i)
        if title and not header then out[#out + 1] = title .. " (" .. (level or "?") .. ")" end
      end
    end
    if #out > 0 then add("quests", table.concat(out, "; ")) end
  end)

  return table.concat(L, "\n")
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
-- Slash commands
---------------------------------------------------------------------------------------------
local function Slash(msg)
  msg = strtrim(msg or "")
  local cmd = msg:lower()
  if cmd == "" or cmd == "help" then
    say("|cffffffff/fco your message|r = ask Claude  ·  |cffffffff/fco detect|r = send your character  ·  |cffffffff/fco chat|r = organize chat tabs")
  elseif cmd == "detect" then
    CopyWindow("FCO: your character", Header("CHAR") .. "\n" .. CharacterText())
  elseif cmd == "chat" then
    StaticPopup_Show("FCO_CHAT_SETUP")
  else
    CopyWindow("FCO: message for Claude", Header("MSG") .. "\n" .. msg)
  end
end

SLASH_FCO1 = "/fco"
SLASH_FCO2 = "/claude"
SlashCmdList["FCO"] = Slash
