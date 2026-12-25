-- Evertally hub: ONE window for everything, in the game's own window style.
--   left rail   : Home, then one entry per module, Settings at the bottom
--   page area   : each page has a title, a one-line explanation and a "?" button that says what the page is for
-- Module pages explain the module, show whether it is on, and open its own tools. Ledger and Settings live inside the hub.
-- Everything is built defensively: if a native frame template is missing the hub falls back to Evertally's own panel.
local ADDON, ns = ...
local Hub = {}
ns.Hub = Hub
local F = ns.Format
local Art, W = ns.Art, ns.Widgets
local ACCENT = (Art and Art.GOLD) or { 0.91, 0.70, 0.31 }

local HW, HH = 1020, 740          -- hub size at scale 1
local RAIL_W = 176
local AREA_X, AREA_Y = 196, -68   -- page area origin inside the hub
local AREA_W, AREA_H = 800, 650

Hub.pages, Hub.order = {}, {}
Hub.current = nil

-- text for module pages: what it is for, how to use it (only things Evertally really does)
local HOW = {
    nextup = { "A small list on the right of the screen that ranks what to hand in, work on or pick up first, by XP per minute with travel counted.",
        "A slider runs from Relaxed to Speedrun. Right-click a row to skip it, see its details or abandon it.", "Turning it on hides the game's own quest tracker; turning it off brings it back." },
    zones = { "Shows where to quest next for your level, with routes, flight paths and boat or zeppelin hops.",
        "Pick a quest and Evertally sets a map waypoint.", "Open it any time with /et quest or Shift-click the minimap button." },
    handy = { "Your own map notes, plus a finder for trainers, vendors, flight masters, innkeepers and more.",
        "Alt+click the world map to drop a note. Notes can be shared by all your characters or kept per character.", "Find sorts the nearest first." },
    talk = { "A readable dialogue box for quest and NPC text.", "Press Space to continue, accept a quest and turn it in.",
        "Turn the typewriter effect, speed and portrait on or off in Settings." },
    pace = { "Experience per hour, time to level and kills to level, for this session and a rolling window.",
        "Numbers show a dash until the timer has warmed up.", "Choose between the compact bar and the full tracker windows below." },
    purse = { "Gold per hour with income and spending broken out, so farmed gold is not mixed with what you spent.",
        "Vendor sales can be counted as farmed gold in Settings.", "Choose between the compact bar and the full tracker windows below." },
}

---------------------------------------------------------------------
-- small building blocks (shared look for every page)
---------------------------------------------------------------------
local function setBackdrop(f, bg, edge)
    if not f.SetBackdrop then return false end
    pcall(f.SetBackdrop, f, {
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    f:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
    return true
end

-- a card: framed block with a gold accent bar on the left
function Hub.Card(parent, w, h)
    local ok, c = pcall(CreateFrame, "Frame", nil, parent, "BackdropTemplate")
    if not ok or not c then c = CreateFrame("Frame", nil, parent) end
    c:SetSize(w, h)
    if not setBackdrop(c, { 0.07, 0.065, 0.06, 0.95 }, { 0.55, 0.45, 0.25, 0.9 }) then
        c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints(c); c.bg:SetColorTexture(0.08, 0.07, 0.07, 0.95)
    end
    c.bar = c:CreateTexture(nil, "ARTWORK")
    c.bar:SetPoint("TOPLEFT", c, "TOPLEFT", 3, -3)
    c.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 3, 3)
    c.bar:SetWidth(3)
    c.bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    return c
end

local function label(parent, text, font, x, y, w, color)
    local l = W.Label(parent, text, font)
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if w then l:SetWidth(w); l:SetJustifyH("LEFT") end
    if color then l:SetTextColor(color[1], color[2], color[3]) end
    return l
end
Hub.Text = label

local function tip(frame, title, text)
    if W.Tip then W.Tip(frame, title, text) end
end

-- a small switch-style on/off using the shared button look
local function onOffButton(parent, id)
    local m = ns.modules[id]
    local b
    b = W.Button(parent, "", 70, function()
        if m.db.enabled then ns:DisableModule(id) else ns:EnableModule(id) end
        Hub:RefreshPage()
    end)
    b.Refresh = function()
        b:SetLabel(m.db.enabled and "On" or "Off")
        b:SetActive(m.db.enabled)
    end
    b:SetTip("Turn the module on or off", "Off means it does nothing and uses no memory for tracking. Your saved data is kept.")
    return b
end

local function money(c) return (F and F.Money and F.Money(c)) or tostring(c) end

local function safe(f, ...)
    local ok, a, b, c = pcall(f, ...)
    if ok then return a, b, c end
end

---------------------------------------------------------------------
-- page registry
--   spec: { id, title, sub, icon, help, build = function(page), refresh = function(page), onShow, onHide, noHeader }
---------------------------------------------------------------------
function Hub:AddPage(spec)
    self.pages[spec.id] = spec
    self.order[#self.order + 1] = spec.id
end

-- a hub page frame with a title, subtitle and help text, built on first show
local function pageFrame(self, spec)
    local p = CreateFrame("Frame", nil, self.area)
    p:SetAllPoints(self.area)
    p:Hide()
    spec.frame = p
    if not spec.noHeader then
        local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        t:SetPoint("TOPLEFT", p, "TOPLEFT", 4, 0)
        t:SetText((Art and spec.icon and (Art.icon(spec.icon, 22) .. " ") or "") .. spec.title)
        t:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
        local s = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        s:SetPoint("TOPLEFT", p, "TOPLEFT", 6, -26)
        s:SetWidth(AREA_W - 60)
        s:SetJustifyH("LEFT")
        s:SetText(spec.sub or "")
        s:SetTextColor(0.7, 0.7, 0.74)
        local q = W.Button(p, "?", 22, function() end)
        q:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, 0)
        q:SetTip("About this page", spec.help or spec.sub or "")
        local line = p:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.4)
        line:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -44)
        line:SetSize(AREA_W - 8, 1)
        p.body = CreateFrame("Frame", nil, p)
        p.body:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -54)
        p.body:SetSize(AREA_W, AREA_H - 54)
    else
        p.body = p
    end
    if spec.build then
        local ok, err = pcall(spec.build, p.body, p)
        if not ok then spec.broken = err; Hub.ShowBroken(p, spec, err) end
    end
    return p
