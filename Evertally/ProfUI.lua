-- Professions page (Journal): quick money-making recipes from your own auction scans, what you crafted
-- recently, and this week's estimated profit. Read-only: it never crafts, buys, posts or sells.
local ADDON, ns = ...
local M = ns.modules and ns.modules.crafts
if not M then return end
local F = ns.Format
local ACCENT = { 0.55, 0.78, 0.55 }
local FW = 778
local ROWS, RECENT = 8, 7

local COLS = { name = 12, cost = 318, net = 404, profit = 490, range = 576, demand = 690 }

local function money(c, signed) return (F and F.Money and F.Money(c, signed)) or tostring(c) end

local function ago(t)
    local d = ((time and time()) or 0) - (t or 0)
    if d < 90 then return "just now" end
    if d < 3600 then return ("%d min ago"):format(d / 60) end
    if d < 86400 then return ("%d h ago"):format(d / 3600) end
    return ("%d d ago"):format(d / 86400)
end

-- text(parent, str, x, y, w, template, color) or text(parent, str, template, x, y, w, color)
local function text(parent, str, a, b, c, d, e)
    local template, x, y, w, color
    if type(a) == "string" then template, x, y, w, color = a, b, c, d, e
    else x, y, w, template, color = a, b, c, d, e end
    return ns.Hub.Text(parent, str, template or "GameFontHighlightSmall", x, y, w, color)
end

function M:BuildPage(body)
    local H = ns.Hub
    local ui = {}
    body.ui = ui

    -- banner: the week at a glance
    local ban = H.Card(body, FW, 74)
    ban:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ui.ban = ban
    text(ban, "Professions", "GameFontNormal", 16, -10, 300, ACCENT)
    ui.note = text(ban, "", "GameFontHighlightSmall", 16, -30, 740, nil, { 0.7, 0.7, 0.75 })
    ui.stats = {}
    local labels = { "Crafted this week", "Est. profit (crafted)", "Sold this week", "Earned from sales" }
    for i, l in ipairs(labels) do
        local x = 16 + (i - 1) * 185
        ui.stats[i] = { text(ban, "--", x, -46, 170, "GameFontHighlight"), text(ban, l, x, -62, 170, "GameFontHighlightSmall", { 0.6, 0.6, 0.66 }) }
    end
    ui.stats[1][2]:ClearAllPoints(); ui.stats[1][2]:SetPoint("TOPLEFT", ban, "TOPLEFT", 16, -58)

    -- profession selector
    ui.sel = {}
    for i = 1, 8 do
        local b = ns.Widgets.Button(body, "", 96, function() M.selected = ui.sel[i].prof; M:PaintPage(body) end)
        b:SetPoint("TOPLEFT", body, "TOPLEFT", 4 + (i - 1) * 100, -82)
        b:Hide()
        ui.sel[i] = b
    end

    -- quick wins table
    local wins = H.Card(body, FW, 24 + 18 + ROWS * 19 + 8)
    wins:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -112)
    ui.wins = wins
    ui.winTitle = text(wins, "Quick wins", "GameFontNormal", 16, -8, 500, ACCENT)
    ui.winSub = text(wins, "", "GameFontHighlightSmall", 140, -10, 620, nil, { 0.7, 0.7, 0.75 })
    local heads = { name = "Recipe", cost = "Materials", net = "Sells for*", profit = "Profit", range = "2-week range", demand = "Demand" }
    for k, v in pairs(heads) do text(wins, v, COLS[k] + 4, -28, 100, "GameFontNormalSmall", { 0.85, 0.7, 0.4 }) end
    ui.row = {}
    for i = 1, ROWS do
        local y = -46 - (i - 1) * 19
        local r = {}
        for k in pairs(COLS) do r[k] = text(wins, "", COLS[k] + 4, y, k == "name" and 300 or 110) end
        ui.row[i] = r
    end
    ui.winMsg = text(wins, "", "GameFontHighlight", 16, -60, 740, nil, { 0.75, 0.75, 0.8 })
    ui.winMsg:SetWordWrap(true)

    -- recent crafts
    local top = 112 + 24 + 18 + ROWS * 19 + 8 + 8
    local rec = H.Card(body, FW, 24 + RECENT * 18 + 12)
    rec:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -top)
    ui.rec = rec
    text(rec, "Recently crafted", "GameFontNormal", 16, -8, 300, ACCENT)
    ui.recMsg = text(rec, "", "GameFontHighlightSmall", 16, -30, 740, nil, { 0.7, 0.7, 0.75 })
    ui.recRow = {}
    for i = 1, RECENT do
        local y = -28 - (i - 1) * 18
        ui.recRow[i] = { when = text(rec, "", 16, y, 90, nil, { 0.6, 0.6, 0.66 }), name = text(rec, "", 110, y, 330), n = text(rec, "", 450, y, 60),
            prof = text(rec, "", 520, y, 110, nil, { 0.7, 0.7, 0.75 }), profit = text(rec, "", 640, y, 120) }
    end
