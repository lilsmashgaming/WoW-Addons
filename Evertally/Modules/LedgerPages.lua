-- Ledger pages: the tab strip and the Overview / Crafting / Sales / Learned pages that sit beside the Market page.
-- Only what the character really has is shown: crafting lists the recipes this character learned, nothing else.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = ns.Auction
if not M then return end
local ACCENT = { 0.91, 0.70, 0.31 }
local floor, min, max = math.floor, math.min, math.max

local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function int(n) return (ns.Format and ns.Format.Int and ns.Format.Int(n)) or tostring(n) end

local KIND = {
    craft   = { 0.45, 0.85, 0.55, "Profit" },
    flip    = { 0.91, 0.70, 0.31, "Vendor flip" },
    sellraw = { 0.95, 0.55, 0.40, "Loss" },
    info    = { 0.60, 0.66, 0.80, "Getting started" },
}
local CONF = { high = "High confidence", medium = "Medium confidence", low = "Low confidence" }
local CONFCOL = { high = "|cff73d98c", medium = "|cffe8b34f", low = "|cffb0b0b8" }
local PAGES = {
    { "bags", "Bags", "rail:purse" }, { "mine", "Listings", "log" }, { "market", "Market", "rail:zones" }, { "deals", "Deals", "flip" }, { "overview", "Overview", "rail:ledger" },
    { "crafting", "Crafting", "prof:Blacksmithing" }, { "sales", "Sales", "coin" }, { "learned", "Learned", "rail:stats" },
}

-- a plain dark box
local function panelBox(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetColorTexture(0.11, 0.11, 0.15, 1)
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.edge:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    f.edge:SetWidth(3)
    return f
end

local function head(page, W, text, y)
    local t = W.Header(page, text)
    t:SetPoint("TOPLEFT", page, "TOPLEFT", 12, y)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, y - 16)
    line:SetSize(750, 1)
    return t
end

local function text(parent, W, x, y, w, color, font)
    local l = W.Label(parent, "", font)
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    l:SetWidth(w)
    l:SetJustifyH("LEFT")
    if color then l:SetTextColor(color[1], color[2], color[3]) end
    return l
end

-- a table of fixed rows: cols = { {x, width, "LEFT"/"RIGHT"}, ... }
local function grid(parent, W, y, rows, cols, rowH)
    local g = { rows = {} }
    for i = 1, rows do
        local r = {}
        for j, c in ipairs(cols) do
            local l = W.Label(parent, "")
            l:SetPoint("TOPLEFT", parent, "TOPLEFT", c[1], y - (i - 1) * rowH)
            l:SetWidth(c[2])
            l:SetJustifyH(c[3] or "LEFT")
            r[j] = l
        end
        g.rows[i] = r
    end
    function g:Set(i, ...)
        local r = self.rows[i]
        for j = 1, #r do r[j]:SetText((select(j, ...)) or "") end
    end
    function g:Clear(from)
        for i = from or 1, #self.rows do for _, l in ipairs(self.rows[i]) do l:SetText("") end end
    end
    return g
end

