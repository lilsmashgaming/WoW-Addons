-- Ledger insight: what the scans add up to, learned item by item.
--   * every scan is compared with what Ledger already knew about each item: a usual price and a usual swing are kept per item
--     and updated on every scan (a running average that shrugs off one-off spikes), so "cheap" and "expensive" mean cheap or
--     expensive FOR THAT ITEM, not a fixed percentage;
--   * four views read from that: Vendor beats AH, Deals to buy, Selling high, Moved since last scan.
-- Everything comes from data already on this PC (your own scans and the game's item info). Nothing is looked up online.
local ADDON, ns = ...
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
        if self.view == "vendor" and self.PaintDeals then self:PaintDeals() end
    end
end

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
-- The Deals page
---------------------------------------------------------------------
local VIEWS = {
    { "vendor", "Vendor beats AH" },
    { "deals", "Deals to buy" },
    { "high", "Selling high" },
    { "moved", "Moved" },
}
local COLS = { { 12, 240 }, { 258, 92, "RIGHT" }, { 356, 92, "RIGHT" }, { 454, 96, "RIGHT" }, { 560, 202 } }
local HEADS = {
    vendor = { "Item", "AH lowest", "Vendor pays", "Gain each", "What to do" },
    deals = { "Item", "Now", "Usual", "Profit each", "Why it is cheap" },
    high = { "Item", "Now", "Usual", "Above usual", "You hold" },
    moved = { "Item", "Now", "Last scan", "Change", "Usually" },
}
local BLURB = {
    vendor = "Items a vendor pays more for than the auction house asks. \"Buy\" means buy it from the auction house and sell it to any vendor; \"Vendor\" means you own it and a vendor pays more than listing it would net.",
    deals = "Items listed far below THEIR OWN usual price, judged from every scan Ledger has of that item. Profit is what you would net selling at the usual price after the auction cut.",
    high = "Items priced well above their own usual price right now: a good moment to sell the ones you hold, and a reason to wait before buying.",
    moved = "The biggest price changes between your last two scans, with the item's usual price for comparison.",
}
local NEED = {
    deals = "Deals need at least %d scans of an item to know what is usual for it. Scan the auction house a few times over a few days.",
    high = "Selling high needs at least %d scans of an item to know what is usual for it. Scan the auction house a few times over a few days.",
    moved = "Needs two scans to compare. Scan the auction house again later.",
    vendor = "Scan the auction house once, then keep this page open: Ledger asks the game for each item's vendor price a few at a time.",
}

function M:BuildDealsPage(pg, h)
    local W = ns.Widgets
    h.head(pg, W, "Deals", -46)
    self.view = self.view or "vendor"
    pg.btns = {}
    local x = 12
    for _, v in ipairs(VIEWS) do
        local key = v[1]
        local b = W.Button(pg, v[2], 140, function() M.view = key; M:PaintDeals() end)
        b:SetHeight(22)
        b:SetPoint("TOPLEFT", pg, "TOPLEFT", x, -68)
        pg.btns[key] = b
        x = x + 146
    end
    pg.sub = h.text(pg, W, 12, -96, 750, { 0.65, 0.65, 0.7 })
    pg.sub:SetHeight(30)
    pg.sub:SetJustifyV("TOP")
    pg.head = h.grid(pg, W, -130, 1, COLS, 16)
    pg.grid = h.grid(pg, W, -148, 14, COLS, 18)
    pg.msg = h.text(pg, W, 12, -160, 750, { 0.75, 0.75, 0.8 })
    pg.msg:SetHeight(80)
    pg.msg:SetJustifyV("TOP")
    pg.foot = h.text(pg, W, 12, -410, 750, { 0.6, 0.6, 0.66 })
    pg.foot:ClearAllPoints()
    pg.foot:SetPoint("BOTTOMLEFT", pg, "BOTTOMLEFT", 12, 50)
    pg.foot:SetHeight(28)
    pg.foot:SetJustifyV("BOTTOM")
    pg.ids = {}
    for i = 1, #pg.grid.rows do
        local b = CreateFrame("Button", nil, pg)
        b:SetPoint("TOPLEFT", pg, "TOPLEFT", 8, -148 - (i - 1) * 18 + 2)
        b:SetSize(758, 18)
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b:SetScript("OnEnter", function(self) if pg.ids[i] then self.hl:SetColorTexture(1, 1, 1, 0.08) end end)
        b:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0) end)
        b:SetScript("OnClick", function() if pg.ids[i] then M:JumpTo({ item = pg.ids[i] }) end end)
        pg.grid.rows[i].btn = b
    end
