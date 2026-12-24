-- Fishing: the journal page (hub), the "equip your pole?" prompt and the proximity watcher. Data and gear logic: Modules/Fishing.lua.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = ns.Fishing
if not M then return end
local floor, max, min = math.floor, math.max, math.min
local function nowT0() return (_G.time and _G.time()) or 0 end
local function dateOf(fmt, t) return (_G.date and _G.date(fmt, t)) or "" end

local ACCENT = { 0.91, 0.70, 0.31 }
local WATER = { 0.42, 0.72, 1.0 }                       -- the fishing highlight colour
local QCOL = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function int(n) return (ns.Format and ns.Format.Int and ns.Format.Int(n)) or tostring(n) end
local function tip(f, title, text) if ns.Widgets and ns.Widgets.Tip then ns.Widgets.Tip(f, title, text) end end
local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end
local function bigFont(fs, size) local f, _, fl = fs:GetFont(); if f then fs:SetFont(f, size, fl) end end
local function ago(t)
    if not t then return "" end
    local d = max(0, nowT0() - t)
    if d < 90 then return "just now" end
    if d < 5400 then return floor(d / 60 + 0.5) .. " min ago" end
    if d < 172800 then return floor(d / 3600 + 0.5) .. " h ago" end
    return floor(d / 86400 + 0.5) .. " days ago"
end

local function bar(parent, w, h, color)
    color = color or WATER
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    solid(f, "BACKGROUND", 0.42, 0.33, 0.16, 1):SetAllPoints(f)
    local back = solid(f, "BORDER", 0.03, 0.03, 0.03, 1)
    back:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.fill = solid(f, "ARTWORK", color[1], color[2], color[3], 1)
    f.fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); f.fill:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    f.fill:SetWidth(1)
    f.shine = solid(f, "OVERLAY", 1, 1, 1, 0.14)
    f.shine:SetPoint("TOPLEFT", f.fill, "TOPLEFT", 0, 0); f.shine:SetPoint("TOPRIGHT", f.fill, "TOPRIGHT", 0, 0); f.shine:SetHeight(max(1, floor(h / 3)))
    f.txt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.txt:SetPoint("CENTER", f, "CENTER", 0, 0)
    function f.set(frac, text)
        frac = max(0, min(1, frac or 0))
        f.fill:SetWidth(max(1, (w - 2) * frac))
        f.fill:SetShown(frac > 0)
        f.shine:SetShown(frac > 0)
        f.txt:SetText(text or "")
    end
    return f
end

local function tile(parent, x, y, w, h, caption, helpTitle, helpText)
    local H = ns.Hub
    local c = H.Card(parent, w, h)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    c.cap = H.Text(c, caption, "GameFontNormalSmall", 14, -9, w - 20, WATER)
    c.val = H.Text(c, "-", "GameFontHighlightLarge", 14, -26, w - 20)
    bigFont(c.val, 24)
    c.sub = H.Text(c, "", "GameFontHighlightSmall", 14, -h + 20, w - 20, { 0.7, 0.7, 0.75 })
    c:EnableMouse(true)
    tip(c, helpTitle, helpText)
    return c
end

-- a small square button with a game icon; the words live in its tooltip
local function iconBtn(parent, tex, size, onClick, title, text)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.edge = solid(b, "BACKGROUND", 0.42, 0.33, 0.16, 1); b.edge:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetTexture(tex)
    b.glow = solid(b, "OVERLAY", WATER[1], WATER[2], WATER[3], 0.0); b.glow:SetAllPoints(b.icon)
    b.title, b.text = title, text
    function b:SetIcon(t) self.icon:SetTexture(t) end
    function b:SetTip(t, x) self.title, self.text = t, x end
    function b:SetLabel() end
    function b:SetActive(on)
        self.active = on and true or false
        self.edge:SetColorTexture(on and WATER[1] or 0.42, on and WATER[2] or 0.33, on and WATER[3] or 0.16, 1)
    end
    b:SetScript("OnEnter", function(self)
        self.glow:SetColorTexture(1, 1, 1, 0.18)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(self.title or "", 1, 0.82, 0.3)
            if self.text and self.text ~= "" then GameTooltip:AddLine(self.text, 0.9, 0.9, 0.9, true) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self) self.glow:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnMouseDown", function(self) self.icon:SetPoint("TOPLEFT", self, "TOPLEFT", 3, -3) end)
    b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("TOPLEFT", self, "TOPLEFT", 2, -2) end)
    b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
    return b
end

-- a column of rows: icon, left text, right text; hover shows the item
local function makeRows(card, n, x, y, w, rh)
    local rows = {}
    for i = 1, n do
        local r = CreateFrame("Frame", nil, card)
        r:SetSize(w, rh)
        r:SetPoint("TOPLEFT", card, "TOPLEFT", x, y - (i - 1) * rh)
        r.hl = solid(r, "BACKGROUND", 1, 1, 1, 0)
        r.hl:SetAllPoints(r)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(rh - 3, rh - 3)
        r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.left:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
        r.left:SetJustifyH("LEFT")
        r.left:SetWidth(w * 0.6)
        if r.left.SetWordWrap then r.left:SetWordWrap(false) end
        r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.right:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.right:SetJustifyH("RIGHT")
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0.07)
            if self.itemId and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.itemId)
                if ok then GameTooltip:Show() end
            elseif self.tipText and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self.tipTitle or "", 1, 0.82, 0.3)
                GameTooltip:AddLine(self.tipText, 0.9, 0.9, 0.9, true)
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
        rows[i] = r
    end
    return rows
end

local function itemIcon(id, rec)
    local tex
    if rec and rec.icon and (type(rec.icon) == "string" or type(rec.icon) == "number") then tex = rec.icon end
    if not tex and C_Item and C_Item.GetItemIconByID then local ok, t = pcall(C_Item.GetItemIconByID, id); if ok then tex = t end end
    return tex
end

local function qname(rec, id)
    local name = rec and rec.name
    if type(name) ~= "string" or name == "" then
        local ok, n = pcall(function() return C_Item.GetItemInfo(id) end)
        name = ok and type(n) == "string" and n or ("item " .. id)
    end
    local c = QCOL[(rec and rec.quality) or 1] or "ffffff"
    return "|cff" .. c .. name .. "|r"
end

