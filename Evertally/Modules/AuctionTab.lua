-- Evertally tab for the auction house: scan control, item search, price history chart.
-- Read-only. It only shows data saved by the Auctions module; it never queries, buys, bids or posts.
local _, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = ns.Auction
if not M then return end

local floor, max, min = math.floor, math.max, math.min
local ACCENT = { 0.91, 0.70, 0.31 }
local MAXBARS = 60

local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end

local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff", "00ccff" }
-- name, icon texture, quality for an item the game has seen (nil parts when it has not)
local function itemInfo(id)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, name, _, quality, _, _, _, _, _, _, icon = pcall(C_Item.GetItemInfo, id)
    if not ok or type(name) ~= "string" or name == "" or (_G.issecretvalue and issecretvalue(name)) then return nil end
    if _G.issecretvalue and ((icon and issecretvalue(icon)) or (quality and issecretvalue(quality))) then icon, quality = nil, nil end
    if not icon and C_Item.GetItemIconByID then
        local ok2, tex = pcall(C_Item.GetItemIconByID, id)
        if ok2 then icon = tex end
    end
    return name, icon, quality
end

-- the game's own name first, then the names saved from earlier scans, bags and tooltips, then the quest database
local function itemName(id)
    local n
    if C_Item and C_Item.GetItemInfo then
        local ok, name = pcall(C_Item.GetItemInfo, id)
        if ok and type(name) == "string" and name ~= "" and not (_G.issecretvalue and issecretvalue(name)) then n = name end
    end
    if n then return n end
    local pr = M.Prices and M:Prices()
    local saved = pr and pr.names and pr.names[id]
    if type(saved) == "string" and saved ~= "" and not (_G.issecretvalue and issecretvalue(saved)) then return saved end
    if saved ~= nil and pr and pr.names then pr.names[id] = nil end      -- a blank or unreadable saved name is thrown away
    local lib = _G.LibQuestieDB
    if lib and lib.Item and lib.Item.Get then
        local ok, nm = pcall(lib.Item.Get, id, "name")
        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
    return nil
end

function M:ItemName(id) return itemName(id) end

-- remember a name for good (saved with the price data) so it never shows as a number again
function M:RememberName(id, name)
    if not (id and type(name) == "string" and name ~= "") or (_G.issecretvalue and issecretvalue(name)) then return end
    local pr = self.Prices and self:Prices()
    if not pr then return end
    pr.names = pr.names or {}
    local old = pr.names[id]
    if not (type(old) == "string" and old ~= "") then pr.names[id] = name end
end