end

-- one page failing never takes the window down: it says what went wrong, and the error still goes to the error window
function Hub.ShowBroken(p, spec, err)
    local fs = p.brokenText
    if not fs then
        fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", p, "TOPLEFT", 20, -80); fs:SetWidth(AREA_W - 60); fs:SetJustifyH("LEFT")
        p.brokenText = fs
    end
    fs:SetText("|cffff7060This page hit an error and could not be shown.|r\nThe rest of Evertally keeps working. Tell Claude \"check\" and it can read the error.\n\n|cff9a9aa5" .. tostring(err) .. "|r")
    fs:Show()
    local h = _G.geterrorhandler and geterrorhandler()
    if h and C_Timer then C_Timer.After(0, function() pcall(h, err) end) end
    if ns.Debug and ns.Debug.Note then pcall(ns.Debug.Note, ns.Debug, "page " .. tostring(spec.id) .. ": " .. tostring(err)) end
end

---------------------------------------------------------------------
-- window
---------------------------------------------------------------------
local function makeFrame()
    for _, tmpl in ipairs({ "PortraitFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, f = pcall(CreateFrame, "Frame", "EvertallyHub", UIParent, tmpl)
        if ok and f then return f, tmpl end
    end
    local f = CreateFrame("Frame", "EvertallyHub", UIParent)
    if Art and Art.Panel then Art.Panel(f, { divider = 27 }) end
    return f, "own"
end

local function setTitle(f, text)
    if f.SetTitle then pcall(f.SetTitle, f, text); return end
    if f.TitleText then f.TitleText:SetText(text); return end
    if f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text); return end
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOP", f, "TOP", 0, -8); t:SetText(text)
end

-- window size: 1 normally; Wayfarer mode makes it bigger for touch. Never larger than the screen allows.
function Hub:FitScale()
    local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 768
    local want = (ns.db and ns.db.general and ns.db.general.hubScale) or 1
    return math.max(0.5, math.min(want, (sh - 40) / HH))
end

function Hub:ApplyScale()
    if self.frame then self.frame:SetScale(self:FitScale()) end
end

function Hub:Create()
    if self.frame then return end
    self:Init()
    local f, kind = makeFrame()
    self.frame, self.kind = f, kind
    f:SetSize(HW, HH)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    setTitle(f, "Evertally  |cff9a9aa5v" .. tostring(ns.version) .. "|r")
    local portrait = Art and Art.Game and Art.Game("compass")
    if portrait and f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, portrait) end
    ns.EscClose("EvertallyHub")
    -- fit small screens
    local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 768
    f:SetScale(self:FitScale())

    -- rail
    local rail = CreateFrame("Frame", nil, f)
    rail:SetPoint("TOPLEFT", f, "TOPLEFT", 14, AREA_Y)
    rail:SetSize(RAIL_W, AREA_H)
    rail.bg = rail:CreateTexture(nil, "BACKGROUND")
    rail.bg:SetAllPoints(rail)
    rail.bg:SetColorTexture(0, 0, 0, 0.35)
    self.rail = rail
    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    div:SetPoint("TOPLEFT", f, "TOPLEFT", AREA_X - 10, AREA_Y)
    div:SetSize(1, AREA_H)

    self.area = CreateFrame("Frame", nil, f)
    self.area:SetPoint("TOPLEFT", f, "TOPLEFT", AREA_X, AREA_Y)
    self.area:SetSize(AREA_W, AREA_H)

    self.btns = {}
    -- fit every page in the rail: rows shrink as pages are added, and past the smallest size the rail scrolls
    local nRows, nGaps = 0, 0
    for _, id in ipairs(self.order) do nRows = nRows + 1; if self.pages[id].gap then nGaps = nGaps + 1 end end
    local STEP, GAPH = 32, 24
    if 8 + nRows * STEP + nGaps * GAPH > AREA_H then
        GAPH = 20
        STEP = math.max(24, math.floor((AREA_H - 12 - nGaps * GAPH) / math.max(1, nRows)))
    end
    local ROWH = STEP - 4
    local ICON = math.min(26, ROWH - 2)
    local holder = CreateFrame("ScrollFrame", nil, rail)
    holder:SetAllPoints(rail)
    local inner = CreateFrame("Frame", nil, holder)
    inner:SetSize(RAIL_W, 8 + nRows * STEP + nGaps * GAPH + 8)
    holder:SetScrollChild(inner)
    holder:EnableMouseWheel(true)
    holder:SetScript("OnMouseWheel", function(self, d)
        local maxS = math.max(0, inner:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(maxS, self:GetVerticalScroll() - d * 40)))
    end)
    local railParent = rail
    rail = inner
    local y = -8
    for _, id in ipairs(self.order) do
        local spec = self.pages[id]
        if spec.gap then
            y = y - (GAPH - 20)
            local line = rail:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.4)
            line:SetPoint("TOPLEFT", rail, "TOPLEFT", 10, y); line:SetPoint("TOPRIGHT", rail, "TOPRIGHT", -10, y); line:SetHeight(1)
            local hdr = rail:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            hdr:SetPoint("TOPLEFT", rail, "TOPLEFT", 12, y - 5)
            hdr:SetText(spec.section or "")
            hdr:SetTextColor(0.65, 0.55, 0.35)
            y = y - 20
        end
        local b = CreateFrame("Button", nil, rail)
        b:SetSize(RAIL_W - 16, ROWH)
        b:SetPoint("TOPLEFT", rail, "TOPLEFT", 8, y)
        -- slot: dark fill with a thin gold-brown border
        b.edge = b:CreateTexture(nil, "BACKGROUND", nil, -2)
        b.edge:SetAllPoints(b)
        b.edge:SetColorTexture(0.42, 0.33, 0.16, 0.9)
        b.fill = b:CreateTexture(nil, "BACKGROUND", nil, -1)
        b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        b.fill:SetColorTexture(0.10, 0.09, 0.08, 1)
        b.hl = b:CreateTexture(nil, "HIGHLIGHT")
        b.hl:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        b.hl:SetColorTexture(1, 0.85, 0.5, 0.10)
        b.sel = b:CreateTexture(nil, "BACKGROUND")
        b.sel:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.sel:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        b.sel:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.28)
        b.sel:Hide()
        b.mark = b:CreateTexture(nil, "ARTWORK")
        b.mark:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
        b.mark:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
        b.mark:SetWidth(3)
        b.mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        b.mark:Hide()
        b.iedge = b:CreateTexture(nil, "ARTWORK", nil, 0)
        b.iedge:SetSize(ICON, ICON)
        b.iedge:SetPoint("LEFT", b, "LEFT", 8, 0)
        b.iedge:SetColorTexture(0, 0, 0, 1)
        b.ico = b:CreateTexture(nil, "ARTWORK", nil, 1)
        b.ico:SetSize(ICON - 4, ICON - 4)
        b.ico:SetPoint("CENTER", b.iedge, "CENTER", 0, 0)
        if Art then Art.SetIcon(b.ico, spec.icon or "dot") end
        b.txt = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        b.txt:SetPoint("LEFT", b.iedge, "RIGHT", 8, 0)
        b.txt:SetText(spec.title)
        if #spec.title > 11 and b.txt.SetFontObject then b.txt:SetFontObject("GameFontNormalSmall") end
        b:SetScript("OnClick", function() Hub:Show(id) end)
        tip(b, spec.title, spec.railTip or spec.sub or "")
        self.btns[id] = b
        y = y - STEP
    end
    rail = railParent
    -- build the pages (after the rail so a page can refer to it)
    for _, id in ipairs(self.order) do pageFrame(self, self.pages[id]) end