function M:MakePages(P)
    local W = ns.Widgets
    P.pages, P.tabs = {}, {}
    -- tab strip in the title row
    local x = 84
    for _, pg in ipairs(PAGES) do
        local id, label = pg[1], pg[2]
        local b = W.IconTab(P, pg[3], label, function() M:ShowPage(id) end)
        b:SetPoint("TOPLEFT", P, "TOPLEFT", x, -8)
        x = x + b:GetWidth() + 4
        P.tabs[id] = b
    end
    P.tabs.mine:SetTip("Listings", "Your own auctions, and whether anyone has undercut them at your last price scan.")
    P.tabs.market:SetTip("Market", "Search any item and see its saved prices, price history and which vendors sell it.")
    P.tabs.deals:SetTip("Deals", "Where the money is: what is selling, what you hold or can craft that is worth listing, cheap things to flip, and dungeon drops worth farming.")
    P.tabs.overview:SetTip("Overview", "Suggestions from what Ledger has learned, with how sure it is and what each rests on.")
    P.tabs.crafting:SetTip("Crafting", "Profit per craft for the recipes YOUR character has learned. Open each profession window once so Ledger can read them.")
    P.tabs.sales:SetTip("Sales", "What you sold, from auction mail and vendors, and what each item earned.")
    P.tabs.learned:SetTip("Learned", "How much data Ledger has and what it still needs. Every scan, sale, vendor visit and profession window makes it smarter.")
    -- (the status text lives in the scan strip at the bottom now)

    local function newPage(id)
        local f = CreateFrame("Frame", nil, P)
        f:SetAllPoints(P)
        f:Hide()
        P.pages[id] = f
        return f
    end

    -- Overview
    local o = newPage("overview")
    head(o, W, "Suggestions", -46)
    o.cards = {}
    for i = 1, 4 do
        local c = panelBox(o, 372, 96)
        c:SetPoint("TOPLEFT", o, "TOPLEFT", 12 + ((i - 1) % 2) * 380, -70 - floor((i - 1) / 2) * 104)
        c.ico = c:CreateTexture(nil, "ARTWORK")
        c.ico:SetSize(16, 16)
        c.ico:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -7)
        c.kind = text(c, W, 32, -8, 200)
        c.conf = text(c, W, 160, -8, 200)
        c.conf:SetJustifyH("RIGHT")
        c.title = text(c, W, 12, -26, 350, nil, "GameFontHighlight")
        c.body = text(c, W, 12, -44, 350, { 0.72, 0.72, 0.78 })
        c.body:SetHeight(48)
        c.body:SetJustifyV("TOP")
        c.hl = c:CreateTexture(nil, "HIGHLIGHT")
        c.hl:SetAllPoints(c)
        c.hl:SetColorTexture(1, 1, 1, 0.06)
        c:EnableMouse(true)
        c:SetScript("OnMouseUp", function() if c.sug then M:JumpTo(c.sug) end end)
        c:SetScript("OnEnter", function(self)
            if not (GameTooltip and self.sug) then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.sug.rid and "Click to see this recipe" or (self.sug.item and "Click to see this item's prices") or "Suggestion", 1, 1, 1)
            if self.sug.more then GameTooltip:AddLine(self.sug.more, 0.8, 0.8, 0.85, true) end
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        o.cards[i] = c
    end
    head(o, W, "What Ledger has learned", -286)
    o.stats = {}
    local labels = { "Scans", "Items priced", "Your sales", "Vendor prices", "Recipes" }
    local cw = (750 - 4 * 8) / 5
    for i = 1, 5 do
        local c = panelBox(o, cw, 46)
        c:SetPoint("TOPLEFT", o, "TOPLEFT", 12 + (i - 1) * (cw + 8), -310)
        local l = W.Label(c, labels[i]); l:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -6); l:SetTextColor(0.6, 0.6, 0.66)
        local v = W.Label(c, "", "GameFontHighlight"); v:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 7)
        o.stats[i] = v
    end
    o.foot = text(o, W, 12, -366, 750, { 0.7, 0.7, 0.75 })
    o.foot:SetHeight(60)
    o.foot:SetJustifyV("TOP")

    -- Crafting
    local c = newPage("crafting")
    head(c, W, "Profit per craft (your learned recipes only)", -46)
    c.sub = text(c, W, 12, -68, 750, { 0.65, 0.65, 0.7 })
    local cols = { { 12, 250 }, { 266, 90, "RIGHT" }, { 362, 90, "RIGHT" }, { 458, 190, "RIGHT" }, { 654, 108, "RIGHT" } }
    c.head = grid(c, W, -92, 1, cols, 16)
    c.head:Set(1, "|cff9a9aa6Recipe|r", "|cff9a9aa6Crafting cost|r", "|cff9a9aa6Profit|r", "|cff9a9aa6Range over 2 weeks|r", "|cff9a9aa6Selling|r")
    c.grid = grid(c, W, -112, 18, cols, 18)
    c.msg = text(c, W, 12, -120, 750, { 0.75, 0.75, 0.8 })
    c.rids = {}
    c.hint = text(c, W, 12, -432, 750, { 0.6, 0.6, 0.66 })
    c.hint:ClearAllPoints()
    c.hint:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 50)
    for i = 1, #c.grid.rows do
        local b = CreateFrame("Button", nil, c)
        b:SetPoint("TOPLEFT", c, "TOPLEFT", 8, -112 - (i - 1) * 18 + 2)
        b:SetSize(758, 18)
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b:SetScript("OnEnter", function(self)
            if not c.rids[i] then return end
            self.hl:SetColorTexture(1, 1, 1, 0.08)
            local r = c.rdata and c.rdata[i]
            if r and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(r.name or M:ItemName(r.out) or "Recipe", 1, 1, 1)
                GameTooltip:AddDoubleLine("Crafting cost", money(r.cost), 0.75, 0.75, 0.8, 1, 1, 1)
                GameTooltip:AddDoubleLine("Profit", money(r.profit), 0.75, 0.75, 0.8, r.profit > 0 and 0.45 or 0.88, r.profit > 0 and 0.85 or 0.44, r.profit > 0 and 0.55 or 0.35)
                local word, wc = M:SpeedWord(r.demand)
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine("Selling", wc .. word .. "|r", 0.91, 0.70, 0.31)
                M:SpeedDetails(GameTooltip, r.demand)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0)
            M:PaintFocus()
            if GameTooltip then GameTooltip:Hide() end
        end)
        b:SetScript("OnClick", function() if c.rids[i] then M:FocusRecipe(c.rids[i], true) end end)
        c.grid.rows[i].btn = b
    end

    -- Sales
    local s = newPage("sales")
    head(s, W, "What you sold", -46)
    s.sub = text(s, W, 12, -68, 750, { 0.65, 0.65, 0.7 })
    local scols = { { 12, 300 }, { 320, 80, "RIGHT" }, { 410, 110, "RIGHT" }, { 530, 120, "RIGHT" }, { 660, 100, "RIGHT" } }
    s.head = grid(s, W, -92, 1, scols, 16)
    s.head:Set(1, "|cff9a9aa6Item|r", "|cff9a9aa6Sold|r", "|cff9a9aa6Average each|r", "|cff9a9aa6Total earned|r", "|cff9a9aa6Where|r")
    s.grid = grid(s, W, -112, 18, scols, 18)
    s.msg = text(s, W, 12, -120, 750, { 0.75, 0.75, 0.8 })

    -- Learned
    local l = newPage("learned")
    head(l, W, "What Ledger knows, and how it learns", -46)
    l.body = text(l, W, 12, -72, 750, { 0.82, 0.82, 0.87 })
    l.body:SetHeight(340)
    l.body:SetJustifyV("TOP")
    P.pages.market = P.market
    local bg = newPage("bags")
    if self.BuildBagsPage then self:BuildBagsPage(bg) end
    local dp = newPage("deals")
    if self.BuildDealsPage then self:BuildDealsPage(dp, { head = head, text = text, grid = grid }) end
    local mp = newPage("mine")
    if self.BuildMinePage then self:BuildMinePage(mp, { head = head, text = text, grid = grid }) end
    self.page = "bags"