end

function M:PaintPage(body)
    local ui = body and body.ui
    if not ui then return end
    local a = ns.Auction
    local week = self:Week()
    ui.stats[1][1]:SetText(tostring(week.crafted))
    ui.stats[2][1]:SetText(week.crafted > 0 and money(week.estProfit, true) or "--")
    ui.stats[3][1]:SetText(tostring(week.sold))
    ui.stats[4][1]:SetText(week.sold > 0 and money(week.soldNet) or "--")
    local conf, why = "low", "no scan yet"
    if a and a.Confidence then conf, why = a:Confidence() end
    ui.note:SetText(("Prices come from your own auction scans (%s: %s). Everything is an estimate after the auction cut; sales are the ones Evertally has read from your mail."):format(conf, why))

    local profs = self:Professions()
    for i = 1, #ui.sel do
        local b, p = ui.sel[i], profs[i]
        if p then
            b.prof = p.name
            b:SetLabel(p.name)
            b:Show()
            b:SetActive(self.selected == p.name)
        else
            b:Hide()
        end
    end
    if not self.selected or not (function() for _, p in ipairs(profs) do if p.name == self.selected then return true end end end)() then
        self.selected = profs[1] and profs[1].name or nil
        for i = 1, #ui.sel do if ui.sel[i]:IsShown() then ui.sel[i]:SetActive(ui.sel[i].prof == self.selected) end end
    end

    for _, r in ipairs(ui.row) do for _, fs in pairs(r) do fs:SetText("") end end
    ui.winMsg:SetText("")
    if not self.selected then
        ui.winTitle:SetText("Quick wins")
        ui.winSub:SetText("")
        ui.winMsg:SetText("No recipes read yet. Open each of your profession windows once so Evertally can read the recipes you know, then scan the auction house.")
    else
        local rows, hidden, total = self:Wins(self.selected, ROWS)
        ui.winTitle:SetText(self.selected)
        ui.winSub:SetText(("best recipes by profit per craft%s"):format(hidden > 0 and ("  -  " .. hidden .. " need a material price from a scan") or ""))
        if #rows == 0 then
            ui.winMsg:SetText(total == 0 and "Nothing pays after materials and the auction cut at the prices in your last scan, or the prices are still missing. Scan the auction house (and again on another day for trends)."
                or "")
        end
        for i, e in ipairs(rows) do
            local r = ui.row[i]
            r.name:SetText(e.name or (a and a:ItemName(e.out)) or "?")
            r.cost:SetText(money(e.cost))
            r.net:SetText(money(math.floor(e.revenue)))
            r.profit:SetText("|cff73d98c" .. money(math.floor(e.profit)) .. "|r")
            if (e.points or 0) >= 3 then
                r.range:SetText(("%s to %s"):format(money(math.floor(e.low), true), money(math.floor(e.high), true)))
            else
                r.range:SetText("|cff9a9aa6not enough history|r")
            end
            local dm = e.demand
            if dm and dm.kind ~= "unknown" then
                local col = (dm.kind == "steady" and "|cff73d98c") or ((dm.kind == "burst" or dm.kind == "spike") and "|cffe0a050") or "|cffc8c8d0"
                r.demand:SetText(col .. dm.label .. "|r")
            else
                r.demand:SetText("|cff9a9aa6unknown|r")
            end
        end
    end

    local recent = self:Recent(RECENT)
    ui.recMsg:SetText("")
    for i = 1, RECENT do
        local r, e = ui.recRow[i], recent[i]
        if e then
            r.when:SetText(ago(e.t))
            r.name:SetText((a and a:ItemName(e.out)) or e.name or "?")
            r.n:SetText("x" .. e.n)
            r.prof:SetText(e.prof or "")
            if e.profit then
                local per = e.profit
                r.profit:SetText((per >= 0 and "|cff73d98c" or "|cffe0705a") .. "~" .. money(math.floor(per), true) .. " each craft|r")
            else r.profit:SetText("") end
        else
            for _, fs in pairs(r) do fs:SetText("") end
        end
    end
    if #recent == 0 then
        ui.recMsg:SetText(self.db.trackCrafts and "Nothing yet. Crafts are noted as you make them." or "Crafting history is turned off in Settings > Professions.")
    end
    ui.winTip = nil
end

function M.Page()
    return {
        id = "crafts", title = "Professions", icon = "prof:First Aid", sub = "Quick crafting wins from your auction scans, and what you have crafted.",
        help = "Quick wins rank the recipes you know by profit per craft: what the item sells for after the auction cut, minus its materials, all at the prices from your last scan. *Sells for is after the cut. Crafts are noted when you make them, and sales come from the auction mail Evertally has read. Everything is an estimate, never a promise, and Evertally only reads: it never crafts, buys, posts or sells for you.",
        build = function(body) M:BuildPage(body) end,
        refresh = function(body) M:PaintPage(body) end,
        onShow = function(body) M:PaintPage(body) end,
    }
end
ns.Crafts = M