end

function Hub:Paint()
    for id, b in pairs(self.btns or {}) do
        local on = (id == self.current)
        b.sel:SetShown(on); b.mark:SetShown(on)
        b.txt:SetTextColor(on and 1 or 0.85, on and 0.9 or 0.8, on and 0.6 or 0.6)
        -- a module that is switched off is dimmed and tagged "off"; modules that are on show nothing extra
        local m = ns.modules[id]
        local off = m and m.db and not m.db.enabled
        if b.dot then b.dot.check:SetShown(not off) end
        if off then b.txt:SetTextColor(0.55, 0.55, 0.55) end
        if b.ico.SetDesaturated then b.ico:SetDesaturated(off and true or false) end
        b.ico:SetAlpha(off and 0.6 or 1)
    end
end

function Hub:Show(id)
    if not self.frame then self:Create() end
    if not self.pages[id] then id = "home" end
    local old = self.pages[self.current]
    if old and old.onHide and old.frame:IsShown() then old.onHide(old.frame) end
    self.current = id
    ns.db.hubPage = id
    for k, spec in pairs(self.pages) do spec.frame:SetShown(k == id) end
    local spec = self.pages[id]
    if spec.onShow and not spec.broken then
        local ok, err = pcall(spec.onShow, spec.frame.body, spec.frame)
        if not ok then spec.broken = err; Hub.ShowBroken(spec.frame, spec, err) end
    end
    self:Paint()
    self:RefreshPage()