end

function M:ShowPage(id)
    local P = self.panel
    if not (P and P.pages) then return end
    self.page = id
    for k, f in pairs(P.pages) do f:SetShown(k == id) end
    for k, b in pairs(P.tabs) do b:SetActive(k == id) end
    if id ~= "market" then self:LedgerRefresh() end
end

local function age(t) return (M.Ago and M.Ago(t)) or "" end

-- repaint the Ledger page that is open
function M:LedgerRefresh()
    local P = self.panel
    if not (P and P.pages) then return end
    local id = self.page or "market"
    if id == "bags" then
        self:PaintBags()
    elseif id == "mine" then
        if self.PaintMine then self:PaintMine() end
    elseif id == "deals" then
        if self.PaintDeals then self:PaintDeals() end
    elseif id == "overview" then
        local o = P.pages.overview
        local sug = self:Suggestions()
        for i, c in ipairs(o.cards) do
            local s = sug[i]
            if s then
                local k = KIND[s.kind] or KIND.info
                c.edge:SetColorTexture(k[1], k[2], k[3], 1)
                c.kind:SetText(("|cff%02x%02x%02x%s|r"):format(floor(k[1] * 255), floor(k[2] * 255), floor(k[3] * 255), k[4]))
                c.conf:SetText((CONFCOL[s.conf] or "") .. (CONF[s.conf] or "") .. "|r")
                c.sug = s
                if ns.Art then ns.Art.SetIcon(c.ico, s.kind) end
                c.title:SetText(s.title); c.body:SetText(s.body); c:Show()
            else
                c.sug = nil
                c:Hide()
            end
        end
        local L = self:Learned()
        local v = { int(L.scans), int(L.items), int(L.sales), int(L.vendorPrices), int(L.recipes) }
        for i = 1, 5 do o.stats[i]:SetText(v[i]) end
        o.foot:SetText(("Confidence: %s%s|r (%s). Figures are estimates from your own scans, mail and vendor visits, not promises. Auction cut used: %.1f%% (%s)."):format(
            CONFCOL[L.conf] or "", CONF[L.conf] or L.conf, L.why, L.cut * 100, L.cutLearned and "learned from your sale mails" or "assumed 5% until Ledger reads 3 of your sale mails"))
    elseif id == "crafting" then
        local c = P.pages.crafting
        local rows, skipped = self:CraftingTable()
        local profs = {}
        for name, data in pairs(self:MyRecipes()) do profs[#profs + 1] = ((ns.Art and ns.Art.icon("prof:" .. name, 14) or "") .. " %s (%d)"):format(name, data.count or 0) end
        table.sort(profs)
        c.grid:Clear()
        c.rids = {}
        if #profs == 0 then
            c.sub:SetText("")
            c.msg:SetText("Ledger has not read any recipes yet.\nOpen each of your profession windows once. Ledger reads only the recipes your character has learned, and shows nothing for professions you do not have.")
            return
        end
        c.sub:SetText(("Professions read: %s.%s"):format(table.concat(profs, ", "),
            skipped > 0 and (" %d recipe%s hidden: a price is still missing, which a scan or a vendor visit will fill in."):format(skipped, skipped == 1 and "" or "s") or ""))
        c.msg:SetText(#rows == 0 and "No recipe has enough price data yet. Scan the auction house and visit vendors that sell materials." or "")
        -- keep the focused recipe visible even when it is far down the list
        local show = {}
        for i = 1, min(#rows, #c.grid.rows) do show[i] = rows[i] end
        if self.focusRid and #rows > #c.grid.rows then
            local found
            for _, r in ipairs(show) do if r.id == self.focusRid then found = true end end
            if not found then
                for _, r in ipairs(rows) do if r.id == self.focusRid then show[#c.grid.rows] = r break end end
            end
        end
        for i = 1, #show do
            local r = show[i]
            local col = r.profit > 0 and "|cff73d98c" or "|cffe0705a"
            local range = r.points >= 3 and ("%s to %s"):format(money(r.low), money(r.high)) or "|cff9a9aa6not enough history|r"
            local dm = r.demand
            local word, wc = self:SpeedWord(dm)
            local speed = wc .. word .. "|r"
            c.rdata = c.rdata or {}
            c.rdata[i] = r
            c.grid:Set(i, (ns.Art and ns.Art.icon("prof:" .. (r.prof or ""), 14) or "") .. " " .. (r.name or self:ItemName(r.out) or "?"), money(r.cost), col .. money(r.profit) .. "|r", range, speed)
            c.rids[i] = r.id
        end
        c.hint:SetText("Click a recipe to open it in your profession window (if that profession is open).")
        self:PaintFocus()
    elseif id == "sales" then
        local s = P.pages.sales
        local list, total, n = self:SalesSummary()
        s.grid:Clear()
        if #list == 0 then
            s.sub:SetText("")
            s.msg:SetText("No sales recorded yet.\nOpen your mailbox after auctions sell, and visit vendors. Ledger reads sale mail and notes what you sell to vendors; it never takes or deletes anything.")
            return
        end
        s.msg:SetText("")
        s.sub:SetText(("%d sale%s recorded, %s earned in total after fees."):format(n, n == 1 and "" or "s", money(total)))
        for i = 1, min(#list, #s.grid.rows) do
            local e = list[i]
            local nm = e.id and self:ItemName(e.id) or e.name or "?"
            local where = (e.ah > 0 and e.vendor > 0) and "Auction + vendor" or (e.ah > 0 and "Auction" or "Vendor")
            s.grid:Set(i, nm, int(e.count), money(floor(e.net / max(1, e.count))), money(e.net), where)
        end
    elseif id == "learned" then
        local L = self:Learned()
        local first = select(2, self:ScanStats())
        P.pages.learned.body:SetText(table.concat({
            ("|cffe8b34fPrice book|r  %s. Each faction has its own auction house, so each keeps its own scans. The character you are on decides which book you see."):format(self:Key()),
            ("|cffe8b34fScans|r  %d saved%s. Each full scan adds a price point per item; the more scans over more days, the better trends and ranges become."):format(L.scans, first and (", first " .. age(first)) or ""),
            ("|cffe8b34fItems priced|r  %s items have a saved price on this realm and faction."):format(int(L.items)),
            ("|cffe8b34fYour sales|r  %d recorded from sale mail and vendors. They show what really sold for you, and teach the real auction cut."):format(L.sales),
            ("|cffe8b34fVendor prices|r  %d. Learned when you open a vendor window or buy something."):format(L.vendorPrices),
            ("|cffe8b34fRecipes|r  %d learned recipes read from your profession windows. Nothing is read for professions you do not have."):format(L.recipes),
            ("|cffe8b34fUsual prices|r  Every scan updates each item's usual price and usual swing, so Deals can tell cheap from normal for that item. %s"):format(self:CompareLine() or "Scan again to see how prices moved."),
            ("|cffe8b34fAuction cut|r  %.1f%%, %s."):format(L.cut * 100, L.cutLearned and "learned from your own sale mails" or "assumed until Ledger reads 3 of your sale mails"),
            "",
            ("|cffe8b34fHow sure is Ledger?|r  %s%s|r: %s."):format(CONFCOL[L.conf] or "", CONF[L.conf] or L.conf, L.why),
            "",
            "Ledger cannot see what other players buy. Selling speed is judged only from supply falling between your scans (an upper bound, because expired and cancelled listings also remove supply) and from your own sales. Treat every number as a range, not a promise.",
        }, "\n"))
    end
end

-- highlight the focused recipe row on the Crafting page
function M:PaintFocus()
    local P = self.panel
    local c = P and P.pages and P.pages.crafting
    if not c then return end
    for i, row in ipairs(c.grid.rows) do
        local on = c.rids[i] and c.rids[i] == self.focusRid
        if on then row.btn.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.22)
        elseif c.rids[i] and row.btn:IsMouseOver() then row.btn.hl:SetColorTexture(1, 1, 1, 0.08)     -- keep the hover while the page repaints
        else row.btn.hl:SetColorTexture(1, 1, 1, 0) end
    end
end

-- a suggestion card was clicked
function M:JumpTo(s)
    if s.rid then
        self:FocusRecipe(s.rid, false)
    elseif s.item then
        self:ShowPage("market")
        self:SelectItem(s.item)
        if self.panel and self.panel.list then self.panel.list:Redraw() end
    end
end

-- show the Crafting page with one recipe highlighted; with open=true also open it in the game's profession window.
-- The window open on that profession: jump to the recipe. Closed: open the profession and jump once it is ready.
-- When the game must not be asked to open windows (the controller bar is up), the recipe is remembered and
-- shown as soon as you open that profession yourself.
function M:FocusRecipe(rid, open)
    self.focusRid = rid
    if self.page ~= "crafting" then self:ShowPage("crafting") else self:LedgerRefresh() end
    self:PaintFocus()
    local c = self.panel and self.panel.pages and self.panel.pages.crafting
    if not (c and open) then return end
    local prof, rec
    for name, data in pairs(self:MyRecipes()) do
        if data.list and data.list[rid] then prof, rec = name, data.list[rid] end
    end
    if not prof then return end
    local what = rec.name or "this recipe"
    if self:ProfessionOpen(prof) then
        local T = _G.C_TradeSkillUI
        pcall(T.OpenRecipe, rid)
        c.hint:SetText(("Showing %s in %s."):format(what, prof))
        return
    end
    self.pendingRecipe = { rid = rid, prof = prof, at = (_G.time and time()) or 0 }
    local T, line = _G.C_TradeSkillUI, self:SkillLineOf(prof)
    if T and T.OpenTradeSkill and line and not (InCombatLockdown and InCombatLockdown()) and ns.MayOpenGameUI() and pcall(T.OpenTradeSkill, line) then
        c.hint:SetText(("Opening %s at %s..."):format(prof, what))
    else
        c.hint:SetText(("Open your %s window: Evertally will jump to %s."):format(prof, what))
    end
end

-- the game's profession window is open on this profession
function M:ProfessionOpen(prof)
    local T = _G.C_TradeSkillUI
    if not (T and T.IsTradeSkillReady and T.GetBaseProfessionInfo) then return false end
    local okR, ready = pcall(T.IsTradeSkillReady)
    if not (okR and ready) then return false end
    local okP, info = pcall(T.GetBaseProfessionInfo)
    local name = okP and type(info) == "table" and (info.professionName or info.parentProfessionName)
    return name == prof
end

-- the game's id for a profession (saved when its recipes were read, else looked up in your professions)
function M:SkillLineOf(prof)
    local data = self:MyRecipes()[prof]
    if data and data.skillLine then return data.skillLine end
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local list = { pcall(GetProfessions) }
    for i = 2, #list do
        local idx = list[i]
        if idx then
            local ok, name, _, _, _, _, _, line = pcall(GetProfessionInfo, idx)
            if ok and name == prof and type(line) == "number" then return line end
        end
    end
end

-- a profession window opened: if a recipe is waiting for it, show it (a moment later, once the window is built)
function M:OpenPending()
    local p = self.pendingRecipe
    if not p then return end
    if ((_G.time and time()) or 0) - p.at > 300 then self.pendingRecipe = nil; return end
    if not self:ProfessionOpen(p.prof) then return end
    self.pendingRecipe = nil
    C_Timer.After(0.3, function()
        local T = _G.C_TradeSkillUI
        if T and T.OpenRecipe and M:ProfessionOpen(p.prof) then pcall(T.OpenRecipe, p.rid) end
    end)
end