-- build the list shown on the left; returns list, caption
function M:PanelItems(filter)
    local p = self:Prices()
    local out = {}
    if not p or not p.items then return out, "No scan saved yet" end
    filter = (filter or ""):lower()
    local caption
    if filter == "" then
        for id, list in pairs(p.hist or {}) do
            if #list >= 6 and p.items[id] then out[#out + 1] = { id = id, n = #list / 3 } end
        end
        if #out > 0 then
            table.sort(out, function(a, b) return a.n > b.n end)
            caption = "Items with price history"
        else
            -- nothing has more than one scan yet: show the highest priced items so the list is not empty
            for id, e in pairs(p.items) do
                if (e[1] or 0) > 0 then out[#out + 1] = { id = id, price = e[1] } end
            end
            table.sort(out, function(a, b) return a.price > b.price end)
            for i = #out, 301, -1 do out[i] = nil end
            caption = "Highest priced items (history needs more scans)"
        end
    else
        local num = tonumber(filter) or tonumber((filter:match("item:(%d+)")))
        local names = self.nameLower or {}
        for id, low in pairs(names) do
            if low:find(filter, 1, true) then
                out[#out + 1] = { id = id, name = self.nameShow[id] }
                if #out >= 400 then break end
            end
        end
        if num and p.items[num] then
            local dup
            for _, r in ipairs(out) do if r.id == num then dup = true end end
            if not dup then table.insert(out, 1, { id = num }) end
        end
        table.sort(out, function(a, b) return (a.name or "") < (b.name or "") end)
        local idx = self.indexDone and "" or (" (reading item names: " .. floor((self.indexPos or 0) / max(1, #(self.idList or {})) * 100) .. "%)")
        local left, total = self:LoadProgress()
        if self.indexDone and left then idx = (" - still learning item names (" .. left .. " left); results grow as they load") end
        if self.indexDone and not left and not self:CanLoadNames() then idx = " (this client cannot load unseen item names)" end
        caption = #out .. " match" .. (#out == 1 and "" or "es") .. idx
    end
    local asked = 0
    for _, r in ipairs(out) do
        r.name = r.name or itemName(r.id)
        if r.name then self:RememberName(r.id, r.name) end
        if not r.name then
            r.name = "item " .. r.id
            -- what you can see right now is loaded first, so the list fills in as you look at it
            if asked < 60 and C_Item and C_Item.RequestLoadItemDataByID and not (self.loadSent and self.loadSent[r.id]) then
                asked = asked + 1
                self.loadSent = self.loadSent or {}
                self.loadSent[r.id] = true
                pcall(C_Item.RequestLoadItemDataByID, r.id)
            end
        end
    end
    return out, caption
end

-- Item names are read in the background a few hundred per frame, so typing in the search box never stalls.
function M:StartIndex()
    local p = self:Prices()
    if not p or not p.items then return end
    if self.indexFor == p.time and self.idList then return end
    self.indexFor = p.time
    self.idList = {}
    for id in pairs(p.items) do self.idList[#self.idList + 1] = id end
    p.names = p.names or {}
    self.names = p.names
    self.nameLower, self.nameShow = self.nameLower or {}, self.nameShow or {}
    self.loadQueue, self.loadPos, self.loadTotal, self.loadSent = nil, 1, 0, {}
    self.indexPos, self.indexDone, self.indexPass = 0, false, 1
end

-- build the item name search index a slice at a time so the game never stutters
function M:IndexStep(budget)
    if self.indexDone or not self.idList then return end
    local ids, lower, show = self.idList, self.nameLower, self.nameShow
    local pos, stop = self.indexPos, min(#ids, self.indexPos + budget)
    while pos < stop do
        pos = pos + 1
        local id = ids[pos]
        if not lower[id] then
            local saved = self.names and self.names[id]
            if not (type(saved) == "string" and saved ~= "") then saved = nil end
            local n = saved
            if not n then
                local lib = _G.LibQuestieDB
                if lib and lib.Item and lib.Item.Get then
                    local ok, nm = pcall(lib.Item.Get, id, "name")
                    if ok and type(nm) == "string" and nm ~= "" then n = nm end
                end
            end
            n = n or itemName(id)
            if n then
                lower[id] = n:lower(); show[id] = n
                if not saved and self.names then self.names[id] = n end
            end
        end
    end
    self.indexPos = pos
    if pos >= #ids then
        -- a second and third look later pick up names the game had not loaded yet
        if self.indexPass < 3 then
            self.indexPass = self.indexPass + 1
            self.indexPos = 0
            self.indexWait = 4
        else
            self.indexDone = true
        end
    end
end

-- The game only knows the name of an item it has seen. For the rest Evertally asks the game's own item
-- cache (the same thing hovering an item does), a few per second, and keeps the names it gets.
local LOAD_RATE = 0.1      -- seconds between requests
local LOAD_BATCH = 2

function M:CanLoadNames()
    return C_Item and C_Item.RequestLoadItemDataByID and true or false
end

-- ask the game for item names that are not loaded yet, a few at a time
function M:LoadStep(dt)
    if not (self.indexDone or (self.indexPass or 1) >= 2) or not self:CanLoadNames() then return end
    self.loadWait = (self.loadWait or 0) - dt
    if self.loadWait > 0 then return end
    self.loadWait = LOAD_RATE
    if not self.loadQueue then
        local q = {}
        for _, id in ipairs(self.idList or {}) do
            if not self.nameLower[id] then q[#q + 1] = id end
        end
        table.sort(q)
        self.loadQueue, self.loadPos, self.loadTotal = q, 1, #q
    end
    for _ = 1, LOAD_BATCH do
        local id = self.loadQueue[self.loadPos]
        if not id then break end
        self.loadPos = self.loadPos + 1
        if not self.nameLower[id] and not self.loadSent[id] then
            self.loadSent[id] = true
            pcall(C_Item.RequestLoadItemDataByID, id)
        end
    end
end

-- an item name arrived from the game: add it to the search index
function M:NameArrived(id)
    if not (id and self.nameLower) then return end
    if self.nameLower[id] then return end
    local n = itemName(id)
    if n then
        self.nameLower[id] = n:lower(); self.nameShow[id] = n
        if self.names then self.names[id] = n end
        if self.panel and self.panel:IsShown() then self.listDue = self.listDue or 1.0 end
    end
end

function M:LoadProgress()
    if not self.loadQueue or not self.loadTotal or self.loadTotal == 0 then return nil end
    local left = 0
    for i = self.loadPos, #self.loadQueue do if not self.nameLower[self.loadQueue[i]] then left = left + 1 end end
    if left == 0 and self.loadPos > #self.loadQueue then return nil end
    return left, self.loadTotal
end

function M:SelectItem(id)
    self.selected = id
    self:PaintDetail()
end

local function trendText(pct, days)
    if not pct then return "not enough history yet" end
    local col = pct > 1 and "|cffff8060" or (pct < -1 and "|cff60e080" or "|cffcccccc")
    return ("%s%+.0f%%|r over %.0f days"):format(col, pct, days)
end

function M:PaintDetail()
    local P = self.panel
    if not P then return end
    local id = self.selected
    local d = P.detail
    for i = 1, MAXBARS do d.bars[i]:Hide(); d.qbars[i]:Hide() end
    d.axisTop:SetText(""); d.axisBot:SetText(""); d.qTop:SetText(""); d.note:SetText("")
    if not id then
        d.title:SetText("Pick an item on the left"); d.icon:Hide()
        d.empty:SetText("Search by name or item number, or click an item in the list.\nEach scan adds a point to an item's history (scans within half an hour share one point), so the charts fill in over days.")
        d.vendors:Hide(); d.empty:Show(); d.cards:Hide(); d.trend:SetText("")
        d.gmsg:SetText(""); d.qmsg:SetText(""); d.vend:SetText("")
        return
    end
    d.empty:Hide(); d.cards:Show()
    local vlist = M:Vendors(id)
    if #vlist > 0 then d.vendors:SetLabel("Sold by (" .. #vlist .. ")"); d.vendors:Show() else d.vendors:Hide() end
    local nm, icon, q = itemInfo(id)
    nm = nm or itemName(id)
    if nm then self:RememberName(id, nm) end
    d.title:SetText(nm and ("|cff" .. (QUALITY[q or 1] or "ffffff") .. nm .. "|r") or ("Item " .. id))
    d.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark"); d.icon:Show()
    local low, typ, qty = self:GetPrice(id)
    local hs = self:History(id)
    if low then
        d.cards.v[1]:SetText(money(low))
        d.cards.v[2]:SetText(money(typ or low))
        d.cards.v[3]:SetText(ns.Format.Int and ns.Format.Int(qty or 0) or tostring(qty))
    else
        for i = 1, 3 do d.cards.v[i]:SetText("-") end
    end
    -- vendor price next to what the auction would leave after the cut, so the two can be compared at a glance
    local sell
    if C_Item and C_Item.GetItemInfo then
        local okS, _, _, _, _, _, _, _, _, _, _, sp = pcall(C_Item.GetItemInfo, id)
        if okS then sell = self.SellFor and self:SellFor(id, sp) or (type(sp) == "number" and sp or nil) end
    end
    if not sell and self.SellFor then sell = self:SellFor(id, nil) end
    local keep = low and math.floor(low * (1 - (self.Cut and self:Cut() or 0.05))) or nil
    local vtxt = (sell and sell > 0) and ("Vendor pays " .. money(sell)) or (sell == 0 and "Cannot be sold to a vendor" or "Vendor price not loaded yet")
    if keep then vtxt = vtxt .. "  -  AH leaves " .. money(keep) .. " after the cut" end
    d.vend:SetText("|cffaaaab4" .. vtxt .. "|r")
    local pct, days = self:Trend(id)
    d.trend:SetText("Trend: " .. (low and trendText(pct, days) or "not for sale at the last scan"))
    local n = #hs
    if n >= 2 then
        local a, b = hs[n - 1], hs[n]
        local drop = (a[3] or 0) - (b[3] or 0)
        local hrs = max(1, a[1] - b[1])
        if drop > 0 then
            d.note:SetText(("Supply fell by %d in %.0f h between the last two scans. Estimate only: it includes expired and cancelled auctions; an addon cannot see who bought."):format(drop, hrs))
        else
            d.note:SetText(("Supply did not fall between the last two scans (%+d)."):format(-drop))
        end
    else
        d.note:SetText("Scan again later to see how fast supply drains.")
    end
    if n < 2 then
        d.gmsg:SetText(n == 0 and "No saved history for this item yet." or "One scan saved so far. Scan again later; a chart needs at least two points.")
        d.qmsg:SetText("")
        if n == 0 then return end
    else
        d.gmsg:SetText(""); d.qmsg:SetText("")
    end
    local first = max(1, n - MAXBARS + 1)
    local lo, hi, qhi = math.huge, 0, 1
    for i = first, n do
        local v = hs[i][2]
        if v < lo then lo = v end
        if v > hi then hi = v end
        if (hs[i][3] or 0) > qhi then qhi = hs[i][3] end
    end
    if lo == hi then lo = max(0, lo - 1); hi = hi + 1 end
    local cnt = n - first + 1
    local gw, gh, qh = d.graphW, d.graphH, d.qH
    local bw = max(2, floor(gw / cnt) - 1)
    for k = 1, cnt do
        local pt = hs[first + k - 1]
        local h = max(2, floor((pt[2] - lo) / (hi - lo) * (gh - 4)) + 2)
        local b = d.bars[k]
        b:ClearAllPoints(); b:SetSize(bw, h)
        b:SetPoint("BOTTOMLEFT", d.graph, "BOTTOMLEFT", (k - 1) * (bw + 1), 0)
        b:Show()
        local q = d.qbars[k]
        q:ClearAllPoints(); q:SetSize(bw, max(1, floor((pt[3] or 0) / qhi * qh)))
        q:SetPoint("BOTTOMLEFT", d.qgraph, "BOTTOMLEFT", (k - 1) * (bw + 1), 0)
        q:Show()
    end
    d.axisTop:SetText(money(hi)); d.axisBot:SetText(money(lo))
    d.qTop:SetText(ns.Format.Int and ns.Format.Int(qhi) or tostring(qhi))
    local oldest = hs[first][1]
    d.span:SetText(("%d point%s, oldest %s ago"):format(cnt, cnt == 1 and "" or "s", oldest < 48 and (oldest .. " h") or (floor(oldest / 24) .. " days")))
end

function M:PaintPanel()
    local P = self.panel
    if not P then return end
    if self.page and self.page ~= "market" and self.LedgerRefresh then self:LedgerRefresh() end
    local p = self:Prices()
    self:PaintProgress()
end

function M:RefreshList()
    local P = self.panel
    if not P then return end
    local items, cap = self:PanelItems(P.search:GetText())
    P.list:SetItems(items)
    P.caption:SetText(cap or "")
    P.hint:SetShown((P.search:GetText() or "") == "")
end

local function section(P, W, x, y, w, text)
    local t = W.Header(P, text)
    t:SetPoint("TOPLEFT", P, "TOPLEFT", x, y)
    local line = P:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    line:SetPoint("TOPLEFT", P, "TOPLEFT", x, y - 16)
    line:SetSize(w, 1)
    return t
end

function M:MakePanel()
    if self.panel then return end
    local W = ns.Widgets
    local P = CreateFrame("Frame", nil, UIParent)
    P:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    P:SetSize(786, 446)
    P:SetFrameStrata("FULLSCREEN_DIALOG")
    P:SetFrameLevel(150)
    P:EnableMouse(true)
    P.bg = P:CreateTexture(nil, "BACKGROUND")
    P.bg:SetAllPoints(P)
    P.bg:SetColorTexture(0.06, 0.06, 0.09, 1)
    P:Hide()

    -- scan strip along the bottom: a clear Scan button, then a progress bar with a percent (or when the last scan was)
    local strip = CreateFrame("Frame", nil, P)
    strip:SetPoint("BOTTOMLEFT", P, "BOTTOMLEFT", 6, 12)     -- clear of the window's bottom border
    strip:SetPoint("BOTTOMRIGHT", P, "BOTTOMRIGHT", -6, 12)
    strip:SetHeight(32)
    strip:SetFrameLevel(P:GetFrameLevel() + 20)
    strip:EnableMouse(true)
    strip.bg = strip:CreateTexture(nil, "BACKGROUND")
    strip.bg:SetAllPoints(strip)
    strip.bg:SetColorTexture(0.03, 0.03, 0.05, 0.97)
    strip.line = strip:CreateTexture(nil, "BORDER")
    strip.line:SetPoint("TOPLEFT"); strip.line:SetPoint("TOPRIGHT"); strip.line:SetHeight(1)
    strip.line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.5)
    P.strip = strip
    P.scan = W.Button(strip, "Scan", 120, function() M:StartScan() end)
    P.scan:SetHeight(24)
    P.scan:SetFrameLevel(strip:GetFrameLevel() + 5)
    P.scan:SetPoint("LEFT", strip, "LEFT", 8, 0)
    P.scan:SetTip("Scan prices", "Reads the auction list and saves the cheapest and typical price of every item on this PC. Read-only: never buys, bids or posts. A tone plays when it is done.")
    local bar = CreateFrame("StatusBar", nil, strip)
    bar:SetPoint("LEFT", P.scan, "RIGHT", 10, 0)
    bar:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
    bar:SetHeight(20)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.95, 0.68, 0.18, 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar.edge = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    bar.edge:SetPoint("TOPLEFT", -1, 1); bar.edge:SetPoint("BOTTOMRIGHT", 1, -1)
    bar.edge:SetColorTexture(ACCENT[1] * 0.6, ACCENT[2] * 0.6, ACCENT[3] * 0.6, 1)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints(bar)
    bar.bg:SetColorTexture(0.08, 0.07, 0.09, 1)
    bar.txt = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bar.txt:SetPoint("LEFT", bar, "LEFT", 8, 0)
    bar.txt:SetShadowColor(0, 0, 0, 1); bar.txt:SetShadowOffset(1, -1)
    bar.pct = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    bar.pct:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
    bar.pct:SetShadowColor(0, 0, 0, 1); bar.pct:SetShadowOffset(1, -1)
    P.bar = bar

    -- top strip: title, status, scan
    local head = W.Label(P, "Ledger", "GameFontNormalLarge")
    head:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    head:SetPoint("TOPLEFT", P, "TOPLEFT", 12, -10)
    P.status = P.bar.txt
    local rule = P:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 1, 1, 0.08)
    rule:SetPoint("TOPLEFT", P, "TOPLEFT", 8, -38)
    rule:SetPoint("TOPRIGHT", P, "TOPRIGHT", -8, -38)
    rule:SetHeight(1)

    -- Market page: everything below lives in one frame so the other pages can replace it
    local mk = CreateFrame("Frame", nil, P)
    mk:SetAllPoints(P)
    P.market = mk
    -- left: search and list
    section(mk, W, 12, -46, 296, "Items")
    P.search = W.EditBox(mk, 296, function() return "" end, function() M:RefreshList() end)
    P.search:SetPoint("TOPLEFT", P, "TOPLEFT", 12, -70)
    P.search:SetScript("OnTextChanged", function() M.listDue = 0.2 end)
    P.hint = W.Label(P.search, "Search by name or item number")
    P.hint:SetPoint("LEFT", P.search, "LEFT", 6, 0)
    P.hint:SetTextColor(0.5, 0.5, 0.55)
    P.caption = W.Label(mk, "")
    P.caption:SetPoint("TOPLEFT", P, "TOPLEFT", 12, -96)
    P.caption:SetWidth(296)
    P.caption:SetJustifyH("LEFT")
    P.caption:SetTextColor(0.65, 0.65, 0.7)
    P.list = W.List(mk, 296, 24 * 20, {
        rowHeight = 20,
        render = function(row, it)
            local _, icon, q = itemInfo(it.id)
            if not icon and C_Item and C_Item.GetItemIconByID then
                local okI, tex = pcall(C_Item.GetItemIconByID, it.id)
                if okI then icon = tex end
            end
            if not row.icon then
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(16, 16)
                row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
            end
            if icon then row.icon:SetTexture(icon) else row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
            row.icon:Show()
            local col = QUALITY[q or 1] or "ffffff"
            row.left:SetText("|cff" .. col .. it.name .. "|r")
            local e = M:GetPrice(it.id)
            row.right:SetText(e and money(e) or "")
            row.left:ClearAllPoints()
            row.left:SetPoint("LEFT", row, "LEFT", 24, 0)
            row.left:SetPoint("RIGHT", row, "RIGHT", -96, 0)
            row.hl:SetColorTexture(1, 1, 1, (M.selected == it.id) and 0.15 or 0)
        end,
        rightClick = true,
        onClick = function(it, button, row)
            M:SelectItem(it.id); P.list:Redraw()
            if button == "RightButton" and M.ItemMenu then M:ItemMenu(row, it.id) end
        end,
    })
    P.list:SetPoint("TOPLEFT", P, "TOPLEFT", 12, -114)
    P.list:SetVisible(15)

    -- right: detail
    local RX, RW = 330, 430
    section(mk, W, RX, -46, RW, "Price details")
    local d = CreateFrame("Frame", nil, mk)
    d:SetPoint("TOPLEFT", P, "TOPLEFT", RX, -70)
    d:SetSize(RW, 360)
    d.title = W.Label(d, "", "GameFontNormalLarge")
    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(28, 28)
    d.icon:SetPoint("TOPLEFT", d, "TOPLEFT", 0, 0)
    d.icon:Hide()
    d.title:SetPoint("LEFT", d.icon, "RIGHT", 8, 0)
    d.title:SetWidth(RW - 40)
    d.vendors = W.Button(d, "Sold by vendors", 126, function(self)
        local id = M.selected
        local list = id and M:Vendors(id) or {}
        if #list == 0 or not (ns.Menu and ns.Menu.Open) then return end
        local items = { { text = "Sold by (click to set a waypoint)", header = true } }
        for i, v in ipairs(list) do
            if i > 12 then break end
            local zone = M:VendorZone(v)
            items[#items + 1] = { text = v.name .. (zone and (" - " .. zone) or ""), onClick = function() M:GoToVendor(v) end }
        end
        ns.Menu:Open(self, items)
    end)
    d.vendors:SetPoint("TOPRIGHT", d, "TOPRIGHT", 0, -2)
    d.vendors:SetTip("Vendors", "Shows the NPC vendors that sell this item (from the QuestieDB addon). Click one to set a map waypoint.")
    d.vendors:Hide()
    d.hover = CreateFrame("Frame", nil, d)
    d.hover:SetPoint("TOPLEFT", d, "TOPLEFT", 0, 0)
    d.hover:SetSize(RW - 140, 30)
    d.hover:EnableMouse(true)
    d.hover:SetScript("OnEnter", function(self)
        local id = M.selected
        if not (id and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        local shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
        if not shown then GameTooltip:ClearLines(); GameTooltip:AddLine(itemName(id) or ("Item " .. id)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Item number: " .. id, 0.6, 0.6, 0.65)
        GameTooltip:Show()
    end)
    d.hover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    d.title:SetJustifyH("LEFT")
    d.empty = W.Label(d, "")
    d.empty:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -30)
    d.empty:SetWidth(RW)
    d.empty:SetJustifyH("LEFT")
    d.empty:SetTextColor(0.7, 0.7, 0.75)

    -- three number cards
    d.cards = CreateFrame("Frame", nil, d)
    d.cards:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -36)
    d.cards:SetSize(RW, 46)
    d.cards.v = {}
    local names = { "Cheapest now", "Typical price", "For sale" }
    local cw = (RW - 16) / 3
    for i = 1, 3 do
        local c = CreateFrame("Frame", nil, d.cards)
        c:SetSize(cw, 46)
        c:SetPoint("TOPLEFT", d.cards, "TOPLEFT", (i - 1) * (cw + 8), 0)
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints(c)
        c.bg:SetColorTexture(0.11, 0.11, 0.15, 1)
        local l = W.Label(c, names[i])
        l:SetPoint("TOPLEFT", c, "TOPLEFT", 8, -6)
        l:SetTextColor(0.6, 0.6, 0.66)
        local v = W.Label(c, "", "GameFontHighlight")
        v:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 8, 7)
        d.cards.v[i] = v
    end
    d.trend = W.Label(d, "")
    d.trend:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -90)
    d.vend = W.Label(d, "")
    d.vend:SetPoint("TOPRIGHT", d, "TOPRIGHT", 0, -90)
    d.vend:SetJustifyH("RIGHT")

    -- price chart
    d.graphW, d.graphH, d.qH = 316, 120, 44
    local t1 = W.Label(d, "Cheapest price at each scan")
    d.t1 = t1
    t1:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -108)
    t1:SetTextColor(0.65, 0.65, 0.7)
    d.graph = CreateFrame("Frame", nil, d)
    d.graph:SetSize(d.graphW, d.graphH)
    d.graph:SetPoint("TOPLEFT", d, "TOPLEFT", 108, -124)
    d.gbg = d.graph:CreateTexture(nil, "BACKGROUND")
    d.gbg:SetAllPoints(d.graph)
    d.gbg:SetColorTexture(0.03, 0.03, 0.05, 1)
    for _, f in ipairs({ 0.5 }) do
        local gl = d.graph:CreateTexture(nil, "BORDER")
        gl:SetColorTexture(1, 1, 1, 0.06)
        gl:SetPoint("LEFT", d.graph, "BOTTOMLEFT", 0, d.graphH * f)
        d.gline, d.gfrac = gl, f
        gl:SetSize(d.graphW, 1)
    end
    d.gmsg = W.Label(d.graph, "")
    d.gmsg:SetPoint("CENTER", d.graph, "CENTER", 0, 0)
    d.gmsg:SetWidth(d.graphW - 20)
    d.gmsg:SetTextColor(0.7, 0.7, 0.75)
    d.axisTop = W.Label(d, "")
    d.axisTop:SetPoint("TOPRIGHT", d.graph, "TOPLEFT", -6, 0)
    d.axisBot = W.Label(d, "")
    d.axisBot:SetPoint("BOTTOMRIGHT", d.graph, "BOTTOMLEFT", -6, 0)

    -- supply chart
    local t2 = W.Label(d, "Number for sale at each scan")
    d.t2 = t2
    t2:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -258)
    t2:SetTextColor(0.65, 0.65, 0.7)
    d.qgraph = CreateFrame("Frame", nil, d)
    d.qgraph:SetSize(d.graphW, d.qH)
    d.qgraph:SetPoint("TOPLEFT", d, "TOPLEFT", 108, -276)
    d.qbg = d.qgraph:CreateTexture(nil, "BACKGROUND")
    d.qbg:SetAllPoints(d.qgraph)
    d.qbg:SetColorTexture(0.03, 0.03, 0.05, 1)
    d.qmsg = W.Label(d.qgraph, "")
    d.qmsg:SetPoint("CENTER", d.qgraph, "CENTER", 0, 0)
    d.qTop = W.Label(d, "")
    d.qTop:SetPoint("TOPRIGHT", d.qgraph, "TOPLEFT", -6, 0)
    d.span = W.Label(d, "")
    d.span:SetPoint("TOPLEFT", d.qgraph, "BOTTOMLEFT", 0, -4)
    d.span:SetTextColor(0.55, 0.55, 0.6)
    d.note = W.Label(d, "")
    d.note:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -338)
    d.note:SetWidth(RW)
    d.note:SetJustifyH("LEFT")
    d.note:SetTextColor(0.8, 0.75, 0.55)
    d.bars, d.qbars = {}, {}
    for i = 1, MAXBARS do
        local b = d.graph:CreateTexture(nil, "ARTWORK")
        b:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.95); b:Hide()
        d.bars[i] = b
        local q = d.qgraph:CreateTexture(nil, "ARTWORK")
        q:SetColorTexture(0.45, 0.65, 0.95, 0.9); q:Hide()
        d.qbars[i] = q
    end
    P.detail = d
    if self.MakePages then self:MakePages(P) end
    self.button = P.scan        -- the Scan button lives in the tab
    self.panel = P

    P:SetScript("OnShow", function() M:ApplyLook(); M:StartIndex(); M:PaintPanel(); M:RefreshList(); M:PaintDetail(); if M.ShowPage then M:ShowPage(M.page or "market") end end)
    P:SetScript("OnUpdate", function(_, dt)
        if M.listDue then
            M.listDue = M.listDue - dt
            if M.listDue <= 0 then M.listDue = nil; M:RefreshList() end
        end
        if not M.indexDone then
            if M.indexWait then M.indexWait = M.indexWait - dt; if M.indexWait <= 0 then M.indexWait = nil end
            else M:IndexStep(300) end
        end
        M:LoadStep(dt)
    end)
    -- names arrive here when the game has loaded an item we asked about
    P.loader = CreateFrame("Frame")
    pcall(P.loader.RegisterEvent, P.loader, "GET_ITEM_INFO_RECEIVED")
    pcall(P.loader.RegisterEvent, P.loader, "ITEM_DATA_LOAD_RESULT")
    P.loader:SetScript("OnEvent", function(_, _, id) M:NameArrived(id) end)
end

-- the panel is 446 high inside the auction house window and can be taller inside the hub
function M:SetTall(tall)
    local P = self.panel
    if not P then return end
    local d = P.detail
    local h = tall and 596 or 446
    self.tall = tall and true or false
    if P:GetParent() ~= _G.AuctionHouseFrame then P:SetSize(786, h) end
    P.list:SetVisible(floor((h - 132) / 20))
    d.graphH, d.qH = tall and 190 or 120, tall and 90 or 44
    d.graph:SetSize(d.graphW, d.graphH)
    d.gline:ClearAllPoints()
    d.gline:SetPoint("LEFT", d.graph, "BOTTOMLEFT", 0, d.graphH * d.gfrac)
    local y2 = 124 + d.graphH + 14
    d.t2:ClearAllPoints(); d.t2:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y2)
    d.qgraph:ClearAllPoints(); d.qgraph:SetPoint("TOPLEFT", d, "TOPLEFT", 108, -(y2 + 18))
    d.qgraph:SetSize(d.graphW, d.qH)
    d.note:ClearAllPoints(); d.note:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -(y2 + 18 + d.qH + 18))
    d:SetHeight(h - 86)
    self:PaintDetail()
    if self.FitBags then self:FitBags() end
