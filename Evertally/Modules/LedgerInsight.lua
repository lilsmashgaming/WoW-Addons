-- Ledger insight: what the scans add up to, learned item by item.
--   * every scan is compared with what Ledger already knew about each item: a usual price and a usual swing are kept per item
--     and updated on every scan (a running average that shrugs off one-off spikes), so "cheap" and "expensive" mean cheap or
--     expensive FOR THAT ITEM, not a fixed percentage;
--   * the Deals page reads from that: Moving, Your gold, Buy low, Dungeon farm.
-- Everything comes from data already on this PC (your own scans and the game's item info). Nothing is looked up online.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip and ns.OwnTooltip() or _G.GameTooltip   -- our own tooltip (see Util.lua)
local M = ns.Auction
if not M then return end
local floor, abs, min, max = math.floor, math.abs, math.min, math.max

local function now() return (time and time()) or 0 end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end

local ALPHA_MIN = 0.15          -- newest scan always counts at least this much
local SPIKE = 6                 -- a price this many typical swings away barely moves the usual price
local MIN_SCANS = 3             -- fewest scans before an item is judged against its own usual price
local KEEP_SCANS = 240          -- items not seen for this many scans are forgotten

-- stat row layout (small numbers only, so the save stays small):
--  [1] scans seen  [2] usual price  [3] usual swing  [4] usual quantity  [5] last price  [6] price before that
--  [7] lowest ever [8] highest ever [9] scan number when last seen
local function learn(s, lo, qty, scanNo)
    if not s then
        return { 1, lo, 0, qty or 0, lo, lo, lo, lo, scanNo }
    end
    s[6], s[5] = s[5], lo
    local n = s[1] + 1
    s[1] = n
    local a = max(1 / n, ALPHA_MIN)
    local dev = abs(lo - s[2])
    if n >= 4 and s[3] > 0 and dev > SPIKE * s[3] then a = a * 0.3 end
    s[2] = floor(s[2] + a * (lo - s[2]) + 0.5)
    s[3] = floor(s[3] + a * (dev - s[3]) + 0.5)
    s[4] = floor(s[4] + a * ((qty or 0) - s[4]) + 0.5)
    s[7] = min(s[7], lo)
    s[8] = max(s[8], lo)
    s[9] = scanNo
    return s
end

-- Seed the stats from the history that was saved before this existed, so nothing already scanned is wasted.
local function seed(p)
    p.stat = {}
    for id, list in pairs(p.hist or {}) do
        local s
        for i = 1, #list, 3 do
            local lo = list[i + 1]
            if lo and lo > 0 then s = learn(s, lo, list[i + 2], 0) end
        end
        if s then p.stat[id] = s end
    end
end

-- Called once per saved scan (from RecordHistory). Compares this scan with the previous one and updates every item's stats.
function M:LearnScan(p, items)
    if not p then return end
    if not p.stat then seed(p) end
    local st = p.stat
    local scanNo = (p.scanNo or 0) + 1
    local c = { t = now(), prevT = p.lastLearn, up = 0, down = 0, same = 0, new = 0, gone = 0, seen = 0 }
    for id, e in pairs(items) do
        local lo = e[1]
        if lo and lo > 0 and not e[5] then               -- e[5] marks an old price kept for an item this scan did not show
            local s = st[id]
            if not s then c.new = c.new + 1 end
            s = learn(s, lo, e[3], scanNo)
            st[id] = s
            c.seen = c.seen + 1
            if s[1] > 1 then
                local pct = (lo - s[6]) / max(1, s[6])
                if pct >= 0.05 then c.up = c.up + 1 elseif pct <= -0.05 then c.down = c.down + 1 else c.same = c.same + 1 end
            end
        end
    end
    for id, s in pairs(st) do
        if s[9] == scanNo - 1 then c.gone = c.gone + 1 end      -- listed last scan, not this one
        if s[9] < scanNo - KEEP_SCANS then st[id] = nil end
    end
    p.scanNo, p.lastLearn, p.cmp = scanNo, c.t, c
    self.insightCache = nil
end

-- what Ledger has learned about one item: scans, usual price, usual swing, last price, price before, lowest, highest
function M:Stat(id)
    local p = self:Prices()
    local s = p and p.stat and p.stat[id]
    if not s then return nil end
    return { n = s[1], usual = s[2], swing = max(s[3], floor(s[2] * 0.04)), qty = s[4], last = s[5], before = s[6], low = s[7], high = s[8] }
end

-- how far today's price sits from the item's own usual price, in usual swings (positive = cheaper than usual)
function M:Cheapness(id, price)
    local s = self:Stat(id)
    if not (s and price and s.usual > 0) then return nil end
    return (s.usual - price) / s.swing, s
end

---------------------------------------------------------------------
-- Vendor sell prices, learned once per item and kept (they never change)
---------------------------------------------------------------------
function M:SellKnown(id)
    local s = self:Store()
    local sp = s and s.sellp and s.sellp[id]
    if sp ~= nil then return sp end
    local v = self:SellPrice(id)
    if v ~= nil and s then
        s.sellp = s.sellp or {}
        s.sellp[id] = v
        return v
    end
    return nil
end

-- what the game says right now; a saved price is never enough to tell him to buy or vendor something
function M:SellNow(id)
    local v = self:SellPrice(id)
    local s = self:Store()
    if v == nil then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    if s then s.sellp = s.sellp or {}; s.sellp[id] = v end
    return v
end

-- asks the game for the sell price of priced items it has not told us yet: a few per tick, only while the Deals page is open
function M:StartSellLoad()
    local p, s = self:Prices(), self:Store()
    if not (p and p.items and s) then return end
    s.sellp = s.sellp or {}
    local q = {}
    for id in pairs(p.items) do if s.sellp[id] == nil then q[#q + 1] = id end end
    table.sort(q)
    self.sellQ, self.sellPos, self.sellTotal, self.sellAsked, self.sellRound = q, 1, #q, {}, 1
    if #q == 0 then self:StopSellLoad(); return end
    if self.sellFrame then return end
    local f = CreateFrame("Frame")
    self.sellFrame = f
    local wait = 0
    f:SetScript("OnUpdate", function(_, dt)
        wait = wait - (dt or 0)
        if wait > 0 then return end
        wait = 0.1
        M:SellStep()
    end)
end

function M:StopSellLoad()
    if self.sellFrame then self.sellFrame:SetScript("OnUpdate", nil); self.sellFrame = nil end
end

-- one step of the sell queue: post the next item when the auction house is ready
function M:SellStep()
    local P = self.panel
    if not (P and P:IsShown() and self.page == "deals") then self:StopSellLoad() return end
    local q, s = self.sellQ, self:Store()
    if not (q and s) then self:StopSellLoad() return end
    local got = 0
    for _ = 1, 25 do
        local id = q[self.sellPos]
        if not id then
            -- one pass done: items the game had not loaded yet get one more look, then we stop
            self.sellRound = (self.sellRound or 1) + 1
            local rest = {}
            for _, i in ipairs(q) do if s.sellp[i] == nil then rest[#rest + 1] = i end end
            if #rest == 0 or self.sellRound > 4 then self:StopSellLoad() break end
            self.sellQ, self.sellPos = rest, 1
            q = rest
            break
        end
        self.sellPos = self.sellPos + 1
        local v = self:SellPrice(id)
        if v ~= nil then
            s.sellp[id] = v
            got = got + 1
        elseif not self.sellAsked[id] and C_Item and C_Item.RequestLoadItemDataByID then
            self.sellAsked[id] = true
            pcall(C_Item.RequestLoadItemDataByID, id)
        end
    end
    self.dealsDue = (self.dealsDue or 0) + got
    if self.dealsDue >= 150 or not self.sellFrame then
        self.dealsDue = 0
        self.insightCache = nil
        if self.view == "buy" and self.PaintDeals then self:PaintDeals() end
    end
end

-- how far the sell queue has got
function M:SellProgress()
    local s, p = self:Store(), self:Prices()
    if not (s and p and p.items) then return 0, 0 end
    local known, total = 0, 0
    for id in pairs(p.items) do
        total = total + 1
        if s.sellp and s.sellp[id] ~= nil then known = known + 1 end
    end
    return known, total
end

---------------------------------------------------------------------
-- The four views
---------------------------------------------------------------------
local MIN_VALUE = 50             -- ignore anything that gains less than 50 copper: that is noise, not a find

local function ahItems(self)
    local p = self:Prices()
    return p and p.items or {}, p
end

-- items that vendors pay more for than the auction house asks (or than you would net listing them)
function M:VendorBeatsAH()
    local items = ahItems(self)
    local cut = self:Cut()
    local held = self:BagCounts()
    local out = {}
    for id, e in pairs(items) do
        local lo = e[1]
        local sp = self:SellKnown(id)
        if lo and lo > 0 and sp and sp > 0 and (sp > lo or sp > lo * (1 - cut)) then sp = self:SellNow(id) end
        if lo and lo > 0 and sp and sp > 0 and not e[5] then
            local qty = e[3] or 0
            local netList = floor(lo * (1 - cut))
            if sp > lo and sp - lo >= MIN_VALUE then
                out[#out + 1] = { id = id, kind = "buy", ah = lo, vendor = sp, gain = sp - lo, qty = qty, held = held[id] or 0,
                    score = (sp - lo) * max(1, min(qty, 20)) }
            elseif sp > netList and sp - netList >= MIN_VALUE and (held[id] or 0) > 0 then
                -- you own it, and the vendor pays more than listing it at today's lowest would net
                out[#out + 1] = { id = id, kind = "keep", ah = lo, vendor = sp, gain = sp - netList, qty = qty, held = held[id],
                    score = (sp - netList) * held[id] + 1e6 }
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- cheap compared with the item's own usual price: scans teach what "cheap" means for each item
function M:DealsToBuy()
    local items, p = ahItems(self)
    local cut = self:Cut()
    local out = {}
    for id, e in pairs(items) do
        local lo = e[1]
        if lo and lo > 0 and not e[5] then
            local z, st = self:Cheapness(id, lo)
            if st and st.n >= MIN_SCANS then
                local net = floor(st.usual * (1 - cut)) - lo
                local off = (st.usual - lo) / st.usual
                if z >= 2 and off >= 0.15 and net >= MIN_VALUE then
                    local conf = min(1, st.n / 8)
                    out[#out + 1] = { id = id, now = lo, usual = st.usual, n = st.n, z = z, off = off, profit = net, qty = e[3] or 0,
                        score = net * conf * (1 + min(z, 6) / 6) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- priced well above the item's own usual: a good moment to sell what you hold
function M:SellingHigh()
    local items = ahItems(self)
    local held = self:BagCounts()
    local out = {}
    for id, e in pairs(items) do
        local lo = e[1]
        if lo and lo > 0 and not e[5] then
            local z, st = self:Cheapness(id, lo)
            if st and st.n >= MIN_SCANS and z <= -2 and lo >= st.usual * 1.15 and lo - st.usual >= MIN_VALUE then
                local h = held[id] or 0
                out[#out + 1] = { id = id, now = lo, usual = st.usual, n = st.n, z = -z, over = (lo - st.usual) / st.usual, held = h,
                    score = (lo - st.usual) * max(1, h) + (h > 0 and 1e6 or 0) }
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- biggest changes since the previous scan
function M:Movers()
    local items = ahItems(self)
    local out = {}
    for id, e in pairs(items) do
        local lo = e[1]
        local st = (not e[5]) and self:Stat(id)
        if lo and lo > 0 and st and st.n >= 2 and st.before > 0 then
            local pct = (lo - st.before) / st.before
            if abs(pct) >= 0.10 and abs(lo - st.before) >= MIN_VALUE then
                out[#out + 1] = { id = id, now = lo, before = st.before, pct = pct, n = st.n, usual = st.usual,
                    score = abs(lo - st.before) * max(1, min(e[3] or 1, 10)) }
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- cached per scan so repainting the page never redoes the sums
function M:Insight(which)
    local p = self:Prices()
    local key = (p and p.time or 0) .. ":" .. (p and p.scanNo or 0)
    local c = self.insightCache
    if not c or c.key ~= key then c = { key = key }; self.insightCache = c end
    if not c[which] then
        local fn = which == "vendor" and self.VendorBeatsAH or which == "deals" and self.DealsToBuy
            or which == "high" and self.SellingHigh or self.Movers
        c[which] = fn(self)
    end
    return c[which]
end

-- one line on what changed since the previous scan, for the page footer and the Learned page
function M:CompareLine()
    local p = self:Prices()
    local c = p and p.cmp
    if not (c and c.seen and c.seen > 0) then return nil end
    local when = c.prevT and ("since the scan " .. (M.Ago and M.Ago(c.prevT) or "before")) or "first scan with this feature"
    return ("Last scan vs the one before (%s): %d dearer, %d cheaper, %d about the same, %d new to Ledger, %d no longer listed."):format(when, c.up, c.down, c.same, c.new, c.gone)
end

---------------------------------------------------------------------
-- Dungeon farm: boss drops (read from AtlasLoot, if it is installed) priced with your own scans.
-- AtlasLoot's tables are only read at run time; none of its data is copied into Evertally.
---------------------------------------------------------------------
local FARM_ADDON = "AtlasLootClassic_DungeonsAndRaids"

-- AtlasLoot's data, when that addon is installed
local function atlasStore()
    local A = _G.AtlasLoot
    if not (A and A.ItemDB) then return nil end
    local store = A.ItemDB:Get(FARM_ADDON)
    if not store then
        -- AtlasLoot loads its dungeon tables only when asked
        local load = (_G.C_AddOns and _G.C_AddOns.LoadAddOn) or _G.LoadAddOn
        if load then pcall(load, FARM_ADDON) end
        store = A.ItemDB:Get(FARM_ADDON)
    end
    return store, A
end

-- AtlasLoot puts icons and colour codes inside some names
local function bare(s)
    s = tostring(s):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- every dungeon boss drop: [itemID] = { {boss, dungeon, top level, chance or nil}, ... }
function M:DropIndex()
    if self.dropIndex then return self.dropIndex end
    local store, A = atlasStore()
    if not store then return nil end
    local types = store:GetContentTypes() or {}
    local faction = _G.UnitFactionGroup and UnitFactionGroup("player")
    -- the other faction's city dungeon cannot be walked into
    local barred = faction == "Horde" and "TheStockade" or faction == "Alliance" and "Ragefire" or nil
    local rates = A.Data and A.Data.Droprate
    local out, found = {}, 0
    for _, key in ipairs(A.ItemDB:GetModuleList(FARM_ADDON)) do
        local c = store[key]
        local kind = c and types[c.ContentType] and types[c.ContentType][1]
        if c and key ~= barred and not (type(kind) == "string" and kind:find("Raid")) and type(c.LevelRange) == "table" then
            local dname = bare((c.GetName and c:GetName(true)) or c.name or key)
            for _, boss in ipairs(c.items) do
                if not boss.ExtraList then
                    local seen = {}
                    for dif, list in pairs(boss) do
                        if type(dif) == "number" and type(list) == "table" then
                            for _, row in ipairs(list) do
                                local id = row[2]
                                if type(id) == "number" and not seen[id] then
                                    seen[id] = true
                                    local chance
                                    local npcs = type(boss.npcID) == "table" and boss.npcID or { boss.npcID }
                                    for _, npc in ipairs(npcs) do chance = chance or (rates and rates:GetData(npc, id)) end
                                    out[id] = out[id] or {}
                                    out[id][#out[id] + 1] = { boss = bare(boss.name or "Trash"), dungeon = dname, top = c.LevelRange[3] or 60, chance = chance }
                                    found = found + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if found == 0 then return nil end
    self.dropIndex = out
    return out
end

-- how hard a dungeon is for this level: from the level gap only, not a promise
local function fightOf(level, top)
    local gap = level - (top or 60)
    if gap >= 10 then return "Easy", 1 elseif gap >= 4 then return "OK", 0.6 elseif gap >= 0 then return "Hard", 0.2 end
    return "Too high", 0
end

-- minutes from where he stands to a dungeon door, using the flight paths this character knows (nil when unknown)
function M:TripMinutes(dungeon)
    local Z = ns.Zones
    local T = Z and Z.Travel
    if not (T and T.Route) then return nil end
    local c = self.tripCache
    local now_ = (GetTime and GetTime()) or 0
    if not c or now_ - c.at > 30 then c = { at = now_, m = {} }; self.tripCache = c end
    if c.m[dungeon] == nil then
        local d = self:DungeonSpot(dungeon)
        local mins = false
        if d then
            local ok, route = pcall(T.Route, T, d.area, { x = d.x, y = d.y, area = d.area, npc = d.name })
            if ok and route and route.total then mins = route.total end
        end
        c.m[dungeon] = mins
    end
    return c.m[dungeon] or nil
end

function M:KnowsFlights()
    local z = ns.Zones
    local t = z and z.char and z.char.taxi
    return t and t.nodes and next(t.nodes) ~= nil or false
end

local FARM_RUN, FARM_NOTRIP = 10, 45          -- minutes: the run itself, and what an unknown trip counts as

-- drops in your price book, best trip first: gold x how easy, over the minutes it takes. all = keep too-high ones
function M:FarmRows(all)
    local index = self:DropIndex()
    if not index then return nil end
    local cut = self:Cut()
    local level = (_G.UnitLevel and UnitLevel("player")) or 60
    local out = {}
    for id, sources in pairs(index) do
        local lo, _, qty, _, seenAt = self:GetPrice(id)
        if lo and lo > 0 then
            local net, best = floor(lo * (1 - cut)), nil
            for _, src in ipairs(sources) do
                local word, ease = fightOf(level, src.top)
                if ease > 0 or all then
                    local trip = self:TripMinutes(src.dungeon)
                    local luck = (src.chance and src.chance <= 2) and 0.2 or 1
                    local score = net * ease * luck / ((trip or FARM_NOTRIP) + FARM_RUN)
                    if not best or score > best.score then best = { src = src, score = score, fight = word, trip = trip } end
                end
            end
            if best then
                local list = { best.src }
                for _, src in ipairs(sources) do if src ~= best.src then list[#list + 1] = src end end
                local p = self:Prices()
                out[#out + 1] = { id = id, ah = lo, net = net, qty = qty or 0, sources = list, score = best.score, fight = best.fight,
                    trip = best.trip, old = p and p.time and seenAt and seenAt < p.time and true or false }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.net ~= b.net then return a.net > b.net end
        return a.id < b.id
    end)
    return out
end

---------------------------------------------------------------------
-- Money finders: what is moving, what you are sitting on, what to buy
---------------------------------------------------------------------
local GREEN, RED, GREY, GOLDC = "|cff73d98c", "|cffe0705a", "|cff9a9aa6", "|cffe8b34f"
local MIN_PER_DAY, MIN_SUPPLY = 0.5, 3

local function factionKnown(rec)
    local mine = _G.UnitFactionGroup and UnitFactionGroup("player")
    return not (mine and rec.faction and rec.faction ~= mine)
end

-- what each character holds: all[id] = { n, mine, bags, bank, mail, alt = name }.  Worn gear is left out.
function M:Owned()
    local out = {}
    local d = self.db
    local me = (_G.UnitName and UnitName("player")) or "?"
    local function add(id, n, where, name)
        local o = out[id]
        if not o then o = { n = 0, mine = 0, bags = 0, bank = 0, mail = 0 }; out[id] = o end
        o.n = o.n + n
        if name == me then o.mine = o.mine + n; o[where] = o[where] + n else o.alt = o.alt or name end
    end
    for _, chars in pairs(d and d.inventory or {}) do
        for name, rec in pairs(chars) do
            if factionKnown(rec) then
                for _, where in ipairs({ "bags", "bank", "mail" }) do
                    if not (name == me and where == "bags") then
                        for id, n in pairs(rec[where] or {}) do add(id, n, where, name) end
                    end
                end
            end
        end
    end
    for id, n in pairs(self:BagCounts()) do add(id, n, "bags", me) end      -- your bags, as they are right now
    return out
end

-- recipes THIS character knows and has the materials for. Vendor-sold materials count as buyable.
function M:CanMake(owned)
    local s = self:Store()
    local cut = self:Cut()
    local out = {}
    for prof, data in pairs(self:MyRecipes()) do
        for _, rec in pairs(data.list or {}) do
            local price = rec.out and self:GetPrice(rec.out)
            if price and price > 0 and rec.reag and #rec.reag > 0 then
                local times, raw, buy, held = nil, 0, 0, false
                for _, r in ipairs(rec.reag) do
                    local id, need = r[1], r[2]
                    local v = s and s.vendorBuy and s.vendorBuy[id]
                    if not (v and v.price) then
                        local have = owned[id] and owned[id].mine or 0
                        local t = floor(have / need)
                        times = times and min(times, t) or t
                        held = true
                    end
                end
                if held and times and times > 0 then
                    for _, r in ipairs(rec.reag) do
                        local id, need = r[1], r[2]
                        local v = s and s.vendorBuy and s.vendorBuy[id]
                        if v and v.price then
                            buy = buy + v.price * need * times
                        else
                            raw = raw + (self:GetPrice(id) or 0) * need * times * (1 - cut)
                        end
                    end
                    local each = (rec.qmin or 1)
                    local worth = floor(price * each * times * (1 - cut) - buy)
                    out[#out + 1] = { id = rec.out, prof = prof, times = times, count = each * times, each = price, worth = worth,
                        extra = floor(worth - raw), buy = buy, reag = rec.reag }
                end
            end
        end
    end
    return out
end

-- items leaving the auction house, ranked by how much money moves per day
function M:Moving(minPrice, only)      -- only: a set of item ids to look at
    local p = self:Prices()
    local out, judged = {}, 0
    for id in pairs(only or (p and p.items) or {}) do
        local e = p and p.items and p.items[id]
        local lo = e and e[1]
        local h = p.hist and p.hist[id]
        if lo and lo > 0 and lo >= minPrice and not e[5] and h and #h >= 9 then
            local d = self:Demand(id)
            if d.marketPerDay then
                judged = judged + 1
                if d.marketPerDay >= MIN_PER_DAY and (d.supply or 0) >= MIN_SUPPLY and not d.burst then
                    local fair = min(lo, d.usual or lo)        -- a price jump does not count until it lasts
                    out[#out + 1] = { id = id, now = lo, perDay = d.marketPerDay, qty = e[3] or 0, demand = d,
                        score = fair * d.marketPerDay }
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
    return out, judged
end

-- everything of yours worth listing: what you hold, and what you can craft from it
function M:MyGold(minTotal)
    local owned = self:Owned()
    local cut = self:Cut()
    local out = {}
    for id, o in pairs(owned) do
        local lo, _, _, _, _, old = self:GetPrice(id)
        if lo and lo > 0 then
            local worth = floor(lo * o.n * (1 - cut))
            local sp = self:SellKnown(id)
            if sp and sp * o.n > worth then sp = self:SellNow(id) end
            local vend = sp and sp * o.n or 0
            if max(worth, vend) >= minTotal then
                out[#out + 1] = { id = id, each = lo, count = o.n, worth = max(worth, vend), vendor = vend > worth, own = o, old = old }
            end
        end
    end
    for _, c in ipairs(self:CanMake(owned)) do
        if c.worth >= minTotal and c.extra >= 0 then
            c.craft = true
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.id < b.id end)
    return out
end

-- vendor flips and listings far below their usual price, in one list
function M:BuyLow()
    local out = {}
    for _, r in ipairs(self:Insight("vendor")) do
        if r.kind == "buy" then
            out[#out + 1] = { id = r.id, now = r.ah, sells = r.vendor, gain = r.gain, vendor = true, qty = r.qty, score = r.score }
        end
    end
    for _, r in ipairs(self:Insight("deals")) do
        out[#out + 1] = { id = r.id, now = r.now, sells = r.usual, gain = r.profit, off = r.off, n = r.n, qty = r.qty, score = r.score }
    end
    table.sort(out, function(a, b)
        if (a.vendor or false) ~= (b.vendor or false) then return a.vendor and true or false end    -- the sure ones first
        return a.score > b.score
    end)
    return out
end

---------------------------------------------------------------------
-- The Deals page
---------------------------------------------------------------------
-- supply bought up since the scan before: at least 3 gone and half the pile, with the price holding or rising
function M:Hot()
    local p = self:Prices()
    local out = {}
    if not (p and p.hist and p.time) then return out end
    local latest = floor(p.time / 900) / 4
    local owned = self:Owned()
    for id, l in pairs(p.hist) do
        local n = #l
        if n >= 6 and l[n - 2] == latest and latest - l[n - 5] <= 24 then
            local was, q0, price, q1 = l[n - 4], l[n - 3] or 0, l[n - 1], l[n] or 0
            local gone = q0 - q1
            if was and was > 0 and price and gone >= 3 and q1 <= q0 * 0.5 and price >= was * 0.98 and price * gone >= 5000 then
                out[#out + 1] = { id = id, have = owned[id] and owned[id].n, now = price, was = was, gone = gone, from = q0, qty = q1, score = price * gone * (price / was) }
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- after a scan: up to three lines in chat, only for things he has
function M:HotAlert()
    local shown = 0
    for _, r in ipairs(self:Hot()) do
        local name = r.have and self:ItemName(r.id)
        if name then
            ns:Print(("Sell now: %s  %s (was %s)  you have %d"):format(name, money(r.now), money(r.was), r.have))
            shown = shown + 1
            if shown >= 3 then break end
        end
    end
end

local VIEWS = {
    { "sell", "Cash in" },
    { "buy", "Buy for profit" },
    { "farm", "Farm dungeons" },
    { "popular", "Best sellers" },
    { "journal", "Journal" },
}
-- x, width, align: name, three number columns, note
local COLS = { { 40, 218 }, { 262, 82, "RIGHT" }, { 348, 74, "RIGHT" }, { 426, 90, "RIGHT" }, { 530, 236 } }
local HEADS = {
    sell = { "Your item", "Gold a day", "Each", "All of it", "Do this" },
    buy = { "Item", "You pay", "Sells for", "Profit", "How safe" },
    farm = { "Item", "You get", "Fight", "Trip", "Kill this" },
    popular = { "Item", "Price", "Sold a day", "Gold a day", "You have" },
    journal = { "", "", "", "", "" },
}
local BLURB = { journal = "",
    sell = "Gold a day: green = selling more than usual, red = less. Blue = keep.",
    buy = "Buy it, sell it for more. Click one to open it.",
    farm = "Best for you first: gold, easy fight, short trip. Click one for the map.",
    popular = "What people buy the most.",
}
local FLOORS = { 5000, 10000, 500, 0 }       -- copper
local FLOOR_LABEL = { [5000] = "Show: 50s and up", [10000] = "Show: 1g and up", [500] = "Show: 5s and up", [0] = "Show: everything" }
local ROW_H, MAX_ROWS = 24, 14

local ORANGE = "|cffff9a4a"

-- what to do with something he holds, in plain words
local function doThis(r)
    local o = r.own or {}
    if r.keep then
        if r.keep.soon then return "|cff6fb8ffKeep: " .. r.keep.prof .. "|r" end
        return GREY .. "Keep for later: " .. r.keep.prof .. "|r"
    end
    if r.craft then return "Make " .. r.count .. ", then sell" end
    if r.vendor then return GOLDC .. "Sell to a vendor|r" end
    local text
    if o.mine == 0 then text = "On " .. (o.alt or "another character")
    elseif (o.bags or 0) > 0 then text = GREEN .. "Put on auction|r"
    elseif (o.bank or 0) > 0 then text = "Get it from your bank"
    else text = "Get it from your mail" end
    if r.hot then return ORANGE .. "Now!|r " .. text end
    return text
end

----------------------------------------------------------------------
-- Keep or sell: does any of his characters still need this to raise a profession?
-- Recipes come from AtlasLoot's own tables, read while the game runs (nothing copied).
----------------------------------------------------------------------
local PROF_BY_ID = { [1] = "First Aid", [2] = "Blacksmithing", [3] = "Leatherworking", [4] = "Alchemy", [6] = "Cooking",
    [7] = "Mining", [8] = "Tailoring", [9] = "Engineering", [10] = "Enchanting" }
local SOON = 25                                  -- skill points ahead that still counts as "now"

-- skill ranks are saved per character, so the bank alt knows what the main needs
function M:SaveSkills()
    local C = ns.modules and ns.modules.crafts
    local d = self.db
    if not (d and C and C.Read) then return end
    local ok, now_ = pcall(C.Read, C)
    if not (ok and type(now_) == "table" and next(now_)) then return end
    d.skills = d.skills or {}
    d.skills[self:CharKey()] = { faction = _G.UnitFactionGroup and UnitFactionGroup("player"), list = now_,
        name = (_G.UnitName and UnitName("player")) or "?" }
end

-- material id -> list of { prof, need } for every recipe that uses it (built once a session)
function M:ReagentIndex()
    if self.reagentIndex then return self.reagentIndex end
    local P = _G.AtlasLoot and _G.AtlasLoot.Data and _G.AtlasLoot.Data.Profession
    if not (P and P.GetProfessionData) then return nil end
    local out, found = {}, 0
    for _, range in ipairs({ { 1, 40000 }, { 1220000, 1340000 } }) do      -- classic spells, then Forever's new ones
        for spell = range[1], range[2] do
            local r = P.GetProfessionData(spell)
            local prof = r and PROF_BY_ID[r[2]]
            if prof and type(r[6]) == "table" then
                local learn = r[3] or 1
                local grey = (r[5] and r[5] > 0) and r[5] or (learn + 30)          -- Forever rows carry no grey level
                for _, id in ipairs(r[6]) do
                    out[id] = out[id] or {}
                    out[id][#out[id] + 1] = { prof = prof, learn = learn, grey = grey }
                    found = found + 1
                end
            end
        end
    end
    if found == 0 then return nil end
    self.reagentIndex = out
    return out
end

-- nil = sell it. Otherwise { soon = bool, prof, who, rank } for the character that needs it first.
function M:KeepFor(id)
    local index = self:ReagentIndex()
    local uses = index and index[id]
    if not uses then return nil end
    local faction = _G.UnitFactionGroup and UnitFactionGroup("player")
    local best
    for _, char in pairs((self.db and self.db.skills) or {}) do
        if not (faction and char.faction and char.faction ~= faction) then
            for _, u in ipairs(uses) do
                local have = char.list[u.prof]
                local rank = have and have[1]
                if rank and rank < 300 and u.grey > rank then
                    local ahead = u.learn - rank
                    if not best or ahead < best.ahead then
                        best = { ahead = ahead, soon = ahead <= SOON, prof = u.prof, who = char.name, rank = rank }
                    end
                end
            end
        end
    end
    return best
end

-- tooltip answer to "keep it or send it to the bank alt?" (only for things some recipe uses)
function M:KeepLine(tooltip, id)
    local index = id and self:ReagentIndex()
    if not (index and index[id]) then return end
    local t = (_G.GetTime and GetTime()) or 0
    if not self.skillsAt or t - self.skillsAt > 10 then self.skillsAt = t; self:SaveSkills() end
    if not (self.db and self.db.skills and next(self.db.skills)) then return end     -- no ranks known yet: say nothing
    local k = self:KeepFor(id)
    local text
    if not k then
        text = GREEN .. "Send to bank|r"
    else
        local me = _G.UnitName and UnitName("player")
        local who = (k.who and k.who ~= me) and (" (" .. k.who .. ")") or ""
        text = (k.soon and "|cff6fb8ffKeep: " or (GREY .. "Needed later: ")) .. k.prof .. who .. "|r"
    end
    tooltip:AddDoubleLine("|cffe8b34fLeveling:|r", text)
end

-- one item against itself: gold sold in the last day, and its usual day before that (nil where there is not enough data)
function M:DayVolume(id)
    local hs, lo = self:History(id), self:GetPrice(id)
    if not lo then return nil end
    local gone, hours = { 0, 0 }, { 0, 0 }                          -- 1 = last 24 h, 2 = the days before (up to 14)
    for i = 2, #hs do
        local a, b = hs[i - 1], hs[i]
        local dt = a[1] - b[1]
        if dt > 0 and dt <= 72 and b[1] <= 14 * 24 then
            local k = b[1] < 24 and 1 or 2
            hours[k] = hours[k] + dt
            local d = (a[3] or 0) - (b[3] or 0)
            if d > 0 and b[2] >= a[2] * 0.98 then gone[k] = gone[k] + d end
        end
    end
    local today = hours[1] >= 6 and gone[1] / hours[1] * 24 * lo or nil
    local usual = hours[2] >= 24 and gone[2] / hours[2] * 24 * lo or nil
    return today and floor(today), usual and floor(usual)
end

local function plain(v) return (money(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- green = selling more than it usually does, red = less, white = about normal, grey = cannot compare yet
function M:VolumeText(id)
    local today, usual = self:DayVolume(id)
    if today and usual then
        local color = "|cffffffff"
        if today > usual * 1.25 then color = GREEN elseif today < usual * 0.75 then color = RED end
        return color .. plain(today) .. "|r", today, usual
    end
    local v = today or usual
    if not v then
        local d, lo = self:Demand(id), self:GetPrice(id)
        v = d.marketPerDay and lo and floor(d.marketPerDay * lo)
    end
    return v and (GREY .. plain(v) .. "|r") or (GREY .. "?|r"), today, usual
end

-- things being bought up come first, then the rest by what they would bring
function M:SellList(minTotal)
    local owned, out, seen = self:Owned(), {}, {}
    for _, h in ipairs(self:Hot()) do
        local o = owned[h.id]
        if o then
            seen[h.id] = true
            out[#out + 1] = { id = h.id, count = o.n, each = h.now, worth = floor(h.now * o.n * (1 - self:Cut())), own = o, hot = true, sellRow = true }
        end
    end
    for _, r in ipairs(self:MyGold(minTotal)) do
        if r.craft or not seen[r.id] then r.sellRow = true; out[#out + 1] = r end
    end
    -- what a profession still needs sinks to the bottom: keep soon-needed lowest of all
    self:SaveSkills()
    local sell, later, keep = {}, {}, {}
    for _, r in ipairs(out) do
        r.keep = (not r.craft) and self:KeepFor(r.id) or nil
        local to = (not r.keep) and sell or (r.keep.soon and keep or later)
        to[#to + 1] = r
    end
    for _, r in ipairs(later) do sell[#sell + 1] = r end
    for _, r in ipairs(keep) do sell[#sell + 1] = r end
    return sell
end

-- sure ones (a vendor pays more), then cheaper than usual, then the gambles (being bought up)
function M:BuyList()
    local out, seen = {}, {}
    for _, r in ipairs(self:BuyLow()) do seen[r.id] = true; out[#out + 1] = r end
    for _, h in ipairs(self:Hot()) do
        if not h.have and not seen[h.id] and h.qty > 0 then
            out[#out + 1] = { id = h.id, now = h.now, qty = h.qty, gamble = true }
        end
    end
    return out
end

-- from the Sell list: open the game's Sell tab with the item in it; otherwise show its price history
function M:OpenSell(id, r)
    if not r.craft and not r.vendor and not r.keep and self.SellItem and self.AuctionOpen and self:AuctionOpen() then
        for _, it in ipairs((self:BagItems())) do
            if it.id == id and it.sellSlot then
                if self.HidePanel and self.panel and self.panel:GetParent() == _G.AuctionHouseFrame then pcall(self.HidePanel, self) end
                self:SellItem(it)
                return
            end
        end
    end
    -- not in these bags (on another character, in the bank or mail): with the auction house open, show its listings there
    -- and say where it is; only with the auction house closed does the click go to the Journal page
    if self.AHOpen and self:AHOpen() and self.SearchAH and self:SearchAH(id) then
        local where = r.own and r.own.alt
        local msg = (self:ItemName(id) or "That item") .. " is in the auction house search."
        if where and r.own.mine == 0 then msg = msg .. " To post it, log in to " .. where .. "." 
        elseif r.own and (r.own.bank or 0) > 0 and (r.own.bags or 0) == 0 then msg = msg .. " It is in your bank: take it out to post it."
        elseif r.own and (r.own.mail or 0) > 0 and (r.own.bags or 0) == 0 then msg = msg .. " It is in your mail: take it out to post it." end
        if ns.Print then ns:Print(msg) end
        return
    end
    self:JumpTo({ item = id })
end

local function iconOf(id)
    local C = _G.C_Item
    if C and C.GetItemIconByID then
        local ok, t = pcall(C.GetItemIconByID, id)
        if ok and t then return t end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- numbers only: one short label and one figure per line
local function showTip(owner, r)
    if not (r and GameTooltip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(M:ItemName(r.id) or ("item " .. r.id), 1, 1, 1)
    local function pair(a, b) GameTooltip:AddDoubleLine(a, b, 0.75, 0.75, 0.8, 1, 1, 1) end
    if r.sources then                                  -- dungeon drop
        for _, s in ipairs(r.sources) do
            pair(s.boss .. ", " .. s.dungeon, s.chance and ("%.0f%%"):format(s.chance) or "?")
        end
    elseif r.craft then
        pair("Craft " .. r.times, money(r.worth))
        for _, g in ipairs(r.reag) do pair("  " .. (M:ItemName(g[1]) or ("item " .. g[1])), "x" .. (g[2] * r.times)) end
        if r.buy > 0 then pair("Vendor cost", money(r.buy)) end
        pair("Extra over mats", "+" .. money(r.extra))
    elseif r.own then
        local o = r.own
        if o.bags > 0 then pair("Bags", o.bags) end
        if o.bank > 0 then pair("Bank", o.bank) end
        if o.mail > 0 then pair("Mail", o.mail) end
        if o.n > o.mine then pair("Alts", o.n - o.mine) end
    end
    if r.today then pair("Gold today", money(r.today)) end
    if r.usual then pair("Usual day", money(r.usual)) end
    if r.keep then pair(r.keep.prof, (r.keep.who or "?") .. " " .. r.keep.rank) end
    local d = M:Demand(r.id)
    if d.marketPerDay then
        pair("Sold a day", "~" .. (d.marketPerDay >= 10 and ("%.0f"):format(d.marketPerDay) or ("%.1f"):format(d.marketPerDay)))
    end
    if r.qty then pair("Listed", r.qty) end
    local pct = M:Trend(r.id)
    local hs = pct and M:History(r.id)
    local cur = hs and hs[#hs] and hs[#hs][2]
    if cur and pct > -100 then
        pair("Price now", money(cur))
        pair("Week ago", money(floor(cur / (1 + pct / 100) + 0.5)))
    end
    if r.old then GameTooltip:AddLine("Old price", 0.88, 0.44, 0.35) end
    GameTooltip:Show()
end

function M:BuildDealsPage(pg, h)
    local W = ns.Widgets
    h.head(pg, W, "Deals", -46)
    self.view = "sell"
    pg.btns = {}
    local x = 12
    for _, v in ipairs(VIEWS) do
        local key = v[1]
        local b = W.Button(pg, v[2], 140, function() M.view = key; M.dealOffset = 0; M:PaintDeals() end)
        b:SetHeight(26)
        b:SetPoint("TOPLEFT", pg, "TOPLEFT", x, -68)
        pg.btns[key] = b
        x = x + 144
    end
    pg.sub = h.text(pg, W, 12, -100, 750, { 0.7, 0.7, 0.75 })
    pg.sub:SetWordWrap(false)
    pg.head = h.grid(pg, W, -120, 1, COLS, 16)
    pg.msg = h.text(pg, W, 40, -150, 700, { 0.8, 0.8, 0.85 })
    pg.msg:SetHeight(90)
    pg.msg:SetJustifyV("TOP")
    pg.foot = h.text(pg, W, 12, -410, 590, { 0.6, 0.6, 0.66 })
    pg.foot:ClearAllPoints()
    pg.foot:SetPoint("BOTTOMLEFT", pg, "BOTTOMLEFT", 12, 52)
    pg.foot:SetHeight(24)
    pg.foot:SetWordWrap(false)

    local function page(dir)
        M.dealOffset = max(0, (M.dealOffset or 0) + dir * max(1, (pg.cap or 9) - 1))
        M:PaintDeals()
    end
    pg.down = W.Button(pg, "Down", 70, function() page(1) end)
    pg.down:SetPoint("BOTTOMRIGHT", pg, "BOTTOMRIGHT", -12, 52)
    pg.up = W.Button(pg, "Up", 70, function() page(-1) end)
    pg.up:SetPoint("RIGHT", pg.down, "LEFT", -6, 0)

    pg.level = W.Button(pg, "Best for me", 140, function() M.farmAll = not M.farmAll; M.dealOffset = 0; M:PaintDeals() end)
    pg.level:SetPoint("TOPRIGHT", pg, "TOPRIGHT", -12, -42)
    pg.floorBtn = W.Button(pg, "", 140, function()
        local cur, at = M.dealFloor or FLOORS[1], 1
        for i, v in ipairs(FLOORS) do if v == cur then at = i end end
        M.dealFloor = FLOORS[(at % #FLOORS) + 1]
        M.dealOffset = 0
        M:PaintDeals()
    end)
    pg.floorBtn:SetPoint("TOPRIGHT", pg, "TOPRIGHT", -12, -42)
    pg.mine = W.Button(pg, "Only mine", 110, function()
        if M.db then M.db.popularAll = not M.db.popularAll end
        M.dealOffset = 0
        M:PaintDeals()
    end)
    pg.mine:SetPoint("RIGHT", pg.floorBtn, "LEFT", -8, 0)

    pg:EnableMouseWheel(true)
    pg:SetScript("OnMouseWheel", function(_, delta)
        M.dealOffset = max(0, (M.dealOffset or 0) - delta * 3)
        M:PaintDeals()
    end)

    pg.ids, pg.tips = {}, {}
    local grid = { rows = {} }
    for i = 1, MAX_ROWS do
        local b = CreateFrame("Button", nil, pg)
        b:SetPoint("TOPLEFT", pg, "TOPLEFT", 8, -136 - (i - 1) * ROW_H)
        b:SetSize(766, ROW_H)
        b.band = b:CreateTexture(nil, "BACKGROUND")
        b.band:SetAllPoints(b)
        b.band:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0)
        b.hl = b:CreateTexture(nil, "BORDER")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(20, 20)
        b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
        b.cells = {}
        for j, c in ipairs(COLS) do
            local l = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            l:SetPoint("LEFT", b, "LEFT", c[1] - 8, 0)
            l:SetWidth(c[2])
            l:SetJustifyH(c[3] or "LEFT")
            l:SetWordWrap(false)
            b.cells[j] = l
        end
        b:SetScript("OnEnter", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0.09)
            showTip(self, pg.tips[i])
        end)
        b:SetScript("OnLeave", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0)
            if GameTooltip then GameTooltip:Hide() end
        end)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.evRight = true
        b:SetScript("OnClick", function(self, button)
            if not pg.ids[i] then return end
            if button == "RightButton" then M:ItemMenu(self, pg.ids[i], pg.tips[i]) else M:OpenItem(self, pg.ids[i], pg.tips[i]) end
        end)
        grid.rows[i] = b
    end
    function grid:Set(i, ...)
        local b = self.rows[i]
        for j = 1, #b.cells do b.cells[j]:SetText((select(j, ...)) or "") end
        b.icon:SetTexture(iconOf(pg.ids[i]))
        b:Show()
    end
    function grid:Clear() for _, b in ipairs(self.rows) do b:Hide() end end
    pg.grid = grid
end

local function short(s, n)
    if #s > n then return s:sub(1, n - 2) .. ".." end
    return s
end

local function heldText(o)
    if not o then return nil end
    if o.mine > 0 then return GOLDC .. "You have " .. o.mine .. "|r" end
    return GREY .. short(o.alt or "alt", 12) .. " has " .. o.n .. "|r"
end

-- fills the visible rows from a list; fmt(row) returns the five cell texts
local function fill(self, pg, rows, fmt)
    local cap = pg.cap
    self.dealOffset = max(0, min(self.dealOffset or 0, #rows - cap))
    for i = 1, cap do
        local r = rows[i + self.dealOffset]
        if not r then break end
        pg.ids[i], pg.tips[i] = r.id, r
        pg.grid:Set(i, fmt(r))
    end
    local more = #rows > cap
    pg.up:SetShown(more)
    pg.down:SetShown(more)
    if more then return ("%d to %d of %d."):format(self.dealOffset + 1, min(#rows, self.dealOffset + cap), #rows) end
    return nil
end

----------------------------------------------------------------------
-- Journal: which weekday things sell on. Built up at every scan and kept (the price history thins out with age).
-- "Sold" means fewer listed than at the scan before with the price holding; scans cannot tell bought from cancelled.
-- Per item a flat list: 7 x units, 7 x copper, 7 x price total, 7 x price count (Monday first).
----------------------------------------------------------------------
local DAYS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local J_GAP, J_GAP_OLD, J_MIN = 24, 30, 10000     -- hours; smallest amount that starts an item's page

local function weekday(hour)
    local t = (_G.date or os.date)("*t", math.floor(hour * 3600))
    return (t.wday + 5) % 7 + 1
end

-- journal: note units sold and the price for one item on a weekday
local function note(j, id, day, units, price)
    local r = j.items[id]
    if not r then
        if units * price < J_MIN then return end
        r = {}
        for i = 1, 28 do r[i] = 0 end
        j.items[id] = r
    end
    r[day] = r[day] + units
    r[7 + day] = r[7 + day] + units * price
end

local function notePrice(j, id, day, price)
    local r = j.items[id]
    if r and price and price > 0 then
        r[14 + day] = r[14 + day] + price
        r[21 + day] = r[21 + day] + 1
    end
end

-- the journal of this realm, filled once from the history already saved
function M:Journal(p)
    p = p or self:Prices()
    if not p then return nil end
    if p.journal then return p.journal end
    local j = { items = {}, hours = { 0, 0, 0, 0, 0, 0, 0 } }
    local times, list = {}, {}
    for _, l in pairs(p.hist or {}) do
        for i = 1, #l, 3 do times[l[i]] = true end
    end
    for t in pairs(times) do list[#list + 1] = t end
    table.sort(list)
    for i = 2, #list do
        local dt = list[i] - list[i - 1]
        if dt <= J_GAP_OLD then
            local day = weekday((list[i] + list[i - 1]) / 2)
            j.hours[day] = j.hours[day] + dt
        end
    end
    j.last = list[#list]
    for id, l in pairs(p.hist or {}) do
        for i = 4, #l, 3 do
            local dt = l[i] - l[i - 3]
            if dt > 0 and dt <= J_GAP_OLD then
                local day = weekday((l[i] + l[i - 3]) / 2)
                local gone = (l[i - 1] or 0) - (l[i + 2] or 0)
                if gone > 0 and l[i + 1] >= l[i - 2] * 0.98 then note(j, id, day, gone, l[i - 2]) end
                notePrice(j, id, day, l[i + 1])
            end
        end
    end
    p.journal = j
    return j
end

-- called for each saved scan, BEFORE its points are added to the history
function M:JournalScan(p, items)
    local j = self:Journal(p)
    if not j then return end
    local h = math.floor((_G.time or os.time)() / 900) / 4
    local last = j.last
    j.last = h
    if not last or h <= last or h - last > J_GAP then return end
    local day = weekday((h + last) / 2)
    j.hours[day] = j.hours[day] + (h - last)
    for id, e in pairs(items) do
        local l = p.hist and p.hist[id]
        local n = l and #l or 0
        if n >= 3 and l[n - 2] >= last - 0.01 then
            local q = (e[5] and not p.capSuspect) and 0 or (e[3] or 0)
            local gone = (l[n] or 0) - q
            if gone > 0 and not p.capSuspect and (e[1] or 0) >= l[n - 1] * 0.98 then note(j, id, day, gone, l[n - 1]) end
            if q > 0 then notePrice(j, id, day, e[1]) end
        end
    end
end

-- seven numbers for the chart (nil = no data that day). kind: "sold", "price", "mine"; id nil = everything
function M:JournalWeek(kind, id)
    local out = {}
    if kind == "mine" then
        local s = self:Store()
        for _, r in ipairs(s and s.sales or {}) do
            if r.kind == "ah" and r.t and (not id or r.id == id) then
                local day = weekday(r.t / 3600)
                out[day] = (out[day] or 0) + (r.net or 0)
            end
        end
        return out
    end
    local j = self:Journal()
    if not j then return out end
    for d = 1, 7 do
        if kind == "price" then
            local r = id and j.items[id]
            if r and r[21 + d] > 0 then out[d] = r[14 + d] / r[21 + d] end
        elseif j.hours[d] >= 2 then
            local copper = 0
            if id then copper = j.items[id] and j.items[id][7 + d] or 0
            else for _, r in pairs(j.items) do copper = copper + r[7 + d] end end
            out[d] = copper / j.hours[d] * 24                 -- per day watched
        end
    end
    return out
end

-- the weekday with the most sales in a week of numbers
local function bestDay(week)
    local best, v, low, n = nil, nil, nil, 0
    for d = 1, 7 do
        local x = week[d]
        if x and x > 0 then
            n = n + 1
            if not v or x > v then best, v = d, x end
            if not low or x < low then low = x end
        end
    end
    if n > 1 and v - low < v * 0.02 then best = nil end       -- all about the same: no day wins
    return best, v or 0
end

-- items for the list under the chart, biggest first
function M:JournalTop(kind)
    local j, out, ids = self:Journal(), {}, {}
    if kind == "mine" then
        local s = self:Store()
        for _, r in ipairs(s and s.sales or {}) do
            if r.kind == "ah" and r.id then ids[r.id] = true end
        end
    else
        for id in pairs(j and j.items or {}) do ids[id] = true end
    end
    local sorted = {}
    for id in pairs(ids) do
        local score = 0
        if kind == "mine" then
            for _, v in pairs(self:JournalWeek("mine", id)) do score = score + v end
        else
            local r = j.items[id]
            for d = 1, 7 do score = score + r[7 + d] end
        end
        if score > 0 then sorted[#sorted + 1] = { id = id, score = score } end
    end
    table.sort(sorted, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
    for i = 1, math.min(#sorted, 50) do out[i] = sorted[i] end
    return out
end

local KINDS = { "sold", "price", "mine" }
local KIND_LABEL = { sold = "Gold sold", price = "Price", mine = "My sales" }
local KIND_SAY = { sold = "Gold sold on the auction house, per day.", price = "Average price on each day.",
    mine = "Your own sales, by the day the mail arrived." }
local BAR_H, ROW, MAXR = 74, 22, 8

local function coin(v)
    if not v then return "-" end
    if v >= 10000 then return ("%dg"):format(math.floor(v / 10000 + 0.5)) end
    if v >= 100 then return ("%ds"):format(math.floor(v / 100 + 0.5)) end
    return ("%dc"):format(math.floor(v + 0.5))
end

local function paintBars(bars, week, maxH)
    local best, top = bestDay(week)
    for d = 1, 7 do
        local v = week[d] or 0
        bars[d]:SetHeight(math.max(1, top > 0 and v / top * maxH or 1))
        if d == best then bars[d]:SetColorTexture(1, 0.78, 0.25, 1) else bars[d]:SetColorTexture(0.42, 0.56, 0.78, 0.85) end
    end
    return best
end

function M:BuildJournal(pg)
    local W = ns.Widgets
    local f = CreateFrame("Frame", nil, pg)
    f:SetPoint("TOPLEFT", pg, "TOPLEFT", 8, -118)
    f:SetSize(766, 300)
    local function label(x, y, w, justify, font)
        local l = f:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        l:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        l:SetWidth(w)
        l:SetJustifyH(justify or "LEFT")
        l:SetWordWrap(false)
        return l
    end
    f.title = label(6, -4, 560, "LEFT", "GameFontNormalLarge")
    f.all = W.Button(f, "All items", 110, function() M.journalItem = nil; M:PaintDeals() end)
    f.all:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, 0)
    f.bars, f.values, f.days = {}, {}, {}
    for d = 1, 7 do
        local x = 20 + (d - 1) * 104
        f.values[d] = label(x, -28, 90, "CENTER")
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetPoint("BOTTOMLEFT", f, "TOPLEFT", x + 14, -(42 + BAR_H))
        t:SetSize(62, 1)
        f.bars[d] = t
        f.days[d] = label(x, -(46 + BAR_H), 90, "CENTER")
    end
    f.rows = {}
    for i = 1, MAXR do
        local b = CreateFrame("Button", nil, f)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(66 + BAR_H) - (i - 1) * ROW)
        b:SetSize(766, ROW)
        b.band = b:CreateTexture(nil, "BACKGROUND")
        b.band:SetAllPoints(b)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(18, 18)
        b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
        local function cell(x, w, justify)
            local l = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            l:SetPoint("LEFT", b, "LEFT", x, 0)
            l:SetWidth(w)
            l:SetJustifyH(justify or "LEFT")
            l:SetWordWrap(false)
            return l
        end
        b.name, b.best, b.sum = cell(32, 260), cell(300, 130), cell(620, 130, "RIGHT")
        b.mini = {}
        for d = 1, 7 do
            local t = b:CreateTexture(nil, "ARTWORK")
            t:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 450 + (d - 1) * 18, 3)
            t:SetSize(14, 1)
            b.mini[d] = t
        end
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.evRight = true
        b:SetScript("OnClick", function(self, button)
            local id = self.id
            if not id then return end
            if button == "RightButton" then M:ItemMenu(self, id, { id = id })
            elseif M.journalItem == id then M:OpenItem(self, id, { id = id })      -- second click goes to the item
            else M.journalItem = id; M:PaintDeals() end
        end)
        f.rows[i] = b
    end
    f.kind = W.Button(pg, "", 140, function()
        local at = 1
        for i, v in ipairs(KINDS) do if v == (M.journalKind or "sold") then at = i end end
        M.journalKind = KINDS[at % #KINDS + 1]
        M.dealOffset = 0
        M:PaintDeals()
    end)
    f.kind:SetPoint("TOPRIGHT", pg, "TOPRIGHT", -12, -42)
    pg.journal = f
    return f
end

function M:PaintJournal(pg)
    local f = pg.journal or self:BuildJournal(pg)
    f:Show(); f.kind:Show()
    local kind, id = self.journalKind or "sold", self.journalItem
    local function nameOf(i) return self:ItemName(i) or ("item " .. i) end
    f.kind:SetLabel(KIND_LABEL[kind])
    pg.sub:SetText(KIND_SAY[kind])
    f.all:SetShown(id and true or false)
    local week = self:JournalWeek(kind, id)
    local best = paintBars(f.bars, week, BAR_H)
    local seen = 0
    for d = 1, 7 do
        if week[d] then seen = seen + 1 end
        f.values[d]:SetText(week[d] and coin(week[d]) or (GREY .. "-|r"))
        f.days[d]:SetText(d == best and (GOLDC .. DAYS[d] .. "|r") or DAYS[d])
    end
    local who = id and nameOf(id) or "Everything"
    f.title:SetText(best and (who .. ": " .. GOLDC .. "best on " .. DAYS[best] .. "|r") or who)
    local top = self:JournalTop(kind)
    local height = pg.GetHeight and pg:GetHeight() or 0
    if not height or height < 300 then height = 446 end
    local cap = math.max(3, math.min(MAXR, math.floor((height - 118 - 66 - BAR_H - 80) / ROW)))
    pg.cap = cap
    self.dealOffset = math.max(0, math.min(self.dealOffset or 0, #top - cap))
    for i = 1, MAXR do
        local b, r = f.rows[i], i <= cap and top[i + self.dealOffset] or nil
        if r then
            local w = self:JournalWeek(kind, r.id)
            local d = paintBars(b.mini, w, 16)
            b.id = r.id
            b.icon:SetTexture(iconOf(r.id))
            b.name:SetText(nameOf(r.id))
            b.best:SetText(d and ("Best: " .. GOLDC .. DAYS[d] .. "|r") or (GREY .. "Same every day|r"))
            local _, high = bestDay(w)
            b.sum:SetText(high > 0 and (GREEN .. coin(high) .. "|r") or "")
            b.band:SetColorTexture(1, 1, 1, r.id == id and 0.14 or ((i % 2 == 0) and 0.045 or 0))
            b:Show()
        else
            b.id = nil; b:Hide()
        end
    end
    pg.up:SetShown(#top > cap); pg.down:SetShown(#top > cap)
    if kind == "price" and not id then pg.foot:SetText("Pick an item to see its price by day.")
    elseif kind == "mine" then pg.foot:SetText(#top == 0 and "No sales from your mail yet." or "")
    else pg.foot:SetText(seen < 7 and (seen .. " of 7 days have data. Keep scanning.") or "") end
end

function M:PaintFarm(pg)
    pg.level:SetActive(not self.farmAll)
    pg.level:SetLabel(self.farmAll and "All dungeons" or "Best for me")
    local rows = self:FarmRows(self.farmAll)
    if not rows then
        pg.msg:SetText("Turn on the AtlasLoot addon (and its Dungeons and Raids part), then /reload.")
        return
    end
    pg.msg:SetText(#rows > 0 and "" or "Nothing you can do yet is in your scan.")
    local fightColor = { Easy = GREEN, OK = GOLDC, Hard = "|cffff9a4a", ["Too high"] = RED }
    local at = fill(self, pg, rows, function(r)
        local s = r.sources[1]
        local rare = (s.chance and s.chance <= 2) and (GREY .. " rare|r") or ""
        return (self:ItemName(r.id) or ("item " .. r.id)), GREEN .. money(r.net) .. "|r", fightColor[r.fight] .. r.fight .. "|r",
            r.trip and ("%d min"):format(max(1, floor(r.trip + 0.5))) or (GREY .. "?|r"), short(s.boss .. ", " .. s.dungeon, 40) .. rare
    end)
    pg.foot:SetText(self:KnowsFlights() and (at or "") or "Open a flight map once so trips use your paths.")
end

function M:PaintDeals()
    local P = self.panel
    local pg = P and P.pages and P.pages.deals
    if not pg then return end
    local view = HEADS[self.view or ""] and self.view or "sell"
    self.view = view
    for k, b in pairs(pg.btns) do b:SetActive(k == view) end
    local hd = HEADS[view]
    pg.head:Set(1, GREY .. hd[1] .. "|r", GREY .. hd[2] .. "|r", GREY .. hd[3] .. "|r", GREY .. hd[4] .. "|r", GREY .. hd[5] .. "|r")
    pg.sub:SetText(BLURB[view])
    pg.grid:Clear()
    pg.ids, pg.tips = {}, {}
    pg.msg:SetText("")
    pg.foot:SetText("")
    pg.up:Hide(); pg.down:Hide()
    if pg.journal then pg.journal:Hide(); pg.journal.kind:Hide() end
    pg.mine:Hide()
    local height = pg.GetHeight and pg:GetHeight() or 0
    if not height or height < 300 then height = 446 end
    pg.cap = max(5, min(MAX_ROWS, floor((height - 136 - 80) / ROW_H)))
    local floorAt = self.dealFloor or FLOORS[1]
    pg.floorBtn:SetShown(view == "sell" or view == "popular")
    pg.floorBtn:SetLabel(FLOOR_LABEL[floorAt])
    pg.level:SetShown(view == "farm")
    local p = self:Prices()
    if not (p and p.time and p.time > 0) then
        pg.msg:SetText("No auction scan saved yet. Open the auction house and scan once.")
        return
    end
    if view == "farm" then return self:PaintFarm(pg) end
    if view == "journal" then return self:PaintJournal(pg) end
    local name = function(id) return short(self:ItemName(id) or ("item " .. id), 34) end
    local scans = select(1, self:ScanStats())
    if view == "buy" then
        local known, total = self:SellProgress()
        if known < total and not self.sellFrame then self:StartSellLoad() end
    end
    local rows, at, note
    if view == "sell" then
        rows = self:SellList(floorAt)
        at = fill(self, pg, rows, function(r)
            local sold
            sold, r.today, r.usual = self:VolumeText(r.id)              -- gold of it sold a day, against its own usual
            return short(self:ItemName(r.id) or ("item " .. r.id), 28) .. GREY .. " x" .. r.count .. "|r",
                sold, money(r.each), GREEN .. money(r.worth) .. "|r", doThis(r)
        end)
        if #rows == 0 then pg.msg:SetText("Nothing of yours is worth this much. Try a lower \"Show\" setting.") end
        note = (not self:ReagentIndex()) and "Turn on AtlasLoot to see what to keep." or nil
    elseif view == "popular" then
        local mine = not (self.db and self.db.popularAll)
        local owned = self:Owned()
        pg.mine:Show()
        pg.mine:SetLabel(mine and "Only mine" or "All items")
        pg.mine:SetActive(mine)
        local judged
        if mine then
            -- your own things: no price floor, cheap stacks count too
            pg.floorBtn:Hide()
            pg.sub:SetText("Your stuff that people buy the most.")
            rows, judged = self:Moving(1, owned)
        else
            local key = (p.time or 0) .. ":" .. (p.scanNo or 0) .. ":" .. floorAt
            if not (self.movingCache and self.movingCache.key == key) then
                local list, n = self:Moving(floorAt)
                self.movingCache = { key = key, rows = list, judged = n }
            end
            rows, judged = self.movingCache.rows, self.movingCache.judged
        end
        at = fill(self, pg, rows, function(r)
            return name(r.id), money(r.now), "~" .. (r.perDay >= 10 and ("%.0f"):format(r.perDay) or ("%.1f"):format(r.perDay)),
                GREEN .. money(floor(r.score)) .. "|r", heldText(owned[r.id]) or (GREY .. "-|r")
        end)
        if #rows == 0 then
            pg.msg:SetText(mine and "Nothing of yours is selling much right now. Press \"Only mine\" to see everything."
                or (judged == 0 and "Not enough scans yet. Scan a few more times today and tomorrow." or "Nothing here. Try a lower \"Show\" setting."))
        end
        note = "A guess from your scans."
    else
        rows = self:BuyList()
        at = fill(self, pg, rows, function(r)
            if r.gamble then
                return name(r.id), money(r.now), GREY .. "?|r", GREY .. "?|r", ORANGE .. "Risky: going fast|r"
            end
            return name(r.id), money(r.now), money(r.sells), GREEN .. money(r.gain) .. "|r",
                r.vendor and (GREEN .. "Safe: a vendor pays it|r") or (GOLDC .. "Maybe: cheap today|r")
        end)
        if #rows == 0 then
            pg.msg:SetText(scans < MIN_SCANS and ("Scan a few more times (%d needed) to find cheap ones."):format(MIN_SCANS)
                or "Nothing worth buying right now.")
        end
        local known, total = self:SellProgress()
        note = known < total and ("Checking vendor prices: %d of %d."):format(known, total) or nil
    end
    local age = self.AgeText and ("Scan: " .. self:AgeText(p.time)) or nil
    local parts = {}
    for _, v in ipairs({ at or false, age or false, note or false }) do if v then parts[#parts + 1] = v end end
    pg.foot:SetText(table.concat(parts, "  "))
end

---------------------------------------------------------------------
-- Going to the thing you picked: the auction house search, the dungeon on the map, who sells it, or its price history.
---------------------------------------------------------------------
function M:AHOpen()
    local AH = _G.AuctionHouseFrame
    return AH and AH.IsShown and AH:IsShown() and AH.SearchBar and true or false
end

-- type the name into the auction window's own search box and search. Nothing is bought, bid or posted.
function M:SearchAH(id)
    local name = self:ItemName(id)
    if not (name and self:AHOpen()) then return false end
    local AH = _G.AuctionHouseFrame
    if self.HidePanel and self.panel and self.panel:GetParent() == AH and self.panel:IsShown() then pcall(self.HidePanel, self) end
    local mode = _G.AuctionHouseFrameDisplayMode
    if mode and mode.Buy and AH.SetDisplayMode then pcall(AH.SetDisplayMode, AH, mode.Buy) end
    local ok = pcall(function()
        AH.SearchBar:SetSearchText(name)
        AH.SearchBar:StartSearch()
    end)
    if not ok then ns:Print("Search the auction house for: " .. name) end
    return ok
end

--- open the auction window's own buy page for this item, so only the Buy click is left. Nothing is bought here.
function M:BuyPage(id, r)
    local AH, C = _G.AuctionHouseFrame, _G.C_AuctionHouse
    if not (self:AHOpen() and AH.SelectBrowseResult and C and C.MakeItemKey and C.GetItemKeyInfo) then return false end
    local okKey, key = pcall(C.MakeItemKey, id)
    if not (okKey and key) then return false end
    local function open()
        local okInfo, info = pcall(C.GetItemKeyInfo, key)
        if not (okInfo and info) then return false end
        if self.HidePanel and self.panel and self.panel:GetParent() == AH and self.panel:IsShown() then pcall(self.HidePanel, self) end
        return (pcall(AH.SelectBrowseResult, AH, { itemKey = key, minPrice = (r and r.now) or 0, totalQuantity = (r and r.qty) or 1, containsOwnerItem = false }))
    end
    if open() then return true end
    -- the game has not loaded this item yet: give it a moment, then fall back to a name search
    if not (_G.C_Timer and C_Timer.After) then return false end
    C_Timer.After(0.6, function() if M:AHOpen() and not open() then M:SearchAH(id) end end)
    return true
end

local function plain(s) return ((s or ""):lower():gsub("^the ", ""):gsub("[^%a%d]", "")) end

-- where a dungeon is, for the Farm list
function M:DungeonSpot(name)
    local H = ns.Handy
    if not (H and H.Dungeons) then return nil end
    local want, near = plain(name), nil
    for _, d in ipairs(H:Dungeons()) do
        local have = plain(d.name)
        if have == want then return d end
        if not near and have ~= "" and (want:find(have, 1, true) or have:find(want, 1, true)) then near = d end
    end
    return near
end

function M:ShowDrop(source)
    local d = source and self:DungeonSpot(source.dungeon)
    local Z = ns.Zones
    if not (d and Z and Z.Waypoint) then ns:Print("No map location is known for " .. ((source and source.dungeon) or "that dungeon") .. ".") return false end
    return Z:Waypoint({ npc = d.name, area = d.area, x = d.x, y = d.y }, true)
end

function M:Sellers(id)
    local H, name = ns.Handy, self:ItemName(id)
    if not (H and H.UI and H.db and name) then return end
    H.db.findCat = "item"
    H.UI:Open("find")
    local ft = H.UI.tabs and H.UI.tabs.find
    if ft then ft.search:SetText(name); H.UI:RefreshFind() end
end

-- right-click menu of an item row: search, show in Market, link in chat
function M:ItemMenu(anchor, id, r)
    if not (ns.Menu and id) then return end
    local items = { { text = self:ItemName(id) or ("item " .. id), header = true } }
    local function add(text, fn, off) items[#items + 1] = { text = text, onClick = fn, disabled = off or nil } end
    add(self:AHOpen() and "Buy page" or "Buy page  (open the AH)", function() if not M:BuyPage(id, r) then M:SearchAH(id) end end, not self:AHOpen())
    add("Search by name", function() M:SearchAH(id) end, not self:AHOpen())
    add("Price history", function() M:JumpTo({ item = id }) end)
    local drops = (r and r.sources) or (self.DropIndex and (self:DropIndex() or {})[id])
    local seen = {}
    for _, s in ipairs(drops or {}) do
        if not seen[s.dungeon] and #items < 9 then
            seen[s.dungeon] = true
            add("Show " .. s.dungeon .. " on the map", function() M:ShowDrop(s) end)
        end
    end
    add("Who sells it", function() M:Sellers(id) end)
    if r and r.craft and r.rid then add("Show the recipe", function() M:FocusRecipe(r.rid, true) end) end
    ns.Menu:Open(anchor, items)
end

-- a plain click: search the auction house while it is open; otherwise the dungeon for a drop, else the price history
function M:OpenItem(anchor, id, r)
    if not id then return end
    if r and r.sellRow then return self:OpenSell(id, r) end
    if r and r.fight and r.sources then self:ShowDrop(r.sources[1]) return end      -- a farm row: take me there
    if self:AHOpen() and (self:BuyPage(id, r) or self:SearchAH(id)) then return end
    if r and r.sources then self:ShowDrop(r.sources[1]) return end
    self:JumpTo({ item = id })
end