end

function Hub:RefreshPage()
    local spec = self.pages[self.current]
    if spec and spec.refresh and spec.frame and spec.frame:IsShown() and not spec.broken then
        local ok, err = pcall(spec.refresh, spec.frame.body, spec.frame)
        if not ok then spec.broken = err; Hub.ShowBroken(spec.frame, spec, err) end
    end
    self:Paint()
end

function Hub:Open(id)
    if not self.frame then self:Create() end
    self.frame:Show()
    self:Show(id or ns.db.hubPage or "home")
end

function Hub:Toggle(id)
    if self.frame and self.frame:IsShown() and (not id or self.current == id) then self.frame:Hide() else self:Open(id) end
end

function Hub:IsOn(id) return self.frame and self.frame:IsShown() and self.current == id end

---------------------------------------------------------------------
-- Home: a dashboard of cards
---------------------------------------------------------------------

-- one card on the Home page that opens a page when clicked
local function homeCard(body, col, row, title, icon, page, tipText)
    local c = Hub.Card(body, 386, 120)
    c:SetPoint("TOPLEFT", body, "TOPLEFT", 4 + col * 396, -96 - row * 128)
    local ic = c:CreateTexture(nil, "ARTWORK"); ic:SetSize(22, 22); ic:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -10)
    if Art then Art.SetIcon(ic, icon) end
    c.title = label(c, title, "GameFontNormal", 44, -14, 280, ACCENT)
    c.line1 = label(c, "", "GameFontHighlightLarge", 18, -38, 350)
    c.line2 = label(c, "", "GameFontHighlightSmall", 18, -62, 350, { 0.75, 0.75, 0.8 })
    c.line2:SetHeight(48); c.line2:SetJustifyV("TOP")
    -- one small arrow instead of a labelled button
    c.go = W.Button(c, ">", 24, function() Hub:Show(page) end)
    c.go:SetHeight(22)
    c.go:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -10)
    c.go:SetTip(title, tipText or "Open this page.")
    return c
end

-- build the Home page cards
local function buildHome(body)
    local H = {}
    body.cards = H
    -- journal strip: who you are, your title, and the headline numbers
    local strip = Hub.Card(body, AREA_W - 8, 84)
    strip:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -4)
    H.strip = strip
    strip.name = label(strip, "", "GameFontHighlightLarge", 18, -12, 480)
    strip.title = label(strip, "", "GameFontNormal", 18, -38, 480, ACCENT)
    strip.sub = label(strip, "", "GameFontHighlightSmall", 18, -58, 480, { 0.75, 0.75, 0.8 })
    strip.fish = label(strip, "", "GameFontHighlight", 520, -14, 240)
    strip.fish2 = label(strip, "", "GameFontHighlightSmall", 520, -34, 240, { 0.75, 0.75, 0.8 })
    H.next = homeCard(body, 0, 0, "Next quest", "turnin", "nextup", "Opens Quest Compass, the ranked quest list.")
    H.pace = homeCard(body, 1, 0, "Experience", "star", "pace", "Opens Pace: XP per hour and time to level.")
    H.gold = homeCard(body, 0, 1, "Gold", "coin", "purse", "Opens Purse: gold per hour, farmed versus spent.")
    H.ledger = homeCard(body, 1, 1, "Ledger", "rail:ledger", "auction", "Opens Ledger: auction prices and your sales.")
    H.way = homeCard(body, 0, 2, "Waymarks", "pin", "handy", "Opens your map notes and the finder.")
    H.stats = homeCard(body, 1, 2, "Learned so far", "log", "auction", "Opens Ledger, where its prices and sales are kept.")
end

