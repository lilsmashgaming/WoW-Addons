-- Evertally: Disenchanting value for uncommon (green) armor and weapons.
-- What a disenchant is expected to give, priced from the last auction scan, shown in the item tooltip.
-- The table is WoW Forever's (by REQUIRED level, not item level): wow-professions.com/forever/disenchanting-guide.
-- Every number is an estimate: chances are rounded, and the shard share is taken as 5%.
local ADDON, ns = ...
local M = ns.Auction
if not M then return end

local floor = math.floor
local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end

-- item numbers of the materials (names are checked in the Ledger debug report)
local MAT = {
    strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204,
    lmagic = 10938, gmagic = 10939, lastral = 10998, gastral = 11082, lmystic = 11134, gmystic = 11135,
    lnether = 11174, gnether = 11175, leternal = 16202, geternal = 16203,
    sglimmer = 10978, lglimmer = 11084, sglow = 11138, lglow = 11139, sradiant = 11177, lradiant = 11178,
    sbrill = 14343, lbrill = 14344,
}
M.DE_MATS = MAT

-- { from, to, dust, dust low-high, essence, essence low-high, shard }
local BANDS = {
    {  1, 10, "strange",  1, 2, "lmagic",   1, 2, nil },
    { 11, 15, "strange",  2, 3, "gmagic",   1, 2, "sglimmer" },
    { 16, 20, "strange",  4, 6, "lastral",  1, 2, "sglimmer" },
    { 21, 25, "soul",     1, 2, "gastral",  1, 2, "lglimmer" },
    { 26, 30, "soul",     2, 5, "lmystic",  1, 2, "sglow" },
    { 31, 35, "vision",   1, 2, "gmystic",  1, 2, "lglow" },
    { 36, 40, "vision",   2, 5, "lnether",  1, 2, "sradiant" },
    { 41, 45, "dream",    1, 2, "gnether",  1, 2, "lradiant" },
    { 46, 50, "dream",    2, 5, "leternal", 1, 2, "sbrill" },
    { 51, 55, "illusion", 1, 2, "geternal", 1, 2, "lbrill" },
    { 56, 60, "illusion", 2, 5, "geternal", 1, 3, "lbrill" },
}
M.DE_BANDS = BANDS

local ARMOR_SHARES  = { dust = 0.75, essence = 0.20, shard = 0.05 }
local WEAPON_SHARES = { dust = 0.20, essence = 0.75, shard = 0.05 }

-- what the game says about an item: quality, required level, armor(4) or weapon(2); nil when unknown or not disenchantable
function M:DEFacts(itemID)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, name, _, q, _, minLevel, _, _, _, _, _, _, classID = pcall(C_Item.GetItemInfo, itemID)
    if not ok or not name then return nil end
    if not (type(q) == "number" and safe(q) and type(minLevel) == "number" and safe(minLevel) and type(classID) == "number" and safe(classID)) then return nil end
    if q ~= 2 then return nil end                        -- green items only
    if classID ~= 4 and classID ~= 2 then return nil end -- armor or weapon
    return { level = minLevel, weapon = classID == 2 }
end

