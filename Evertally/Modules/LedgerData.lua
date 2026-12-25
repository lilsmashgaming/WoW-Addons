-- Ledger data: what the player's own activity teaches Evertally, plus the maths that turns it into suggestions.
--   * mailbox: auction sale / expired / won invoices (read only, when the mailbox is opened)
--   * vendors: what you sold and bought, and what each vendor charges (read passively while a vendor window is open)
--   * recipes: only the recipes YOUR character has learned, read when you open a profession window
--   * analysis: profit ranges with a confidence label. Nothing here is a promise; every figure is an estimate and
--     says how much data stands behind it. Nothing is ever clicked, bought, sold or sent for you.
-- Every game call is wrapped (pcall), because the exact shape of the Forever API is checked in game, not assumed.
local ADDON, ns = ...
local M = ns.Auction
if not M then return end
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local function now() return (time and time()) or 0 end
local function num(v) return type(v) == "number" and v or nil end

M.raw = M.raw or {}            -- first raw samples of each API, for the Ledger report (so shapes can be confirmed)

local EVENTS = {
    "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED",
    "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "OWNED_AUCTIONS_UPDATED",
    "AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED",
}

---------------------------------------------------------------------
-- storage (saved per faction; recipes per character)
---------------------------------------------------------------------
local SALES_MAX = 2000

-- this faction's ledger store (sales, vendor prices, recipes), created on first use
function M:Store()
    local d = self.db
    if not d then return nil end
    if not self.mergedStrays then self:MergeStrays() end
    -- Blizzard can change vendor prices in a hotfix (7 Dec 2026), so saved ones are dropped and read again
    if (d.sellReset or 0) < 1 then
        d.sellReset = 1
        for _, led in pairs(d.ledger or {}) do led.sellp = nil end
        for _, pr in pairs(d.prices or {}) do pr.sells = nil end
    end
    local k = self:Key()
    d.ledger = d.ledger or {}
    local s = d.ledger[k]
    if not s then s = { sales = {}, vendorBuy = {}, vendorSell = {}, mailSeen = {}, cut = nil, cutN = 0 }; d.ledger[k] = s end
    s.sales = s.sales or {}; s.vendorBuy = s.vendorBuy or {}; s.mailSeen = s.mailSeen or {}
    if not s.fixExp1 then
        -- before 0.29.1 the count of an expired or cancelled auction was read from the wrong field (the item's icon
        -- number, like 132799). The real count is in the mail subject: "Auction expired: Blackmouth Oil (6)".
        s.fixExp1 = true
        for _, r in ipairs(s.sales) do
            if (r.kind == "expired" or r.kind == "cancelled") and (r.n or 1) > 1000 then
                r.n = tonumber(type(r.name) == "string" and r.name:match("%((%d+)%)%s*$")) or 1
            end
        end
    end
    return s
end

function M:CharKey()
    if not self.mergedStrays then self:MergeStrays() end
    local n = (UnitName and UnitName("player")) or "?"
    return n .. "-" .. self:Key()
end