-- fill the Home page cards with current numbers (XP/hr, gold, zone, fishing...)
local function refreshHome(body)
    local H = body.cards
    if not H then return end
    -- journal strip
    local nm = (UnitName and UnitName("player")) or "Adventurer"
    local lvl = UnitLevel and UnitLevel("player")
    local cls = UnitClass and select(1, UnitClass("player"))
    H.strip.name:SetText(nm .. (lvl and ("   |cff9a9aa5Level " .. lvl .. (cls and (" " .. cls) or "") .. "|r") or ""))
    -- gold on hand and where you are: plain facts, no points
    local okM, cash = pcall(GetMoney)
    local Fm = ns.Format and ns.Format.Money
    H.strip.title:SetText((okM and cash and Fm) and ("Gold on hand   |cffe8e8e8" .. Fm(cash) .. "|r") or "Your journal")
    local zone = GetZoneText and GetZoneText() or ""
    local sub = GetSubZoneText and GetSubZoneText() or ""
    H.strip.sub:SetText(zone ~= "" and (zone .. ((sub ~= "" and sub ~= zone) and (", " .. sub) or "")) or "")
    local F2 = ns.Fishing
    if F2 and F2.Title and ns.modules.fishing then
        local ok, t, nx, c = pcall(F2.Title, F2)
        if ok then
            H.strip.fish:SetText((F.Num and F.Num(c or 0) or tostring(c or 0)) .. " fish caught")
            H.strip.fish2:SetText(tostring(t or ""))
        end
    else
        H.strip.fish:SetText(""); H.strip.fish2:SetText("")
    end
    -- next quest
    local N = ns.NextUp
    local top = N and N.enabled and N.ranked and N.ranked[1]
    if top then
        local verb = (top.kind == "turnin" and "Hand in: ") or (top.kind == "objective" and "Work on: ") or (top.kind == "pickup" and "Pick up: ") or ""
        H.next.line1:SetText(verb .. tostring(top.title or "?"))
        H.next.line2:SetText("The best next step from where you stand. Open Quest Compass for the whole list.")
    elseif N and N.enabled and N.IsActive and not N:IsActive() then
        H.next.line1:SetText("Quest Compass is hidden")
        H.next.line2:SetText("Press the arrow, then Show, to get the ranked quest list on screen.")
    else
        H.next.line1:SetText(N and N.enabled and "Nothing queued" or "Quest Compass is off")
        H.next.line2:SetText("Talk to quest givers and the best next step shows up here.")
    end
    -- xp / gold
    local pace, purse = ns.modules.pace, ns.modules.purse
    if pace and pace.enabled then
        local rt, roll = safe(pace.Rate, pace), safe(pace.RollingRate, pace)
        local use = roll or rt
        H.pace.line1:SetText(use and (F.Num(use) .. " XP per hour") or "Warming up...")
        local rem = safe(pace.Remaining, pace)
        H.pace.line2:SetText((use and use > 0 and rem) and ("About " .. F.Duration(rem / use * 3600) .. " to the next level. An estimate: it moves with how you play.") or "Kill or quest for a few minutes and your pace shows here.")
    else
        H.pace.line1:SetText("Pace is off"); H.pace.line2:SetText("Open Pace and switch it on to track XP per hour.")
    end
    if purse and purse.enabled then
        local farmed = safe(purse.Farmed, purse)
        local ph = farmed and safe(purse.PerHour, purse, farmed)
        H.gold.line1:SetText(ph and (money(ph) .. " per hour") or "Warming up...")
        H.gold.line2:SetText(farmed and ("Farmed this session: " .. money(farmed) .. ". Gold you spent is not counted.") or "Loot or sell something and it shows here.")
    else
        H.gold.line1:SetText("Purse is off"); H.gold.line2:SetText("Open Purse and switch it on to track gold per hour.")
    end
    -- ledger
    local A = ns.Auction
    if A and A.enabled and A.Suggestions then
        local sgs = safe(A.Suggestions, A)
        local t1 = sgs and sgs[1]
        if t1 then H.ledger.line1:SetText(t1.title); H.ledger.line2:SetText(t1.body)
        else H.ledger.line1:SetText("No tip yet"); H.ledger.line2:SetText("Scan the auction house once and Ledger starts suggesting what to sell.") end
    else
        H.ledger.line1:SetText("Ledger is off"); H.ledger.line2:SetText("Open Ledger and switch it on to learn auction prices.")
    end
    -- waymarks
    local Hd = ns.Handy
    local n1, n2 = 0, 0
    if Hd and Hd.List then n1, n2 = #(safe(Hd.List, Hd, "shared") or {}), #(safe(Hd.List, Hd, "char") or {}) end
    H.way.line1:SetText(("%d shared, %d for this character"):format(n1, n2))
    H.way.line2:SetText("Alt+click the world map to drop a note. Find lists trainers, vendors and flight masters nearest first.")
    -- journal / learned
    if A and A.Learned then
        local L = safe(A.Learned, A)
        if L then
            H.stats.line1:SetText(("%d scans, %d sales, %d recipes"):format(L.scans, L.sales, L.recipes))
            H.stats.line2:SetText(("Ledger confidence: %s. Prices and sales stay on this computer."):format(tostring(L.conf)))
        end
    end
end