local function band(level)
    for _, b in ipairs(BANDS) do if level >= b[1] and level <= b[2] then return b end end
    if level > 60 then return BANDS[#BANDS] end
    return nil
end

-- price of one material from the last scan (the cheapest listing), or nil
local function matPrice(self, id)
    local lo = self:GetPrice(id)
    if lo and lo > 0 then return lo end
end

-- returns a table { gross, parts = { {id, share, lo, hi, price} }, unpriced } or nil
function M:Disenchant(itemID)
    local f = self:DEFacts(itemID)
    if not f then return nil end
    local b = band(f.level)
    if not b then return nil end
    local sh = f.weapon and WEAPON_SHARES or ARMOR_SHARES
    local rows = {
        { id = MAT[b[3]], share = sh.dust,    lo = b[4], hi = b[5] },
        { id = MAT[b[6]], share = sh.essence, lo = b[7], hi = b[8] },
    }
    if b[9] then rows[#rows + 1] = { id = MAT[b[9]], share = sh.shard, lo = 1, hi = 1 } end
    local gross, unpriced = 0, 0
    for _, r in ipairs(rows) do
        r.price = matPrice(self, r.id)
        if r.price then gross = gross + r.share * (r.lo + r.hi) / 2 * r.price else unpriced = unpriced + 1 end
    end
    return { gross = gross, parts = rows, unpriced = unpriced, level = f.level, weapon = f.weapon }
end

local function qty(r) return r.lo == r.hi and tostring(r.lo) or (r.lo .. "-" .. r.hi) end
local function matName(self, id)
    return (self.ItemName and self:ItemName(id)) or ("item " .. id)
end


-- does this character know Disenchant (that is, has Enchanting)? Checked once and again when skills change.
local canDE
-- whether this character can disenchant
local function knowsDisenchant()
    local id = 13262
    local okA, a = pcall(function() return _G.IsPlayerSpell and IsPlayerSpell(id) end)
    if okA and a then return true end
    local okB, b = pcall(function() return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(id) end)
    if okB and b then return true end
    local okC, c = pcall(function() return _G.IsSpellKnown and IsSpellKnown(id) end)
    if okC and c then return true end
    -- fall back to the profession list (Enchanting is skill line 333)
    if _G.GetProfessions and _G.GetProfessionInfo then
        local okP, p1, p2 = pcall(GetProfessions)
        for _, idx in ipairs({ okP and p1 or nil, okP and p2 or nil }) do
            local okI, _, _, _, _, _, _, line = pcall(GetProfessionInfo, idx)
            if okI and line == 333 then return true end
        end
    end
    return false
end
function M:CanDisenchant()
    if canDE == nil then canDE = knowsDisenchant() end
    return canDE
end
do
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "LEARNED_SPELL_IN_TAB", "SPELLS_CHANGED" }) do pcall(f.RegisterEvent, f, e) end
    f:SetScript("OnEvent", function() canDE = nil end)
end

-- short coin text for the tooltip: whole silver is precise enough, copper only under 1 silver
local function short(c)
    c = floor(c + 0.5)
    if c < 100 then return "|cffeda55f" .. c .. "c|r" end
    c = floor(c / 100 + 0.5)
    local g, s = floor(c / 100), c % 100
    if g == 0 then return "|cffc7c7cf" .. s .. "s|r" end
    return "|cffffd700" .. g .. "g|r" .. (s > 0 and (" |cffc7c7cf" .. s .. "s|r") or "")
end
local function span(lo, hi)
    local a, b = short(lo), short(hi)
    if a == b then return a end
    return a .. " |cff8a8a94-|r " .. b
end

-- what it could turn into and what each result is worth: you get ONE of these lines
function M:DisenchantLines(tooltip, itemID)
    local d = self:Disenchant(itemID)
    if not d then return end
    local low, high
    for _, r in ipairs(d.parts) do
        if r.price then
            local a, b = r.lo * r.price, r.hi * r.price
            low, high = math.min(low or a, a), math.max(high or b, b)
        end
    end
    local total = "|cff8a8a94scan the auction house for prices|r"
    if low then total = span(low, high) .. (d.unpriced > 0 and "|cff8a8a94 +?|r" or "") end
    tooltip:AddDoubleLine("|cffb48cffDisenchant|r", total)
    for _, r in ipairs(d.parts) do
        tooltip:AddDoubleLine(("  |cff9a9aa5%d%%|r  %s x%s"):format(floor(r.share * 100 + 0.5), matName(self, r.id), qty(r)),
            r.price and span(r.lo * r.price, r.hi * r.price) or "|cff8a8a94no price|r")
    end
end

-- a list for the Ledger debug report: are these really the materials we think they are?
function M:DEReport()
    local out, order = {}, {}
    for k, id in pairs(MAT) do order[#order + 1] = { k, id } end
    table.sort(order, function(a, b) return a[2] < b[2] end)
    for _, e in ipairs(order) do
        local lo = self:GetPrice(e[2])
        out[#out + 1] = ("  %s = %d  %s  %s"):format(e[1], e[2], matName(self, e[2]), lo and money(lo) or "not scanned")
    end
    return out
end