end

-- the window's own tabs along its bottom edge (Buy / Sell / Auctions): found by name, else by looking for text buttons
-- hanging under the frame. Returns a list, rightmost last.
local function ownTabs(AH)
    local found = {}
    for _, nm in ipairs({ "AuctionHouseFrameBuyTab", "AuctionHouseFrameSellTab", "AuctionHouseFrameAuctionsTab" }) do
        if _G[nm] then found[#found + 1] = _G[nm] end
    end
    if #found == 0 and AH.GetChildren then
        local ab = AH.GetBottom and AH:GetBottom()
        for _, c in ipairs({ AH:GetChildren() }) do
            pcall(function()
                if c ~= M.tab and c.GetObjectType and c:GetObjectType() == "Button" and c.GetText and (c:GetText() or "") ~= ""
                    and ab and c.GetBottom and c:GetBottom() and c:GetBottom() < ab + 6 then
                    found[#found + 1] = c
                end
            end)
        end
        table.sort(found, function(x, y) return (x:GetLeft() or 0) < (y:GetLeft() or 0) end)
    end
    return found
end

function M:MakeTab()
    local AH = _G.AuctionHouseFrame
    local P, W = self.panel, ns.Widgets
    if self.tab or not (AH and P) then return end
    local tabs = ownTabs(AH)
    local last = tabs[#tabs]
    -- a real tab, built from the game's own tab template so it matches Buy / Sell / Auctions
    local tab
    for _, tpl in ipairs({ "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate" }) do
        local ok, t = pcall(CreateFrame, "Button", "EvertallyAuctionTab", AH, tpl)
        if ok and t then tab = t; break end
    end
    local isTpl = tab ~= nil
    if tab then
        tab:SetText("Evertally")
        if _G.PanelTemplates_TabResize then pcall(_G.PanelTemplates_TabResize, tab, 12) end
        tab:SetID((last and last.GetID and last:GetID() or #tabs) + 1)
        tab:RegisterForClicks("LeftButtonUp")
        tab:SetScript("OnClick", function() M:TogglePanel() end)
        function tab:SetActive(on)
            self.active = on and true or false
            if on then pcall(_G.PanelTemplates_SelectTab, self) else pcall(_G.PanelTemplates_DeselectTab, self) end
        end
        function tab:SetLabel(t) self:SetText(t) end
        tab:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Evertally Ledger", 1, 0.82, 0.3)
            GameTooltip:AddLine("What your bags are worth, price history for any item, and what to craft or flip. Read-only.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    else
        tab = W.Button(AH, "Evertally", 90, function() M:TogglePanel() end)
        tab:SetHeight(24)
        tab:SetTip("Ledger", "What your bags are worth, price history for any item, and what to craft or flip. Read-only.")
    end
    tab:ClearAllPoints()
    if last then
        -- same gap the game's own tabs have between each other (read from the first two), so ours never overlaps
        local gap = isTpl and 4 or 6
        local a, b = tabs[#tabs - 1], last
        if isTpl and a and b then
            local okg, g = pcall(function() return b:GetLeft() - a:GetRight() end)
            if okg and type(g) == "number" and g > -20 and g < 40 then gap = g end
        end
        tab:SetPoint("LEFT", last, "RIGHT", gap, 0)
    else
        tab:SetPoint("BOTTOMLEFT", AH, "BOTTOMLEFT", 300, -30)
    end
    self.tab = tab
    self.ownTabCount = #tabs

    -- picking one of the window's own tabs closes ours
    local function closeOurs() if P:GetParent() == AH then M:HidePanel() end end
    for _, t in ipairs(tabs) do
        if t.HookScript then pcall(t.HookScript, t, "OnClick", closeOurs) end
    end
    if _G.hooksecurefunc and AH.SetDisplayMode then pcall(hooksecurefunc, AH, "SetDisplayMode", closeOurs) end
    AH:HookScript("OnHide", closeOurs)
end

-- Inside the auction window the panel wears the game's own dialog parchment and a tooltip-style border;
-- inside the hub it keeps the flat dark look the rest of the hub uses.
function M:ApplyLook()
    local P = self.panel
    if not P then return end
    local docked = _G.AuctionHouseFrame and P:GetParent() == _G.AuctionHouseFrame
    if docked then
        -- solid warm brown underneath (the game's dialog texture is see-through), parchment grain on top
        P.bg:SetColorTexture(0.13, 0.095, 0.055, 1)
        P.bg:SetVertexColor(1, 1, 1, 1)
        if not P.paper then
            P.paper = P:CreateTexture(nil, "BACKGROUND", nil, 1)
            P.paper:SetAllPoints(P)
            P.paper:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background")
            P.paper:SetVertexColor(1, 0.9, 0.7, 0.35)
        end
        P.paper:Show()
        if not P.edge then
            local ok, e = pcall(CreateFrame, "Frame", nil, P, "BackdropTemplate")
            if ok and e then
                e:SetAllPoints(P); e:SetFrameLevel(P:GetFrameLevel() + 1)
                pcall(e.SetBackdrop, e, { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
                pcall(e.SetBackdropBorderColor, e, 0.85, 0.7, 0.35, 1)
                e:EnableMouse(false)
                P.edge = e
            end
        end
        if P.edge then P.edge:Show() end
    else
        P.bg:SetColorTexture(0.06, 0.06, 0.09, 1)
        P.bg:SetVertexColor(1, 1, 1, 1)
        if P.paper then P.paper:Hide() end
        if P.edge then P.edge:Hide() end
    end
    if self.cardTint then self:cardTint(docked) end
end

-- the game's own tabs stop looking selected while ours is, and get their look back when ours closes
local function setOwnTabsSelected(AH, on)
    for _, t in ipairs(ownTabs(AH)) do
        if on then
            if t.wasSelected and t.SetTabSelected then pcall(t.SetTabSelected, t, true)
            elseif t.wasSelected then pcall(_G.PanelTemplates_SelectTab, t) end
        else
            local sel = (t.IsEnabled and not t:IsEnabled()) or t.isSelected or t.selected or false
            t.wasSelected = sel and true or false
            if t.SetTabSelected then pcall(t.SetTabSelected, t, false) else pcall(_G.PanelTemplates_DeselectTab, t) end
        end
    end
end

-- panel docked in the auction window
function M:DockPanel()
    local AH, P = _G.AuctionHouseFrame, self.panel
    if not (AH and P) then return end
    P:SetParent(AH)
    P:ClearAllPoints()
    P:SetPoint("TOPLEFT", AH, "TOPLEFT", 6, -26)               -- right up under the title bar: hides the window's own search bar and tabs
    P:SetPoint("BOTTOMRIGHT", AH, "BOTTOMRIGHT", -7, 8)          -- covers the window's own footer (money, Cancel Auction), which belongs to other tabs
    P:SetFrameStrata("FULLSCREEN_DIALOG")
    P:SetFrameLevel(150)
    self:ApplyLook()
    if self.SetTall and self.tall then self:SetTall(false) end
    if self.FitBags then self:FitBags() end
    if self.ShowPage and (self.page == nil or self.openBagsFirst ~= false) then self:ShowPage("bags") end
end

function M:TogglePanel()
    if not self.panel then return end
    if self.panel:IsShown() and self.panel:GetParent() == _G.AuctionHouseFrame then self:HidePanel() else
        if self.window then self.window:Hide() end
        self:DockPanel()
        self.panel:Show()
        setOwnTabsSelected(_G.AuctionHouseFrame, false)
        if self.tab then self.tab:SetActive(true) end
    end
end

-- open the Evertally tab in the auction window (does nothing if it is already up)
function M:ShowPanel()
    if not self.panel then return end
    if self.panel:IsShown() and self.panel:GetParent() == _G.AuctionHouseFrame then return end
    self:TogglePanel()
end

function M:HidePanel()
    local wasUp = self.panel and self.panel:GetParent() == _G.AuctionHouseFrame and self.panel:IsShown()
    if self.panel and self.panel:GetParent() == _G.AuctionHouseFrame then self.panel:Hide() end
    if self.tab then self.tab:SetActive(false) end
    if wasUp then setOwnTabsSelected(_G.AuctionHouseFrame, true) end
end

-- the same screen as a small window you can open anywhere (no auction house needed)
function M:OpenWindow()
    if ns.Hub and ns.Hub.Open then ns.Hub:Open("auction"); return end
    if not self.panel then
        self:MakePanel()
    end
    local W = ns.Widgets
    if not self.window then
        local w = CreateFrame("Frame", "EvertallyPricesWindow", UIParent)
        w:SetSize(800, 506)
        w:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        w:SetFrameStrata("HIGH")
        w:SetMovable(true); w:EnableMouse(true); w:SetClampedToScreen(true)
        w:RegisterForDrag("LeftButton")
        w:SetScript("OnDragStart", function(self) self:StartMoving() end)
        w:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        w.bg = w:CreateTexture(nil, "BACKGROUND"); w.bg:SetAllPoints(w); w.bg:SetColorTexture(0.04, 0.04, 0.07, 0.98)
        w.edge = w:CreateTexture(nil, "BORDER"); w.edge:SetAllPoints(w); w.edge:SetColorTexture(0.91, 0.70, 0.31, 0.5)
        w.inner = w:CreateTexture(nil, "BORDER", nil, 1); w.inner:SetPoint("TOPLEFT", w, "TOPLEFT", 1, -1); w.inner:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -1, 1); w.inner:SetColorTexture(0.04, 0.04, 0.07, 1)
        local t = W.Label(w, "Ledger: prices and history", "GameFontNormal")
        t:SetPoint("TOPLEFT", w, "TOPLEFT", 12, -8)
        t:SetTextColor(0.91, 0.70, 0.31)
        local x = W.Button(w, "Close", 60, function() w:Hide() end)
        x:SetPoint("TOPRIGHT", w, "TOPRIGHT", -6, -5)
        w:SetScript("OnHide", function() if M.panel:GetParent() == w then M.panel:Hide() end end)
        ns.EscClose("EvertallyPricesWindow")
        self.window = w
    end
    if self.tab then self.tab:SetActive(false) end
    local P = self.panel
    P:SetParent(self.window)
    P:ClearAllPoints()
    P:SetPoint("TOPLEFT", self.window, "TOPLEFT", 7, -30)
    P:SetPoint("BOTTOMRIGHT", self.window, "BOTTOMRIGHT", -7, 7)
    P:SetFrameStrata("HIGH"); P:SetFrameLevel(self.window:GetFrameLevel() + 5)
    self.window:Show()
    P:Show()
end

function M:ToggleWindow()
    if ns.Hub and ns.Hub.Toggle then ns.Hub:Toggle("auction"); return end
    if self.window and self.window:IsShown() then self.window:Hide() else self:OpenWindow() end
end