---------------------------------------------------------------------
-- The page
---------------------------------------------------------------------
function M:Build(body)
    local H = ns.Hub
    local ui = {}
    body.ui = ui
    local FW = 778

    -- banner ---------------------------------------------------------
    local ban = H.Card(body, FW, 138)
    ban:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ban.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1)
    ui.ban = ban
    local sea = solid(ban, "BACKGROUND", 0.10, 0.20, 0.34, 0.35)         -- a faint tide across the banner
    sea:SetPoint("BOTTOMLEFT", ban, "BOTTOMLEFT", 4, 4); sea:SetPoint("BOTTOMRIGHT", ban, "BOTTOMRIGHT", -4, 4); sea:SetHeight(34)
    local crestEdge = solid(ban, "ARTWORK", 0.40, 0.62, 0.85, 1)
    crestEdge:SetSize(86, 86); crestEdge:SetPoint("TOPLEFT", ban, "TOPLEFT", 20, -26)
    local crestIn = solid(ban, "ARTWORK", 0.02, 0.05, 0.09, 1)
    crestIn:SetSize(82, 82); crestIn:SetPoint("CENTER", crestEdge, "CENTER", 0, 0)
    ui.crest = ban:CreateTexture(nil, "OVERLAY")
    ui.crest:SetSize(70, 70); ui.crest:SetPoint("CENTER", crestEdge, "CENTER", 0, 0)
    ui.crest:SetTexture("Interface\\Icons\\Trade_Fishing"); ui.crest:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    ui.kicker = H.Text(ban, "Fishing journal", "GameFontNormal", 128, -14, 400, WATER)
    ui.title = H.Text(ban, "Landlubber", "GameFontHighlightLarge", 128, -32, 420)
    bigFont(ui.title, 26)
    ui.sub = H.Text(ban, "", "GameFontHighlightSmall", 128, -62, 440, { 0.7, 0.7, 0.75 })
    ui.skillBar = bar(ban, 300, 18)
    ui.skillBar:SetPoint("TOPLEFT", ban, "TOPLEFT", 128, -82)
    ui.skillBar:EnableMouse(true)
    tip(ui.skillBar, "Fishing skill", "Your Fishing skill as the game lists it (open the skills list once if it shows nothing).")
    ui.medalBar = bar(ban, 300, 8, ACCENT)
    ui.medalBar:SetPoint("TOPLEFT", ban, "TOPLEFT", 128, -110)
    ui.medalBar:EnableMouse(true)
    tip(ui.medalBar, "Next medal", "Medals are earned for the total number of fish you catch. This bar fills toward the next one.")
    ui.medalTxt = H.Text(ban, "", "GameFontHighlightSmall", 436, -108, 200, { 0.75, 0.75, 0.8 })

    -- right side: icon buttons (the words are in their tooltips)
    local IC = "Interface\\Icons\\"
    ui.macro = iconBtn(ban, IC .. "INV_Misc_Note_01", 34, function()
        local ok, msg = M:MakeMacro()
        M.Say(msg)
    end, "The fishing macro", "Creates a macro called Fishing and puts it on your cursor: click an action bar slot to drop it there. One press equips your fishing pole, the next casts Fishing. While the Fishing Hole tracker is open, Space does the same, and with your line out it tries to hook the fish. Each press is your own key press. Details in Settings > Fishing.")
    ui.pole = iconBtn(ban, IC .. "INV_Misc_QuestionMark", 34, function()
        local ok, msg = M:PickPoleFromCursor()
        M.Say(msg)
        M:PaintPoleSlot()
        if ns.Hub then ns.Hub:RefreshPage() end
    end, "Your fishing pole", "")
    M.poleBtn = ui.pole
    ui.swap = iconBtn(ban, IC .. "INV_Fishingpole_02", 34, function() M:Swap() end, "Equip fishing gear", "")
    ui.save = iconBtn(ban, IC .. "INV_Misc_Gear_01", 34, function()
        local ok, msg = M:SaveSet()
        M.Say(msg)
        if ns.Hub then ns.Hub:RefreshPage() end
    end, "Save worn gear as your fishing gear", "Put on your fishing pole and any fishing gear, then press this. Evertally remembers the pole and anything with 'Fish' in its name. After that, one click puts it on and brings your normal weapons back. Gear cannot be changed in combat; that is the game's rule.")
    ui.track = iconBtn(ban, IC .. "INV_Misc_Spyglass_03", 34, function() if M:TrackerShown() then M:CloseTracker() else M:OpenTracker() end end,
        "Fishing Hole tracker", "A small window that lists what you catch on this trip with its icon, name and what it sells for. Close it yourself when you are done. It also closes when you take your pole off, and when combat starts (both can be turned off in Settings).")
    ui.tabJ = iconBtn(ban, IC .. "INV_Misc_Book_09", 34, function() M:ShowView("journal") end, "Journal", "Your catches, what they are worth, the last two weeks and your medals.")
    ui.tabH = iconBtn(ban, IC .. "INV_Misc_Map02", 34, function() M:ShowView("holes") end, "Fishing holes", "Your top ten fishing holes with what each one gave, and your catches by zone.")
    local x = -16
    for _, b in ipairs({ ui.tabH, ui.tabJ }) do b:SetPoint("TOPRIGHT", ban, "TOPRIGHT", x, -16); x = x - 40 end
    x = x - 14
    for _, b in ipairs({ ui.track, ui.save, ui.swap, ui.macro, ui.pole }) do b:SetPoint("TOPRIGHT", ban, "TOPRIGHT", x, -16); x = x - 40 end
    ui.setTxt = H.Text(ban, "", "GameFontHighlightSmall", 560, -92, 200, { 0.7, 0.7, 0.75 })
    ui.setTxt:SetJustifyH("RIGHT"); ui.setTxt:SetWidth(300)
    ui.setTxt:ClearAllPoints(); ui.setTxt:SetPoint("TOPRIGHT", ban, "TOPRIGHT", -16, -64); ui.setTxt:SetHeight(12)
    ui.setTxt:SetWordWrap(false)

    local jr = CreateFrame("Frame", nil, body)
    jr:SetAllPoints(body)
    ui.jr = jr
    local hv = CreateFrame("Frame", nil, body)
    hv:SetAllPoints(body)
    hv:Hide()
    ui.hv = hv

    -- tiles ----------------------------------------------------------
    local tw = floor((FW - 24) / 4)
    ui.t1 = tile(jr, 4, -148, tw, 82, "Fish caught", "Fish caught", "Everything pulled out of the water. The big number is this session (it carries over a /reload and only starts over after 30 minutes without fishing); today (since midnight) and all time are underneath.")
    ui.t2 = tile(jr, 4 + (tw + 8), -148, tw, 82, "Worth", "What the catch is worth", "Each catch is priced at the vendor price or your last Ledger scan after the cut, whichever pays more. Scan the auction house to price your fish.")
    ui.t3 = tile(jr, 4 + (tw + 8) * 2, -148, tw, 82, "Gold per hour", "Gold per hour fishing", "Worth divided by the time you actually spent fishing (gaps longer than a minute and a half between casts are not counted).")
    ui.t4 = tile(jr, 4 + (tw + 8) * 3, -148, tw, 82, "Catch rate", "Catch rate", "Catches per cast. Fish that got away and junk both count as casts, so this is an estimate of your luck.")

    -- recent catches -------------------------------------------------
    local rc = H.Card(jr, 384, 150)
    rc:SetPoint("TOPLEFT", jr, "TOPLEFT", 4, -240)
    rc.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1)
    H.Text(rc, "Latest catches", "GameFontNormal", 14, -9, 300, WATER)
    ui.recent = makeRows(rc, 6, 14, -28, 356, 17)
    ui.recentNote = H.Text(rc, "", "GameFontHighlightSmall", 14, -132, 356, { 0.6, 0.6, 0.66 })

    -- chart ----------------------------------------------------------
    local cc = H.Card(jr, 386, 150)
    cc:SetPoint("TOPLEFT", jr, "TOPLEFT", 396, -240)
    cc.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1)
    H.Text(cc, "Fish per day", "GameFontNormal", 14, -9, 200, WATER)
    ui.chartNote = H.Text(cc, "", "GameFontHighlightSmall", 150, -10, 226, { 0.6, 0.6, 0.66 })
    ui.chartNote:SetJustifyH("RIGHT")
    ui.bars, ui.barLbl = {}, {}
    for i = 1, 14 do
        local b = CreateFrame("Frame", nil, cc)
        b:SetSize(22, 96)
        b:SetPoint("BOTTOMLEFT", cc, "BOTTOMLEFT", 14 + (i - 1) * 26.5, 26)
        b.fill = solid(b, "ARTWORK", WATER[1], WATER[2], WATER[3], 0.95)
        b.fill:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0); b.fill:SetHeight(1)
        b.base = solid(b, "BACKGROUND", 1, 1, 1, 0.05); b.base:SetAllPoints(b)
        b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.num:SetPoint("BOTTOM", b.fill, "TOP", 0, 1)
        b:EnableMouse(true)
        ui.bars[i] = b
        local l = cc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOP", b, "BOTTOM", 0, -3)
        l:SetTextColor(0.7, 0.7, 0.75)
        ui.barLbl[i] = l
    end

    -- bottom row: top catches, spots, medals --------------------------
    local cw3 = floor((FW - 16) / 3)
    local top = H.Card(jr, cw3, 134)
    top:SetPoint("TOPLEFT", jr, "TOPLEFT", 4, -400)
    H.Text(top, "Most caught", "GameFontNormal", 14, -9, 200, WATER)
    ui.top = makeRows(top, 5, 14, -28, cw3 - 28, 19)
    local spots = H.Card(jr, cw3, 134)
    spots:SetPoint("TOPLEFT", jr, "TOPLEFT", 4 + cw3 + 8, -400)
    H.Text(spots, "Best places", "GameFontNormal", 14, -9, 200, WATER)
    ui.spots = makeRows(spots, 5, 14, -28, cw3 - 28, 19)
    local med = H.Card(jr, cw3, 134)
    med:SetPoint("TOPLEFT", jr, "TOPLEFT", 4 + (cw3 + 8) * 2, -400)
    H.Text(med, "Medals and records", "GameFontNormal", 14, -9, 220, WATER)
    ui.medals = {}
    local mw = floor((cw3 - 28 - 7 * 3) / 8)
    for i = 1, #M.MILESTONES do
        local c = CreateFrame("Frame", nil, med)
        c:SetSize(mw, 30)
        c:SetPoint("TOPLEFT", med, "TOPLEFT", 14 + (i - 1) * (mw + 3), -30)
        c.edge = solid(c, "BACKGROUND", 0.42, 0.33, 0.16, 0.9); c.edge:SetAllPoints(c)
        c.fill = solid(c, "BORDER", 0.09, 0.08, 0.07, 1)
        c.fill:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.fill:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
        c.glow = solid(c, "ARTWORK", WATER[1], WATER[2], WATER[3], 0.4)
        c.glow:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.glow:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1); c.glow:Hide()
        c.n = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        c.n:SetPoint("CENTER", c, "CENTER", 0, 0)
        c:EnableMouse(true)
        ui.medals[i] = c
    end
    ui.rec = {}
    for i = 1, 3 do ui.rec[i] = H.Text(med, "", "GameFontHighlightSmall", 14, -68 - (i - 1) * 19, cw3 - 28) end

    -- holes view -------------------------------------------------------
    local hl = H.Card(hv, 470, 392)
    hl:SetPoint("TOPLEFT", hv, "TOPLEFT", 4, -148)
    hl.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1)
    H.Text(hl, "Top ten fishing holes", "GameFontNormal", 14, -9, 260, WATER)
    ui.sort = iconBtn(hl, "Interface\\Icons\\INV_Misc_Coin_01", 22, function()
        M.holeSort = (M.holeSort == "fish") and "gold" or "fish"
        M:Paint(body)
    end, "Sorted by gold", "Click to switch between the holes that earned the most gold and the holes that gave the most fish.")
    ui.sort:SetPoint("TOPRIGHT", hl, "TOPRIGHT", -12, -6)
    ui.holes = {}
    for i = 1, 10 do
        local r = CreateFrame("Frame", nil, hl)
        r:SetSize(446, 35)
        r:SetPoint("TOPLEFT", hl, "TOPLEFT", 12, -32 - (i - 1) * 35.5)
        r.hlt = solid(r, "BACKGROUND", 1, 1, 1, 0)
        r.hlt:SetAllPoints(r)
        r.rank = r:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        r.rank:SetPoint("LEFT", r, "LEFT", 2, 0); r.rank:SetWidth(24); r.rank:SetText(i)
        r.rank:SetTextColor(WATER[1], WATER[2], WATER[3])
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(28, 28); r.icon:SetPoint("LEFT", r, "LEFT", 30, 0)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 66, -3); r.name:SetWidth(250); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 66, -19); r.sub:SetWidth(250); r.sub:SetJustifyH("LEFT"); r.sub:SetWordWrap(false)
        r.gold = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.gold:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -3); r.gold:SetJustifyH("RIGHT")
        r.fish = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.fish:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -19); r.fish:SetJustifyH("RIGHT")
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            self.hlt:SetColorTexture(1, 1, 1, 0.07)
            if self.tipText and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self.tipTitle or "", 1, 0.82, 0.3)
                for _, l in ipairs(self.tipText) do GameTooltip:AddLine(l, 0.9, 0.9, 0.9) end
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self) self.hlt:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
        ui.holes[i] = r
    end
    local hz = H.Card(hv, 298, 392)
    hz:SetPoint("TOPLEFT", hv, "TOPLEFT", 482, -148)
    hz.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1)
    H.Text(hz, "By zone", "GameFontNormal", 14, -9, 200, WATER)
    ui.zones = {}
    for i = 1, 6 do
        local r = CreateFrame("Frame", nil, hz)
        r:SetSize(272, 56)
        r:SetPoint("TOPLEFT", hz, "TOPLEFT", 12, -30 - (i - 1) * 59)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 2, -2); r.name:SetWidth(170); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.gold = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.gold:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, -2); r.gold:SetJustifyH("RIGHT")
        r.fish = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.fish:SetPoint("TOPLEFT", r, "TOPLEFT", 2, -18); r.fish:SetWidth(268); r.fish:SetJustifyH("LEFT")
        r.top = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.top:SetPoint("TOPLEFT", r, "TOPLEFT", 2, -33); r.top:SetWidth(268); r.top:SetJustifyH("LEFT"); r.top:SetWordWrap(false)
        r.line = solid(r, "ARTWORK", 1, 1, 1, 0.06)
        r.line:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0); r.line:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0); r.line:SetHeight(1)
        ui.zones[i] = r
    end

    -- a gentle bob for the crest while the page is open
    ban:SetScript("OnUpdate", function(self, dt)
        self.t = (self.t or 0) + dt
        ui.crest:ClearAllPoints()
        ui.crest:SetPoint("CENTER", crestEdge, "CENTER", 0, math.sin(self.t * 2.2) * 2.5)
    end)