function M:AddSale(rec)
    local s = self:Store()
    if not s then return end
    rec.t = rec.t or now()
    s.sales[#s.sales + 1] = rec
    while #s.sales > SALES_MAX do table.remove(s.sales, 1) end
end

-- item id from a name, using the names Ledger already learned
function M:IdByName(name)
    local p = self:Prices()
    if not p or not p.names or not name then return nil end
    self.nameToId = self.nameToId or {}
    local c = self.nameToId
    if c._n ~= p.names then
        c = { _n = p.names }; self.nameToId = c
        for id, nm in pairs(p.names) do if type(nm) == "string" then c[nm:lower()] = id end end
    end
    return c[name:lower()]
end

---------------------------------------------------------------------
-- mailbox: auction invoices
--   Auction house mail carries an invoice. We read it, never take or delete anything.
--   Return layout (Retail-style, confirmed in game through the report): invoiceType, itemName, playerName, bid,
--   buyout, deposit, consignment, moneyDelay, etaHour, etaMin, count
---------------------------------------------------------------------
function M:ReadMail()
    if not (GetInboxNumItems and GetInboxInvoiceInfo) then return end
    local s = self:Store()
    if not s then return end
    local okN, n = pcall(GetInboxNumItems)
    if not okN or type(n) ~= "number" then return end
    local added = 0
    for i = 1, n do
        local ok, itype, iname, who, bid, buyout, deposit, consign, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
        if ok and type(itype) == "string" then
            if not self.raw.mail then
                self.raw.mail = ("invoiceType=%s item=%s other=%s bid=%s buyout=%s deposit=%s fee=%s count=%s"):format(
                    tostring(itype), tostring(iname), tostring(who), tostring(bid), tostring(buyout), tostring(deposit), tostring(consign), tostring(count))
            end
            local _, _, sender, subject, money, _, daysLeft = nil, nil, nil, nil, nil, nil, nil
            local okH, _, _, snd, sub, mon, _, dl = pcall(GetInboxHeaderInfo, i)
            if okH then sender, subject, money, daysLeft = snd, sub, mon, dl end
            local key = table.concat({ itype, tostring(iname), tostring(bid), tostring(count), tostring(sender),
                floor((now() + (num(daysLeft) or 0) * 86400) / 900) }, "|")
            if not s.mailSeen[key] then
                s.mailSeen[key] = now()
                added = added + 1
                local c = num(count) or 1
                bid, consign, deposit = num(bid) or 0, num(consign) or 0, num(deposit) or 0
                if itype == "seller" then
                    self:AddSale({ id = self:IdByName(iname), name = iname, n = c, gross = bid, fee = consign, net = bid - consign, kind = "ah" })
                    -- learn the real auction cut (fee / price) as a running average
                    if bid > 0 and consign > 0 then
                        local r = consign / bid
                        if r > 0.01 and r < 0.3 then
                            s.cut = ((s.cut or r) * min(s.cutN or 0, 30) + r) / (min(s.cutN or 0, 30) + 1)
                            s.cutN = (s.cutN or 0) + 1
                        end
                    end
                elseif itype == "seller_temp_invoice" then
                    -- payment is still pending; nothing to record yet
                elseif itype == "buyer" then
                    self:AddSale({ id = self:IdByName(iname), name = iname, n = c, gross = bid, net = -bid, kind = "bought" })
                end
            end
        else
            -- not an invoice: expired and cancelled auction mail has no invoice, so the subject tells them apart
            local okH, _, _, snd, sub, _, _, dl = pcall(GetInboxHeaderInfo, i)
            local low = okH and type(sub) == "string" and sub:lower() or ""
            local kind = (low:find("cancel") and "cancelled") or (low:find("expired") and "expired") or nil
            if kind then
                local link = GetInboxItemLink and select(2, pcall(GetInboxItemLink, i, 1))
                local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
                -- GetInboxItem returns name, itemID, texture, count, ... (pcall adds "ok" first, so the count is the 5th value)
                local cnt = tonumber(type(sub) == "string" and sub:match("%((%d+)%)%s*$"))
                if not cnt and GetInboxItem then cnt = num(select(5, pcall(GetInboxItem, i, 1))) end
                if cnt and cnt > 1000 then cnt = nil end
                -- one key per mail (item, stack size, sender, days left), so two stacks of one item are both counted
                local key = kind .. "|" .. sub .. "|" .. tostring(id) .. "|" .. tostring(cnt) .. "|" .. tostring(snd) .. "|" .. floor((now() + (num(dl) or 0) * 86400) / 900)
                if not s.mailSeen[key] then
                    s.mailSeen[key] = now()
                    local rec = { id = id, name = sub, n = num(cnt) or 1, net = 0, kind = kind }
                    if kind == "expired" and id then
                        -- what you last listed it for, against the cheapest on the market: an expiry while undercut is a
                        -- price problem, not a sign that nobody buys it
                        local unit, last
                        for _, e in pairs(s.seen or {}) do
                            if e.id == id and e.unit and not e.sold and (e.last or 0) > (last or 0) then unit, last = e.unit, e.last end
                        end
                        local lo = self.GetPrice and self:GetPrice(id)
                        if unit and lo and lo > 0 then rec.unit, rec.mkt, rec.undercut = unit, lo, (lo < unit - 0.5) end
                    end
                    self:AddSale(rec)
                    added = added + 1
                end
            end
        end
    end
    -- forget mail keys after 40 days (mail itself is gone by then)
    local cut = now() - 40 * 86400
    for k, t in pairs(s.mailSeen) do if t < cut then s.mailSeen[k] = nil end end
    return added
end

---------------------------------------------------------------------
-- vendors: passive bag + money watching while a vendor window is open
---------------------------------------------------------------------
function M:BagCounts()
    local out = {}
    local C = _G.C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
    for bag = 0, 5 do
        local okS, slots = pcall(C.GetContainerNumSlots, bag)
        if okS and type(slots) == "number" then
            for slot = 1, slots do
                local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
                if ok and type(info) == "table" and info.itemID then
                    out[info.itemID] = (out[info.itemID] or 0) + (info.stackCount or 1)
                end
            end
        end
    end
    return out
end

function M:SellPrice(id)
    local C = _G.C_Item
    local ok, a, b, c, d, e, f, g, h, i, j, sp = pcall(C and C.GetItemInfo or GetItemInfo, id)
    return ok and num(sp) or nil
end

function M:VendorSnapshot()
    self.vend = { bags = self:BagCounts(), money = (GetMoney and GetMoney()) or 0, at = now() }
end

-- what a vendor visit changed in your bags, to learn vendor buy prices
function M:VendorDiff()
    local v = self.vend
    if not (v and self.vendorOpen) then return end
    local bags, money = self:BagCounts(), (GetMoney and GetMoney()) or 0
    local dm = money - v.money
    local gone, came = {}, {}
    for id, n in pairs(v.bags) do
        local nn = bags[id] or 0
        if nn < n then gone[id] = n - nn end
    end
    for id, n in pairs(bags) do
        local o = v.bags[id] or 0
        if n > o then came[id] = n - o end
    end
    local s = self:Store()
    if s and dm > 0 and next(gone) then
        -- sold to the vendor: split the money by each item's list sell price
        local total = 0
        for id, n in pairs(gone) do total = total + (self:SellPrice(id) or 0) * n end
        for id, n in pairs(gone) do
            local sp = (self:SellPrice(id) or 0) * n
            local share = total > 0 and floor(dm * sp / total + 0.5) or floor(dm / max(1, #{ next(gone) }))
            self:AddSale({ id = id, n = n, gross = share, net = share, kind = "vendor" })
        end
    elseif s and dm < 0 and next(came) then
        -- bought from the vendor: learn what it charges
        local items = 0
        for _ in pairs(came) do items = items + 1 end
        if items == 1 then
            local id, n = next(came)
            s.vendorBuy[id] = { price = floor(-dm / n + 0.5), time = now() }
        end
    end
    v.bags, v.money = bags, money
end

-- what the open vendor sells (stock and price), when the client lets us read it
function M:ReadMerchant()
    if not (GetMerchantNumItems and GetMerchantItemLink) then return end
    local s = self:Store()
    if not s then return end
    local okN, n = pcall(GetMerchantNumItems)
    if not okN or type(n) ~= "number" then return end
    local MF = _G.C_MerchantFrame
    for i = 1, n do
        local okL, link = pcall(GetMerchantItemLink, i)
        local id = okL and type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then
            local price, stack
            if MF and MF.GetItemInfo then
                local ok, info = pcall(MF.GetItemInfo, i)
                if ok and type(info) == "table" then
                    price, stack = num(info.price), num(info.stackCount) or 1
                    if not self.raw.merchant then
                        local parts = {}
                        for k, v in pairs(info) do parts[#parts + 1] = k .. "=" .. tostring(v) end
                        table.sort(parts)
                        self.raw.merchant = table.concat(parts, " ")
                    end
                end
            end
            if price and price > 0 and stack and stack > 0 then
                -- skip items that cost tokens/currency (extended cost) because they have no gold price to compare
                local ext = GetMerchantItemCostInfo and select(2, pcall(GetMerchantItemCostInfo, i))
                if not (type(ext) == "number" and ext > 0) then
                    s.vendorBuy[id] = { price = floor(price / stack + 0.5), time = now() }
                end
            end
        end
    end
end

---------------------------------------------------------------------
-- recipes: only what this character has learned, read when a profession window opens
---------------------------------------------------------------------
function M:ReadRecipes()
    local T = _G.C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeSchematic) then return end
    local okP, prof = pcall(T.GetBaseProfessionInfo)
    local pname = okP and type(prof) == "table" and (prof.professionName or prof.parentProfessionName)
    if not pname then return end
    local okI, ids = pcall(T.GetAllRecipeIDs)
    if not okI or type(ids) ~= "table" then return end
    local d = self.db
    d.recipes = d.recipes or {}
    local ck = self:CharKey()
    d.recipes[ck] = d.recipes[ck] or {}
    local out, count = {}, 0
    for _, rid in ipairs(ids) do
        local ok, info = pcall(T.GetRecipeInfo, rid)
        if ok and type(info) == "table" and info.learned then
            local okS, sch = pcall(T.GetRecipeSchematic, rid, false)
            if okS and type(sch) == "table" then
                if not self.raw.recipe then
                    local parts = {}
                    for k, v in pairs(sch) do parts[#parts + 1] = k .. "=" .. tostring(v) end
                    table.sort(parts)
                    self.raw.recipe = table.concat(parts, " ")
                end
                local reag = {}
                for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                    local r1 = slot.reagents and slot.reagents[1]
                    if r1 and r1.itemID and (slot.quantityRequired or 0) > 0 then
                        reag[#reag + 1] = { r1.itemID, slot.quantityRequired }
                    end
                end
                if #reag > 0 then
                    out[rid] = { name = info.name or sch.name, out = num(sch.outputItemID), qmin = num(sch.quantityMin) or 1,
                        qmax = num(sch.quantityMax) or num(sch.quantityMin) or 1, reag = reag }
                    count = count + 1
                end
            end
        end
    end
    d.recipes[ck][pname] = { time = now(), count = count, list = out, skillLine = num(prof.professionID) }
    self.recipeRead = { prof = pname, count = count, at = now() }
    self.recipeIdx = nil
end

function M:MyRecipes()
    local d = self.db
    local r = d and d.recipes and d.recipes[self:CharKey()]
    return r or {}
end

---------------------------------------------------------------------
-- events
---------------------------------------------------------------------
local frame
-- start the collectors: mail, vendor, skills and bag changes
function M:StartCollectors()
    if _G.C_Timer and C_Timer.After then C_Timer.After(5, function() if M.SaveSkills then pcall(M.SaveSkills, M) end end) end
    if frame then return end
    frame = CreateFrame("Frame")
    self.collectEvents = {}
    frame:SetScript("OnEvent", function(_, event, arg1)
        M.seen[event] = (M.seen[event] or 0) + 1
        local ok, err = pcall(function()
            if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" then
                M:ReadMail()
            elseif event == "MERCHANT_SHOW" then
                M.vendorOpen = true
                M:VendorSnapshot(); M:ReadMerchant()
            elseif event == "MERCHANT_UPDATE" then
                if M.vendorOpen then M:ReadMerchant() end
            elseif event == "MERCHANT_CLOSED" then
                M:VendorDiff(); M.vendorOpen = false
            elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_MONEY" then
                if M.vendorOpen then M:VendorDiff() end
            elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
                M:ReadRecipes()
                if M.OpenPending then M:OpenPending() end
            elseif event == "OWNED_AUCTIONS_UPDATED" then
                if M.ReadOwned then M:ReadOwned() end
            elseif event == "AUCTION_CANCELED" then
                if M.OnCancelled then M:OnCancelled(arg1) end
            elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
                if M.ReadOwned then M:ReadOwned() end
            end
        end)
        if not ok then M.collectErr = tostring(err) end
        if M.PaintPanel and M.panel and M.panel:IsShown() and M.LedgerRefresh then M:LedgerRefresh() end
    end)
    for _, e in ipairs(EVENTS) do
        if pcall(frame.RegisterEvent, frame, e) then self.collectEvents[#self.collectEvents + 1] = e end
    end
end

function M:StopCollectors()
    if frame then frame:UnregisterAllEvents(); frame = nil end
end

---------------------------------------------------------------------
-- analysis
---------------------------------------------------------------------
local DEFAULT_CUT = 0.05          -- faction auction house; the neutral one takes 15%. Replaced by the learned cut.

function M:Cut()
    local s = self:Store()
    if s and s.cut and (s.cutN or 0) >= 3 then return s.cut, true end
    return DEFAULT_CUT, false
end

-- how trustworthy the market numbers are right now: "high" / "medium" / "low", with a reason
function M:Confidence()
    local p = self:Prices()
    if not p or not p.time or p.time == 0 then return "low", "no scan yet" end
    local age = (now() - p.time) / 3600
    local scans = p.scans or 1
    if age > 72 then return "low", ("last scan %.0f days ago"):format(age / 24) end
    if scans < 3 then return "low", ("only %d scan%s so far"):format(scans, scans == 1 and "" or "s") end
    if age > 24 or scans < 8 then return "medium", ("%d scans, last one %.0f h ago"):format(scans, age) end
    return "high", ("%d scans, last one %.0f h ago"):format(scans, age)
end

-- price you can reasonably expect for one item on the auction house (typical price), and the lowest, from the last scan
-- the price used for every cost and profit: the cheapest listing right now. Materials cost what the cheapest ones
-- cost to buy, and a result sells for what it must compete with. "Typical" is only shown for reference.
-- Returns price, lowest, quantity, typical.
function M:Market(id)
    local lo, typ, qty = self:GetPrice(id)
    return lo or typ, lo, qty, typ
end

-- price range seen over the last `days` days of history: min, max, points
function M:Range(id, days)
    local hs = self:History(id)
    local lo, hi, n = nil, nil, 0
    for _, e in ipairs(hs) do
        if e[1] <= days * 24 and e[2] and e[2] > 0 then
            lo = lo and min(lo, e[2]) or e[2]; hi = hi and max(hi, e[2]) or e[2]; n = n + 1
        end
    end
    return lo, hi, n
end

-- how many of an item leave the market per day, judged ONLY from supply falling between scans.
-- It is an upper bound: expired and cancelled listings also reduce supply. Returns perDay, points used.
function M:Drain(id)
    local hs = self:History(id)
    local n = #hs
    if n < 3 then return nil, n end
    local total, hours = 0, 0
    for i = 2, n do
        local dt = hs[i - 1][1] - hs[i][1]
        local dq = (hs[i - 1][3] or 0) - (hs[i][3] or 0)
        if dt > 0 and dt <= 48 and dq > 0 then total = total + dq; hours = hours + dt
        elseif dt > 0 and dt <= 48 then hours = hours + dt end
    end
    if hours < 12 then return nil, n end
    return total / hours * 24, n
end

-- your own record for an item: how many you sold, how many expired unsold, and how long sold ones took (hours, median)
-- your own results for an item over the last OWN_DAYS: items sold, items expired (split by why), items cancelled
local OWN_DAYS = 30
-- your own sales of an item: how many, average price, last sale
function M:OwnStats(id)
    local s = self:Store()
    local o = { sold = 0, expired = 0, expCut = 0, expFair = 0, expUnknown = 0, cancelled = 0, sales = 0 }
    if not s or not id then return o end
    local cut = now() - OWN_DAYS * 86400
    for _, r in ipairs(s.sales) do
        if r.id == id and (r.t or 0) >= cut then
            local n = r.n or 1
            if n > 1000 then n = 1 end
            if r.kind == "ah" then o.sold = o.sold + n; o.sales = o.sales + 1
            elseif r.kind == "expired" then
                o.expired = o.expired + n
                if r.undercut == true then o.expCut = o.expCut + n
                elseif r.undercut == false then o.expFair = o.expFair + n
                else o.expUnknown = o.expUnknown + n end
            elseif r.kind == "cancelled" then o.cancelled = o.cancelled + n end
        end
    end
    return o
end

-- How well does an item sell? A grade (good / moderate / bad / unknown) with the evidence behind it.
--   1. Your own results come first, when there are enough of them (last 30 days): items sold against items that
--      expired at a fair price. Expiring while someone listed it cheaper is a price problem, so it does not count
--      against the item. Expiries from before this was tracked count half.
--   2. Otherwise the market: how much of the supply leaves the auction house per day (only drops where the cheapest
--      price did not fall, so mass cancels and expiries count less). Server-wide, an estimate: an addon cannot see buyers.
-- Returns { grade, basis ("you" / "market"), kind (older callers: steady / burst / spike / slow / unknown), label, ... }
local DEMAND_DAYS, SPIKE = 14, 0.35
local GRADE_LABEL = { good = "Good", moderate = "Moderate", bad = "Bad", unknown = "Unknown" }
-- how an item sells: steady, spiky or slow, from how its supply moves between scans
function M:Demand(id)
    local out = { grade = "unknown", kind = "unknown" }
    local o = self:OwnStats(id)
    out.own = o
    out.sold, out.expired = o.sold, o.expired          -- older callers

    -- market evidence from scan history
    local hs = self:History(id)
    local pts = {}
    for _, e in ipairs(hs) do if e[1] <= DEMAND_DAYS * 24 and e[2] and e[2] > 0 then pts[#pts + 1] = e end end
    if #pts >= 3 then
        local hours, buyDrop, buyN, biggest, usable, supplySum, supplyN = 0, 0, 0, 0, 0, 0, 0
        for i = 2, #pts do
            local dt = pts[i - 1][1] - pts[i][1]
            if dt > 0 and dt <= 72 then
                usable = usable + 1
                hours = hours + dt
                local q0, q1 = pts[i - 1][3] or 0, pts[i][3] or 0
                supplySum, supplyN = supplySum + q0, supplyN + 1
                local dq = q0 - q1
                if dq > 0 and pts[i][2] >= pts[i - 1][2] * 0.98 then
                    buyDrop = buyDrop + dq; buyN = buyN + 1
                    if dq > biggest then biggest = dq end
                end
            end
        end
        if hours >= 12 and usable >= 2 then
            local supply = supplyN > 0 and supplySum / supplyN or 0
            out.marketPerDay = buyDrop / hours * 24
            out.supply = supply
            out.turnover = supply > 0 and out.marketPerDay / supply or 0
            out.burst = (buyN < 2 or biggest >= buyDrop * 0.7) and buyDrop > 0
        end
        if #pts >= 4 then
            local ps = {}
            for _, e in ipairs(pts) do ps[#ps + 1] = e[2] end
            table.sort(ps)
            local med = ps[floor((#ps + 1) / 2)]
            out.usual = med
            local cur = pts[#pts][2]
            if med > 0 and cur >= med * (1 + SPIKE) then out.spike = cur / med - 1 end
        end
    end

    -- grade: your own results when there are enough, otherwise the market
    local fair = o.expFair + o.expUnknown * 0.5
    if o.sales >= 1 and (o.sold + fair) >= 5 then
        out.basis = "you"
        out.sellThrough = o.sold / (o.sold + fair)
        out.grade = (out.sellThrough >= 0.6 and "good") or (out.sellThrough >= 0.3 and "moderate") or "bad"
    elseif out.turnover then
        out.basis = "market"
        local t = out.turnover
        out.grade = (t >= 0.10 and "good") or (t >= 0.03 and "moderate") or "bad"
        if out.burst and out.grade == "good" then out.grade = "moderate" end
    end
    -- a price far above usual with nothing proving it sells: do not call it good
    if out.spike and out.grade == "good" and out.basis == "market" then out.grade = "moderate" end
    out.underPriced = o.expCut > 0 and o.expCut >= fair     -- most expiries were undercuts: lower the price, not the item

    -- older fields
    out.label = GRADE_LABEL[out.grade]
    out.kind = (out.spike and out.grade ~= "good" and "spike") or (out.grade == "good" and "steady") or (out.grade == "bad" and "slow")
        or (out.grade == "moderate" and (out.burst and "burst" or "unclear")) or "unknown"
    out.perDay = out.marketPerDay
    out.why = (out.basis == "you" and ("You sold %d of %d at a fair price in 30 days."):format(o.sold, floor(o.sold + fair + 0.5)))
        or (out.basis == "market" and ("About %.0f a day leave the auction house (whole server, an estimate)."):format(out.marketPerDay or 0))
        or "Not enough scans or sales yet."
    return out
end

-- price of one reagent: the cheaper of what a vendor charges and the auction price. Returns price, source
function M:ReagentCost(id, preferAh)
    local s = self:Store()
    local vb = s and s.vendorBuy[id]
    local ah = self:Market(id)
    if preferAh and ah then return ah, "auction" end          -- auction price wherever the item is listed; vendor price only for what is not
    if vb and vb.price and (not ah or vb.price <= ah) then return vb.price, "vendor" end
    if ah then return ah, "auction" end
    return nil
end

-- one recipe -> profit estimate (all numbers are for ONE craft)
function M:CraftEstimate(rid, rec, preferAh)
    local outId = rec.out
    if not outId then return nil, "no result item" end
    local price, lo = self:Market(outId)
    if not price then return nil, "no auction price for the result" end
    local cost, missing, srcAh = 0, 0, 0
    for _, r in ipairs(rec.reag) do
        local c, src = self:ReagentCost(r[1], preferAh)
        if c then
            cost = cost + c * r[2]
            if src == "auction" then srcAh = srcAh + 1 end
        else
            missing = missing + 1
        end
    end
    if missing > 0 then return nil, ("%d material price%s unknown"):format(missing, missing == 1 and "" or "s") end
    local cut = self:Cut()
    local q = ((rec.qmin or 1) + (rec.qmax or 1)) / 2
    local dm = self:Demand(outId)
    local spiked = dm.kind == "spike" and dm.usual and dm.usual < price
    local nowPrice = price
    if spiked then price = dm.usual end                       -- do not recommend a craft on a price jump nothing supports
    local revenue = price * q * (1 - cut)
    local profit = revenue - cost
    -- range: price can move to anything it was in the last 2 weeks
    local rlo, rhi, rn = self:Range(outId, 14)
    local pLo, pHi = profit, profit
    if rn >= 3 then
        pLo = rlo * q * (1 - cut) - cost
        pHi = rhi * q * (1 - cut) - cost
    end
    local drain = self:Drain(outId)
    if spiked then pHi = max(pHi, nowPrice * q * (1 - cut) - cost) end
    return {
        id = rid, name = rec.name, out = outId, qty = q, cost = cost, revenue = revenue, profit = profit,
        low = min(pLo, profit), high = max(pHi, profit), points = rn, drain = drain, demand = dm, spiked = spiked, ahPrice = nowPrice, ahMats = srcAh,
        margin = cost > 0 and profit / cost or nil,
    }
end

-- every learned recipe of the player's own professions, best profit first (only recipes with enough data)
function M:CraftingTable()
    local rows, skipped = {}, 0
    for prof, data in pairs(self:MyRecipes()) do
        for rid, rec in pairs(data.list or {}) do
            local e, why = self:CraftEstimate(rid, rec)
            if e then e.prof = prof; rows[#rows + 1] = e else skipped = skipped + 1 end
        end
    end
    table.sort(rows, function(a, b) return a.profit > b.profit end)
    return rows, skipped
end

-- vendor-to-auction flips: buy from a vendor, sell on the auction house, after the cut
function M:Flips()
    local s = self:Store()
    local rows = {}
    if not s then return rows end
    local cut = self:Cut()
    for id, vb in pairs(s.vendorBuy) do
        local price = self:Market(id)
        if price and vb.price and vb.price > 0 then
            local net = price * (1 - cut) - vb.price
            if net > 0 and net / vb.price > 0.15 then
                rows[#rows + 1] = { id = id, buy = vb.price, sell = price, profit = net, margin = net / vb.price, drain = self:Drain(id) }
            end
        end
    end
    table.sort(rows, function(a, b) return a.profit > b.profit end)
    return rows
end

-- your own sales, per item: count, average net, last sale
function M:SalesSummary()
    local s = self:Store()
    local per, total, n = {}, 0, 0
    for _, r in ipairs(s and s.sales or {}) do
        if r.kind == "ah" or r.kind == "vendor" then
            local k = r.id or r.name or "?"
            local e = per[k]
            if not e then e = { id = r.id, name = r.name, count = 0, net = 0, last = 0, ah = 0, vendor = 0 }; per[k] = e end
            e.count = e.count + (r.n or 1); e.net = e.net + (r.net or 0); e.last = max(e.last, r.t or 0)
            e[r.kind] = e[r.kind] + (r.n or 1)
            total = total + (r.net or 0); n = n + 1
        end
    end
    local list = {}
    for _, e in pairs(per) do list[#list + 1] = e end
    table.sort(list, function(a, b) return a.net > b.net end)
    return list, total, n
end

-- plain-language suggestions, each with a confidence word and what it rests on. Never certain, never unlabeled.
function M:Suggestions()
    local out = {}
    local conf, why = self:Confidence()
    local rows = self:CraftingTable()
    local function gold(c) return ns.Format and ns.Format.Money and ns.Format.Money(c) or tostring(c) end
    local function nm(id, fallback) return (self.ItemName and self:ItemName(id)) or fallback or ("item " .. tostring(id)) end
    local shown = 0
    for _, r in ipairs(rows) do
        if r.profit > 0 and shown < 3 then
            shown = shown + 1
            local risk = r.points >= 3 and ("Prices moved enough over 2 weeks that profit could range from %s to %s."):format(gold(r.low), gold(r.high))
                or "Not enough price history yet to say how much this could swing."
            local dm = r.demand
            local speed = "Selling: " .. ((self.SpeedWord and (self:SpeedWord(dm))) or dm.label or "Unknown") .. "."
            out[#out + 1] = {
                kind = "craft", rid = r.id, conf = conf, rank = r.profit,
                title = (r.name or nm(r.out)),
                body = ("Crafting cost: %s\nProfit: |cff73d98c+%s|r per craft (after the auction cut)"):format(gold(r.cost), gold(r.profit)),
                more = risk .. " " .. speed,
            }
        end
    end
    local flips = self:Flips()
    for i = 1, min(2, #flips) do
        local f = flips[i]
        out[#out + 1] = { kind = "flip", item = f.id, conf = conf, rank = f.profit,
            title = ("Vendor to auction: %s"):format(nm(f.id)),
            body = ("Vendors sell it for %s and the auction house lists it near %s: about %s after the cut. Check stock and demand first."):format(gold(f.buy), gold(f.sell), gold(f.profit)) }
    end
    -- raw materials worth more sold than crafted
    for _, r in ipairs(rows) do
        if r.profit < 0 and r.ahMats > 0 and shown < 6 then
            shown = shown + 1
            out[#out + 1] = { kind = "sellraw", rid = r.id, conf = conf, rank = -r.profit / 10,
                title = (r.name or nm(r.out)),
                body = ("Crafting cost: %s\nProfit: |cffff6060-%s|r per craft (after the auction cut)"):format(gold(r.cost), gold(-r.profit)) }
        end
    end
    if #out == 0 then
        local p = self:Prices()
        if not p or not p.time or p.time == 0 then
            out[1] = { kind = "info", conf = "low", title = "Scan the auction house once to begin", body = "Ledger learns from every scan. After a few scans over a few days it can tell you what is worth selling." }
        elseif next(self:MyRecipes()) == nil then
            out[1] = { kind = "info", conf = "low", title = "Open your profession windows once", body = "Ledger only looks at recipes your character has learned. Open each profession window one time so it can read them." }
        else
            out[1] = { kind = "info", conf = conf, title = "Nothing stands out right now", body = "Not enough data yet, or no recipe pays after materials and the auction cut. More scans and sales make this sharper." }
        end
    end
    table.sort(out, function(a, b) return (a.rank or 0) > (b.rank or 0) end)
    return out
end

-- what Ledger has learned so far, for the "Learned" page and the report
function M:Learned()
    local s = self:Store() or {}
    local p = self:Prices() or {}
    local nv, nr = 0, 0
    for _ in pairs(s.vendorBuy or {}) do nv = nv + 1 end
    for _, data in pairs(self:MyRecipes()) do for _ in pairs(data.list or {}) do nr = nr + 1 end end
    local cut, learned = self:Cut()
    local scans = self:ScanStats()
    local conf, why = self:Confidence()
    return { scans = scans, items = p.count or 0, sales = #(s.sales or {}), vendorPrices = nv, recipes = nr,
        cut = cut, cutLearned = learned, conf = conf, why = why }
end

-- report lines
function M:LedgerProbe(add)
    local L = self:Learned()
    add(("learned: %d scans, %d items priced, %d own sales, %d vendor prices, %d recipes (confidence %s: %s)"):format(L.scans, L.items, L.sales, L.vendorPrices, L.recipes, L.conf, L.why))
    add(("auction cut used: %.1f%% (%s)"):format(L.cut * 100, L.cutLearned and "learned from your sale mails" or "assumed until 3 sale mails are read"))
    add("collector events registered: " .. (self.collectEvents and #self.collectEvents > 0 and table.concat(self.collectEvents, ", ") or "none"))
    do local T = _G.C_TradeSkillUI; add("profession window can be opened for a recipe (C_TradeSkillUI.OpenRecipe): " .. ((T and T.OpenRecipe) and "yes" or "no")) end
    if ns.Art and ns.Art.GAME then
        local used, fall = {}, {}
        for name in pairs(ns.Art.GAME) do if ns.Art.Game(name) then used[#used + 1] = name else fall[#fall + 1] = name end end
        table.sort(used); table.sort(fall)
        add(("game icons: file check available %s; using game art for %d names, Evertally art for %d%s"):format(
            ns.Art.Verified() and "yes" or "no", #used, #fall, #fall > 0 and (" (" .. table.concat(fall, ", ") .. ")") or ""))
    end
    add("raw mail sample: " .. (self.raw.mail or "none yet (open your mailbox with auction mail in it)"))
    add("raw vendor item sample: " .. (self.raw.merchant or "none yet (open a vendor window)"))
    add("raw own-auction sample: " .. (self.raw.owned or "none yet (open the game's Auctions tab or press Refresh my auctions)"))
    add("raw recipe sample: " .. (self.raw.recipe or "none yet (open a profession window)"))
    if self.recipeRead then add(("last profession read: %s, %d learned recipes with materials"):format(self.recipeRead.prof, self.recipeRead.count)) end
    if self.collectErr then add("last collector error: " .. self.collectErr) end
end

-- which of YOUR learned recipes make this item: list of { rid, rec, prof }
function M:RecipesFor(itemID)
    if not self.recipeIdx then
        local idx = {}
        for prof, data in pairs(self:MyRecipes()) do
            for rid, rec in pairs(data.list or {}) do
                if rec.out then
                    idx[rec.out] = idx[rec.out] or {}
                    table.insert(idx[rec.out], { rid = rid, rec = rec, prof = prof })
                end
            end
        end
        self.recipeIdx = idx
    end
    return self.recipeIdx[itemID]
end

-- tooltip text for a crafted item: what the materials cost now and the rough profit. nil when you cannot craft it.
function M:CraftLine(itemID)
    local list = self:RecipesFor(itemID)
    if not list then return nil end
    local best
    for _, r in ipairs(list) do
        local e = self:CraftEstimate(r.rid, r.rec)
        if e and (not best or e.cost < best.cost) then best = e; best.prof = r.prof end
    end
    local gold = ns.Format and ns.Format.Money or tostring
    if not best then
        -- no profit estimate (often because the result is not sold at the auction house, like enchanting rods):
        -- the cost of the materials is still worth showing, so work it out on its own
        local bestCost, bestMissing, bestProf
        for _, r in ipairs(list) do
            local cost, missing = 0, 0
            for _, rg in ipairs(r.rec.reag or {}) do
                local c = self:ReagentCost(rg[1])
                if c then cost = cost + c * rg[2] else missing = missing + 1 end
            end
            if missing == 0 and (not bestCost or cost < bestCost) then bestCost, bestProf = cost, r.prof end
            if missing > 0 and (not bestMissing or missing < bestMissing) then bestMissing = missing end
        end
        local gold0 = ns.Format and ns.Format.Money or tostring
        if bestCost then
            return "|cffe8b34fCraft|r  " .. gold0(bestCost) .. " in materials", "|cff9a9aa5no auction price to compare" .. (bestProf and (" (" .. bestProf .. ")") or "") .. "|r"
        end
        return "|cffe8b34fCraft|r  " .. (bestMissing or 1) .. " material price" .. ((bestMissing or 1) == 1 and "" or "s") .. " unknown", "|cff9a9aa5scan or visit a vendor|r"
    end
    local right
    if best.profit >= 0 then right = "|cff73d98c~" .. gold(best.profit) .. " profit|r"
    else right = "|cffe0705a~" .. gold(-best.profit) .. " loss|r" end
    return "|cffe8b34fCraft|r  " .. gold(best.cost) .. " in materials", right .. " |cff9a9aa5(" .. best.prof .. ")|r"
end
