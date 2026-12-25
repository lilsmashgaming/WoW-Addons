-- Professions: skill ranks and skill-ups this session for every profession you have
-- (First Aid, Cooking, Fishing, Mining and so on), as rows for the tracker windows.
-- Reads the client's own skill list; it does not craft, gather or press anything for you.
local ADDON, ns = ...
local floor = math.floor

local M = ns:NewModule("crafts", "Professions", {
    short = "Skills",
    alias = { "skills", "professions", "crafts" },
    defaults = {
        resetOnLogin = true,
        hideMaxed = false,
        announce = true,
        ahMats = true,
        trackCrafts = true,
    },
    options = {
        { type = "check", key = "resetOnLogin", label = "Reset on fresh login (kept through /reload)" },
        { type = "check", key = "hideMaxed", label = "Hide a profession once it is at its highest rank" },
        { type = "check", key = "announce", label = "Print a chat line when a skill goes up" },
        { type = "check", key = "ahMats", label = "Price materials at the auction house when they are listed there" },
        { type = "check", key = "trackCrafts", label = "Keep a list of what I craft" },
    },
})

-- the professions Forever (1.x) has; used for the row list and for ordering
local PROFS = {
    "First Aid", "Cooking", "Fishing", "Mining", "Herbalism", "Skinning",
    "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring",
}
local KNOWN = {}
for _, n in ipairs(PROFS) do KNOWN[n] = true end

local function fresh()
    return { initialized = true, skills = {}, ups = 0, clock = {} }
end

function M:ResetData()
    self:NewChar(fresh())
    self:Scan(true)
end

function M:OnRestore() self:Scan(true) end

-- every profession the character has: { [name] = { rank, max } }
function M:Read()
    local out = {}
    if GetProfessions and GetProfessionInfo then
        local ok, list = pcall(function() return { GetProfessions() } end)
        if ok and type(list) == "table" then
            for _, idx in pairs(list) do
                if idx then
                    local okI, name, _, rank, maxRank = pcall(GetProfessionInfo, idx)
                    if okI and KNOWN[name] and tonumber(rank) then out[name] = { tonumber(rank), tonumber(maxRank) or tonumber(rank) } end
                end
            end
        end
    end
    if next(out) == nil and GetNumSkillLines and GetSkillLineInfo then
        local okN, n = pcall(GetNumSkillLines)
        for i = 1, (okN and tonumber(n)) or 0 do
            local okI, name, isHeader, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, i)
            if okI and not isHeader and KNOWN[name] and tonumber(rank) then out[name] = { tonumber(rank), tonumber(maxRank) or tonumber(rank) } end
        end
    end
    return out
end

-- compare with what was seen last time; a higher rank is a skill-up
function M:Scan(quiet)
    if not (self.char and self.char.skills) then return end
    local c = self.char
    local now = self:Read()
    for name, v in pairs(now) do
        local rank, max = v[1], v[2]
        local rec = c.skills[name]
        if not rec then
            c.skills[name] = { start = rank, last = rank, max = max, gains = 0 }
        else
            rec.max = max
            if rank > rec.last then
                local gain = rank - rec.last
                rec.gains = rec.gains + gain
                rec.last = rank
                c.ups = c.ups + gain
                self.clock:Start()
                if self.db.announce and not quiet then ns:Print(("%s is now %d / %d."):format(name, rank, max)) end
            elseif rank < rec.last then
                rec.last = rank                    -- unlearned or lowered: follow it without counting
            end
        end
    end
    for name in pairs(c.skills) do
        if not now[name] then c.skills[name] = nil end     -- profession dropped
    end
end

function M:OnEnable()
    if not self.char.initialized then self:NewChar(fresh()) else self:Bind() end
    self:Scan(true)
    self:RegisterEvent("SKILL_LINES_CHANGED", "OnSkill")
    self:RegisterEvent("CHAT_MSG_SKILL", "OnSkill")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnterWorld")
    self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", "OnCast")
    self:RegisterEvent("CHAT_MSG_LOOT", "OnLoot")
end

function M:OnEnterWorld(event, isLogin)
    if isLogin and self.db.resetOnLogin then self:ResetData() else self:Scan(true) end
