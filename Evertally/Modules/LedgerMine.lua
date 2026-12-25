-- Ledger: your own auction listings, and whether anyone has undercut them.
-- It reads the list the game gives for your own auctions and compares it with your last price scan.
-- The only thing it can do to an auction is cancel ONE you selected, after you confirm in a pop-up: one click, one cancel.
-- It never posts, buys, bids or changes a price. The refresh button asks the game for your list once per click.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = ns.Auction
if not M then return end
local floor, min, max = math.floor, math.min, math.max

local function now() return (time and time()) or 0 end
local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
local function num(v) return type(v) == "number" and safe(v) and v or nil end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end

local ACCENT = { 0.91, 0.70, 0.31 }
local SPEED_KEEP, SEEN_DAYS = 12, 30

---------------------------------------------------------------------
-- reading the list the game keeps of your own auctions
---------------------------------------------------------------------
local function readInfo(info)
    if type(info) ~= "table" then return nil end
    local key = type(info.itemKey) == "table" and info.itemKey or nil
    local id = key and num(key.itemID)
    if not id and type(info.itemLink) == "string" and safe(info.itemLink) then id = tonumber(info.itemLink:match("item:(%d+)")) end
    if not id then return nil end
    local sold = false
    local st = num(info.status)
    local E = _G.Enum and Enum.AuctionStatus
    if st and E and E.Sold then sold = st == E.Sold elseif st then sold = st == 1 end
    return {
        id = id, n = num(info.quantity) or 1, buyout = num(info.buyoutAmount) or 0, sold = sold,
        left = num(info.timeLeftSeconds), band = num(info.timeLeft), aid = num(info.auctionID),
    }
end