end

local GREEN, RED, GREY = "|cff73d98c", "|cffe0705a", "|cff9a9aa6"
local function pct(v) return ("%+.0f%%"):format(v * 100) end

function M:PaintDeals()
    local P = self.panel
    local pg = P and P.pages and P.pages.deals
    if not pg then return end
    local view = self.view or "vendor"
    for k, b in pairs(pg.btns) do b:SetActive(k == view) end
    local hd = HEADS[view]
    pg.head:Set(1, GREY .. hd[1] .. "|r", GREY .. hd[2] .. "|r", GREY .. hd[3] .. "|r", GREY .. hd[4] .. "|r", GREY .. hd[5] .. "|r")
    pg.sub:SetText(BLURB[view])
    pg.grid:Clear()
    pg.ids = {}
    local rows = self:Insight(view)
    local p = self:Prices()
    local name = function(id) return self:ItemName(id) or ("item " .. id) end
    local foot = {}
    local scans = select(1, self:ScanStats())
    if not (p and p.time and p.time > 0) then
        pg.msg:SetText("No auction scan saved yet. Open the auction house and scan once.")
        pg.foot:SetText("")
        return
    end
    if view == "vendor" then
        local known, total = self:SellProgress()
        if known < total then
            if not self.sellFrame then self:StartSellLoad() end
            foot[#foot + 1] = ("Vendor prices known for %d of %d priced items; Ledger keeps asking the game while this page is open."):format(known, total)
        else
            foot[#foot + 1] = ("Vendor prices known for all %d priced items."):format(total)
        end
    else
        foot[#foot + 1] = self:CompareLine() or ""
    end
    if #rows == 0 then
        local msg
        if view == "deals" or view == "high" then
            msg = (scans < MIN_SCANS) and NEED[view]:format(MIN_SCANS) or (view == "deals" and "Nothing is listed far below its own usual price right now." or "Nothing is priced far above its own usual price right now.")
        elseif view == "moved" then
            msg = (scans < 2) and NEED.moved or "No item moved by 10% or more since the scan before."
        else
            local known = self:SellProgress()
            msg = known == 0 and NEED.vendor or "No vendor pays more than the auction house asks right now."
        end
        pg.msg:SetText(msg)
    else
        pg.msg:SetText("")
    end
    local cap = #pg.grid.rows
    for i = 1, min(#rows, cap) do
        local r = rows[i]
        pg.ids[i] = r.id
        local nm = name(r.id)
        if view == "vendor" then
            local note
            if r.kind == "buy" then
                note = GREEN .. "Buy, sell to vendor|r" .. (r.qty > 0 and (GREY .. " (" .. r.qty .. " listed)|r") or "")
            else
                note = "|cffe8b34fVendor your " .. r.held .. "|r"
            end
            pg.grid:Set(i, nm, money(r.ah), money(r.vendor), GREEN .. money(r.gain) .. "|r", note)
        elseif view == "deals" then
            pg.grid:Set(i, nm, money(r.now), money(r.usual), GREEN .. money(r.profit) .. "|r",
                ("%s%d%% below usual|r%s (%d scans)"):format(GREEN, floor(r.off * 100 + 0.5), GREY, r.n))
        elseif view == "high" then
            pg.grid:Set(i, nm, money(r.now), money(r.usual), "|cffe8b34f" .. pct(r.over) .. "|r",
                r.held > 0 and ("|cffe8b34fYou hold " .. r.held .. "|r") or (GREY .. "none in bags|r"))
        else
            pg.grid:Set(i, nm, money(r.now), money(r.before), (r.pct > 0 and RED or GREEN) .. pct(r.pct) .. "|r",
                GREY .. "usual " .. money(r.usual) .. "|r")
        end
    end
    if #rows > cap then foot[#foot + 1] = ("Showing the best %d of %d."):format(cap, #rows) end
    pg.foot:SetText(table.concat(foot, "  "))
end