end

function M:OnSkill() self:Scan(false) end

---------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------
local function line(name)
    local rec = M.char and M.char.skills and M.char.skills[name]
    if not rec then return "--" end
    local txt = ("%d / %d"):format(rec.last, rec.max)
    if rec.gains > 0 then txt = txt .. ("  |cff7fe08a+%d|r"):format(rec.gains) end
    return txt
end

local function gone(name)
    return function()
        local rec = M.char and M.char.skills and M.char.skills[name]
        if not rec then return true end
        return M.db.hideMaxed and rec.last >= rec.max
    end
end

for i, name in ipairs(PROFS) do
    M:RegisterRow({ key = name:lower():gsub("%s+", ""), label = name, default = (name == "First Aid" or name == "Cooking"),
        icon = "prof:" .. name, get = function() return line(name) end, hidden = gone(name) })
end

M:RegisterRow({ key = "ups", label = "Skill-ups this session", default = false,
    hidden = function() return not (M.char and M.char.skills and next(M.char.skills)) end,
    get = function() return tostring(M.char.ups or 0) end })

M:RegisterRow({ key = "uprate", label = "Skill-ups / hr", default = false,
    hidden = function() return not (M.char and M.char.skills and next(M.char.skills)) end,
    get = function()
        local e = M.clock and M.clock:Elapsed() or 0
        if (M.char.ups or 0) == 0 or e < 60 then return "--" end
        return ("%.1f"):format(M.char.ups / e * 3600)
    end })

-- profession ranks for the tracker tooltip
function M:FillTooltip(tt)
    local c = self.char
    if not (c and c.skills and next(c.skills)) then return end
    tt:AddLine(" ")
    tt:AddLine("Professions", 1, 0.82, 0)
    for _, name in ipairs(PROFS) do
        local rec = c.skills[name]
        if rec then
            tt:AddDoubleLine(name, ("%d / %d%s"):format(rec.last, rec.max, rec.gains > 0 and ("  (+" .. rec.gains .. ")") or ""),
                0.8, 0.8, 0.8, 1, 1, 1)
        end
    end
end

