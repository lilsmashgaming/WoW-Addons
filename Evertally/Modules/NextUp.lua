-- Quest Compass: the quest tracker that tells you what to do first.
--   * replaces Blizzard's quest tracker (option) with a ranked list: turn-ins, objectives, pick-ups
--   * ranked from where you stand, and re-ranked as you move
--   * a pace slider (Relaxed .. Speedrun) changes how travel is weighed and how much low-value work is hidden
--   * an XP runway check makes sure the quests left in your level range can still carry you to 60,
--     so Speedrun never throws away XP you will need later
-- Data: your quest log, QuestieDB (quest, NPC and object locations) and the Zone Guide travel estimates.
-- Quest XP for quests you have not accepted yet is an estimate (marked "~") that learns from the quests you do accept.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local Art = ns.Art
local W = ns.Widgets
local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

local M = ns:NewModule("nextup", "Quest Compass", {
    short = "Next",
    alias = { "next", "nextup", "tracker", "up" },
    noSession = true,
    defaults = {
        show = false,             -- off until the player turns it on (Zone Guide or the minimap menu)
        hideBlizzard = true,      -- hide Blizzard's quest tracker while this is on
        mapAreas = true,          -- coloured circles on the world map over where your listed quests' targets are
        pace = 60,                -- 0 = Relaxed, 100 = Speedrun
        rows = 10,
        hideGroup = true,         -- hide group and dungeon quests while you level solo
        showHidden = false,       -- show the quests you told it not to remind you about
        locked = false,
        scale = 1,
        runwayGuard = true,       -- keep worthwhile quests visible when XP is running thin
        simple = true,            -- clean list: no pace slider, no XP bar, only this zone's tasks, other zones summed up
        steady = true,            -- keep the list order until you accept/hand in a quest, level or change zone
        followGuide = true,       -- "where next" follows the Level route
        mountGoal = 100,          -- gold for the level-40 riding skill + first mount (0 = no mount fund line)
        skip = {},                -- reminders you dismissed
        trainedLevel = 1,         -- level at your last trainer visit
        learned = {},             -- quest id -> XP seen in the log
        byLevel = {},             -- quest level -> { sum, n } of XP seen
    },
    options = {
        { type = "check", key = "show", label = "Show the Quest Compass list" },
        { type = "check", key = "hideBlizzard", label = "Hide Blizzard's quest tracker" },
        { type = "check", key = "mapAreas", label = "Show coloured circles on the world map for my quest list" },
        { type = "slider", key = "mountGoal", label = "Mount fund goal in gold (0 = off)", min = 0, max = 500, step = 10 },
        { type = "slider", key = "pace", label = "Pace (0 relaxed .. 100 speedrun)", min = 0, max = 100, step = 5 },
        { type = "slider", key = "rows", label = "Rows shown", min = 3, max = 20, step = 1 },
        { type = "cycle", key = "groupMode", label = "Group and dungeon quests", choices = { { "tag", "Show, with a tag" }, { "fading", "Only when about to fade" }, { "hide", "Hide" } } },
        { type = "check", key = "showHidden", label = "Show quests I hid" },
        { type = "slider", key = "scale", label = "Size (or drag the corner grip)", min = 0.7, max = 1.8, step = 0.05 },
        { type = "check", key = "locked", label = "Lock position (drag the title to move it)" },
        { type = "check", key = "simple", label = "Simple list (only this zone's tasks; hides the pace slider and XP bar)" },
        { type = "check", key = "steady", label = "Keep the list order steady (only reorder when I accept or hand in a quest, level up or change zone)" },
        { type = "check", key = "followGuide", label = "Where to go next follows the Level route (the classic guide order)" },
        { type = "check", key = "runwayGuard", label = "Keep worthwhile quests listed when XP runs thin" },
    },
})
ns.NextUp = M

local GOLD = { 0.91, 0.70, 0.31 }
local WHITE = "Interface\\Buttons\\WHITE8X8"
local PANEL_W = 330
local ROW_H = 38
local MAX_ROWS = 20

-- XP needed to go from level n to n+1 (WoW Forever keeps the Classic curve; table from the Warcraft Tavern XP guide)
local XP_TO_NEXT = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
    17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600,
    62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100,
    141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
M.XP_TO_NEXT = XP_TO_NEXT

-- How each class levels, from the leveling guides (see the project research notes). aoe: how well it farms packs of mobs
-- (kill-N quests with many spawns go faster). solo: how well it handles elite/"group" quests alone (0 weak .. 1 strong).
-- ks: share of XP that comes from kills while questing.
M.CLASS = {
    MAGE = { aoe = 1.0, solo = 0.4, ks = 0.55 }, WARLOCK = { aoe = 0.5, solo = 0.6, ks = 0.5 }, HUNTER = { aoe = 0.3, solo = 0.6, ks = 0.5 },
    PALADIN = { aoe = 0.5, solo = 0.5, ks = 0.45 }, DRUID = { aoe = 0.3, solo = 0.6, ks = 0.45 }, PRIEST = { aoe = 0.2, solo = 0.4, ks = 0.45 },
    SHAMAN = { aoe = 0.3, solo = 0.5, ks = 0.45 }, ROGUE = { aoe = 0.1, solo = 0.5, ks = 0.4 }, WARRIOR = { aoe = 0.2, solo = 0.4, ks = 0.4 },
}
function M:ClassInfo()
    if not self.classInfo then
        local _, token = UnitClass("player")
        self.classInfo = M.CLASS[token or ""] or { aoe = 0.3, solo = 0.5, ks = 0.45 }
    end
    return self.classInfo
end
M.KILL_SHARE = 0.45      -- assumed share of leveling XP that comes from kills while questing (adjust once measured)

local function Z() return ns.Zones end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

---------------------------------------------------------------------
-- Quest item buttons: like the game's own tracker, a quest that has a usable item (a "Use:" item the quest gave you) gets a button
-- next to its row. The button is a secure button: the game itself uses the item when you click, Evertally never does.
---------------------------------------------------------------------
-- How many of an item you carry. The quest database's item number does not always match the one the game uses for the same
-- item, so when the number finds nothing, look for the item by name in your bags. Returns count, and a link to the real item.
local bagNames, bagNamesAt
local bagIndexDebug
local function bagIndex()
    local now = GetTime and GetTime() or 0
    if bagNames and bagNamesAt and now - bagNamesAt < 1 then return bagNames end
    local t = {}
    local C = _G.C_Container
    if C and C.GetContainerItemInfo then
        for bag = 0, 4 do
            local slots = C.GetContainerNumSlots and call(C.GetContainerNumSlots, bag) or 0
            for slot = 1, (type(slots) == "number" and slots or 0) do
                local ci = call(C.GetContainerItemInfo, bag, slot)
                if type(ci) == "table" and type(ci.hyperlink) == "string" and not (_G.issecretvalue and issecretvalue(ci.hyperlink)) then
                    local nm = ci.hyperlink:match("%[(.-)%]")
                    if nm then
                        local e = t[nm]
                        if not e then e = { n = 0, link = ci.hyperlink, id = ci.itemID }; t[nm] = e end
                        e.n = e.n + (tonumber(ci.stackCount) or 1)
                    end
                end
            end
        end
    end
    bagNames, bagNamesAt = t, now
    return t
end
bagIndexDebug = function() bagNamesAt = nil; return bagIndex() end
function M.ItemHave(id)
    local have = 0
    if _G.GetItemCount then local ok, c = pcall(_G.GetItemCount, id); if ok and tonumber(c) then have = tonumber(c) end end
    if have > 0 then return have end
    local lib = _G.LibQuestieDB
    local nm
    if lib and lib.Item and lib.Item.Get then local ok, n = pcall(lib.Item.Get, id, "name"); if ok and type(n) == "string" then nm = n end end
    local e = nm and bagIndex()[nm]
    if e then return e.n, e.link, e.id end
    return 0
end

