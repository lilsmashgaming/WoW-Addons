-- Zone Guide (module id "zones"): where-to-quest guide and quest-completion tracker built on QuestieDB's public API.
-- Nothing is bundled: quest, NPC and zone data are read at runtime from the QuestieDB addon
-- (installed together with Questie). Without it this module just says so.
--
-- What it answers:  "which zones suit my level?", "what can I still do here?", "where is it?",
-- "how much of this zone have I finished?".  Completion comes from the game client itself.
local ADDON, ns = ...
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local M = ns:NewModule("zones", "Zone Guide", {
    short = "Zones",
    alias = { "zones", "zone", "quests", "atlas", "compass", "quest" },
    noSession = true,
    defaults = {
        listFilter = "fit",     -- fit | progress | almost | all | dungeons | class
        sort = "level",         -- level | nearest
        hideTrivial = true,     -- hide grey quests from "available"
        showFuture = false,     -- show locked quests that are far above your level
        openMap = false,        -- open the world map when a waypoint is set (off: opening it from an addon can taint the map)
    },
    options = {
        { type = "cycle", key = "listFilter", label = "Zone list shows", choices = {
            { "route", "Level route" }, { "fit", "Best for me" }, { "progress", "In progress" },
            { "almost", "Closest to 100%" }, { "all", "All zones" }, { "dungeons", "Dungeons" }, { "class", "Class & professions" } } },
        { type = "cycle", key = "sort", label = "Sort quests", choices = {
            { "level", "By level" }, { "nearest", "Nearest first" } } },
        { type = "check", key = "showFuture", label = "Show locked quests far above my level" },
        { type = "check", key = "hideTrivial", label = "Hide grey (trivial) quests from Available" },
        { type = "check", key = "openMap", label = "Open the world map when I set a waypoint (can cause \"blocked action\" warnings)" },
    },
})
ns.Zones = M

-- QuestSort ids (negative zoneOrSort): class quests and profession-type quests
local CATEGORY = {
    [-81] = { "class", "WARRIOR", "Warrior" }, [-141] = { "class", "PALADIN", "Paladin" },
    [-261] = { "class", "HUNTER", "Hunter" }, [-162] = { "class", "ROGUE", "Rogue" },
    [-262] = { "class", "PRIEST", "Priest" }, [-82] = { "class", "SHAMAN", "Shaman" },
    [-161] = { "class", "MAGE", "Mage" }, [-61] = { "class", "WARLOCK", "Warlock" },
    [-263] = { "class", "DRUID", "Druid" },
    [-121] = { "profession", nil, "Blacksmithing", 164 }, [-181] = { "profession", nil, "Alchemy", 171 },
    [-182] = { "profession", nil, "Leatherworking", 165 }, [-201] = { "profession", nil, "Engineering", 202 },
    [-264] = { "profession", nil, "Tailoring", 197 }, [-24] = { "profession", nil, "Herbalism", 182 },
    [-101] = { "profession", nil, "Fishing", 356 }, [-304] = { "profession", nil, "Cooking", 185 },
    [-324] = { "profession", nil, "First Aid", 129 }, [-398] = { "profession", nil, "Riding" },
}

local FIELDS = { "name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces",
    "requiredClasses", "preQuestGroup", "preQuestSingle", "zoneOrSort", "requiredSkill", "specialFlags",
    "exclusiveTo", "nextQuestInChain", "requiredMinRep" }
-- newer QuestieDB versions also carry these gates; used when present
local FIELDS_EXT = { "name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces",
    "requiredClasses", "preQuestGroup", "preQuestSingle", "zoneOrSort", "requiredSkill", "specialFlags",
    "exclusiveTo", "nextQuestInChain", "requiredMinRep", "requiredSpell", "requiredSpecialization",
    "requiredMaxLevel", "availableUntilCompleted", "parentQuest", "requiredMaxRep" }

local SKILL_NAMES = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
    [182] = "Herbalism", [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring",
    [185] = "Cooking", [129] = "First Aid", [356] = "Fishing", [755] = "Jewelcrafting", [773] = "Inscription",
    [762] = "Riding" }

---------------------------------------------------------------------
-- Provider (QuestieDB)
---------------------------------------------------------------------
function M:Provider()
    local lib = _G.LibQuestieDB
    if not (lib and lib.Quest and lib.Npc and lib.Quest.GetAll and lib.Quest.GetAllIds) then
        return nil, "Zones needs the QuestieDB addon (it comes with Questie). Install it and /reload."
    end
    if lib.RequireContract then
        local ok, msg = lib.RequireContract(3)
        if not ok then return nil, "QuestieDB is out of date: " .. tostring(msg) end
    end
    return lib
end

local function loadTable(v)
    if type(v) == "table" then return v end
    if type(v) ~= "string" then return {} end
    local loader = loadstring or load
    local fn = loader(v, "=questiedb", "t", {})        -- data only: no access to game functions or globals
    if not fn then return {} end
    if setfenv then pcall(setfenv, fn, {}) end
    local ok, t = pcall(fn)
    return (ok and type(t) == "table") and t or {}
end

local function merged(a, b)
    local out = {}
    for k, v in pairs(loadTable(a)) do out[k] = v end
    for k, v in pairs(loadTable(b)) do out[k] = v end
    return out
end

local function hasBit(mask, bit)
    if not mask or mask == 0 then return true end
    if not bit or bit == 0 then return false end
    return floor(mask / bit) % 2 == 1        -- exact for doubles; avoids 32-bit bit ops
end

