-- Talk: NPC conversations as a dialogue box instead of Blizzard's quest and gossip windows.
--   * text appears a few words at a time, one short page per click
--   * Space (or click) continues, accepts a quest, hands one in; Esc says goodbye; Backspace / right-click goes back
--   * gossip and quest lists are numbered; press the number to choose
--   * a quest with several rewards is never completed for you: you click the reward, then press Space
-- Everything here is my own implementation on the standard quest/gossip events. Because the Forever client's
-- exact API set is not documented, every call is guarded and /et talk reports what this client really has.
local ADDON, ns = ...
local W = ns.Widgets
local Art = ns.Art
local floor, min, max = math.floor, math.min, math.max

local M = ns:NewModule("talk", "Talk", {
    short = "Talk",
    alias = { "talk", "npc", "dialogue", "dialog", "immersion" },
    noSession = true,
    defaults = {
        spaceKey = true,       -- Space continues / accepts / hands in
        typewriter = true,
        speed = 140,           -- characters per second
        fontSize = 15,
        portrait = true,       -- 3D model of the NPC
        hideDefault = true,    -- hide Blizzard's quest and gossip windows while this one is up
        acceptDelay = 0.15,    -- seconds the last page must be on screen before Space can accept / complete
        autoAdvance = true,     -- long text moves on by itself, at about reading speed (never accepts or completes)
        autoWpm = 230,          -- reading speed used for that, in words per minute
        npcSheet = true,        -- NPC info sheet (level, health, services ...) beside the dialogue and vendor windows
        npcSheetVendors = true,
        combatOk = false,      -- use the dialogue box while in combat (default: leave Blizzard's window alone)
    },
    options = {
        { type = "check", key = "spaceKey", label = "Space continues, accepts and turns in quests" },
        { type = "check", key = "typewriter", label = "Reveal text gradually" },
        { type = "slider", key = "speed", label = "Reveal speed (characters / s)", min = 20, max = 240, step = 10 },
        { type = "slider", key = "fontSize", label = "Text size", min = 12, max = 22, step = 1 },
        { type = "slider", key = "acceptDelay", label = "Pause before Accept / Complete (s)", min = 0, max = 2, step = 0.1 },
        { type = "check", key = "autoAdvance", label = "Auto-continue to the next page at reading speed (never accepts or hands in)" },
        { type = "slider", key = "autoWpm", label = "Reading speed for auto-continue (words / min)", min = 120, max = 400, step = 10 },
        { type = "check", key = "portrait", label = "Show the NPC's 3D portrait" },
        { type = "check", key = "npcSheet", label = "Show an NPC info sheet beside the dialogue box (level, health, services, quests)" },
        { type = "check", key = "npcSheetVendors", label = "Also show it beside vendor windows (with notable stock)" },
        { type = "check", key = "hideDefault", label = "Hide Blizzard's quest and gossip windows" },
        { type = "check", key = "combatOk", label = "Use the dialogue box in combat too" },
    },
})
ns.Talk = M

local GOLD = { 0.91, 0.70, 0.31 }
M.seen = {}              -- event -> times seen (shown by /et talk, to confirm what this client fires)

---------------------------------------------------------------------
-- Guarded API access
---------------------------------------------------------------------
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

local function str(v) return (type(v) == "string") and v or "" end

local function npcName()
    local n = call(UnitName, "npc")
    if not n or n == "" then n = call(UnitName, "target") end
    return str(n)
end

local function money(c)
    if not c or c <= 0 then return nil end
    local g, sv, cp = floor(c / 10000), floor(c / 100) % 100, c % 100
    local t = {}
    if g > 0 then t[#t + 1] = "|cffffd100" .. g .. "g|r" end
    if sv > 0 then t[#t + 1] = "|cffd0d0d8" .. sv .. "s|r" end
    if cp > 0 or #t == 0 then t[#t + 1] = "|cffd9843a" .. cp .. "c|r" end
    return table.concat(t, " ")
end

-- the quest's reward or required items as a list
local function items(kind, n)
    local list = {}
    for i = 1, (n or 0) do
        local name, tex, count, quality = call(GetQuestItemInfo, kind, i)
        if name then
            local it = { kind = kind, index = i, name = name, tex = tex, count = count or 1, quality = quality }
            M.RewardValue(it)
            list[#list + 1] = it
        end
    end
    return list
end

-- what a reward would fetch: the vendor price or the cheapest auction price (after the cut), whichever pays more.
-- Both come from data already on this PC (the game's item info and your own Ledger scans); nothing is looked up online.
function M.RewardValue(it)
    local okL, link = pcall(function() return GetQuestItemLink and GetQuestItemLink(it.kind, it.index) end)
    if not okL or type(link) ~= "string" then return end
    local id = tonumber(link:match("item:(%d+)"))
    it.id = id
    local okI, _, _, _, _, _, _, _, _, _, _, sp = pcall(function() return C_Item.GetItemInfo(link) end)
    local vendor = (okI and type(sp) == "number") and sp * (it.count or 1) or 0
    local ah, A = 0, ns.Auction
    if id and A and A.GetPrice then
        local okP, lo = pcall(A.GetPrice, A, id)
        if okP and type(lo) == "number" and lo > 0 then ah = floor(lo * (1 - (A.Cut and A:Cut() or 0.05))) * (it.count or 1) end
    end
    it.vendor, it.ah = vendor, ah
    it.value = math.max(vendor, ah)
    it.via = (ah > vendor) and "auction" or "vendor"
end

-- Split text into short pages: break at sentence ends, keep each page under maxLen.
-- A paragraph break starts a new page only when the current page already has some body.
function M.Paginate(text, maxLen)
    maxLen = maxLen or 230
    text = str(text):gsub("\r", ""):gsub("|n", "\n")
    local pages, cur = {}, ""
    local function flush()
        cur = cur:gsub("^%s+", ""):gsub("%s+$", "")
        if cur ~= "" then pages[#pages + 1] = cur end
        cur = ""
    end
    for para in (text .. "\n"):gmatch("(.-)\n") do
        para = para:gsub("^%s+", ""):gsub("%s+$", "")
        if para ~= "" then
            if #cur > 140 then flush() end
            local i = 1
            while i <= #para do
                local s, e = para:find("[%.%!%?]+[\"'%)]*%s+", i)
                local piece
                if s then piece = para:sub(i, e); i = e + 1 else piece = para:sub(i); i = #para + 1 end
                if #cur > 0 and #cur + #piece > maxLen then flush() end
                if cur ~= "" and cur:sub(-1) == "\n" then cur = cur .. piece
                elseif cur == "" then cur = piece
                else cur = cur .. piece end
            end
            if cur ~= "" then cur = cur .. "\n\n" end
        end
    end
    flush()
    if #pages == 0 then pages[1] = "" end
    return pages
end

---------------------------------------------------------------------
-- Building a "view" from the game's current dialogue
---------------------------------------------------------------------
-- Is this quest of yours ready to hand in? The quest windows do not always say, so ask the quest log (by id, else by title).
local function questDone(id, title)
    local Q = _G.C_QuestLog
    if not Q then return nil end
    local function chk(qid)
        if not qid then return nil end
        local f = Q.ReadyForTurnIn or Q.IsComplete
        if type(f) ~= "function" then return nil end
        local ok, r = pcall(f, qid)
        if ok and r ~= nil then return r and true or false end
    end
    local r = chk(id)
    if r ~= nil or not (title and title ~= "" and Q.GetNumQuestLogEntries and Q.GetInfo) then return r end
    local okN, n = pcall(Q.GetNumQuestLogEntries)
    for i = 1, (okN and tonumber(n)) or 0 do
        local okI, info = pcall(Q.GetInfo, i)
        if okI and type(info) == "table" and not info.isHeader and info.title == title then return chk(info.questID) end
    end
    return nil
end

-- the choices of a gossip window
local function entriesFromGossip()
    local list = {}
    local gi = C_GossipInfo
    local gotModern = false
    if gi and gi.GetAvailableQuests and gi.GetActiveQuests then
        local av = call(gi.GetAvailableQuests)
        local ac = call(gi.GetActiveQuests)
        if type(av) == "table" or type(ac) == "table" then
            gotModern = true
            for _, q in ipairs(ac or {}) do
                list[#list + 1] = { kind = "active", text = str(q.title), id = q.questID, complete = (q.isComplete and true) or questDone(q.questID, str(q.title)) or false, level = q.questLevel }
            end
            for _, q in ipairs(av or {}) do
                list[#list + 1] = { kind = "avail", text = str(q.title), id = q.questID, level = q.questLevel }
            end
        end
    end
    if not gotModern then
        local n = call(GetNumGossipAvailableQuests) or 0
        if n > 0 and GetGossipAvailableQuests then
            local r = { GetGossipAvailableQuests() }
            local stride = max(1, floor(#r / n))
            for i = 1, n do list[#list + 1] = { kind = "avail", text = str(r[(i - 1) * stride + 1]), index = i, level = r[(i - 1) * stride + 2] } end
        end
        n = call(GetNumGossipActiveQuests) or 0
        if n > 0 and GetGossipActiveQuests then
            local r = { GetGossipActiveQuests() }
            local stride = max(1, floor(#r / n))
            for i = 1, n do
                list[#list + 1] = { kind = "active", text = str(r[(i - 1) * stride + 1]), index = i,
                    level = r[(i - 1) * stride + 2], complete = (r[(i - 1) * stride + 4] and true) or questDone(nil, str(r[(i - 1) * stride + 1])) or false }
            end
        end
    end
    local opts = gi and gi.GetOptions and call(gi.GetOptions)
    if type(opts) == "table" then
        for i, o in ipairs(opts) do
            list[#list + 1] = { kind = "option", text = str(o.name), id = o.gossipOptionID, index = o.orderIndex or i, pos = i, icon = o.icon }
        end
    else
        local n = call(GetNumGossipOptions) or 0
        if n > 0 and GetGossipOptions then
            local r = { GetGossipOptions() }
            for i = 1, n do list[#list + 1] = { kind = "option", text = str(r[(i - 1) * 2 + 1]), index = i, pos = i, gtype = r[(i - 1) * 2 + 2] } end
        end
    end
    return list
end

-- the quests offered or to turn in at a quest giver
local function entriesFromGreeting()
    local list = {}
    local na = call(GetNumActiveQuests) or 0
    for i = 1, na do
        local title = str(call(GetActiveTitle, i))
        local qid = GetActiveQuestID and call(GetActiveQuestID, i) or nil
        list[#list + 1] = { kind = "active", text = title, index = i, id = qid, complete = questDone(qid, title) }
    end
    local nv = call(GetNumAvailableQuests) or 0
    for i = 1, nv do
        list[#list + 1] = { kind = "avail", text = str(call(GetAvailableTitle, i)), index = i }
    end
    return list
end

-- a dialogue view for the open window: NPC, text pages and choices
local function makeView(kind)
    local v = { kind = kind, npc = npcName(), page = 1, entries = {}, titleText = "" }
    if kind == "detail" then
        v.titleText = str(call(GetTitleText))
        v.pages = M.Paginate(call(GetQuestText))
        local obj = str(call(GetObjectiveText))
        if obj ~= "" then v.pages[#v.pages + 1] = "|cffe8b34fObjective|r\n" .. obj end
        v.choices = items("choice", call(GetNumQuestChoices) or 0)
        v.rewards = items("reward", call(GetNumQuestRewards) or 0)
        v.rewardMoney = call(GetRewardMoney)
        v.rewardXP = call(GetRewardXP)
    elseif kind == "progress" then
        v.titleText = str(call(GetTitleText))
        local t = str(call(GetProgressText))
        v.pages = M.Paginate(t ~= "" and t or "...")
        v.completable = call(IsQuestCompletable) and true or false
        v.required = items("required", call(GetNumQuestItems) or 0)
        v.needMoney = call(GetQuestMoneyToGet)
    elseif kind == "complete" then
        v.titleText = str(call(GetTitleText))
        local t = str(call(GetRewardText))
        v.pages = M.Paginate(t ~= "" and t or "Well done.")
        v.choices = items("choice", call(GetNumQuestChoices) or 0)
        v.rewards = items("reward", call(GetNumQuestRewards) or 0)
        v.rewardMoney = call(GetRewardMoney)
        v.rewardXP = call(GetRewardXP)
    elseif kind == "greeting" then
        v.pages = M.Paginate(call(GetGreetingText))
        v.entries = entriesFromGreeting()
    else -- gossip
        local gi = C_GossipInfo
        local t = gi and gi.GetText and call(gi.GetText) or call(GetGossipText)
        v.pages = M.Paginate(t)
        v.entries = entriesFromGossip()
    end
    return v
end

---------------------------------------------------------------------
-- Actions on the game
---------------------------------------------------------------------
local function closeGame(v)
    if not v or v.demo then return end
    if v.kind == "gossip" then
        local gi = C_GossipInfo
        if gi and gi.CloseGossip then call(gi.CloseGossip) else call(CloseGossip) end
    else
        call(CloseQuest)
    end
end

-- choose a dialogue entry: accept, turn in, pick a gossip option
local function selectEntry(v, e)
    if v.demo then ns:Print("Talk demo: would choose \"" .. e.text .. "\"."); return end
    local gi = C_GossipInfo
    if v.kind == "greeting" then
        if e.kind == "avail" then call(SelectAvailableQuest, e.index) else call(SelectActiveQuest, e.index) end
    elseif e.kind == "avail" then
        if e.id and gi and gi.SelectAvailableQuest then call(gi.SelectAvailableQuest, e.id)
        else call(SelectGossipAvailableQuest, e.index) end
    elseif e.kind == "active" then
        if e.id and gi and gi.SelectActiveQuest then call(gi.SelectActiveQuest, e.id)
        else call(SelectGossipActiveQuest, e.index) end
    else
        if e.id and gi and gi.SelectOption then call(gi.SelectOption, e.id)
        else call(SelectGossipOption, e.index) end
    end
end

-- Which entry Space picks: a quest that can be handed in, else the first new quest. Never a plain gossip option.
local function defaultEntry(v)
    for _, e in ipairs(v.entries) do if e.kind == "active" and e.complete then return e end end
    for _, e in ipairs(v.entries) do if e.kind == "avail" then return e end end
    for _, e in ipairs(v.entries) do if e.kind == "active" then return e end end
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
local FRAME_W = 800
local TEXT_X, TEXT_W = 168, 600
local MAX_ENTRIES, MAX_ITEMS = 10, 8
local UI = {}
M.UI = UI

local function fontPath()
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function utf8Next(s, i)   -- index of the end of the character that starts after byte i
    i = i + 1
    while true do
        local b = s:byte(i + 1)
        if b and b >= 128 and b < 192 then i = i + 1 else break end
    end
    return i
end

-- the dialogue box (built once)
function M:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "EvertallyTalkFrame", UIParent)
    self.frame = f
    f:SetSize(FRAME_W, 200)
    f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 150)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:Hide()
    Art.Panel(f, { corner = 26 })
    ns.EscClose("EvertallyTalkFrame")

    -- portrait box
    local pb = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    pb:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
    pb:SetSize(130, 168)
    pb:SetColorTexture(0, 0, 0, 0.45)
    f.portraitBox = pb
    f.fallback = f:CreateTexture(nil, "ARTWORK")
    f.fallback:SetSize(56, 56)
    f.fallback:SetPoint("CENTER", pb, "CENTER", 0, 0)
    Art.SetIcon(f.fallback, "quest")
    local model = call(CreateFrame, "PlayerModel", nil, f)
    if model then
        model:SetPoint("TOPLEFT", pb, "TOPLEFT", 2, -2)
        model:SetPoint("BOTTOMRIGHT", pb, "BOTTOMRIGHT", -2, 2)
        model:Hide()
    end
    f.model = model
    local pt = f:CreateTexture(nil, "ARTWORK", nil, 3)
    pt:SetPoint("TOPLEFT", pb, "TOPLEFT", -1, 1)
    pt:SetPoint("BOTTOMRIGHT", pb, "BOTTOMRIGHT", 1, -1)
    pt:SetColorTexture(0, 0, 0, 0)
    f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.name:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, -18)
    f.name:SetJustifyH("LEFT")
    f.quest = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.quest:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -22)
    f.quest:SetJustifyH("RIGHT")
    f.quest:SetTextColor(0.75, 0.75, 0.8)
    local rule = f:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, -44)
    rule:SetSize(TEXT_W, 1)
    rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
    f.body = f:CreateFontString(nil, "OVERLAY")
    f.body:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, -54)
    f.body:SetWidth(TEXT_W)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.body:SetTextColor(0.95, 0.93, 0.88)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", TEXT_X, 14)
    f.hint:SetTextColor(0.6, 0.6, 0.66)

    -- entries (gossip / greeting options)
    f.entryBtns = {}
    for i = 1, MAX_ENTRIES do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(TEXT_W, 22)
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(18, 18)
        b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.text:SetJustifyH("LEFT")
        b:SetScript("OnEnter", function(self) self.hl:SetColorTexture(1, 1, 1, 0.09) end)
        b:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0) end)
        b:SetScript("OnClick", function(self) if self.entry then M:Choose(self.entry) end end)
        b:Hide()
        f.entryBtns[i] = b
    end

    -- reward / required-item row
    f.shelfRule = f:CreateTexture(nil, "ARTWORK")
    f.shelfRule:SetHeight(1)
    f.shelfRule:SetColorTexture(0.7, 0.54, 0.25, 0.55)
    f.shelfRule:Hide()
    f.autoBar = f:CreateTexture(nil, "ARTWORK")
    f.autoBar:SetHeight(2)
    f.autoBar:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, -44)
    f.autoBar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
    f.autoBar:Hide()
    f.itemLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.itemMoney = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    -- XP badge: a violet pill with a star
    f.xpBadge = CreateFrame("Frame", nil, f)
    f.xpBadge:Hide()
    f.xpBadge.bg = f.xpBadge:CreateTexture(nil, "BACKGROUND")
    f.xpBadge.bg:SetAllPoints(f.xpBadge)
    f.xpBadge.bg:SetColorTexture(0.30, 0.16, 0.55, 0.85)
    f.xpBadge.edge = f.xpBadge:CreateTexture(nil, "BORDER")
    f.xpBadge.edge:SetPoint("TOPLEFT", f.xpBadge, "TOPLEFT", -1, 1)
    f.xpBadge.edge:SetPoint("BOTTOMRIGHT", f.xpBadge, "BOTTOMRIGHT", 1, -1)
    f.xpBadge.edge:SetColorTexture(0.72, 0.55, 1, 0.9)
    f.xpBadge.star = f.xpBadge:CreateTexture(nil, "OVERLAY")
    f.xpBadge.star:SetSize(18, 18)
    f.xpBadge.star:SetPoint("LEFT", f.xpBadge, "LEFT", 7, 0)
    Art.SetIcon(f.xpBadge.star, "star")
    f.xpBadge.star:SetVertexColor(0.85, 0.72, 1)
    f.xpText = f.xpBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.xpText:SetPoint("LEFT", f.xpBadge.star, "RIGHT", 5, 0)
    f.xpText:SetTextColor(1, 1, 1)
    f.itemBtns = {}
    for i = 1, MAX_ITEMS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(42, 42)
        b.rim = b:CreateTexture(nil, "BACKGROUND")
        b.rim:SetPoint("TOPLEFT", b, "TOPLEFT", -2, 2); b.rim:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, -2)
        b.rim:SetColorTexture(0.62, 0.48, 0.22, 1)
        -- rarity: a soft halo behind the icon in the item's quality colour (grey/white/green/blue/purple/orange)
        b.qglow = {}
        for gi, g in ipairs({ { 7, 0.16 }, { 4, 0.30 } }) do
            local t = b:CreateTexture(nil, "BACKGROUND")
            t:SetPoint("TOPLEFT", b, "TOPLEFT", -g[1], g[1]); t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", g[1], -g[1])
            t:SetColorTexture(1, 1, 1, g[2])
            t:SetDrawLayer("BACKGROUND", -5 + gi - 1)
            t:Hide()
            b.qglow[gi] = t
        end
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints(b)
        b.sel = b:CreateTexture(nil, "OVERLAY")
        -- the chosen reward: a bright gold frame with a soft glow around it (the others dim, see PaintItems)
        b.sel:SetPoint("TOPLEFT", b, "TOPLEFT", -4, 4)
        b.sel:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 4, -4)
        b.sel:SetColorTexture(1, 0.86, 0.36, 1)
        b.sel:SetDrawLayer("BACKGROUND", -1)
        b.sel:Hide()
        b.glow = {}
        for gi, g in ipairs({ { 8, 0.10 }, { 6, 0.18 } }) do
            local t = b:CreateTexture(nil, "BACKGROUND")
            t:SetPoint("TOPLEFT", b, "TOPLEFT", -g[1], g[1]); t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", g[1], -g[1])
            t:SetColorTexture(1, 0.82, 0.3, g[2])
            t:SetDrawLayer("BACKGROUND", -3 + gi - 1)
            t:Hide()
            b.glow[gi] = t
        end
        b.coin = b:CreateTexture(nil, "OVERLAY", nil, 7)
        b.coin:SetSize(20, 20)
        b.coin:SetPoint("TOPRIGHT", b, "TOPRIGHT", 8, 8)
        b.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        b.coin:Hide()
        b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        b:SetScript("OnEnter", function(self)
            if not self.item then return end
            W.ShowTip(self, function(tt)
                if M.view and M.view.demo then tt:AddLine(self.item.name, 1, 1, 1); return end
                tt:SetQuestItem(self.item.kind, self.item.index)
                local it = self.item
                if it.value and it.value > 0 then
                    tt:AddLine(" ")
                    tt:AddDoubleLine("|cffe8b34fSells for|r  " .. (money(it.value) or ""), "|cff9a9aa5at " .. it.via .. (it.ah > 0 and it.vendor > 0 and (", the other pays " .. (money(it.via == "auction" and it.vendor or it.ah) or "")) or "") .. "|r")
                    if it.best then tt:AddLine("|cff55ff88Sells for the most of your choices|r") end
                end
            end)
        end)
        b:SetScript("OnLeave", function() W.HideTip() end)
        b:SetScript("OnClick", function(self)
            local v = M.view
            if v and self.item and self.item.kind == "choice" and #v.choices > 1 then
                v.choice = self.item.index
                M:PaintItems()
                M:PaintHint()
            end
        end)
        b:Hide()
        f.itemBtns[i] = b
    end

    -- buttons
    f.primary = W.Button(f, "Continue", 130, function() M:Advance() end)
    f.primary:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 12)
    f.primary:SetHeight(24)
    f.secondary = W.Button(f, "Goodbye", 90, function() M:Dismiss() end)
    f.secondary:SetPoint("RIGHT", f.primary, "LEFT", -8, 0)
    f.secondary:SetHeight(24)
    f.skip = W.Button(f, "Skip >>", 74, function() M:SkipToEnd() end)
    f.skip:SetPoint("RIGHT", f.secondary, "LEFT", -8, 0)
    f.skip:SetHeight(24)
    f.skip:SetTip("Skip to the end", "Shows the last page at once, with the rewards and the Accept button, so you can read the quest and go. Tab does the same. Nothing is accepted or handed in by skipping.")
    f.infoBtn = CreateFrame("Button", nil, f)
    f.infoBtn:SetSize(22, 18)
    f.infoBtn.bg = f.infoBtn:CreateTexture(nil, "BACKGROUND")
    f.infoBtn.bg:SetAllPoints(f.infoBtn)
    f.infoBtn.bg:SetColorTexture(0, 0, 0, 0.6)
    f.infoBtn.t = f.infoBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.infoBtn.t:SetPoint("CENTER")
    f.infoBtn.t:SetText("i")
    f.infoBtn:SetPoint("BOTTOMLEFT", pb, "BOTTOMLEFT", 4, 4)
    f.infoBtn:SetScript("OnClick", function()
        M.db.npcSheet = not M.db.npcSheet
        M:RefreshSheet()
    end)
    f.infoBtn:SetScript("OnEnter", function(self) W.ShowTip(self, function(tt) tt:AddLine("NPC info sheet", 1, 0.82, 0); tt:AddLine("Show or hide the card with this NPC's level, health, services and quests.", 1, 1, 1, true) end) end)
    f.infoBtn:SetScript("OnLeave", function() W.HideTip() end)
    f.primary:SetTip("Continue", "Space also works. Click anywhere in the box to continue; right-click goes back.")

    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then M:Back() else M:Advance() end
    end)
    f:SetScript("OnUpdate", function(_, dt) M:Tick(dt) end)
    f:SetScript("OnHide", function() M:OnWindowHidden() end)

    -- keyboard: only usable if keys we don't handle can pass through (else movement keys would be swallowed)
    if f.SetPropagateKeyboardInput then
        f:EnableKeyboard(true)
        f:SetPropagateKeyboardInput(true)
        f:SetScript("OnKeyDown", function(self, key) M:OnKey(self, key) end)
        self.keyboard = true
    end
    return f
end

function M:OnKey(f, key)
    local handled = false
    local v = self.view
    if v and f:IsShown() then
        if key == "SPACE" and self.db.spaceKey then
            handled = true
            self:Advance()
        elseif key == "BACKSPACE" then
            handled = true
            self:Back()
        elseif key == "TAB" and v.page < #v.pages then
            handled = true
            self:SkipToEnd()
        elseif #key == 1 and key:match("%d") then
            local n = tonumber(key)
            local e = n and n > 0 and v.entries[n]
            if e and self:OnLastPage() then handled = true; self:Choose(e) end
        end
    end
    pcall(f.SetPropagateKeyboardInput, f, not handled)
end

---------------------------------------------------------------------
-- Showing and painting
---------------------------------------------------------------------
-- the reward shelf is shown on every page of a quest, so you see what it pays while you read
local function hasShelf(v)
    if not v then return false end
    if v.kind == "detail" or v.kind == "complete" then
        return (v.choices and #v.choices > 0) or (v.rewards and #v.rewards > 0) or (v.rewardMoney and v.rewardMoney > 0) or (v.rewardXP and v.rewardXP > 0) or false
    end
    return false
end

-- seconds a page of text needs at the chosen reading speed
local function readSeconds(text, wpm)
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local words = 0
    for _ in plain:gmatch("%S+") do words = words + 1 end
    return 1.2 + words * 60 / math.max(60, wpm or 230)
end

function M:OnLastPage()
    local v = self.view
    return v and v.page >= #v.pages
end

-- show the whole page at once (skip the typing)
function M:Reveal()
    local v = self.view
    local f = self.frame
    v.armAt = nil
    self.arming = false
    f.primary:SetAlpha(1)
    local text = v.pages[v.page] or ""
    f.body:SetFont(fontPath(), self.db.fontSize, "")
    f.body:SetSpacing(3)
    f.body:SetText(text)                         -- measure the finished page so the box does not jump while it types
    v.bodyH = max(56, floor(f.body:GetStringHeight() + 6))
    if self.db.typewriter and not v.instant then
        self.type = { text = text, bi = 0, chars = 0, acc = 0, total = #text }
        f.body:SetText("")
        self.typing = true
        self:Layout(false)
    else
        self.typing = false
        f.body:SetText(text)
        self:PageDone()
    end
end

function M:Armed()
    local v = self.view
    return not (v and v.armAt and GetTime() < v.armAt)
end

-- type the text out a few words at a time
function M:Tick(dt)
    if self.arming then
        local v = self.view
        if not v or self:Armed() then
            self.arming = false
            if v then self.frame.primary:SetAlpha(1); self:PaintHint() end
        else
            local left = v.armAt - GetTime()
            self.frame.primary:SetAlpha(0.45)
            self.frame.hint:SetText(("|cffffd24aRead on...|r  %s in %.1fs"):format(v.kind == "detail" and "Accept" or "Complete", left))
        end
    end
    local av = self.view
    if av and av.autoAt and not self.typing then
        local f = self.frame
        local left = av.autoAt - GetTime()
        if f.autoBar then
            local frac = math.max(0, math.min(1, left / (av.autoLen or 1)))
            f.autoBar:SetWidth(math.max(1, floor((f:GetWidth() - 2 * TEXT_X) * frac)))
            f.autoBar:Show()
        end
        -- while the mouse is on a reward icon you are looking at its tooltip or comparing it with your gear: hold the page
        local onReward
        for _, b in ipairs(f.itemBtns or {}) do
            if b:IsShown() and b.IsMouseOver and b:IsMouseOver() then onReward = true; break end
        end
        if onReward and left <= 0 then
            av.autoAt = GetTime() + 0.5
        elseif left <= 0 and not (f.IsMouseOver and f:IsMouseOver() and IsMouseButtonDown and IsMouseButtonDown("LeftButton")) then
            av.autoAt = nil
            self:Advance()
            return
        end
    elseif self.frame.autoBar then self.frame.autoBar:Hide() end
    if not self.typing then return end
    local t = self.type
    t.acc = t.acc + dt * max(10, self.db.speed or 70)
    local want = floor(t.acc)
    while t.chars < want and t.bi < t.total do
        t.bi = utf8Next(t.text, t.bi)
        t.chars = t.chars + 1
    end
    self.frame.body:SetText(t.text:sub(1, t.bi))
    if t.bi >= t.total then self.typing = false; self:PageDone() end
end

function M:FinishTyping()
    if not self.typing then return false end
    self.typing = false
    self.frame.body:SetText(self.type.text)
    self:PageDone()
    return true
end

-- The page is fully visible: reveal what belongs under it (options / rewards) and the right hint.
function M:PageDone()
    local v, f = self.view, self.frame
    if not v then return end
    if self:OnLastPage() and (v.kind == "detail" or v.kind == "complete") and (self.db.acceptDelay or 0) > 0 then
        v.armAt = GetTime() + self.db.acceptDelay      -- time to read the objective and rewards before Space can accept
        v.armFirst = v.armAt
        self.arming = true
    end
    -- auto-continue: only to a next page, never to Accept / Complete
    v.autoAt, v.autoLen = nil, nil
    if self.db.autoAdvance and v.page < #v.pages and not v.demo then
        v.autoLen = readSeconds(v.pages[v.page] or "", self.db.autoWpm)
        v.autoAt = GetTime() + v.autoLen
    end
    self:Layout(true)
    self:PaintHint()
end

local QCOL = { [0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.55, 1 }, { 0.78, 0.28, 1 }, { 1, 0.5, 0 }, { 0.9, 0.8, 0.5 }, { 0, 0.8, 1 } }
function M.PaintRarity(b, it)
    local q = it.quality
    if q == nil and it.kind and GetQuestItemLink then
        local okL, link = pcall(GetQuestItemLink, it.kind, it.index)
        if okL and link then
            local okI, _, _, rq = pcall(function() return C_Item.GetItemInfo(link) end)
            if okI then q = rq end
        end
    end
    local c = QCOL[tonumber(q) or 1] or QCOL[1]
    -- plain white and grey items get just the tinted rim; green and better also get the halo
    b.rim:SetColorTexture(c[1], c[2], c[3], 1)
    local glow = (tonumber(q) or 1) >= 2
    for gi, t in ipairs(b.qglow or {}) do
        t:SetColorTexture(c[1], c[2], c[3], gi == 1 and 0.18 or 0.34)
        t:SetShown(glow)
    end
end

function M:PaintItems()
    local v, f = self.view, self.frame
    -- the reward buttons are NOT hidden and shown again on every page: hiding one under your mouse closes its tooltip and the
    -- Shift gear comparison with it. Buttons stay up while they are still needed; only the unused ones are hidden (below).
    local function hideFrom(n) for i = n, #f.itemBtns do f.itemBtns[i]:Hide() end end
    f.itemLabel:SetText("")
    f.itemMoney:SetText("")
    f.xpBadge:Hide()
    if f.shelfRule then f.shelfRule:Hide() end
    if not v or not (self:OnLastPage() or hasShelf(v)) then hideFrom(1) return end
    local list, label = {}, nil
    if v.kind == "progress" then
        list = v.required or {}
        label = (#list > 0) and "Needs:" or nil
    elseif v.kind == "detail" or v.kind == "complete" then
        local choices = v.choices or {}
        local rewards = v.rewards or {}
        if #choices > 0 then
            for _, it in ipairs(choices) do list[#list + 1] = it end
            label = (#choices > 1) and "Choose a reward:" or "Reward:"
        end
        for _, it in ipairs(rewards) do list[#list + 1] = it end
        if #choices == 0 and #rewards > 0 then label = "Rewards:" end
    end
    if not label and v.kind ~= "progress" and (((v.rewardXP or 0) > 0) or ((v.rewardMoney or 0) > 0)) then label = "Rewards:" end
    local x = TEXT_X
    local y = -(54 + (v.bodyH or 70) + 8)
    local fs = self.db.fontSize
    f.itemLabel:SetFont(fontPath(), fs + 1, "")
    f.itemLabel:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.itemMoney:SetFont(fontPath(), fs + 1, "")
    if label then
        f.itemLabel:ClearAllPoints()
        f.itemLabel:SetPoint("TOPLEFT", f, "TOPLEFT", x, y - 13)
        f.itemLabel:SetText(label)
        x = x + f.itemLabel:GetStringWidth() + 10
    end
    -- the choice that sells for the most gets a gold coin (only when there is a real choice to make)
    local bestIt
    for _, it in ipairs(list) do it.best = nil end
    if v.choices and #v.choices > 1 then
        local top, tie = 0, false
        for _, it in ipairs(v.choices) do
            local val = it.value or 0
            if val > top then top, bestIt, tie = val, it, false elseif val == top and val > 0 then tie = true end
        end
        if tie then bestIt = nil end
        if bestIt then bestIt.best = true end
    end
    for i, it in ipairs(list) do
        local b = f.itemBtns[i]
        if not b then break end
        b.item = it
        b.coin:SetShown(it.best and true or false)
        b.icon:SetTexture(it.tex)
        M.PaintRarity(b, it)
        b.count:SetText((it.count and it.count > 1) and it.count or "")
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        local picked = it.kind == "choice" and v.choice == it.index and #v.choices > 1
        b.sel:SetShown(picked)
        for _, t in ipairs(b.glow or {}) do t:SetShown(picked) end
        -- once a reward is chosen the other choices fade a little, so the pick stands out
        local fade = it.kind == "choice" and v.choice and #v.choices > 1 and not picked
        b.icon:SetAlpha(fade and 0.45 or 1)
        if b.SetFrameLevel and f.GetFrameLevel then b:SetFrameLevel(f:GetFrameLevel() + (picked and 4 or 2)) end
        b:Show()
        x = x + 48
    end
    hideFrom(#list + 1)
    local m = (v.kind == "progress") and money(v.needMoney) or money(v.rewardMoney)
    local bits = {}
    if m then bits[#bits + 1] = "|cffe8b34f" .. ((v.kind == "progress") and "Gold needed:" or "Gold:") .. "|r  " .. m end
    -- experience gets its own violet badge with a star
    local showXP = v.rewardXP and v.rewardXP > 0 and v.kind ~= "progress"
    f.xpBadge:Hide()
    if showXP then
        -- no pill: the star, then the amount in the game's own text style (warm white, thousands separated) and a small XP
        f.xpBadge.bg:SetColorTexture(0, 0, 0, 0); f.xpBadge.edge:SetColorTexture(0, 0, 0, 0)
        f.xpBadge.star:ClearAllPoints(); f.xpBadge.star:SetPoint("LEFT", f.xpBadge, "LEFT", 0, 0)
        f.xpBadge.star:Hide()
        f.xpText:ClearAllPoints(); f.xpText:SetPoint("LEFT", f.xpBadge, "LEFT", 0, 0)
        f.xpText:SetFont(fontPath(), fs + 3, "")
        f.xpText:SetShadowColor(0, 0, 0, 1); f.xpText:SetShadowOffset(1, -1)
        local num = tostring(floor(v.rewardXP)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        f.xpText:SetText("|cfffff1c8" .. num .. "|r |cffb89cffXP|r")
        local w = f.xpText:GetStringWidth() + 6
        f.xpBadge:SetSize(w, 26)
        f.xpBadge:ClearAllPoints()
        f.xpBadge:SetPoint("TOPLEFT", f, "TOPLEFT", x + 10, y - 8)
        f.xpBadge:Show()
        x = x + w + 10
    end
    if #bits > 0 then
        f.itemMoney:ClearAllPoints()
        f.itemMoney:SetPoint("TOPLEFT", f, "TOPLEFT", x + 10, y - 13)
        f.itemMoney:SetText(table.concat(bits, "     "))
    end
    if f.shelfRule then
        f.shelfRule:ClearAllPoints()
        f.shelfRule:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, y + 5)
        f.shelfRule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, y + 5)
        f.shelfRule:Show()
    end
end

local ENTRY_ICON = { avail = "quest", active = "log", option = "dot" }

-- the game's own conversation pictures (the same ones Blizzard's window uses), so options look familiar
local GOSSIP = "Interface\\GossipFrame\\"
local BY_TYPE = { gossip = "GossipGossipIcon", vendor = "VendorGossipIcon", binder = "BinderGossipIcon", trainer = "TrainerGossipIcon",
    taxi = "TaxiGossipIcon", banker = "BankerGossipIcon", battlemaster = "BattleMasterGossipIcon", tabard = "TabardGossipIcon",
    petition = "PetitionGossipIcon", healer = "HealerGossipIcon", stablemaster = "VendorGossipIcon", auctioneer = "VendorGossipIcon", unlearn = "UnlearnGossipIcon" }
local BY_WORDS = {
    { "repair", "VendorGossipIcon" }, { "browse", "VendorGossipIcon" }, { "goods", "VendorGossipIcon" }, { "wares", "VendorGossipIcon" },
    { "buy", "VendorGossipIcon" }, { "supplies", "VendorGossipIcon" }, { "your home", "BinderGossipIcon" }, { "train", "TrainerGossipIcon" },
    { "flight", "TaxiGossipIcon" }, { "fly", "TaxiGossipIcon" }, { "bank", "BankerGossipIcon" }, { "battle", "BattleMasterGossipIcon" },
    { "tabard", "TabardGossipIcon" }, { "petition", "PetitionGossipIcon" }, { "heal", "HealerGossipIcon" },
}
-- texture for a conversation option: the game's own option icon when it gives one, else by its type, else by its wording
-- does the NPC you are talking to repair gear? (from QuestieDB's NPC flags: 16384 = repair; or the NPC says so in what they tell you)
local repairCache = {}
-- find the NPC again when the game lost it
local function repairNpc()
    local ok, guid = pcall(function() return UnitGUID and UnitGUID("npc") end)
    if not ok or type(guid) ~= "string" then return false end
    if repairCache[guid] ~= nil then return repairCache[guid] end
    local id = tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
    local res = false
    pcall(function()
        local lib = _G.LibQuestieDB
        local fl = id and lib and lib.Npc and lib.Npc.Get(id, "npcFlags")
        if type(fl) == "number" then res = math.floor(fl / 16384) % 2 == 1 end
    end)
    repairCache[guid] = res
    return res
end

local function isVendorOption(e)
    if e.gtype and tostring(e.gtype):lower() == "vendor" then return true end
    local low = (e.text or ""):lower()
    for _, w in ipairs({ "browse", "goods", "wares", "buy", "supplies", "repair" }) do if low:find(w, 1, true) then return true end end
    return false
end

-- the icon for a dialogue option
function M.OptionTexture(e)
    local said = false
    local vw = M.view
    if vw and vw.pages then for _, pg in ipairs(vw.pages) do if tostring(pg):lower():find("repair", 1, true) then said = true; break end end end
    if isVendorOption(e) and (said or repairNpc()) then return "Interface\\Icons\\INV_Hammer_20" end      -- a vendor who also repairs: show the repair hammer
    if e.icon and (type(e.icon) == "number" and e.icon > 0 or type(e.icon) == "string") then return e.icon end
    if e.gtype and BY_TYPE[tostring(e.gtype):lower()] then return GOSSIP .. BY_TYPE[tostring(e.gtype):lower()] end
    local low = (e.text or ""):lower()
    for _, w in ipairs(BY_WORDS) do if low:find(w[1], 1, true) then return GOSSIP .. w[2] end end
    return GOSSIP .. "GossipGossipIcon"
end

function M:PaintEntries(show)
    local v, f = self.view, self.frame
    for _, b in ipairs(f.entryBtns) do b:Hide() end
    if not show then return 0 end
    local y0 = -(54 + (v.bodyH or 70) + 6)
    local n = 0
    for i, e in ipairs(v.entries) do
        local b = f.entryBtns[i]
        if not b then break end
        b.entry = e
        local icon = ENTRY_ICON[e.kind]
        if e.kind == "active" and e.complete then icon = "turnin" end
        if e.kind == "option" then
            b.icon:SetTexture(M.OptionTexture(e)); b.icon:SetTexCoord(0, 1, 0, 1)
            if b.icon:GetTexture() == nil then Art.SetIcon(b.icon, "dot") end
        elseif e.kind == "active" and not e.complete then
            -- a quest you hold but cannot hand in yet: the game's own grey question mark, as Blizzard's window shows it
            b.icon:SetTexture("Interface\\GossipFrame\\IncompleteQuestIcon"); b.icon:SetTexCoord(0, 1, 0, 1)
            if b.icon:GetTexture() == nil then Art.SetIcon(b.icon, icon) end
        else
            Art.SetIcon(b.icon, icon)
        end
        local col = "|cffffffff"
        if e.kind == "avail" then col = "|cffffd24a" elseif e.kind == "active" then col = e.complete and "|cff6fe07a" or "|cffa8a8b0" end
        b.text:SetText(("|cff9a9aa5%d.|r %s%s|r"):format(i, col, e.text))
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", TEXT_X, y0 - (i - 1) * 24)
        b:Show()
        n = n + 1
    end
    return n
end

-- Size the box for this page. show=false reserves the room but keeps options / rewards hidden (still typing).
function M:Layout(show)
    local v, f = self.view, self.frame
    local last = self:OnLastPage()
    local bodyH = v.bodyH or 56
    local nEntries = (last and #v.entries or 0)
    local extra = 0
    if nEntries > 0 then extra = 8 + nEntries * 24
    elseif hasShelf(v) or (last and ((v.choices and #v.choices > 0) or (v.rewards and #v.rewards > 0) or (v.required and #v.required > 0))) then extra = 62
    end
    local h = 54 + bodyH + extra + 44
    f:SetHeight(max(190, h))
    self:PaintEntries(show and nEntries > 0)
    if show then
        self:PaintItems()
    elseif hasShelf(v) then
        self:PaintItems()                       -- rewards stay on screen while the text types
    else
        for _, b in ipairs(f.itemBtns) do b:Hide() end
        f.itemLabel:SetText(""); f.itemMoney:SetText("")
        if f.shelfRule then f.shelfRule:Hide() end
    end
end

function M:PaintHint()
    local v, f = self.view, self.frame
    if not v then return end
    local last = self:OnLastPage()
    local key = self.db.spaceKey and "Space" or "Click"
    local primary, hint = "Continue", ""
    local page = (#v.pages > 1) and ("  (%d/%d)"):format(v.page, #v.pages) or ""
    if not last then
        hint = ("[%s] Continue%s"):format(key, page)
        if v.page > 1 then hint = hint .. "   [Backspace] Back" end
    elseif v.kind == "detail" then
        primary = "Accept"
        hint = ("[%s] Accept quest   [Esc] Decline"):format(key)
    elseif v.kind == "progress" then
        if v.completable then primary = "Continue"; hint = ("[%s] Continue"):format(key)
        else
            primary = "Goodbye"
            -- say what is missing: "You have 20 of 60 Silk Cloth"
            local short = {}
            for _, it in ipairs(v.required or {}) do
                if it.id and _G.GetItemCount and (it.count or 0) > 0 then
                    local okC, have = pcall(_G.GetItemCount, it.id)
                    have = okC and tonumber(have) or nil
                    if have and have < it.count then short[#short + 1] = ("|cffff8060%d of %d|r %s"):format(have, it.count, it.name or "") end
                end
            end
            hint = #short > 0 and ("You have " .. table.concat(short, ", ") .. ".   [Esc] Goodbye") or "Not finished yet.   [Esc] Goodbye"
        end
    elseif v.kind == "complete" then
        primary = "Complete Quest"
        if #v.choices > 1 and not v.choice then
            hint = "|cffffd24aChoose a reward|r, then [" .. key .. "] Complete Quest"
        else
            hint = ("[%s] Complete Quest   [Esc] Not now"):format(key)
        end
    else
        local d = defaultEntry(v)
        if #v.entries > 0 then
            hint = "[1-" .. #v.entries .. "] Choose" .. (d and ("   [" .. key .. "] " .. (d.kind == "avail" and "First quest" or "Hand in")) or "") .. "   [Esc] Goodbye"
        else
            hint = "[Esc] Goodbye"
        end
        primary = nil
    end
    if not last and v.kind ~= "gossip" and v.kind ~= "greeting" then primary = "Continue" end
    if not last and (v.kind == "gossip" or v.kind == "greeting") then primary = "Continue" end
    if primary then f.primary:SetLabel(primary); f.primary:Show() else f.primary:Hide() end
    f.skip:SetShown(not last)
    f.secondary:SetLabel((v.kind == "detail" and last) and "Decline" or "Goodbye")
    -- a not-finished quest already has Goodbye as its main button; a second one would be a duplicate
    f.secondary:SetShown(not (v.kind == "progress" and not v.completable and last))
    if not self:Armed() then return end
    f.primary:SetAlpha(1)
    f.hint:SetText(hint)
end

-- show a dialogue view in the box
function M:Present(view)
    local f = self:Frame()
    self.view = view
    self.hideToken = (self.hideToken or 0) + 1
    f.name:SetText(view.npc ~= "" and view.npc or "…")
    f.quest:SetText(view.titleText or "")
    -- portrait
    local usedModel = false
    if self.db.portrait and f.model and not view.demo then
        local ok = pcall(function()
            f.model:SetUnit("npc")
            if f.model.SetPortraitZoom then f.model:SetPortraitZoom(0.85) end
            if f.model.SetCamera then f.model:SetCamera(0) end
        end)
        usedModel = ok
    end
    if f.model then f.model:SetShown(usedModel) end
    f.fallback:SetShown(not usedModel)
    local icon = (view.kind == "detail" and "quest") or (view.kind == "complete" and "turnin") or (view.kind == "progress" and "log") or "quest"
    Art.SetIcon(f.fallback, icon)
    f.portraitBox:SetShown(self.db.portrait)
    if not f:IsShown() then f:Show() end
    self:Suppress(true)
    -- clear row leftovers, then start the first page
    for _, b in ipairs(f.entryBtns) do b:Hide() end
    for _, b in ipairs(f.itemBtns) do b:Hide() end
    f.itemLabel:SetText(""); f.itemMoney:SetText("")
    self:Reveal()
    self:PaintHint()
    self:RefreshSheet()
end

function M:ShowNew(kind)
    self.seen[kind] = (self.seen[kind] or 0) + 1
    if InCombatLockdown and InCombatLockdown() and not self.db.combatOk then return end
    local ok, view = pcall(makeView, kind)
    if not ok then ns:Error("talk:view", view); return end
    self:Present(view)
end

---------------------------------------------------------------------
-- Input actions
---------------------------------------------------------------------
function M:Advance()
    local v = self.view
    if not v then return end
    if self:FinishTyping() then return end
    if v.page < #v.pages then
        v.page = v.page + 1
        self:Reveal()
        self:PaintHint()
        return
    end
    -- last page, fully shown
    if not self:Armed() then
        -- a press inside the pause is a skip attempt: it pushes the accept back a little until the player stops pressing
        v.armAt = min(v.armAt + 0.1, GetTime() + 0.3, (v.armFirst or v.armAt) + 2)
        return
    end
    if v.kind == "detail" then
        if v.demo then ns:Print("Talk demo: would accept the quest."); self:HideWindow(true); return end
        call(AcceptQuest)
        self:HideWindow(true)
    elseif v.kind == "progress" then
        if v.demo then ns:Print("Talk demo: would continue."); return end
        if v.completable then call(CompleteQuest) else self:Dismiss() end
    elseif v.kind == "complete" then
        local choice
        if #v.choices > 1 then
            if not v.choice then self:PaintHint(); return end   -- never pick a reward for the player
            choice = v.choice
        elseif #v.choices == 1 then choice = 1 else choice = 0 end
        if v.demo then ns:Print("Talk demo: would complete the quest and take reward " .. tostring(choice) .. "."); self:HideWindow(true); return end
        call(GetQuestReward, choice)
        self:HideWindow(true)
    else
        local e = defaultEntry(v)
        if e then self:Choose(e) end
    end
end

function M:Choose(e)
    local v = self.view
    if not v then return end
    selectEntry(v, e)
end

-- jump to the last page at once: rewards, objective and Accept are in view. Never accepts anything itself.
function M:SkipToEnd()
    local v = self.view
    if not v or v.page >= #v.pages then return end
    self.typing = false
    v.autoAt = nil
    v.page = #v.pages
    v.instant = true
    self:Reveal()
    v.instant = nil
    self:PaintHint()
end

function M:RefreshSheet()
    local S = ns.NpcSheet
    local f = self.frame
    if not S then return end
    if self.db.npcSheet and f and f:IsShown() and self.view and not self.view.demo then
        local ok, err = pcall(S.Show, S, f, { name = self.view.npc ~= "" and self.view.npc or nil })
        S.lastError = (not ok) and tostring(err) or nil
    elseif S.frame and (not S.frame.anchor or S.frame.anchor == f) then
        S:Hide()
    end
end

-- go back to the previous page
function M:Back()
    local v = self.view
    if not v or v.page <= 1 then return end
    self.typing = false
    v.page = v.page - 1
    v.instant = true
    self:Reveal()
    v.instant = nil
    self:PaintHint()
end

function M:Dismiss()
    if self.frame and self.frame:IsShown() then self.frame:Hide() end
end

function M:HideWindow(silent)
    local f = self.frame
    if not f or not f:IsShown() then self.view = nil; return end
    self.silent = silent
    f:Hide()
    self.silent = nil
end

function M:OnWindowHidden()
    local v = self.view
    self.typing = false
    if v and not self.silent then closeGame(v) end
    self.view = nil
    local S = ns.NpcSheet
    if S and S.frame and S.frame.anchor == self.frame then S:Hide() end
    self:ScheduleRestore()
end

---------------------------------------------------------------------
-- Blizzard windows: keep them out of sight while ours is up
---------------------------------------------------------------------
local BLIZZ = { "QuestFrame", "GossipFrame" }

-- hide or show Blizzard's own quest and gossip windows
function M:Suppress(on)
    for _, name in ipairs(BLIZZ) do
        local bf = _G[name]
        if bf and bf.SetAlpha then
            if on and self.db.hideDefault then
                if not bf.etSaved then bf.etSaved = { scale = bf:GetScale() or 1 } end
                bf:SetAlpha(0)
                if bf.SetScale then bf:SetScale(0.001) end
            elseif bf.etSaved then
                bf:SetAlpha(1)
                if bf.SetScale then bf:SetScale(bf.etSaved.scale or 1) end
                bf.etSaved = nil
            end
        end
    end
end

function M:ScheduleRestore()
    self.restoreToken = (self.restoreToken or 0) + 1
    local t = self.restoreToken
    local function go()
        if t == self.restoreToken and not (self.frame and self.frame:IsShown()) then self:Suppress(false) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, go) else go() end
end

local hookedBlizz = setmetatable({}, { __mode = "k" })     -- our own record: never write fields onto the game's frames
-- hook Blizzard's quest and gossip windows once
function M:HookBlizzard()
    for _, name in ipairs(BLIZZ) do
        local bf = _G[name]
        if bf and bf.HookScript and not hookedBlizz[bf] then
            hookedBlizz[bf] = true
            bf:HookScript("OnShow", function()
                if M.enabled and M.frame and M.frame:IsShown() then M:Suppress(true) end
            end)
        end
    end
end

---------------------------------------------------------------------
-- Events
---------------------------------------------------------------------
local VIEW_EVENTS = {
    GOSSIP_SHOW = "gossip", QUEST_GREETING = "greeting", QUEST_DETAIL = "detail",
    QUEST_PROGRESS = "progress", QUEST_COMPLETE = "complete",
}
local CLOSE_EVENTS = { "GOSSIP_CLOSED", "QUEST_FINISHED" }
local OTHER_WINDOWS = { "MERCHANT_SHOW", "TRAINER_SHOW", "TAXIMAP_OPENED", "BANKFRAME_OPENED", "AUCTION_HOUSE_SHOW", "MAIL_SHOW", "TRADE_SHOW" }

function M:OnView(event) self:ShowNew(VIEW_EVENTS[event]) end

function M:OnClosed(event)
    self.seen[event] = (self.seen[event] or 0) + 1
    if not (self.frame and self.frame:IsShown()) then return end
    -- the game closes one dialogue just before opening the next (quest from gossip): wait a moment
    self.hideToken = (self.hideToken or 0) + 1
    local t = self.hideToken
    local function go() if t == self.hideToken then self:HideWindow(true) end end
    if C_Timer and C_Timer.After then C_Timer.After(0.1, go) else go() end
end

function M:OnOtherWindow(event)
    self.seen[event] = (self.seen[event] or 0) + 1
    self:HideWindow(true)
end

function M:OnEnable()
    -- older defaults were a long wait; now just a short pause and quicker text (only changes values still at the old defaults)
    if self.db and (self.db.acceptDelay == 1.5 or self.db.acceptDelay == 0.4) then self.db.acceptDelay = 0.15 end
    if self.db and self.db.speed == 70 then self.db.speed = 140 end
    for event in pairs(VIEW_EVENTS) do self:RegisterEvent(event, "OnView") end
    for _, e in ipairs(CLOSE_EVENTS) do self:RegisterEvent(e, "OnClosed") end
    for _, e in ipairs(OTHER_WINDOWS) do self:RegisterEvent(e, "OnOtherWindow") end
    self:Frame()
    self:HookBlizzard()
end

function M:OnDisable()
    self:HideWindow(true)
    self:Suppress(false)
end

---------------------------------------------------------------------
-- /et talk  (report)  and  /et talk demo
---------------------------------------------------------------------
local function yn(v) return v and "|cff6fe07ayes|r" or "|cffff6060NO|r" end

-- the Talk report: which dialogue functions this client has
function M:Probe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("|cffe8b34fTalk: what this client has|r")
    add(("windows: QuestFrame %s, GossipFrame %s, PlayerModel %s, keyboard capture %s"):format(
        yn(_G.QuestFrame), yn(_G.GossipFrame), yn(self.frame and self.frame.model),
        yn(self.keyboard)))
    local gi = C_GossipInfo
    local gnames = { "GetText", "GetOptions", "GetAvailableQuests", "GetActiveQuests", "SelectOption", "SelectAvailableQuest", "SelectActiveQuest", "CloseGossip" }
    local miss = {}
    for _, n in ipairs(gnames) do if not (gi and gi[n]) then miss[#miss + 1] = n end end
    add("C_GossipInfo: " .. (gi and (#miss == 0 and "all present" or ("missing " .. table.concat(miss, ", "))) or "|cffff6060absent|r"))
    local qnames = { "AcceptQuest", "CompleteQuest", "GetQuestReward", "CloseQuest", "GetTitleText", "GetQuestText", "GetObjectiveText",
        "GetProgressText", "GetRewardText", "GetGreetingText", "IsQuestCompletable", "GetNumQuestChoices", "GetNumQuestRewards",
        "GetQuestItemInfo", "GetRewardMoney", "GetNumActiveQuests", "GetNumAvailableQuests", "GetActiveTitle", "GetAvailableTitle",
        "SelectActiveQuest", "SelectAvailableQuest" }
    miss = {}
    for _, n in ipairs(qnames) do if type(_G[n]) ~= "function" then miss[#miss + 1] = n end end
    add("quest calls: " .. (#miss == 0 and "all present" or ("missing " .. table.concat(miss, ", "))))
    local legacy = { "GetGossipText", "GetNumGossipOptions", "GetGossipOptions", "SelectGossipOption", "GetGossipAvailableQuests", "GetGossipActiveQuests" }
    local have = {}
    for _, n in ipairs(legacy) do if type(_G[n]) == "function" then have[#have + 1] = n end end
    add("legacy gossip calls: " .. (#have > 0 and (#have .. " of " .. #legacy .. " present") or "none"))
    local seen = {}
    for e, n in pairs(self.seen) do seen[#seen + 1] = e .. " x" .. n end
    table.sort(seen)
    add("events seen so far: " .. (#seen > 0 and table.concat(seen, ", ") or "none yet (talk to an NPC, then run this again)"))
    local S = ns.NpcSheet
    if S then
        local d = S.Info("npc", { merchant = type(_G.GetMerchantNumItems) == "function" and (call(GetMerchantNumItems) or 0) > 0 })
        add(("NPC sheet (talk to an NPC first): npc id %s, name '%s', sub '%s', level line '%s'"):format(tostring(d.id), d.name or "", tostring(d.sub), d.levelLine or ""))
        for _, r in ipairs(d.rows) do
            local ok, line = pcall(function() return "   " .. tostring(r[1]) .. ": " .. r[2] end)
            add(ok and line or ("   " .. tostring(r[1]) .. ": (hidden by the game)"))
        end
        local names = {}
        for _, n in ipairs({ "UnitHealthMax", "UnitPowerMax", "UnitAttackPower", "UnitArmor", "UnitClassification", "UnitCreatureType", "UnitReaction", "UnitGUID" }) do
            if type(_G[n]) ~= "function" then names[#names + 1] = n end
        end
        add("NPC sheet calls missing: " .. (#names > 0 and table.concat(names, ", ") or "none"))
        add("   last sheet error: " .. tostring(S.lastError))
        add(("   secret values returned: %s"):format(tostring(d.secret)))
        add(("   unit used: %s; UnitName npc=%s target=%s; UnitExists npc=%s"):format(tostring(d.unit), tostring(call(UnitName, "npc")), tostring(call(UnitName, "target")), tostring(call(UnitExists, "npc"))))
        add(("   raw on npc: AP %s, armor %s, spell dmg %s"):format(tostring(call(UnitAttackPower, "npc")), tostring(call(UnitArmor, "npc")), tostring(call(GetSpellBonusDamage, 2))))
    end
    add("/et talk demo previews the dialogue box without an NPC.")
    return lines
end

-- /et talk commands
function M:Command(arg)
    if arg == "demo" then
        if not self.enabled then ns:Print("Talk is switched off (settings > Modules)."); return end
        local v = {
            kind = "complete", npc = "Tal the Wise", titleText = "A Test of Patience", page = 1, demo = true, entries = {},
            pages = M.Paginate("You have done well, traveler. The fields are quiet again and the herds are safe because of you. Few would have walked so far for so little. Take this, with my thanks, and do not forget the road that brought you here."),
            choices = {
                { kind = "choice", index = 1, name = "Sturdy Cloak", tex = Art.tex("icons"), count = 1 },
                { kind = "choice", index = 2, name = "Worn Staff", tex = Art.tex("icons"), count = 1 },
            },
            rewards = {}, rewardMoney = 12500,
        }
        self:Present(v)
        return
    end
    for _, l in ipairs(self:Probe()) do print(l) end
end