end

function M:ShowView(v)
    self.view = v
    local body = self.page
    if not (body and body.ui) then return end
    body.ui.jr:SetShown(v ~= "holes")
    body.ui.hv:SetShown(v == "holes")
    self:Paint(body)
end

local function topItemsText(items, f, n)
    local list = {}
    for id, c in pairs(items or {}) do list[#list + 1] = { id, c, (f.items[id] and f.items[id].copper or 0) / max(1, f.items[id] and f.items[id].n or 1) } end
    table.sort(list, function(a, b) if a[3] ~= b[3] then return a[3] > b[3] end return a[1] < b[1] end)
    local out = {}
    for i = 1, min(n, #list) do
        local rec = f.items[list[i][1]]
        out[#out + 1] = qname(rec, list[i][1]) .. " x" .. list[i][2]
    end
    return out, list
end

function M:PaintHoles(body)
    local ui = body.ui
    local f = self:Data()
    local holes = {}
    for key, sp in pairs(f.spots) do if (sp.n or 0) > 0 then holes[#holes + 1] = sp end end
    local byFish = (self.holeSort == "fish")
    table.sort(holes, function(a, b)
        local x, y = byFish and a.n or (a.copper or 0), byFish and b.n or (b.copper or 0)
        if x ~= y then return x > y end
        return (a.t or 0) > (b.t or 0)
    end)
    ui.sort:SetIcon(byFish and "Interface\\Icons\\INV_Misc_Fish_02" or "Interface\\Icons\\INV_Misc_Coin_01")
    ui.sort:SetTip(byFish and "Sorted by fish caught" or "Sorted by gold earned", "Click to switch between the holes that earned the most gold and the holes that gave the most fish.")
    for i, r in ipairs(ui.holes) do
        local sp = holes[i]
        if sp then
            r:Show()
            r.name:SetText(self:HoleName(sp))
            r.gold:SetText(money(sp.copper or 0))
            r.fish:SetText(("%s fish  |cff8a8a94%s casts|r"):format(int(sp.n), int(sp.casts or 0)))
            local b = sp.best
            if b then
                r.icon:SetTexture(itemIcon(b.id, f.items[b.id])); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); r.icon:Show()
                r.sub:SetText("Best: " .. qname(f.items[b.id], b.id) .. "  |cffd8d8e0" .. money(b.v) .. "|r  |cff8a8a94last " .. ago(sp.t) .. "|r")
            else
                r.icon:Hide(); r.sub:SetText("|cff8a8a94last " .. ago(sp.t) .. "|r")
            end
            local lines = topItemsText(sp.items, f, 6)
            r.tipTitle, r.tipText = self:HoleName(sp), lines
            if sp.zone then table.insert(r.tipText, 1, "|cff8a8a94" .. sp.zone .. "|r") end
        else
            r:SetShown(i == 1)
            r.icon:Hide(); r.name:SetText(i == 1 and "|cff8a8a94No holes yet. Go fishing!|r" or ""); r.sub:SetText(""); r.gold:SetText(""); r.fish:SetText(""); r.tipText = nil
        end
    end
    local zl = {}
    for z, rec in pairs(f.zones) do if (rec.catches or 0) > 0 then zl[#zl + 1] = { z, rec } end end
    table.sort(zl, function(a, b) if a[2].copper ~= b[2].copper then return a[2].copper > b[2].copper end return a[1] < b[1] end)
    for i, r in ipairs(ui.zones) do
        local e = zl[i]
        if e then
            r:Show()
            r.name:SetText("|cffd8d8e0" .. e[1] .. "|r")
            r.gold:SetText(money(e[2].copper))
            r.fish:SetText(("%s fish  |cff8a8a94%s casts%s|r"):format(int(e[2].catches), int(e[2].casts or 0),
                (e[2].casts or 0) > 0 and (", " .. floor(e[2].catches / e[2].casts * 100 + 0.5) .. "% rate") or ""))
            local lines = topItemsText(e[2].items, f, 3)
            r.top:SetText(#lines > 0 and ("Top: " .. table.concat(lines, ", ")) or "")
        else
            r:SetShown(i == 1)
            r.name:SetText(i == 1 and "|cff8a8a94Zones fill in as you fish|r" or ""); r.gold:SetText(""); r.fish:SetText(""); r.top:SetText("")
        end
    end
end

function M:Paint(body)
    local ui = body.ui
    self:PaintPoleSlot()
    if not ui then return end
    if self.view == "holes" then ui.jr:Hide(); ui.hv:Show() else ui.jr:Show(); ui.hv:Hide() end
    ui.tabJ:SetActive(self.view ~= "holes"); ui.tabH:SetActive(self.view == "holes")
    ui.track:SetActive(self:TrackerShown())
    local f = self:Data()
    if not f then return end
    local s = self.session or { casts = 0, catches = 0, copper = 0, seconds = 0 }
    local title, nxt, c = self:Title()
    ui.title:SetText(title)
    ui.title:SetTextColor(0.75, 0.88, 1)
    ui.sub:SetText(("%s fish caught in all  |  %s casts seen  |  %s"):format(int(c), int(f.total.casts), self.enabled and "journal is recording" or "|cffff8060module is OFF - turn it on in Settings|r"))
    local sk = self:Skill()
    if sk and sk.max > 0 then ui.skillBar.set(sk.rank / sk.max, ("Fishing %d / %d"):format(sk.rank, sk.max)) else ui.skillBar.set(0, "Fishing skill: not read yet") end
    if nxt then
        local prev = 0
        for _, m in ipairs(self.MILESTONES) do if m[1] < nxt[1] and c >= m[1] then prev = m[1] end end
        ui.medalBar.set((c - prev) / max(1, nxt[1] - prev), "")
        ui.medalTxt:SetText(("%s in %s more"):format(nxt[2], int(nxt[1] - c)))
    else
        ui.medalBar.set(1, ""); ui.medalTxt:SetText("Every medal earned!")
    end

    -- gear buttons
    local wearing = self:Wearing()
    local g = self:GearRec()
    ui.swap:SetActive(wearing and true or false)
    ui.swap:SetTip(wearing and "Put your normal gear back" or "Equip fishing gear",
        wearing and "Puts back the weapons and gear the swap replaced. Out of combat only." or "Puts on your saved fishing pole and fishing gear, and remembers what it replaced so one more click brings it back. If you have not saved a set yet, it uses the first fishing pole in your bags. Out of combat only.")
    local names = {}
    for _, id in pairs(g.set) do local ok, n = pcall(function() return C_Item.GetItemInfo(id) end); names[#names + 1] = ok and n or ("item " .. id) end
    table.sort(names)
    ui.setTxt:SetText((wearing and "|cff6fb7ffFishing gear on|r  " or "") .. (#names > 0 and ("|cff8a8a94Saved: " .. table.concat(names, ", ") .. "|r") or "|cff8a8a94No fishing gear saved yet|r"))

    -- tiles
    local td = f.days[dateOf("%Y-%m-%d", nowT0())]
    ui.t1.val:SetText(int(s.catches))
    ui.t1.sub:SetText(("today %s  |  all time %s"):format(int(td and td.c or 0), int(c)))
    ui.t2.val:SetText(money(s.copper))
    ui.t2.sub:SetText("since Evertally began: " .. money(f.total.copper))
    local hrs = s.seconds / 3600
    ui.t3.val:SetText(hrs > 0.01 and money(floor(s.copper / hrs)) or "-")
    ui.t3.sub:SetText(hrs > 0.01 and ("%d min fishing this session"):format(floor(s.seconds / 60)) or "starts after a few casts")
    ui.t4.val:SetText(f.total.casts > 0 and (floor(f.total.catches / f.total.casts * 100 + 0.5) .. "%") or "-")
    ui.t4.sub:SetText(int(f.total.casts) .. " casts in all")

    -- recent
    for i, r in ipairs(ui.recent) do
        local e = f.recent[#f.recent - i + 1]
        if e then
            local rec = f.items[e.id]
            r.itemId = e.id
            r.icon:SetTexture(itemIcon(e.id, rec)); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); r.icon:Show()
            r.left:SetText(qname(rec, e.id) .. (e.n > 1 and ("  x" .. e.n) or ""))
            r.right:SetText((e.v and e.v > 0 and (money(e.v) .. "  ") or "") .. "|cff8a8a94" .. ago(e.t) .. "|r")
        else
            r.itemId = nil; r.icon:Hide(); r.left:SetText(i == 1 and "|cff8a8a94Nothing yet. Cast a line!|r" or ""); r.right:SetText("")
        end
    end
    ui.recentNote:SetText(f.best and ("Best catch: " .. (f.best.name or "?") .. " worth " .. money(f.best.v)) or "Your best catch shows here.")

    -- chart
    local now = nowT0()
    local series, topv, known = {}, 1, 0
    for i = 13, 0, -1 do
        local t = now - i * 86400
        local d = dateOf("%Y-%m-%d", t)
        local rec = f.days[d]
        series[#series + 1] = { dateOf("%d", t), rec and rec.c or 0, d, rec and rec.g or 0 }
        if rec and rec.c > topv then topv = rec.c end
        if rec then known = known + 1 end
    end
    for i, p in ipairs(series) do
        local b = ui.bars[i]
        b.fill:SetHeight(max(1, (p[2] / topv) * 90))
        b.fill:SetAlpha(p[2] > 0 and 0.95 or 0.2)
        b.num:SetText(p[2] > 0 and p[2] or "")
        ui.barLbl[i]:SetText(p[1])
        tip(b, p[3], p[2] > 0 and (p[2] .. " fish, worth " .. money(p[4])) or "No fish recorded this day.")
    end
    ui.chartNote:SetText(known <= 1 and "fills in as you fish" or "last 14 days")

    -- most caught (by number), best places (by catches)
    local list = {}
    for id, rec in pairs(f.items) do list[#list + 1] = { id, rec } end
    table.sort(list, function(a, b) if a[2].n ~= b[2].n then return a[2].n > b[2].n end return a[1] < b[1] end)
    for i, r in ipairs(ui.top) do
        local e = list[i]
        if e then
            r.itemId, r.tipText = e[1], nil
            r.icon:SetTexture(itemIcon(e[1], e[2])); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); r.icon:Show()
            r.left:SetText(qname(e[2], e[1]))
            r.right:SetText("x" .. int(e[2].n) .. "  |cff8a8a94" .. money(e[2].copper) .. "|r")
        else
            r.itemId = nil; r.icon:Hide(); r.left:SetText(i == 1 and "|cff8a8a94Catches appear here|r" or ""); r.right:SetText("")
        end
    end
    local zl = {}
    for z, rec in pairs(f.zones) do if rec.catches > 0 then zl[#zl + 1] = { z, rec } end end
    table.sort(zl, function(a, b) if a[2].copper ~= b[2].copper then return a[2].copper > b[2].copper end return a[1] < b[1] end)
    for i, r in ipairs(ui.spots) do
        local e = zl[i]
        r.itemId = nil
        if e then
            r.icon:SetTexture("Interface\\Icons\\INV_Misc_Map02"); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); r.icon:Show()
            r.left:SetText("|cffd8d8e0" .. e[1] .. "|r")
            r.right:SetText(int(e[2].catches) .. " fish  |cff8a8a94" .. money(e[2].copper) .. "|r")
            r.tipTitle, r.tipText = e[1], ("%d casts, %d fish, %s. Rate %d%%."):format(e[2].casts or 0, e[2].catches, money(e[2].copper), (e[2].casts or 0) > 0 and floor(e[2].catches / e[2].casts * 100 + 0.5) or 0)
        else
            r.icon:Hide(); r.left:SetText(i == 1 and "|cff8a8a94Places appear here|r" or ""); r.right:SetText(""); r.tipText = nil
        end
    end

    -- medals
    for i, m in ipairs(self.MILESTONES) do
        local cell = ui.medals[i]
        local got = f.medals[m[1]] or c >= m[1]
        cell.glow:SetShown(got and true or false)
        cell.n:SetText(m[1] >= 1000 and (floor(m[1] / 1000) .. "k") or m[1])
        cell.n:SetTextColor(got and 1 or 0.55, got and 0.95 or 0.55, got and 0.7 or 0.55)
        cell.edge:SetColorTexture(got and WATER[1] or 0.42, got and WATER[2] or 0.33, got and WATER[3] or 0.16, 0.95)
        tip(cell, m[2], got and ("Earned at " .. m[1] .. " fish.") or ("Earned at " .. m[1] .. " fish caught."))
    end
    ui.rec[1]:SetText("|cff6fb7ffBest catch|r   " .. (f.best and ((f.best.name or "?") .. "  " .. money(f.best.v)) or "-"))
    ui.rec[2]:SetText("|cff6fb7ffBest day|r   " .. (f.bestDay and (f.bestDay.c .. " fish, " .. money(f.bestDay.g)) or "-"))
    local nspots = 0
    for _ in pairs(f.spots) do nspots = nspots + 1 end
    ui.rec[3]:SetText("|cff6fb7ffHoles remembered|r   " .. nspots)
    if self.view == "holes" then self:PaintHoles(body) end
end

function M.Page()
    return {
        id = "fishing", title = "Fishing", icon = "prof:Fishing", sub = "Your fishing journal and a one-click gear swap.",
        help = "Every fish you catch is read from the loot window and saved on this PC with what it is worth. The big button puts on your saved fishing pole and gear and brings your normal weapons back. Nothing is equipped on its own, never in combat, and nothing is cast or looted for you.",
        build = function(body) M:Build(body) end,
        refresh = function(body) M:Paint(body) end,
        onShow = function(body) M.page = body; M:Paint(body) end,
        onHide = function() M.page = nil end,
    }
end

-- anything changed: repaint the page if it is open
function M:OnChanged()
    if ns.Hub and ns.Hub.current == "fishing" and ns.Hub.frame and ns.Hub.frame:IsShown() then ns.Hub:RefreshPage() end
end

---------------------------------------------------------------------
-- The prompt: a small card that asks, and only ever asks
---------------------------------------------------------------------
local toast
local function makeToast()
    if toast then return toast end
    local H = ns.Hub
    toast = (H and H.Card) and H.Card(UIParent, 330, 84) or CreateFrame("Frame", nil, UIParent)
    toast:SetFrameStrata("DIALOG")
    ns.navHud = ns.navHud or {}; ns.navHud[toast] = true
    toast:SetPoint("TOP", UIParent, "TOP", 0, -160)
    toast:SetMovable(true); toast:EnableMouse(true); toast:RegisterForDrag("LeftButton")
    toast:SetScript("OnDragStart", toast.StartMoving)
    toast:SetScript("OnDragStop", toast.StopMovingOrSizing)
    toast:SetClampedToScreen(true)
    if toast.bar then toast.bar:SetColorTexture(WATER[1], WATER[2], WATER[3], 1) end
    toast.icon = toast:CreateTexture(nil, "ARTWORK")
    toast.icon:SetSize(38, 38); toast.icon:SetPoint("TOPLEFT", toast, "TOPLEFT", 14, -12)
    toast.icon:SetTexture("Interface\\Icons\\Trade_Fishing"); toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    toast.title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    toast.title:SetPoint("TOPLEFT", toast, "TOPLEFT", 60, -12); toast.title:SetWidth(250); toast.title:SetJustifyH("LEFT")
    toast.title:SetTextColor(WATER[1], WATER[2], WATER[3])
    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    toast.text:SetPoint("TOPLEFT", toast, "TOPLEFT", 60, -30); toast.text:SetWidth(250); toast.text:SetJustifyH("LEFT")
    toast.go = ns.Widgets.Button(toast, "Equip", 120, function()
        local k = toast.kind
        toast:Hide()
        if k == "equip" or k == "back" then M:Swap() end
    end)
    toast.go:SetPoint("BOTTOMLEFT", toast, "BOTTOMLEFT", 60, 8)
    toast.no = ns.Widgets.Button(toast, "Not now", 80, function()
        if toast.key then M.dismissed[toast.key] = (GetTime and GetTime() or 0) + 900 end
        if toast.kind then M.dismissed[toast.kind] = (GetTime and GetTime() or 0) + 600 end
        toast:Hide()
    end)
    toast.no:SetPoint("LEFT", toast.go, "RIGHT", 8, 0)
    toast:Hide()
    return toast
end
M.dismissed = {}

function M:Prompt(kind, key)
    local nowT = GetTime and GetTime() or 0
    if (self.dismissed[kind] or 0) > nowT then return end
    if key and (self.dismissed[key] or 0) > nowT then return end
    local t = makeToast()
    if t:IsShown() and t.kind == kind then return end
    t.kind, t.key = kind, key
    t.icon:SetTexture("Interface\\Icons\\Trade_Fishing")
    if kind == "equip" then
        t.title:SetText("Fishing time?")
        t.text:SetText("You have fished here before. Put on your fishing gear?")
        t.go:SetLabel("Equip fishing gear")
    else
        t.title:SetText("Done fishing?")
        t.text:SetText("Put your normal weapons back on?")
        t.go:SetLabel("Normal gear back")
    end
    t.go:Show(); t.no:Show()
    t:Show()
    if C_Timer and C_Timer.After then
        local mine = (t.shownAt or 0) + 1
        t.shownAt = mine
        C_Timer.After(25, function() if t.shownAt == mine and t:IsShown() and (t.kind == "equip" or t.kind == "back") then t:Hide() end end)
    end
end

function M:HidePrompt(kind)
    if toast and toast:IsShown() and toast.kind == kind then toast:Hide() end
end

-- a plain notice (medals): no buttons
function M:Toast(title, text, _, kind)
    local t = makeToast()
    t.kind, t.key = "notice", nil
    t.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    t.title:SetText(title); t.text:SetText(text or "")
    t.go:Hide(); t.no:Hide()
    t:Show()
    if C_Timer and C_Timer.After then
        local mine = (t.shownAt or 0) + 1
        t.shownAt = mine
        C_Timer.After(7, function() if t.shownAt == mine and t.kind == "notice" then t:Hide() end end)
    end
end

---------------------------------------------------------------------
-- The watcher: when you stand still at a place you have fished before, with fishing gear off, ask once
---------------------------------------------------------------------
function M:StartWatcher()
    if self.watcher then return end
    local w = CreateFrame("Frame")
    local acc = 0
    w:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 1 then return end
        acc = 0
        pcall(function() M:Watch() end)
    end)
    self.watcher = w
end

-- distance in yards between two points on the same map. Uses the game's world coordinates when it has them,
-- then the map's size, then a rough guess (a zone is about 3000 yards across).
function M:Yards(map, x1, y1, x2, y2)
    local CM = _G.C_Map
    if CM and CM.GetWorldPosFromMapPos and _G.CreateVector2D then
        local ok, _, a = pcall(CM.GetWorldPosFromMapPos, map, CreateVector2D(x1, y1))
        local ok2, _, b = pcall(CM.GetWorldPosFromMapPos, map, CreateVector2D(x2, y2))
        if ok and ok2 and type(a) == "table" and type(b) == "table" and a.x and b.x then
            local dx, dy = a.x - b.x, a.y - b.y
            return math.sqrt(dx * dx + dy * dy)
        end
    end
    local w, h = 3000, 2000
    if CM and CM.GetMapWorldSize then
        local ok, ww, hh = pcall(CM.GetMapWorldSize, map)
        if ok and type(ww) == "number" and ww > 0 then w, h = ww, hh or ww end
    end
    local dx, dy = (x1 - x2) * w, (y1 - y2) * h
    return math.sqrt(dx * dx + dy * dy)
end

-- the equip card goes away when you walk off from the hole it was about
function M:ExpirePrompt()
    if not (toast and toast:IsShown() and toast.kind == "equip" and toast.key) then return end
    local f = self:Data()
    local sp = f and f.spots[toast.key]
    local map, x, y = self:Where()
    if not (sp and map and sp.map == map) then toast:Hide(); return end
    if self:Yards(map, sp.x, sp.y, x, y) > (self.db.promptRange or 15) + 10 then toast:Hide() end
end

function M:Watch()
    pcall(function() M:ExpirePrompt() end)
    if not (self.enabled and (self.db.prompt or self.db.equipAtSpot)) then return end
    local nowT = GetTime and GetTime() or 0
    if nowT < (self.promptAfter or 0) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if IsMounted and IsMounted() then return end
    if GetUnitSpeed then local ok, sp = pcall(GetUnitSpeed, "player"); if ok and type(sp) == "number" and not (issecretvalue and issecretvalue(sp)) and sp > 0 then return end end
    if self:Wearing() then return end
    local g = self:GearRec()
    if not next(g.set) and not self:FindPoleInBags() then return end
    local map, x, y = self:Where()
    if not map then return end
    local f = self:Data()
    local bestKey
    for key, sp in pairs(f.spots) do
        if sp.map == map and (sp.n or 0) >= 2 then
            if self:Yards(map, sp.x, sp.y, x, y) <= (self.db.promptRange or 15) then bestKey = key; break end
        end
    end
    if bestKey then
        if self.db.equipAtSpot then
            if (self.dismissed[bestKey] or 0) <= nowT then
                self.dismissed[bestKey] = nowT + 900
                self:Swap()
            end
        else
            self:Prompt("equip", bestKey)
        end
    end
end

---------------------------------------------------------------------
-- The Fishing Hole tracker: what this trip has pulled out of the water, with icons, names and what each sells for
---------------------------------------------------------------------
local TR_ROWS = 8
local tracker

function M:PaintPoleSlot()
    local b = self.poleBtn
    if not b then return end
    local id = self:PoleId()
    local tex
    if id and _G.C_Item and C_Item.GetItemInfoInstant then local ok, _, _, _, _, icon = pcall(C_Item.GetItemInfoInstant, id); if ok then tex = icon end end
    b:SetIcon(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    local nm = id and (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(id)))
    b:SetTip("Your fishing pole" .. ((type(nm) == "string") and (": " .. nm) or ""), "The pole the fishing button equips. To change it: pick your pole up in your bags (left-click it), then click this slot. If you never pick one, Evertally uses the pole you wear or the first one in your bags.")
end

function M:TrackerShown() return tracker and tracker:IsShown() or false end

local function makeTracker()
    if tracker then return tracker end
    local H = ns.Hub
    tracker = (H and H.Card) and H.Card(UIParent, 310, 100) or CreateFrame("Frame", nil, UIParent)
    tracker:SetFrameStrata("MEDIUM")
    ns.navHud = ns.navHud or {}; ns.navHud[tracker] = true
    tracker:SetClampedToScreen(true)
    tracker:SetMovable(true); tracker:EnableMouse(true); tracker:RegisterForDrag("LeftButton")
    tracker:SetScript("OnDragStart", tracker.StartMoving)
    tracker:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        if ns.db then ns.db.fishing = ns.db.fishing or {}; ns.db.fishing.trackerPos = { p, rp, x, y } end
    end)
    local pos = ns.db and ns.db.fishing and ns.db.fishing.trackerPos
    tracker:ClearAllPoints()
    if pos then tracker:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else tracker:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40) end
    if tracker.bar then tracker.bar:Hide() end
    -- the lid: dark wood with a brass lip and four rivets, like the top of a tackle box
    tracker.lid = solid(tracker, "BACKGROUND", 0.27, 0.17, 0.09, 1)
    tracker.lid:SetPoint("TOPLEFT", tracker, "TOPLEFT", 3, -3); tracker.lid:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -3, -3); tracker.lid:SetHeight(48)
    tracker.lidGrain = solid(tracker, "BACKGROUND", 0.34, 0.22, 0.11, 1)
    tracker.lidGrain:SetPoint("TOPLEFT", tracker, "TOPLEFT", 3, -3); tracker.lidGrain:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -3, -3); tracker.lidGrain:SetHeight(2)
    tracker.lip = solid(tracker, "ARTWORK", 0.80, 0.62, 0.28, 1)
    tracker.lip:SetPoint("TOPLEFT", tracker, "TOPLEFT", 3, -51); tracker.lip:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -3, -51); tracker.lip:SetHeight(2)
    for _, pt in ipairs({ { "TOPLEFT", 8, -8 }, { "TOPRIGHT", -8, -8 }, { "TOPLEFT", 8, -43 }, { "TOPRIGHT", -8, -43 } }) do
        local rv = solid(tracker, "ARTWORK", 0.88, 0.72, 0.38, 1); rv:SetSize(4, 4); rv:SetPoint(pt[1], tracker, pt[1], pt[2], pt[3])
    end
    -- the tray under the lid, where the catches sit
    tracker.tray = solid(tracker, "BACKGROUND", 0.05, 0.09, 0.12, 1)
    tracker.tray:SetPoint("TOPLEFT", tracker, "TOPLEFT", 3, -53); tracker.tray:SetPoint("BOTTOMRIGHT", tracker, "BOTTOMRIGHT", -3, 3)
    tracker.icon = tracker:CreateTexture(nil, "ARTWORK")
    tracker.icon:SetSize(30, 30); tracker.icon:SetPoint("TOPLEFT", tracker, "TOPLEFT", 16, -11)
    tracker.icon:SetTexture("Interface\\Icons\\Trade_Fishing"); tracker.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    tracker.title = tracker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tracker.title:SetPoint("TOPLEFT", tracker, "TOPLEFT", 54, -12); tracker.title:SetText("Fishing Hole")
    tracker.title:SetTextColor(1, 0.88, 0.58)
    tracker.hole = tracker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tracker.hole:SetPoint("TOPLEFT", tracker, "TOPLEFT", 54, -29); tracker.hole:SetWidth(210); tracker.hole:SetJustifyH("LEFT"); tracker.hole:SetWordWrap(false)
    tracker.close = CreateFrame("Button", nil, tracker)
    tracker.close:SetSize(18, 18); tracker.close:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -14, -12)
    tracker.close.t = tracker.close:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tracker.close.t:SetAllPoints(tracker.close); tracker.close.t:SetText("x")
    tracker.close:SetScript("OnClick", function() M:CloseTracker() end)
    tracker.close:SetScript("OnEnter", function(self) if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:AddLine("Close the tracker"); if M.db and M.db.backOnClose then GameTooltip:AddLine("Your normal gear goes back on (a Fishing setting).", 0.8, 0.8, 0.8, true) end; GameTooltip:Show() end end)
    tracker.close:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    tracker.rows = {}
    for i = 1, TR_ROWS do
        local r = CreateFrame("Frame", nil, tracker)
        r:SetSize(286, 30)
        r:SetPoint("TOPLEFT", tracker, "TOPLEFT", 12, -58 - (i - 1) * 32)
        -- one compartment: a wood rim round a dark pocket
        r.rim = solid(r, "BACKGROUND", 0.40, 0.27, 0.13, 1); r.rim:SetAllPoints(r)
        r.pocket = solid(r, "BORDER", 0.08, 0.13, 0.17, 1)
        r.pocket:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -1); r.pocket:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -1, 1)
        r.hl = solid(r, "ARTWORK", 1, 1, 1, 0)
        r.hl:SetAllPoints(r)
        r.slot = solid(r, "ARTWORK", 0.80, 0.62, 0.28, 1)
        r.slot:SetSize(26, 26); r.slot:SetPoint("LEFT", r, "LEFT", 3, 0)
        r.icon = r:CreateTexture(nil, "OVERLAY")
        r.icon:SetSize(24, 24); r.icon:SetPoint("CENTER", r.slot, "CENTER", 0, 0)
        r.count = r:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        r.count:SetPoint("BOTTOMRIGHT", r.slot, "BOTTOMRIGHT", 1, 1)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 36, -4); r.name:SetWidth(170); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.each = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.each:SetPoint("TOPLEFT", r, "TOPLEFT", 36, -16); r.each:SetWidth(170); r.each:SetJustifyH("LEFT"); r.each:SetWordWrap(false)
        r.total = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.total:SetPoint("RIGHT", r, "RIGHT", -6, 0); r.total:SetJustifyH("RIGHT")
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0.07)
            if self.itemId and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                if pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.itemId) then GameTooltip:Show() end
            end
        end)
        r:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
        tracker.rows[i] = r
    end
    -- the brass plate along the bottom: this trip, the clock, and what all your trips add up to
    tracker.plateEdge = solid(tracker, "BACKGROUND", 0.80, 0.62, 0.28, 1)
    tracker.plate = solid(tracker, "BORDER", 0.17, 0.12, 0.07, 1)
    tracker.rule = solid(tracker, "ARTWORK", 0.7, 0.54, 0.25, 0)
    tracker.rule:SetHeight(1)
    tracker.foot = tracker:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tracker.foot:SetWidth(210); tracker.foot:SetJustifyH("LEFT"); tracker.foot:SetTextColor(1, 0.88, 0.58)
    tracker.foot2 = tracker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tracker.foot2:SetWidth(240); tracker.foot2:SetJustifyH("LEFT"); tracker.foot2:SetTextColor(0.7, 0.7, 0.75)
    tracker.foot3 = tracker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tracker.foot3:SetWidth(262); tracker.foot3:SetJustifyH("LEFT"); tracker.foot3:SetTextColor(0.7, 0.7, 0.75)
    tracker.gear = iconBtn(tracker, "Interface\\Icons\\INV_Misc_Gear_01", 24, function() M:Swap() end, "Normal gear back", "Puts your normal weapons and gear back on. Out of combat only.")
    tracker:SetScript("OnUpdate", function(self, dt)
        self.acc = (self.acc or 0) + dt
        if self.acc < 1 then return end
        self.acc = 0
        M:PaintTracker()
    end)
    tracker:Hide()
    return tracker
