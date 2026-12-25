-- Auctions: Evertally's own auction-house price tracker (no other addon needed, no outside data).
--   * a "Scan prices" button on the auction house window reads the whole auction list ONCE per click (read-only:
--     this module never buys, bids, posts or cancels anything and never scans by itself in the background)
--   * the cheapest buyout and a "typical" price per item are saved on this PC, with the time of the scan
--   * `/et ah price <item>` shows what is saved; the debug panel's Auctions button shows how the last scan went
-- Everything is guarded, because the Forever client's exact behaviour is verified in game, not assumed.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local F = ns.Format
local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil
local function plain(v)
    if v == nil then return nil end
    if _G.issecretvalue and issecretvalue(v) then return nil end
    return v
end

local M = ns:NewModule("auction", "Ledger", {
    short = "Ledger",
    alias = { "auction", "auctions", "ah", "prices" },
    noSession = true,
    defaults = { tooltip = true, tooltipTrend = true, tipAuction = "always", tipCraft = "ctrl", tipHold = "ctrl", tipVendorPrice = "always", tipDE = "ctrl", tipSelling = "always", tipVendors = "off", historyDays = 60, scanRemind = 3, scanSound = true },
    options = {
        { type = "check", key = "tooltip", label = "Show auction prices in item tooltips" },
        { type = "check", key = "tooltipTrend", label = "Show the price change next to the auction price" },
        { type = "cycle", key = "tipAuction", label = "Auction price", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipHold", label = "Where you have it (bags, bank, mail, other characters)", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipVendorPrice", label = "Vendor sell price, and which pays more", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipCraft", label = "Crafting cost (your learned recipes)", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipDE", label = "Disenchanting value (green armor and weapons)", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipSelling", label = "How fast it has been selling", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "cycle", key = "tipVendors", label = "Which vendors sell it", choices = { { "always", "Always" }, { "ctrl", "Hold Ctrl" }, { "off", "Never" } } },
        { type = "check", key = "scanSound", label = "Play the auction coin sound when a price scan finishes" },
        { type = "slider", key = "scanRemind", label = "Remind me to scan when the last scan is older than (hours, 0 = never)", min = 0, max = 48, step = 1 },
        { type = "slider", key = "historyDays", label = "Days of price history to keep", min = 7, max = 180, step = 1 },
    },
})
ns.Auction = M

M.seen = {}        -- event -> times seen
M.isOpen = false
M.scan = nil       -- the scan in progress, if any
M.last = nil       -- summary of the last scan this session (for the report)

local SCAN_GAP = 15 * 60       -- the game allows one full scan per 15 minutes (shared by the whole account)
local ROWS_PER_FRAME = 400     -- keeps the game smooth while the list is read
local TIMEOUT = 45             -- seconds to wait for the auction list before giving up
local FULL_WAIT = 150         -- seconds to wait for the full-list answer before reading page by page (it can take a while)
local BROWSE_GAP = 120         -- seconds between page-by-page scans
local CHEAP_SHARE = 0.15       -- "typical price" = average of the cheapest 15% of what is for sale

-- events worth recording (each registered separately, so an event this client lacks cannot break the rest)
local WATCH = {
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE", "COMMODITY_SEARCH_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED", "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "AUCTION_ITEM_LIST_UPDATE", "AUCTION_OWNED_LIST_UPDATE", "OWNED_AUCTIONS_UPDATED",
}

local function yn(v) return v and "yes" or "NO" end

local function idOf(x)
    if type(x) == "number" then return x end
    x = tostring(x or "")
    return tonumber(x:match("item:(%d+)")) or tonumber(x:match("^%s*(%d+)%s*$"))
end

local function now() return (time and time()) or 0 end

local function chat(msg) ns:Print(msg) end

-- One price list per faction (the auction house is separate per faction). The realm is NOT part of the key: the realm names are
-- server plumbing that can change or merge, and they are never shown to the player. Older saves that used "<realm>-<faction>" are folded in.
function M:Key()
    return (UnitFactionGroup and UnitFactionGroup("player")) or "?"
end

-- join two price books of the same realm and faction: the newer scan leads, older-only items stay (marked with their own date)
local function mergeBooks(a, b)
    local base, other = a, b
    if (b.time or 0) > (a.time or 0) then base, other = b, a end
    local ot = other.time or 0
    for id, e in pairs(other.items or {}) do
        if not base.items[id] then
            local c = { unpack(e) }
            c[5] = e[5] or ot
            base.items[id] = c
        end
    end
    base.hist = base.hist or {}
    for id, list in pairs(other.hist or {}) do
        local mine = base.hist[id]
        if not mine then base.hist[id] = list
        else
            local pts, seen = {}, {}
            for _, l in ipairs({ mine, list }) do
                for i = 1, #l - 2, 3 do
                    if not seen[l[i]] then seen[l[i]] = true; pts[#pts + 1] = { l[i], l[i + 1], l[i + 2] } end
                end
            end
            table.sort(pts, function(x, y) return x[1] < y[1] end)
            local out = {}
            for _, q in ipairs(pts) do out[#out + 1], out[#out + 2], out[#out + 3] = q[1], q[2], q[3] end
            base.hist[id] = out
        end
    end
    base.scans = (a.scans or 0) + (b.scans or 0)
    local f1, f2 = a.firstScan, b.firstScan
    base.firstScan = (f1 and f2) and math.min(f1, f2) or f1 or f2
    local log = {}
    for _, l in ipairs({ a.scanLog or {}, b.scanLog or {} }) do for _, t in ipairs(l) do log[#log + 1] = t end end
    table.sort(log)
    while #log > 30 do table.remove(log, 1) end
    base.scanLog = log
    for _, k in ipairs({ "names", "sells" }) do
        if other[k] then base[k] = base[k] or {}; for id, v in pairs(other[k]) do if base[k][id] == nil then base[k][id] = v end end end
    end
    base.count = 0
    for _ in pairs(base.items) do base.count = base.count + 1 end
    return base
end
M.MergeBooks = mergeBooks

local function factionOf(k) return type(k) == "string" and (k:match("%-([^%-]+)$") or k) or "?" end

-- join two ledger stores (sales, vendor prices, mailbox memory, auction cut, mining notes)
local function mergeStores(a, b)
    a.sales = a.sales or {}
    for _, r in ipairs(b.sales or {}) do a.sales[#a.sales + 1] = r end
    table.sort(a.sales, function(x, y) return (x.t or 0) < (y.t or 0) end)
    while #a.sales > 2000 do table.remove(a.sales, 1) end
    for _, k in ipairs({ "vendorBuy", "vendorSell", "mailSeen" }) do
        a[k] = a[k] or {}
        for id, v in pairs(b[k] or {}) do
            local cur = a[k][id]
            if cur == nil then a[k][id] = v
            elseif type(v) == "table" and type(cur) == "table" and (v.time or 0) > (cur.time or 0) then a[k][id] = v
            elseif type(v) == "number" and type(cur) == "number" and v > cur then a[k][id] = v end
        end
    end
    if (b.cutN or 0) > (a.cutN or 0) then a.cut, a.cutN = b.cut, b.cutN end
    if b.mine then a.mine = a.mine or {}; for ck, v in pairs(b.mine) do if a.mine[ck] == nil or (v.t or 0) > (a.mine[ck].t or 0) then a.mine[ck] = v end end end
    return a
end

-- once: fold every "<realm>-<faction>" price book, ledger store, recipe list and saved character into the plain per-faction ones
function M:MergeStrays()
    local d = self.db
    if self.mergedStrays or not d then return end
    self.mergedStrays = true
    -- fold price books from older saves (realm-faction keys) into the faction key
    local function fold(tbl, merge)
        if type(tbl) ~= "table" then return end
        local keys = {}
        for k in pairs(tbl) do if type(k) == "string" and k:find("%-") then keys[#keys + 1] = k end end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local f = factionOf(k)
            local book = tbl[k]
            tbl[k] = nil
            tbl[f] = tbl[f] and merge(tbl[f], book) or book
        end
    end
    fold(d.prices, mergeBooks)
    fold(d.ledger, mergeStores)
    -- mining notes inside a store are keyed "Name-Realm-Faction"
    for _, st in pairs(d.ledger or {}) do
        if type(st) == "table" and st.mine then
            local fixed = {}
            for ck, v in pairs(st.mine) do
                local n, f = ck:match("^([^%-]+)%-.*%-([^%-]+)$")
                local nk = n and (n .. "-" .. f) or ck
                if not fixed[nk] or (v.t or 0) > (fixed[nk].t or 0) then fixed[nk] = v end
            end
            st.mine = fixed
        end
    end
    if type(d.recipes) == "table" then
        local fixed = {}
        for ck, v in pairs(d.recipes) do
            local n, f = ck:match("^([^%-]+)%-.*%-([^%-]+)$")
            local nk = n and (n .. "-" .. f) or ck
            if fixed[nk] and type(v) == "table" then for pn, pv in pairs(v) do if not fixed[nk][pn] or (pv.time or 0) > (fixed[nk][pn].time or 0) then fixed[nk][pn] = pv end end
            else fixed[nk] = v end
        end
        d.recipes = fixed
    end
    -- saved characters: one list, no realm level
    if type(d.inventory) == "table" then
        local all = d.inventory.all or {}
        for r, chars in pairs(d.inventory) do
            if r ~= "all" and type(chars) == "table" then
                for name, rec in pairs(chars) do
                    local cur = all[name]
                    local function latest(x) local t = 0 for _, v in pairs(x and x.t or {}) do if v > t then t = v end end return t end
                    if not cur or latest(rec) >= latest(cur) then all[name] = rec end
                end
            end
        end
        d.inventory = { all = all }
    end
    d.lastRealm = nil
end

-- this faction's price book (create it when asked)
function M:Prices(create)
    local d = self.db
    if not d then return nil end
    if not self.mergedStrays then self:MergeStrays() end
    if not self.fixedTypical then self:FixTypical() end
    if create then
        d.prices = d.prices or {}
        d.prices[self:Key()] = d.prices[self:Key()] or { items = {}, time = 0, count = 0 }
    end
    return d.prices and d.prices[self:Key()]
end

-- one-time repair: a "typical" price far above the lowest, for an item sold in stacks, is a whole stack read as one item.
-- Drop it so the lowest is used until the next scan saves a correct one.
function M:FixTypical()
    self.fixedTypical = true
    local d = self.db
    if not (d and d.prices) or d.typicalFix == 1 then return end
    local n = 0
    for _, book in pairs(d.prices) do
        for _, e in pairs(type(book) == "table" and book.items or {}) do
            if type(e) == "table" and e[1] and e[2] and e[1] > 0 and e[2] >= e[1] * 3 and (e[3] or 0) > (e[4] or 0) then
                e[2] = e[1]; n = n + 1
            end
        end
    end
    d.typicalFix = 1
    d.typicalFixed = n
end

local function ago(t)
    if not t or t <= 0 then return "never" end
    local d = max(0, now() - t)
    if d < 90 then return "just now" end
    if d < 5400 then return floor(d / 60 + 0.5) .. " min ago" end
    if d < 172800 then return floor(d / 3600 + 0.5) .. " h ago" end
    return floor(d / 86400 + 0.5) .. " days ago"
end
M.Ago = ago

local function money(c)
    if not c then return "?" end
    if F and F.Money then return F.Money(c) end
    return tostring(c)
end

---------------------------------------------------------------------
-- Scanning
--   method 1 "full":   ask for the whole list at once (one allowed per 15 minutes for the whole account)
--   method 2 "browse": if the game does not answer method 1, read the list page by page, like an empty search
---------------------------------------------------------------------
local function gap(p)
    if p and p.mode == "full" then return SCAN_GAP end
    return BROWSE_GAP
end

-- whether a full scan can start now, and why not if it cannot
function M:CanScan()
    local C = _G.C_AuctionHouse
    if not self.isOpen then return false, "Open the auction house first." end
    if type(C) ~= "table" or type(C.ReplicateItems) ~= "function" or type(C.GetNumReplicateItems) ~= "function"
        or type(C.GetReplicateItemInfo) ~= "function" then
        if type(C) ~= "table" or type(C.SendBrowseQuery) ~= "function" or type(C.GetBrowseResults) ~= "function" then
            return false, "This client has no auction list calls, so scanning is not available."
        end
    end
    if self.scan then return false, "A scan is already running." end
    local p = self:Prices()
    local wait = p and p.time and p.time > 0 and (p.time + gap(p) - now()) or 0
    if wait > 0 then
        return false, ("The game allows one full scan every 15 minutes for the whole account (a scan on any character counts). You can scan again in %d:%02d."):format(floor(wait / 60), floor(wait % 60))
    end
    if type(C.IsThrottledMessageSystemReady) == "function" then
        local ok, ready = pcall(C.IsThrottledMessageSystemReady)
        if ok and not ready then return false, "The auction house is busy. Wait a moment and try again." end
    end
    return true
end

-- Called by the Scan button (one click = one scan).
function M:StartScan()
    if self.welcome then self.welcome:Hide() end
    local ok, why = self:CanScan()
    if not ok then chat(why); self:PaintButton(); return end
    local C = _G.C_AuctionHouse
    self.scan = { mode = "full", phase = "wait", started = GetTime(), byItem = {}, rows = 0, skipped = 0, samples = {}, paint = 0 }
    self.last = nil
    if type(C.ReplicateItems) == "function" then
        local called, err = pcall(C.ReplicateItems)
        if called then
            chat("Asking the auction house for its list... (the button shows the progress)")
            self:PaintButton()
            self:EnsureTicker()
            return
        end
        self.scan.note = "full list call failed: " .. tostring(err)
    end
    self:StartBrowse()
end

-- scan by browsing pages, used when the full list is not available yet
function M:StartBrowse()
    local sc = self.scan
    local C = _G.C_AuctionHouse
    sc.mode, sc.phase = "browse", "bwait"
    sc.started, sc.lastEvent, sc.lastReq, sc.reqs, sc.dirty, sc.sent = GetTime(), GetTime(), 0, 0, false, false
    local sorts = {}
    if _G.Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
        sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    end
    local ok, err = pcall(C.SendBrowseQuery, { searchString = "", sorts = sorts, filters = {}, itemClassFilters = {} })
    if not ok then self:Fail("The auction house would not start the list: " .. tostring(err)); return end
    chat("Reading the auction list page by page... (the button shows the progress; this window's search results will change)")
    self:PaintButton()
    self:EnsureTicker()
end

function M:EnsureTicker()
    if self.ticker then return end
    self.ticker = CreateFrame("Frame")
    self.ticker:SetScript("OnUpdate", function() M:Tick() end)
end

function M:StopTicker()
    if self.ticker then self.ticker:SetScript("OnUpdate", nil); self.ticker = nil end
end

function M:Fail(msg)
    local note = self.scan and self.scan.note
    self.last = { ok = false, msg = msg .. (note and (" (" .. note .. ")") or ""), at = now() }
    self.scan = nil
    self:StopTicker()
    chat(msg)
    self:PaintButton()
end

-- what the button says while a scan runs
function M:Progress()
    local sc = self.scan
    if not sc then return "Scan prices" end
    if sc.mode == "full" then
        if sc.phase == "read" and sc.n and sc.n > 0 then return ("Reading %d%%"):format(floor(100 * sc.i / sc.n)) end
        if sc.lastN and sc.lastN > 0 then return ("Receiving %s"):format(F and F.Int and F.Int(sc.lastN) or tostring(sc.lastN)) end
        return "Asking the game..."
    end
    return ("Reading %s items"):format(F and F.Int and F.Int(sc.count or 0) or tostring(sc.count or 0))
end

-- 0..1 for the progress bar under the Ledger panel
function M:Fraction()
    local sc = self.scan
    if not sc then return nil end
    if sc.mode == "full" then
        if sc.phase == "read" and sc.n and sc.n > 0 then return 0.3 + 0.7 * min(1, (sc.i or 0) / sc.n) end
        return 0.3 * min(1, (sc.waited or (GetTime() - (sc.started or GetTime()))) / 15)
    end
    local c = sc.count or 0
    return 0.95 * c / (c + 1500)
end

-- called when a scan has saved: a short tone, and the bar shows full for a moment
function M:ScanDone()
    self.doneAt = GetTime()
    if ns.Share and ns.Share.AfterScan then pcall(ns.Share.AfterScan, ns.Share) end
    self:ScanSound()
    self:PaintProgress()
    if self.HotAlert and C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(self.HotAlert, self) end) end
    -- the game's full list leaves out many stackable goods (herbs, cloth, wood): check what you carry with live searches
    if C_Timer and C_Timer.After then C_Timer.After(3, function() pcall(self.VerifyBags, self) end) end
    if C_Timer and C_Timer.After then C_Timer.After(5, function() self:PaintProgress(); if self.PaintPanel then self:PaintPanel() end end) end
end

-- the auction house's own coin "ching ching" (the sound when you walk away with the auction window open), on the
-- Master channel so it plays even with sound effects turned down
function M:ScanSound()
    if not (self.db and self.db.scanSound ~= false and PlaySound) then return end
    local K = _G.SOUNDKIT or {}
    pcall(PlaySound, K.AUCTION_WINDOW_CLOSE or 5275, "Master")
end

-- the progress bar in the Ledger strip, and a small bar at the top of the screen when the Ledger is not open
local function fmtInt(n) return (F and F.Int and F.Int(n)) or tostring(n) end
-- text for the scan button and progress line while a scan runs
function M:ProgressInfo()
    local sc = self.scan
    if sc then
        local fr = self:Fraction() or 0
        local t
        if sc.mode == "full" then
            if sc.phase == "read" and sc.n and sc.n > 0 then t = ("Scanning: reading %s of %s auctions"):format(fmtInt(sc.i or 0), fmtInt(sc.n))
            elseif sc.lastN and sc.lastN > 0 then t = ("Scanning: the game is sending the list (%s so far)"):format(fmtInt(sc.lastN))
            else t = "Scanning: asking the game for the list..." end
        else
            t = ("Scanning: %s items read"):format(fmtInt(sc.count or 0))
        end
        return fr, t, ("%d%%"):format(math.floor(fr * 100 + 0.5)), "run"
    end
    if self.doneAt and GetTime() - self.doneAt < 5 then
        local p = self:Prices()
        return 1, ("Scan finished: prices saved for %s items"):format(fmtInt(p and p.count or 0)), "100%", "done"
    end
    local p = self:Prices()
    if p and p.time and p.time > 0 then
        local wait = p.time + gap(p) - now()
        local w = wait > 0 and ("   |cff9a9aa5(next scan allowed in %d:%02d)|r"):format(math.floor(wait / 60), math.floor(wait % 60)) or ""
        local sh = ns.Share and ns.Share.StatusLine and select(2, pcall(ns.Share.StatusLine, ns.Share))
        return 0, ("Last scan %s%s%s%s"):format(ago(p.time), p.by and (" by " .. p.by) or "", type(sh) == "string" and ("   |cff9a9aa5" .. sh .. "|r") or "", w), "", "idle"
    end
    return 0, "No prices saved yet. Press Scan to read the auction house.", "", "idle"
end

function M:PaintProgress()
    local fr, text, pct, state = self:ProgressInfo()
    local P = self.panel
    if P and P.bar then
        P.bar:SetValue(fr)
        P.bar:SetStatusBarColor(state == "done" and 0.35 or 0.95, state == "done" and 0.8 or 0.68, state == "done" and 0.35 or 0.18, 1)
        P.bar.txt:SetText(text)
        P.bar.pct:SetText(pct)
    end
    -- floating bar: while scanning (or just done) and the Ledger panel is not on screen
    local show = (state ~= "idle") and not (P and P:IsVisible())
    local T = self.toast
    if show and not T then
        T = CreateFrame("Frame", "EvertallyScanToast", UIParent)
        T:SetSize(420, 46)
        T:SetPoint("TOP", UIParent, "TOP", 0, -120)
        T:SetFrameStrata("HIGH")
        T.bg = T:CreateTexture(nil, "BACKGROUND"); T.bg:SetAllPoints(T); T.bg:SetColorTexture(0.04, 0.04, 0.06, 0.92)
        T.edge = T:CreateTexture(nil, "BORDER"); T.edge:SetPoint("TOPLEFT"); T.edge:SetPoint("TOPRIGHT"); T.edge:SetHeight(2)
        T.edge:SetColorTexture(0.95, 0.68, 0.18, 1)
        T.title = T:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        T.title:SetPoint("TOPLEFT", T, "TOPLEFT", 10, -7)
        T.title:SetText("Evertally price scan")
        T.pct = T:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        T.pct:SetPoint("TOPRIGHT", T, "TOPRIGHT", -10, -5)
        T.bar = CreateFrame("StatusBar", nil, T)
        T.bar:SetPoint("BOTTOMLEFT", T, "BOTTOMLEFT", 10, 7); T.bar:SetPoint("BOTTOMRIGHT", T, "BOTTOMRIGHT", -10, 7)
        T.bar:SetHeight(14)
        T.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        T.bar:SetMinMaxValues(0, 1)
        T.bar.bg = T.bar:CreateTexture(nil, "BACKGROUND"); T.bar.bg:SetAllPoints(T.bar); T.bar.bg:SetColorTexture(0.1, 0.09, 0.11, 1)
        T.txt = T.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        T.txt:SetPoint("CENTER", T.bar, "CENTER", 0, 0)
        T.txt:SetShadowColor(0, 0, 0, 1); T.txt:SetShadowOffset(1, -1)
        self.toast = T
    end
    if T then
        if show then
            T.bar:SetValue(fr)
            T.bar:SetStatusBarColor(state == "done" and 0.35 or 0.95, state == "done" and 0.8 or 0.68, state == "done" and 0.35 or 0.18, 1)
            T.pct:SetText(pct)
            T.txt:SetText(text:gsub("^Scanning: ", ""))
            T:Show()
        else
            T:Hide()
        end
    end
end

local function addSample(sc, t) if #sc.samples < 6 then sc.samples[#sc.samples + 1] = t end end

-- called once per frame while a scan is running
function M:Tick()
    local sc = self.scan
    if not sc then self:StopTicker(); return end
    if not self.isOpen then self:Fail("The auction house was closed, so the scan was cancelled."); return end
    local C = _G.C_AuctionHouse
    local t = GetTime()
    if t - (sc.paint or 0) > 0.2 then sc.paint = t; self:PaintButton() end

    if sc.mode == "full" then
        if sc.phase == "wait" then
            sc.waited = t - sc.started
            -- the list can fill in without a clear event: look every half second as well
            if t - (sc.poll or 0) > 0.5 then
                sc.poll = t
                local okN, nn = pcall(C.GetNumReplicateItems)
                nn = okN and tonumber(nn) or 0
                -- the game fills the list in over many seconds: read only once its size has stopped growing
                if nn ~= sc.lastN then sc.lastN, sc.lastChange = nn, t end
                if nn > 0 and sc.waited > 3 and t - (sc.lastChange or t) >= 3 then
                    sc.phase, sc.n, sc.i = "read", nn, 0
                    sc.how = sc.gotEvent and "event" or "polled"
                    return
                end
            end
            if sc.waited > FULL_WAIT then
                sc.note = ("no answer to the full list request after %d s%s"):format(floor(sc.waited), M.foreign and " (another addon asked for the list earlier this visit)" or "")
                chat("The game did not hand over the full list. Reading it page by page instead.")
                self:StartBrowse()
            end
            return
        end
        -- phase "read": go through the rows a few at a time (index runs 0 .. N-1)
        -- read for a few milliseconds per frame (more rows on a fast PC, fewer on a slow one) instead of a fixed number
        local last = min(sc.n - 1, sc.i + ROWS_PER_FRAME - 1)
        local prof = _G.debugprofilestop
        local t0 = prof and prof()
        local i = sc.i
        while i <= last do
            if prof and (i - sc.i) % 200 == 0 and i > sc.i then
                if prof() - t0 < 8 then last = min(sc.n - 1, last + 200) else break end
            end
            local r = { pcall(C.GetReplicateItemInfo, i) }
            if r[1] then
                -- return order: name, texture, count, quality, usable, level, levelType, minBid, minIncrement, buyoutPrice, ..., itemID
                local count, buyout, id = r[4], r[11], r[18]
                if type(count) == "number" and count > 1 and type(buyout) == "number" and buyout > 0 then
                    addSample(sc, { kind = "full", id = id, count = count, buyout = buyout })
                end
                if type(count) == "number" and count > 0 and type(buyout) == "number" and buyout > 0 and type(id) == "number" and id > 0 then
                    local e = sc.byItem[id]
                    if not e then e = {}; sc.byItem[id] = e end
                    e[#e + 1] = { buyout / count, count, buyout }
                    sc.rows = sc.rows + 1
                else
                    sc.skipped = sc.skipped + 1        -- no buyout (bid only) or unreadable
                end
            else
                sc.skipped = sc.skipped + 1
            end
            i = i + 1
        end
        sc.i = i
        if sc.i >= sc.n then
            local okN, nn = pcall(C.GetNumReplicateItems)
            nn = okN and tonumber(nn) or 0
            if nn > sc.n and (sc.regrow or 0) < 20 then sc.n, sc.regrow = nn, (sc.regrow or 0) + 1       -- the list grew while reading: carry on
            else sc.partial = nn > sc.n; self:Finish() end
        end
        return
    end

    -- browse mode
    if t - sc.lastEvent > TIMEOUT then
        self:Fail(sc.sent and "The auction house stopped sending pages. Nothing was saved." or "The auction house did not answer the list request. Nothing was saved.")
        return
    end
    if sc.dirty then
        sc.dirty = false
        local ok, res = pcall(C.GetBrowseResults)
        sc.res = ok and type(res) == "table" and res or {}
        sc.count = #sc.res
        local okf, full = pcall(C.HasFullBrowseResults)
        if sc.sent and okf and full then self:FinishBrowse(); return end
        sc.needMore = true
    end
    if sc.needMore and t - sc.lastReq > 0.3 then
        local ready = true
        if type(C.IsThrottledMessageSystemReady) == "function" then
            local ok, r = pcall(C.IsThrottledMessageSystemReady); ready = not ok or r
        end
        if ready and type(C.RequestMoreBrowseResults) == "function" then
            sc.needMore, sc.lastReq, sc.reqs = false, t, sc.reqs + 1
            pcall(C.RequestMoreBrowseResults)
        end
    end
end

-- whenever the auction house shows its browse list (any search you type), take its lowest price and quantity per item:
-- that is exactly what the window shows, so the tooltip and the crafting costs agree with it.
function M:BrowseLive()
    local C = _G.C_AuctionHouse
    if not (C and C.GetBrowseResults) then return end
    local ok, res = pcall(C.GetBrowseResults)
    if not ok or type(res) ~= "table" or #res == 0 then return end
    local p = self:Prices(true)
    local t = now()
    local n = 0
    for _, r in ipairs(res) do
        local key = type(r) == "table" and r.itemKey
        local id = type(key) == "table" and plain(key.itemID)
        local lo, qty = plain(r.minPrice), plain(r.totalQuantity)
        if type(id) == "number" and type(lo) == "number" and lo > 0 then
            local old = p.items[id]
            local typ = (old and old[2] and old[2] >= lo) and old[2] or lo
            p.items[id] = { lo, typ, type(qty) == "number" and qty or (old and old[3]), old and old[4], t, true }
            if p.gone then p.gone[id] = nil end
            n = n + 1
        end
    end
    if n > 0 then p.liveAt = t end
end

-- events from the auction house while a page-by-page scan runs
function M:OnBrowse()
    local sc = self.scan
    if not sc or sc.mode ~= "browse" then
        if not sc then pcall(self.BrowseLive, self) end
        return
    end
    sc.dirty, sc.sent, sc.lastEvent = true, true, GetTime()
end

-- the first "list is ready" event of a full scan starts the reading (the game fires it many times; later ones are ignored)
function M:OnListReady()
    local sc = self.scan
    if not sc then
        -- someone else (another addon) asked for the list: note it, because the game rations full lists
        local C = _G.C_AuctionHouse
        local okN, nn = pcall(C and C.GetNumReplicateItems or function() return 0 end)
        M.foreign = { at = GetTime(), n = okN and tonumber(nn) or 0 }
        return
    end
    if sc.mode ~= "full" then return end
    sc.gotEvent = true          -- reading starts once the list has stopped growing (see Tick)
end

-- Is the buyout the game reports for a row the price of ONE item or of the WHOLE stack? Checked from the data itself:
-- for the right reading the price of one item barely changes between stack sizes of the same item. Votes over all items.
-- the same test for one item: "total", "unit", or nil when its listings cannot tell (one stack size only)
local function itemMode(list)
    local groups = {}
    for _, r in ipairs(list) do
        local g = groups[r[2]]; if not g then g = { n = 0, per = 0, raw = 0 }; groups[r[2]] = g end
        g.n = g.n + 1; g.per = g.per + r[3] / r[2]; g.raw = g.raw + r[3]
    end
    local per, raw, strong = {}, {}, 0
    for _, g in pairs(groups) do
        if g.n >= 2 then per[#per + 1] = g.per / g.n; raw[#raw + 1] = g.raw / g.n end
        if g.n >= 3 then strong = strong + 1 end
    end
    if #per < 2 then return nil end
    local function spread(t) table.sort(t); local mid = t[ceil(#t / 2)]; if mid <= 0 then return 9 end return (t[#t] - t[1]) / mid end
    local sTotal, sUnit = spread(per), spread(raw)
    if sTotal < sUnit * 0.6 then return "total" end
    -- "the price of ONE item" makes the cheapest whole stack the item's price, which is many times too high when wrong
    -- (an item showed 1g 2s while it sold for 2s). Only on clear evidence: 3+ stack sizes seen 3+ times and a much tighter fit.
    -- never "unit" per item: this client gives the whole stack's buyout, and the per-item guess turned stack prices into
    -- item prices for ~50 common materials (Silk Cloth saved at 35s each while it sold for 1s 91c)
    return nil
end
M.ItemMode = itemMode

-- decide for the whole scan whether listings give a stack price or one item's price
local function detectUnit(byItem)
    local votesUnit, votesTotal = 0, 0
    for _, list in pairs(byItem) do
        local groups = {}
        for _, r in ipairs(list) do
            local g = groups[r[2]]; if not g then g = { n = 0, per = 0, raw = 0 }; groups[r[2]] = g end
            g.n = g.n + 1; g.per = g.per + r[3] / r[2]; g.raw = g.raw + r[3]
        end
        local per, raw = {}, {}
        for _, g in pairs(groups) do
            if g.n >= 3 then per[#per + 1] = g.per / g.n; raw[#raw + 1] = g.raw / g.n end
        end
        if #per >= 2 then
            local function spread(t) table.sort(t); local mid = t[ceil(#t / 2)]; if mid <= 0 then return 9 end return (t[#t] - t[1]) / mid end
            local sTotal, sUnit = spread(per), spread(raw)      -- per = price per item if the raw is a stack total; raw = per item if the raw is a unit price
            if sTotal < sUnit * 0.6 then votesTotal = votesTotal + 1 elseif sUnit < sTotal * 0.6 then votesUnit = votesUnit + 1 end
        end
    end
    local mode = "total"
    if votesUnit > votesTotal * 2 and votesUnit >= 5 then mode = "unit" end
    return mode, votesTotal, votesUnit
end

-- list rows are { price per item, count, raw buyout }. lowest = cheapest single item; typical = the middle of the cheapest
-- share of what is for sale (by quantity), so one oddly cheap listing does not drag it down.
local function summarize(list, mode)
    local rows = {}
    for _, r in ipairs(list) do rows[#rows + 1] = { (mode == "unit") and r[3] or r[1], r[2] } end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local qty = 0
    for _, r in ipairs(rows) do qty = qty + r[2] end
    local want = max(1, ceil(qty * CHEAP_SHARE))
    local got, mid = 0, rows[1][1]
    for _, r in ipairs(rows) do
        got = got + r[2]
        mid = r[1]
        if got >= want / 2 then break end
    end
    return floor(rows[1][1] + 0.5), floor(mid + 0.5), qty, #rows
end

-- turn the full list into prices: lowest and typical per item, keep items not listed, save history
function M:Finish()
    local sc = self.scan
    local p = self:Prices(true)
    local items, n = {}, 0
    local mode, vTotal, vUnit = detectUnit(sc.byItem)
    sc.unitMode, sc.vTotal, sc.vUnit = mode, vTotal, vUnit
    -- decide per item: an item's own listings settle it when they can (several stack sizes); otherwise the price is
    -- read as the whole stack, which is how this client reports it for nearly every item. A scan-wide "per item" vote
    -- is only trusted when it is overwhelming, so a few odd items can no longer make every price five times too high.
    local globalUnit = (mode == "unit") and (vUnit or 0) >= 10 * math.max(1, vTotal or 0)
    for id, list in pairs(sc.byItem) do
        local im = itemMode(list) or (globalUnit and "unit" or "total")
        local lo, typical, qty, auctions = summarize(list, im)
        items[id] = { lo, typical, qty, auctions }
        n = n + 1
    end
    -- items the full list did not show keep their earlier price, marked with the day it came from, so a price never just vanishes
    local kept = 0
    for id, e in pairs(p.items or {}) do
        if not items[id] and type(e) == "table" and e[1] then
            items[id] = { e[1], e[2], e[3], e[4], e[5] or p.time }
            kept = kept + 1
        end
    end
    sc.kept = kept
    sc.capSuspect = sc.partial
    p.items, p.time, p.count, p.mode = items, now(), n + kept, "full"
    p.gone = nil
    p.chkSeen = {}
    p.chk = nil                  -- the accuracy check belongs to one scan: a new scan starts it afresh
    p.unitMode = mode
    p.by = (UnitName and UnitName("player")) or nil
    p.capSuspect = sc.capSuspect or nil
    self:RecordHistory(p, items)
    self.last = { ok = true, mode = "full", at = now(), items = n, rows = sc.rows, skipped = sc.skipped, secs = GetTime() - sc.started, samples = sc.samples, total = sc.n, note = sc.note, how = sc.how, waited = sc.waited, unitMode = mode, vTotal = vTotal, vUnit = vUnit, foreign = M.foreign and true or false }
    self.db.lastFull = { at = now(), seen = n, kept = kept, rows = sc.rows, skipped = sc.skipped, listed = sc.n, how = sc.how, waited = floor(sc.waited or 0), unit = mode, vTotal = vTotal, vUnit = vUnit, capSuspect = sc.capSuspect }
    self.scan = nil
    self:StopTicker()
    chat(("Saved prices for %s items (%s auctions with a buyout)%s."):format(F and F.Int and F.Int(n) or n, F and F.Int and F.Int(sc.rows) or sc.rows, kept > 0 and (", plus " .. kept .. " older prices kept for items it did not show") or ""))
    self:ScanDone()
    self:PaintButton()
end

---------------------------------------------------------------------
-- Live prices: when YOU look at an item in the game's own Buy or Sell tab, the game hands over the current list for it.
-- Evertally only reads what arrives (it never sends a search), and keeps it as a fresh price for that item.
---------------------------------------------------------------------

-- After a scan, ask the auction house about each item in your bags, one at a time (the same search the Sell tab uses).
-- The answers come back through OnLive, which keeps the live lowest price, so wrong scan prices get corrected.
function M:VerifyBags()
    if not self.isOpen or self.scan or self.verify then return end
    local C = _G.C_AuctionHouse
    if not (C and C.SendSearchQuery and C.MakeItemKey) then return end
    local ok, rec = pcall(self.Inv, self, true)
    if not (ok and rec and rec.bags) then return end
    local p = self:Prices(true)
    local q = {}
    for id in pairs(rec.bags) do
        local okB, bound = pcall(function() return select(14, C_Item.GetItemInfo(id)) end)
        if not (okB and (bound == 1 or bound == 4)) then          -- skip soulbound and quest items: they cannot be sold
            q[#q + 1] = id
        end
    end
    if #q == 0 then return end
    local before = {}
    for _, id in ipairs(q) do before[id] = p.items[id] and p.items[id][1] end
    self.verify = { q = q, i = 0, before = before, at = 0 }
    if not self.verifyFrame then
        self.verifyFrame = CreateFrame("Frame")
        self.verifyFrame:SetScript("OnUpdate", function(f) M:VerifyStep(f) end)
    end
    self.verifyFrame:Show()
end

-- check one bag item's live price; prices that differ from the scan are corrected and listed in chat
function M:VerifyStep(f)
    local v = self.verify
    if not v or not self.isOpen or self.scan then self.verify = nil; f:Hide(); return end
    local t = GetTime()
    if t - v.at < 0.6 then return end
    local C = _G.C_AuctionHouse
    if C.IsThrottledMessageSystemReady then local ok, r = pcall(C.IsThrottledMessageSystemReady); if ok and r == false then return end end
    v.i = v.i + 1
    local id = v.q[v.i]
    if not id then
        -- done: say which prices changed a lot
        self.verify = nil; f:Hide()
        local p = self:Prices(true)
        local fixed = {}
        for i2, id2 in ipairs(v.q) do
            local was, now2 = v.before[id2], p.items[id2] and p.items[id2][1]
            if was and now2 and was > 0 and (now2 < was * 0.5 or now2 > was * 2) then fixed[#fixed + 1] = { id2, was, now2 } end
        end
        if #fixed > 0 and ns.Print then
            local names = {}
            for k = 1, math.min(3, #fixed) do
                local e = fixed[k]
                names[#names + 1] = ("%s %s > %s"):format(self:ItemName(e[1]) or "?", money(e[2]), money(e[3]))
            end
            ns:Print(("Checked your bags against the live listings: %d price%s corrected (%s%s)."):format(#fixed, #fixed == 1 and "" or "s", table.concat(names, ", "), #fixed > 3 and ", ..." or ""))
        end
        if self.PaintPanel then pcall(self.PaintPanel, self) end
        return
    end
    v.at = t
    local okK, key = pcall(C.MakeItemKey, id)
    if okK and key then pcall(C.SendSearchQuery, key, {}, true) end
end

function M:OnLive(event, arg)
    if self.scan or not self.isOpen then return end
    local C = _G.C_AuctionHouse
    if type(C) ~= "table" then return end
    local id, rows = nil, {}
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        id = plain(arg)
        if type(id) ~= "number" then return end
        local n = plain(C.GetNumCommoditySearchResults(id)) or 0
        for i = 1, min(n, 300) do
            local info = C.GetCommoditySearchResultInfo(id, i)
            local up, q = info and plain(info.unitPrice), info and plain(info.quantity)
            if type(up) == "number" and up > 0 and type(q) == "number" and q > 0 then rows[#rows + 1] = { up, q, up * q } end
        end
        if n == 0 then self:MarkGone(id); return end
    else
        local key = arg
        id = type(key) == "table" and plain(key.itemID) or nil
        if type(id) ~= "number" then return end
        local n = plain(C.GetNumItemSearchResults(key)) or 0
        for i = 1, min(n, 300) do
            local info = C.GetItemSearchResultInfo(key, i)
            local b, q = info and plain(info.buyoutAmount), info and plain(info.quantity)
            if type(b) == "number" and b > 0 then
                q = (type(q) == "number" and q > 0) and q or 1
                rows[#rows + 1] = { b / q, q, b }
            end
        end
        if n == 0 then self:MarkGone(id); return end
    end
    if #rows == 0 then return end
    local p = self:Prices(true)
    local lo, typical, qty, auctions = summarize(rows, "total")
    -- accuracy check: right after a scan, the live list for the same item should agree with what the scan saved
    local old = p.items[id]
    p.chkSeen = p.chkSeen or {}
    if old and not old[6] and old[5] == nil and old[1] and old[1] > 0 and p.time and p.chkSeen[id] ~= p.time then
        p.chkSeen[id] = p.time
        local fresh = now() - p.time <= 20 * 60
        local c = p.chk or { n = 0, ok = 0, bad = {} }
        p.chk = c
        local close = math.abs(lo - old[1]) <= math.max(2, old[1] * 0.05)      -- within 5%, or 2 copper for very cheap items
        -- a big gap in how many are for sale is a sign the scan missed listings, even when the lowest price agrees
        local qGap = old[3] and old[3] > 0 and qty and (qty > old[3] * 2 + 5)
        if fresh then
            c.n = c.n + 1
            if close and not qGap then c.ok = c.ok + 1 end
        end
        if (fresh and (not close or qGap)) or (not fresh and (not close or qGap)) then
            local bad = { id = id, scan = old[1], live = lo, at = now(), mode = p.unitMode, scanQty = old[3], liveQty = qty, scanN = old[4], liveN = auctions, late = not fresh or nil }
            c.bad[#c.bad + 1] = bad
            while #c.bad > 12 do table.remove(c.bad, 1) end
        end
    end
    p.items[id] = { lo, typical, qty, auctions, now(), true }
    if p.gone then p.gone[id] = nil end
    p.liveAt = now()
    self.liveCount = (self.liveCount or 0) + 1
end

function M:MarkGone(id)
    local p = self:Prices(true)
    p.gone = p.gone or {}
    p.gone[id] = now()
    p.liveAt = now()
    self.liveCount = (self.liveCount or 0) + 1
end

-- turn browse results into prices (lowest only; browsing gives no per-listing data)
function M:FinishBrowse()
    local sc = self.scan
    local items, n, skipped = {}, 0, 0
    for _, r in ipairs(sc.res or {}) do
        local id = type(r) == "table" and type(r.itemKey) == "table" and r.itemKey.itemID
        local lo, qty = type(r) == "table" and tonumber(r.minPrice), type(r) == "table" and tonumber(r.totalQuantity) or 0
        if type(id) == "number" and lo and lo > 0 then
            addSample(sc, { kind = "browse", id = id, qty = qty, minPrice = lo })
            local e = items[id]
            if e then
                e[1] = min(e[1], lo); e[2] = e[1]; e[3] = e[3] + qty
            else
                items[id] = { lo, lo, qty }       -- no per-auction data in this method, so "typical" = lowest
                n = n + 1
            end
        else
            skipped = skipped + 1
        end
    end
    local p = self:Prices(true)
    p.items, p.time, p.count, p.mode = items, now(), n, "browse"
    self:RecordHistory(p, items)
    self.last = { ok = true, mode = "browse", at = now(), items = n, rows = #(sc.res or {}), skipped = skipped, secs = GetTime() - sc.started, samples = sc.samples, total = #(sc.res or {}), note = sc.note, reqs = sc.reqs }
    self.scan = nil
    self:StopTicker()
    chat(("Saved lowest prices for %s items."):format(F and F.Int and F.Int(n) or n))
    self:ScanDone()
    self:PaintButton()
end

---------------------------------------------------------------------
-- Price history
--   per item a flat list  { hour, lowest, quantity,  hour, lowest, quantity, ... }  (oldest first), where "hour" is
--   whole hours since 1970. A scan within HIST_GAP hours of the last point replaces it, so scanning a lot does not
--   pile up points. Points older than the "days to keep" option are dropped at each scan.
---------------------------------------------------------------------
local HIST_GAP = 0.2          -- scans closer together than this replace the previous point (hours)
local RECENT_H, RECENT_GAP = 48, 0.25     -- last 2 days: a point every quarter hour at most
local MID_H, MID_GAP = 336, 6             -- up to 2 weeks: a point every 6 hours at most
local OLD_GAP = 24                         -- older: one point a day

-- hours since 1970 in quarter-hour steps (old saves hold whole hours, which stay valid)
local function hourNow() return floor(now() / 900) / 4 end

-- thin out one item's list so old data takes little room: keeps the newest point of each time bucket
local function compact(list, h)
    local n = #list
    if n < 9 then return end
    local out, lastT = {}, nil
    for i = 1, n, 3 do
        local t, age = list[i], h - list[i]
        local gap = age <= RECENT_H and RECENT_GAP or (age <= MID_H and MID_GAP or OLD_GAP)
        local nextT = list[i + 3]
        -- keep a point when the next one is far enough away, always keep the newest
        if not nextT or nextT - t >= gap or not lastT then
            out[#out + 1], out[#out + 2], out[#out + 3] = t, list[i + 1], list[i + 2]
            lastT = t
        else
            -- merge into the following point: skip this one
        end
    end
    if #out < n then
        for i = 1, #out do list[i] = out[i] end
        for i = #out + 1, n do list[i] = nil end
    end
end

-- add this scan to every item's price history, thin old points and drop what is too old
function M:RecordHistory(p, items)
    local d = self.db
    local keep = (d and d.historyDays) or 60
    local h = hourNow()
    local cut = h - keep * 24
    p.hist = p.hist or {}
    local hist = p.hist
    -- real scan counter: every saved scan counts, however close together
    p.scans = (p.scans or 0) + 1
    p.firstScan = p.firstScan or now()
    -- compare this scan with what was known before and update every item's usual price (LedgerInsight.lua); this runs before the new points are
    -- written, so stats seeded from old history never count this scan twice
    if self.LearnScan then pcall(self.LearnScan, self, p, items) end
    if self.JournalScan then pcall(self.JournalScan, self, p, items) end
    p.scanLog = p.scanLog or {}
    p.scanLog[#p.scanLog + 1] = now()
    while #p.scanLog > 30 do table.remove(p.scanLog, 1) end
    for id, e in pairs(items) do
        local list = hist[id]
        if not list then list = {}; hist[id] = list end
        local n = #list
        -- not listed in this scan (and the scan was whole): none left, so a sell-out is remembered as one
        local q = (e[5] and not p.capSuspect) and 0 or (e[3] or 0)
        if n >= 3 and h - list[n - 2] < HIST_GAP then
            list[n - 1], list[n] = e[1], q
        else
            list[n + 1], list[n + 2], list[n + 3] = h, e[1], q
        end
        compact(list, h)
        -- drop points that are too old
        local drop = 0
        while drop + 3 <= #list and list[drop + 1] < cut do drop = drop + 3 end
        if drop > 0 then
            for i = 1, #list - drop do list[i] = list[i + drop] end
            for i = #list - drop + 1, #list do list[i] = nil end
        end
    end
    -- items that were not for sale this time keep their old points until they age out; forget empty/old ones
    for id, list in pairs(hist) do
        if #list == 0 or list[#list - 2] < cut then hist[id] = nil end
    end
end

-- scans saved for this realm/faction: count, first time, recent times
function M:ScanStats()
    local p = self:Prices()
    if not p then return 0 end
    return p.scans or (p.time and 1 or 0), p.firstScan or p.time, p.scanLog
end

-- returns a list of { hoursAgo, lowest, quantity } oldest first
function M:History(item)
    local id = idOf(item)
    local p = self:Prices()
    local list = id and p and p.hist and p.hist[id]
    if not list then return {} end
    local h, out = hourNow(), {}
    for i = 1, #list, 3 do out[#out + 1] = { h - list[i], list[i + 1], list[i + 2] } end
    return out
end

-- price change against the point closest to 7 days ago (or the oldest point that is at least 12 h old)
-- returns percent, daysAgo     (nil when there is not enough history yet)
function M:Trend(item)
    local hs = self:History(item)
    local n = #hs
    if n < 2 then return nil end
    local cur = hs[n]
    local best
    for i = 1, n - 1 do
        local age = hs[i][1] - cur[1]            -- hours before the newest point
        if age >= 12 then
            if not best or math.abs(age - 168) < math.abs(best[1] - cur[1] - 168) then best = hs[i] end
        end
    end
    if not best or best[2] <= 0 then return nil end
    return (cur[2] - best[2]) / best[2] * 100, (best[1] - cur[1]) / 24
end

-- how fresh a price is, as a coloured phrase: green under an hour, yellow under half a day, orange under two days, red after
function M:AgeText(t)
    if not t or t <= 0 then return "|cffff6060never scanned|r" end
    local d = max(0, now() - t)
    local col = d <= 3600 and "|cff55ff55" or (d <= 43200 and "|cffffd24a" or (d <= 172800 and "|cffff9a4a" or "|cffff6060"))
    return col .. ago(t) .. "|r"
end

-- lowest and highest "lowest price" over the last 7 days, from the saved history (nil when there is too little)
function M:Range7(item)
    local hs = self:History(item)
    local lo, hi, n
    for _, pt in ipairs(hs) do
        if pt[1] <= 168 and pt[2] and pt[2] > 0 then
            n = (n or 0) + 1
            lo = (not lo or pt[2] < lo) and pt[2] or lo
            hi = (not hi or pt[2] > hi) and pt[2] or hi
        end
    end
    if n and n >= 2 and lo ~= hi then return lo, hi, n end
end

-- one plain sentence on how far the saved prices have been checked against live listings
function M:AccuracyText()
    local p = self:Prices()
    local c = p and p.chk
    if not (c and c.n and c.n > 0) then return nil end
    return ("Checked against live listings: %d of %d matched the scan (price within 5%%, quantity in line)"):format(c.ok, c.n)
end

---------------------------------------------------------------------
-- Looking prices up
---------------------------------------------------------------------
-- returns lowest, typical, quantity, auctions, scanTime   (nil when nothing is saved for the item)
function M:GetPrice(item)
    local id = idOf(item)
    local p = self:Prices()
    local e = id and p and p.items and p.items[id]
    if not e then return nil end
    return e[1], e[2], e[3], e[4], e[5] or p.time, e[6] and true or false
end

---------------------------------------------------------------------
-- Vendors (who sells an item), from the QuestieDB addon
---------------------------------------------------------------------
M.vendorCache = {}
local function ownLetter()
    return (UnitFactionGroup and UnitFactionGroup("player") == "Alliance") and "A" or "H"
end

-- returns a list of { id, name, area, x, y } of vendors your faction can use (empty when unknown)
function M:Vendors(itemID)
    local id = idOf(itemID)
    if not id then return {} end
    if self.vendorCache[id] then return self.vendorCache[id] end
    local out = {}
    local lib = _G.LibQuestieDB
    local ok, ids = pcall(function() return lib and lib.Item and lib.Item.Get(id, "vendors") end)
    if ok and type(ids) == "table" then
        local mine = ownLetter()
        for _, npc in ipairs(ids) do
            local N = lib.Npc
            local okN, name = pcall(N.Get, npc, "name")
            local okF, fr = pcall(N.Get, npc, "friendlyToFaction")
            local okS, spawns = pcall(N.Get, npc, "spawns")
            local okB, sub = pcall(N.Get, npc, "subName")
            if okN and name and (not okF or not fr or fr == "" or fr:find(mine, 1, true)) then
                local area, pt
                if okS and type(spawns) == "table" then
                    for a, pts in pairs(spawns) do
                        if pts[1] and (not area or a < area) then area, pt = a, pts[1] end
                    end
                end
                out[#out + 1] = { id = npc, name = name, sub = okB and type(sub) == "string" and sub ~= "" and sub or nil, area = area, x = pt and pt[1], y = pt and pt[2] }
            end
        end
        table.sort(out, function(a, b) return a.name < b.name end)
    end
    self.vendorCache[id] = out
    return out
end

-- what to say about the vendors that sell an item. Most trade goods are sold by many ordinary vendors, so a single
-- NPC name is rarely useful: name one only when it is in the zone you are standing in or when very few sell it.
-- returns left text, right text (nil when no vendor sells it)
function M:VendorSummary(id)
    local list = self:Vendors(id)
    local n = #list
    if n == 0 then return nil end
    local here = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or nil
    local zones, zoneN, near = {}, 0, nil
    for _, v in ipairs(list) do
        local z = self:VendorZone(v)
        v._zone = z
        if z and not zones[z] then zones[z] = true; zoneN = zoneN + 1 end
        if z and here and z == here and not near then near = v end
    end
    local roles, best, bestN = {}, nil, 0
    for _, v in ipairs(list) do
        if v.sub then
            roles[v.sub] = (roles[v.sub] or 0) + 1
            if roles[v.sub] > bestN then best, bestN = v.sub, roles[v.sub] end
        end
    end
    local label = best or "Vendor goods"
    if near then
        return "|cffe8b34fVendor|r  " .. near.name .. (near.sub and (" |cff9a9aa5(" .. near.sub .. ")|r") or "") .. ", here in " .. here,
            n > 1 and ("|cff9a9aa5+" .. (n - 1) .. " more|r") or ""
    end
    if n <= 2 then
        local v = list[1]
        return "|cffe8b34fVendor|r  " .. v.name .. (v._zone and (", " .. v._zone) or ""), n > 1 and "|cff9a9aa5+1 more|r" or ""
    end
    return ("|cffe8b34fVendor|r  %s, sold by %d vendors"):format(label, n),
        zoneN > 0 and ("|cff9a9aa5in %d zone%s|r"):format(zoneN, zoneN == 1 and "" or "s") or ""
end

function M:VendorZone(v)
    local Z = ns.Zones
    if not (v and v.area and Z) then return nil end
    if Z.BuildIndex then pcall(Z.BuildIndex, Z) end
    local ok, n = pcall(Z.ZoneName, Z, v.area)
    return ok and n or nil
end

function M:GoToVendor(v)
    local Z = ns.Zones
    if not (Z and v) then return end
    if Z.BuildIndex then pcall(Z.BuildIndex, Z) end
    Z:Waypoint({ npc = v.name, area = v.area, x = v.x, y = v.y }, true)
end

---------------------------------------------------------------------
-- Item tooltips
---------------------------------------------------------------------
-- should a tooltip section show now? Each section is Always, Hold Ctrl or Never (Settings > Ledger).
-- Sections set to Hold Ctrl that are hidden are remembered so the tooltip can say Ctrl shows more.
function M:TipOn(key)
    local mode = self.db and self.db[key]
    if mode == true or mode == nil then mode = self.defaults and self.defaults[key] or "always" end
    if mode == false then mode = "off" end
    if mode == "always" then return true end
    if mode == "ctrl" then
        if (IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) then return true end
        self.tipHidden = true
    end
    return false
end

-- the auction lines in an item tooltip: price, vendor, trend, how fast it sells, crafting cost
function M:TooltipLine(tooltip, itemID)
    if not self.enabled or not (self.db and self.db.tooltip) then return end
    self.tipHidden = false
    local lo, typ, qty, n, t, live = self:GetPrice(itemID)
    local pr = self:Prices()
    local id = idOf(itemID)
    -- is this price from the latest full scan (or newer: you looked at the item live), or an older one kept because the last scan did not list the item?
    local fresh = lo and t and pr and pr.time and t >= pr.time - 60
    local goneAt = pr and pr.gone and id and pr.gone[id]
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    local function row(label, value, right) tooltip:AddDoubleLine("|cffe8b34f" .. label .. "|r", value, nil, nil, nil, nil, nil, nil) end
    local scanRow, saleRow, moreRows = nil, nil, {}
    if goneAt and (not t or goneAt >= t) then
        -- you looked at it in the auction house and nothing was for sale
        if self:TipOn("tipAuction") then
            row("Auction:", "|cffffb060none for sale|r")
            scanRow = { "Checked:", "|cff55ff55just now (live)|r" }
        end
        lo = nil
    elseif lo and self:TipOn("tipAuction") then
        row("Auction:", money(lo))
        if fresh then
            scanRow = { live and "Checked:" or "Last scan:", (live and "|cff55ff55" .. ago(t) .. " (live)|r") or (self:AgeText(t) .. ((pr and pr.capSuspect) and " |cffff8060(may be partial)|r" or "")) }
        else
            scanRow = { "Last scan:", "|cffff8060not in it - price from " .. ago(t) .. "|r" }
        end
        if fresh and qty then saleRow = { "For sale:", "|cffffffff" .. (F and F.Int and F.Int(qty) or qty) .. "|r" } end
        if shift and fresh then
            if n and n > 0 then moreRows[#moreRows + 1] = { "Listings:", "|cffffffff" .. n .. "|r" .. (n == 1 and " |cffffb060(price may not hold)|r" or "") } end
            if typ and typ > lo * 1.05 then moreRows[#moreRows + 1] = { "Typical:", money(typ) } end
            if self.db.tooltipTrend then
                local pct, days = self:Trend(itemID)
                if pct then
                    local r = floor(pct + (pct >= 0 and 0.5 or -0.5))
                    moreRows[#moreRows + 1] = { "Trend:", ((r > 0 and "|cff55ff55+") or (r < 0 and "|cffff5555-") or "|cffe0e0e6") .. math.abs(r) .. "%|r |cffd4d4dc" .. (days >= 1.5 and (floor(days + 0.5) .. " days") or "last scan") .. "|r" }
                end
            end
            local rl, rh = self:Range7(itemID)
            if rl then moreRows[#moreRows + 1] = { "7 days:", money(rl) .. " |cffd4d4dcto|r " .. money(rh) } end
            moreRows[#moreRows + 1] = { "Source:", "|cffe0e0e6" .. (live and "live window" or ("scan" .. (pr.by and (" by " .. pr.by) or ""))) .. "|r" }
        end
    end
    if not lo and not goneAt and self:TipOn("tipAuction") then
        if pr and (pr.count or 0) > 0 then
            row("Auction:", "|cffd4d4dcnone in last scan|r")
            scanRow = { "Last scan:", self:AgeText(pr.time) }
        end
    end
    if self.VendorLine and self:TipOn("tipVendorPrice") then self:VendorLine(tooltip, itemID, lo) end
    if scanRow then row(scanRow[1], scanRow[2]) end
    if saleRow then row(saleRow[1], saleRow[2]) end
    for _, m in ipairs(moreRows) do row(m[1], m[2]) end
    if shift and lo and self.SpeedLine and self:TipOn("tipSelling") then self:SpeedLine(tooltip, itemID) end
    -- then the detail
    local held = false
    if self.InventoryLines and self:TipOn("tipHold") then
        local ok, r = pcall(self.InventoryLines, self, tooltip, itemID)
        held = ok and r or false
    end
    if self.KeepLine then pcall(self.KeepLine, self, tooltip, id) end
    if self:TipOn("tipVendors") then
        local l, r = self:VendorSummary(itemID)
        if l then tooltip:AddDoubleLine(l, r or "") end
    end
    if self.CraftLine and self:TipOn("tipCraft") then
        local l, r = self:CraftLine(itemID)
        if l then tooltip:AddDoubleLine(l, r or "") end
    end
    if self.ExtraLines then self:ExtraLines(tooltip, itemID, lo) end
end

-- hook the game's tooltips once so items show Evertally's lines
function M:HookTooltips()
    if self.tipHooked or (ns.Off and ns.Off("tooltip")) then return end
    if self.HookBagTip then self:HookBagTip() end
    local TDP, ET = _G.TooltipDataProcessor, _G.Enum and Enum.TooltipDataType
    if TDP and TDP.AddTooltipPostCall and ET and ET.Item then
        self.tipHooked = true
        TDP.AddTooltipPostCall(ET.Item, function(tooltip, data)
            local ok = pcall(function()
                if _G.issecretvalue and data and issecretvalue(data.id) then return end
                if tooltip and (tooltip == _G.GameTooltip or tooltip == _G.ItemRefTooltip or tooltip.IsForbidden == nil or not tooltip:IsForbidden()) and data and data.id then
                    M:TooltipLine(tooltip, data.id)
                end
            end)
            return ok
        end)
    end
end

---------------------------------------------------------------------
-- The Scan button on the auction house window
---------------------------------------------------------------------
function M:PaintButton()
    pcall(self.PaintProgress, self)
    local b = self.button
    if not b then return end
    local p = self:Prices()
    -- the game allows one full scan per 15 minutes for the whole account: show the countdown instead of a button that refuses
    local wait = (not self.scan) and p and p.time and p.time > 0 and (p.time + gap(p) - now()) or 0
    if self.scan then b:SetLabel("Scanning...")
    elseif wait > 0 then b:SetLabel(("Wait %d:%02d"):format(floor(wait / 60), floor(wait % 60)))
    else b:SetLabel("Scan") end
    if wait > 0 and self.isOpen and not self.tickPending and C_Timer and C_Timer.After then
        self.tickPending = true
        C_Timer.After(1, function() self.tickPending = false; if self.isOpen then self:PaintButton() end end)
    end
    b.status = p and p.time and p.time > 0 and ("Last scan: " .. ago(p.time) .. (p.by and (" by " .. p.by) or "") .. ", " .. (p.count or 0) .. " items.") or "No scan saved yet."
    if self.PaintPanel then self:PaintPanel() end
end

-- a small card at the top of the auction house window:
--   * never scanned: "press Scan prices once" (shown until the first scan is saved or you dismiss it)
--   * last scan older than the reminder setting (3 hours by default): a nudge with Scan and Ignore (ignored until the next scan).
--     It only reminds; a scan always starts from your own click.
function M:FirstTimeNotice()
    local AH = _G.AuctionHouseFrame
    if not AH then return end
    local p = self:Prices()
    local last = p and p.time and p.time > 0 and p.time or nil
    local mode
    if not last then
        if not self.db.welcomed then mode = "first" end
    else
        self.db.welcomed = true
        local age = ((_G.time and _G.time()) or 0) - last
        local limit = (tonumber(self.db.scanRemind) or 3) * 3600
        if limit > 0 and age > limit and self.db.ignoredScan ~= last then mode = "stale"; self.staleAge = age end
    end
    if not mode then if self.welcome then self.welcome:Hide() end; return end
    if not self.welcome then
        local H = ns.Hub
        local c = (H and H.Card) and H.Card(AH, 320, 118) or CreateFrame("Frame", nil, AH)
        c:SetPoint("TOPRIGHT", AH, "TOPRIGHT", -34, -30)
        if c.SetFrameStrata then c:SetFrameStrata("FULLSCREEN_DIALOG") end
        if c.SetFrameLevel then c:SetFrameLevel(210) end
        ns.navHud = ns.navHud or {}; ns.navHud[c] = true
        c.t = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        c.t:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -10)
        c.t:SetTextColor(0.91, 0.70, 0.31)
        c.b = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.b:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -30); c.b:SetWidth(290); c.b:SetJustifyH("LEFT")
        c.ok = ns.Widgets.Button(c, "Got it", 70, function()
            if M.welcomeMode == "stale" then
                local pr = M:Prices(); M.db.ignoredScan = pr and pr.time or 0
            else M.db.welcomed = true end
            c:Hide()
        end)
        c.ok:SetHeight(20); c.ok:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -10, 8)
        c.scan = ns.Widgets.Button(c, "Scan", 70, function()
            c:Hide()
            -- show the scan where you can see it: open the Evertally tab first, then start
            if M.ShowPanel then pcall(M.ShowPanel, M) end
            M:StartScan()
        end)
        c.scan:SetHeight(20); c.scan:SetPoint("RIGHT", c.ok, "LEFT", -6, 0)
        self.welcome = c
    end
    local c = self.welcome
    self.welcomeMode = mode
    if mode == "first" then
        c.t:SetText("Welcome to Ledger")
        c.b:SetText("Press |cffe8b34fScan|r (bottom left of the Evertally tab) once so Ledger can learn what things cost. It only reads the list: it never buys, bids or posts. The more often you scan, the better its tips get.")
        c.ok:SetLabel("Got it"); c.scan:Hide()
    else
        local h = math.floor((self.staleAge or 0) / 3600)
        local ago = h >= 48 and (math.floor(h / 24) .. " days") or (h >= 1 and (h .. (h == 1 and " hour" or " hours")) or (math.floor((self.staleAge or 0) / 60) .. " minutes"))
        c.t:SetText(h >= 24 and "Prices may be out of date" or "Time for a fresh scan?")
        c.b:SetText(("Your last scan was about %s ago. Prices, profit and tips get less accurate as it ages. Ignore this and Ledger keeps using the old prices until your next scan."):format(ago))
        c.ok:SetLabel("Ignore"); c.scan:Show()
    end
    c:Show()
end

function M:OnEvent(event, ...)
    M.seen[event] = (M.seen[event] or 0) + 1
    if event == "AUCTION_HOUSE_SHOW" then
        M.isOpen = true
        pcall(M.FirstTimeNotice, M)
        if M.MakePanel then M:MakePanel(); M:MakeTab() end
        if M.tab then M.tab:Show() end
        M:PaintButton()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        M.isOpen = false
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        M:OnListReady()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        M:OnBrowse()
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED" then
        pcall(M.OnLive, M, event, ...)
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        if M.scan and M.scan.mode == "browse" then M:Fail("The auction house refused the list request. Nothing was saved.") end
    end
end

function M:OnEnable()
    self:HookTooltips()
    if self.StartCollectors then self:StartCollectors() end
    self.watcher = self.watcher or CreateFrame("Frame")
    self.watcher:SetScript("OnEvent", function(_, event, ...) M:OnEvent(event, ...) end)
    self.registered, self.rejected = {}, {}
    for _, e in ipairs(WATCH) do
        if pcall(self.watcher.RegisterEvent, self.watcher, e) then
            self.registered[#self.registered + 1] = e
        else
            self.rejected[#self.rejected + 1] = e
        end
    end
end

function M:OnDisable()
    if self.StopCollectors then self:StopCollectors() end
    if self.watcher then self.watcher:UnregisterAllEvents() end
    self.scan = nil
    self:StopTicker()
    if self.button then self.button:Hide() end
    if self.toast and not self.scan then self.toast:Hide() end
    if self.HidePanel then self:HidePanel() end
    if self.tab then self.tab:Hide() end
end

-- lines about the last scan for the Auctions report
function M:LastScanLines(add)
    add("|cffe8b34fLast scan|r")
    local p = self:Prices()
    add(("saved for %s: %d items, scanned %s%s"):format(self:Key(), p and p.count or 0, ago(p and p.time), p and p.by and (" by " .. p.by) or ""))
    if p and p.capSuspect then add("WARNING: the game's list was still growing when the scan ended, so some items may be missing or undercounted") end
    local acc = self:AccuracyText()
    add(acc or "accuracy check: none yet (open items in the game's Buy or Sell tab within 20 minutes of a scan)")
    local cc = p and p.chk
    for _, b in ipairs(cc and cc.bad or {}) do
        add(("  mismatch%s: item %s scan %s (%s for sale, %s listings), live %s (%s for sale, %s listings)%s"):format(b.late and " (older scan)" or "", tostring(b.id), money(b.scan), tostring(b.scanQty or "?"), tostring(b.scanN or "?"), money(b.live), tostring(b.liveQty or "?"), tostring(b.liveN or "?"), b.mode and (" (buyout read as " .. (b.mode == "unit" and "price of ONE item" or "price of the WHOLE stack") .. ")") or ""))
    end
    add(("live looks this session: %d (items you opened in the game's Buy or Sell tab, kept as fresh prices)"):format(self.liveCount or 0))
    local hn, hp = 0, 0
    for _, list in pairs(p and p.hist or {}) do hn = hn + 1; hp = hp + #list / 3 end
    add(("scans saved: %d (first %s)"):format((p and p.scans) or 0, p and p.firstScan and date("%Y-%m-%d %H:%M", p.firstScan) or "unknown"))
    if self.LedgerProbe then self:LedgerProbe(add) end
    add(("history: %d items, %d points in total (keeps %s days)"):format(hn, hp, tostring(self.db and self.db.historyDays or 60)))
    if self.scan then add(("scan running: phase %s, row %s of %s"):format(tostring(self.scan.phase), tostring(self.scan.i or 0), tostring(self.scan.n or "?"))) end
    local lf = self.db and self.db.lastFull
    if lf then
        add(("last full scan (kept across reloads): %s ago; the game listed %s rows, %d had a buyout and were read, %d skipped; %d different items seen, %d older prices kept for items that scan did not show; arrived by %s after %s s; buyout read as %s"):format(
            ago(lf.at):gsub(" ago", ""), tostring(lf.listed), lf.rows or 0, lf.skipped or 0, lf.seen or 0, lf.kept or 0, tostring(lf.how), tostring(lf.waited), lf.unit == "unit" and "price of ONE item" or "price of the WHOLE stack"))
    end
    local l = self.last
    if l then
        if l.ok then
            add(("this session: method %s, %d rows read, %d skipped, %d items saved, %.1f s%s"):format(tostring(l.mode), l.rows or 0, l.skipped or 0, l.items or 0, l.secs or 0, l.note and (" (" .. l.note .. ")") or ""))
            if l.mode == "full" then
                add(("  full list: arrived by %s after %s s; buyout read as %s (checked from the data: %d items agree with 'stack total', %d with 'per item'); another addon asked for the list this visit: %s"):format(
                    tostring(l.how), tostring(floor(l.waited or 0)), l.unitMode == "unit" and "the price of ONE item" or "the price of the WHOLE stack", l.vTotal or 0, l.vUnit or 0, l.foreign and "yes" or "no"))
            end
            for _, sm in ipairs(l.samples or {}) do
                if sm.kind == "browse" then
                    add(("  sample (compare with the auction house price column): item %s, %s for sale, lowest %s"):format(tostring(sm.id), tostring(sm.qty), money(sm.minPrice)))
                else
                    add(("  sample (check against the auction house): item %s, stack of %d, raw buyout %s -> %s each if the raw buyout is per stack"):format(
                        tostring(sm.id), sm.count, money(sm.buyout), money(floor(sm.buyout / sm.count + 0.5))))
                end
            end
        else
            add("this session: " .. tostring(l.msg))
        end
    else
        add("no scan this session")
    end
end

-- the Auctions report: what this client's auction API offers and how the last scans went
function M:Probe()
    local L = {}
    local function add(s) L[#L + 1] = s end
    add("|cffe8b34fLedger (auctions): what this client has|r")
    self:LastScanLines(add)
    do   -- the auction window's own tabs and ours (read-only look at the frame)
        local AH = _G.AuctionHouseFrame
        if AH then
            add(("AuctionHouseFrame: %.0f x %.0f, shown %s. Evertally tab: %s%s"):format(AH:GetWidth() or 0, AH:GetHeight() or 0, yn(AH:IsShown()), yn(self.tab),
                self.tab and (", tab type " .. tostring(self.tab:GetObjectType() or "?") .. ", own tabs found " .. tostring(self.ownTabCount or 0)) or ""))
            local n = 0
            for _, c in ipairs({ AH:GetChildren() }) do
                pcall(function()
                    if c.GetObjectType and c:GetObjectType() == "Button" and c.GetText and (c:GetText() or "") ~= "" and n < 12 then
                        n = n + 1
                        add(("  button \"%s\" name %s, bottom %.0f (frame bottom %.0f), id %s"):format(c:GetText(), tostring(c:GetName() or "?"), c:GetBottom() or 0, AH:GetBottom() or 0, tostring(c:GetID() or 0)))
                    end
                end)
            end
        end
    end
    add(("Auction house open right now: %s.  Frames: AuctionHouseFrame %s, AuctionFrame %s"):format(yn(self.isOpen), yn(_G.AuctionHouseFrame), yn(_G.AuctionFrame)))
    local C = _G.C_AuctionHouse
    add("C_AuctionHouse (modern API): " .. (type(C) == "table" and "present" or "|cffff6060absent|r"))
    if type(C) == "table" then
        local names = {
            "SendBrowseQuery", "GetBrowseResults", "HasFullBrowseResults", "RequestMoreBrowseResults", "ReplicateItems",
            "GetNumReplicateItems", "GetReplicateItemInfo", "GetReplicateItemLink", "SendSearchQuery", "SendSellSearchQuery",
            "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo", "GetNumItemSearchResults", "GetItemSearchResultInfo",
            "GetItemKeyInfo", "MakeItemKey", "GetItemCommodityStatus", "IsThrottledMessageSystemReady", "GetAvailablePostCount",
            "QueryOwnedAuctions", "GetNumOwnedAuctions", "GetOwnedAuctionInfo", "GetCancelCost", "GetItemKeyFromItem",
        }
        local have, miss = {}, {}
        for _, n in ipairs(names) do
            if type(C[n]) == "function" then have[#have + 1] = n else miss[#miss + 1] = n end
        end
        add("  present: " .. (#have > 0 and table.concat(have, ", ") or "none"))
        add("  missing: " .. (#miss > 0 and table.concat(miss, ", ") or "none"))
        if self.isOpen then
            local function try(label, fn, ...)
                if type(fn) ~= "function" then return end
                local ok, v = pcall(fn, ...)
                add(("  now: %s = %s"):format(label, ok and tostring(v) or ("error " .. tostring(v))))
            end
            try("IsThrottledMessageSystemReady()", C.IsThrottledMessageSystemReady)
            try("GetNumReplicateItems()", C.GetNumReplicateItems)
            try("HasFullBrowseResults()", C.HasFullBrowseResults)
        end
    end
    local legacy = { "QueryAuctionItems", "GetNumAuctionItems", "GetAuctionItemInfo", "GetAuctionItemLink", "CanSendAuctionQuery", "GetAuctionItemTimeLeft" }
    local have = {}
    for _, n in ipairs(legacy) do if type(_G[n]) == "function" then have[#have + 1] = n end end
    add(("legacy auction calls: %d of %d present%s"):format(#have, #legacy, #have > 0 and (" (" .. table.concat(have, ", ") .. ")") or ""))
    add(("price helpers: GetItemInfo %s, C_Item.GetItemInfo %s, GetItemInfoInstant %s, GetCoinTextureString %s, GetMoney %s"):format(
        yn(_G.GetItemInfo), yn(C_Item and C_Item.GetItemInfo), yn(_G.GetItemInfoInstant), yn(_G.GetCoinTextureString), yn(_G.GetMoney)))
    do
        local id = 2589   -- Linen Cloth, only used to check that item info carries an icon
        local ok, name, _, quality, _, _, _, _, _, _, icon = pcall(function() return C_Item.GetItemInfo(id) end)
        local okI, tex = pcall(function() return C_Item.GetItemIconByID(id) end)
        if ns.Auction.DEReport then
            add("disenchant materials (the names must match what the item numbers really are):")
            for _, l in ipairs(ns.Auction:DEReport()) do add(l) end
        end
        if ns.Auction.InvReport then
            add("where your items are (saved per character):")
            local oki, lines = pcall(ns.Auction.InvReport, ns.Auction)
            if oki and lines then for _, l in ipairs(lines) do add(l) end else add("  failed: " .. tostring(lines)) end
        end
        if ns.Auction.BagItems then
            local okb, list = pcall(ns.Auction.BagItems, ns.Auction)
            if okb and type(list) == "table" then
                add("bag rows (first 8): id | name (length, secret?) | quality type/secret | link type/secret | game name type")
                for i = 1, math.min(8, #list) do
                    local r = list[i]
                    local sec = _G.issecretvalue
                    local okg, gn = pcall(C_Item.GetItemInfo, r.id)
                    add(("  %s | %q (%d, %s) | %s/%s | %s/%s | %s"):format(tostring(r.id), tostring(r.name), #tostring(r.name or ""), tostring(sec and sec(r.name) or false),
                        type(r.quality), tostring(sec and sec(r.quality) or false), type(r.link), tostring(sec and sec(r.link) or false), okg and type(gn) or "error"))
                end
            end
        end
        do
            local pg = ns.Auction.panel and ns.Auction.panel.pages and ns.Auction.panel.pages.bags
            local L = pg and pg.list
            if L and L.rows then
                add(("name text came back blank %d times, still blank after a second try %d times"):format(ns.Auction.blankHits or 0, ns.Auction.blankStill or 0))
                add("bags list rows as drawn: row | name text (string width, frame width) | alpha | shown | strata/level | parent")
                for i = 1, math.min(8, #L.rows) do
                    local row = L.rows[i]
                    local lf = row and row.left
                    if lf then
                        local okT, txt = pcall(lf.GetText, lf)
                        local okW, sw = pcall(lf.GetStringWidth, lf)
                        local okF, fw = pcall(lf.GetWidth, lf)
                        add(("  %d | %q (%s, %s) | %s | %s | %s/%s | %s"):format(i, tostring(okT and txt or "?"), tostring(okW and sw or "?"), tostring(okF and fw or "?"),
                            tostring((lf.GetAlpha and lf:GetAlpha())), tostring((lf:IsShown())), tostring((row:GetFrameStrata())), tostring((row:GetFrameLevel())), tostring((row:GetParent() and row:GetParent():GetName() or "?"))))
                    end
                end
            end
        end
        add(("item name loading: RequestLoadItemDataByID %s, GET_ITEM_INFO_RECEIVED %s; saved names %d"):format(yn(C_Item and C_Item.RequestLoadItemDataByID), (ns.Auction.panel and ns.Auction.panel.loader) and "listening" or "not listening", (function() local p = ns.Auction:Prices(); local n = 0; for _ in pairs(p and p.names or {}) do n = n + 1 end; return n end)()))
        add(("item icons: GetItemInfo(%d) name %s, quality %s, icon %s; GetItemIconByID %s"):format(id, tostring(ok and name or "none"), tostring(ok and quality or "none"), tostring(ok and icon or "none"), tostring(okI and tex or "none")))
    end
    do
        local C = _G.C_TradeSkillUI
        local want = { "GetAllRecipeIDs", "GetRecipeInfo", "GetRecipeSchematic", "GetRecipeNumReagents", "GetRecipeReagentInfo", "GetRecipeItemLink", "GetRecipeReagentItemLink", "GetTradeSkillLine", "GetBaseProfessionInfo", "IsTradeSkillReady" }
        local have, miss = {}, {}
        for _, n in ipairs(want) do if C and type(C[n]) == "function" then have[#have + 1] = n else miss[#miss + 1] = n end end
        add("professions (C_TradeSkillUI): " .. (type(C) == "table" and "present" or "|cffff6060absent|r") .. "; has " .. (#have > 0 and table.concat(have, ", ") or "none") .. "; missing " .. (#miss > 0 and table.concat(miss, ", ") or "none"))
        local legacyT = {}
        for _, n in ipairs({ "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillReagentInfo", "GetTradeSkillItemLink", "GetTradeSkillReagentItemLink", "GetTradeSkillNumReagents" }) do
            if type(_G[n]) == "function" then legacyT[#legacyT + 1] = n end
        end
        add("profession legacy calls: " .. (#legacyT > 0 and table.concat(legacyT, ", ") or "none"))
        local mer = {}
        for _, n in ipairs({ "GetMerchantNumItems", "GetMerchantItemInfo", "GetMerchantItemLink", "GetMerchantItemCostInfo", "CanMerchantRepair" }) do
            if type(_G[n]) == "function" then mer[#mer + 1] = n end
        end
        local cm = _G.C_MerchantFrame
        add("merchant calls: " .. (#mer > 0 and table.concat(mer, ", ") or "none") .. "; C_MerchantFrame " .. (type(cm) == "table" and "present" or "no") .. "; MerchantFrame " .. yn(_G.MerchantFrame))
        local function has(tbl, list)
            local h, m = {}, {}
            for _, n in ipairs(list) do if tbl and type(tbl[n]) == "function" then h[#h + 1] = n else m[#m + 1] = n end end
            return table.concat(h, ", "), table.concat(m, ", ")
        end
        local mh, mm = has(_G, { "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxItem", "GetInboxItemLink", "GetInboxInvoiceInfo", "GetInboxText", "TakeInboxItem", "TakeInboxMoney", "AutoLootMailItem" })
        add("mail (global): has " .. (mh ~= "" and mh or "none") .. "; missing " .. (mm ~= "" and mm or "none"))
        local cmh, cmm = has(_G.C_Mail, { "GetInboxNumItems", "GetInboxHeaderInfo", "GetInboxItem", "GetInboxInvoiceInfo", "GetInboxItemLink", "HasInboxMoney", "CanCheckInbox" })
        add("mail (C_Mail " .. (type(_G.C_Mail) == "table" and "present" or "absent") .. "): has " .. (cmh ~= "" and cmh or "none") .. "; missing " .. (cmm ~= "" and cmm or "none"))
        local ch, cm2 = has(_G.C_Container, { "GetContainerItemInfo", "GetContainerItemLink", "UseContainerItem", "GetContainerNumSlots", "GetContainerItemID" })
        add("bags (C_Container " .. (type(_G.C_Container) == "table" and "present" or "absent") .. "): has " .. (ch ~= "" and ch or "none") .. "; missing " .. (cm2 ~= "" and cm2 or "none"))
        local lh, lm = has(_G, { "GetNumLootItems", "GetLootSlotInfo", "GetLootSlotLink", "hooksecurefunc", "GetMerchantItemMaxStack", "GetBuybackItemInfo", "GetNumBuybackItems", "GetSellValue", "IsSpellKnown", "GetSpellInfo", "CastSpellByName" })
        add("loot/other: has " .. (lh ~= "" and lh or "none") .. "; missing " .. (lm ~= "" and lm or "none") .. "; C_Spell " .. (type(_G.C_Spell) == "table" and "present" or "absent") .. "; C_SpellBook " .. (type(_G.C_SpellBook) == "table" and "present" or "absent"))
        local okp, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11 = pcall(function() return C_Item.GetItemInfo(2589) end)
        add(("vendor sell price: GetItemInfo(2589) returns %s values, sellPrice (11th) = %s"):format(okp and "its" or "no", tostring(okp and a11 or "none")))
        local lib = _G.LibQuestieDB
        local okv, vv = pcall(function() return lib and lib.Item and lib.Item.Get(2589, "vendors") end)
        add("QuestieDB item vendors for 2589: " .. (okv and type(vv) == "table" and (#vv .. " vendors") or "none") .. "; item names from QuestieDB: " .. (select(2, pcall(function() return lib.Item.Get(2589, "name") end)) or "none"))
    end
    add(("tooltip hooks: GameTooltip %s, TooltipDataProcessor %s, GameTooltip:HookScript OnTooltipSetItem usable %s"):format(
        yn(_G.GameTooltip), yn(_G.TooltipDataProcessor), yn(_G.GameTooltip and _G.GameTooltip.HookScript)))
    local seen = {}
    for e, n in pairs(self.seen) do seen[#seen + 1] = e .. " x" .. n end
    table.sort(seen)
    add("events seen so far: " .. (#seen > 0 and table.concat(seen, ", ") or "none yet (open the auction house, browse a bit, then run this again)"))
    if self.rejected and #self.rejected > 0 then add("events this client does not know: " .. table.concat(self.rejected, ", ")) end
    if not self.isOpen then add("Tip: the most useful report is the one taken while the auction house window is open.") end
    add("|cffe8b34fAuction window structure (for the Evertally tab)|r")
    local ah = _G.AuctionHouseFrame
    if not ah then
        add("AuctionHouseFrame is not loaded yet (open the auction house, then run this again).")
    else
        local function keys(t, want)
            local r = {}
            for k, v in pairs(t) do
                if want(k, v) then r[#r + 1] = tostring(k) end
            end
            table.sort(r)
            return r
        end
        add(("size %dx%d, strata %s, level %s"):format(floor(ah:GetWidth() + 0.5), floor(ah:GetHeight() + 0.5), tostring((ah:GetFrameStrata())), tostring((ah:GetFrameLevel()))))
        local fn = keys(ah, function(k, v) return type(v) == "function" and type(k) == "string" and (k:find("Tab") or k:find("DisplayMode")) end)
        add("tab / display functions on the frame: " .. (#fn > 0 and table.concat(fn, ", ") or "none"))
        local tabs = ah.Tabs or ah.tabs
        if type(tabs) ~= "table" then tabs = nil end
        add(("Tabs table: %s%s, numTabs %s, selected tab %s"):format(tabs and "yes" or "NO", tabs and (" (" .. #tabs .. " entries)") or "", tostring(ah.numTabs), tostring((ah.selectedTab or (ah.GetTab and (ah:GetTab()))) or "?")))
        if type(tabs) == "table" then
            for i, tb in ipairs(tabs) do
                local nm = tb.GetName and tb:GetName() or "?"
                local tx = tb.GetText and tb:GetText() or (tb.Text and tb.Text.GetText and tb.Text:GetText()) or "?"
                add(("  tab %d: %s \"%s\" id %s"):format(i, tostring(nm), tostring(tx), tostring((tb.GetID and (tb:GetID())) or "?")))
            end
        end
        local kids = {}
        for _, ch in ipairs({ ah:GetChildren() }) do
            local nm = ch.GetName and ch:GetName()
            local o = ch.GetObjectType and ch:GetObjectType() or "?"
            kids[#kids + 1] = ((nm and nm ~= "") and nm or "(unnamed)") .. ":" .. o
        end
        add(("children (%d): %s"):format(#kids, table.concat(kids, ", ")))
        local sub = keys(ah, function(k, v) return type(v) == "table" and type(k) == "string" and v.GetObjectType end)
        add("named sub-frames: " .. (#sub > 0 and table.concat(sub, ", ") or "none"))
        add(("TSM tab present: %s, Auctionator tab present: %s, AuctionHouseFrameDisplayMode: %s"):format(yn(_G.TSMAuctionTab or _G.TSMAHTab), yn(_G.AuctionatorTabs_Auctionator or _G.Auctionator), yn(_G.AuctionHouseFrameDisplayMode)))
    end
    return L
end

-- /et ah commands: price lookup, scan, report
function M:Command(arg)
    arg = tostring(arg or "")
    local what = arg:match("^[Pp][Rr][Ii][Cc][Ee]%s+(.+)$")
    if what then
        local lo, typ, qty, n, t = self:GetPrice(what)
        if not lo then
            chat("No saved price for that item. Scan at the auction house first (it must have been for sale then); use /et ah price [shift-click an item].")
        else
            chat(("%s: lowest %s, typical %s, %s for sale%s (scanned %s)."):format(what, money(lo), money(typ), tostring(qty), n and (" in " .. n .. " auctions") or "", ago(t)))
        end
        return
    end
    for _, l in ipairs(self:Probe()) do print(l) end
end