---------------------------------------------------------------------
-- module pages
---------------------------------------------------------------------
function Hub.RefreshLive(id, live)
    local m = ns.modules[id]
    if not (m and m.enabled) then live.l1:SetText("Off"); live.l2:SetText("Turn the module on with the button above."); return end
    if id == "pace" then
        local r, roll = safe(m.Rate, m), safe(m.RollingRate, m)
        local use = roll or r
        live.l1:SetText(use and (F.Num(use) .. " XP per hour") or "Warming up...")
        local rem = safe(m.Remaining, m)
        local avg, cnt = safe(m.AvgKill, m)
        local parts = {}
        if use and use > 0 and rem then parts[#parts + 1] = "About " .. F.Duration(rem / use * 3600) .. " to the next level" end
        if cnt and cnt > 0 and avg and avg > 0 and rem then parts[#parts + 1] = F.Num(math.ceil(rem / avg)) .. " kills to level" end
        live.l2:SetText(#parts > 0 and (table.concat(parts, "   |   ") .. ". Estimates: they move with how you play.") or "Kill or quest for a few minutes and the numbers appear.")
    else
        local farmed = safe(m.Farmed, m)
        local ph = farmed and safe(m.PerHour, m, farmed)
        live.l1:SetText(ph and (money(ph) .. " per hour") or "Warming up...")
        live.l2:SetText(farmed and ("Farmed so far this session: " .. money(farmed) .. ". Gold you spent is not counted as farmed.") or "Loot or sell something and the numbers appear.")
    end
end

-- a page for a module: its switch, description and settings
local function buildModule(id)
    return function(body)
        local m = ns.modules[id]
        local C = ns.Config
        local card = Hub.Card(body, AREA_W - 8, 120)
        card:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -4)
        local ic = card:CreateTexture(nil, "ARTWORK"); ic:SetSize(56, 56); ic:SetPoint("LEFT", card, "LEFT", 22, 0)
        if Art then Art.SetIcon(ic, (C and C.ICON and C.ICON[id]) or "dot") end
        local about = label(card, (C and C.ABOUT and C.ABOUT[id]) or "", "GameFontHighlight", 94, -14, 560)
        about:SetHeight(90); about:SetJustifyV("TOP")
        body.sw = onOffButton(card, id)
        body.sw:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -14)
        local top = -138
        if id == "pace" or id == "purse" then
            local live = Hub.Card(body, AREA_W - 8, 78)
            live:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -132)
            label(live, "Right now", "GameFontNormal", 18, -8, 200, ACCENT)
            live.l1 = label(live, "", "GameFontHighlightLarge", 18, -28, 740)
            live.l2 = label(live, "", "GameFontHighlightSmall", 18, -52, 740, { 0.75, 0.75, 0.8 })
            body.live = live
            top = -224
        end
        label(body, "How to use it", "GameFontNormal", 8, top, 400, ACCENT)
        local y = top - 22
        for _, line in ipairs(HOW[id] or {}) do
            local l = label(body, "|cffe8b34f-|r  " .. line, "GameFontHighlight", 12, y, AREA_W - 40)
            y = y - 34
        end
        -- buttons: the module's own tools, then its settings
        local x = 8
        local rule = body:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.3)
        rule:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y - 4); rule:SetSize(AREA_W - 24, 1)
        if id ~= "pace" and id ~= "purse" then label(body, "Tools", "GameFontNormal", 8, y - 12, 200, ACCENT) end
        y = y - 20
        local function btn(text, tipTitle, tipText, fn)
            local b = W.Button(body, text, 110, fn)
            b:SetHeight(28)
            if b.text and b.text.SetFontObject then b.text:SetFontObject("GameFontNormal") end
            b:SetPoint("TOPLEFT", body, "TOPLEFT", x, y - 10)
            b:SetTip(tipTitle, tipText)
            x = x + 120
            return b
        end
        if id == "zones" then
            btn("Open Zone Guide", "Zone Guide", "Opens the window that lists quests by zone with routes.", function() ns.Zones.UI:Toggle() end)
        elseif id == "handy" then
            btn("Notes", "Waymarks notes", "Your map notes, shared and per character.", function() ns.Handy:Command("", "") end)
            btn("Find", "Finder", "Lists trainers, vendors, flight masters and more, nearest first.", function() ns.Handy:Command("find", "") end)
        elseif id == "talk" then
            btn("Preview", "Preview", "Shows the dialogue box with sample text so you can judge the look.", function() SlashCmdList.EVERTALLY("talk demo") end)
        elseif id == "pace" or id == "purse" then
            Hub.BuildDisplayCards(body, y, id)
            y = y - 150
        end
        if id == "pace" or id == "purse" then
            btn("Reset", "Reset " .. m.short .. " session", "Clears this session's numbers and restarts the timer. /et undo (or the Undo button in Settings > Data and help) brings them back. Also in the bar's right-click menu and the minimap button's menu.", function()
                ns:ResetModules({ id }); ns:Print(m.short .. " session reset. /et undo brings it back.")
            end)
        end
        btn("Settings", "Settings", "Every option for this module, with a description of each.", function()
            Hub:Show("settings"); if ns.Config then ns.Config:ShowPage("mod:" .. id) end end)
    end
end


---------------------------------------------------------------------
-- display style: three clickable cards, each with a small drawing of what you get
---------------------------------------------------------------------
local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- a small picture of the compact tracker, for the look chooser
local function mockCompact(m, unit)
    local strip = CreateFrame("Frame", nil, m)
    strip:SetSize(150, 22); strip:SetPoint("CENTER", m, "CENTER", 0, 4)
    solid(strip, "BACKGROUND", 0.04, 0.04, 0.07, 0.9):SetAllPoints(strip)
    local e = solid(strip, "BORDER", 0.42, 0.33, 0.16, 1); e:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT"); e:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT"); e:SetHeight(1)
    local t = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", strip, "LEFT", 6, 1); t:SetText(unit)
    local gb = solid(strip, "ARTWORK", 0.2, 0.2, 0.25, 1); gb:SetSize(56, 5); gb:SetPoint("RIGHT", strip, "RIGHT", -6, 0)
    local gf = solid(strip, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 1); gf:SetSize(34, 5); gf:SetPoint("LEFT", gb, "LEFT", 0, 0)
end