end

function M:OpenTracker()
    local t = makeTracker()
    if not t:IsShown() then
        self.trip = { t0 = GetTime and GetTime() or 0, catches = 0, copper = 0, items = {} }
    end
    t:Show()
    self.poleSeen = nil
    self:PaintTracker()
    if ns.Hub then ns.Hub:RefreshPage() end
end

function M:CloseTracker(inCombat)
    if not (tracker and tracker:IsShown()) then return end
    tracker:Hide()
    self.trip = nil
    if not inCombat and self.db.backOnClose and self:Wearing() and next(self:GearRec().back) then
        self:Swap()
        if not self.tipGiven then
            self.tipGiven = true
            ns:Print("Fishing: your normal gear is back on. If you would rather keep your fishing gear on when you close the tracker, turn off \"Put my normal gear back when I close the tracker\" in Settings > Fishing.")
        end
    end
    if ns.Hub then ns.Hub:RefreshPage() end
end

function M:PaintTracker()
    if not (tracker and tracker:IsShown()) then return end
    local f = self:Data()
    local trip = self.trip
    if not (f and trip) then return end
    -- which hole are we at?
    local map, x, y = self:Where()
    local hole
    if map then
        for _, sp in pairs(f.spots) do
            if sp.map == map then
                local dx, dy = sp.x - x, sp.y - y
                if dx * dx + dy * dy < 0.0009 then hole = sp; break end
            end
        end
    end
    if hole then tracker.hole:SetText(self:HoleName(hole) .. "  |cff8a8a94" .. int(hole.n) .. " fish, " .. money(hole.copper or 0) .. " in all|r")
    else tracker.hole:SetText((self:Zone() or "Unknown water") .. "  |cff8a8a94a new hole|r") end
    local list = {}
    for id, it in pairs(trip.items) do list[#list + 1] = { id, it } end
    table.sort(list, function(a, b) if a[1] == trip.last then return true elseif b[1] == trip.last then return false end return a[2].copper > b[2].copper end)
    for i, r in ipairs(tracker.rows) do
        local e = list[i]
        if e then
            local it, rec = e[2], f.items[e[1]]
            r:Show(); r.itemId = e[1]
            r.slot:Show(); r.icon:Show()
            r.icon:SetTexture(itemIcon(e[1], it.icon and it or rec)); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            r.count:SetText(it.n > 1 and it.n or "")
            r.name:SetText(qname(it, e[1]))
            local each = it.n > 0 and floor(it.copper / it.n) or 0
            r.each:SetText(each > 0 and (money(each) .. " each  |cff8a8a94" .. (it.via == "auction" and "auction" or "vendor") .. "|r") or "|cff8a8a94no price known|r")
            r.total:SetText(it.copper > 0 and money(it.copper) or "")
            r.pocket:SetColorTexture(0.08, 0.13, 0.17, 1)
        elseif i <= 4 then
            -- an empty compartment, waiting for a catch
            r:Show(); r.itemId = nil
            r.slot:Hide(); r.icon:Hide(); r.count:SetText(""); r.name:SetText(""); r.each:SetText(""); r.total:SetText("")
            r.pocket:SetColorTexture(0.06, 0.09, 0.12, 1)
        else
            r:Hide(); r.itemId = nil
        end
    end
    local shown = min(TR_ROWS, max(4, #list))
    if #list == 0 then
        tracker.rows[1].itemId = nil
        tracker.rows[1].name:SetText("|cff8a8a94Cast a line. Catches go in the box.|r")
    end
    local y0 = -58 - shown * 32 - 2
    tracker.rule:ClearAllPoints(); tracker.rule:SetPoint("TOPLEFT", tracker, "TOPLEFT", 12, y0); tracker.rule:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -12, y0)
    local plateH = 80 + (trip.medal and 12 or 0)
    tracker.plateEdge:ClearAllPoints(); tracker.plateEdge:SetPoint("TOPLEFT", tracker, "TOPLEFT", 12, y0 - 4); tracker.plateEdge:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -12, y0 - 4); tracker.plateEdge:SetHeight(plateH)
    tracker.plate:ClearAllPoints(); tracker.plate:SetPoint("TOPLEFT", tracker.plateEdge, "TOPLEFT", 1, -1); tracker.plate:SetPoint("BOTTOMRIGHT", tracker.plateEdge, "BOTTOMRIGHT", -1, 1)
    y0 = y0 - 4
    tracker.foot:ClearAllPoints(); tracker.foot:SetPoint("TOPLEFT", tracker, "TOPLEFT", 20, y0 - 7)
    local el = max(1, (GetTime and GetTime() or 0) - trip.t0)
    tracker.foot:SetText(("%s fish   %s"):format(int(trip.catches), money(trip.copper)))
    tracker.foot2:ClearAllPoints(); tracker.foot2:SetPoint("TOPLEFT", tracker, "TOPLEFT", 20, y0 - 25)
    tracker.foot2:SetText(("%d min on this trip%s"):format(floor(el / 60), el > 120 and trip.copper > 0 and ("  |  " .. money(floor(trip.copper / el * 3600)) .. " per hour") or ""))
    -- accumulated tallies, quietly: all-time fish and gold, and how far the next medal is
    local title, nxt, caught = self:Title()
    local line = ("All time: %s fish, %s"):format(int(caught or 0), money(f.total.copper or 0))
    if nxt then line = line .. ("  |  next medal: %s at %s"):format(nxt[2], int(nxt[1])) end
    if trip.medal then line = "|cffffd24aNew medal: " .. trip.medal .. "|r\n" .. line end
    tracker.foot3:ClearAllPoints(); tracker.foot3:SetPoint("TOPLEFT", tracker, "TOPLEFT", 20, y0 - 42)
    tracker.foot3:SetText(line)
    tracker.gear:ClearAllPoints(); tracker.gear:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -18, y0 - 6)
    local g = self:GearRec()
    tracker.gear:SetShown(self:Wearing() and next(g.back) and true or false)
    tracker:SetHeight(-y0 + plateH + 8)
end

-- anything changed: repaint the page and the tracker
local baseChanged = M.OnChanged
function M:OnChanged()
    baseChanged(self)
    if tracker and tracker:IsShown() then self:PaintTracker() end
end