---------------------------------------------------------------------
-- What you craft, and what crafting pays (prices come from the Ledger's auction scans)
---------------------------------------------------------------------
local LOG_MAX = 300
local WEEK = 7 * 86400
local function stamp() return (time and time()) or 0 end

local function A() return ns.Auction end

function M:Log()
    local a = A()
    if not (a and a.CharKey and self.db) then return nil end
    self.db.log = type(self.db.log) == "table" and self.db.log or {}
    local k = a:CharKey()
    if type(self.db.log[k]) ~= "table" then self.db.log[k] = {} end
    return self.db.log[k]
end

-- recipe lookup by spell id (the recipe id is the spell id in this client's profession API) or by name
function M:RecipeFor(spellID, spellName)
    local a = A()
    if not (a and a.MyRecipes) then return nil end
    for prof, data in pairs(a:MyRecipes()) do
        for rid, rec in pairs(data.list or {}) do
            if rid == spellID or (spellName and rec.name == spellName) then return rid, rec, prof end
        end
    end
end

function M:OnCast(event, unit, _, spellID)
    if unit ~= "player" or not self.db.trackCrafts then return end
    local name
    if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, spellID); name = ok and n or nil end
    if not name and GetSpellInfo then local ok, n = pcall(GetSpellInfo, spellID); name = ok and n or nil end
    local rid, rec, prof = self:RecipeFor(spellID, name)
    if not rid or not rec.out then return end
    local log = self:Log()
    if not log then return end
    local a = A()
    local est = a.CraftEstimate and a:CraftEstimate(rid, rec, self.db.ahMats)
    local add = rec.qmin or 1
    local last = log[#log]
    local t = stamp()
    if last and last.rid == rid and t - last.t <= 180 then
        last.n = last.n + add; last.t = t
        last.profit = est and est.profit or last.profit
        self.lastCast = { entry = last, add = add, t = t }
    else
        local e = { t = t, rid = rid, out = rec.out, name = rec.name, prof = prof, n = add, profit = est and est.profit or nil }
        log[#log + 1] = e
        self.lastCast = { entry = e, add = add, t = t }
    end
    while #log > LOG_MAX do table.remove(log, 1) end
    if ns.Hub and ns.Hub.current == "crafts" then ns.Hub:RefreshPage() end
end

-- the loot line "You create: [Item]x3." gives the real count when the client lets addons read it
function M:OnLoot(event, msg)
    local lc = self.lastCast
    if not lc or type(msg) ~= "string" then return end
    if ((time and time()) or 0) - lc.t > 4 then return end
    local ok, count = pcall(function()
        if not msg:find("^You create") then return nil end
        local id = tonumber(msg:match("item:(%d+)"))
        if id ~= lc.entry.out then return nil end
        return tonumber(msg:match("|rx(%d+)")) or tonumber(msg:match("x(%d+)%.?$")) or 1
    end)
    if ok and count and count > 0 then
        lc.entry.n = math.max(0, lc.entry.n - lc.add) + count
        self.lastCast = nil
    end
end

-- recent crafts, newest first (merged by recipe within a day so a long session stays readable)
function M:Recent(limit)
    local log = self:Log() or {}
    local out = {}
    for i = #log, 1, -1 do
        out[#out + 1] = log[i]
        if #out >= (limit or 8) then break end
    end
    return out
end

-- the best-paying recipes you know, optionally for one profession. Profit is per craft, after the auction cut.
function M:Wins(prof, limit)
    local a = A()
    local rows, hidden = {}, 0
    if not (a and a.MyRecipes) then return rows, 0 end
    for p, data in pairs(a:MyRecipes()) do
        if not prof or p == prof then
            for rid, rec in pairs(data.list or {}) do
                local e = a:CraftEstimate(rid, rec, self.db.ahMats)
                if e then
                    e.prof = p
                    if e.profit > 0 then rows[#rows + 1] = e end
                else
                    hidden = hidden + 1
                end
            end
        end
    end
    table.sort(rows, function(x, y) return x.profit > y.profit end)
    local out = {}
    for i = 1, math.min(#rows, limit or 8) do out[i] = rows[i] end
    return out, hidden, #rows
end

-- professions that have recipe data, primary crafts first
local PRIMARY = { Alchemy = 1, Blacksmithing = 2, Enchanting = 3, Engineering = 4, Leatherworking = 5, Tailoring = 6 }
-- your professions with rank and cap
function M:Professions()
    local a = A()
    local list = {}
    if not (a and a.MyRecipes) then return list end
    for p, data in pairs(a:MyRecipes()) do list[#list + 1] = { name = p, count = data.count or 0, primary = PRIMARY[p] and true or false } end
    table.sort(list, function(x, y)
        if x.primary ~= y.primary then return x.primary end
        return x.name < y.name
    end)
    return list
end

-- this week: what you crafted, what that is worth at current prices, and what recorded sales brought in
function M:Week()
    local a = A()
    local cutoff = stamp() - WEEK
    local crafted, estProfit, items = 0, 0, {}
    for _, e in ipairs(self:Log() or {}) do
        if e.t >= cutoff then
            crafted = crafted + e.n
            if e.profit then
                local per = e.profit
                local rec = select(2, self:RecipeFor(e.rid, e.name))
                local q = rec and (((rec.qmin or 1) + (rec.qmax or 1)) / 2) or 1
                estProfit = estProfit + per * (e.n / math.max(1, q))
            end
            items[e.out] = true
        end
    end
    local sold, soldNet = 0, 0
    local s = a and a.Store and a:Store()
    if s then
        local outs = {}
        for _, data in pairs(a:MyRecipes()) do for _, rec in pairs(data.list or {}) do if rec.out then outs[rec.out] = true end end end
        for _, r in ipairs(s.sales or {}) do
            if (r.t or 0) >= cutoff and r.id and outs[r.id] and (r.kind == "ah" or r.kind == "vendor") then
                sold = sold + (r.n or 1); soldNet = soldNet + (r.net or 0)
            end
        end
    end
    return { crafted = crafted, estProfit = estProfit, sold = sold, soldNet = soldNet }
end