-- a small picture of the full tracker window, for the look chooser
local function mockFull(m, unit)
    local w = CreateFrame("Frame", nil, m)
    w:SetSize(104, 58); w:SetPoint("CENTER", m, "CENTER", 0, 0)
    solid(w, "BACKGROUND", 0.42, 0.33, 0.16, 1):SetAllPoints(w)
    local f = solid(w, "BORDER", 0.06, 0.06, 0.08, 1); f:SetPoint("TOPLEFT", w, "TOPLEFT", 1, -1); f:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -1, 1)
    local bar = solid(w, "ARTWORK", 0.2, 0.15, 0.08, 1); bar:SetPoint("TOPLEFT", w, "TOPLEFT", 1, -1); bar:SetPoint("TOPRIGHT", w, "TOPRIGHT", -1, -1); bar:SetHeight(10)
    local t = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); t:SetPoint("TOP", w, "TOP", 0, -2); t:SetText(unit)
    for i = 1, 3 do
        local l = solid(w, "ARTWORK", 0.55, 0.55, 0.6, 0.8); l:SetSize(i == 2 and 48 or 66, 3); l:SetPoint("TOPLEFT", w, "TOPLEFT", 8, -10 - i * 11)
        local v = solid(w, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 0.9); v:SetSize(16, 3); v:SetPoint("TOPRIGHT", w, "TOPRIGHT", -8, -10 - i * 11)
    end
end

-- a small picture of the minimap button, for the look chooser
local function mockMinimap(m)
    local c = CreateFrame("Frame", nil, m)
    c:SetSize(52, 52); c:SetPoint("CENTER", m, "CENTER", 0, 0)
    local ring = c:CreateTexture(nil, "BACKGROUND"); ring:SetAllPoints(c)
    ring:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local rim = c:CreateTexture(nil, "BORDER"); rim:SetPoint("TOPLEFT", c, "TOPLEFT", -6, 6); rim:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 6, -6)
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); rim:SetAlpha(0)
    local b = c:CreateTexture(nil, "OVERLAY"); b:SetSize(16, 16); b:SetPoint("TOPRIGHT", c, "TOPRIGHT", 4, 2)
    if Art then Art.SetIcon(b, "crown") end
end

function Hub.BuildDisplayCards(body, y, id)
    local g = ns.db.general
    local unit = (id == "pace") and "XP/hr  18,420" or "Gold/hr  42g"
    label(body, "Display style  |cff9a9aa5(click one to use it)|r", "GameFontNormal", 8, y - 12, 500, ACCENT)
    local defs = {
        { "compact", "Compact line", "A thin bar with a speed gauge.", function(m) mockCompact(m, unit) end },
        { "full", "Full windows", "The detailed tracker windows.", function(m) mockFull(m, unit) end },
        { "minimap", "Minimap only", "Nothing on screen.", function(m) mockMinimap(m) end },
    }
    local cards = {}
    for i, d in ipairs(defs) do
        local c = CreateFrame("Button", nil, body)
        c:SetSize(250, 116)
        c:SetPoint("TOPLEFT", body, "TOPLEFT", 8 + (i - 1) * 262, y - 32)
        c.edge = solid(c, "BACKGROUND", 0.42, 0.33, 0.16, 0.9); c.edge:SetAllPoints(c)
        c.fill = solid(c, "BORDER", 0.08, 0.07, 0.07, 1)
        c.fill:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.fill:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
        c.hl = c:CreateTexture(nil, "HIGHLIGHT"); c.hl:SetAllPoints(c); c.hl:SetColorTexture(1, 0.85, 0.5, 0.08)
        c.sel = solid(c, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
        c.sel:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.sel:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
        local stage = CreateFrame("Frame", nil, c)
        stage:SetSize(236, 64); stage:SetPoint("TOP", c, "TOP", 0, -6)
        solid(stage, "BACKGROUND", 0.12, 0.2, 0.12, 0.5):SetAllPoints(stage)   -- a hint of game world behind the mock
        d[4](stage)
        c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        c.name:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 24); c.name:SetText(d[2])
        c.desc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.desc:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 10, 8); c.desc:SetText(d[3]); c.desc:SetTextColor(0.75, 0.75, 0.8)
        c.tick = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        c.tick:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -10, 24); c.tick:SetText("In use"); c.tick:SetTextColor(0.5, 0.9, 0.55)
        c:SetScript("OnClick", function()
            if ns.Pulse then ns.Pulse:SetDisplay(d[1]) end
            if body.paintDisp then body.paintDisp() end
        end)
        tip(c, d[2], d[3] .. " This changes the display for both XP and gold trackers.")
        cards[i] = { c, d[1] }
    end
    body.paintDisp = function()
        for _, e in ipairs(cards) do
            local on = (g.display == e[2])
            e[1].sel:SetShown(on); e[1].tick:SetShown(on)
        end
    end
    body.paintDisp()
end

---------------------------------------------------------------------
-- Ledger page: the Ledger panel lives here (it moves to the auction house window when that opens)
---------------------------------------------------------------------
local function ledgerShow(body)
    local A = ns.Auction
    if not (A and A.MakePanel) then return end
    A:MakePanel()
    local P = A.panel
    local AH = _G.AuctionHouseFrame
    if P:GetParent() == AH and AH and AH:IsShown() and P:IsShown() then
        body.note:Show()
        return
    end
    body.note:Hide()
    P:SetParent(body)
    A:SetTall(true)
    P:ClearAllPoints()
    P:SetPoint("TOPLEFT", body, "TOPLEFT", 2, 0)
    P:SetFrameStrata(Hub.frame:GetFrameStrata())
    P:SetFrameLevel(Hub.frame:GetFrameLevel() + 10)
    P:Show()