-- Returns true when the list was read. Remembers it per character; notes when an auction turns up sold.
function M:ReadOwned()
    local C = _G.C_AuctionHouse
    local s = self:Store()
    if type(C) ~= "table" or not s then return false end
    local list = {}
    local gone = self.cancelled
    if type(C.GetNumOwnedAuctions) == "function" and type(C.GetOwnedAuctionInfo) == "function" then
        local ok, n = pcall(C.GetNumOwnedAuctions)
        n = ok and num(n) or 0
        for i = 1, n do
            local okI, info = pcall(C.GetOwnedAuctionInfo, i)
            if okI then
                if not self.raw.owned and type(info) == "table" then
                    local f = {}
                    for k, v in pairs(info) do f[#f + 1] = k .. "=" .. (type(v) == "table" and "{..}" or tostring(v)) end
                    table.sort(f)
                    self.raw.owned = table.concat(f, " ")
                end
                local r = readInfo(info)
                if r then list[#list + 1] = r end
            end
        end
    elseif type(C.GetOwnedAuctions) == "function" then
        local ok, t = pcall(C.GetOwnedAuctions)
        if ok and type(t) == "table" then
            for _, info in ipairs(t) do local r = readInfo(info); if r then list[#list + 1] = r end end
        end
    else
        return false
    end
    if gone then
        local t0, keep = now(), {}
        for _, r in ipairs(list) do
            local at = r.aid and gone[r.aid]
            if not (at and t0 - at < 90) then keep[#keep + 1] = r end   -- the game's list can lag behind a cancel
        end
        list = keep
    end
    s.mine = s.mine or {}
    s.seen = s.seen or {}
    s.speed = s.speed or {}
    local t = now()
    for _, r in ipairs(list) do
        local key = r.aid
        if key then
            local e = s.seen[key]
            if not e then e = { id = r.id, first = t }; s.seen[key] = e end
            e.last = t
            if r.buyout and r.buyout > 0 and (r.n or 0) > 0 then e.unit = r.buyout / r.n end
            if r.sold and not e.sold then
                e.sold = true
                local sp = s.speed[r.id] or {}
                s.speed[r.id] = sp
                sp[#sp + 1] = max(0, (t - e.first) / 3600)
                while #sp > SPEED_KEEP do table.remove(sp, 1) end
            end
        end
    end
    local cut = t - SEEN_DAYS * 86400
    for k, e in pairs(s.seen) do if (e.last or 0) < cut then s.seen[k] = nil end end
    s.mine[self:CharKey()] = { t = t, list = list }
    return true
end

-- Ask the game for your list. One call per click; only while the auction house is open.
function M:QueryOwned()
    local C = _G.C_AuctionHouse
    if not self.isOpen then return false, "Open the auction house first." end
    if type(C) ~= "table" or type(C.QueryOwnedAuctions) ~= "function" then return false, "This client cannot list your auctions from here. Open the game's own Auctions tab instead." end
    if self.ownedAsked and GetTime and GetTime() - self.ownedAsked < 5 then return false, "Just asked; give it a few seconds." end
    if type(C.IsThrottledMessageSystemReady) == "function" then
        local ok, ready = pcall(C.IsThrottledMessageSystemReady)
        if ok and not ready then return false, "The auction house is busy. Try again in a moment." end
    end
    local sorts = {}
    if _G.Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
        sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    end
    self.ownedAsked = GetTime and GetTime() or 0
    local ok = pcall(C.QueryOwnedAuctions, sorts)
    if not ok then return false, "The game refused the request." end
    return true
end

---------------------------------------------------------------------
-- cancelling one selected auction (explicit click + confirmation; never automatic, never in bulk)
---------------------------------------------------------------------
function M:CanCancel(row)
    local C = _G.C_AuctionHouse
    if not row or not row.aid or row.status == "sold" then return false, "Pick an active listing first." end
    if not self.isOpen then return false, "Open the auction house to cancel." end
    if type(C) ~= "table" or type(C.CancelAuction) ~= "function" then return false, "This client has no cancel call for addons." end
    return true
end

-- cancel one of your auctions (after you confirmed it)
function M:DoCancel(aid)
    local C = _G.C_AuctionHouse
    if not aid or not self.isOpen or type(C) ~= "table" or type(C.CancelAuction) ~= "function" then return false end
    local ok = pcall(C.CancelAuction, aid)
    if not ok then self:Say("The game refused the cancel request.") return false end
    self.mineSel = nil
    self.ownedAsked = nil
    self:OnCancelled(aid)
    return true
end

-- An auction of yours was cancelled (by this page or by the game's own window): take it off the list at once.
function M:OnCancelled(aid)
    local s = self:Store()
    aid = tonumber(aid)
    if not (s and aid) then return end
    self.cancelled = self.cancelled or {}
    self.cancelled[aid] = now()
    local rec = s.mine and s.mine[self:CharKey()]
    if rec then
        for i = #rec.list, 1, -1 do if rec.list[i].aid == aid then table.remove(rec.list, i) end end
    end
    if self.mineSel == aid then self.mineSel = nil end
    if self.panel and self.panel:IsShown() and self.page == "mine" then self:PaintMine() end
end

local POPUP = "EVERTALLY_CANCEL_AUCTION"
-- ask before cancelling an auction
function M:AskCancel(row)
    local okC, why = self:CanCancel(row)
    if not okC then self:Say(why) return end
    if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then self:Say("This client has no confirmation pop-up, so nothing was cancelled.") return end
    StaticPopupDialogs[POPUP] = StaticPopupDialogs[POPUP] or {
        text = "%s", button1 = "Cancel auction", button2 = "Keep it", timeout = 0, whileDead = false, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function(_, data) M:DoCancel(data) end,
    }
    local name = self:ItemName(row.id) or ("item " .. row.id)
    StaticPopup_Show(POPUP, ("Cancel your auction of %s x%d at %s each?\n\nThe deposit may not come back. The item returns by mail."):format(name, row.n, money(floor(row.unit))), nil, row.aid)
end

---------------------------------------------------------------------
-- comparing with the last price scan
---------------------------------------------------------------------
-- price per item: for a stack, the game gives either a per-item or a whole-stack buyout depending on the item kind.
-- When the scan knows the item's price, take the reading that lands nearest to it.
local function unitPrice(r, low)
    if r.n <= 1 or r.buyout <= 0 then return r.buyout end
    local a, b = r.buyout, r.buyout / r.n
    if not low or low <= 0 then return a end
    return math.abs(math.log(a / low)) <= math.abs(math.log(b / low)) and a or b
end

local ORDER = { undercut = 1, own = 2, noprice = 3, lowest = 4, sold = 5 }

-- Returns rows, summary. Row: id, n, unit, low, status, by, pct, left, band, hint
function M:MyAuctions()
    local s = self:Store()
    local rec = s and s.mine and s.mine[self:CharKey()]
    if not rec then return nil end
    local rows, sum = {}, { total = 0, undercut = 0, lowest = 0, sold = 0, noprice = 0, scanTime = nil, worth = 0, soldWorth = 0, items = 0 }
    local cheapest = {}
    for _, r in ipairs(rec.list) do
        if not r.sold then
            local low = self:GetPrice(r.id)
            local u = unitPrice(r, low)
            if u > 0 and (not cheapest[r.id] or u < cheapest[r.id]) then cheapest[r.id] = u end
        end
    end
    for _, r in ipairs(rec.list) do
        local low, _, _, _, scanT = self:GetPrice(r.id)
        local u = unitPrice(r, low)
        local row = { id = r.id, aid = r.aid, n = r.n, unit = u, low = low, left = r.left, band = r.band }
        if r.sold then
            row.status = "sold"; sum.sold = sum.sold + 1
        elseif not low or u <= 0 then
            row.status = "noprice"; sum.noprice = sum.noprice + 1
        elseif low >= u then
            row.status = "lowest"; sum.lowest = sum.lowest + 1
        elseif cheapest[r.id] and cheapest[r.id] < u and math.abs(low - cheapest[r.id]) < 1 then
            row.status = "own"                                  -- the lower price is your own other listing
        else
            row.status = "undercut"; sum.undercut = sum.undercut + 1
            row.by = u - low
            row.pct = (u - low) / u
            row.hint = max(1, floor(low) - 1)
        end
        if low then sum.scanTime = scanT or sum.scanTime end
        local value = (u or 0) * (r.n or 1)
        if r.sold then sum.soldWorth = sum.soldWorth + value else sum.worth = sum.worth + value; sum.items = sum.items + (r.n or 1) end
        sum.total = sum.total + 1
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        local oa, ob = ORDER[a.status] or 9, ORDER[b.status] or 9
        if oa ~= ob then return oa < ob end
        return (a.left or 1e9) < (b.left or 1e9)
    end)
    return rows, sum, rec.t
end

local BANDS = { [0] = "very short", "short", "medium", "long", "very long" }
function M.LeftText(row)
    local sec = row.left
    if sec and sec > 0 then
        if sec >= 86400 then return ("%dd"):format(floor(sec / 86400)) end
        if sec >= 3600 then return ("%dh"):format(floor(sec / 3600)) end
        return ("%dm"):format(max(1, floor(sec / 60)))
    end
    return row.band and BANDS[row.band] or ""
end

---------------------------------------------------------------------
-- the Ledger page
---------------------------------------------------------------------
local COL = { { 12, 250 }, { 266, 44, "RIGHT" }, { 318, 100, "RIGHT" }, { 426, 100, "RIGHT" }, { 540, 150 }, { 696, 66, "RIGHT" } }
local ROWS = 15

function M:BuildMinePage(page, helpers)
    local W = ns.Widgets
    local head, text, grid = helpers.head, helpers.text, helpers.grid
    head(page, W, "Your auctions", -46)
    page.sub = text(page, W, 12, -68, 470, { 0.65, 0.65, 0.7 })
    page.sub:SetHeight(28)
    local btn = W.Button(page, "Refresh my auctions", 150, function()
        local ok, why = M:QueryOwned()
        if not ok then M:Say(why) end
    end)
    btn:SetPoint("TOPRIGHT", page, "TOPRIGHT", -14, -62)
    btn:SetTip("Refresh my auctions", "Asks the game for your listing once. Needs the auction house open. Prices are compared with your last scan, so scan first for a fair picture.")
    page.refresh = btn
    local cbtn = W.Button(page, "Cancel selected", 120, function()
        for _, r in ipairs(page.rowData) do if r.aid and r.aid == M.mineSel then M:AskCancel(r) return end end
        M:Say("Select one of your active listings first.")
    end)
    cbtn:SetPoint("RIGHT", btn, "LEFT", -6, 0)
    cbtn:SetTip("Cancel selected", "Cancels the one listing you selected, after you confirm. Needs the auction house open. Deposits may not be returned. It never cancels anything on its own.")
    page.cancel = cbtn
    page.head = grid(page, W, -100, 1, COL, 16)
    page.head:Set(1, "|cff9a9aa6Item|r", "|cff9a9aa6Qty|r", "|cff9a9aa6Your price|r", "|cff9a9aa6Lowest now|r", "|cff9a9aa6Status|r", "|cff9a9aa6Left|r")
    page.grid = grid(page, W, -120, ROWS, COL, 20)
    page.msg = text(page, W, 12, -128, 750, { 0.75, 0.75, 0.8 })
    page.msg:SetHeight(80)
    page.msg:SetJustifyV("TOP")
    page.rowData = {}
    for i = 1, ROWS do
        local b = CreateFrame("Button", nil, page)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -120 - (i - 1) * 20 + 2)
        b:SetSize(758, 20)
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b:SetScript("OnEnter", function(self) M:MineTip(self, page.rowData[i]) end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        b:SetScript("OnClick", function()
            local r = page.rowData[i]
            M.mineSel = (r and r.aid and r.status ~= "sold") and r.aid or nil
            M:PaintMine()
        end)
        page.rowBtn = page.rowBtn or {}
        page.rowBtn[i] = b
    end
    page.foot = text(page, W, 12, -430, 750, { 0.6, 0.6, 0.66 })
    page.total = text(page, W, 12, -462, 750, { 0.9, 0.85, 0.6 })
    page.total:SetHeight(40)
    page.foot:ClearAllPoints()
    page.foot:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 12, 50)
end

function M:Say(msg)
    if ns.Print then ns:Print(msg) elseif DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("Evertally: " .. tostring(msg)) end
end

-- tooltip for one of your auctions: price, cheapest, undercut
function M:MineTip(owner, row)
    if not row or not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self:ItemName(row.id) or ("item " .. row.id), 1, 1, 1)
    if row.status == "undercut" then
        GameTooltip:AddLine(("Someone lists it %s lower than you (%.0f%%)."):format(money(row.by), row.pct * 100), 0.95, 0.5, 0.4, true)
        GameTooltip:AddLine(("To be the lowest again you would price it near %s each. Evertally never changes your auction."):format(money(row.hint)), 0.8, 0.8, 0.85, true)
    elseif row.status == "lowest" then
        GameTooltip:AddLine("You were the lowest price at your last scan.", 0.45, 0.85, 0.55, true)
    elseif row.status == "own" then
        GameTooltip:AddLine("The lowest price is your own other listing of this item.", 0.8, 0.8, 0.85, true)
    elseif row.status == "sold" then
        GameTooltip:AddLine("Sold. The money arrives in your mail.", 0.9, 0.8, 0.4, true)
    else
        GameTooltip:AddLine("This item was not in your last price scan, so there is nothing to compare with.", 0.8, 0.8, 0.85, true)
    end
    local o = self:OwnStats(row.id)
    if o.sold + o.expired > 0 then
        GameTooltip:AddLine(("Last 30 days: %d sold, %d expired%s."):format(o.sold, o.expired, o.expCut > 0 and (" (%d of those while undercut)"):format(o.expCut) or ""), 0.75, 0.75, 0.8, true)
    end
    GameTooltip:Show()
end

local STATUS = {
    undercut = function(r) return ("|cffe0705aUndercut by %s (%.0f%%)|r"):format(money(r.by), r.pct * 100) end,
    lowest = function() return "|cff73d98cLowest|r" end,
    own = function() return "|cffc8c8d0Your other listing is lower|r" end,
    sold = function() return "|cffe0c050Sold: check your mail|r" end,
    noprice = function() return "|cff9a9aa6Not in your last scan|r" end,
}

function M:PaintMine()
    local P = self.panel
    local page = P and P.pages and P.pages.mine
    if not page then return end
    local rows, sum, readAt = self:MyAuctions()
    page.grid:Clear()
    for i = 1, ROWS do page.rowData[i] = nil; if page.rowBtn and page.rowBtn[i] then page.rowBtn[i].hl:SetColorTexture(1, 1, 1, 0) end end
    local function enable(btn, on) local f = on and btn.Enable or btn.Disable; if f then pcall(f, btn) end; btn:SetAlpha(on and 1 or 0.5) end
    enable(page.cancel, false)
    if not rows then
        page.sub:SetText("")
        page.msg:SetText("Evertally has not read your auctions yet.\nOpen the auction house and the game's own Auctions tab once, or press Refresh my auctions. It only reads the list; nothing is posted, cancelled or changed.")
        page.foot:SetText("")
        if page.total then page.total:SetText("") end
        return
    end
    if #rows == 0 then
        page.sub:SetText(("Read %s."):format(self.Ago and self.Ago(readAt) or "just now"))
        page.msg:SetText("You have no auctions listed.")
        page.foot:SetText("")
        if page.total then page.total:SetText("") end
        return
    end
    page.msg:SetText("")
    local bits = { ("%d listing%s"):format(sum.total, sum.total == 1 and "" or "s") }
    if sum.undercut > 0 then bits[#bits + 1] = ("|cffe0705a%d undercut|r"):format(sum.undercut) end
    if sum.lowest > 0 then bits[#bits + 1] = ("%d lowest"):format(sum.lowest) end
    if sum.sold > 0 then bits[#bits + 1] = ("%d sold"):format(sum.sold) end
    local scan = sum.scanTime and ("Prices compared with your scan from %s."):format(self.Ago and self.Ago(sum.scanTime) or "?") or "No price scan to compare with yet."
    page.sub:SetText(table.concat(bits, ", ") .. ". Your list read " .. (self.Ago and self.Ago(readAt) or "just now") .. ". " .. scan)
    if page.total then
        local cut = self.Cut and self:Cut() or 0.05
        local t = ("Possible gold if everything sells: |cffffd060%s|r (about %s after the %.0f%% auction cut), for %d item%s on %d listing%s."):format(
            money(floor(sum.worth)), money(floor(sum.worth * (1 - cut))), cut * 100, sum.items, sum.items == 1 and "" or "s", sum.total - sum.sold, (sum.total - sum.sold) == 1 and "" or "s")
        if sum.soldWorth > 0 then t = t .. ("\nAlready sold, waiting in your mail: about %s."):format(money(floor(sum.soldWorth))) end
        page.total:SetText(t)
    end
    for i = 1, min(#rows, ROWS) do
        local r = rows[i]
        page.rowData[i] = r
        if r.aid and r.aid == self.mineSel then
            page.rowBtn[i].hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
            enable(page.cancel, self:CanCancel(r))
        end
        page.grid:Set(i, self:ItemName(r.id) or ("item " .. r.id), tostring(r.n), money(floor(r.unit)),
            r.low and money(floor(r.low)) or "-", (STATUS[r.status] or STATUS.noprice)(r), M.LeftText(r))
    end
    page.foot:SetText(#rows > ROWS and ("Showing the first %d of %d."):format(ROWS, #rows) or "Click a row to select it. Undercut means a lower price was listed at your last scan; an old scan can be out of date.")
end