---------------------------------------------------------------------
-- Index (built once, lazily): quests grouped by zone
---------------------------------------------------------------------
function M:BuildIndex()
    if self.index then return self.index end
    local lib, why = self:Provider()
    if not lib then
        self.indexError = why
        return nil
    end
    self.indexError = nil

    local zoneDB
    pcall(function() zoneDB = lib.Support.Get("ZoneDB") end)
    local priv = (zoneDB and zoneDB.private) or {}
    local parents = merged(priv.subZoneToParentZone, priv.subZoneToParentZoneOverride)
    local areaToMap = merged(priv.areaIdToUiMapId, priv.areaIdToUiMapIdOverride)
    local mapToArea = merged(priv.uiMapIdToAreaId, priv.uiMapIdToAreaIdOverride)
    local dungeons = type(priv.dungeons) == "table" and priv.dungeons or {}

    local function root(z)
        for _ = 1, 4 do
            local p = parents[z]
            if not p or p == z then break end
            z = p
        end
        return z
    end

    -- maps the client reports (cities, small maps) that the reverse table lacks: derive from area -> map
    for area, map in pairs(areaToMap) do
        if map and map > 0 then
            local cur = mapToArea[map]
            if not cur then mapToArea[map] = area
            elseif cur ~= area and root(area) == area and root(cur) ~= cur then mapToArea[map] = area end
        end
    end

    local Q = lib.Quest
    local quests, byZone, byId = {}, {}, {}
    local allIds = Q.GetAllIds()
    local fields = FIELDS
    if allIds[1] and pcall(Q.GetAll, allIds[1], FIELDS_EXT) then fields = FIELDS_EXT end
    for _, id in ipairs(allIds) do
        local v = Q.GetAll(id, fields)
        if v then
            local z = v[10]
            local rec = {
                id = id, name = v[1] or ("Quest " .. id), start = v[2], finish = v[3],
                minLvl = v[4] or 0, lvl = v[5] or 0, races = v[6] or 0, classes = v[7] or 0,
                preG = v[8], preS = v[9], skill = v[11], flags = v[12] or 0,
                excl = v[13], nextChain = v[14], rep = v[15],
                spell = v[16], spec = v[17], maxLvl = v[18], untilDone = v[19], parent = v[20], maxRep = v[21],
            }
            rec.repeatable = (rec.flags % 2 == 1)
            if rec.lvl <= 0 then rec.lvl = rec.minLvl end
            byId[id] = rec
            local group
            if z and z > 0 then
                group = dungeons[z] and z or root(z)
            elseif z and CATEGORY[z] then
                group = z
            end
            if group then
                rec.zone = group
                local list = byZone[group]
                if not list then list = {}; byZone[group] = list end
                list[#list + 1] = rec
            end
            quests[#quests + 1] = rec
        end
    end

    -- reverse chain links: a quest that some other quest names as "next in chain" comes after it, even when its own
    -- prerequisite field is empty in the data
    local prevOf = {}
    for _, rec in ipairs(quests) do
        local nx = rec.nextChain
        if nx and nx > 0 and nx ~= rec.id and byId[nx] and not rec.repeatable then
            local l = prevOf[nx]; if not l then l = {}; prevOf[nx] = l end
            l[#l + 1] = rec.id
        end
    end

    self.index = { quests = quests, byZone = byZone, byId = byId, prevOf = prevOf, dungeons = dungeons,
        areaToMap = areaToMap, mapToArea = mapToArea, parents = parents, root = root, lib = lib }
    self.dirty = true
    return self.index
end

---------------------------------------------------------------------
-- Player profile + client state
---------------------------------------------------------------------
function M:Profile()
    local lib = self.index and self.index.lib or _G.LibQuestieDB
    local _, _, raceID = UnitRace("player")
    local _, classFile, classID = UnitClass("player")
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Alliance"
    local P = { level = UnitLevel("player") or 1, faction = (faction == "Horde") and "H" or "A", classFile = classFile }
    local masks = lib and lib.Enum and lib.Enum.raceMaskById
    P.raceMask = (masks and masks[raceID]) or (2 ^ ((raceID or 1) - 1))
    local ck = lib and lib.Enum and lib.Enum.classKeys
    P.classMask = (ck and ck[classFile]) or (2 ^ ((classID or 1) - 1))
    P.skills = M.ReadSkills()
    return P
end

-- Professions (and secondary skills) you have: { [skillLineId] = rank }, or nil when the client won't say.
function M.ReadSkills()
    local skills, haveApi
    pcall(function()
        if GetProfessions and GetProfessionInfo then
            haveApi = true
            skills = {}
            for _, idx in pairs({ GetProfessions() }) do
                if idx then
                    local _, _, rank, _, _, _, line = GetProfessionInfo(idx)
                    if line then skills[line] = rank or 1 end
                end
            end
        end
    end)
    if not (skills and next(skills)) then
        pcall(function()
            if GetNumSkillLines and GetSkillLineInfo then
                haveApi = true
                local byName = {}
                for id, name in pairs(SKILL_NAMES) do byName[name] = id end
                skills = skills or {}
                for i = 1, GetNumSkillLines() do
                    local name, isHeader, _, rank = GetSkillLineInfo(i)
                    if name and not isHeader and byName[name] then skills[byName[name]] = rank or 1 end
                end
            end
        end)
    end
    if haveApi then return skills or {} end
    return nil          -- the client has no way to tell us; callers then stay cautious instead of hiding
end

local function spellKnown(id)
    local known
    if IsPlayerSpell then
        local ok, r = pcall(IsPlayerSpell, id)
        if ok then known = r and true or false end
    end
    if known == nil and IsSpellKnown then
        local ok, r = pcall(IsSpellKnown, id)
        if ok then known = r and true or false end
    end
    return known            -- nil = the client can't tell us
end

local function repValue(faction)
    if GetFactionInfoByID then
        local ok, name, _, _, _, _, value = pcall(GetFactionInfoByID, faction)
        if ok and name then return value, name end
    end
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, d = pcall(C_Reputation.GetFactionDataByID, faction)
        if ok and type(d) == "table" and d.name then
            return d.currentStanding or d.earnedValue, d.name
        end
    end
    return nil
end

local function isCompleted(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, r = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        if ok then return r and true or false end
    end
    if IsQuestFlaggedCompleted then
        local ok, r = pcall(IsQuestFlaggedCompleted, id)
        if ok then return r and true or false end
    end
    return false
end

local function readLog()
    local set = {}
    pcall(function()
        if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
            local n = C_QuestLog.GetNumQuestLogEntries()
            for i = 1, n do
                local info = C_QuestLog.GetInfo(i)
                if info and not info.isHeader and info.questID then set[info.questID] = true end
            end
        end
    end)
    return set
end

-- Green/trivial range: use the client's number when it exists.
local function greenRange(level)
    local ok, lo = pcall(function()
        if C_QuestLog and C_QuestLog.GetTrivialRange then return (C_QuestLog.GetTrivialRange()) end
        if GetQuestGreenRange then return GetQuestGreenRange() end
    end)
    if ok and type(lo) == "number" and lo > 0 then return lo end
    if level < 6 then return 0 end
    if level < 40 then return 6 end
    return 8
end

---------------------------------------------------------------------
-- Quest state
---------------------------------------------------------------------
local npcFriendCache = {}
local function starterOK(rec, P, lib)
    local c = rec.start and rec.start[1]
    if not c or #c == 0 then return true end        -- object/item/area starts: assume fine
    for _, npc in ipairs(c) do
        local f = npcFriendCache[npc]
        if f == nil then
            local ok, v = pcall(lib.Npc.Get, npc, "friendlyToFaction")
            f = ok and (v or false) or false
            npcFriendCache[npc] = f
        end
        if f and f:find(P.faction, 1, true) then return true end
    end
    return false
end

-- returns state, reason
-- states: done | log | available | locked | other (not for this character) | skip (repeatable)
function M:State(rec, P, done, inLog)
    if rec.repeatable then return "skip" end
    if not hasBit(rec.races, P.raceMask) or not hasBit(rec.classes, P.classMask) then return "other" end
    if done[rec.id] then return "done" end
    if inLog[rec.id] then return "log" end
    local ix = self.index
    -- gates that make a quest not (or no longer) yours
    if rec.flags and floor(rec.flags / 2) % 2 == 1 then return "other" end            -- needs a world event
    if rec.maxLvl and rec.maxLvl > 0 and P.level > rec.maxLvl then return "other" end
    if rec.untilDone and rec.untilDone > 0 and done[rec.untilDone] then return "other" end
    if rec.spell and rec.spell > 0 and spellKnown(rec.spell) == false then return "other" end
    if rec.skill and type(rec.skill) == "table" and rec.skill[1] and P.skills and not P.skills[rec.skill[1]] then
        return "other"                                    -- a profession you don't have
    end
    if rec.maxRep and type(rec.maxRep) == "table" and rec.maxRep[1] then
        local have = repValue(rec.maxRep[1])
        if have and have >= (rec.maxRep[2] or 1e9) then return "other" end
    end
    if rec.excl then
        for _, q in ipairs(rec.excl) do
            if done[q] or inLog[q] then return "other" end
        end
    end
    if rec.nextChain and rec.nextChain > 0 and (done[rec.nextChain] or inLog[rec.nextChain]) then return "other" end
    if not starterOK(rec, P, ix.lib) then return "other" end

    if rec.preG then
        for _, q in ipairs(rec.preG) do
            if not done[q] then
                local pr = ix.byId[q]
                return "locked", "after: " .. (pr and pr.name or ("quest " .. q))
            end
        end
    end
    if rec.preS and #rec.preS > 0 then
        local ok = false
        for _, q in ipairs(rec.preS) do
            if done[q] then ok = true break end
        end
        if not ok then
            local pr = ix.byId[rec.preS[1]]
            return "locked", "after: " .. (pr and pr.name or ("quest " .. rec.preS[1]))
        end
    end
    local prev = ix.prevOf and ix.prevOf[rec.id]
    if prev and not (rec.preS and #rec.preS > 0) and not (rec.preG and #rec.preG > 0) then
        local any, ok = false, false
        for _, q in ipairs(prev) do
            local pr = ix.byId[q]
            if pr and hasBit(pr.races, P.raceMask) and hasBit(pr.classes, P.classMask) then
                any = true
                if done[q] then ok = true break end
            end
        end
        if any and not ok then
            local pr = ix.byId[prev[1]]
            return "locked", "after: " .. (pr and pr.name or ("quest " .. prev[1]))
        end
    end
    if rec.parent and rec.parent > 0 and not (inLog[rec.parent] or done[rec.parent]) then
        local pr = ix.byId[rec.parent]
        return "locked", "start: " .. (pr and pr.name or ("quest " .. rec.parent))
    end
    if P.level < rec.minLvl then return "locked", "needs level " .. rec.minLvl end
    if rec.skill and type(rec.skill) == "table" and rec.skill[1] then
        local have = P.skills and P.skills[rec.skill[1]]
        local need = rec.skill[2] or 1
        local nm = SKILL_NAMES[rec.skill[1]] or "profession"
        if have and have < need then return "locked", string.format("needs %s %d (you have %d)", nm, need, have) end
        if not P.skills then return "locked", "needs " .. nm .. " " .. need end
    end
    if rec.spec and rec.spec > 0 then return "locked", "needs a profession specialization" end
    if rec.rep and type(rec.rep) == "table" and rec.rep[1] then
        local have, name = repValue(rec.rep[1])
        if have and have < (rec.rep[2] or 0) then
            return "locked", "needs reputation with " .. (name or ("faction " .. rec.rep[1]))
        end
    end
    return "available"
end

-- Colour class of a quest relative to the player: red/orange/yellow/green/grey
function M.Difficulty(qlvl, level)
    local d = qlvl - level
    if d >= 5 then return "red" end
    if d >= 3 then return "orange" end
    if d >= -2 then return "yellow" end
    if d >= -greenRange(level) then return "green" end
    return "grey"
end

---------------------------------------------------------------------
-- Zone statistics (recomputed lazily when the client state changed)
---------------------------------------------------------------------
-- Completion tiers (a zone needs at least 3 quests to earn one)
M.TIERS = {
    { 0.25, "Bronze", { 0.80, 0.50, 0.20 } }, { 0.50, "Silver", { 0.75, 0.75, 0.80 } },
    { 0.75, "Gold", { 1.00, 0.82, 0.00 } }, { 1.00, "Platinum", { 0.55, 0.90, 1.00 } },
}
function M.TierIndex(pct, total)
    if not total or total < 3 then return 0 end
    local idx = 0
    for i, t in ipairs(M.TIERS) do if pct >= t[1] - 1e-9 then idx = i end end
    return idx
end

local function percentile(sorted, p)
    if #sorted == 0 then return 0 end
    return sorted[max(1, min(#sorted, floor(#sorted * p + 0.5)))]
end

-- Fire a celebration when a zone crosses into a higher tier. The first pass only records
-- where you already are, so existing progress doesn't spam you.
function M:CheckMilestones(list)
    local c = self.char
    local seeded = c.seeded
    for _, s in ipairs(list) do
        if not s.enemy and not s.dungeon then
            local old = c.tiers[s.zone] or 0
            if s.tier > old then
                c.tiers[s.zone] = s.tier
                if seeded and self.armed and self.OnMilestone then self:OnMilestone(s, s.tier) end
            end
        end
    end
    c.seeded = true
    self.armed = false
end

-- A turn-in is the only thing that arms celebrations, so a login that reads the quest log
-- late can never fire a pile of old milestones.
function M:OnTurnIn()
    self.armed = true
    self.doneDirty = true
    self:Invalidate()
    if C_Timer and C_Timer.After then
        C_Timer.After(2.2, function() if M.enabled then M:Stats() end end)
    end
end

-- Totals for the trophy line: tiers earned and overall completion across regular zones.
function M:Trophies()
    local stats = self:Stats()
    if not stats then return nil end
    local t = { tiers = { 0, 0, 0, 0 }, zones = 0, done = 0, total = 0 }
    for _, s in ipairs(self.statList) do
        if not s.category and not s.dungeon and not s.enemy and s.total >= 3 then
            t.zones = t.zones + 1
            t.done, t.total = t.done + s.done, t.total + s.total
            for i = 1, s.tier do t.tiers[i] = t.tiers[i] + 1 end
        end
    end
    return t
end

function M:SetSkipped(id, flag)
    self.char.skipped[id] = flag or nil
    self.dirty = true
end

-- Quests you have completed. One pass over every quest is the single costliest thing the Compass does, and the answer only
-- changes when you hand a quest in, so it is kept and rebuilt after a turn-in (or when asked).
function M:DoneSet(ix)
    if self.doneSet and not self.doneDirty then return self.doneSet end
    local done = {}
    local ok = pcall(function()
        local f = C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs
        if f then
            for _, id in ipairs(f()) do done[id] = true end
        else
            error("no bulk call")
        end
    end)
    if not ok then
        done = {}
        for _, rec in ipairs(ix.quests) do
            if isCompleted(rec.id) then done[rec.id] = true end
        end
    end
    self.doneSet, self.doneDirty = done, false
    return done
end

-- Quest-log updates also fire for every kill that moves an objective. Only a change in WHICH quests you hold
-- matters here, so compare a cheap signature and ignore the rest.
function M:OnLogUpdate()
    local n, sum = 0, 0
    for id in pairs(readLog()) do n = n + 1; sum = sum + id end
    local sig = n .. ":" .. sum
    if sig ~= self.logSig then
        self.logSig = sig
        self:Invalidate()
    end
end

-- Capital cities: their quests are errands and class quests, never a place to level
local CITY = { ["Undercity"] = true, ["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Stormwind City"] = true,
    ["Ironforge"] = true, ["Darnassus"] = true, ["Silvermoon City"] = true, ["The Exodar"] = true }
M.CITY = CITY

-- XP a quest pays at this level; the Compass's own estimate (exact table when the quest database has it)
function M:QuestXP(rec, level)
    local NU = ns.NextUp
    if NU and NU.EstXP then
        local ok, xp = pcall(NU.EstXP, NU, rec, level)
        if ok and type(xp) == "number" and xp > 0 then return xp end
    end
    return (rec.lvl or level) * 45
end

-- How a quest sits against your level. comfy = a good fight (up to 4 below, 1 above), stretch = 2-3 above, hard = 4+ above
-- (not counted: too many deaths and slow kills), grey = worthless XP.
function M.Fit(qlvl, level)
    local gap = (qlvl or level) - level
    if gap >= 4 then return "hard" end
    if gap >= 2 then return "stretch" end
    if M.Difficulty(qlvl, level) == "grey" or gap < -5 then return "grey" end
    return "comfy"
end

function M:ComputeStats()
    local ix = self:BuildIndex()
    if not ix then return nil end
    local P = self:Profile()
    self.char.skipped = self.char.skipped or {}
    self.char.tiers = self.char.tiers or {}
    local inLog = readLog()
    local done = self:DoneSet(ix)
    local stats, list = {}, {}
    for zone, quests in pairs(ix.byZone) do
        local s = { zone = zone, done = 0, log = 0, avail = 0, locked = 0, fit = 0, good = 0, ready = 0, lv = {}, states = {},
                    rlo = nil, rhi = nil, comfy = 0, stretch = 0, hard = 0, hlo = nil, xpPool = 0, logXP = 0, hubs = 0,
                    friendly = 0, hostile = 0 }
        local hubSeen = {}
        for _, rec in ipairs(quests) do
            local c = rec.start and rec.start[1]
            if c and #c > 0 and not rec.repeatable then
                if starterOK(rec, P, ix.lib) then s.friendly = s.friendly + 1 else s.hostile = s.hostile + 1 end
            end
            local st, why = self:State(rec, P, done, inLog)
            if st ~= "done" and st ~= "log" and st ~= "skip" and st ~= "other" and self.char.skipped[rec.id] then
                st = "skipped"
            end
            s.states[rec.id] = { st, why }
            if st == "done" then s.done = s.done + 1
            elseif st == "log" then
                s.log = s.log + 1
                -- a quest already in your log is worth its XP unless it is far above you
                local fitc = M.Fit(rec.lvl, P.level)
                s.logXP = s.logXP + self:QuestXP(rec, P.level) * ((fitc == "hard") and 0.3 or 1)
            elseif st == "available" then
                s.avail = s.avail + 1
                local fitc = M.Fit(rec.lvl, P.level)
                if fitc == "comfy" or fitc == "stretch" then
                    local w = (fitc == "comfy") and 1 or 0.6
                    if fitc == "comfy" then s.comfy = s.comfy + 1 else s.stretch = s.stretch + 1 end
                    s.fit = s.fit + w
                    s.ready = s.ready + 1
                    s.xpPool = s.xpPool + self:QuestXP(rec, P.level) * w
                    s.rlo = s.rlo and min(s.rlo, rec.lvl) or rec.lvl
                    s.rhi = s.rhi and max(s.rhi, rec.lvl) or rec.lvl
                    if fitc == "comfy" then s.good = s.good + 1 end
                    -- quest givers: quests that share a giver are one stop
                    local npc = rec.start and rec.start[1] and rec.start[1][1]
                    local key = npc or ("q" .. rec.id)
                    if not hubSeen[key] then hubSeen[key] = true; s.hubs = s.hubs + 1 end
                elseif fitc == "hard" then
                    s.hard = s.hard + 1
                    s.hlo = s.hlo and min(s.hlo, rec.lvl) or rec.lvl
                end
            elseif st == "locked" then s.locked = s.locked + 1
            elseif st == "skipped" then s.skipped = (s.skipped or 0) + 1 end
            if st == "done" or st == "log" or st == "available" or st == "locked" then
                s.lv[#s.lv + 1] = rec.lvl
            end
        end
        s.total = s.done + s.log + s.avail + s.locked
        if s.total > 0 then
            table.sort(s.lv)
            s.lo, s.hi = percentile(s.lv, 0.2), percentile(s.lv, 0.8)
            s.pct = s.done / s.total
            s.tier = M.TierIndex(s.pct, s.total)
            s.dungeon = ix.dungeons[zone] and true or false
            s.category = CATEGORY[zone] and CATEGORY[zone][1] or nil
            -- zone mostly run by the other faction: keep it out of "good for you" lists
            local g = s.friendly + s.hostile
            s.enemy = (not s.category) and (g >= 5) and (s.hostile / g > 0.7) or false
            s.name = self:ZoneName(zone)
            s.city = CITY[s.name] or false
            stats[zone] = s
            list[#list + 1] = s
        end
    end
    self.stats, self.statList, self.profile = stats, list, P
    self.dirty = false
    self:CheckMilestones(list)
    self.computedAt = GetTime()
    return stats
end

function M:Stats()
    if not self.index and not self:BuildIndex() then return nil end
    if not self.stats or (self.dirty and (GetTime() - (self.computedAt or 0)) > 2) then
        ns.Perf.Run("Compass stats", self.ComputeStats, self)      -- throttled: quest-log events fire in bursts
    end
    return self.stats
end

local zoneNames
function M:ZoneName(zone)
    local cat = CATEGORY[zone]
    if cat then return (cat[1] == "class") and (cat[3] .. " class quests") or cat[3] end
    local d = self.index and self.index.dungeons[zone]
    if d and d[1] then return d[1] end
    local n
    pcall(function()
        if C_Map and C_Map.GetAreaInfo then n = C_Map.GetAreaInfo(zone) end
    end)
    if n and n ~= "" then return n end
    if not zoneNames then
        zoneNames = {}
        local lib = self.index and self.index.lib
        local enum = lib and lib.Enum and lib.Enum.zoneIDs
        for k, v in pairs(enum or {}) do
            if not zoneNames[v] then
                local pretty = k:lower():gsub("_", " "):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)
                zoneNames[v] = pretty
            end
        end
    end
    return zoneNames[zone] or ("Zone " .. zone)
end


---------------------------------------------------------------------
-- Advice: why one zone beats another (plain words, from numbers the player can check)
--   score = quests you can do now (weighted by how well they fit your level)
--         + 1.5 for every quest already in your log in that zone
--         - 0.35 for every minute of travel from where you stand (when a route is known)
---------------------------------------------------------------------
local LOG_WEIGHT, MIN_PENALTY = 1.5, 0.35

-- the zone's first stop: where most of your open quests start or finish
function M:FirstHub(zone)
    local groups = self:ZoneQuests(zone)
    if not groups then return nil end
    local count, best, bestN = {}, nil, 0
    local function add(list)
        for _, e in ipairs(list) do
            local loc = e.loc
            if loc and loc.npc and loc.x then
                local key = loc.npc .. ":" .. tostring(loc.area or 0)
                local c = (count[key] or 0) + 1
                count[key] = c
                if c > bestN then best, bestN = loc, c end
            end
        end
    end
    add(groups.available); add(groups.log)
    return best
end

-- { min = minutes or nil, kind = "here" | "fly" | "walk" | "boat" | "unknown" }
function M:TravelEstimate(zone)
    self.travelCache = self.travelCache or {}
    local here = self:CurrentZone()
    local key = tostring(zone) .. ":" .. tostring(here)
    local c = self.travelCache[key]
    if c and (GetTime() - c.t) < 45 then return c end
    local res = { t = GetTime(), kind = "unknown" }
    if here and here == zone then
        res.min, res.kind = 0, "here"
    elseif self.Travel then
        local hub = self:FirstHub(zone)
        if hub then
            local ok, route = pcall(self.Travel.Route, self.Travel, zone, hub)
            if ok and type(route) == "table" and route.total then
                res.min = route.total
                local fly, boat = false, false
                for _, st in ipairs(route.steps or {}) do
                    if st.kind == "fly" then fly = true elseif st.kind == "boat" or st.kind == "zeppelin" then boat = true end
                end
                res.kind = fly and "fly" or (boat and "boat" or "walk")
            end
        end
    end
    self.travelCache[key] = res
    return res
end

local function minutesText(m)
    if m < 1 then return "under a minute" end
    return "about " .. floor(m + 0.5) .. " min"
end
M.MinutesText = minutesText

-- fills s.score (estimated XP per hour), s.travel and s.pros / s.cons (lists of short sentences).
-- The estimate: XP of the quests that fit your level (full for a good fight, 60% for a stretch) plus the XP of quests already in
-- your log, over the time it takes: the trip, a few minutes to settle in, and about 4.5-8 minutes per quest (less when many
-- quests share a giver). A zone with under 45 minutes of work is discounted: you would be moving again soon.
local WORK_MIN, WORK_MAX, SETTLE = 4.5, 8, 3
function M:Advice(s)
    local P = self.profile or self:Profile()
    local tr = self:TravelEstimate(s.zone)
    s.travel = tr
    local nq = (s.comfy or 0) + (s.stretch or 0)
    local hubs = max(1, s.hubs or 1)
    local per = math.max(WORK_MIN, math.min(WORK_MAX, 8 - 0.7 * (nq / hubs)))
    local work = nq * per + (s.log or 0) * 6                   -- minutes of questing available here
    local trip = tr.min or 12
    local xp = (s.xpPool or 0) + (s.logXP or 0)
    local minutes = trip + SETTLE + work
    local xph = (minutes > 0) and (xp / minutes * 60) or 0
    local sustain = math.min(1, work / 45) ^ 0.5
    s.xph, s.work, s.xp = xph, work, xp
    s.score = xph * sustain
    local pros, cons = {}, {}
    if nq > 0 then
        pros[#pros + 1] = string.format("%d quest%s at a good level for you (levels %d-%d)", nq, nq == 1 and "" or "s", s.rlo or 0, s.rhi or 0)
        if hubs > 0 and nq / hubs >= 3 then pros[#pros + 1] = string.format("Tight: %d quests from only %d quest givers", nq, hubs) end
    else
        cons[#cons + 1] = "No quests at a good level for you yet"
    end
    if xp > 0 then pros[#pros + 1] = string.format("About %s XP of quests, roughly %s XP/hr (an estimate)", M.Short(xp), M.Short(xph)) end
    if (s.log or 0) > 0 then
        pros[#pros + 1] = string.format("%d quest%s already in your log %s here", s.log, s.log == 1 and "" or "s", s.log == 1 and "is" or "are")
    end
    if (s.hard or 0) > 0 then cons[#cons + 1] = string.format("%d more are too hard for now (level %d and up)", s.hard, s.hlo or 0) end
    if nq > 0 and work < 30 then cons[#cons + 1] = string.format("Only about %d minutes of quests: you would be moving on soon", floor(work + 0.5)) end
    if tr.kind == "here" then pros[#pros + 1] = "You are standing in this zone"
    elseif tr.min then
        local how = (tr.kind == "fly") and " (flying)" or (tr.kind == "boat" and " (boat or zeppelin)" or " (on foot)")
        if tr.min <= 6 then pros[#pros + 1] = "Close: " .. minutesText(tr.min) .. " away" .. how
        elseif tr.min <= 14 then pros[#pros + 1] = "A short trip: " .. minutesText(tr.min) .. how
        else cons[#cons + 1] = "Far: " .. minutesText(tr.min) .. " away" .. how end
    else
        cons[#cons + 1] = "Travel time unknown (open a flight map once so I can learn your paths)"
    end
    if P and s.rlo and P.level < s.rlo - 1 then cons[#cons + 1] = "Your level is below the zone's range" end
    s.pros, s.cons = pros, cons
    return s
end

function M.Short(n)
    n = n or 0
    if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
    if n >= 1000 then return ("%dk"):format(floor(n / 1000 + 0.5)) end
    return tostring(floor(n))
end

-- the best zones right now, with advice filled in (cached with the stats)
function M:Ranked()
    local list = self:ZoneList("fit")
    return list
end

-- one or two sentences: why this zone is where it is in the ranking
function M:Verdict(s)
    local list = self:ZoneList("fit")
    local top, second = list[1], list[2]
    if not top then return "" end
    if s.zone == top.zone then
        local bits = {}
        if (s.log or 0) > 0 then bits[#bits + 1] = s.log .. " of your logged quests are here" end
        if s.travel and s.travel.kind == "here" then bits[#bits + 1] = "you are already here"
        elseif s.travel and s.travel.min and s.travel.min <= 14 then bits[#bits + 1] = "it is a short trip" end
        bits[#bits + 1] = ((s.comfy or 0) + (s.stretch or 0)) .. " quests fit your level, about " .. M.Short(s.xph or 0) .. " XP/hr"
        local txt = "Best pick right now: " .. table.concat(bits, ", ") .. "."
        if second then txt = txt .. " Next best: " .. second.name .. "." end
        return txt
    end
    local why = {}
    if (top.log or 0) > (s.log or 0) then why[#why + 1] = string.format("%d more of your logged quests", top.log - (s.log or 0)) end
    if (top.xph or 0) >= (s.xph or 0) * 1.2 then why[#why + 1] = string.format("about %s more XP per hour", M.Short((top.xph or 0) - (s.xph or 0))) end
    local tm, sm = top.travel and top.travel.min, s.travel and s.travel.min
    if tm and sm and sm - tm >= 5 then why[#why + 1] = string.format("%d min closer", floor(sm - tm + 0.5)) end
    if #why == 0 then
        if s.enemy then return "Mostly the other faction's zone." end
        return top.name .. " is just a little ahead overall."
    end
    return top.name .. " ranks higher: " .. table.concat(why, ", ") .. "."
end


---------------------------------------------------------------------
-- Level route: "from 35 to 37 go here". A forward simulation of your levelling, a leg at a time.
-- Each step picks the zone that gives the most XP per minute (trip + settling in + quest work) from the quests you
-- can still do, plays that zone out until it dries up (or the level range runs out), then picks the next one from there.
-- XP is an estimate: quest XP from the database plus about a third more for the kills on the way.
---------------------------------------------------------------------
local ROUTE_KILLS, ROUTE_MIN_PER_QUEST, ROUTE_SETTLE = 1.3, 6, 3

local function routeEligible(s, rec)
    local st = s.states[rec.id]
    local state, why = st and st[1], st and st[2]
    if state == "available" or state == "log" then return true end
    if state == "locked" and type(why) == "string" and (why:find("^needs level") or why:find("^after:") or why:find("^start:")) then return true end
    return false
end

function M:LevelRoute()
    local stats = self:Stats()
    local ix = self.index
    local P = self.profile
    if not (stats and ix and P) then return {} end
    local NU = ns.NextUp
    if not (NU and NU.EstXP and NU.XP_TO_NEXT) then return {} end
    local xpTab = NU.XP_TO_NEXT
    local cap = math.min(60, (GetMaxPlayerLevel and tonumber(GetMaxPlayerLevel())) or 60)
    local lvl = P.level
    if lvl >= cap then return {} end
    local xpIn = (UnitXP and UnitXP("player")) or 0

    -- zones that can be part of a route, each with its quests sorted by level
    local zones = {}
    for zone, s in pairs(stats) do
        if not (s.dungeon or s.enemy or s.city or s.category) then
            local q = {}
            for _, rec in ipairs(ix.byZone[zone] or {}) do
                if routeEligible(s, rec) and not (self.char.skipped and self.char.skipped[rec.id]) then q[#q + 1] = rec end
            end
            if #q >= 3 then
                table.sort(q, function(a, b) if a.lvl ~= b.lvl then return a.lvl < b.lvl end return a.id < b.id end)
                zones[#zones + 1] = { zone = zone, s = s, q = q, used = {} }
            end
        end
    end

    local xpMemo = {}
    local function xpFor(rec, l)
        local key = rec.id * 100 + l
        local v = xpMemo[key]
        if v == nil then v = NU:EstXP(rec, l) or 0; xpMemo[key] = v end
        return v
    end
    local function usable(rec, l)
        if rec.minLvl and rec.minLvl > l then return false end
        local f = M.Fit(rec.lvl, l)
        return f == "comfy" or f == "stretch"
    end
    -- run (or just measure) a stay in zone z from level l with xpIn
    local function stay(z, l, xin, commit)
        local tmp = {}
        local n, xp, mins = 0, 0, 0
        local startL = l
        while l < cap and l < startL + 6 do
            local pick
            for _, rec in ipairs(z.q) do
                if not z.used[rec.id] and not tmp[rec.id] and usable(rec, l) then pick = rec; break end
            end
            if not pick then break end
            tmp[pick.id] = true
            if commit then z.used[pick.id] = true end
            local g = xpFor(pick, l) * ROUTE_KILLS
            n = n + 1; xp = xp + g; mins = mins + ROUTE_MIN_PER_QUEST
            xin = xin + g
            while l < cap and xin >= (xpTab[l] or 1e9) do xin = xin - xpTab[l]; l = l + 1 end
        end
        return n, xp, mins, l, xin
    end

    local hubCache = {}
    local function hubOf(zone)
        local h = hubCache[zone]
        if h == nil then h = self:FirstHub(zone) or false; hubCache[zone] = h end
        return h or nil
    end
    local function travelMin(from, to)
        if not from then
            local tr = self:TravelEstimate(to)
            return (tr and tr.min) or 10
        end
        if from == to then return 0 end
        local T = self.Travel
        local a, b = hubOf(from), hubOf(to)
        if T and T.WalkMinutes and a and b and a.x and b.x then
            local ok, m = pcall(T.WalkMinutes, T, { zone = from, x = a.x, y = a.y }, { zone = to, x = b.x, y = b.y })
            if ok and type(m) == "number" then return m end
        end
        return 12
    end

    local legs = {}
    local here = self:CurrentZone()
    local cur = here
    local first = true
    while lvl < cap and #legs < 9 do
        -- quick pool score to keep the work small, then a real measure on the best few
        local cands = {}
        for _, z in ipairs(zones) do
            local n, xp, mins = stay(z, lvl, xpIn, false)
            if n >= 3 then cands[#cands + 1] = { z = z, rough = xp / (mins + 5) } end
        end
        table.sort(cands, function(a, b) return a.rough > b.rough end)
        local best, bestScore
        for i = 1, math.min(6, #cands) do
            local z = cands[i].z
            local n, xp, mins, l2 = stay(z, lvl, xpIn, false)
            local tr = (first and cur == z.zone) and 0 or travelMin(first and here or cur, z.zone)
            local score = xp / (tr + ROUTE_SETTLE + mins)
            if cur == z.zone then score = score * 1.15 end          -- staying put saves a trip
            if not bestScore or score > bestScore then best, bestScore = z, score; best.tr = tr end
        end
        if not best then break end
        local startL = lvl
        local tr = best.tr or 0
        local n, xp, mins, l2, x2 = stay(best, lvl, xpIn, true)
        if n == 0 then break end
        local prev = legs[#legs]
        if prev and prev.zone == best.zone then
            prev.to, prev.quests, prev.xp, prev.minutes = l2, prev.quests + n, prev.xp + xp, prev.minutes + mins
        else
            legs[#legs + 1] = { zone = best.zone, name = best.s.name, from = startL, to = l2, quests = n, xp = xp, minutes = mins, travel = tr, first = first }
        end
        lvl, xpIn = l2, x2
        cur = best.zone
        first = false
        if l2 == startL and n < 3 then break end
    end
    return legs
end


---------------------------------------------------------------------
-- Guide route: the classic zone order that levelling guides use, by faction. Each leg is { from, to, zone name, note }.
-- "start" means your race's starting zone. The Level route tab shows the legs from your level on, with how many quests
-- each zone still has for you; a leg whose zone has nothing left for you is marked and skipped by "where next".
---------------------------------------------------------------------
M.GUIDE = {
    Horde = {
        { 1, 6, "start" }, { 6, 12, "start2" }, { 10, 14, "Silverpine Forest", "Undead only", race = "Scourge" },
        { 12, 20, "The Barrens" }, { 20, 23, "Stonetalon Mountains" }, { 23, 25, "The Barrens", "Finish the Barrens' later quests" },
        { 25, 27, "Ashenvale" }, { 27, 30, "Thousand Needles" }, { 29, 31, "Hillsbrad Foothills" },
        { 31, 33, "Arathi Highlands" }, { 33, 35, "Desolace" }, { 35, 37, "Stranglethorn Vale", "Base at Grom'gol" },
        { 37, 38, "Dustwallow Marsh" }, { 38, 39, "Arathi Highlands", "Second visit: Hammerfall's later quests" },
        { 39, 40, "Badlands" }, { 40, 41, "Swamp of Sorrows" },
        { 41, 43, "Stranglethorn Vale", "Second visit: the later Booty Bay and Grom'gol quests" },
        { 43, 44, "Tanaris" }, { 44, 46, "Feralas", "Camp Mojache" }, { 46, 48, "The Hinterlands", "Revantusk Village" },
        { 48, 49, "Tanaris", "Second visit" }, { 49, 50, "Azshara" }, { 50, 52, "Un'Goro Crater" },
        { 52, 54, "Felwood" }, { 54, 55, "Burning Steppes" }, { 55, 56, "Winterspring" },
        { 56, 57, "Western Plaguelands" }, { 57, 58, "Eastern Plaguelands" }, { 58, 59, "Silithus" },
        { 59, 60, "Winterspring", "Finish Winterspring" },
    },
    Alliance = {
        { 1, 6, "start" }, { 6, 12, "start2" }, { 12, 15, "Westfall" }, { 12, 15, "Darkshore" },
        { 15, 18, "Loch Modan" }, { 18, 21, "Redridge Mountains" }, { 21, 24, "Duskwood" }, { 24, 26, "Ashenvale" },
        { 26, 28, "Wetlands" }, { 28, 30, "Hillsbrad Foothills" }, { 30, 32, "Arathi Highlands" },
        { 32, 34, "Stranglethorn Vale" }, { 34, 36, "Desolace" }, { 36, 38, "Dustwallow Marsh" },
        { 38, 40, "Stranglethorn Vale", "Second visit" }, { 38, 40, "Arathi Highlands", "Second visit: Refuge Pointe's later quests" }, { 40, 42, "Badlands" }, { 42, 44, "Swamp of Sorrows" },
        { 43, 45, "Tanaris" }, { 44, 46, "Feralas", "Feathermoon Stronghold" }, { 46, 48, "The Hinterlands" },
        { 48, 49, "Searing Gorge" }, { 49, 50, "Azshara" }, { 50, 52, "Un'Goro Crater" }, { 52, 54, "Felwood" },
        { 54, 55, "Burning Steppes" }, { 55, 56, "Winterspring" }, { 56, 57, "Western Plaguelands" },
        { 57, 58, "Eastern Plaguelands" }, { 58, 59, "Silithus" }, { 59, 60, "Winterspring", "Finish Winterspring" },
    },
}
local START = { Orc = { "Durotar" }, Troll = { "Durotar" }, Tauren = { "Mulgore" }, Scourge = { "Tirisfal Glades" },
    Human = { "Elwynn Forest" }, Dwarf = { "Dun Morogh" }, Gnome = { "Dun Morogh" }, NightElf = { "Teldrassil" } }

local function normName(n) return (tostring(n or ""):lower():gsub("^the ", ""):gsub("[^%a]", "")) end

function M:ZoneByName(name)
    local stats = self.stats or {}
    self.nameIndex = self.nameIndex or {}
    if self.nameIndexAt ~= self.computedAt then
        self.nameIndex, self.nameIndexAt = {}, self.computedAt
        for zone, st in pairs(stats) do
            if not st.category and not st.dungeon then self.nameIndex[normName(st.name)] = zone end
        end
    end
    return self.nameIndex[normName(name)]
end

-- quests in a zone that suit a level window: ready (available or unlocking soon) and already in your log
local function legQuests(self, zone, from, to)
    local st = self.stats and self.stats[zone]
    local ix = self.index
    if not (st and ix) then return 0, 0, 0 end
    local ready, log, xp = 0, 0, 0
    local NU = ns.NextUp
    for _, rec in ipairs(ix.byZone[zone] or {}) do
        local e = st.states[rec.id]
        local state, why = e and e[1], e and e[2]
        local okLvl = rec.lvl >= from - 3 and rec.lvl <= to + 3
        if okLvl and not (self.char.skipped and self.char.skipped[rec.id]) then
            if state == "log" then log = log + 1
            elseif state == "available" or (state == "locked" and type(why) == "string" and (why:find("^needs level") or why:find("^after:"))) then
                ready = ready + 1
            end
            if (state == "log" or state == "available") and NU and NU.EstXP then
                local ok, v = pcall(NU.EstXP, NU, rec, math.max(from, (self.profile and self.profile.level) or from))
                if ok and type(v) == "number" then xp = xp + v end
            end
        end
    end
    return ready, log, xp
end

function M:GuideRoute()
    local stats = self:Stats()
    local P = self.profile
    if not (stats and P) then return {} end
    local fac = (UnitFactionGroup and UnitFactionGroup("player")) or P.faction or "Horde"
    local race = (UnitRace and select(2, UnitRace("player"))) or ""
    local list = M.GUIDE[fac] or M.GUIDE.Horde
    local legs = {}
    local here = self:CurrentZone()
    for _, g in ipairs(list) do
        local from, to, name, note = g[1], g[2], g[3], g[4]
        if not g.race or g.race == race then
            if name == "start" or name == "start2" then name = (START[race] or { "Durotar" })[1] end
            if to > P.level or (to == P.level and from == P.level) then
                local zone = self:ZoneByName(name)
                if zone then
                    local ready, log, xp = legQuests(self, zone, from, to)
                    local leg = { zone = zone, name = stats[zone].name, from = from, to = to, note = note, quests = ready + log,
                        ready = ready, log = log, xp = xp, minutes = (ready + log) * 6, guide = true }
                    leg.empty = (ready + log) == 0
                    leg.current = (from <= P.level and P.level < to) or (P.level < from and not legs[1])
                    legs[#legs + 1] = leg
                end
            end
        end
    end
    -- first leg with quests left is where you should be now
    local nowLeg
    for _, l in ipairs(legs) do if not l.empty then nowLeg = l; break end end
    for _, l in ipairs(legs) do l.now = (l == nowLeg) end
    if nowLeg then
        local tr = (nowLeg.zone == here) and { min = 0, kind = "here" } or self:TravelEstimate(nowLeg.zone)
        nowLeg.travel = tr and tr.min
        nowLeg.first = true
    end
    return legs, nowLeg
end

-- the zone the guide wants you in right now (nil when it has nothing)
function M:GuideNext()
    self:Stats()
    local key = tostring(self.computedAt) .. ":" .. tostring(self.profile and self.profile.level)
    if self.guideKey == key and self.guideLegs then return self.guideNow, self.guideLegs end
    local ok, legs, nowLeg = pcall(self.GuideRoute, self)
    if ok then self.guideKey, self.guideLegs, self.guideNow = key, legs, nowLeg; return nowLeg, legs end
end

-- the leg list as zone-stat copies so the Zone Guide can show it like any other tab
function M:RouteList()
    local legs = self:GuideRoute()
    local stats = self.stats or {}
    local out, seen = {}, {}
    for i, leg in ipairs(legs) do
        local base = stats[leg.zone]
        if base then
            local e = setmetatable({ leg = leg, rank = i, star = leg.now, rlo = leg.from, rhi = leg.to }, { __index = base })
            if seen[leg.zone] then e.name = base.name .. " (again)" end
            seen[leg.zone] = true
            local lv = (leg.from == leg.to) and ("level " .. leg.from) or ("levels " .. leg.from .. " to " .. leg.to)
            local nxt
            for j = i + 1, #legs do if not legs[j].empty then nxt = legs[j]; break end end
            e.pros, e.cons = {}, {}
            if leg.empty then
                e.cons[1] = "Nothing left here for " .. lv .. ": you have done it, or its quests are gone. Skip it."
            else
                e.pros[1] = string.format("The guide's stop for %s: %d quest%s for you here (%d to pick up, %d in your log)", lv, leg.quests, leg.quests == 1 and "" or "s", leg.ready, leg.log)
                if leg.xp > 0 then e.pros[#e.pros + 1] = string.format("About %s XP from these quests (an estimate, kills not counted)", M.Short(leg.xp)) end
                if leg.travel and leg.travel > 0 then e.pros[#e.pros + 1] = "Trip from here: " .. M.MinutesText(leg.travel) end
            end
            if leg.note then e.pros[#e.pros + 1] = leg.note end
            if nxt then e.cons[#e.cons + 1] = "Then: " .. nxt.name .. " (" .. nxt.from .. "-" .. nxt.to .. ")" end
            e.verdictText = leg.now and ("Go here now. " .. (nxt and ("After this: " .. nxt.name .. ".") or "")) or
                (leg.empty and "Already done: skip this stop." or ("Step " .. i .. " of the route."))
            out[#out + 1] = e
        end
    end
    return out
end


---------------------------------------------------------------------
-- Quest log clean-up: which logged quests to drop to make room. Class and profession quests, and quests you can hand in, are kept.
-- A quest scores higher (drop sooner) when its zone is not among the next stops of your Level route, when it is well above your
-- level, when it is a dungeon (group) quest, or when it is grey. Abandoning loses the progress but the quest can be picked up again.
---------------------------------------------------------------------
function M:DropAdvice()
    local stats = self:Stats()
    local ix, P = self.index, self.profile
    if not (stats and ix and P) then return nil end
    local legs = self:GuideRoute()
    local here = self:CurrentZone()
    -- the route stop (if any) where a quest of this zone and level gets done
    local function routeLeg(zone, lvl)
        for _, leg in ipairs(legs) do
            if leg.zone == zone and lvl >= leg.from - 3 and lvl <= leg.to + 4 then return leg end
        end
    end
    -- every zone on the route, earlier stops included (quests left over there are fine while they still give good XP)
    local routeZone = {}
    local fac = (UnitFactionGroup and UnitFactionGroup("player")) or "Horde"
    for _, g in ipairs(M.GUIDE[fac] or M.GUIDE.Horde) do
        local z = g[3] ~= "start" and g[3] ~= "start2" and self:ZoneByName(g[3])
        if z then routeZone[z] = true end
    end
    local out, keep, kept = {}, 0, {}
    for zone, st in pairs(stats) do
        for _, rec in ipairs(ix.byZone[zone] or {}) do
            local e = st.states[rec.id]
            if e and e[1] == "log" then
                local ready = false
                if C_QuestLog then
                    local ok, v = pcall(C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete, rec.id)
                    ready = ok and v and true or false
                end
                local why, score, keepWhy = {}, 0, nil
                local diff = M.Difficulty(rec.lvl, P.level)
                local leg = (not st.dungeon) and routeLeg(zone, rec.lvl)
                if st.category == "class" or st.category == "profession" then
                    score = -20; keepWhy = (st.category == "class") and "class quest" or "profession quest"
                elseif ready then
                    score = -20; keepWhy = "ready to hand in"
                elseif st.dungeon then
                    -- a dungeon quest is worth keeping while the dungeon suits your level
                    if rec.lvl >= P.level + 6 then score = score + 3; why[#why + 1] = "dungeon quest, level " .. rec.lvl .. " (too high for a while)"
                    elseif diff == "grey" then score = score + 3; why[#why + 1] = "dungeon quest gone grey"
                    else score = 1; why[#why + 1] = "dungeon quest: keep it if you plan a group run" end
                else
                    if leg then
                        keepWhy = ("on your route: %s, levels %d-%d"):format(leg.name, leg.from, leg.to)
                        if rec.lvl >= P.level + 6 then score = 1; why[#why + 1] = keepWhy .. ", but level " .. rec.lvl .. " is a while off" end
                    elseif routeZone[zone] and diff ~= "grey" and rec.lvl <= P.level + 3 then
                        keepWhy = ("worth finishing: %s, still good XP"):format(st.name)
                    elseif zone == here and diff ~= "grey" then
                        keepWhy = "you are in this zone"
                    else
                        score = score + 3; why[#why + 1] = st.name .. " is not on your route at this level"
                        if rec.lvl >= P.level + 5 then score = score + 1; why[#why + 1] = "level " .. rec.lvl .. ", well above you" end
                    end
                    if diff == "grey" then score = score + 2; why[#why + 1] = "grey, little XP" end
                end
                if score > 0 then
                    out[#out + 1] = { id = rec.id, name = rec.name, lvl = rec.lvl, zone = st.name, score = score, why = table.concat(why, "; "), strong = score >= 3 }
                else
                    keep = keep + 1
                    kept[#kept + 1] = { id = rec.id, name = rec.name, lvl = rec.lvl, zone = st.name, why = keepWhy or "worth doing" }
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.lvl > b.lvl end)
    table.sort(kept, function(a, b) return a.lvl < b.lvl end)
    return out, keep, kept
end

-- Ordered zone list for the chosen filter
function M:ZoneList(filter)
    local stats = self:Stats()
    if not stats then return {} end
    if filter == "route" then return self:RouteList(), self.profile end
    local out = {}
    local P = self.profile
    for _, s in ipairs(self.statList) do
        local include
        if filter == "class" then
            local skillId = CATEGORY[s.zone] and CATEGORY[s.zone][4]
            include = (s.category == "profession") and (not skillId or not P or not P.skills or P.skills[skillId] ~= nil)
                or (s.category == "class" and CATEGORY[s.zone][2] == (P and P.classFile))
        elseif s.category then include = false
        elseif filter == "fit" then include = (not s.dungeon) and (not s.enemy) and (not s.city) and ((s.fit >= 3 and s.avail > 0) or s.log > 0 or (s.zone == self:CurrentZone() and (s.ready or 0) > 0))
        elseif filter == "progress" then include = (not s.dungeon) and (not s.enemy) and s.done > 0 and s.done < s.total
        elseif filter == "almost" then include = (not s.dungeon) and (not s.enemy) and s.total >= 3 and s.pct >= 0.5 and s.pct < 1
        elseif filter == "dungeons" then include = s.dungeon
        else include = (not s.dungeon) and s.total >= 3 end
        if include then out[#out + 1] = s end
    end
    if filter == "class" then
        table.sort(out, function(a, b)
            if (a.category == "class") ~= (b.category == "class") then return a.category == "class" end
            return a.name < b.name
        end)
    elseif filter == "fit" then
        -- rough first cut by fit so only the plausible zones get a travel estimate
        table.sort(out, function(a, b)
            if (a.fit + (a.log or 0) * 1.5) ~= (b.fit + (b.log or 0) * 1.5) then return (a.fit + (a.log or 0) * 1.5) > (b.fit + (b.log or 0) * 1.5) end
            return a.name < b.name
        end)
        local cut = out[1] and out[1].fit * 0.3 or 0
        local kept = {}
        for _, s in ipairs(out) do
            if (s.fit >= cut or (s.log or 0) > 0 or s.zone == self:CurrentZone()) and #kept < 10 then kept[#kept + 1] = s end
        end
        out = kept
        for _, s in ipairs(out) do self:Advice(s) end
        table.sort(out, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            return a.name < b.name
        end)
        for i, s in ipairs(out) do s.star = (i <= 3); s.rank = i end
    elseif filter == "almost" then
        table.sort(out, function(a, b)
            local ra, rb = a.total - a.done, b.total - b.done
            if ra ~= rb then return ra < rb end
            return a.name < b.name
        end)
    elseif filter == "progress" then
        table.sort(out, function(a, b)
            if a.pct ~= b.pct then return a.pct > b.pct end
            return a.name < b.name
        end)
    else
        table.sort(out, function(a, b)
            if a.lo ~= b.lo then return a.lo < b.lo end
            return a.name < b.name
        end)
    end
    if filter ~= "fit" then for _, s in ipairs(out) do s.star = false end end
    return out, P
end

---------------------------------------------------------------------
-- Locations (quest giver / turn-in) and waypoints
---------------------------------------------------------------------
function M:PlayerPos()
    local ok, map, x, y = pcall(function()
        local m = C_Map.GetBestMapForUnit("player")
        if not m then return nil end
        local pos = C_Map.GetPlayerMapPosition(m, "player")
        if not pos then return m end
        local px, py = pos:GetXY()
        return m, px * 100, py * 100
    end)
    if ok then return map, x, y end
end

-- kind = "start" | "finish". Returns { npc=, area=, x=, y= } or nil
function M:Locate(rec, kind)
    local ix = self.index
    local src = (kind == "finish") and rec.finish or rec.start
    if not src then return nil end
    local pm, ppx, ppy = self:PlayerPos()
    local best
    local function consider(entity, id, fallback)
        local E = ix.lib[entity]
        if not (E and E.Get) then return end
        local okS, spawns = pcall(E.Get, id, "spawns")
        local okN, name = pcall(E.Get, id, "name")
        name = (okN and name) or (fallback .. " " .. id)
        if okS and type(spawns) == "table" then
            for area, pts in pairs(spawns) do
                for _, pt in ipairs(pts) do
                    local x, y = pt[1], pt[2]
                    local d = (ix.root(area) == rec.zone) and 0 or 1000
                    local near
                    if pm and ppx and ix.areaToMap[area] == pm then
                        near = abs(x - ppx) + abs(y - ppy)
                        d = d + near
                    end
                    if not best or d < best.d then
                        best = { npc = name, area = area, x = x, y = y, d = d, near = near }
                    end
                end
            end
        elseif not best then
            best = { npc = name, d = 5000 }
        end
    end
    for _, id in ipairs(src[1] or {}) do consider("Npc", id, "NPC") end
    for _, id in ipairs(src[2] or {}) do consider("Object", id, "Object") end
    if not best and src[3] and #src[3] > 0 then
        best = { npc = "starts from an item", d = 9000 }
    end
    return best
end

-- Open the world map on a given map so the waypoint is visible. The Zone Guide steps aside
-- (it would sit on top of the map) and comes back when the map is closed.
function M:ShowMap(uiMap, asked)
    -- asked: you clicked something to go there. The setting only covers the map opening by itself.
    if not (self.db.openMap or asked) or not uiMap or (ns.Off and ns.Off("map")) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    pcall(function()
        local UI = self.UI
        if UI and UI.frame and UI.frame:IsShown() then
            UI.frame:Hide()
            UI.hiddenForMap = true
        end
        for _, n in ipairs({ "EvertallyHub", "EvertallyHandy" }) do
            local w = _G[n]
            if w and w:IsShown() then w:Hide(); self.hidForMap = self.hidForMap or {}; self.hidForMap[w] = true end
        end
        if OpenWorldMap then
            OpenWorldMap(uiMap)
        elseif WorldMapFrame then
            if not WorldMapFrame:IsShown() then ShowUIPanel(WorldMapFrame) end
            if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(uiMap) end
        end
        if WorldMapFrame and not self.mapHooked and WorldMapFrame.HookScript then
            self.mapHooked = true
            WorldMapFrame:HookScript("OnHide", function()
                local u = M.UI
                if u and u.hiddenForMap and u.frame then u.hiddenForMap = false; u.frame:Show() end
                for w in pairs(M.hidForMap or {}) do w:Show() end
                M.hidForMap = nil
            end)
        end
    end)
end

-- Open the game's quest log on one of your logged quests. The Zone Guide steps aside like it does for the map.
M.hookedFrames = setmetatable({}, { __mode = "k" })
function M:OpenQuest(questId)
    if InCombatLockdown and InCombatLockdown() then return false end
    local idx = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(questId)
    if not idx or idx <= 0 then return false end
    local opened
    local UI = self.UI
    local wasShown = UI and UI.frame and UI.frame:IsShown()
    local function tryit(fn) if not opened then opened = select(1, pcall(fn)) and true or false end end
    if C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, questId) end
    if QuestMapFrame_OpenToQuestDetails then
        tryit(function() QuestMapFrame_OpenToQuestDetails(questId); if WorldMapFrame and not WorldMapFrame:IsShown() then ShowUIPanel(WorldMapFrame) end end)
    elseif QuestLog_OpenToQuest then
        tryit(function() QuestLog_OpenToQuest(idx) end)
    elseif _G.QuestLogFrame then
        tryit(function() if SelectQuestLogEntry then SelectQuestLogEntry(idx) end; ShowUIPanel(QuestLogFrame) end)
    elseif ToggleQuestLog then
        tryit(function() ToggleQuestLog() end)
    end
    if opened and wasShown then
        UI.frame:Hide()
        UI.hiddenForMap = true
        for _, fr in ipairs({ _G.WorldMapFrame, _G.QuestLogFrame }) do
            if fr and fr.HookScript and not M.hookedFrames[fr] then
                M.hookedFrames[fr] = true                       -- kept in our own table: never write fields onto the game's frames
                fr:HookScript("OnHide", function()
                    local u = M.UI
                    if u and u.hiddenForMap and u.frame then u.hiddenForMap = false; u.frame:Show() end
                for w in pairs(M.hidForMap or {}) do w:Show() end
                M.hidForMap = nil
                end)
            end
        end
    end
    return opened
end

function M:Waypoint(loc, openMap)
    if not (loc and loc.x) then
        ns:Print("No map location is known for that one.")
        return false
    end
    local uiMap = (self.Travel and self.Travel:MapFor(loc.area)) or self.index.areaToMap[loc.area]
    local label = string.format("%s (%.1f, %.1f)", loc.npc or "?", loc.x, loc.y)
    if uiMap and uiMap > 0 then
        if TomTom and TomTom.AddWaypoint then
            local ok = pcall(TomTom.AddWaypoint, TomTom, uiMap, loc.x / 100, loc.y / 100, { title = loc.npc })
            if ok then ns:Print("TomTom waypoint: " .. label); if openMap ~= false then self:ShowMap(uiMap, openMap == true) end return true end
        end
        local ok = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, loc.x / 100, loc.y / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end)
        if ok then ns:Print("Waypoint set: " .. label); if openMap ~= false then self:ShowMap(uiMap, openMap == true) end return true end
    end
    ns:Print("Go to " .. label .. " in " .. self:ZoneName(loc.area or 0) .. " (couldn't place a map waypoint).")
    return false
end

---------------------------------------------------------------------
-- Quest list for one zone (what the Zone Guide shows on the right)
---------------------------------------------------------------------
function M:ZoneQuests(zone, only)
    local stats = self:Stats()
    local s = stats and stats[zone]
    if not s then return nil end
    local P = self.profile
    local groups = { log = {}, available = {}, locked = {}, done = {}, skipped = {}, later = 0 }
    for _, rec in ipairs(self.index.byZone[zone]) do
        local st = s.states[rec.id]
        local state, why = st[1], st[2]
        if groups[state] then
            local trivial = (state == "available") and M.Difficulty(rec.lvl, P.level) == "grey"
            local future = (state == "locked") and (rec.minLvl > P.level + 3 or rec.lvl > P.level + 6)
            if future and not self.db.showFuture then
                groups.later = groups.later + 1
                groups.laterLevel = min(groups.laterLevel or 999, max(rec.minLvl, rec.lvl - 5))
            elseif not (trivial and self.db.hideTrivial) then
                groups[state][#groups[state] + 1] = { rec = rec, state = state, why = why,
                    color = M.Difficulty(rec.lvl, P.level), hidden = trivial }
            end
        end
    end
    local nearest = self.db.sort == "nearest"
    for key, list in pairs(groups) do
        if type(list) == "table" and (not only or only[key]) then
        for _, e in ipairs(list) do
            e.loc = self:Locate(e.rec, (key == "log" or key == "done") and "finish" or "start")
        end
        table.sort(list, function(a, b)
            if nearest and key == "available" then
                local da = a.loc and a.loc.near or 1e9
                local db = b.loc and b.loc.near or 1e9
                if da ~= db then return da < db end
            end
            if a.rec.lvl ~= b.rec.lvl then return a.rec.lvl < b.rec.lvl end
            return a.rec.name < b.rec.name
        end)
        end
    end
    return groups, s
end

---------------------------------------------------------------------
-- Current-zone progress row (optional, for any window)
---------------------------------------------------------------------
-- Zone for a UI map id. QuestieDB's tables miss some maps (cities, small maps), so fall back to the
-- map's own name, then its parent maps. Learned answers are cached.
function M:ZoneForMap(m)
    local ix = self.index
    if not (ix and m) then return nil end
    local area = ix.mapToArea[m]
    if area then return area end
    if C_Map and C_Map.GetMapInfo then
        local names = ix.zoneByName
        if not names then
            names = {}
            for zone in pairs(ix.byZone) do names[self:ZoneName(zone):lower()] = zone end
            ix.zoneByName = names
        end
        local cur = m
        for _ = 1, 4 do
            local ok, info = pcall(C_Map.GetMapInfo, cur)
            if not (ok and info) then break end
            local z = info.name and names[info.name:lower()]
            if z then
                ix.mapToArea[m] = z
                if not ix.areaToMap[z] and cur == m then ix.areaToMap[z] = m end
                return z
            end
            if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == cur then break end
            cur = info.parentMapID
        end
    end
end

function M:CurrentZone()
    local ix = self.index
    if not ix then return nil end
    local m = self:PlayerPos()
    local area = self:ZoneForMap(m)
    if area then return ix.root(area) end
end

function M:Invalidate()
    self.dirty = true
    if self.OnDirty then self:OnDirty() end
end

function M:OnEnable()
    if self.db and not self.db.routeSeen then self.db.routeSeen = true; self.db.listFilter = "route" end   -- the new Level route tab opens first, once
    if not self.db.openMapMigrated then self.db.openMapMigrated = true; self.db.openMap = false end   -- 0.29.1: map opening starts off
    self:RegisterEvent("QUEST_LOG_UPDATE", "OnLogUpdate")
    self:RegisterEvent("QUEST_TURNED_IN", "OnTurnIn")
    self:RegisterEvent("QUEST_ACCEPTED", "Invalidate")
    self:RegisterEvent("PLAYER_LEVEL_UP", "Invalidate")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "Invalidate")
    pcall(self.RegisterEvent, self, "TAXIMAP_OPENED", "OnTaxiOpen")
    pcall(self.RegisterEvent, self, "TAXIMAP_CLOSED", "OnTaxiClose")
    for _, ev in ipairs({ "SPELLS_CHANGED", "SKILL_LINES_CHANGED", "UPDATE_FACTION" }) do
        pcall(self.RegisterEvent, self, ev, "Invalidate")
    end
end

function M:OnTaxiOpen()
    self.taxiSeen = true
    if self.Travel then self.Travel:Record(); self.Travel:ShowButton(true) end
end

function M:OnTaxiClose()
    if self.Travel then self.Travel:ShowButton(false) end
end

function M:ResetData() end

M:RegisterRow({ key = "here", label = "Zone quests", default = false,
    get = function()
        if not M:BuildIndex() then return "|cff888888needs QuestieDB|r" end
        local z = M:CurrentZone()
        local s = z and M:Stats() and M.stats[z]
        if not s then return "|cff888888--|r" end
        return string.format("%s  |cff9a9a9a%d/%d|r  %d open", s.name, s.done, s.total, s.avail)
    end })

---------------------------------------------------------------------
-- Why is this quest (not) offered to me?  Used by tooltips and /et why
---------------------------------------------------------------------
local function className(mask)
    local lib = _G.LibQuestieDB
    local ck = lib and lib.Enum and lib.Enum.classKeys
    if not (ck and mask and mask > 0) then return nil end
    local names = {}
    for name, bit in pairs(ck) do if hasBit(mask, bit) then names[#names + 1] = name:sub(1, 1) .. name:sub(2):lower() end end
    table.sort(names)
    return #names > 0 and table.concat(names, ", ") or nil
end

function M:Requirements(rec)
    local r = {}
    r[#r + 1] = string.format("Level %d (quest level %d)", rec.minLvl, rec.lvl)
    local cn = className(rec.classes)
    if cn then r[#r + 1] = "Classes: " .. cn end
    if rec.races and rec.races > 0 then r[#r + 1] = "Races restricted (mask " .. rec.races .. ")" end
    if rec.skill and type(rec.skill) == "table" and rec.skill[1] then
        r[#r + 1] = string.format("Skill: %s %d", SKILL_NAMES[rec.skill[1]] or ("#" .. rec.skill[1]), rec.skill[2] or 1)
    end
    if rec.spell and rec.spell > 0 then
        local n = GetSpellInfo and GetSpellInfo(rec.spell)
        r[#r + 1] = "Needs spell: " .. (n or ("#" .. rec.spell))
    end
    if rec.spec and rec.spec > 0 then r[#r + 1] = "Needs a profession specialization" end
    if rec.maxLvl and rec.maxLvl > 0 then r[#r + 1] = "Only up to level " .. rec.maxLvl end
    if rec.rep and type(rec.rep) == "table" and rec.rep[1] then r[#r + 1] = "Needs reputation (faction " .. rec.rep[1] .. ")" end
    if rec.flags and floor(rec.flags / 2) % 2 == 1 then r[#r + 1] = "Only during a world event" end
    return r
end

function M:Why(text)
    local ix = self:BuildIndex()
    if not ix then ns:Print(self.indexError or "No quest data."); return end
    text = (text or ""):lower()
    if text == "" then ns:Print("Usage: /et why <part of a quest name>"); return end
    local P = self:Profile()
    local done, inLog = {}, readLog()
    for _, rec in ipairs(ix.quests) do if isCompleted(rec.id) then done[rec.id] = true end end
    local shown = 0
    for _, rec in ipairs(ix.quests) do
        if rec.name:lower():find(text, 1, true) then
            shown = shown + 1
            if shown > 6 then ns:Print("...more matches, be more specific."); break end
            local st, why = self:State(rec, P, done, inLog)
            ns:Print(string.format("[%d] %s -> %s%s", rec.id, rec.name, st, why and (" (" .. why .. ")") or ""))
            ns:Print("   " .. table.concat(self:Requirements(rec), "; "))
            local npc = rec.start and rec.start[1] and rec.start[1][1]
            if npc then
                local ok, n = pcall(ix.lib.Npc.Get, npc, "name")
                ns:Print("   starts at: " .. tostring(ok and n or npc) .. ", zone " .. self:ZoneName(rec.zone or 0))
            end
        end
    end
    if shown == 0 then ns:Print("No quest name contains that.") end
end