end

local function ledgerHide(body)
    local A = ns.Auction
    local P = A and A.panel
    if P and P:GetParent() == body then P:Hide() end
end

---------------------------------------------------------------------
-- Settings page: the settings window, hosted
---------------------------------------------------------------------
local function settingsShow(body)
    local C = ns.Config
    if not C then return end
    C:Host(body)
    C:EnsureSelected()
    C.frame:Show()
    C:ShowTab(C.pendingTab or C.last or "overview")
    C.pendingTab = nil
end

local function settingsHide(body)
    local C = ns.Config
    if C and C.frame then C.frame:Hide() end
end

---------------------------------------------------------------------
-- register pages
---------------------------------------------------------------------
function Hub:Init()
    if self.ready then return end
    self.ready = true
    self:AddPage({ id = "home", title = "Home", icon = "crown", sub = "Your journal, and what to do next.",
        help = "A live summary of your session and your journal. Click the arrow on a card to open that part of Evertally.", build = buildHome, refresh = refreshHome })
    local mods = {
        { "nextup", "Quest Compass", "Your quest tracker, ranked: what to do first.", "GUIDES" },
        { "zones", "Zone Guide", "Where to quest next for your level." },
        { "handy", "Waymarks", "Your map notes and a finder for trainers and vendors." },
        { "talk", "Talk", "A readable dialogue box for quests and NPCs." },
        { "pace", "Pace", "XP per hour and time to level.", "TOOLS" },
        { "purse", "Purse", "Gold per hour, farmed versus spent." },
        { "auction", "Ledger", "Auction prices, your sales and what is worth crafting." },
    }
    local C = ns.Config
    for i, m in ipairs(mods) do
        local id = m[1]
        if ns.modules[id] then
            local spec = { id = id, title = m[2], sub = m[3], icon = (C and C.ICON and C.ICON[id]) or "dot", gap = m[4] and true or false, section = m[4],
                help = (C and C.ABOUT and C.ABOUT[id]) or m[3] }
            if id == "auction" then
                spec.noHeader = true
                spec.build = function(body)
                    body.note = label(body, "Ledger is open inside the auction house window right now. Close that tab to bring it back here.", "GameFontHighlight", 20, -20, 600)
                    body.note:Hide()
                end
                spec.onShow, spec.onHide = ledgerShow, ledgerHide
            else
                spec.build = buildModule(id)
                spec.refresh = function(body)
                    if body.sw then body.sw.Refresh() end
                    if body.live then Hub.RefreshLive(id, body.live) end
                    if body.paintDisp then body.paintDisp() end
                end
            end
            self:AddPage(spec)
        end
    end
    local journalFirst = true
    local function journal(sp) if journalFirst then sp.gap, sp.section = true, "JOURNAL"; journalFirst = false end; self:AddPage(sp) end
    if ns.Characters and ns.Characters.Page then journal(ns.Characters.Page()) end
    if ns.Fishing and ns.Fishing.Page and ns.modules.fishing then journal(ns.Fishing.Page()) end
    if ns.Crafts and ns.Crafts.Page and ns.modules.crafts then journal(ns.Crafts.Page()) end
    if ns.Gather and ns.Gather.Page and ns.modules.gather then journal(ns.Gather.Page()) end
    if ns.PvP and ns.PvP.Page then journal(ns.PvP.Page()) end
    if ns.Stats and ns.Stats.Page then journal(ns.Stats.Page()) end
    if ns.Pad and ns.Pad.Page then
        local sp = ns.Pad.Page(); sp.gap, sp.section = true, "ON THE ROAD"; self:AddPage(sp)
    end
    if ns.Clean and ns.Clean.Page then local sp = ns.Clean.Page(); sp.gap, sp.section = true, "GAME"; self:AddPage(sp) end
    if ns.Tweaks and ns.Tweaks.Page then self:AddPage(ns.Tweaks.Page()) end
    local settingsPage = true
    self:AddPage({ id = "settings", title = "Settings", icon = "rail:settings", sub = "", noHeader = true, gap = true, section = "ADDON",
        railTip = "Every option, with a description and a search box.", build = function() end, onShow = settingsShow, onHide = settingsHide })
    if ns.Debug and ns.Debug.Page then
        local dp = ns.Debug:Page()
        dp.railTip = "Save a report for Claude, switch features off to find a cause, run individual checks."
        self:AddPage(dp)
    end
end

-- refresh the open page now and then (cheap), so numbers on Home stay current
local tick = 0
local timer = CreateFrame("Frame")
timer:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < 1 then return end
    tick = 0
    if Hub.frame and Hub.frame:IsShown() and (Hub.current == "home" or Hub.current == "pace" or Hub.current == "purse" or Hub.current == "pvp" or Hub.current == "fishing") then Hub:RefreshPage() end
end)