function M.QuestItem(qid)
    if not qid then return nil end
    local idx = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and call(C_QuestLog.GetLogIndexForQuestID, qid)
    if not idx or idx <= 0 then return nil end
    local fn = _G.GetQuestLogSpecialItemInfo or (C_QuestLog and C_QuestLog.GetQuestLogSpecialItemInfo)
    local link, icon
    if fn then link, icon = call(fn, idx) end
    local apiLink, apiIcon
    if type(link) == "string" and link ~= "" and not (_G.issecretvalue and issecretvalue(link)) then apiLink, apiIcon = link, icon end
    -- the game's list often names the item the quest handed you (a scroll to read, say), while the item you actually have to
    -- use is one you picked up. So an item the quest says to bring, that is in your bags, goes first; the game's pick is the fallback.
    -- the game's tracker only knows items the quest handed you. Many quest items are picked up or dropped instead, so
    -- also look at the items the quest database says this quest needs, and offer one that is in your bags and usable
    local lib = _G.LibQuestieDB
    if not (lib and lib.Quest and lib.Quest.Get) then return apiLink, apiIcon end
    local ids = {}
    -- (the item a quest hands you when you accept it is covered by the game's own list above, so only the items the quest says to bring are used here)
    local okR, req = pcall(lib.Quest.Get, qid, "requiredSourceItems")
    if okR and type(req) == "table" then for _, id in ipairs(req) do if type(id) == "number" then ids[#ids + 1] = id end end end
    -- several of the quest's items may be in your bags: prefer the one whose tooltip has a "Use:" line, then a quest-class item
    local bestL, bestIc, bestScore
    for _, id in ipairs(ids) do
        local have, blink, bid = M.ItemHave(id)
        local real = bid or id
        if have > 0 then
            local score = 0
            if _G.GetItemInfoInstant then local _, _, _, _, _, cls = call(GetItemInfoInstant, real); if cls == 12 then score = score + 2 end end
            if call(GetItemSpell, real) then score = score + 4 end
            local TI = _G.C_TooltipInfo
            local data = TI and ((TI.GetItemByID and call(TI.GetItemByID, real)) or nil)
            if type(data) == "table" and type(data.lines) == "table" then
                for _, ln in ipairs(data.lines) do
                    local t = type(ln) == "table" and ln.leftText
                    if type(t) == "string" and not (_G.issecretvalue and issecretvalue(t)) and t:find("^Use:") then score = score + 4; break end
                end
            end
            if not bestScore or score > bestScore then
                local l = blink
                local ic
                if _G.GetItemInfo then local _, l2, _, _, _, _, _, _, _, ic2 = call(GetItemInfo, real); l = l or l2; ic = ic2 end
                l = l or ("item:" .. real)
                ic = ic or (_G.GetItemIcon and call(GetItemIcon, real))
                if type(l) == "string" then bestL, bestIc, bestScore = l, ic, score end
            end
        end
    end
    if bestL then return bestL, bestIc end
    return apiLink, apiIcon
end

-- which party members are on this quest too (only quests in your own log can be compared; the game answers per log slot)
function M.PartyOnQuest(qid)
    if ns.Off and ns.Off("party") then return 0, 0, {}, {} end
    local idx = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and call(C_QuestLog.GetLogIndexForQuestID, qid)
    if not idx or idx <= 0 then return 0, 0, {}, {} end
    local total = _G.GetNumSubgroupMembers and call(GetNumSubgroupMembers) or 0
    local on, off = {}, {}
    for i = 1, total do
        local unit = "party" .. i
        local name = _G.UnitName and call(UnitName, unit)
        if name and not (_G.issecretvalue and issecretvalue(name)) then
            local yes
            if _G.IsUnitOnQuest then yes = call(IsUnitOnQuest, idx, unit)
            elseif C_QuestLog and C_QuestLog.IsUnitOnQuest then yes = call(C_QuestLog.IsUnitOnQuest, unit, qid) end
            if yes then on[#on + 1] = name else off[#off + 1] = name end
        end
    end
    return #on, #on + #off, on, off
end

local function useButton(f, i)
    f.use = f.use or {}
    local u = f.use[i]
    if u then return u end
    u = CreateFrame("Button", nil, f, "SecureActionButtonTemplate")
    u:SetSize(28, 28)
    -- sit well above the rows: a row that is created after this button would otherwise sit on top and take the click (opening the quest log)
    u:SetFrameLevel((f:GetFrameLevel() or 1) + 30)
    u:EnableMouse(true)
    -- fire once, on the same edge the game's own action buttons use
    local keyDown = _G.GetCVar and call(GetCVar, "ActionButtonUseKeyDown")
    u:RegisterForClicks((keyDown == "1" or keyDown == 1) and "AnyDown" or "AnyUp")
    u:SetAttribute("type", "item")
    u.icon = u:CreateTexture(nil, "ARTWORK")
    u.icon:SetAllPoints(u)
    u.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    u.count = u:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    u.count:SetPoint("BOTTOMRIGHT", u, "BOTTOMRIGHT", -1, 2)
    u:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")      -- lights up on hover so it reads as a button
    u.edge = u:CreateTexture(nil, "BACKGROUND", nil, -2)
    u.edge:SetPoint("TOPLEFT", u, "TOPLEFT", -1, 1)
    u.edge:SetPoint("BOTTOMRIGHT", u, "BOTTOMRIGHT", 1, -1)
    u.edge:SetColorTexture(0.9, 0.72, 0.25, 0.85)
    u:SetScript("OnEnter", function(self)
        if not (self.link and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if GameTooltip.SetHyperlink then pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) end
        GameTooltip:AddLine("Click to use", 0.6, 0.9, 0.6)
        GameTooltip:Show()
    end)
    u:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    u:Hide()
    f.use[i] = u
    return u
end

-- place or clear one row's item button. Secure buttons cannot be changed in combat, so then the work waits until combat ends.
function M:PlaceUse(f, i, rowY, act)
    if ns.Off and ns.Off("itembtn") then return false end
    local link, icon
    if act and act.rec and act.kind ~= "pickup" and act.kind ~= "unlock" and act.kind ~= "dungeon" then link, icon = M.QuestItem(act.rec.id) end
    if InCombatLockdown and InCombatLockdown() then
        local u0 = f.use and f.use[i]
        if (link ~= nil) ~= (u0 ~= nil and u0:IsShown()) or (u0 and u0.link ~= link) then self.useWait = true end
        return link ~= nil
    end
    local u = (link and useButton(f, i)) or (f.use and f.use[i])
    if not u then return false end
    if not link then
        if u:IsShown() then u:Hide() end
        u.link = nil
        return false
    end
    if u.link ~= link then
        u.link = link
        u:SetAttribute("item", link)
    end
    if not icon then
        -- find the picture from the item itself: the quick lookup first, then the item number, then the item's full info
        local C = _G.C_Item
        if _G.GetItemInfoInstant then local _, _, _, _, ic = call(GetItemInfoInstant, link); icon = ic end
        local iid = tonumber(tostring(link):match("item:(%d+)"))
        if not icon and iid then
            icon = (C and C.GetItemIconByID and call(C.GetItemIconByID, iid)) or (_G.GetItemIcon and call(GetItemIcon, iid))
        end
    end
    u.icon:SetTexture(icon or 134400)      -- the question-mark icon only if the game really has no picture
    local n = _G.GetItemCount and call(GetItemCount, link) or 0
    u.count:SetText((n and n > 1) and n or "")
    u:ClearAllPoints()
    u:SetPoint("TOPRIGHT", f, "TOPLEFT", PANEL_W - 14, -(rowY + 5))
    u:Show()
    return true
end

---------------------------------------------------------------------
-- Blizzard's tracker
---------------------------------------------------------------------
local BLIZZ_TRACKERS = { "QuestWatchFrame", "ObjectiveTrackerFrame", "WatchFrame" }
function M:ApplyBlizzard()
    local hide = self.enabled and self.db.show and self.db.hideBlizzard and not (ns.Off and ns.Off("tracker"))
    self.hidden = self.hidden or {}
    for _, name in ipairs(BLIZZ_TRACKERS) do
        local f = _G[name]
        if f and type(f) == "table" and f.Hide then
            if hide then
                if not self.hidden[name] then
                    self.hidden[name] = true
                    if hooksecurefunc and f.Show then
                        pcall(hooksecurefunc, f, "Show", function(fr)
                            if M.enabled and M.db.show and M.db.hideBlizzard then pcall(fr.Hide, fr) end
                        end)
                    end
                end
                pcall(f.Hide, f)
            elseif self.hidden[name] then
                pcall(f.Show, f)
            end
        end
    end
end

---------------------------------------------------------------------
-- Quest XP
---------------------------------------------------------------------
local FACTOR = { [0] = 1, 1, 1, 1, 1, 1, 0.8, 0.6, 0.4, 0.2 }     -- Classic: full XP up to 5 levels below you, then -20% per level
local function levelFactor(qlvl, plvl)
    local diff = (plvl or 1) - (qlvl or 1)
    if diff <= 5 then return 1 end
    return FACTOR[diff - 0] or 0.1
end

-- How much harder a quest above your level really is. XP does not shrink for a quest above you, so without this a level 37 quest
-- at level 32 would look like free XP: its mobs hit hard, hit often and take longer to kill.
local function hardness(qlvl, plvl)
    local diff = (qlvl or 0) - (plvl or 1)
    if diff <= 2 then return 1 end
    if diff == 3 then return 0.9 end
    if diff == 4 then return 0.75 end
    if diff == 5 then return 0.55 end
    return 0.35
end
M.Hardness = hardness

-- How doable a quest is for you right now, 1 = comfortable and near 0 = you will die a lot. Level gap is the main thing; the NPCs
-- you must kill or loot count too (an elite, or a target well above you, makes it far worse than the quest's own level says).
local function gapFactor(gap)
    if gap <= 1 then return 1 end
    if gap == 2 then return 0.9 end
    if gap == 3 then return 0.7 end
    if gap == 4 then return 0.45 end
    if gap == 5 then return 0.2 end
    return 0.06
end
M.GapFactor = gapFactor

local diffCache = {}
function M.Difficulty(rec, plvl)
    plvl = plvl or 1
    local d = { gap = (rec and rec.lvl or plvl) - plvl, factor = 1, why = nil }
    d.factor = gapFactor(d.gap)
    local key = rec and rec.id
    local tgt = key and diffCache[key]
    if key and tgt == nil then
        tgt = false
        pcall(function()
            local lib = _G.LibQuestieDB
            if not (lib and lib.Quest and lib.Npc) then return end
            local ids = {}
            local okO, obj = pcall(lib.Quest.Get, key, "objectives")
            if okO and type(obj) == "table" then
                for _, e in ipairs(obj[1] or {}) do local id = type(e) == "table" and e[1] or e; if id then ids[#ids + 1] = id end end
                for _, e in ipairs(obj[3] or {}) do
                    local id = type(e) == "table" and e[1] or e
                    if id and lib.Item and lib.Item.Get then
                        local okD, dr = pcall(lib.Item.Get, id, "npcDrops")
                        if okD and type(dr) == "table" then for i = 1, min(6, #dr) do ids[#ids + 1] = dr[i] end end
                    end
                end
            end
            local lo, rk
            for _, id in ipairs(ids) do
                local okL, lv = pcall(lib.Npc.Get, id, "maxLevel")
                local okR, r = pcall(lib.Npc.Get, id, "rank")
                -- the easiest of the possible targets decides how hard it really is (you can pick the weakest drop source)
                if okL and type(lv) == "number" and lv > 0 and (not lo or lv < lo) then lo = lv end
                if okR and type(r) == "number" and r >= 1 and r <= 3 then rk = (rk or 0) + 1 end
            end
            tgt = { lo = lo, elites = rk or 0, n = #ids }
        end)
        diffCache[key] = tgt
    end
    if tgt then
        if tgt.n > 0 and tgt.elites >= tgt.n then d.factor = d.factor * 0.2; d.elite = true end
        if tgt.lo then
            local tg = tgt.lo - plvl
            d.target = tgt.lo
            -- the things you must kill are what actually hurt: 3 levels above you is already rough, 4 is a lot of deaths, 5 is not doable
            if tg >= 5 then d.factor = d.factor * 0.15 elseif tg == 4 then d.factor = d.factor * 0.3 elseif tg == 3 then d.factor = d.factor * 0.6 end
            if tg >= 3 and not d.why then d.why = ("the things you have to kill are level %d and you are %d"):format(tgt.lo, plvl) end
        end
    end
    if d.elite then d.why = "its targets are elite"
    elseif d.gap >= 3 then d.why = ("it is level %d and you are %d"):format(rec.lvl, plvl) end
    return d
end

-- QuestieDB's own quest XP table ({quest level, base XP}); exact, so no "~" is shown for these
function M:DbXP(id)
    if M.xpTable == nil then
        M.xpTable = false
        pcall(function()
            local lib = _G.LibQuestieDB
            local m = lib and lib.Support and lib.Support.Get("QuestXP")
            if m and type(m.db) == "table" then M.xpTable = m.db end
        end)
    end
    local e = M.xpTable and M.xpTable[id]
    if e and type(e[1]) == "number" and type(e[2]) == "number" then return e[1], e[2] end
end

function M:BaseXP(qlvl)
    local b = self.db.byLevel and self.db.byLevel[qlvl]
    if b and b[2] > 0 then return b[1] / b[2], true end
    local need = XP_TO_NEXT[max(1, min(59, qlvl))] or 1000
    return need * 0.055, false
end

-- XP the quest pays at player level plvl (database figure when there is one, else an estimate); second value: exact?
function M:EstXP(rec, plvl)
    plvl = plvl or UnitLevel("player") or 1
    local ql, xp = self:DbXP(rec.id)
    if ql and xp > 0 then return floor(xp * levelFactor(ql, plvl) + 0.5), true end
    local base, measured = self:BaseXP(rec.lvl)
    return floor(base * levelFactor(rec.lvl, plvl) + 0.5), measured
end

-- XP for quest rec at the player's current level; second value: true when it is a measured/exact number
function M:QuestXP(rec, plvl)
    local learned = self.db.learned and self.db.learned[rec.id]
    if learned then return learned, true end
    return self:EstXP(rec, plvl)
end

-- levels until a quest turns grey (worthless XP). <= 0 means it already has. Uses the game's own green range.
function M.FadeLeft(qlvl, plvl)
    qlvl = tonumber(qlvl); plvl = tonumber(plvl)
    if not qlvl or qlvl <= 0 or not plvl then return nil end
    local range = tonumber(call(_G.GetQuestGreenRange)) or 8
    return range - (plvl - qlvl)
end

-- quests meant for a group: those set inside a dungeon, or named as elite/group quests
function M:IsGroup(rec)
    local z = Z()
    local ix = z and z.index
    if ix and ix.dungeons and rec.zone and ix.dungeons[rec.zone] then return true, "dungeon" end
    local n = tostring(rec.name or ""):lower()
    if n:find("%((elite)%)") or n:find("%(group") or n:find("%(dungeon%)") or n:find("%(raid%)") then return true, "group" end
    return false
end

-- remember the real XP of quests that are in the log (the client knows it exactly)
function M:Learn(id, rec, plvl)
    local xp = call(GetQuestLogRewardXP, id)
    if type(xp) ~= "number" or xp <= 0 then return nil end
    self.db.learned[id] = xp
    if rec and levelFactor(rec.lvl, plvl) == 1 then
        local b = self.db.byLevel[rec.lvl]
        if not b then b = { 0, 0 }; self.db.byLevel[rec.lvl] = b end
        if b[2] < 40 and not b["s" .. id] then
            b[1] = b[1] + xp; b[2] = b[2] + 1; b["s" .. id] = true
        end
    end
    return xp
end

---------------------------------------------------------------------
-- Quest log helpers
---------------------------------------------------------------------
local function logEntries()
    local list = {}
    pcall(function()
        local n = C_QuestLog.GetNumQuestLogEntries()
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then list[#list + 1] = info end
        end
    end)
    return list
end

local function isComplete(id, info)
    if info and info.isComplete ~= nil then return info.isComplete and true or false end
    local r = call(C_QuestLog and C_QuestLog.IsComplete, id)
    if r ~= nil then return r and true or false end
    r = call(C_QuestLog and C_QuestLog.ReadyForTurnIn, id)
    return r and true or false
end

-- Do you have a food buff ("Well Fed")? true / false, or nil when the client will not say (aura names can be hidden
-- "secret" values). Checked at most every 5 seconds.
function M:FoodBuff()
    local now = GetTime()
    if self.foodAt and now - self.foodAt < 5 then return self.food end
    self.foodAt = now
    local secret, found = false, false
    local ok = pcall(function()
        if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then error("no aura api") end
        for i = 1, 40 do
            local data = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not data then break end
            local name = data.name
            if type(name) == "string" and not (issecretvalue and issecretvalue(name)) then
                if name:find("Well Fed", 1, true) then found = true; break end
            else
                secret = true
            end
        end
    end)
    if found then self.food = true elseif ok and not secret then self.food = false else self.food = nil end
    return self.food
end

-- worst equipped-item durability as a fraction (nil if unknown)
function M:Durability()
    local worst
    pcall(function()
        for slot = 1, 18 do
            local cur, mx = GetInventoryItemDurability(slot)
            if type(cur) == "number" and type(mx) == "number" and mx > 0 then
                local f = cur / mx
                if not worst or f < worst then worst = f end
            end
        end
    end)
    return worst
end

-- how many mobs the quest still wants dead (0 if it has no kill objective)
local function killsLeft(id)
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, id)
    local n = 0
    if type(objs) == "table" then
        for _, o in ipairs(objs) do
            if o.type == "monster" then n = n + max(0, (tonumber(o.numRequired) or 0) - (tonumber(o.numFulfilled) or 0)) end
        end
    end
    return n
end

-- fraction of the objectives still to do (1 = nothing done)
local function remaining(id)
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, id)
    if type(objs) ~= "table" or #objs == 0 then return 1 end
    local have, need = 0, 0
    for _, o in ipairs(objs) do
        local r = tonumber(o.numRequired) or 0
        local h = tonumber(o.numFulfilled) or 0
        if r > 0 then need = need + r; have = have + min(h, r) end
    end
    if need == 0 then return 1 end
    return max(0.05, 1 - have / need)
end

-- what to actually do for a quest you hold: the first unfinished objective as "Kill 5 Boulderfist Ogre (3/8)"
local VERB = { monster = "Kill", item = "Collect", object = "Use", event = "Do", player = "Kill" }
local function taskText(id)
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, id)
    if type(objs) ~= "table" then return nil end
    local first, more
    for _, o in ipairs(objs) do
        local need, have = tonumber(o.numRequired) or 0, tonumber(o.numFulfilled) or 0
        if not o.finished and (need == 0 or have < need) then
            if first then more = (more or 0) + 1
            else
                local txt = type(o.text) == "string" and o.text or ""
                local name = txt:match("^%d+/%d+%s+(.+)$") or txt:match("^(.-):%s*%d+/%d+") or txt
                name = name:gsub(" slain$", ""):gsub(" killed$", ""):gsub("^Slay ", ""):gsub("^Kill ", "")
                local verb = VERB[o.type] or ""
                if need > 1 then
                    first = ("%s %d %s (%d/%d)"):format(verb, need - have, name, have, need)
                elseif name ~= "" then
                    first = (verb .. " " .. name)
                end
                first = first and first:gsub("^%s+", "")
            end
        end
    end
    if first and more then first = first .. (" +%d"):format(more) end
    return first
end

---------------------------------------------------------------------
-- Locations
---------------------------------------------------------------------
local function spawnsOf(lib, entity, id)
    local E = lib[entity]
    if not (E and E.Get) then return nil end
    local ok, s = pcall(E.Get, id, "spawns")
    if ok and type(s) == "table" then return s end
end

local function nameOf(lib, entity, id)
    local E = lib[entity]
    if not (E and E.Get) then return nil end
    local ok, n = pcall(E.Get, id, "name")
    if ok and type(n) == "string" then return n end
end

-- nearest known spot for a quest's objectives: { npc = label, area, x, y }
local function objectiveSpot(rec, pm, px, py)
    local z = Z()
    local ix = z.index
    local lib = ix.lib
    local ok, obj = pcall(lib.Quest.Get, rec.id, "objectives")
    if not ok or type(obj) ~= "table" then return nil end
    local best
    local function consider(entity, id, label)
        local spawns = spawnsOf(lib, entity, id)
        if not spawns then return end
        for area, pts in pairs(spawns) do
            local sameMap = pm and ix.areaToMap[area] == pm
            for _, pt in ipairs(pts) do
                local d
                if sameMap and px then d = abs(pt[1] - px) + abs(pt[2] - py) else d = 1000 + (ix.root(area) == rec.zone and 0 or 500) end
                if not best or d < best.d then best = { npc = label, area = area, x = pt[1], y = pt[2], d = d } end
            end
        end
    end
    for _, e in ipairs(obj[1] or {}) do
        local id = type(e) == "table" and e[1] or e
        if id then consider("Npc", id, "Kill " .. (nameOf(lib, "Npc", id) or "?")) end
    end
    for _, e in ipairs(obj[2] or {}) do
        local id = type(e) == "table" and e[1] or e
        if id then consider("Object", id, "Find " .. (nameOf(lib, "Object", id) or "?")) end
    end
    for _, e in ipairs(obj[3] or {}) do
        local id = type(e) == "table" and e[1] or e
        if id and lib.Item and lib.Item.Get then
            local okD, drops = pcall(lib.Item.Get, id, "npcDrops")
            if okD and type(drops) == "table" then
                for i = 1, min(8, #drops) do consider("Npc", drops[i], "Collect from " .. (nameOf(lib, "Npc", drops[i]) or "?")) end
            end
            local okO, odrops = pcall(lib.Item.Get, id, "objectDrops")
            if okO and type(odrops) == "table" then
                for i = 1, min(4, #odrops) do consider("Object", odrops[i], "Collect from " .. (nameOf(lib, "Object", odrops[i]) or "?")) end
            end
        end
    end
    return best
end

-- minutes to walk from the player to loc
function M:Minutes(loc)
    if not (loc and loc.x) then return 12 end
    local z = Z()
    local T = z.Travel
    local ix = z.index
    local pm, px, py = z:PlayerPos()
    local here = pm and z:ZoneForMap(pm)
    local there = ix.root(loc.area)
    if T and T.WalkMinutes and here and px then
        local m = call(T.WalkMinutes, T, { zone = here, x = px, y = py }, { zone = there, x = loc.x, y = loc.y })
        if type(m) == "number" then return m end
        if here and there and here ~= there then return 20 end      -- another continent: boat, zeppelin or a long flight
    end
    if pm and px and ix.areaToMap[loc.area] == pm then
        local dist = sqrt((loc.x - px) ^ 2 + (loc.y - py) ^ 2)      -- percent of the map
        return dist * 10 / 7 / 60 * 1.3
    end
    return 12
end

-- walking minutes between two quest spots (same formula as Minutes, but from a spot instead of from you)
local function gapMinutes(a, b)
    if not (a and b and a.x and b.x and a.area and b.area) then return nil end
    if a.area ~= b.area then
        local z = Z()
        local ok, ra, rb = pcall(function() return z.index.root(a.area), z.index.root(b.area) end)
        if not (ok and ra and ra == rb) then return 12 end
    end
    return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 10 / 7 / 60 * 1.3
end

---------------------------------------------------------------------
-- Building candidate actions (cached; rebuilt when the log, zone or level changes)
---------------------------------------------------------------------
-- A quest that asks you to bring a found item (a book lying somewhere, not dropped by a creature) cannot be done from here until you
-- hold that item, so it is not suggested before then. Items that creatures drop are normal collect quests and stay.
local foundItemCache = {}
function M.NeedsFoundItem(qid)
    local lib = _G.LibQuestieDB
    if not (qid and lib and lib.Quest and lib.Quest.Get and lib.Item and lib.Item.Get) then return false end
    local function get(E, id, k) local ok, v = pcall(lib[E].Get, id, k); if ok then return v end end
    local obj = get("Quest", qid, "objectives")
    if type(obj) ~= "table" then return false end
    for _, e in ipairs(obj[3] or {}) do
        local id = type(e) == "table" and e[1] or e
        if id then
            local cached = foundItemCache[id]
            if cached == nil then
                local drops = get("Item", id, "npcDrops")
                local vendors = get("Item", id, "vendors")
                cached = not ((type(drops) == "table" and #drops > 0) or (type(vendors) == "table" and #vendors > 0))
                foundItemCache[id] = cached
            end
            if cached then
                local have = 0
                have = M.ItemHave(id)
                if have == 0 then return true end
            end
        end
    end
    return false
end

function M:BuildPickups(z, zone, P)
    local out = {}
    local groups = z:ZoneQuests(zone, { available = true })
    if not groups then return out end
    local byGiver, heldBy = {}, {}
    for _, e in ipairs(groups.available or {}) do
        local rec = e.rec
        local loc = e.loc
        local key = loc and ((loc.npc or "?") .. (loc.x and floor(loc.x) or "") .. (loc.y and floor(loc.y) or "")) or ("q" .. rec.id)
        if M.NeedsFoundItem(rec.id) then
            heldBy[key] = (heldBy[key] or 0) + 1
        else
        local g = byGiver[key]
        if not g then
            g = { kind = "pickup", loc = loc, quests = {}, xp = 0, level = rec.lvl, title = loc and loc.npc or "?" }
            byGiver[key] = g
            out[#out + 1] = g
        end
        local xp, measured = self:QuestXP(rec, P.level)
        g.quests[#g.quests + 1] = { rec = rec, xp = xp, color = e.color }
        g.xp = g.xp + xp
        g.level = max(g.level, rec.lvl)
        g.measured = g.measured or measured
        end
    end
    for key, n in pairs(heldBy) do if byGiver[key] then byGiver[key].heldBack = n end end
    return out
end

-- class spell quests live in their own "zone" (the QuestSort id). They are worth far more than their XP: a new spell.
local CLASS_SORT = { WARRIOR = -81, PALADIN = -141, HUNTER = -261, ROGUE = -162, PRIEST = -262, SHAMAN = -82, MAGE = -161, WARLOCK = -61, DRUID = -263 }
function M:BuildUnlocks(z, P)
    local out = {}
    local sort = CLASS_SORT[P.classFile or ""]
    if not sort then return out end
    local groups = z:ZoneQuests(sort, { available = true })
    if not groups then return out end
    for _, e in ipairs(groups.available or {}) do
        local xp, measured = self:QuestXP(e.rec, P.level)
        out[#out + 1] = { kind = "unlock", rec = e.rec, loc = e.loc, xp = xp, measured = measured, title = e.rec.name, level = e.rec.lvl, pin = true }
    end
    return out
end

-- which dungeon a quest belongs to: the game files these quests under the open-world zone next to the door, so look at where
-- the quest's targets spawn and pick the spawn area that the quest database lists as a dungeon
local dungeonOfCache = {}
function M.DungeonOf(rec, ix)
    local lib = _G.LibQuestieDB
    if not (rec and rec.id and lib and lib.Quest and lib.Quest.Get and ix and ix.dungeons) then return nil end
    local c = dungeonOfCache[rec.id]
    if c ~= nil then return c or nil end
    local found = false
    local okQ, obj = pcall(lib.Quest.Get, rec.id, "objectives")
    if okQ and type(obj) == "table" then
        local function scan(entity, list)
            for _, e in ipairs(list or {}) do
                local id = type(e) == "table" and e[1] or e
                local sp = id and spawnsOf(lib, entity, id)
                if sp then for area in pairs(sp) do if ix.dungeons[area] then return area end end end
            end
        end
        found = scan("Npc", obj[1]) or scan("Object", obj[2]) or false
        if not found then
            for _, e in ipairs(obj[3] or {}) do
                local id = type(e) == "table" and e[1] or e
                local okD, drops = pcall(lib.Item.Get, id, "npcDrops")
                if okD and type(drops) == "table" then
                    for i = 1, min(6, #drops) do
                        local sp = spawnsOf(lib, "Npc", drops[i])
                        if sp then for area in pairs(sp) do if ix.dungeons[area] then found = area; break end end end
                        if found then break end
                    end
                end
                if found then break end
            end
        end
    end
    dungeonOfCache[rec.id] = found
    return found or nil
end

-- where a dungeon's door is, when the quest database knows it (the entry shape is checked defensively)
function M:DungeonLoc(ix, zone)
    local d = ix.dungeons and ix.dungeons[zone]
    if type(d) ~= "table" then return nil end
    for _, v in pairs(d) do
        if type(v) == "table" then
            local e = v[1]
            if type(e) == "table" then
                local area, x, y = e[1], e[2], e[3]
                if type(area) == "number" and type(x) == "number" and type(y) == "number" then
                    return { npc = (d[1] or "Dungeon") .. " entrance", area = area, x = x, y = y }
                end
            end
        end
    end
    return nil
end

-- Travel extras: a flight path you have not taken yet, and a hearthstone bound somewhere other than your hub.
-- Nearest services come from the Waymarks finder; the lookup is cached for a minute per zone.
function M:TravelActions(P, ix)
    local out = {}
    local H = ns.Handy
    if not (H and H.enabled and H.Search) then return out end
    local now = GetTime()
    local key = tostring(self.zone) .. ":" .. tostring(P.level)
    if self.travKey ~= key or now - (self.travAt or 0) > 60 then
        self.travKey, self.travAt = key, now
        local function nearest(cat)
            local ok, list = pcall(H.Search, H, cat, "", { sort = "near" })
            local r = ok and list and list[1]
            if r and r.zone == self.zone and H.ServiceLoc then return H:ServiceLoc(r), r end
        end
        self.travFlight, self.travInn = nearest("flight"), nearest("inn")
    end
    local zname = self.zone and Z():ZoneName(self.zone) or nil
    -- flight path: only once the flight map has been read at least once, so "unknown" never means "never looked"
    local T = Z().Travel
    local nodes = Z().char and Z().char.taxi and Z().char.taxi.nodes
    if self.travFlight and zname and nodes and next(nodes) and not self.db.skip["fp" .. tostring(self.zone)] then
        local have = false
        -- node names read "Hammerfall, Arathi": the zone part is often a short form of the zone's name
        local split, match = T and T.Split, T and T.ZoneLabelMatches
        for name in pairs(nodes) do
            if name:find(zname, 1, true) then have = true; break end
            local label = name:match(",%s*(.+)$")
            if label and match and match(label, zname) then have = true; break end
        end
        if not have then
            out[#out + 1] = { kind = "flight", loc = self.travFlight, xp = 0, title = "Learn the flight path in " .. zname, level = P.level, pin = true, skipKey = "fp" .. tostring(self.zone) }
        end
    end
    -- hearthstone: you stand near an inn in a zone with plenty of quests, and your hearth is bound elsewhere
    if self.travInn and not self.db.skip["hs" .. tostring(self.zone)] then
        local bound = GetBindLocation and GetBindLocation() or nil
        local sub = GetSubZoneText and GetSubZoneText() or nil
        local ready = 0
        local okL, list = pcall(Z().ZoneList, Z(), "fit")
        if okL and list then for _, e in ipairs(list) do if e.zone == self.zone then ready = e.ready or 0 end end end
        if type(bound) == "string" and bound ~= "" and bound ~= sub and bound ~= zname and ready >= 6 then
            out[#out + 1] = { kind = "hearth", loc = self.travInn, xp = 0, title = "Set your hearthstone here", level = P.level, skipKey = "hs" .. tostring(self.zone) }
        end
    end
    return out
end

-- "visit your class trainer": due once you are level 4+ and two levels past your last visit (trainers teach at even levels).
-- Opening any trainer window counts as a visit.
function M:TrainerAction(P)
    local lvl = P.level
    if lvl < 4 or lvl - (self.db.trainedLevel or 1) < 2 then return nil end
    local key = tostring(lvl) .. ":" .. tostring(self.zone)
    if self.trainKey ~= key then
        self.trainKey, self.trainLoc = key, nil
        local H = ns.Handy
        if H and H.enabled and H.Search then
            local ok, list = pcall(H.Search, H, "class", "", { sort = "near" })
            local r = ok and list and list[1]
            if r and r.class and H.ServiceLoc then self.trainLoc = H:ServiceLoc(r) end
        end
    end
    return { kind = "trainer", loc = self.trainLoc, xp = 0, title = "Visit your class trainer", level = lvl, pin = true }
end

function M:Build()
    local z = Z()
    if not z or not z.BuildIndex then return nil, "Zone Guide is not loaded." end
    local ix = z:BuildIndex()
    if not ix then return nil, z.indexError or "QuestieDB is not available." end
    z.profile = z.profile or z:Profile()
    local P = z:Profile()
    z.profile = P
    local pm, px, py = z:PlayerPos()
    local here = pm and z:ZoneForMap(pm)
    local zone = here and ix.root(here) or z:CurrentZone()
    local acts = {}
    self.zone, self.level = zone, P.level

    -- log quests: turn-ins and objectives, in any zone
    local logCount = 0
    local pend = {}            -- unfinished solo quests and where they are handed in: used to batch hand-ins
    for _, info in ipairs(logEntries()) do
        logCount = logCount + 1
        local rec = ix.byId[info.questID]
        if rec then
            self:Learn(info.questID, rec, P.level)
            local xp, measured = self:QuestXP(rec, P.level)
            if isComplete(info.questID, info) then
                local loc = z:Locate(rec, "finish")
                acts[#acts + 1] = { kind = "turnin", rec = rec, loc = loc, xp = xp, measured = measured, title = rec.name, level = rec.lvl }
            else
                local rem = remaining(info.questID)
                local loc = objectiveSpot(rec, pm, px, py) or z:Locate(rec, "finish")
                local grp, gkind = self:IsGroup(rec)
                if not grp then
                    -- the game itself tags group / dungeon quests in the log
                    local tag = call(C_QuestLog and C_QuestLog.GetQuestTagInfo, info.questID)
                    local tn = type(tag) == "table" and type(tag.tagName) == "string" and tag.tagName:lower() or ""
                    if tn:find("dungeon") or tn:find("raid") then grp, gkind = true, "dungeon"
                    elseif tn:find("group") or tn:find("elite") then grp, gkind = true, "group"
                    elseif (tonumber(info.suggestedGroup) or 0) > 1 then grp, gkind = true, "group" end
                end
                acts[#acts + 1] = { kind = "objective", rec = rec, loc = loc, xp = xp, measured = measured, rem = rem, task = taskText(info.questID), kills = killsLeft(info.questID), title = rec.name, level = rec.lvl, group = grp, groupKind = gkind }
                if not grp then
                    local okL, fl = pcall(z.Locate, z, rec, "finish")
                    if okL and type(fl) == "table" and fl.x then pend[#pend + 1] = fl end
                end
            end
        end
    end
    self.logCount = logCount
    -- a hand-in is not worth a long walk now if other quests you are still doing are handed in at the same place: go once, later
    for _, a in ipairs(acts) do
        if a.kind == "turnin" and a.loc and a.loc.x then
            local later = 0
            for _, fl in ipairs(pend) do
                local g = gapMinutes(a.loc, fl)
                if g and g <= 2 then later = later + 1 end
            end
            a.later = later
        end
    end

    -- dungeon planner: enough of one dungeon's quests in the log makes one "run it" action, and the separate per-quest
    -- rows for that dungeon fold into it
    local runs = {}
    for _, a in ipairs(acts) do
        if a.kind == "objective" and a.groupKind == "dungeon" and a.rec.zone then
            local dz = M.DungeonOf(a.rec, ix) or a.rec.zone
            a.dz = dz
            local r = runs[dz]
            if not r then
                local d = ix.dungeons and ix.dungeons[dz]
                local loc = self:DungeonLoc(ix, dz)
                local where = loc and loc.area and z:ZoneName(ix.root(loc.area)) or z:ZoneName(a.rec.zone)
                r = { kind = "dungeon", zone = dz, title = (d and d[1]) or z:ZoneName(dz), quests = {}, xp = 0, level = 0, rem = 1, dungeon = true, loc = loc, where = where, known = (d and d[1]) and true or false }
                runs[dz] = r
            end
            r.quests[#r.quests + 1] = a
            -- chain: finishing this quest unlocks another one in the same dungeon
            local nxt = a.rec.nextChain and ix.byId[a.rec.nextChain]
            if nxt and nxt.zone == a.rec.zone then
                r.chain = (r.chain or 0) + 1
                r.chainXp = (r.chainXp or 0) + (self:QuestXP(nxt, P.level) or 0)
            end
            r.xp = r.xp + a.xp
            r.level = max(r.level, a.rec.lvl or 0)
            r.minLvl = min(r.minLvl or 99, a.rec.minLvl or a.rec.lvl or 1)
        end
    end
    local p = (self.db.pace or 60) / 100
    local need = (p >= 0.4) and 3 or 2                           -- speedrun only suggests a run that is worth the trip
    local folded = {}
    for zone, r in pairs(runs) do
        if #r.quests >= need and (P.level >= (r.minLvl or 1)) then
            folded[zone] = true
            acts[#acts + 1] = r
        end
    end
    if next(folded) then
        local keep = {}
        for _, a in ipairs(acts) do
            if not (a.kind == "objective" and a.groupKind == "dungeon" and folded[a.dz or a.rec.zone]) then keep[#keep + 1] = a end
        end
        acts = keep
    end

    -- pick-ups in the current zone, grouped by giver. This is the expensive part, so it is cached until the Compass has
    -- recomputed (log/level/hand-in changes) or you change zone or level.
    local key = tostring(zone) .. ":" .. tostring(pm) .. ":" .. tostring(P.level) .. ":" .. tostring(z.computedAt or 0)
    if self.pickKey ~= key then
        self.pickCache = zone and self:BuildPickups(z, zone, P) or {}
        self.pickKey = key
    end
    for _, g in ipairs(self.pickCache) do acts[#acts + 1] = g end
    -- also the pick-ups at the Level route's current stop, so the Compass shows what the Zone Guide says to do next
    if self.db.followGuide ~= false and self.db.simple ~= false and z.GuideNext then
        local okG, gl = pcall(z.GuideNext, z)
        local gz = okG and gl and gl.zone
        if gz and gz ~= zone then
            local gkey = key .. ":" .. tostring(gz)
            if self.gpickKey ~= gkey then
                local okP, list = pcall(self.BuildPickups, self, z, gz, P)
                self.gpickCache = okP and list or {}
                self.gpickKey = gkey
            end
            for _, g in ipairs(self.gpickCache or {}) do acts[#acts + 1] = g end
        end
    end
    if self.unlockKey ~= key then
        local ok, list = pcall(self.BuildUnlocks, self, z, P)
        self.unlockCache = ok and list or {}
        self.unlockKey = key
    end
    for _, g in ipairs(self.unlockCache) do acts[#acts + 1] = g end
    local tr = self:TrainerAction(P)
    if tr then acts[#acts + 1] = tr end
    local okT, trav = pcall(self.TravelActions, self, P, ix)
    if okT and trav then for _, a in ipairs(trav) do acts[#acts + 1] = a end end
    self.cands = acts
    self.builtAt = GetTime()
    self.dirty = false
    return acts
end

---------------------------------------------------------------------
-- XP runway: can the quests still left carry you to 60?
---------------------------------------------------------------------
function M:Runway()
    local z = Z()
    local ix = z and z.index
    local stats = z and z.Stats and z:Stats()
    local P = z and z.profile
    if not (ix and stats and P) then return nil end
    local lvl = P.level
    if lvl >= 60 then return { done = true } end
    local xpNow = call(UnitXP, "player") or 0
    local need5, needAll = 0, 0
    for l = lvl, 59 do
        local n = XP_TO_NEXT[l] or 0
        if l == lvl then n = max(0, n - xpNow) end
        needAll = needAll + n
        if l < lvl + 5 then need5 = need5 + n end
    end
    local sup5, supAll = 0, 0
    local futureLvl = lvl + 2
    for zone, s in pairs(stats) do
        if not (ix.dungeons and ix.dungeons[zone]) then
            for _, rec in ipairs(ix.byZone[zone] or {}) do
                local st = s.states[rec.id]
                local state = st and st[1]
                local ok = (state == "available") or (state == "log")
                if state == "locked" and st[2] and tostring(st[2]):find("^needs level") then ok = true end
                if ok and rec.lvl >= lvl - 3 then
                    local xp = self:EstXP(rec, futureLvl)
                    supAll = supAll + xp
                    if rec.lvl <= lvl + 6 then sup5 = sup5 + xp end
                end
            end
        end
    end
    -- while questing, a good part of your XP comes from the mobs you kill on the way (assumed share below), so quests
    -- only have to cover the rest
    local questShare = 1 - self:ClassInfo().ks
    local r = { need5 = need5, needAll = needAll, sup5 = sup5, supAll = supAll,
        cover5 = need5 > 0 and sup5 / (need5 * questShare) or 9, coverAll = needAll > 0 and supAll / (needAll * questShare) or 9 }
    self.runway = r
    return r
end

---------------------------------------------------------------------
-- Ranking
---------------------------------------------------------------------
local WORK = { turnin = 0.4, pickup = 0.4 }

function M:Rank()
    local z = Z()
    local acts = self.cands or {}
    local p = (self.db.pace or 60) / 100                       -- 0 relaxed, 1 speedrun
    local run = self.runway
    local thin = self.db.runwayGuard and run and not run.done and (run.cover5 < 1.0 or run.coverAll < 0.9)
    local travelW = 0.6 + 1.4 * p
    if thin then travelW = min(travelW, 1.1) end            -- don't turn into a pure XP/min chaser when XP is scarce
    local best = 0
    local out = {}
    -- rested XP only boosts kill XP: the fuller the bar, the more a kill quest is worth (0..1 of a level)
    local rested = 0
    pcall(function()
        local r, mx = GetXPExhaustion and GetXPExhaustion() or 0, UnitXPMax and UnitXPMax("player") or 0
        if type(r) == "number" and type(mx) == "number" and mx > 0 and not (issecretvalue and (issecretvalue(r) or issecretvalue(mx))) then rested = min(1, r / mx) end
    end)
    self.restedFrac = rested
    -- live value: what you are actually earning per minute right now (Pace's rolling XP/hr)
    local PaceM = ns.Pace
    local live = PaceM and ((PaceM.RollingRate and PaceM:RollingRate()) or (PaceM.Rate and PaceM:Rate())) or nil
    live = (type(live) == "number" and live > 0) and live or nil
    self.liveRate = live
    for _, a in ipairs(acts) do
        a.minutes = self:Minutes(a.loc)
        local value, work
        if a.kind == "turnin" then
            value, work = a.xp, WORK.turnin
            if a.minutes <= 1.5 then value = value * 1.5      -- already close: hand it in on the way
            elseif a.later and a.later > 0 and a.minutes > 3 then
                value = value * 0.15                              -- you will be back here for the others anyway: one trip, not two
                a.batch = a.later
            end
        elseif a.kind == "dungeon" then
            -- a run clears several quests at once, but needs a group: count most of the XP, charge a full run of time
            value, work = a.xp * 0.6, 15 + 4 * #a.quests
            -- Relaxed also counts chain follow-ups (optional extras); Speedrun never plans for a second run
            if p < 0.4 and a.chainXp then value = value + a.chainXp * 0.3 end
        elseif a.kind == "unlock" then
            value, work = a.xp + 60 + 4 * (a.level or 1), 0.8      -- a new spell is worth more than the XP number
        elseif a.kind == "trainer" then
            value, work = 150, 0.8
        elseif a.kind == "flight" then
            value, work = 70, 0.5            -- a flight path saves minutes on every later trip
        elseif a.kind == "hearth" then
            value, work = 30, 0.5
        elseif a.kind == "objective" then
            value = a.xp * (1 - 0.2 * (1 - a.rem)) * (0.5 + 0.5 * a.rem)
            local df = M.Difficulty(a.rec, self.level)
            a.diff = df
            if df.factor < 1 then value = value * df.factor; a.hard = df.factor end
            if rested > 0 and (a.kills or 0) > 0 then value = value * (1 + 0.25 * rested) end      -- rested XP doubles kill XP      -- the reward is paid at hand-in; credit the remaining work
            -- time: every kill left costs time (slower the higher the mobs are), anything else scales with what is left
            local gapUp = max(0, df.gap)
            local kl = a.kills or 0
            work = 1.5 + kl * 0.4 * (1 + 0.25 * gapUp) + (kl > 0 and 2 or 5) * a.rem
            -- each death costs a run back; an elite target costs a lot more than that
            work = work + 3 * max(0, df.gap - 2) + (df.elite and 12 or 0)
            -- an item you must have before the quest can be done: charge the time to get it and say so
            local miss = a.rec and a.rec.id and M.MissingItems(a.rec.id)
            if miss and #miss > 0 then a.missing = miss; work = work + 6 * #miss end
            local ci = self:ClassInfo()
            if (a.kills or 0) >= 8 and ci.aoe > 0 then      -- a pack-pulling class clears kill-N quests faster
                local f = 1 + 0.35 * ci.aoe
                work = 1.5 + (kl * 0.4 * (1 + 0.25 * gapUp)) / f + 2 * a.rem + 3 * max(0, df.gap - 2) + (df.elite and 12 or 0)
                a.aoe = true
            end
        else
            local n = #a.quests
            local sum = 0
            for _, q in ipairs(a.quests) do
                local v = q.xp * (q.rec and M.Difficulty(q.rec, self.level).factor or 1)
                if q.color == "grey" then v = v * (0.2 + 0.8 * (1 - p)) elseif q.color == "green" then v = v * (0.7 + 0.3 * (1 - p)) end
                sum = sum + v
            end
            value = sum * 0.35
            work = 0.6 * n
            if a.minutes <= 0.5 then value = value * 1.5 end
            if (1 - p) > 0.5 then value = value * (1 + 0.3 * (1 - p)) end   -- relaxed: finish the zone
        end
        if a.group then
            local ci = self:ClassInfo()
            value = value * (a.groupKind == "dungeon" and 0.3 or (0.25 + 0.25 * ci.solo))   -- elite quests are doable solo by strong classes
        end               -- meant for a group: solo it takes far longer than the number says
        a.value = value
        a.score = value / (travelW * a.minutes + work)
        -- effective XP/hr if you do just this (hand-in xp is exact; a group quest counts at its solo discount)
        a.rate = value / max(0.5, a.minutes + work) * 60
        if a.score > best then best = a.score end
        out[#out + 1] = a
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    -- cluster stacking: actions that are within a minute of the top action are "on the way"
    local top = out[1]
    for _, a in ipairs(out) do
        a.near = top and a ~= top and a.loc and top.loc and a.loc.area == top.loc.area and
            abs((a.loc.x or 0) - (top.loc.x or 0)) + abs((a.loc.y or 0) - (top.loc.y or 0)) < 6
    end
    -- speedrun hides low-value detours; XP runway guard keeps anything worthwhile
    local keep = {}
    local hidden = 0
    self.hardCount = 0
    local glist = {}
    for i, a in ipairs(out) do
        local drop = false
        -- the quests you dismissed
        a.skipKey = a.skipKey or (a.rec and a.rec.id and ("q" .. a.rec.id)) or (a.kind == "pickup" and ("pk" .. tostring(a.title))) or (a.kind == "dungeon" and ("dg" .. tostring(a.zone))) or nil
        if a.skipKey and self.db.skip[a.skipKey] and not self.db.showHidden then drop = true end
        -- group and dungeon quests: track how close each is to going grey
        if a.group or a.kind == "dungeon" then
            local least
            local function note(rec)
                if not rec then return end
                local left = M.FadeLeft(rec.lvl, self.level)
                glist[#glist + 1] = { name = rec.name, lvl = rec.lvl, left = left }
                if left and (not least or left < least) then least = left end
            end
            if a.kind == "dungeon" then for _, q in ipairs(a.quests or {}) do note(q.rec) end else note(a.rec) end
            a.fade = least
            local mode = self.db.groupMode or "tag"
            if mode == "hide" then drop = true
            elseif mode == "fading" and not (least and least <= 2) then drop = true end
        end
        local dismissed = drop
        if not dismissed then
            if p > 0.7 and i > 3 and best > 0 and a.score < 0.3 * best and not a.pin then drop = true end
            if p > 0.7 and i > 3 and live and a.rate < 0.25 * live and not a.pin then drop = true end   -- far below what you already earn
            if drop and thin and (a.kind ~= "pickup" or a.level >= (self.level or 1) - 3) then drop = false end
        end
        -- quests that are simply too hard for you right now stay out of the list (they come back as you level)
        if not drop and not a.pin and not self.db.showHard then
            local tooHard = false
            if a.kind == "objective" and a.hard and a.hard < 0.3 then tooHard = true
            elseif a.kind == "pickup" and a.quests and #a.quests > 0 then
                tooHard = true
                for _, q in ipairs(a.quests) do
                    if not q.rec or M.Difficulty(q.rec, self.level).factor >= 0.3 then tooHard = false; break end
                end
            end
            if tooHard then drop = true; a.tooHard = true; self.hardCount = (self.hardCount or 0) + 1 end
        end
        if drop then hidden = hidden + 1 else keep[#keep + 1] = a end
    end
    self.ranked, self.hiddenCount, self.thin, self.groupList = keep, hidden, thin, glist
    -- grinding hint: the best listed action pays clearly less than your current rate
    -- dungeon prep: when a run is among your top picks, remind about the things people forget
    self.prepHint = nil
    for i = 1, min(3, #keep) do
        if keep[i].kind == "dungeon" then
            local bits = {}
            if self:FoodBuff() == false then bits[#bits + 1] = "eat for a food buff" end
            local d = self:Durability()
            if d and d < 0.5 then bits[#bits + 1] = "repair gear" end
            if #bits > 0 then self.prepHint = "Before the dungeon: " .. table.concat(bits, ", ") end
            break
        end
    end
    self.restHint = nil
    if IsResting and IsResting() and (self.restedFrac or 0) < 0.5 then
        self.restHint = "Resting: rested XP is building (kills pay double)"
    end
    self.fund = nil
    local goal = self.db.mountGoal or 0
    local cls = (UnitClass and select(2, UnitClass("player"))) or ""
    if goal > 0 and (self.level or 1) >= 30 and (self.level or 1) < 60 and cls ~= "PALADIN" and cls ~= "WARLOCK" then
        local have = floor((GetMoney() or 0) / 10000)
        if have < goal then self.fund = ("Mount fund: %dg of %dg for level 40"):format(have, goal) end
    end
    self.grindHint = (live and top and top.rate and top.rate < 0.6 * live and not thin) and true or false
    self.plan = self:ZonePlan(out, p)
    return keep
end

---------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------
local function fmtMin(m)
    if m < 0.1 then return "here" end
    if m < 1 then return "<1 min" end
    if m >= 20 then return "20+ min" end
    return ("%.0f min"):format(m)
end

local function colorFor(c)
    return ({ red = "ff4040", orange = "ff8f2a", yellow = "ffe14a", green = "6fe07a", grey = "9a9aa5" })[c or "yellow"] or "ffe14a"
end

function M:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "EvertallyNextUp", UIParent)
    self.frame = f
    f:SetSize(PANEL_W, 200)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    Art.Panel(f, { corner = 20 })
    local pos = self.db.pos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -26, -250) end

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    f.title:SetText("Quest Compass")
    f.zone = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.zone:SetPoint("TOPRIGHT", f, "TOPRIGHT", -70, -16)
    f.zone:SetTextColor(0.75, 0.75, 0.8)
    f.zone:SetJustifyH("RIGHT")
    f.zone:SetWidth(130)
    if f.zone.SetWordWrap then f.zone:SetWordWrap(false) end
    f.partyBtn = W.Button(f, "Party", 50, function() if ns.PartySync then ns.PartySync:Toggle() end end)
    f.partyBtn:SetHeight(18)
    f.partyBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -12)
    f.partyBtn:SetTip("Party Sync", "Compare quest logs with party members who also run Evertally: see which quests they have that you don't, and the other way round.")
    local rule = f:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
    rule:SetSize(PANEL_W - 24, 1)
    rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)

    -- drag by the title
    local drag = CreateFrame("Frame", nil, f)
    drag:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    drag:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    drag:SetHeight(34)
    drag:EnableMouse(true)
    drag:SetScript("OnMouseDown", function(_, b)
        if b == "LeftButton" and not M.db.locked then
            if InCombatLockdown and InCombatLockdown() then return end   -- the quest item buttons are anchored to this panel
            f:StartMoving()
        end
    end)
    drag:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint()
        if p then M.db.pos = { p, rp, x, y } end
    end)

    -- pace slider: a plain track you can click or drag
    f.paceLabelL = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.paceLabelL:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -42)
    f.paceLabelL:SetText("Relaxed")
    f.paceLabelR = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.paceLabelR:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -42)
    f.paceLabelR:SetText("Speedrun")
    local track = CreateFrame("Button", nil, f)
    track:SetSize(PANEL_W - 28 - 120, 16)
    track:SetPoint("TOP", f, "TOP", 0, -41)
    track.bg = track:CreateTexture(nil, "BACKGROUND")
    track.bg:SetPoint("LEFT"); track.bg:SetPoint("RIGHT"); track.bg:SetHeight(5)
    track.bg:SetColorTexture(0.12, 0.11, 0.13, 1)
    track.fill = track:CreateTexture(nil, "BORDER")
    track.fill:SetPoint("LEFT"); track.fill:SetHeight(5)
    track.fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
    track.knob = track:CreateTexture(nil, "OVERLAY")
    track.knob:SetSize(8, 14)
    track.knob:SetColorTexture(1, 0.9, 0.55, 1)
    f.track = track
    local function setFromCursor()
        local left, width = track:GetLeft(), track:GetWidth()
        if not (left and width and width > 0) then return end
        local cx = GetCursorPosition() / (track:GetEffectiveScale() or 1)
        local v = max(0, min(1, (cx - left) / width))
        M.db.pace = floor(v * 20 + 0.5) * 5
        M:Refresh(true)
    end
    track:SetScript("OnMouseDown", function(self) self.drag = true; setFromCursor() end)
    track:SetScript("OnMouseUp", function(self) self.drag = nil end)
    track:SetScript("OnUpdate", function(self) if self.drag then setFromCursor() end end)
    track:SetScript("OnEnter", function(self)
        W.ShowTip(self, function(tt)
            tt:AddLine("Pace", 1, 0.82, 0)
            tt:AddLine("Relaxed: finish the zone, keep side quests and cheap pick-ups.", 1, 1, 1, true)
            tt:AddLine("Speedrun: favour XP per minute, weigh travel heavily, hide low-value detours.", 1, 1, 1, true)
            tt:AddLine("When XP runs thin the list keeps worthwhile quests visible either way.", 0.7, 0.9, 0.7, true)
        end)
    end)
    track:SetScript("OnLeave", function() W.HideTip() end)

    -- XP runway line
    f.runBar = CreateFrame("Frame", nil, f)
    f.runBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -62)
    f.runBar:SetSize(PANEL_W - 28, 12)
    f.runBar:EnableMouse(true)
    f.runBg = f.runBar:CreateTexture(nil, "BACKGROUND")
    f.runBg:SetAllPoints(f.runBar)
    f.runBg:SetColorTexture(0.08, 0.07, 0.09, 1)
    f.runFill = f.runBar:CreateTexture(nil, "BORDER")
    f.runFill:SetPoint("TOPLEFT"); f.runFill:SetPoint("BOTTOMLEFT")
    f.runText = f.runBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.runText:SetPoint("CENTER")
    f.runBar:SetScript("OnEnter", function(self)
        W.ShowTip(self, function(tt)
            local r = M.runway
            tt:AddLine("XP runway", 1, 0.82, 0)
            if not r or r.done then tt:AddLine("Nothing to check yet.", 1, 1, 1); return end
            tt:AddLine(("Next 5 levels need about %s XP. Quests you can still do are worth about %s."):format(M.Short(r.need5), M.Short(r.sup5)), 1, 1, 1, true)
            tt:AddLine(("To level 60 you need about %s XP. Known quests are worth about %s."):format(M.Short(r.needAll), M.Short(r.supAll)), 1, 1, 1, true)
            tt:AddLine(("The bar compares quest XP with the share of your XP that should come from quests (about %d%%; the rest comes from kills). 100%% or more means you are fine."):format(floor((1 - M.KILL_SHARE) * 100)), 0.8, 0.9, 0.8, true)
            tt:AddLine("Quest XP is estimated until it has been seen in your log. Dungeon quests fill gaps.", 0.7, 0.7, 0.75, true)
        end)
    end)
    f.runBar:SetScript("OnLeave", function() W.HideTip() end)

    -- rows
    f.rows = {}
    for i = 1, MAX_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(PANEL_W - 20, ROW_H)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.evRight = true
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(22, 22)
        b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.t1 = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.t1:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 2)
        b.t1:SetWidth(PANEL_W - 70)
        b.t1:SetJustifyH("LEFT")
        if b.t1.SetWordWrap then b.t1:SetWordWrap(false) end
        b.t2 = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.t2:SetPoint("TOPLEFT", b.t1, "BOTTOMLEFT", 0, -1)
        b.t2:SetWidth(PANEL_W - 70)
        b.t2:SetJustifyH("LEFT")
        if b.t2.SetWordWrap then b.t2:SetWordWrap(false) end
        b.t2:SetTextColor(0.7, 0.7, 0.76)
        b:SetScript("OnEnter", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0.08)
            if self.act then M:RowTip(self); M:HoverQuest(self.act) end
        end)
        b:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); W.HideTip(); M:HoverQuest(nil) end)
        b:SetScript("OnClick", function(self, button)
            local a = self.act
            if not a then return end
            if button == "RightButton" then M:RowMenu(self, a); return end
            -- left click: a quest you hold opens the game's own quest log on it; a pick-up points you to the giver
            local zz = Z()
            local qid = a.rec and a.rec.id
            if qid and a.kind ~= "pickup" and a.kind ~= "unlock" and zz and zz.OpenQuest and zz:OpenQuest(qid) then return end
            if zz and zz.Waypoint and a.loc then zz:Waypoint(a.loc, false) end
        end)
        b:Hide()
        f.rows[i] = b
    end
    f.hero = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.hero:SetWidth(PANEL_W - 28)
    f.hero:SetJustifyH("LEFT")
    f.hero:SetTextColor(1, 0.82, 0.29)
    f.hero2 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.hero2:SetWidth(PANEL_W - 28)
    f.hero2:SetJustifyH("LEFT")
    f.hero2:SetTextColor(0.75, 0.75, 0.8)
    f.heads = {}
    f.plan = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.plan:SetTextColor(0.45, 0.85, 1)
    f.plan:SetWidth(PANEL_W - 28)
    f.plan:SetJustifyH("LEFT")
    if f.plan.SetWordWrap then f.plan:SetWordWrap(true) end
    f.fund = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.fund:SetTextColor(0.95, 0.8, 0.35)
    f.fund:SetWidth(PANEL_W - 28)
    f.fund:SetJustifyH("LEFT")
    if f.fund.SetWordWrap then f.fund:SetWordWrap(false) end
    f.fund:Hide()
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.hint:SetTextColor(0.6, 0.9, 0.6)
    f.hint:SetWidth(PANEL_W - 28)
    f.hint:SetJustifyH("LEFT")
    if f.hint.SetWordWrap then f.hint:SetWordWrap(false) end
    f.hint:Hide()
    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.more:SetTextColor(0.65, 0.65, 0.7)
    f.groupBtn = CreateFrame("Frame", nil, f)
    f.groupBtn:SetSize(PANEL_W - 28, 16)
    f.groupBtn:EnableMouse(true)
    f.groupText = f.groupBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.groupText:SetPoint("LEFT", f.groupBtn, "LEFT", 0, 0)
    f.groupText:SetTextColor(1, 0.6, 0.29)
    f.groupBtn:SetScript("OnEnter", function(self)
        W.ShowTip(self, function(tt)
            tt:AddLine("Group and dungeon quests in your log", 1, 0.82, 0)
            local gl = M.groupList or {}
            table.sort(gl, function(a, b) return (a.left or 99) < (b.left or 99) end)
            for _, g in ipairs(gl) do
                local when = g.left == nil and "" or (g.left <= 0 and "  |cffff5050already grey|r" or (g.left <= 2 and ("  |cffff5050grey in " .. g.left .. " level" .. (g.left == 1 and "" or "s") .. "|r") or ("  |cff9a9aa5grey in " .. g.left .. " levels|r")))
                tt:AddLine(("[%s] %s%s"):format(tostring(g.lvl or "?"), tostring(g.name or "?"), when), 1, 1, 1)
            end
            tt:AddLine("Once a quest turns grey it pays almost no XP, so these are worth finishing before then, with a group.", 0.65, 0.65, 0.7, true)
        end)
    end)
    f.groupBtn:SetScript("OnLeave", function() W.HideTip() end)
    f.groupBtn:Hide()
    -- resize grip (bottom-left, because the list sits at the right edge): drag to make the whole list bigger or smaller
    local grip = CreateFrame("Frame", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 2, 2)
    grip:EnableMouse(true)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints(grip)
    grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip.tex:SetTexCoord(1, 0, 0, 1)
    grip.tex:SetAlpha(0.5)
    grip:SetScript("OnEnter", function(self)
        self.tex:SetAlpha(1)
        W.ShowTip(self, function(tt) tt:AddLine("Resize", 1, 0.82, 0); tt:AddLine("Drag to make the list bigger or smaller.", 0.9, 0.9, 0.9, true) end)
    end)
    grip:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.5); W.HideTip() end)
    grip:SetScript("OnMouseDown", function(self, b)
        if b ~= "LeftButton" then return end
        if InCombatLockdown and InCombatLockdown() then return end
        local ui = UIParent:GetEffectiveScale()
        self.cx0 = (GetCursorPosition()) / ui
        self.s0 = f:GetScale()
        self:SetScript("OnUpdate", function(g)
            local cx = (GetCursorPosition()) / ui
            local s = g.s0 * (1 + (g.cx0 - cx) / (PANEL_W * g.s0))
            s = math.max(0.7, math.min(1.8, floor(s * 20 + 0.5) / 20))
            if math.abs(s - f:GetScale()) < 0.001 then return end
            local old = f:GetScale()
            local r, t = f:GetRight(), f:GetTop()
            M.db.scale = s
            f:SetScale(s)
            if r and t then
                f:ClearAllPoints()
                f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", r * old / s, t * old / s)
            end
        end)
    end)
    grip:SetScript("OnMouseUp", function(self)
        self:SetScript("OnUpdate", nil)
        local p, _, rp, x, y = f:GetPoint()
        if p then M.db.pos = { p, rp, x, y } end
    end)
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -90)
    f.empty:SetWidth(PANEL_W - 28)
    f.empty:SetJustifyH("LEFT")
    f:SetScript("OnUpdate", function(_, dt) M:Tick(dt) end)
    f:Hide()
    return f
end

function M.Short(n)
    n = n or 0
    if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
    if n >= 1000 then return ("%dk"):format(floor(n / 1000 + 0.5)) end
    return tostring(floor(n))
end

function M:RowTip(row)
    local a = row.act
    W.ShowTip(row, function(tt)
        local more = IsShiftKeyDown and IsShiftKeyDown()      -- the short tooltip is the default; Shift adds the detail
        if a.kind == "pickup" then
            tt:AddLine("Pick up at " .. (a.title or "?"), 1, 0.82, 0)
            for _, q in ipairs(a.quests) do
                tt:AddLine(("|cff%s[%d]|r %s  ~%s XP"):format(colorFor(q.color), q.rec.lvl, q.rec.name, M.Short(q.xp)), 1, 1, 1)
            end
            if a.heldBack and a.heldBack > 0 then
                tt:AddLine(("  + %d more quest%s that need%s a found item (like a book): hidden until you have it"):format(a.heldBack, a.heldBack == 1 and "" or "s", a.heldBack == 1 and "s" or ""), 0.65, 0.65, 0.7)
            end
            for _, q in ipairs(a.quests) do
                local qf = q.rec and M.QuestFacts(q.rec.id)
                if qf and #qf.items > 0 then
                    for _, it in ipairs(qf.items) do
                        tt:AddLine(("  needs %s  (you have %d)"):format(it.name, it.have), it.have > 0 and 0.5 or 1, it.have > 0 and 0.9 or 0.6, it.have > 0 and 0.5 or 0.4)
                    end
                end
            end
        elseif a.kind == "flight" then
            tt:AddLine(a.title, 1, 0.82, 0)
            tt:AddLine("Talk to the flight master to learn the path. Every path you collect makes later trips one click.", 1, 1, 1, true)
            if a.loc and a.loc.npc then tt:AddLine(a.loc.npc, 0.8, 0.8, 0.85) end
        elseif a.kind == "hearth" then
            tt:AddLine(a.title, 1, 0.82, 0)
            tt:AddLine("Your hearthstone is bound somewhere else. Bind it at the inn of the town you quest around, so one hearth brings you back to the quests.", 1, 1, 1, true)
            if a.loc and a.loc.npc then tt:AddLine(a.loc.npc .. " (innkeeper)", 0.8, 0.8, 0.85) end
        elseif a.kind == "dungeon" then
            tt:AddLine("Dungeon run: " .. tostring(a.title), 1, 0.82, 0)
            if a.loc and a.loc.x then
                tt:AddLine(("Entrance: %s, %s (%s away). Click to set a waypoint."):format(tostring(a.title), tostring(a.where or "?"), fmtMin(a.minutes or 0)), 0.6, 0.85, 1, true)
            elseif a.known then
                tt:AddLine(("Instance: %s, in %s. The quest database has no door location for it."):format(tostring(a.title), tostring(a.where or "the open world")), 0.6, 0.85, 1, true)
            else
                tt:AddLine(("These quests are filed under %s, but the quest database does not say which dungeon they belong to. Check the quest text in your log."):format(tostring(a.where or a.title)), 1, 0.7, 0.4, true)
            end
            tt:AddLine("Quests in your log that this run finishes:", 0.8, 0.8, 0.85)
            for _, q in ipairs(a.quests) do tt:AddLine(("[%d] %s  ~%s XP"):format(q.rec.lvl or 0, q.rec.name, M.Short(q.xp)), 1, 1, 1) end
            if more then
                if a.chain then
                    tt:AddLine(("%d of these quests continue as a chain in the same dungeon. Relaxed counts the follow-ups as a bonus; Speedrun ignores them."):format(a.chain), 0.8, 0.8, 0.85, true)
                end
                local fb = M:FoodBuff()
                tt:AddLine("Before you go: " .. (fb == false and "|cffff9a4aeat for a food buff|r" or "food buff ok") .. ", repair gear, bring water and bandages.", 0.8, 0.9, 0.8, true)
            end
            tt:AddLine("Needs a group.", 1, 0.6, 0.3, true)
        elseif a.kind == "trainer" then
            tt:AddLine("Visit your class trainer", 1, 0.82, 0)
            tt:AddLine("You have new spells to learn. Spells are a bigger speed-up than almost anything a quest gives.", 1, 1, 1, true)
            if a.loc and a.loc.npc then tt:AddLine(a.loc.npc, 0.8, 0.8, 0.85) end
        else
            tt:AddLine(a.title or "?", 1, 0.82, 0)
            if a.kind == "unlock" then tt:AddLine("A class quest. These usually reward a spell or ability, so they are never skipped.", 0.6, 0.85, 1, true) end
            tt:AddLine(("Level %d quest, %s%s XP"):format(a.level or 0, a.measured and "" or "about ", M.Short(a.xp)), 1, 1, 1)
            if more and a.hard and (M.level or 0) > 0 then
                local why = a.diff and a.diff.why or (("%d levels above you"):format((a.level or 0) - M.level))
                tt:AddLine(("Harder than it looks: %s. Expect deaths and a longer fight, so it is ranked lower than its XP suggests."):format(why), 1, 0.6, 0.4, true)
            end
            if a.loc and a.loc.npc then tt:AddLine(a.loc.npc, 0.8, 0.8, 0.85) end
            if a.missing then tt:AddLine("You do not have " .. table.concat(a.missing, ", ") .. " yet, so this is ranked lower until you do.", 1, 0.6, 0.4, true) end
        end
        -- party members on the same quest
        if a.rec and a.kind ~= "pickup" and a.kind ~= "unlock" and a.kind ~= "dungeon" and a.kind ~= "trainer" and a.kind ~= "flight" and a.kind ~= "hearth" then
            local pn, pt, on, off = M.PartyOnQuest(a.rec.id)
            if pt > 0 then
                if pn > 0 then tt:AddLine("Party on this quest: " .. table.concat(on, ", "), 0.5, 0.9, 0.5, true) end
                if #off > 0 then tt:AddLine("Not on it: " .. table.concat(off, ", "), 0.7, 0.7, 0.75, true) end
            end
        end
        -- what the quest asks for, straight from your quest log (read-only), so you can judge it before you walk there
        local qid = a.rec and a.rec.id
        if more and qid and a.kind ~= "pickup" and a.kind ~= "unlock" and a.kind ~= "trainer" and a.kind ~= "dungeon" and a.kind ~= "flight" and a.kind ~= "hearth" then
            local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, qid)
            if type(objs) == "table" and #objs > 0 then
                tt:AddLine("What it needs:", 0.8, 0.8, 0.85)
                for _, o in ipairs(objs) do
                    local txt = type(o.text) == "string" and o.text or nil
                    if txt and txt ~= "" then
                        local need, have = tonumber(o.numRequired) or 0, tonumber(o.numFulfilled) or 0
                        local done = o.finished or (need > 0 and have >= need)
                        if done then tt:AddLine("  " .. txt, 0.45, 0.9, 0.5, true) else tt:AddLine("  " .. txt, 1, 1, 1, true) end
                    end
                end
            end
        end
        if more and qid and a.kind ~= "pickup" and a.kind ~= "unlock" and a.kind ~= "trainer" and a.kind ~= "dungeon" and a.kind ~= "flight" and a.kind ~= "hearth" then
            local how = M.HowTo(qid)
            if #how > 0 then
                tt:AddLine("How to do it:", 0.8, 0.8, 0.85)
                for _, h in ipairs(how) do tt:AddLine("  " .. h, 1, 0.93, 0.7, true) end
            end
        end
        -- Rank: where this sits on your list and how its pace compares with the best pick, in plain numbers
        local topA = M.ranked and M.ranked[1]
        local ratio = (topA and (topA.score or 0) > 0 and a.score) and (a.score / topA.score) or nil
        tt:AddLine(" ")
        if more and ratio and M.ranked then
            local pos
            for i, r in ipairs(M.ranked) do if r == a then pos = i; break end end
            if pos == 1 then
                tt:AddDoubleLine("Your list", "|cff74e07fBest pick right now|r", 1, 0.82, 0.29)
            elseif pos then
                tt:AddDoubleLine("Your list", ("|cffffffff#%d of %d|r  |cff9a9aa5(%d%% as fast as #1)|r"):format(pos, #M.ranked, floor(ratio * 100 + 0.5)), 1, 0.82, 0.29)
            end
        end
        tt:AddLine(("%s away"):format(fmtMin(a.minutes or 0)), 0.8, 0.8, 0.85)
        local why = {}
        if a.kind == "turnin" then why[#why + 1] = "ready to hand in" end
        if a.batch then why[#why + 1] = ("waiting: %d more of your quests hand in here"):format(a.batch) end
        if a.near then why[#why + 1] = "on the way" end
        if a.rem and a.rem < 0.6 and a.kind == "objective" then why[#why + 1] = "already partly done" end
        if (a.minutes or 99) <= 5 then why[#why + 1] = "close by" end
        if a.rate and M.liveRate and a.rate >= M.liveRate * 1.1 then why[#why + 1] = "beats your current XP rate" end
        if a.group then why[#why + 1] = "needs a group, so it ranks lower while you are solo" end
        if more and #why > 0 then tt:AddLine("Why: " .. table.concat(why, ", "), 0.7, 0.85, 0.7, true) end
        if more and a.rate then tt:AddLine(("Doing just this earns about %s XP per hour."):format(M.Short(a.rate)), 0.65, 0.85, 1, true) end
        if more then
            tt:AddLine(" ")
            tt:AddLine("The numbers behind it", 0.8, 0.8, 0.85)
            tt:AddLine(("Value %d, score %.0f. The score is XP, weighed by distance, effort and your pace; the percentage on the list line compares it with your best pick."):format(a.value or 0, a.score or 0), 0.6, 0.6, 0.66, true)
            if M.liveRate then tt:AddLine(("You are earning about %s XP per hour right now."):format(M.Short(M.liveRate)), 0.6, 0.6, 0.66, true) end
            if (M.restedFrac or 0) > 0 and a.kind == "objective" and (a.kills or 0) > 0 then tt:AddLine(("Rested XP: kills in this quest pay double until it runs out (%d%% of a level)."):format(floor(M.restedFrac * 100)), 0.65, 0.85, 1, true) end
            if a.aoe then tt:AddLine("Your class clears packs well, so this kill quest is ranked a little faster.", 0.65, 0.85, 1, true) end
        else
            tt:AddLine("Hold Shift for details.", 0.45, 0.45, 0.5)
        end
        if a.kind == "pickup" or a.kind == "unlock" or a.kind == "trainer" or a.kind == "dungeon" or a.kind == "flight" or a.kind == "hearth" then
            tt:AddLine("Click to set a map waypoint. Right-click for quest details and more.", 0.6, 0.9, 0.6)
        else
            tt:AddLine("Click to open it in your quest log. Right-click for quest details, waypoint and abandon.", 0.6, 0.9, 0.6)
        end
    end)
end

-- Quest details: Evertally's own small window (the game's quest log is never touched). Facts come from the quest
-- database on this PC plus, when the quest is in your log, its live objectives. Read-only.
-- Plain "how do I actually do this" hints from the quest database: the item you must bring or use, where it comes
-- from, and any hidden step (use X at Y). Read-only; returns {} when nothing is known.

-- ---------------------------------------------------------------------------
-- Map circles: bright, numbered, coloured circles on the world map over where each quest's kills / items / objects
-- are (from the quest database, so it works for quests you have not picked up). One colour per quest, a legend on the
-- map to hide any of them. Draws only on the map frame; read-only.
-- ---------------------------------------------------------------------------
-- the quest name in a circle tooltip uses the difficulty colour, exactly as in the game's quest log
local DIFF_COL = { red = { 1, 0.2, 0.18 }, orange = { 1, 0.5, 0.1 }, yellow = { 1, 0.82, 0.1 }, green = { 0.25, 0.85, 0.25 }, grey = { 0.62, 0.62, 0.62 } }
local colCache = {}
function M.AreaColor(q) return { 0.25, 0.55, 1 } end      -- the circles themselves stay the game's quest-area blue
function M.DiffColor(q)
    local lv = (M.level or (UnitLevel and UnitLevel("player")) or 1)
    local ck = q.qid .. ":" .. lv
    if colCache[ck] then return colCache[ck] end
    local c = M.AreaColor1(q, lv)
    colCache[ck] = c
    return c
end
function M.AreaColor1(q, lv)
    -- the game's own quest colours, by how far the quest is above or below you
    local z = Z()
    local dif = "yellow"
    if z and z.Difficulty and q.lvl and q.lvl > 0 then
        local ok, r = pcall(z.Difficulty, q.lvl, lv)
        if ok and r then dif = r end
    end
    return DIFF_COL[dif] or DIFF_COL.yellow
end
local PALETTE = { {1, 0.15, 0.1}, {1, 0.6, 0.0}, {0.1, 0.9, 0.15}, {1, 0.1, 0.85}, {1, 1, 0.1}, {0.55, 0.25, 1}, {0.0, 0.8, 0.55}, {1, 0.45, 0.45}, {0.8, 0.8, 0.8}, {0.6, 0.8, 0.2} }

-- circles for one quest: { [area] = { {x,y,r,n}, ... } }
function M.AreaBlobsAll(rec)
    local z = Z()
    local ix = z and z.index
    local lib = ix and ix.lib
    if not (rec and lib and lib.Quest and lib.Quest.Get) then return nil end
    local byArea = {}
    local function addPts(sp, lbl, item, turn)
        if type(sp) ~= "table" then return end
        for area, list in pairs(sp) do
            if type(list) == "table" then
                for _, pt in ipairs(list) do
                    if pt[1] and pt[1] >= 0 then
                        local t = byArea[area]; if not t then t = {}; byArea[area] = t end
                        t[#t + 1] = { pt[1], pt[2], lbl, item, turn }
                    end
                end
            end
        end
    end
    local function addSpawns(entity, id, fmt, item, turn)
        local nm = nameOf(lib, entity, id) or "?"
        addPts(spawnsOf(lib, entity, id), fmt and fmt:format(nm) or nm, item, turn)
    end
    local function itemSources(id, kind)
        if not (lib.Item and lib.Item.Get) then return end
        local itn = nameOf(lib, "Item", id) or "the item"
        local item = { id = id, kind = kind, name = itn }
        local okD, drops = pcall(lib.Item.Get, id, "npcDrops")
        if okD and type(drops) == "table" then for i = 1, min(8, #drops) do addSpawns("Npc", drops[i], "%s (drops " .. itn .. ")", item) end end
        local okO, od = pcall(lib.Item.Get, id, "objectDrops")
        if okO and type(od) == "table" then for i = 1, min(4, #od) do addSpawns("Object", od[i], "%s (contains " .. itn .. ")", item) end end
        local okV, vs = pcall(lib.Item.Get, id, "vendors")
        if okV and type(vs) == "table" then for i = 1, min(3, #vs) do addSpawns("Npc", vs[i], "%s (sells " .. itn .. ")", item) end end
    end
    local ok, obj = pcall(lib.Quest.Get, rec.id, "objectives")
    if ok and type(obj) == "table" then
        for _, e in ipairs(obj[1] or {}) do local id = type(e) == "table" and e[1] or e; if id then addSpawns("Npc", id, "Kill %s") end end
        for _, e in ipairs(obj[2] or {}) do local id = type(e) == "table" and e[1] or e; if id then addSpawns("Object", id, "Find %s") end end
        for _, e in ipairs(obj[3] or {}) do local id = type(e) == "table" and e[1] or e; if id then itemSources(id, "obj") end end
    end
    local okR, req = pcall(lib.Quest.Get, rec.id, "requiredSourceItems")
    if okR and type(req) == "table" then for _, id in ipairs(req) do itemSources(id, "src") end end
    local okX, ex = pcall(lib.Quest.Get, rec.id, "extraObjectives")
    if okX and type(ex) == "table" then
        for _, e in ipairs(ex) do
            if type(e) == "table" then
                local lbl = type(e[3]) == "string" and e[3] or nil
                addPts(type(e[1]) == "table" and e[1] or nil, lbl)
                local ref = type(e[5]) == "table" and e[5][1]
                if type(ref) == "table" then
                    local f2 = lbl
                    addSpawns(ref[1] == "object" and "Object" or "Npc", ref[2], f2)
                end
            end
        end
    end
    local okS, sb = pcall(lib.Quest.Get, rec.id, "startedBy")
    if okS and type(sb) == "table" then
        for i, id in ipairs(type(sb[1]) == "table" and sb[1] or {}) do if i <= 3 then addSpawns("Npc", id, "Pick up from %s") end end
        for i, id in ipairs(type(sb[2]) == "table" and sb[2] or {}) do if i <= 2 then addSpawns("Object", id, "Pick up from %s") end end
    end
    local okF, fin = pcall(lib.Quest.Get, rec.id, "finishedBy")
    if okF and type(fin) == "table" then
        for i, id in ipairs(type(fin[1]) == "table" and fin[1] or {}) do if i <= 3 then addSpawns("Npc", id, "Turn in to %s", nil, true) end end
        for i, id in ipairs(type(fin[2]) == "table" and fin[2] or {}) do if i <= 2 then addSpawns("Object", id, "Turn in to %s", nil, true) end end
    end
    local out, any = {}, false
    for area, pts in pairs(byArea) do
        local cells = {}
        for _, pt in ipairs(pts) do
            local k = (pt[5] and "T" or ((type(pt[3]) == "string" and pt[3]:find("^Pick up from ")) and "P" or "")) .. floor(pt[1] / 7) .. ":" .. floor(pt[2] / 7)
            local c = cells[k]
            if not c then c = { sx = 0, sy = 0, n = 0, minx = pt[1], maxx = pt[1], miny = pt[2], maxy = pt[2], names = {}, nameList = {}, items = {}, other = false }; cells[k] = c end
            if pt[4] then c.items[pt[4].id] = pt[4] else c.other = true end
            if pt[3] and not c.names[pt[3]] then
                c.names[pt[3]] = true; c.nameList[#c.nameList + 1] = pt[3]
                local rk, tag = 0, nil
                local item = pt[3]:match("%(drops (.-)%)$")
                if pt[3]:match("^Pick up from ") then rk, tag = 6, "Pick up here"
                elseif pt[3]:match("^Turn in to ") then rk, tag = 6, "Turn in here"
                elseif item then rk, tag = 3, "Farm " .. item
                elseif pt[3]:match("%(sells (.-)%)$") then rk, tag = 2, "Buy " .. pt[3]:match("%(sells (.-)%)$")
                elseif pt[3]:match("%(contains (.-)%)$") then rk, tag = 2, "Open for " .. pt[3]:match("%(contains (.-)%)$")
                elseif pt[3]:match("^Kill ") then rk, tag = 2, "Kill"
                elseif pt[3]:match("^Find ") then rk, tag = 2, "Find"
                else rk, tag = 4, "Do here" end
                if pt[3]:find("^Use") then rk, tag = 5, "Use here" end
                if rk > (c.rk or 0) then c.rk, c.tag = rk, tag end
            end
            c.sx, c.sy, c.n = c.sx + pt[1], c.sy + pt[2], c.n + 1
            c.minx, c.maxx = min(c.minx, pt[1]), max(c.maxx, pt[1]); c.miny, c.maxy = min(c.miny, pt[2]), max(c.maxy, pt[2])
        end
        local blobs = {}
        for _, c in pairs(cells) do
            blobs[#blobs + 1] = { x = c.sx / c.n, y = c.sy / c.n, r = max(1.8, (max(c.maxx - c.minx, c.maxy - c.miny) / 2) + 1.3), n = c.n, names = c.nameList, tag = c.tag, rk = c.rk or 0, items = c.items, srcOnly = (not c.other) and next(c.items) ~= nil }
        end
        -- merge circles that touch or overlap into one bigger area, so a quest reads as a few clean regions
        local merged = true
        while merged do
            merged = false
            for i = 1, #blobs do
                local a = blobs[i]
                if a then
                    for j = i + 1, #blobs do
                        local b = blobs[j]
                        if b then
                            local dist = sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
                            local reach = max(a.r + sqrt(((a.x * a.n + b.x * b.n) / (a.n + b.n) - a.x) ^ 2 + ((a.y * a.n + b.y * b.n) / (a.n + b.n) - a.y) ^ 2), b.r + sqrt(((a.x * a.n + b.x * b.n) / (a.n + b.n) - b.x) ^ 2 + ((a.y * a.n + b.y * b.n) / (a.n + b.n) - b.y) ^ 2))
                            if dist < (a.r + b.r) * 0.85 and reach <= 8.5 and a.rk < 5 and b.rk < 5 and ((a.n > 2 and b.n > 2) or dist < 1.5) then
                                local n = a.n + b.n
                                local nx, ny = (a.x * a.n + b.x * b.n) / n, (a.y * a.n + b.y * b.n) / n
                                local r = max(a.r + sqrt((nx - a.x) ^ 2 + (ny - a.y) ^ 2), b.r + sqrt((nx - b.x) ^ 2 + (ny - b.y) ^ 2))
                                local hi = (b.rk > a.rk) and b or a
                                local names, seenN = {}, {}
                                for _, nm in ipairs(a.names) do if not seenN[nm] then seenN[nm] = true; names[#names + 1] = nm end end
                                for _, nm in ipairs(b.names) do if not seenN[nm] then seenN[nm] = true; names[#names + 1] = nm end end
                                local its = {}
                                for id2, v2 in pairs(a.items or {}) do its[id2] = v2 end
                                for id2, v2 in pairs(b.items or {}) do its[id2] = v2 end
                                blobs[i] = { x = nx, y = ny, r = min(r, 9), n = n, names = names, tag = hi.tag, rk = hi.rk, items = its, srcOnly = (a.srcOnly and b.srcOnly) and true or false }
                                blobs[j] = false
                                a = blobs[i]; merged = true
                            end
                        end
                    end
                end
            end
            local keep = {}
            for _, b in ipairs(blobs) do if b then keep[#keep + 1] = b end end
            blobs = keep
        end
        table.sort(blobs, function(x, y) if x.rk ~= y.rk then return x.rk > y.rk end return x.n > y.n end)
        for i = #blobs, 11, -1 do blobs[i] = nil end
        out[area] = blobs; any = true
    end
    return any and out or nil
end

-- kept for tests and the single-area callers
function M.AreaBlobs(rec, area)
    local all = M.AreaBlobsAll(rec)
    return all and all[area] or nil
end

local areaLbl2 = {}
local areaTex, areaLbl, areaBtn, areaState, areaLegend, areaFrame = {}, {}, {}, nil, nil, nil
local blobCache = {}
local function clearAreas()
    for _, b in ipairs(areaBtn) do b:Hide() end
    for _, t in ipairs(areaTex) do t:Hide(); if t.bang then t.bang:Hide(); if t.bang2 then t.bang2:Hide() end end; if t.dots then for _, dt in ipairs(t.dots) do dt:Hide() end end end
    for _, l in ipairs(areaLbl) do l:Hide() end
    for _, l in ipairs(areaLbl2) do l:Hide() end
    if areaLegend then areaLegend:Hide() end
    if M.mapSwitch then M.mapSwitch:Hide() end
end

local function areaMapFor(area)
    local z = Z()
    if not (z and z.index) then return nil end
    local ok, m = pcall(function() return z.Travel and z.Travel.MapFor and z.Travel:MapFor(area) end)
    if ok and m then return m end
    return z.index.areaToMap and z.index.areaToMap[area]
end

local function hiddenSet() M.db.mapHidden = M.db.mapHidden or {}; return M.db.mapHidden end

local function legendRefresh(canvas, shown)
    if not areaLegend then
        local f = CreateFrame("Frame", nil, WorldMapFrame)
        f:SetFrameStrata("HIGH")
        f:SetSize(190, 20)
        f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetColorTexture(0, 0, 0, 0.6)
        f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -4); f.head:SetText("Compass circles (click to hide)")
        f.rows = {}
        areaLegend = f
    end
    local f = areaLegend
    f:SetParent(WorldMapFrame); f:ClearAllPoints(); f:SetPoint("TOPLEFT", canvas, "TOPLEFT", 6, -6); f:Show()
    for i, q in ipairs(shown) do
        local r = f.rows[i]
        if not r then
            r = CreateFrame("Button", nil, f)
            r:SetSize(186, 14)
            r.sw = r:CreateTexture(nil, "OVERLAY"); r.sw:SetSize(10, 10); r.sw:SetPoint("LEFT", r, "LEFT", 2, 0)
            r.tx = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.tx:SetPoint("LEFT", r.sw, "RIGHT", 4, 0); r.tx:SetWidth(168); r.tx:SetJustifyH("LEFT")
            r:SetScript("OnClick", function(self)
                if not self.qid then return end
                local h = hiddenSet(); h[self.qid] = (not h[self.qid]) or nil
                M:RedrawAreas()
            end)
            f.rows[i] = r
        end
        r.qid = q.qid
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4 - i * 15)
        r.sw:SetColorTexture(M.DiffColor(q)[1], M.DiffColor(q)[2], M.DiffColor(q)[3], q.hidden and 0.25 or 1)
        r.tx:SetText(("%d  %s"):format(i, q.name or "?"))
        if q.hidden then r.tx:SetTextColor(0.5, 0.5, 0.5) else r.tx:SetTextColor(1, 1, 1) end
        r:Show()
    end
    for i = #shown + 1, #f.rows do f.rows[i]:Hide() end
    f:SetHeight(8 + 15 * (#shown + 1))
end

-- the tooltip for a circle: what the quest is, what it needs, what is at this spot, and where the missing item comes from
local function circleTip(tt, q, b)
    local c = M.DiffColor(q)
    tt:AddLine(("[%s] %s"):format(tostring(q.lvl or "?"), tostring(q.name or "?")), c[1], c[2], c[3])
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, q.qid)
    if type(objs) == "table" and #objs > 0 then
        for _, o in ipairs(objs) do
            if type(o.text) == "string" and o.text ~= "" then
                if o.finished then tt:AddLine(o.text, 0.45, 0.9, 0.5, true) else tt:AddLine(o.text, 1, 1, 1, true) end
            end
        end
    end
    if b and b.names and #b.names > 0 then
        tt:AddLine(" ")
        tt:AddLine("Around here:", 0.8, 0.8, 0.85)
        for i = 1, min(5, #b.names) do tt:AddLine("  " .. b.names[i], 1, 1, 1, true) end
    end
    local how = M.HowTo(q.qid)
    if #how > 0 then
        tt:AddLine(" ")
        tt:AddLine("How to do it:", 0.8, 0.8, 0.85)
        for _, h in ipairs(how) do tt:AddLine("  " .. h, 1, 0.93, 0.7, true) end
    end
    local inLog = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and (call(C_QuestLog.GetLogIndexForQuestID, q.qid) or 0) > 0
    tt:AddLine(" ")
    tt:AddLine((inLog and "Click: open it in your quest log." or "Not in your quest log yet.") .. "  Right-click: options.", 0.55, 0.55, 0.6)
end

function M:HoverQuest(act)
    local set
    if act then
        set = {}
        if act.rec and act.rec.id then set[act.rec.id] = true end
        if act.quests then for _, q in ipairs(act.quests) do if q.rec and q.rec.id then set[q.rec.id] = true end end end
        if next(set) == nil then set = nil end
    end
    M.hover = set
    if areaState and WorldMapFrame and WorldMapFrame:IsShown() then
        local need = false
        if set then for qid in pairs(set) do if not (M.drawnQ and M.drawnQ[qid]) then need = true end end end
        if need or not set then M:RedrawAreas() else M.SetGlow(M.glow) end
    end
end

-- where a quest stands right now: on your log, ready to hand in, and which item objectives are done
local statusCache = {}
function M.AreaStatus(qid)
    if not M.statusCaching then return M.AreaStatus1(qid) end
    local c = statusCache[qid]
    if c then return c end       -- the map asks several times in one redraw
    c = M.AreaStatus1(qid)
    statusCache[qid] = c
    return c
end
function M.AreaStatus1(qid)
    local st = { inLog = false, complete = false, done = {} }
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, qid)
    local onq = call(C_QuestLog and C_QuestLog.IsOnQuest, qid)
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        -- the quest log's own index is the reliable answer; objectives can come back for quests you have not taken
        st.inLog = (call(C_QuestLog.GetLogIndexForQuestID, qid) or 0) > 0
        if not st.inLog then objs = nil end
    else
        st.inLog = (onq and true) or (type(objs) == "table" and #objs > 0)
    end
    if st.inLog then st.complete = isComplete(qid) end
    if type(objs) == "table" then
        for _, o in ipairs(objs) do
            local fin = o.finished or ((tonumber(o.numRequired) or 0) > 0 and (tonumber(o.numFulfilled) or 0) >= (tonumber(o.numRequired) or 0))
            if fin and type(o.text) == "string" then st.done[#st.done + 1] = o.text:lower() end
        end
    end
    return st
end

local function itemSatisfied(it, st)
    if it.kind == "obj" then
        local nm = (it.name or ""):lower()
        if nm == "" then return false end
        for _, t in ipairs(st.done) do if t:find(nm, 1, true) then return true end end
        return false
    end
    if (M.ItemHave(it.id) or 0) > 0 then return true end
    return false
end

-- only the circles that still matter: nothing to farm or buy for an item you already have, and once the quest is
-- ready to hand in, just the place to hand it in
function M.VisibleBlobs(qid, blobs)
    local st = M.AreaStatus(qid)
    local out = {}
    if not st.inLog then
        -- not taken yet: the only thing to do is go and pick it up
        for _, b in ipairs(blobs) do if b.tag == "Pick up here" then out[#out + 1] = b end end
        if #out > 0 then return out end
    end
    for _, b in ipairs(blobs) do
        local show = true
        if b.tag == "Pick up here" then
            show = false
        elseif b.tag == "Turn in here" then
            show = st.inLog and st.complete
        elseif st.inLog and st.complete then
            show = false
        elseif b.srcOnly and b.items and next(b.items) then
            local all = true
            for _, it in pairs(b.items) do if not itemSatisfied(it, st) then all = false; break end end
            if all then show = false end
        end
        if show then out[#out + 1] = b end
    end
    return out
end

-- a short fingerprint of those facts, so the circles are redrawn when they change
function M.AreaSig(qid)
    local st = M.AreaStatus(qid)
    return (st.inLog and "L" or "") .. (st.complete and "C" or "") .. #st.done
end

-- lighting a quest up must be cheap (it runs as the mouse moves): only colours change, nothing is rebuilt
function M.SetGlow(qid)
    M.glow = qid
    local lit = M.glow or M.hover
    for _, t in ipairs(areaTex) do
        if t.qid and t:IsShown() and t.fillCol then
            local glow = (M.glow == t.qid) or (M.hover and M.hover[t.qid]) and true or false
            local other = lit and not glow
            local c = t.fillCol
            t:SetVertexColor(c[1], c[2], c[3], glow and 0.42 or (other and 0.07 or t.fillBase))
            if t.dots and not t.useRing then
                local r = t.ringCol
                local a = glow and 1 or (other and 0.15 or t.ringBase)
                for _, dt in ipairs(t.dots) do if dt:IsShown() then dt:SetVertexColor(r[1], r[2], r[3], a) end end
            end
        end
    end
end

local function drawAreas()
    -- no work on the world map in combat: the game builds its own map pins then, and anything we touch can make it refuse ("blocked because of taint")
    if ns.Off and ns.Off("map") then return end
    if InCombatLockdown and InCombatLockdown() then M.areaWait = true; return end
    for _, b in ipairs(areaBtn) do b:Hide() end
    for _, t in ipairs(areaTex) do t:Hide(); if t.bang then t.bang:Hide(); if t.bang2 then t.bang2:Hide() end end; if t.dots then for _, dt in ipairs(t.dots) do dt:Hide() end end end
    for _, l in ipairs(areaLbl) do l:Hide() end
    for _, l in ipairs(areaLbl2) do l:Hide() end
    local st = areaState
    if M.mapSwitch then M.mapSwitch:Hide() end
    if not st or #st.quests == 0 then M.areaDbg = "no quests chosen (none of the listed quests has known spots)"; if areaLegend then areaLegend:Hide() end return end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then M.areaDbg = "map closed; quests ready: " .. #st.quests; return end
    local cur = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas() or (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child)
    if not canvas then M.areaDbg = "no map canvas found"; return end
    if not areaFrame then
        areaFrame = CreateFrame("Frame", nil, canvas)
    end
    areaFrame:SetParent(canvas); areaFrame:SetAllPoints(canvas)
    areaFrame:SetFrameStrata("HIGH")      -- the map's explored-area art sits above a MEDIUM overlay and hid circles on the left side
    areaFrame:SetFrameLevel((canvas:GetFrameLevel() or 1) + 40)
    areaFrame:Show()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local ti, drawn, shown = 0, 0, {}
    M.useDbg = nil; M.tagDbg = {}
    local labeled = {}
    statusCache = {}; M.statusCaching = true
    local drawnQ = {}
    M.drawnQ = drawnQ
    -- keep the map readable: circles for the best few quests you are working on; the rest wait until you hover their row
    -- on the list (or switch "show every quest" on). The "!" marks of quests you have not taken are always shown.
    local focus, nFocus, nHeld = {}, 0, 0
    local maxFocus = tonumber(M.db and M.db.mapFocus) or 3
    for qi2, q2 in ipairs(st.quests) do
        local inl = M.AreaStatus(q2.qid).inLog
        if not inl then focus[qi2] = true
        else focus[qi2] = true end
    end
    nHeld = 0
    for qi, q in ipairs(st.quests) do
        local hidden = hiddenSet()[q.qid] and true or false
        local glow = (M.glow == q.qid) or (M.hover and M.hover[q.qid]) and true or false     -- the quest under the mouse
        local dimmed = not (focus[qi] or glow)
        local col = M.AreaColor(q)
        local other = (M.glow or M.hover) and not glow        -- something else is lit: keep this one quiet
        local here = false
        for area, blobs in pairs(q.areas) do
            if areaMapFor(area) == cur then
                here = true
                if not hidden and not dimmed then
                    local vis = M.VisibleBlobs(q.qid, blobs)
                    if not (M.db and M.db.mapAll) then
                        -- the game's own map already draws where to kill things; Evertally only marks what it leaves out
                        local keepB = {}
                        for _, b0 in ipairs(vis) do
                            local tg = b0.tag or ""
                            if tg == "Pick up here" or tg == "Use here" or tg == "Do here" or tg == "Find" or tg:find("^Open for") or tg:find("^Buy") then keepB[#keepB + 1] = b0
                            else nHeld = nHeld + 1 end
                        end
                        vis = keepB
                    end
                    for _, b in ipairs(vis) do
                        ti = ti + 1
                        local t = areaTex[ti]
                        if not t then
                            t = areaFrame:CreateTexture(nil, "OVERLAY")
                            t:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")      -- a clean filled disc
                            areaTex[ti] = t
                            t.dots = {}
                            local l = areaFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
                            pcall(l.SetFont, l, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 18, "OUTLINE")
                            areaLbl[ti] = l
                            local l2 = areaFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                            pcall(l2.SetFont, l2, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 12, "THICKOUTLINE")
                            areaLbl2[ti] = l2
                        end
                        local d = max(((b.n or 3) <= 2 and 0.03 or 0.045) * w, b.r * 2 / 100 * w) * 1.1
                        t:ClearAllPoints(); t:SetSize(d, d)
                        t:SetPoint("CENTER", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h)
                        t:SetVertexColor(col[1], col[2], col[3], glow and 0.42 or (other and 0.07 or ((b.tag == "Use here" or b.tag == "Turn in here") and 0.4 or 0.15)))
                        t:SetDrawLayer("OVERLAY", 1)
                        t.qid, t.fillBase, t.ringBase = q.qid, ((b.tag == "Use here" or b.tag == "Turn in here") and 0.4 or 0.15), 0.5
                        t.fillCol, t.ringCol = col, { min(1, col[1] * 0.6 + 0.4), min(1, col[2] * 0.6 + 0.4), min(1, col[3] * 0.6 + 0.4) }
                        t.useRing = (b.tag == "Use here") and 1 or nil
                        drawnQ[q.qid] = true
                        t:Show()
                        do   -- crisp edge: a ring of small dots round the soft fill
                            local cx, cy = b.x / 100 * w, -(b.y / 100) * h
                            local ds = max(2, d * (glow and 0.03 or 0.016))
                            local nd = max(30, min(120, floor(3.14159 * d / (ds * 0.55))))
                            local use = b.tag == "Use here"
                            for k = 1, nd do
                                local dt = t.dots[k]
                                if not dt then dt = areaFrame:CreateTexture(nil, "OVERLAY"); dt:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask"); t.dots[k] = dt end
                                local ang = (k - 1) / nd * 6.2832
                                dt:ClearAllPoints(); dt:SetSize(ds, ds)
                                dt:SetPoint("CENTER", canvas, "TOPLEFT", cx + math.cos(ang) * d / 2, cy + math.sin(ang) * d / 2)
                                if use then dt:SetVertexColor(1, 1, 1, 1) elseif b.tag == "Pick up here" then dt:SetVertexColor(1, 0.85, 0.1, 1) else dt:SetVertexColor(min(1, col[1] * 0.6 + 0.4), min(1, col[2] * 0.6 + 0.4), min(1, col[3] * 0.6 + 0.4), glow and 1 or (other and 0.15 or 0.5)) end
                                dt:SetDrawLayer("OVERLAY", 2); dt:Show()
                            end
                            for k = nd + 1, #t.dots do t.dots[k]:Hide() end
                        end
                        local l = areaLbl[ti]
                        l:ClearAllPoints(); l:SetPoint("CENTER", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h)
                        l:SetText(""); l:SetTextColor(1, 1, 1); l:SetDrawLayer("OVERLAY", 7); l:Show()
                        local l2 = areaLbl2[ti]
                        l2:ClearAllPoints(); l2:SetPoint("TOP", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h - d * 0.32)
                        local lk = tostring(q.qid) .. "|" .. tostring(b.tag)
                        if b.tag == "Pick up here" then l2:SetText("! PICK UP"); l2:SetTextColor(1, 0.85, 0.1)
                        elseif b.tag == "Turn in here" then l2:SetText("TURN IN"); l2:SetTextColor(0.45, 1, 0.5)
                        elseif b.tag == "Use here" then l2:SetText("USE HERE"); l2:SetTextColor(1, 0.95, 0.3)
                        elseif labeled[lk] then l2:SetText("")          -- one label per kind of spot is enough; the rest are the same thing
                        else
                            labeled[lk] = true
                            -- one named target (a single NPC that drops what you need): say who it is
                            local who = (b.names and #b.names == 1) and tostring(b.names[1]):match("^(.-) %%(drops ") or nil
                            l2:SetText(glow and (who or b.tag or "") or ""); l2:SetTextColor(1, 1, 1)      -- names only on the quest under the mouse
                        end
                        l2:SetDrawLayer("OVERLAY", 7); l2:Show()
                        local isPick = b.tag == "Pick up here"
                        if isPick then
                            -- an unaccepted quest is just the game's own "quest available" mark at the quest giver: no circle, no label
                            t:Hide(); for _, dt in ipairs(t.dots) do dt:Hide() end
                            l:SetText(""); l2:SetText("")
                            if not t.bang then t.bang = areaFrame:CreateTexture(nil, "OVERLAY"); t.bang:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon") end
                            local bs = max(26, 0.03 * w)
                            t.bang:ClearAllPoints(); t.bang:SetSize(bs, bs)
                            t.bang:SetPoint("CENTER", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h)
                            t.bang:SetVertexColor(0.82, 0.78, 0.7, 1)      -- a touch darker than the game's own mark
                            t.bang:SetDrawLayer("OVERLAY", 7); t.bang:Show()
                            -- a second copy added on top (additive blending) makes the mark glow brighter
                            if not t.bang2 then t.bang2 = areaFrame:CreateTexture(nil, "OVERLAY"); t.bang2:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon"); t.bang2:SetBlendMode("ADD") end
                            t.bang2:ClearAllPoints(); t.bang2:SetSize(bs, bs)
                            t.bang2:SetPoint("CENTER", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h)
                            t.bang2:SetVertexColor(1, 1, 1, 0)
                            t.bang2:SetDrawLayer("OVERLAY", 7); t.bang2:Show()
                            d = bs / 0.6
                        elseif t.bang then t.bang:Hide(); if t.bang2 then t.bang2:Hide() end end
                        drawn = drawn + 1
                        M.tagDbg[#M.tagDbg + 1] = ("q%d:%s@%.0f,%.0f"):format(qi, tostring(b.tag), b.x, b.y)
                        if b.tag == "Use here" then M.useDbg = ("use-here circle #%d at %.1f,%.1f d=%.0f shown=%s w=%s alpha=%s"):format(ti, b.x, b.y, d, tostring(t:IsShown()), tostring(t:GetWidth()), tostring(t:GetAlpha())) end
                        local bt = areaBtn[ti]
                        if not bt then
                            bt = CreateFrame("Button", nil, areaFrame)
                            bt:SetScript("OnEnter", function(self)
                                M.SetGlow(self.q.qid)
                                W.ShowTip(self, function(tt) circleTip(tt, self.q, self.b) end)
                            end)
                            bt:SetScript("OnLeave", function() W.HideTip(); M.SetGlow(nil) end)
                            bt:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                            bt.evRight = true
                            bt:SetScript("OnClick", function(self, btn)
                                local z = Z()
                                if btn == "RightButton" then M:CircleMenu(self); return end
                                if z and z.OpenQuest and not z:OpenQuest(self.q.qid) then ns:Print("That quest is not in your quest log yet.") end
                            end)
                            areaBtn[ti] = bt
                        end
                        bt.q, bt.b, bt.area = q, b, area
                        bt:SetFrameStrata("HIGH"); bt:SetFrameLevel((areaFrame:GetFrameLevel() or 1) + 5 + max(0, 60 - floor(d / 8)))      -- smaller circles sit on top so they can still be reached
                        bt:ClearAllPoints(); bt:SetSize(max(22, d), max(22, d))
                        bt:SetPoint("CENTER", canvas, "TOPLEFT", b.x / 100 * w, -(b.y / 100) * h)
                        bt:Show()
                    end
                end
            end
        end
        if here then shown[#shown + 1] = { qid = q.qid, name = q.name, col = q.col, hidden = hidden } end
    end
    M.mapHeld = nHeld
    if areaLegend then areaLegend:Hide() end      -- no legend: hover or click a circle instead
    -- one small switch on the map: best few quests only, or every quest
    do
        local host = WorldMapFrame.ScrollContainer or WorldMapFrame
        if not M.mapSwitch then
            local b = CreateFrame("Button", nil, WorldMapFrame)
            b:SetSize(420, 18)
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); fs:SetAllPoints(); fs:SetJustifyH("LEFT"); b.fs = fs
            b:SetScript("OnClick", function() M.db.mapAll = not M.db.mapAll; drawAreas() end)
            b:SetScript("OnEnter", function(self) W.ShowTip(self, function(tt) tt:AddLine("Quest circles", 1, 0.82, 0); tt:AddLine("The game already shows where to kill things. By default Evertally only marks what it leaves out: quest givers (!), things to use or open, objects to find, vendors.", 1, 1, 1, true); tt:AddLine("Click to also draw the kill and farm areas.", 0.7, 0.7, 0.7, true) end) end)
            b:SetScript("OnLeave", function() W.HideTip() end)
            M.mapSwitch = b
        end
        local b = M.mapSwitch
        b:SetParent(WorldMapFrame); b:SetFrameStrata("FULLSCREEN"); b:ClearAllPoints()
        b.fs:SetJustifyH("RIGHT"); b:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -8, 6)
        if M.db.mapAll then b.fs:SetText("|cffffd24aEvertally: all kill areas shown|r  (click: only what the map misses)")
        else b.fs:SetText("|cffffd24aEvertally marks only what the map misses|r  (click: also draw kill areas)") end
        b:SetShown(true)
    end
    -- the player's arrow (and party members) must stay on top of the circles
    local raised = 0
    pcall(function()
        local lvl = (areaFrame:GetFrameLevel() or 1) + 30
        for _, ch in ipairs({ canvas:GetChildren() }) do
            local tpl = ch.pinTemplate
            if type(tpl) == "string" and (tpl:find("GroupMember") or tpl:find("UnitPin") or tpl:find("Player") or tpl:find("Corpse")) then
                ch:SetFrameStrata("HIGH"); ch:SetFrameLevel(lvl); raised = raised + 1
            end
        end
    end)
    M.raisedPins = raised
    M.statusCaching = false
    M.areaDbg = ("drew %d circles for %d of %d quests on map %s, canvas %dx%d, player pins raised %d"):format(drawn, #shown, #st.quests, tostring(cur), w or 0, h or 0, M.raisedPins or 0)
end

local function ensureAreaHooks()
    if M.areaHooked or (ns.Off and ns.Off("map")) or not (WorldMapFrame and WorldMapFrame.HookScript) then return end
    M.areaHooked = true
    WorldMapFrame:HookScript("OnHide", clearAreas)
    WorldMapFrame:HookScript("OnShow", function() if areaState then drawAreas() end end)
    if hooksecurefunc and WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() drawAreas() end) end
end

function M.AreaInfo() return areaState and (" | quests=%d hooks=%s"):format(#areaState.quests, tostring(M.areaHooked)) or (" | hooks=" .. tostring(M.areaHooked)) end
function M:RedrawAreas() drawAreas() end

-- right-click on a map circle
function M:CircleMenu(bt)
    local q, b = bt.q, bt.b
    if not (q and ns.Menu) then return end
    local zz = Z()
    local items = { { text = tostring(q.name or "Quest"), header = true } }
    items[#items + 1] = { text = "Open in quest log", icon = "log", onClick = function() if zz and zz.OpenQuest and not zz:OpenQuest(q.qid) then ns:Print("That quest is not in your quest log yet.") end end }
    items[#items + 1] = { text = "Quest details", icon = "info", onClick = function() M:ShowQuest(q.qid) end }
    if b and bt.area then
        items[#items + 1] = { text = "Set map waypoint here", icon = "pin", onClick = function() if zz and zz.Waypoint then zz:Waypoint({ area = bt.area, x = b.x, y = b.y, npc = q.name }, false) end end }
    end
    items[#items + 1] = { separator = true }
    items[#items + 1] = { text = "Hide this quest's circles", icon = "compass", onClick = function() hiddenSet()[q.qid] = true; drawAreas() end }
    items[#items + 1] = { text = "Show all quest circles again", icon = "compass", onClick = function() M.db.mapHidden = {}; drawAreas() end }
    ns.Menu:Open(bt, items)
end

-- the quests to circle: every distinct quest on your list, best first (plus any you pinned)
function M:AutoAreas()
    if self.db.mapAreas == false then if areaState then areaState = nil; clearAreas() end return end
    local list, seen = {}, {}
    local sig = {}
    for _, a in ipairs(self.ranked or {}) do
        local rec = a.rec
        if rec and rec.id and not seen[rec.id] and (a.kind == "objective" or a.kind == "pickup" or a.kind == "turnin") and #list < 10 then
            seen[rec.id] = true
            list[#list + 1] = rec
            sig[#sig + 1] = rec.id .. M.AreaSig(rec.id)
        end
        if a.kind == "pickup" and a.quests then
            for _, q in ipairs(a.quests) do
                local r = q.rec
                if r and r.id and not seen[r.id] and #list < 10 then seen[r.id] = true; list[#list + 1] = r; sig[#sig + 1] = r.id end
            end
        end
    end
    local key = table.concat(sig, ",")
    if areaState and areaState.key == key then return end
    local quests = {}
    for _, rec in ipairs(list) do
        local c = blobCache[rec.id]
        if c == nil then c = M.AreaBlobsAll(rec) or false; blobCache[rec.id] = c end
        if c then quests[#quests + 1] = { qid = rec.id, name = rec.name, lvl = rec.lvl, areas = c, col = PALETTE[((#quests) % #PALETTE) + 1] } end
    end
    areaState = { quests = quests, key = key }
    ensureAreaHooks()
    drawAreas()
end

-- one row: open the map on that quest and make sure it is shown
function M:ShowAreas(a)
    local rec = a and a.rec
    local area = a and a.loc and a.loc.area
    if not (rec and area) then ns:Print("No area to highlight for that one."); return end
    local uiMap = areaMapFor(area)
    if not uiMap then ns:Print("No map known for that quest."); return end
    hiddenSet()[rec.id] = nil
    self:AutoAreas()
    Z():ShowMap(uiMap)
    drawAreas()
end
function M:ClearAreas() areaState = nil; clearAreas() end
function M:FollowTop() hiddenSet() ; self.db.mapHidden = {}; areaState = nil; self:AutoAreas() end

-- names of items the quest needs from you (not given at pickup) that you do not carry. Cached per quest.
function M.MissingItems(qid)
    local lib = _G.LibQuestieDB
    if not (qid and lib and lib.Quest and lib.Quest.Get) then return nil end
    local ok, req = pcall(lib.Quest.Get, qid, "requiredSourceItems")
    if not ok or type(req) ~= "table" then return nil end
    local out = {}
    for _, id in ipairs(req) do
        local have = 0
        have = M.ItemHave(id)
        if have == 0 then
            local nm
            local okI, n = pcall(function() return C_Item.GetItemInfo(id) end)
            if okI and type(n) == "string" then nm = n end
            if not nm and lib.Item and lib.Item.Get then local o2, n2 = pcall(lib.Item.Get, id, "name"); if o2 then nm = n2 end end
            out[#out + 1] = nm or ("item " .. id)
        end
    end
    return out
end

function M.HowTo(qid)
    local out = {}
    local lib = _G.LibQuestieDB
    if not (qid and lib and lib.Quest and lib.Quest.Get) then return out end
    local function get(E, id, k) local e = lib[E]; if not (e and e.Get) then return nil end; local ok, v = pcall(e.Get, id, k); if ok then return v end end
    local function itemName(id)
        local okI, n = pcall(function() return C_Item.GetItemInfo(id) end)
        if okI and type(n) == "string" then return n end
        return get("Item", id, "name") or ("item " .. id)
    end
    local function have(id) return (M.ItemHave(id)) or 0 end
    local function where(id)
        local names, n = {}, 0
        local drops = get("Item", id, "npcDrops")
        if type(drops) == "table" then
            for _, nid in ipairs(drops) do
                local nm = get("Npc", nid, "name")
                if nm then n = n + 1; if n <= 4 then names[#names + 1] = nm end end
            end
        end
        if #names > 0 then return "drops from " .. table.concat(names, ", ") .. (n > 4 and " and others" or "") end
        local v = get("Item", id, "vendors")
        if type(v) == "table" and v[1] then local nm = get("Npc", v[1], "name"); if nm then return "sold by " .. nm end end
        local od = get("Item", id, "objectDrops")
        if type(od) == "table" and od[1] then local nm = get("Object", od[1], "name"); if nm then return "found in " .. nm end end
    end
    local seen = {}
    local function item(id, label)
        if not id or seen[id] then return end
        seen[id] = true
        local h = have(id)
        local line = ("%s: %s (you have %d)"):format(label, itemName(id), h)
        if h == 0 then local w = where(id); if w then line = line .. ", " .. w end end
        out[#out + 1] = line
    end
    local src = get("Quest", qid, "sourceItemId")
    local inLog = _G.C_QuestLog and C_QuestLog.GetLogIndexForQuestID and (call(C_QuestLog.GetLogIndexForQuestID, qid) or 0) > 0
    if tonumber(src) and src > 0 and not inLog then item(src, "Item you are given") end
    local req = get("Quest", qid, "requiredSourceItems")
    if type(req) == "table" then for _, id in ipairs(req) do item(id, "You need") end end
    local ex = get("Quest", qid, "extraObjectives")
    if type(ex) == "table" then
        for _, e in ipairs(ex) do
            local txt = type(e) == "table" and e[3]
            if type(txt) == "string" and txt ~= "" then
                local at = ""
                local ref = type(e[5]) == "table" and e[5][1]
                local sp = type(e[1]) == "table" and e[1]
                if not sp and type(ref) == "table" then
                    local kind = ref[1] == "object" and "Object" or ref[1] == "monster" and "Npc" or nil
                    sp = kind and get(kind, ref[2], "spawns")
                end
                if type(sp) == "table" then
                    local zone, pts = next(sp)
                    local pt = type(pts) == "table" and pts[1]
                    local okz, zn = pcall(function() return Z():ZoneName(zone) end)
                    if okz and zn and pt and pt[1] then at = (" (%s, around %d, %d)"):format(zn, floor(pt[1] + 0.5), floor(pt[2] + 0.5))
                    elseif okz and zn then at = " (" .. zn .. ")" end
                end
                out[#out + 1] = "Step: " .. txt .. at
            end
        end
    end
    return out
end

function M.QuestFacts(qid)
    local lib = _G.LibQuestieDB
    if not (qid and lib and lib.Quest and lib.Quest.Get) then return nil end
    local function get(k) local ok, v = pcall(lib.Quest.Get, qid, k); if ok then return v end end
    local d = { id = qid, name = get("name"), lvl = get("questLevel"), minLvl = get("requiredLevel"), lines = {}, items = {}, kills = {}, log = {} }
    local ot = get("objectivesText")
    if type(ot) == "table" then for _, t in ipairs(ot) do if type(t) == "string" and t ~= "" then d.lines[#d.lines + 1] = t end end
    elseif type(ot) == "string" and ot ~= "" then d.lines[1] = ot end
    local obj = get("objectives")
    if type(obj) == "table" then
        for _, e in ipairs(obj[1] or {}) do local id = type(e) == "table" and e[1] or e; if id then d.kills[#d.kills + 1] = nameOf(lib, "Npc", id) or ("npc " .. id) end end
        for _, e in ipairs(obj[3] or {}) do
            local id = type(e) == "table" and e[1] or e
            if id then
                local nm, tex
                local okI, n, _, _, _, _, _, _, _, _, ic = pcall(function() return C_Item.GetItemInfo(id) end)
                if okI and type(n) == "string" then nm = n end
                if C_Item and C_Item.GetItemIconByID then local okT, t = pcall(C_Item.GetItemIconByID, id); if okT then tex = t end end
                local have = 0
                have = M.ItemHave(id)
                d.items[#d.items + 1] = { id = id, name = nm or nameOf(lib, "Item", id) or ("item " .. id), tex = tex, have = have }
            end
        end
    end
    local function who(k)
        local v = get(k)
        if type(v) == "table" and type(v[1]) == "table" and v[1][1] then return nameOf(lib, "Npc", v[1][1]) end
    end
    d.startNpc, d.endNpc = who("startedBy"), who("finishedBy")
    local objs = call(C_QuestLog and C_QuestLog.GetQuestObjectives, qid)
    if type(objs) == "table" then
        for _, o in ipairs(objs) do
            if type(o.text) == "string" and o.text ~= "" then d.log[#d.log + 1] = { text = o.text, done = o.finished or ((tonumber(o.numRequired) or 0) > 0 and (tonumber(o.numFulfilled) or 0) >= (tonumber(o.numRequired) or 0)) } end
        end
    end
    return d
end

local qwin
function M:ShowQuest(qid)
    local d = M.QuestFacts(qid)
    if not d then ns:Print("No details saved for that quest."); return end
    if not qwin then
        local H = ns.Hub
        local f = (H and H.Card) and H.Card(UIParent, 380, 200) or CreateFrame("Frame", nil, UIParent)
        f:SetFrameStrata("DIALOG"); f:SetPoint("CENTER", UIParent, "CENTER", 220, 60)
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
        f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        ns.navQuestCard = f
        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12); f.title:SetWidth(320); f.title:SetJustifyH("LEFT")
        f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3); f.sub:SetWidth(340); f.sub:SetJustifyH("LEFT"); f.sub:SetTextColor(0.7, 0.7, 0.76)
        f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.body:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 0, -10); f.body:SetWidth(348); f.body:SetJustifyH("LEFT"); f.body:SetSpacing(3)
        f.rows = {}
        local x = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        x:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
        x:SetScript("OnClick", function() f:Hide() end)
        _G.EvertallyQuestDetails = f; ns.EscClose("EvertallyQuestDetails")
        qwin = f
    end
    local f = qwin
    f.title:SetText(d.name or ("Quest " .. qid))
    local lv = {}
    if d.lvl and d.lvl > 0 then lv[#lv + 1] = "Level " .. d.lvl end
    if d.minLvl and d.minLvl > 0 then lv[#lv + 1] = "needs level " .. d.minLvl end
    if d.startNpc then lv[#lv + 1] = "from " .. d.startNpc end
    if d.endNpc then lv[#lv + 1] = "hand in to " .. d.endNpc end
    f.sub:SetText(table.concat(lv, "  |  "))
    local out = {}
    if #d.log > 0 then
        out[#out + 1] = "|cffe8b34fIn your log|r"
        for _, o in ipairs(d.log) do out[#out + 1] = (o.done and "|cff74e07f" or "") .. "  " .. o.text .. (o.done and "|r" or "") end
    end
    if #d.lines > 0 then out[#out + 1] = (#out > 0 and "\n" or "") .. "|cffe8b34fWhat it asks|r"; for _, t in ipairs(d.lines) do out[#out + 1] = "  " .. t end end
    if #d.kills > 0 then out[#out + 1] = "\n|cffe8b34fKill|r  " .. table.concat(d.kills, ", ") end
    for i = 1, #d.items do
        local it = d.items[i]
        if i == 1 then out[#out + 1] = "\n|cffe8b34fBring|r" end
        out[#out + 1] = ("  %s   |cff%s(you have %d)|r"):format(it.name, it.have > 0 and "74e07f" or "ff8060", it.have)
    end
    local how = M.HowTo(qid)
    if #how > 0 then
        out[#out + 1] = "\n|cffe8b34fHow to do it|r"
        for _, h in ipairs(how) do out[#out + 1] = "  " .. h end
    end
    if #out == 0 then out[1] = "|cff9a9aa5Nothing more is saved about this quest.|r" end
    f.body:SetText(table.concat(out, "\n"))
    f:SetHeight(max(90, 62 + (f.body:GetStringHeight() or 60) + 14))
    f:Show()
end

-- right-click menu on a row
function M:RowMenu(row, a)
    local zz = Z()
    local items = { { text = a.kind == "pickup" and ("Pick up: " .. tostring(a.title or "?")) or tostring(a.title or "?"), header = true } }
    items[#items + 1] = { text = "Set map waypoint", disabled = not (a.loc and a.loc.x),
        onClick = function() if zz and zz.Waypoint and a.loc then zz:Waypoint(a.loc, false) end end }
    if a.skipKey then
        items[#items + 1] = { text = "Do not remind me about this again", onClick = function() M.db.skip[a.skipKey] = true; M:MarkDirty(); M:Refresh(true) end }
    end
    if a.kind == "trainer" then
        items[#items + 1] = { text = "I already trained", onClick = function() M.db.trainedLevel = UnitLevel("player") or 1; M:MarkDirty(); M:Refresh(true) end }
    end
    local qid = a.rec and a.rec.id
    if qid and a.loc and a.loc.area and a.kind ~= "turnin" and a.kind ~= "pickup" then items[#items + 1] = { text = "Show this quest on the map", onClick = function() M:ShowAreas(a) end } end
    if qid and a.loc and a.loc.area and a.kind ~= "turnin" and a.kind ~= "pickup" then items[#items + 1] = { text = "Show all quest circles again", onClick = function() M:FollowTop() end } end
    if qid then items[#items + 1] = { text = "Quest details", onClick = function() M:ShowQuest(qid) end } end
    if a.kind == "pickup" and a.quests then
        for _, q in ipairs(a.quests) do
            if q.rec and q.rec.id then items[#items + 1] = { text = "Details: " .. tostring(q.rec.name or "?"), onClick = function() M:ShowQuest(q.rec.id) end } end
        end
    end
    if qid and a.kind ~= "pickup" and a.kind ~= "unlock" and a.kind ~= "trainer" and a.kind ~= "dungeon" and a.kind ~= "flight" and a.kind ~= "hearth" then
        items[#items + 1] = { text = "Open in quest log", onClick = function() if zz and zz.OpenQuest then zz:OpenQuest(qid) end end }
        items[#items + 1] = { text = "Abandon quest...", color = { 1, 0.45, 0.4 }, onClick = function() M:Abandon(qid, a.title) end }
    end
    if ns.Menu then ns.Menu:Open(row, items) end
end

-- Abandon through the game's own confirmation box, so nothing is dropped by accident.
function M:Abandon(qid, title)
    if InCombatLockdown and InCombatLockdown() then ns:Print("Cannot abandon a quest during combat."); return end
    local ok, err = pcall(function()
        local idx = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(qid)
        if C_QuestLog and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(qid)
        elseif idx and SelectQuestLogEntry then SelectQuestLogEntry(idx) end
        if C_QuestLog and C_QuestLog.SetAbandonQuest then C_QuestLog.SetAbandonQuest() elseif SetAbandonQuest then SetAbandonQuest() end
        local name = title
        if not name and GetAbandonQuestName then name = GetAbandonQuestName() end
        StaticPopup_Show("ABANDON_QUEST", name or "this quest")
    end)
    if not ok then ns:Print("Could not start abandoning that quest: " .. tostring(err)) end
end

-- Zone strategy: when to stay and when to move on. Relaxed stays until the zone is dry; Speedrun moves as soon as
-- another zone is clearly richer (fewer extra quests needed, and travel time counts).
function M:ZonePlan(acts, p)
    local z = Z()
    if not (z and z.ZoneList and self.zone) then return nil end
    -- the levelling route (Zone Guide > Level route) decides where to go next, like an online guide
    if self.db.followGuide ~= false and z.GuideNext then
        local g, legs = z:GuideNext()
        if g then
            local dry = (#acts == 0)
            local pick = g
            if g.zone == self.zone then
                if not dry then return nil end
                pick = nil
                for _, l in ipairs(legs or {}) do if not l.empty and l.zone ~= self.zone then pick = l; break end end
                if not pick then return nil end
            end
            local tr = z:TravelEstimate(pick.zone)
            return { zone = pick.zone, name = pick.name, ready = pick.quests or 0, minutes = tr and tr.min, dry = dry, guide = true, from = pick.from, to = pick.to }
        end
    end
    local ok, list = pcall(z.ZoneList, z, "fit")
    if not ok or not list or not list[1] then return nil end
    -- the Zone Guide already ranks zones by estimated XP per hour (quests that fit your level, travel included),
    -- so the Compass follows that pick instead of keeping a second opinion
    local here, top
    for _, e in ipairs(list) do
        if e.zone == self.zone then here = e end
        if not top and e.zone ~= self.zone and (e.ready or 0) > 0 and not e.city then top = e end
    end
    if not top then return nil end
    local mins = top.travel and top.travel.min
    local maxMin = 25 - 10 * (1 - p)                              -- Relaxed 15 min away at most, Speedrun 25
    if mins and mins > maxMin then return nil end
    local hereReady = here and (here.ready or 0) or 0
    local dry = (#acts == 0) or (hereReady == 0 and (self.logCount or 0) == 0)
    -- stay unless the other zone is clearly richer: Relaxed needs 60% more XP/hr, Speedrun 15% more
    local need = 1.15 + 0.45 * (1 - p)
    local better = (not here) or ((top.score or 0) >= (here.score or 0) * need)
    if dry or better then
        return { zone = top.zone, name = top.name, ready = top.ready or 0, minutes = mins, dry = dry, xph = top.xph }
    end
    return nil
end

-- Turn the ranked list into a short route: actions that sit together share a stop, stops follow the order of their
-- best-ranked action, and inside a stop you hand in first, then pick up, then work.
local STOP_NEAR = 8                                     -- map percent: closer than this is "the same place"
local KIND_ORDER = { turnin = 1, pickup = 2, unlock = 2, objective = 3 }
function M:BuildRoute(list, maxRows)
    local stops = {}
    for i = 1, min(#list, maxRows) do
        local a = list[i]
        local st
        local spot = a.loc and a.loc.x
        for _, s in ipairs(stops) do
            local l = a.loc
            if not spot then
                if s.nowhere then st = s; break end
            elseif not s.nowhere and l and s.loc and l.area == s.loc.area and l.x and s.loc.x and
                abs(l.x - s.loc.x) + abs(l.y - s.loc.y) < STOP_NEAR then st = s; break end
        end
        if not st then
            st = { loc = a.loc, acts = {}, minutes = a.minutes or 0, rank = i, nowhere = not spot }
            stops[#stops + 1] = st
        end
        st.acts[#st.acts + 1] = a
    end
    for _, s in ipairs(stops) do
        table.sort(s.acts, function(x, y)
            local kx, ky = KIND_ORDER[x.kind] or 4, KIND_ORDER[y.kind] or 4
            if kx ~= ky then return kx < ky end
            return (x.score or 0) > (y.score or 0)
        end)
        -- the stop is named after its first giver/target, so you know who or what to look for
        local lead
        for _, a in ipairs(s.acts) do if a.loc and a.loc.npc then lead = a; break end end
        local dg
        for _, a in ipairs(s.acts) do if a.kind == "dungeon" then dg = a; break end end
        local name = (not s.nowhere and lead and lead.loc.npc) or (s.nowhere and (dg and ((dg.title or "Dungeon") .. " (group run)") or "From your bags / anywhere")) or "this spot"
        name = name:gsub("^Kill ", ""):gsub("^Find ", ""):gsub("^Collect from ", "")
        if not s.nowhere and s.loc and s.loc.area then
            local okz, zid = pcall(function() return Z().index.root(s.loc.area) end)
            if okz and zid and zid ~= self.zone then
                local okn, zn = pcall(function() return Z():ZoneName(zid) end)
                if okn and type(zn) == "string" and zn ~= "" then name = name .. ", " .. zn end
            end
        end
        s.label = name
        local xp = 0
        for _, a in ipairs(s.acts) do if a.kind == "turnin" then xp = xp + (a.xp or 0) end end
        s.handXp = xp
    end
    -- Order the stops so you do not walk there and back, and do not fly from zone to zone. Stops with no spot (a group
    -- dungeon run, items from your bags) go last. The best located stop stays first; then we stay in the same zone as long as
    -- anything is left there (nearest-next), and only then move to the zone of the best-ranked stop still waiting.
    local located, floating = {}, {}
    for _, st in ipairs(stops) do
        if not st.nowhere and st.loc and st.loc.x then located[#located + 1] = st else floating[#floating + 1] = st end
    end
    if #located > 0 then
        local ix = Z().index
        local function areaOf(st) return ix.root and ix.root(st.loc.area) or st.loc.area end
        local ordered, cur = { table.remove(located, 1) }, nil
        cur = ordered[1]
        while #located > 0 do
            local bi, bd
            for i, st in ipairs(located) do
                if areaOf(st) == areaOf(cur) then
                    local d = abs(st.loc.x - cur.loc.x) + abs(st.loc.y - cur.loc.y)
                    if not bd or d < bd then bi, bd = i, d end
                end
            end
            cur = table.remove(located, bi or 1)
            ordered[#ordered + 1] = cur
        end
        for _, st in ipairs(floating) do ordered[#ordered + 1] = st end
        stops = ordered
    end
    -- walking time between stops (same map only); a different map just says "then"
    for i = 2, #stops do
        local a, b = stops[i - 1].loc, stops[i].loc
        if a and b and a.area == b.area and a.x and b.x then
            stops[i].leg = (abs(a.x - b.x) + abs(a.y - b.y)) * 10 / 7 / 60 * 1.3
        end
    end
    local flat = {}
    for si, s in ipairs(stops) do
        for k, a in ipairs(s.acts) do flat[#flat + 1] = { act = a, stop = si, first = (k == 1) } end
    end
    return stops, flat
end

function M:Render()
    local f = self:Frame()
    f:SetScale(self.db.scale or 1)
    local P = Z() and Z().profile
    -- the zone the list is about: the Level route's current stop (as the Zone Guide shows it), or where you stand
    local focus = self.zone
    if (self.db.simple ~= false) and self.db.followGuide ~= false and Z() and Z().GuideNext then
        local g = Z():GuideNext()
        if g and g.zone then focus = g.zone end
    end
    self.focusZone = focus
    if self.focusZone and self.focusZone ~= self.zone then
        f.zone:SetText("|cffffd24a" .. (Z():ZoneName(self.focusZone) or "") .. "|r")
    else
        f.zone:SetText(self.zone and Z():ZoneName(self.zone) or "")
    end
    local simple = self.db.simple ~= false
    f.track:SetShown(not simple); f.paceLabelL:SetShown(not simple); f.paceLabelR:SetShown(not simple); f.runBar:SetShown(not simple)
    -- pace slider
    local p = (self.db.pace or 60) / 100
    f.track.fill:SetWidth(max(1, f.track:GetWidth() * p))
    f.track.knob:ClearAllPoints()
    f.track.knob:SetPoint("CENTER", f.track, "LEFT", f.track:GetWidth() * p, 0)
    -- runway
    local r = self.runway
    if r and not r.done then
        local c = min(1.5, r.cover5)
        f.runFill:SetWidth(max(1, (PANEL_W - 28) * c / 1.5))
        if r.cover5 < 1.0 then f.runFill:SetColorTexture(0.85, 0.35, 0.25, 0.8)
        elseif r.cover5 < 1.3 then f.runFill:SetColorTexture(0.85, 0.7, 0.2, 0.8)
        else f.runFill:SetColorTexture(0.3, 0.7, 0.35, 0.8) end
        local label = r.cover5 < 1.0 and "XP thin" or (r.cover5 < 1.3 and "XP tight" or "XP fine")
        f.runText:SetText(("%s: %d%% next 5, %d%% to 60"):format(label, floor(r.cover5 * 100), floor(r.coverAll * 100)))
    else
        f.runFill:SetWidth(1)
        f.runText:SetText(r and r.done and "Level 60" or "XP runway: waiting for quest data")
    end
    -- rows: a "Next" line, then the route (stops, each with its tasks)
    local list = self.ranked or {}
    local flying = _G.UnitOnTaxi and UnitOnTaxi("player")
    if flying then list = {} end
    -- simple list: only what is in this zone; dungeon runs live in the group line; other zones are summed up below
    local away, awayOrder = {}, {}
    if simple then
        local here = {}
        local ix = Z() and Z().index
        for _, a in ipairs(list) do
            if a.kind ~= "dungeon" then
                local zid = a.loc and a.loc.area and ix and ix.root and ix.root(a.loc.area)
                if not zid or zid == focus or zid == self.zone then here[#here + 1] = a
                else
                    local e = away[zid]
                    if not e then e = { zid = zid, hand = 0, work = 0, pick = 0 }; away[zid] = e; awayOrder[#awayOrder + 1] = e end
                    if a.kind == "turnin" then e.hand = e.hand + 1 elseif a.kind == "pickup" then e.pick = e.pick + 1 else e.work = e.work + 1 end
                end
            end
        end
        list = here
    end
    if not self.db.rowsMig then self.db.rowsMig = true; if self.db.rows == 7 then self.db.rows = 10 end end   -- the old default of 7 grows to 10
    local maxRows = min(MAX_ROWS, self.db.rows or 10)
    local stops, flat = self:BuildRoute(list, maxRows)
    self.route = stops
    local shown = #flat
    local y = simple and 44 or 82
    f.hero:Hide(); f.hero2:Hide()
    if shown > 0 and not self.err and not simple then
        local s1 = stops[1]
        local n1 = #s1.acts
        local what = n1 == 1 and "1 task" or (n1 .. " tasks")
        f.hero:ClearAllPoints()
        f.hero:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        if (s1.minutes or 0) < 1 then
            f.hero:SetText("Right here: " .. what .. " at " .. s1.label)
        else
            f.hero:SetText(("Next: go to %s (%s)"):format(s1.label, fmtMin(s1.minutes)))
        end
        f.hero:Show()
        local line2
        local s2 = stops[2]
        if s1.handXp > 0 then line2 = ("Hand-ins here pay %s XP"):format(M.Short(s1.handXp)) end
        if s2 then line2 = (line2 and (line2 .. ".  ") or "") .. "Then: " .. s2.label end
        if line2 then
            f.hero2:ClearAllPoints()
            f.hero2:SetPoint("TOPLEFT", f.hero, "BOTTOMLEFT", 0, -2)
            f.hero2:SetText(line2)
            f.hero2:Show()
        end
        y = y + (line2 and 38 or 22)
    end
    for _, h in ipairs(f.heads) do h:Hide() end
    for i = 1, MAX_ROWS do
        local b = f.rows[i]
        local e = flat[i]
        local a = e and e.act
        if a then
            if e.first then
                local st = stops[e.stop]
                local h = f.heads[e.stop]
                if not h then
                    h = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                    h:SetWidth(PANEL_W - 28)
                    h:SetJustifyH("LEFT")
                    f.heads[e.stop] = h
                end
                local lead = e.stop == 1 and (st.minutes or 0) >= 1 and fmtMin(st.minutes) or (st.leg and ("+" .. fmtMin(st.leg)) or "")
                if simple then lead = "" end
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
                if simple then h:SetText(("|cffffd24a%s|r"):format(st.label))
                else h:SetText(("|cffffd24a%d.|r |cffffd24a%s|r  |cff9a9aa6%s|r"):format(e.stop, st.label, lead)) end
                h:Show()
                if e.stop > 1 then y = y + 4 end
                h:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
                y = y + 18
            end
            b.act = a
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -y)
            local hasUse = self:PlaceUse(f, i, y, a)
            b.t1:SetWidth(hasUse and (PANEL_W - 104) or (PANEL_W - 70))
            b.t2:SetWidth(hasUse and (PANEL_W - 104) or (PANEL_W - 70))
            y = y + ROW_H
            local icon = (a.kind == "turnin" and "turnin") or ((a.kind == "pickup" or a.kind == "unlock") and "quest") or ((a.kind == "trainer" or a.kind == "flight" or a.kind == "hearth") and "crown") or "log"
            Art.SetIcon(b.icon, icon)
            local xp = ("%s%s XP"):format(a.measured and "" or "~", M.Short(a.xp))
            local t1, t2
            if a.kind == "turnin" then
                t1 = "|cff7fe08aHand in|r " .. a.title
                t2 = xp
            elseif a.kind == "objective" then
                t1 = a.task or ("Work on " .. a.title)
                t2 = a.title .. "  -  " .. xp
            elseif a.kind == "dungeon" then
                t1 = "|cffff9a4aDungeon run:|r " .. a.title
                t2 = #a.quests .. " quests  -  " .. fmtMin(a.minutes or 0) .. "  -  " .. xp
            elseif a.kind == "unlock" then
                t1 = "|cff8fd0ffClass quest|r " .. a.title
                t2 = xp
            elseif a.kind == "trainer" then
                t1 = "|cff8fd0ffTrain new spells|r"
                t2 = "new spells"
            elseif a.kind == "flight" or a.kind == "hearth" then
                t1 = "|cff8fd0ff" .. a.title .. "|r"
                t2 = "saves travel"
            else
                local n = #a.quests
                a.count = n
                if tostring(a.title):find("^starts from") then t1 = "|cff8fd0ffPick up|r a quest from an item"
                else t1 = "|cff8fd0ffPick up|r " .. a.title end
                t2 = (n == 1 and "1 quest" or (n .. " quests")) .. "  -  " .. xp
            end
            if a.rec and a.kind ~= "pickup" and a.kind ~= "unlock" and a.kind ~= "dungeon" then
                local pn, pt = M.PartyOnQuest(a.rec.id)
                if pt > 0 and pn > 0 then t2 = t2 .. "  |cff7fe08aparty " .. pn .. "/" .. pt .. "|r" end
            end
            if a.group or a.kind == "dungeon" then
                local tag = "|cffff9a4agroup|r"
                if a.fade and a.fade <= 2 then tag = tag .. (a.fade <= 0 and "  |cffff5050faded|r" or ("  |cffff5050fades in " .. a.fade .. "|r")) end
                t2 = tag .. "  " .. t2
            end
            b.t1:SetText(t1)
            b.t2:SetText(t2)
            b:Show()
        else
            b.act = nil
            b:Hide()
            self:PlaceUse(f, i, 0, nil)
        end
    end
    local extra = (#list - shown) + (self.hiddenCount or 0)
    f.empty:ClearAllPoints()
    f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(y + 4))
    if self.err then
        f.empty:SetText(self.err); f.empty:Show()
        y = y + 8 + (f.empty:GetStringHeight() or 28)
    elseif flying then
        -- on a flight path: just the route's next stops, nothing else to read
        local L = { "|cffffd24aIn flight.|r Suggested areas:" }
        local g, legs = nil, nil
        if Z() and Z().GuideNext then g, legs = Z():GuideNext() end
        local n = 0
        for _, l in ipairs(legs or {}) do
            if not l.empty then
                n = n + 1
                L[#L + 1] = ("%s%s|r  |cff9a9aa5levels %d-%d, %d quests%s|r"):format(n == 1 and "|cff7fe08a> " or "|cffffffff  ", l.name, l.from, l.to, l.quests,
                    (l.log or 0) > 0 and (", |cff7fe08a" .. l.log .. " in your log|r|cff9a9aa5") or "")
                if n >= 4 then break end
            end
        end
        if n == 0 then L[#L + 1] = "|cff9a9aa5The route has nothing left for your level.|r" end
        -- a good moment to tidy the quest log
        local okQ, _, nq = pcall(function() return C_QuestLog.GetNumQuestLogEntries() end)
        local maxQ = (C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept and select(2, pcall(C_QuestLog.GetMaxNumQuestsCanAccept))) or 25
        if okQ and type(nq) == "number" then
            L[#L + 1] = " "
            L[#L + 1] = ("Quest log: %d of %d.%s"):format(nq, tonumber(maxQ) or 25, nq >= (tonumber(maxQ) or 25) - 3 and " |cffffd24aType /et drop to plan what to drop.|r" or "")
        end
        f.empty:SetText(table.concat(L, "\n")); f.empty:Show()
        y = y + 8 + (f.empty:GetStringHeight() or 16 * #L)
    elseif shown == 0 then
        f.empty:SetText("Nothing to do here yet. Talk to quest givers, or check the Zone Guide for the next zone.")
        f.empty:Show()
        y = y + 8 + (f.empty:GetStringHeight() or 30)
    else
        f.empty:Hide()
    end
    -- other zones, one line each
    if not f.away then
        f.away = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.away:SetWidth(PANEL_W - 28); f.away:SetJustifyH("LEFT")
        if f.away.SetWordWrap then f.away:SetWordWrap(true) end
    end
    if simple and #awayOrder > 0 and not flying then
        local L = { "|cffffd24aIn other zones|r" }
        for k, e in ipairs(awayOrder) do
            if k > 5 then L[#L + 1] = "|cff9a9aa5  and " .. (#awayOrder - 5) .. " more zones|r"; break end
            local bits = {}
            if e.hand > 0 then bits[#bits + 1] = "|cff7fe08a" .. e.hand .. " to hand in|r" end
            if e.work > 0 then bits[#bits + 1] = e.work .. (e.work == 1 and " task" or " tasks") end
            if e.pick > 0 then bits[#bits + 1] = e.pick .. " to pick up" end
            local okn, zn = pcall(function() return Z():ZoneName(e.zid) end)
            L[#L + 1] = "  " .. ((okn and zn) or "?") .. ":  " .. table.concat(bits, ", ")
        end
        f.away:ClearAllPoints()
        f.away:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(y + 4))
        f.away:SetText(table.concat(L, "\n"))
        f.away:Show()
        y = y + 8 + (f.away:GetStringHeight() or 14 * #L)
    else
        f.away:Hide()
    end
    if not flying and (self.plan and shown > 0 or (self.plan and self.plan.dry)) then
        local pl = self.plan
        f.plan:ClearAllPoints()
        f.plan:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        local when = pl.minutes and (", " .. fmtMin(pl.minutes)) or ""
        -- say it as a step: where to go for more quests, how many are waiting there, and how far
        if pl.guide then
            local head = pl.dry and "Out of quests here. Route: go to " or "Route says: go to "
            f.plan:SetText(head .. "|cffffd24a" .. tostring(pl.name) .. "|r for levels " .. tostring(pl.from) .. "-" .. tostring(pl.to) .. " (" .. pl.ready .. " quests" .. when .. ")")
        else
            local head = pl.dry and "Out of quests here. Go to " or "For more quests, go to "
            f.plan:SetText(head .. tostring(pl.name) .. " (" .. pl.ready .. " ready" .. when .. ")")
        end
        f.plan:SetWordWrap(true)
        f.plan:Show()
        y = y + max(20, (f.plan:GetStringHeight() or 14) + 6)
    else
        f.plan:Hide()
    end
    if self.prepHint and shown > 0 then
        f.hint:ClearAllPoints()
        f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        f.hint:SetTextColor(1, 0.7, 0.3)
        f.hint:SetText(self.prepHint)
        f.hint:Show()
        y = y + 16
    elseif self.restHint and shown > 0 then
        f.hint:ClearAllPoints()
        f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        f.hint:SetTextColor(0.6, 0.85, 1)
        f.hint:SetText(self.restHint)
        f.hint:Show()
        y = y + 16
    elseif self.grindHint and shown > 0 then
        f.hint:SetTextColor(0.6, 0.9, 0.6)
        f.hint:ClearAllPoints()
        f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        f.hint:SetText("Your kill rate beats these - keep grinding")
        f.hint:Show()
        y = y + 16
    else
        f.hint:Hide()
    end
    if self.fund then
        f.fund:ClearAllPoints()
        f.fund:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        f.fund:SetText(self.fund)
        f.fund:Show()
        y = y + 16
    else
        f.fund:Hide()
    end
    -- group quest tracker: how many, and how many are about to go grey
    local gl = self.groupList or {}
    local fading = 0
    for _, g in ipairs(gl) do if g.left and g.left <= 2 then fading = fading + 1 end end
    if #gl > 0 and shown > 0 and (self.db.groupMode or "tag") ~= "hide" or (#gl > 0 and shown > 0 and fading > 0) then
        f.groupBtn:ClearAllPoints()
        f.groupBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        f.groupBtn:SetSize(PANEL_W - 28, 16)
        f.groupText:SetText(("Group quests: %d%s"):format(#gl, fading > 0 and ("   |cffff5050" .. fading .. " fading soon|r") or ""))
        f.groupBtn:Show()
        y = y + 16
    else
        f.groupBtn:Hide()
    end
    if simple then extra = #list - shown end
    if flying then extra = 0 end
    if extra > 0 then
        f.more:ClearAllPoints()
        f.more:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
        if simple then f.more:SetText(("+%d more here"):format(#list - shown)) else
        f.more:SetText(("+%d more%s"):format(extra, (self.hiddenCount or 0) > 0 and (" (" .. self.hiddenCount .. " hidden" .. ((self.hardCount or 0) > 0 and (", " .. self.hardCount .. " too hard for now") or " by pace") .. ")") or "")) end
        f.more:Show()
        y = y + 16
    else
        f.more:Hide()
    end
    f:SetHeight(y + 12)
end

---------------------------------------------------------------------
-- Refresh loop
---------------------------------------------------------------------
function M:Refresh(force)
    if not self.enabled or not self.db.show then
        if self.frame then self.frame:Hide() end
        return
    end
    local f = self:Frame()
    local want = self.db.show and self.db.hideBlizzard and true or false
    if want ~= self.appliedHide then self.appliedHide = want; self:ApplyBlizzard() end
    local ok, err = pcall(function()
        local z = Z()
        local now = GetTime()
        local pm, px, py = z and z.PlayerPos and z:PlayerPos()
        local moved = (pm ~= self.lastMap) or (px and py and ((not self.lastX) or abs(px - self.lastX) + abs(py - self.lastY) > 0.6))
        local mapChanged = (pm ~= self.lastMap)
        if px and py then self.lastX, self.lastY = px, py end
        self.lastMap = pm
        local rebuild = self.dirty or self.progress or mapChanged or not self.cands or (now - (self.builtAt or 0) > 120)
        -- nothing changed and you have not moved: leave the panel alone (the cheap case, nearly every tick while standing still)
        if not (force or rebuild or moved or (now - (self.rankedAt or 0) > 15)) then return end
        -- steady list: the order is only worked out again when something real changes (you accept or hand in a quest, level up,
        -- change zone, or ask for it). Walking around and objective ticks keep the order you already have.
        local structural = force or self.dirty or mapChanged or not self.order or (self.db.steady == false)
        if rebuild then
            local acts, why = ns.Perf.Run("Quest Compass build", self.Build, self)
            self.err = (not acts) and why or nil
            self.progress = false
        end
        local lvKey = tostring(UnitLevel("player")) .. ":" .. tostring(z and z.computedAt or 0)
        if self.cands and (self.runwayKey ~= lvKey or not self.runwayAt or now - self.runwayAt > 120) then
            ns.Perf.Run("Quest Compass runway", self.Runway, self)
            self.runwayAt, self.runwayKey = now, lvKey
        end
        ns.Perf.Run("Quest Compass rank", self.Rank, self)
        if structural then self:FreezeOrder() else self:ApplyOrder() end
        ns.Perf.Run("Quest Compass draw", self.Render, self)
        pcall(self.AutoAreas, self)
        self.rankedAt = now
    end)
    if not ok then
        self.err = "Quest Compass could not update: " .. tostring(err)
        self.lastError = tostring(err)
        pcall(self.Render, self)
    end
    f:Show()
end

local useEv = CreateFrame("Frame")
useEv:RegisterEvent("PLAYER_REGEN_ENABLED")
useEv:RegisterEvent("GROUP_ROSTER_UPDATE")
useEv:SetScript("OnEvent", function(_, event)
    if event == "GROUP_ROSTER_UPDATE" then M.rankedAt = 0; return end   -- redraw on the next tick so the party count is fresh
    if M.areaWait then M.areaWait = false; if M.RedrawAreas and WorldMapFrame and WorldMapFrame:IsShown() then pcall(M.RedrawAreas, M) end end
    if M.useWait then M.useWait = false; M.progress = true; pcall(M.Refresh, M, true) end
end)

-- a quest keeps its place whether it is "work on" or "hand in"; a pick-up is keyed by its giver
local function orderKey(a)
    if a.rec and a.kind ~= "pickup" then return "q" .. tostring(a.rec.id) end
    return tostring(a.kind) .. ":" .. tostring(a.title)
end
function M:FreezeOrder()
    self.order = {}
    for i, a in ipairs(self.ranked or {}) do self.order[orderKey(a)] = i end
end
function M:ApplyOrder()
    local o, list = self.order, self.ranked
    if not (o and list) then return end
    local pos = {}
    for i, a in ipairs(list) do pos[a] = o[orderKey(a)] or (1000 + i) end
    table.sort(list, function(x, y) return pos[x] < pos[y] end)
end

function M:Tick(dt)
    self.acc = (self.acc or 0) + dt
    if self.acc < 1.5 then return end
    self.acc = 0
    if InCombatLockdown and InCombatLockdown() then return end
    self:Refresh()
end

function M:OnTrainer()
    self.db.trainedLevel = UnitLevel("player") or 1      -- you went to a trainer: the reminder resets until two more levels
    self.dirty = true
end
function M:MarkDirty() self.dirty = true end
function M:MarkProgress() self.progress = true end      -- an objective moved: only the quests you hold need re-reading

function M:OnEnable()
    for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST" }) do
        pcall(self.RegisterEvent, self, e, "MarkDirty")
    end
    pcall(self.RegisterEvent, self, "QUEST_LOG_UPDATE", "MarkProgress")
    pcall(self.RegisterEvent, self, "TRAINER_SHOW", "OnTrainer")
    self.dirty = true
    self:Frame()
    self:ApplyBlizzard()
    self:Refresh()
    -- Blizzard builds its tracker after login; look again shortly
    if C_Timer and C_Timer.After then C_Timer.After(3, function() if M.enabled then M:ApplyBlizzard() end end) end
end

function M:OnDisable()
    self:ApplyBlizzard()
    if self.frame then self.frame:Hide() end
end

function M:OnOptionChanged() self:ApplyBlizzard(); self:Refresh(true) end

---------------------------------------------------------------------
-- /et next ...  and the Debug report
---------------------------------------------------------------------
function M:Probe()
    local L = {}
    local function add(s) L[#L + 1] = s end
    add("|cffe8b34fQuest Compass|r")
    do
        local fn = _G.GetQuestLogSpecialItemInfo or (C_QuestLog and C_QuestLog.GetQuestLogSpecialItemInfo)
        local n = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and (call(C_QuestLog.GetNumQuestLogEntries) or 0) or 0
        local found = {}
        for i = 1, n do
            local info = C_QuestLog.GetInfo and call(C_QuestLog.GetInfo, i)
            if info and not info.isHeader and info.questID then
                local link = M.QuestItem(info.questID)
                if link then found[#found + 1] = ("%d %s"):format(info.questID, (link:gsub("|", "||"))) end
            end
        end
        local bagItems = {}
        if C_Container and C_Container.GetContainerItemInfo and _G.GetItemSpell and _G.GetItemInfoInstant then
            for bag = 0, 4 do
                for slot = 1, (C_Container.GetContainerNumSlots and call(C_Container.GetContainerNumSlots, bag) or 0) do
                    local ci = call(C_Container.GetContainerItemInfo, bag, slot)
                    if type(ci) == "table" and ci.itemID then
                        local _, _, _, _, _, cls = call(GetItemInfoInstant, ci.itemID)
                        if cls == 12 and call(GetItemSpell, ci.itemID) then bagItems[#bagItems + 1] = tostring(ci.itemID) end
                    end
                end
            end
        end
        do
            local lib2 = _G.LibQuestieDB
            local bi = bagIndexDebug and bagIndexDebug() or nil
            local names = {}
            if bi then for nm, e in pairs(bi) do names[#names + 1] = nm .. " x" .. e.n end end
            table.sort(names)
            add("bag items seen by name (" .. #names .. "): " .. (#names > 0 and table.concat(names, ", ") or "none -- the bag scan found nothing, so C_Container.GetContainerItemInfo gave no hyperlink"))
            for i = 1, n do
                local info = C_QuestLog.GetInfo and call(C_QuestLog.GetInfo, i)
                if info and not info.isHeader and info.questID and lib2 and lib2.Quest then
                    local okR, req = pcall(lib2.Quest.Get, info.questID, "requiredSourceItems")
                    local okS2, src2 = pcall(lib2.Quest.Get, info.questID, "sourceItemId")
                    if okS2 and type(src2) == "number" and src2 > 0 then req = req and okR and type(req) == "table" and { src2, unpack(req) } or { src2 } end
                    if (okR or okS2) and type(req) == "table" and #req > 0 then
                        for _, id in ipairs(req) do
                            local okN, nm = pcall(lib2.Item.Get, id, "name")
                            local c = _G.GetItemCount and call(GetItemCount, id)
                            local h, lk, rid = M.ItemHave(id)
                            add(("quest %d needs item %s '%s': GetItemCount=%s, by-name=%s (real id %s)"):format(info.questID, tostring(id), tostring(okN and nm or "?"), tostring(c), tostring(h), tostring(rid)))
                        end
                    end
                end
            end
        end
        do
            local off = {}
            for _, k in ipairs(ns.SAFE or {}) do if ns.Off and ns.Off(k) then off[#off + 1] = k end end
            add("safe switches turned OFF: " .. (#off > 0 and table.concat(off, ", ") or "none") .. (#off > 0 and "  (type /et safe none, then /reload, to turn them back on)" or ""))
            local fr = M.frame
            local shown = {}
            for i, u in pairs((fr and fr.use) or {}) do if u:IsShown() then shown[#shown + 1] = ("row %d %s"):format(i, (tostring(u.link):gsub("|", "||"))) end end
            add("item buttons showing now: " .. (#shown > 0 and table.concat(shown, "; ") or "none"))
        end
        add("usable quest items in bags (item ids): " .. (#bagItems > 0 and table.concat(bagItems, ", ") or "none"))
        add(("quest item buttons: special-item function %s; %d quests carry a usable item%s"):format(type(fn) == "function" and "yes" or "NO", #found, #found > 0 and (": " .. table.concat(found, "; ")) or ""))
    end
    add(("food buff: %s, worst durability: %s"):format(tostring(self:FoodBuff()), self:Durability() and ("%d%%"):format(self:Durability() * 100) or "unknown"))
    do
        local ix = Z() and Z().index
        local k, v = next((ix and ix.dungeons) or {})
        if k then
            local shape = {}
            if type(v) == "table" then
                for i = 1, 5 do
                    local e = v[i]
                    shape[#shape + 1] = type(e) == "table" and ("table(" .. tostring(type(e[1]) == "table" and ("{" .. tostring(e[1][1]) .. "," .. tostring(e[1][2]) .. "," .. tostring(e[1][3]) .. "}") or e[1]) .. ")") or tostring(e)
                end
            end
            add("dungeon entry sample " .. tostring(k) .. ": " .. table.concat(shape, " | ") .. "  (door found: " .. tostring(M:DungeonLoc(ix, k) ~= nil) .. ")")
        end
    end
    add(("enabled %s, show %s, hide Blizzard tracker %s, pace %d"):format(tostring(self.enabled), tostring(self.db.show), tostring(self.db.hideBlizzard), self.db.pace or 0))
    for _, n in ipairs(BLIZZ_TRACKERS) do
        local f = _G[n]
        add(("Blizzard tracker frame %s: %s"):format(n, f and ((f.IsShown and f:IsShown()) and "shown" or "hidden") or "not present"))
    end
    local apis = { "GetQuestLogRewardXP", "UnitXP" }
    for _, n in ipairs(apis) do add(n .. ": " .. (type(_G[n]) == "function" and "present" or "MISSING")) end
    for _, n in ipairs({ "GetNumQuestLogEntries", "GetInfo", "IsComplete", "ReadyForTurnIn", "GetQuestObjectives" }) do
        add("C_QuestLog." .. n .. ": " .. ((C_QuestLog and C_QuestLog[n]) and "present" or "MISSING"))
    end
    add(("zone %s, level %s, quests in log %s, candidates %d, listed %d, hidden by pace %d"):format(
        tostring(self.zone), tostring(self.level), tostring(self.logCount), self.cands and #self.cands or 0, self.ranked and #self.ranked or 0, self.hiddenCount or 0))
    local r = self.runway
    if r and not r.done then
        add(("runway: next 5 levels need %d XP, quests cover %d (%d%%); to 60 need %d, cover %d (%d%%)"):format(
            floor(r.need5), floor(r.sup5), floor(r.cover5 * 100), floor(r.needAll), floor(r.supAll), floor(r.coverAll * 100)))
    end
    local n = 0
    for _ in pairs(self.db.learned or {}) do n = n + 1 end
    add("quest XP values learned from your log: " .. n)
    self:DbXP(0)
    local dn = 0
    if self.xpTable then for _ in pairs(self.xpTable) do dn = dn + 1 end end
    add("QuestieDB quest XP table: " .. (self.xpTable and (dn .. " quests (exact XP, no '~')") or "NOT available (XP is estimated)"))
    local pl = self.plan
    for _, a in ipairs(self.cands or {}) do
        if a.kind == "turnin" then
            add(("hand-in %s: %s away, %d unfinished solo quests hand in within 2 min of it%s"):format(tostring(a.title), fmtMin(a.minutes or 0), a.later or 0, a.batch and " -> waits for them" or ""))
        end
    end
    add("zone plan: " .. (pl and ((pl.dry and "zone dry, " or "") .. "move to " .. tostring(pl.name) .. " (" .. tostring(pl.ready) .. " ready)") or "stay here"))
    do
        local z = Z()
        local okz, zl = false, nil
        if z and z.ZoneList then okz, zl = pcall(z.ZoneList, z, "fit") end
        if okz and zl then
            for i = 1, math.min(3, #zl) do
                local e = zl[i]
                add(("zone guide #%d: %s  fit %d (comfy %d, stretch %d, too hard %d), hubs %d, log %d, xp %s, ~%s xp/hr, trip %s min"):format(
                    i, tostring(e.name), e.ready or 0, e.comfy or 0, e.stretch or 0, e.hard or 0, e.hubs or 0, e.log or 0,
                    tostring(math.floor(e.xp or 0)), tostring(math.floor(e.xph or 0)), tostring(e.travel and e.travel.min or "?")))
            end
        end
    end
    for i, a in ipairs(self.ranked or {}) do
        if i > 8 then break end
        add(("%d. %s %s  min %.1f  xp %d  value %d  score %.1f  loc %s"):format(i, a.kind, a.title or "?", a.minutes or -1, floor(a.xp or 0), floor(a.value or 0), a.score or 0,
            a.loc and ((a.loc.npc or "?") .. " " .. tostring(a.loc.x and floor(a.loc.x)) .. "," .. tostring(a.loc.y and floor(a.loc.y))) or "none"))
    end
    if self.lastError then add("last error: " .. self.lastError) end
    if self.err then add("status: " .. self.err) end
    return L
end

-- one switch for the whole smart-questing panel: off puts Blizzard's own quest tracker back exactly as it was
function M:SetActive(on)
    self.db.show = on and true or false
    self:ApplyBlizzard()
    self:Refresh(true)
    if not on and self.frame then self.frame:Hide() end
    if ns.Zones and ns.Zones.UI and ns.Zones.UI.UpdateSmart then ns.Zones.UI:UpdateSmart() end
    ns:Print(on and "Smart questing is on. Quest Compass is showing and Blizzard's tracker is hidden."
        or "Smart questing is off. Blizzard's normal quest tracker is back.")
end

function M:IsActive() return self.enabled and self.db.show and true or false end

function M:Command(arg)
    arg = (arg or ""):lower()
    local n = tonumber(arg:match("pace%s+(%d+)"))
    if n then
        self.db.pace = max(0, min(100, n))
        self:Refresh(true)
        ns:Print("Quest Compass pace set to " .. self.db.pace)
    elseif arg == "hide" then
        self.db.show = false; self:ApplyBlizzard(); self:Refresh()
    elseif arg == "blizzard" then
        self.db.hideBlizzard = not self.db.hideBlizzard; self:ApplyBlizzard()
        ns:Print("Blizzard's tracker is now " .. (self.db.hideBlizzard and "hidden" or "shown (until reload if it was hidden)"))
    elseif arg == "areas" then
        local st = M.AreaInfo()
        ns:Print("Map circles: " .. tostring(M.areaDbg or "never evaluated") .. (st or "")); if M.useDbg then ns:Print(M.useDbg) end; if M.tagDbg then ns:Print("blobs: " .. table.concat(M.tagDbg, " ")) end
        if areaFrame and WorldMapFrame then
            local function g(f) if not f then return "nil" end local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom(); return ("L%.0f R%.0f T%.0f B%.0f sc%.2f"):format(l or -1, r or -1, t or -1, b or -1, f:GetEffectiveScale() or 0) end
            local cv = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
            ns:Print("geom area " .. g(areaFrame) .. " | canvas " .. g(cv) .. " | scroll " .. g(WorldMapFrame.ScrollContainer) .. " | parent " .. tostring(areaFrame:GetParent() == cv))
            local f0 = areaTex[1]; if f0 then ns:Print("tex1 " .. g(f0) .. " clip=" .. tostring(cv and cv.GetClipsChildren and cv:GetClipsChildren())) end
        end
    elseif arg:match("^how%s+%d+") then
        local qid = tonumber(arg:match("how%s+(%d+)"))
        local lib = _G.LibQuestieDB
        local okx, ex = pcall(lib.Quest.Get, qid, "extraObjectives")
        local okr, rq = pcall(lib.Quest.Get, qid, "requiredSourceItems")
        ns:Print(("quest %d: extraObjectives=%s, requiredSourceItems=%s"):format(qid, okx and type(ex) == "table" and (#ex .. " entries") or tostring(ex), okr and type(rq) == "table" and (#rq .. " items") or tostring(rq)))
        local all = M.AreaBlobsAll({ id = qid })
        for area, list in pairs(all or {}) do
            local seen, t = {}, {}
            for _, b in ipairs(list) do local g = b.tag or "?"; if not seen[g] then seen[g] = true; t[#t + 1] = g end end
            ns:Print(("area %s (map %s): %d circles: %s"):format(tostring(area), tostring(areaMapFor(area)), #list, table.concat(t, ", ")))
        end
        local lib2 = _G.LibQuestieDB
        local okO, sp = pcall(lib2.Object.Get, 1770, "spawns")
        ns:Print("Flame of Uzel spawns: " .. (okO and type(sp) == "table" and (next(sp) and "found" or "empty") or tostring(sp)))
    elseif arg == "frames" then
        -- which map frames sit where: used to place the circle layer above the map art but below the player arrow
        local cv = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
        if not cv then ns:Print("map canvas not found"); return end
        ns:Print(("canvas level %s strata %s; our layer level %s strata %s"):format(tostring(cv:GetFrameLevel()), tostring(cv:GetFrameStrata()), areaFrame and tostring(areaFrame:GetFrameLevel()) or "-", areaFrame and tostring(areaFrame:GetFrameStrata()) or "-"))
        local out = {}
        for i, ch in ipairs({ cv:GetChildren() }) do
            if i > 40 then break end
            out[#out + 1] = ("%s:%s L%s %s%s"):format(tostring(ch:GetName() or ch:GetObjectType()), ch.pinTemplate or "", tostring(ch:GetFrameLevel()), tostring(ch:GetFrameStrata()), ch:IsShown() and "" or " (hidden)")
        end
        for i = 1, #out, 3 do ns:Print(table.concat(out, " | ", i, min(i + 2, #out))) end
        local sc = WorldMapFrame.ScrollContainer
        if sc then ns:Print("scrollcontainer L" .. tostring(sc:GetFrameLevel()) .. " " .. tostring(sc:GetFrameStrata())) end
    elseif arg == "clip" then
        -- draws a vertical bar every 5% across the map canvas under several parents, to see where the map clips overlays
        local cv = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
        if not cv then ns:Print("map canvas not found"); return end
        local chain, f = {}, cv
        while f and #chain < 8 do chain[#chain + 1] = ("%s[sc%.2f clip=%s lvl=%s strata=%s]"):format(tostring(f:GetName() or f:GetObjectType()), f:GetScale() or 0, tostring(f.GetClipsChildren and f:GetClipsChildren()), tostring(f:GetFrameLevel()), tostring(f:GetFrameStrata())); f = f:GetParent() end
        ns:Print("chain: " .. table.concat(chain, " < "))
        M.clipTest = M.clipTest or {}
        for _, t in ipairs(M.clipTest) do t:Hide() end
        local w, h = cv:GetWidth(), cv:GetHeight()
        for i = 1, 19 do
            local t = M.clipTest[i]
            if not t then t = (areaFrame or cv):CreateTexture(nil, "OVERLAY"); M.clipTest[i] = t end
            t:SetTexture("Interface\\Buttons\\WHITE8X8"); t:SetVertexColor(i % 2 == 0 and 1 or 0, 0, i % 2 == 0 and 0 or 1, 1)
            t:ClearAllPoints(); t:SetSize(4, h * 0.3); t:SetPoint("TOPLEFT", cv, "TOPLEFT", i * 0.05 * w, -h * (0.05 + (i % 3) * 0.3)); t:Show()
        end
        ns:Print("test bars drawn: 19 (every 5%, red/blue alternating, three rows). Tell me which are missing.")
    elseif arg == "rings" then
        -- which circle textures does this client have? draws candidates on a light and a dark strip, click the frame to close
        local f = _G.EvertallyRingTest
        if not f then
            f = CreateFrame("Button", "EvertallyRingTest", UIParent)
            f:SetSize(760, 190); f:SetPoint("CENTER", UIParent, "CENTER", 0, 200); f:SetFrameStrata("TOOLTIP")
            f.l = f:CreateTexture(nil, "BACKGROUND"); f.l:SetPoint("TOPLEFT"); f.l:SetPoint("RIGHT"); f.l:SetHeight(95); f.l:SetColorTexture(0.85, 0.7, 0.4, 1)
            f.d = f:CreateTexture(nil, "BACKGROUND"); f.d:SetPoint("BOTTOMLEFT"); f.d:SetPoint("RIGHT"); f.d:SetHeight(95); f.d:SetColorTexture(0.1, 0.1, 0.1, 1)
            f:SetScript("OnClick", function(self) self:Hide() end)
            local C = { "Interface\\CharacterFrame\\TempPortraitAlphaMask", "Interface\\Minimap\\MiniMap-TrackingBorder", "Interface\\Minimap\\UI-Minimap-Background",
                "Interface\\Common\\RingBorder", "Interface\\Cooldown\\ping4", "Interface\\Minimap\\Ping\\ping2", "Interface\\Buttons\\IconBorder-GlowRing", "Interface\\Common\\Indicator-Yellow" }
            f.t = {}
            for i, path in ipairs(C) do
                for row = 0, 1 do
                    local t = f:CreateTexture(nil, "ARTWORK")
                    t:SetSize(70, 70); t:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + (i - 1) * 92, -(12 + row * 95))
                    t:SetTexture(path); t:SetVertexColor(1, 0.3, 0.2, 1)
                end
                local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                fs:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + (i - 1) * 92, -86); fs:SetText(tostring(i)); fs:SetTextColor(0, 1, 0)
            end
        end
        f:Show()
        ns:Print("Ring test shown at the top of the screen: candidates 1 to 8. Click it to close.")
    elseif arg == "toggle" then
        self:SetActive(not self:IsActive())
    elseif arg == "" or arg == "show" then
        self:SetActive(true)
    else
        for _, l in ipairs(self:Probe()) do print(l) end
    end
end
