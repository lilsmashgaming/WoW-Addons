-- Cheapest way to level a profession: for every skill point from where you are to your cap, the recipe that costs the
-- least per point at your auction prices, with how often it still gives a point (orange always, yellow and green less,
-- grey never). Recipes come from AtlasLoot's tables (read while the game runs); prices from your own scans and the
-- vendor prices Ledger has seen. Read-only: it never crafts, buys or trains for you.
local ADDON, ns = ...
local M = ns.modules and ns.modules.crafts
if not M then return end
local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil

local PROF_ID = { ["First Aid"] = 1, Blacksmithing = 2, Leatherworking = 3, Alchemy = 4, Cooking = 6, Mining = 7,
    Tailoring = 8, Engineering = 9, Enchanting = 10 }

-- prof id -> list of { spell, out, learn, yellow, grey, reag, counts, made }, built once a session
local cache
-- recipes of a profession from AtlasLoot (cached)
local function recipes(profId)
    if cache then return cache[profId] end
    local P = _G.AtlasLoot and _G.AtlasLoot.Data and _G.AtlasLoot.Data.Profession
    if not (P and P.GetProfessionData) then return nil end
    cache = {}
    for _, range in ipairs({ { 1, 40000 }, { 1220000, 1340000 } }) do
        for spell = range[1], range[2] do
            local r = P.GetProfessionData(spell)
            if r and r[2] and type(r[6]) == "table" and #r[6] > 0 then
                local learn = r[3] or 1
                local yellow = (r[4] and r[4] > 0) and r[4] or learn
                local grey = (r[5] and r[5] > 0) and r[5] or (learn + 30)
                if grey <= yellow then grey = yellow + 10 end
                local list = cache[r[2]] or {}
                cache[r[2]] = list
                list[#list + 1] = { spell = spell, out = r[1], learn = learn, yellow = yellow, grey = grey, reag = r[6], counts = r[7] or {}, made = r[8] or 1 }
            end
        end
    end
    return cache[profId]
end

-- chance that one craft gives a point at skill s
local function chance(r, s)
    if s < r.learn then return 0 end
    if s < r.yellow then return 1 end
    if s >= r.grey then return 0 end
    return (r.grey - s) / (r.grey - r.yellow)
end

local function itemName(id)
    local A = ns.Auction
    return (A and A.ItemName and A:ItemName(id)) or ("item " .. tostring(id))
end

local function vendorValue(id)
    local ok, sell = pcall(function() return select(11, C_Item.GetItemInfo(id)) end)
    return ok and type(sell) == "number" and sell or 0
end

-- known recipe spell ids for a profession (from the profession window), and whether a recipe needs a recipe item
local function knownSet(prof)
    local A = ns.Auction
    local mine = A and A.MyRecipes and A:MyRecipes()
    local set = {}
    local d = mine and mine[prof]
    for rid, rec in pairs((d and d.list) or {}) do set[rid] = true; if rec.name then set[rec.name] = true end end
    return set, d ~= nil
end
local function needsRecipeItem(spell)
    local R = _G.AtlasLoot and _G.AtlasLoot.Data and _G.AtlasLoot.Data.Recipe
    if not (R and R.GetRecipeForSpell) then return false end
    local ok, item = pcall(R.GetRecipeForSpell, spell)
    return ok and item and true or false
end
local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id); if ok and type(n) == "string" then return n end end
    return nil
end

-- cost of one craft: materials at your prices, less what the result is worth to a vendor (you can always sell it there)
local function craftCost(r)
    local A = ns.Auction
    if not (A and A.ReagentCost) then return nil end
    local cost, unknown = 0, nil
    for i, id in ipairs(r.reag) do
        local c = A:ReagentCost(id, false)
        if not c then unknown = id; break end
        cost = cost + c * (r.counts[i] or 1)
    end
    if unknown then return nil, unknown end
    return max(0, cost - vendorValue(r.out) * (r.made or 1)), cost
end

-- the plan: steps of { from, to, spell, name, out, crafts, cost, train, perCraft } plus a shopping list
function M:LevelPlan(prof, rank, cap)
    local profId = PROF_ID[prof]
    if not profId then return nil, "Evertally cannot plan " .. tostring(prof) .. "." end
    local list = recipes(profId)
    if not list then return nil, "The leveling plan needs AtlasLoot Classic (it reads the recipe list from it)." end
    if not (rank and cap) or rank >= cap then return { steps = {}, shop = {}, total = 0, done = true } end
    local known, haveWindow = knownSet(prof)
    -- candidates with a price for every material
    local cand, noPrice = {}, {}
    for _, r in ipairs(list) do
        if r.grey > rank and r.learn < cap then
            local nm = spellName(r.spell)
            local isKnown = known[r.spell] or (nm and known[nm])
            if isKnown or not needsRecipeItem(r.spell) then
                local per, mats = craftCost(r)
                if per then
                    cand[#cand + 1] = { r = r, per = per, mats = mats, known = isKnown, name = nm }
                else
                    noPrice[mats or 0] = true
                end
            end
        end
    end
    local steps, total = {}, 0
    local s = rank
    while s < cap do
        local best, bestCost
        for _, c in ipairs(cand) do
            local ch = chance(c.r, s)
            if ch > 0 then
                local perPoint = c.per / ch
                -- small nudge toward recipes you already know (no trip to the trainer)
                if not c.known then perPoint = perPoint * 1.05 + 1 end
                if not bestCost or perPoint < bestCost then best, bestCost = c, perPoint end
            end
        end
        if not best then break end
        local crafts = 1 / chance(best.r, s)
        local last = steps[#steps]
        if last and last.c == best then
            last.to = s + 1; last.crafts = last.crafts + crafts
        else
            steps[#steps + 1] = { c = best, from = s, to = s + 1, crafts = crafts }
        end
        s = s + 1
    end
    local shop = {}
    for _, st in ipairs(steps) do
        local c = st.c
        st.crafts = ceil(st.crafts - 0.05)
        st.spell, st.out, st.train = c.r.spell, c.r.out, not c.known
        st.name = c.name or itemName(c.r.out)
        st.cost = floor(c.per * st.crafts)
        st.mats = floor(c.mats * st.crafts)
        total = total + st.cost
        for i, id in ipairs(c.r.reag) do shop[id] = (shop[id] or 0) + (c.r.counts[i] or 1) * st.crafts end
        st.c = nil
    end
    local A = ns.Auction
    local shopList = {}
    for id, n in pairs(shop) do
        local each = A and A.ReagentCost and A:ReagentCost(id, false) or 0
        shopList[#shopList + 1] = { id = id, n = n, each = each, name = itemName(id) }
    end
    table.sort(shopList, function(a, b) return a.each * a.n > b.each * b.n end)
    local missing = 0
    for _ in pairs(noPrice) do missing = missing + 1 end
    return { steps = steps, shop = shopList, total = total, reached = s, cap = cap, rank = rank, missing = missing, haveWindow = haveWindow }
end
