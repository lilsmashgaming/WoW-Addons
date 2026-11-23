-- Evertally Pulse: a thin always-visible line with a speed gauge for XP/hr and gold/hr.
-- The full tracker windows stay available (Settings > General > Tracker display).
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local P = {}
ns.Pulse = P
local F = ns.Format
local floor, max, min = math.floor, math.max, math.min

local WIDTH, HEIGHT = 340, 38
local SEG_W = 158                    -- default; the live width of each half is s.w (the bar can be resized)
local MIN_W, MAX_W, MIN_H, MAX_H = 240, 760, 32, 70
local SAMPLE_EVERY, KEEP = 20, 30     -- one history sample every 20 s, 10 minutes kept
local BARS = 30

---------------------------------------------------------------------
-- Numbers
---------------------------------------------------------------------
local function xpRate()
    local pace = ns.modules and ns.modules.pace
    if not (pace and pace.enabled) then return nil end
    return pace:RollingRate() or pace:Rate()
end

local function goldRate()
    local purse = ns.modules and ns.modules.purse
    if not (purse and purse.enabled) then return nil end
    return purse:PerHour(purse:Farmed())
end

local function short(n)
    n = n or 0
    if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
    if n >= 10000 then return ("%.1fk"):format(n / 1000) end
    return F.Int(n)
end

local function goldText(copper)
    copper = copper or 0
    local g = copper / 10000
    if g >= 100 then return ("%dg"):format(floor(g + 0.5)) end
    if g >= 1 then return ("%.1fg"):format(g) end
    return ("%ds"):format(floor(copper / 100 + 0.5))
end

-- red when slow, gold in the middle, green near your best
local function speedColor(f)
    if f < 0.5 then return 0.9, 0.35 + f * 0.9, 0.25 end
    if f < 0.8 then return 0.9, 0.8, 0.3 end
    return 0.4, 0.85, 0.35
end

---------------------------------------------------------------------
-- One segment (XP or gold)
---------------------------------------------------------------------
local function makeSegment(parent, x, key, label, tip)
    local s = CreateFrame("Frame", nil, parent)
    s.w = SEG_W
    s:SetSize(SEG_W, HEIGHT - 6)
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -3)
    s.key, s.label = key, label
    s.text = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.text:SetPoint("TOPLEFT", s, "TOPLEFT", 0, 0)
    s.text:SetJustifyH("LEFT")
    s.sub = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.sub:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, 0)
    s.sub:SetJustifyH("RIGHT")
    s.sub:SetTextColor(0.65, 0.65, 0.7)
    -- gauge
    s.track = s:CreateTexture(nil, "BACKGROUND")
    s.track:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
    s.track:SetSize(SEG_W, 7)
    s.track:SetColorTexture(1, 1, 1, 0.08)
    s.fill = s:CreateTexture(nil, "ARTWORK")
    s.fill:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
    s.fill:SetSize(1, 7)
    s.needle = s:CreateTexture(nil, "OVERLAY")
    s.needle:SetSize(2, 11)
    s.needle:SetColorTexture(1, 1, 1, 0.95)
    s.peak = s:CreateTexture(nil, "OVERLAY")
    s.peak:SetSize(1, 9)
    s.peak:SetColorTexture(1, 1, 1, 0.35)
    -- graph bars (used by the graph style)
    s.bars = {}
    local bw = SEG_W / BARS
    for i = 1, BARS do
        local b = s:CreateTexture(nil, "ARTWORK")
        b:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", (i - 1) * bw, 0)
        b:SetSize(max(1, bw - 1), 1)
        b:Hide()
        s.bars[i] = b
    end
    s.hist, s.peakVal = {}, 0
    -- the details panel opens from the bar's own hover check; the halves just take the mouse so drags and right-clicks work
    s:EnableMouse(true)
    s:RegisterForDrag("LeftButton")
    return s
end

-- size everything to the bar's current width and height
function P:Layout()
    local f = self.frame
    if not f then return end
    local w, h = f:GetWidth(), f:GetHeight()
    local segW = max(60, floor((w - 12 - 8) / 2))
    local th = max(7, floor((h - 6) * 0.28))
    for i, s in ipairs({ f.xp, f.gold }) do
        s.w = segW
        s:SetSize(segW, h - 6)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", f, "TOPLEFT", 6 + (i - 1) * (segW + 8), -3)
        s.track:SetSize(segW, th)
        s.fill:SetHeight(th)
        s.needle:SetHeight(th + 4)
        s.peak:SetHeight(th + 2)
        local bw = segW / BARS
        for b = 1, BARS do
            s.bars[b]:ClearAllPoints()
            s.bars[b]:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", (b - 1) * bw, 0)
            s.bars[b]:SetWidth(max(1, bw - 1))
        end
    end
    self.barH = th
    if f.divider then
        f.divider:ClearAllPoints()
        f.divider:SetPoint("TOP", f, "TOPLEFT", 6 + segW + 4, -7)
        f.divider:SetPoint("BOTTOM", f, "BOTTOMLEFT", 6 + segW + 4, 7)
    end
end

---------------------------------------------------------------------
-- Paint
---------------------------------------------------------------------
local function paintSegment(s, rate, mainText, subText, style)
    s.text:SetText(mainText)
    s.sub:SetText(subText or "")
    if rate and rate > s.peakVal then s.peakVal = rate end
    local peak = s.peakVal
    local graph = style == "graph"
    s.track:SetShown(not graph)
    s.fill:SetShown(not graph and rate ~= nil)
    s.needle:SetShown(not graph and rate ~= nil)
    s.peak:SetShown(not graph and peak > 0)
    if not graph then
        local scale = max(peak * 1.25, 1)
        if rate then
            local f = min(1, rate / scale)
            local r, g, b = speedColor(peak > 0 and rate / peak or 0)
            s.fill:SetColorTexture(r, g, b, 0.95)
            s.fill:SetWidth(max(1, f * s.w))
            s.needle:ClearAllPoints()
            s.needle:SetPoint("CENTER", s.fill, "RIGHT", 0, 0)
        end
        s.peak:ClearAllPoints()
        s.peak:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", min(s.w - 1, (peak / scale) * s.w), -1)
    end
    -- bars
    local h, hi = s.hist, 1
    for i = 1, #h do if h[i] > hi then hi = h[i] end end
    local first = max(1, #h - BARS + 1)
    for i = 1, BARS do
        local v = h[first + i - 1]
        local b = s.bars[i]
        if graph and v then
            b:SetHeight(max(1, floor(v / hi * ((P.barH or 7) + 5))))
            local r, g, bl = speedColor(peak > 0 and v / peak or 0)
            b:SetColorTexture(r, g, bl, 0.9)
            b:Show()
        else
            b:Hide()
        end
    end
end

function P:Refresh(sample)
    local f = self.frame
    if not f then return end
    local style = (ns.db.pulse and ns.db.pulse.style) or "gauge"
    local xs, gs = f.xp, f.gold
    local xr, gr = xpRate(), goldRate()
    if sample then
        if xr then xs.hist[#xs.hist + 1] = xr; if #xs.hist > KEEP then table.remove(xs.hist, 1) end end
        if gr then gs.hist[#gs.hist + 1] = gr; if #gs.hist > KEEP then table.remove(gs.hist, 1) end end
    end
    -- XP
    local sub
    local pace = ns.modules and ns.modules.pace
    if xr and xr > 0 and pace then
        local rem = pace:Remaining()
        sub = F.Duration(rem / xr * 3600) .. " to lvl"
    elseif not (pace and pace.enabled) then
        sub = "off"
    else
        sub = "warming up"
    end
    paintSegment(xs, xr, "|cffe8b34fXP|r " .. (xr and (short(xr) .. "/hr") or "--"), sub, style)
    -- gold
    local purse = ns.modules and ns.modules.purse
    local gsub = (purse and purse.enabled) and (gr and "" or "warming up") or "off"
    paintSegment(gs, gr, "|cffe8b34fGold|r " .. (gr and (goldText(gr) .. "/hr") or "--"), gsub, style)
end

---------------------------------------------------------------------
-- Tooltip (also used by the minimap button)
---------------------------------------------------------------------
function P:AddStats(tt)
    local pace = ns.modules and ns.modules.pace
    local purse = ns.modules and ns.modules.purse
    if pace and pace.enabled then
        tt:AddLine("XP", 1, 0.82, 0)
        local r, roll = pace:Rate(), pace:RollingRate()
        tt:AddDoubleLine("XP / hr", r and F.Num(r) or "warming up", 0.7, 0.7, 0.7, 1, 1, 1)
        if roll then tt:AddDoubleLine("Last " .. pace.db.rollingMinutes .. " min", F.Num(roll) .. " /hr", 0.7, 0.7, 0.7, 1, 1, 1) end
        local use = roll or r
        if use and use > 0 then
            local rem = pace:Remaining()
            tt:AddDoubleLine("Time to level", F.Duration(rem / use * 3600), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        local avg, cnt = pace:AvgKill()
        if cnt and cnt > 0 and avg and avg > 0 then
            local rem = pace:Remaining()
            tt:AddDoubleLine("Kills to level", F.Num(math.ceil(rem / avg)), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        tt:AddDoubleLine("Active time", F.Duration(pace:Elapsed()), 0.7, 0.7, 0.7, 1, 1, 1)
    end
    if purse and purse.enabled then
        if pace and pace.enabled then tt:AddLine(" ") end
        tt:AddLine("Gold", 1, 0.82, 0)
        local gr = purse:PerHour(purse:Farmed())
        tt:AddDoubleLine("Gold / hr (farmed)", gr and F.Money(gr) or "warming up", 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("Farmed", F.Money(purse:Farmed()), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("Spent", F.Money(purse:Spent()), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("Net", F.Money(purse:Net(), true), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("On hand", F.Money(GetMoney()), 0.7, 0.7, 0.7, 1, 1, 1)
    end
end

-- two short lines for the minimap button: enough to read at a glance
function P:AddBrief(tt)
    local pace = ns.modules and ns.modules.pace
    local purse = ns.modules and ns.modules.purse
    local function row(label, value) tt:AddDoubleLine(label, value, 0.75, 0.75, 0.8, 1, 1, 1) end
    if pace and pace.enabled then
        local r = pace:RollingRate() or pace:Rate()
        row("XP / hr", r and F.Num(r) or "warming up")
        if r and r > 0 then row("Level in", F.Duration(pace:Remaining() / r * 3600)) end
    end
    if purse and purse.enabled then
        local gr = purse:PerHour(purse:Farmed())
        row("Gold / hr", gr and F.Money(gr, true) or "warming up")
        local ah = purse.AuctionNet and purse:AuctionNet() or 0
        if ah ~= 0 then row("Auction profit", F.Money(ah, true)) end
    end
end

function P:ShowTip(anchor)
    if not GameTooltip then return end
    GameTooltip:SetOwner(anchor, "ANCHOR_BOTTOM")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Evertally pace")
    self:AddStats(GameTooltip)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("The bar shows your speed; the faint tick is your best this session.", 0.6, 0.6, 0.65, true)
    GameTooltip:AddLine("Right-click for options. Drag to move, drag the corner to resize.", 0.6, 0.6, 0.65, true)
    GameTooltip:Show()
end

---------------------------------------------------------------------
-- Quick resets (also in the bar's right-click menu and the minimap button's menu)
---------------------------------------------------------------------
function P:Reset(which)
    local ids = which == "xp" and { "pace" } or which == "gold" and { "purse" } or { "pace", "purse" }
    local n = ns:ResetModules(ids)
    local what = which == "xp" and "XP session" or which == "gold" and "Gold session" or "XP and gold sessions"
    ns:Print(n > 0 and (what .. " reset. /et undo brings it back.") or "Nothing to reset.")
    if self.frame then self:Refresh() end
end

-- menu entries shared by the bar and the minimap button
function P.ResetMenuItems()
    return {
        { text = "Sessions", header = true },
        { text = "Reset XP session", onClick = function() P:Reset("xp") end },
        { text = "Reset gold session", onClick = function() P:Reset("gold") end },
        { text = "Reset both", onClick = function() P:Reset("both") end },
        { text = "Undo last reset", onClick = function() ns:Print(ns:Undo() and "Restored the last reset." or "Nothing to undo.") end },
    }
end

---------------------------------------------------------------------
-- The details panel: slides out under the bar while you hover it
---------------------------------------------------------------------
local ROWS = 9
local ROW_H = 15

local function line(list, label, value) list[#list + 1] = { label, value } end

function P:Details()
    local xp, gold = {}, {}
    local pace = ns.modules and ns.modules.pace
    local purse = ns.modules and ns.modules.purse
    if pace and pace.enabled then
        local r, roll = pace:Rate(), pace:RollingRate()
        local rem, cur, mx = pace:Remaining()
        line(xp, "XP/hr (session)", r and F.Num(r) or "warming up")
        line(xp, "XP/hr (" .. pace.db.rollingMinutes .. " min)", roll and F.Num(roll) or "--")
        local use = (pace.db.etaBasis == "rolling" and roll) or (pace.db.etaBasis == "level" and pace.LevelRate and pace:LevelRate()) or r or roll
        line(xp, "Time to level", (use and use > 0 and mx > 0) and F.Duration(rem / use * 3600) or "--")
        if mx > 0 then line(xp, "XP this level", ("%s / %s  (%d%%)"):format(F.Num(cur), F.Num(mx), floor(cur / mx * 100))) end
        if pace.LevelSecs then line(xp, "Time this level", F.Duration(pace:LevelSecs())) end
        local avg, cnt = pace:AvgKill()
        if cnt and cnt > 0 and avg > 0 and mx > 0 then line(xp, "Kills to level", F.Num(math.ceil(rem / avg))) end
        line(xp, "XP this session", F.Num(pace.char.total or 0))
        line(xp, "Session time", F.Duration(pace:Elapsed()))
    else
        line(xp, "Pace is off", "")
    end
    if purse and purse.enabled then
        local gr = purse:PerHour(purse:Farmed())
        local c = purse.char
        line(gold, "Gold/hr (farmed)", gr and F.Money(gr) or "warming up")
        line(gold, "Farmed", F.Money(purse:Farmed()))
        line(gold, "Vendor sales", F.Money(c.inc.vendor or 0))
        line(gold, "From mail", F.Money(c.inc.mail or 0))
        line(gold, "From auction", F.Money(c.inc.auction or 0))
        line(gold, "Repairs", F.Money(c.exp.repair or 0))
        line(gold, "Spent (all)", F.Money(purse:Spent()))
        line(gold, "Net change", F.Money(purse:Net(), true))
        line(gold, "On hand", F.Money(GetMoney()))
    else
        line(gold, "Purse is off", "")
    end
    return xp, gold
end

function P:BuildPanel()
    if self.panel then return self.panel end
    local W = ns.Widgets
    local pn = CreateFrame("Frame", "EvertallyPulsePanel", UIParent)
    pn:SetFrameStrata("MEDIUM"); pn:SetFrameLevel(20)
    pn:EnableMouse(true)
    pn.bg = pn:CreateTexture(nil, "BACKGROUND"); pn.bg:SetAllPoints(pn); pn.bg:SetColorTexture(0.045, 0.045, 0.07, 0.96)
    for _, e in ipairs({ { "BOTTOMLEFT", "BOTTOMRIGHT", 1 }, { "TOPLEFT", "BOTTOMLEFT", 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 0 } }) do
        local t = pn:CreateTexture(nil, "BORDER")
        t:SetPoint(e[1], pn, e[1], 0, 0); t:SetPoint(e[2], pn, e[2], 0, 0)
        if e[3] == 1 then t:SetHeight(1) else t:SetWidth(1) end
        t:SetColorTexture(0.91, 0.70, 0.31, 0.45)
    end
    pn.mid = pn:CreateTexture(nil, "ARTWORK"); pn.mid:SetWidth(1); pn.mid:SetColorTexture(1, 1, 1, 0.08)
    pn.cols = {}
    for ci, name in ipairs({ "XP", "Gold" }) do
        local col = { rows = {} }
        col.hdr = pn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        col.hdr:SetText(name)
        col.hdr:SetTextColor(0.91, 0.70, 0.31)
        for i = 1, ROWS do
            local l = pn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); l:SetJustifyH("LEFT"); l:SetTextColor(0.62, 0.62, 0.68); l:SetWordWrap(false)
            local v = pn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); v:SetJustifyH("RIGHT"); v:SetWordWrap(false)
            col.rows[i] = { l = l, v = v }
        end
        pn.cols[ci] = col
    end
    pn.rule = pn:CreateTexture(nil, "ARTWORK"); pn.rule:SetHeight(1); pn.rule:SetColorTexture(1, 1, 1, 0.08)
    -- reset buttons: one word each, details in the tooltip
    pn.btns = {}
    local defs = {
        { "XP", "Reset XP session", "Clears this session's XP numbers and restarts the XP timer. /et undo brings them back.", function() P:Reset("xp") end },
        { "Gold", "Reset gold session", "Clears this session's gold numbers and restarts the gold timer. /et undo brings them back.", function() P:Reset("gold") end },
        { "Both", "Reset both sessions", "Clears XP and gold for this session. /et undo brings them back.", function() P:Reset("both") end },
        { "Undo", "Undo last reset", "Brings back what the last reset cleared.", function() ns:Print(ns:Undo() and "Restored the last reset." or "Nothing to undo.") end },
    }
    pn.resetLabel = pn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pn.resetLabel:SetText("Reset session:"); pn.resetLabel:SetTextColor(0.62, 0.62, 0.68)
    for i, d in ipairs(defs) do
        local b = W.Button(pn, d[1], 50, d[4])
        b:SetHeight(20)
        if b.SetTip then b:SetTip(d[2], d[3]) end
        pn.btns[i] = b
    end
    pn:Hide()
    self.panel = pn
    return pn
end

function P:LayoutPanel()
    local f, pn = self.frame, self.panel
    local w = max(460, f:GetWidth())
    local colW = floor((w - 30) / 2)
    pn:SetWidth(w)
    pn.full = 12 + 18 + ROWS * ROW_H + 10 + 1 + 8 + 20 + 10
    pn.mid:ClearAllPoints()
    pn.mid:SetPoint("TOP", pn, "TOP", 0, -12); pn.mid:SetHeight(18 + ROWS * ROW_H + 4)
    for ci, col in ipairs(pn.cols) do
        local x = 12 + (ci - 1) * (colW + 6)
        col.hdr:ClearAllPoints(); col.hdr:SetPoint("TOPLEFT", pn, "TOPLEFT", x, -10)
        for i, r in ipairs(col.rows) do
            local y = -(12 + 18 + (i - 1) * ROW_H)
            r.l:ClearAllPoints(); r.l:SetPoint("TOPLEFT", pn, "TOPLEFT", x, y); r.l:SetWidth(floor(colW * 0.46))
            r.v:ClearAllPoints(); r.v:SetPoint("TOPRIGHT", pn, "TOPLEFT", x + colW - 4, y); r.v:SetWidth(floor(colW * 0.54))
        end
    end
    local ry = -(12 + 18 + ROWS * ROW_H + 10)
    pn.rule:ClearAllPoints(); pn.rule:SetPoint("TOPLEFT", pn, "TOPLEFT", 12, ry); pn.rule:SetPoint("TOPRIGHT", pn, "TOPRIGHT", -12, ry)
    pn.resetLabel:ClearAllPoints(); pn.resetLabel:SetPoint("TOPLEFT", pn, "TOPLEFT", 12, ry - 12)
    local bx = -12
    for i = #pn.btns, 1, -1 do
        local b = pn.btns[i]
        b:ClearAllPoints(); b:SetPoint("TOPRIGHT", pn, "TOPRIGHT", bx, ry - 8)
        bx = bx - 54
    end
end

function P:PaintPanel()
    local pn = self.panel
    if not pn then return end
    local xp, gold = self:Details()
    for ci, list in ipairs({ xp, gold }) do
        for i, r in ipairs(pn.cols[ci].rows) do
            local e = list[i]
            r.l:SetText(e and e[1] or ""); r.v:SetText(e and e[2] or "")
        end
    end
end

-- called every frame from the bar: decides whether the panel should be open and eases it in and out
function P:HoverStep(dt)
    local f = self.frame
    if not f then return end
    local pn = self.panel
    local want = false
    if ns.db.pulse.expand ~= false and not self.dragging and not self.sizing and f:IsShown() then
        local over = ns.IsOver(f) or (pn and pn:IsShown() and ns.IsOver(pn))
        want = over and true or false
    end
    if want then self.inT = (self.inT or 0) + dt; self.outT = 0
    else self.outT = (self.outT or 0) + dt; self.inT = 0 end
    local target = self.openP or 0
    if want and self.inT >= 0.12 then target = 1 elseif not want and self.outT >= 0.25 then target = 0 end
    local cur = self.openP or 0
    if cur ~= target then
        if cur == 0 and target == 1 then
            pn = self:BuildPanel(); self:LayoutPanel(); self:PaintPanel()
            -- open downwards unless the bar sits near the bottom of the screen
            pn:ClearAllPoints()
            local bottom = (f:GetBottom() or 400) * (f:GetEffectiveScale() or 1)
            if bottom < (pn.full + 40) then pn:SetPoint("BOTTOM", f, "TOP", 0, 2) else pn:SetPoint("TOP", f, "BOTTOM", 0, -2) end
            pn:Show()
        end
        local step = dt * 9
        cur = (target > cur) and min(target, cur + step) or max(target, cur - step)
        self.openP = cur
        if pn then
            local e = cur * cur * (3 - 2 * cur)
            pn:SetHeight(max(1, floor(pn.full * e)))
            pn:SetAlpha(e)
            if cur == 0 then pn:Hide() end
        end
    elseif cur > 0 and pn then
        self.panAcc = (self.panAcc or 0) + dt
        if self.panAcc >= 0.5 then self.panAcc = 0; self:PaintPanel() end
    end
end

---------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------
function P:SavePos()
    local f = self.frame
    local point, _, rel, x, y = f:GetPoint()
    ns.db.pulse.pos = { point, rel, x, y }
end

function P:Create()
    if self.frame then return end
    local f = CreateFrame("Frame", "EvertallyPulse", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetColorTexture(0.045, 0.045, 0.07, 0.9)
    f.sheen = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.sheen:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); f.sheen:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.sheen:SetHeight(12)
    f.sheen:SetColorTexture(1, 1, 1, 0.035)
    -- a fine brass frame
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); f.edge:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    f.edge:SetHeight(1); f.edge:SetColorTexture(0.91, 0.70, 0.31, 0.55)
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", 1, 0.55 }, { "TOPLEFT", "BOTTOMLEFT", 0, 0.35 }, { "TOPRIGHT", "BOTTOMRIGHT", 0, 0.35 } }) do
        local t = f:CreateTexture(nil, "BORDER")
        t:SetPoint(e[1], f, e[1], 0, 0); t:SetPoint(e[2], f, e[2], 0, 0)
        if e[3] == 1 then t:SetHeight(1) else t:SetWidth(1) end
        t:SetColorTexture(0.91, 0.70, 0.31, e[4])
    end
    f.divider = f:CreateTexture(nil, "ARTWORK")
    f.divider:SetWidth(1); f.divider:SetColorTexture(1, 1, 1, 0.1)
    f.xp = makeSegment(f, 6, "xp", "XP")
    f.gold = makeSegment(f, 6 + SEG_W + 8, "gold", "Gold")
    local pw, ph = ns.db.pulse.w, ns.db.pulse.h
    if pw then f:SetSize(max(MIN_W, min(MAX_W, pw)), max(MIN_H, min(MAX_H, ph or HEIGHT))) end
    -- a small grip in the bottom-right corner: drag it to make the bar wider, narrower, taller or shorter
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(12, 12)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    grip.t = grip:CreateTexture(nil, "OVERLAY")
    grip.t:SetAllPoints(grip)
    grip.t:SetColorTexture(0.91, 0.70, 0.31, 0.0)
    for i = 0, 2 do
        local d = grip:CreateTexture(nil, "OVERLAY")
        d:SetSize(2, 2); d:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -2 - i * 3, 2)
        d:SetColorTexture(0.91, 0.70, 0.31, 0.7)
        local d2 = grip:CreateTexture(nil, "OVERLAY")
        d2:SetSize(2, 2); d2:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -2, 2 + i * 3)
        d2:SetColorTexture(0.91, 0.70, 0.31, 0.7)
    end
    grip:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine("Resize", 1, 0.82, 0)
            GameTooltip:AddLine("Drag to change the width and height of the bar. Double-click to put it back to the default size.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    grip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or ns.db.general.locked then return end
        local cx, cy = GetCursorPosition()
        local sc = f:GetEffectiveScale() or 1
        P.sizing = true
        self.x0, self.y0, self.w0, self.h0, self.sc = cx, cy, f:GetWidth(), f:GetHeight(), sc
        self:SetScript("OnUpdate", function(g)
            local x, y = GetCursorPosition()
            local w = max(MIN_W, min(MAX_W, g.w0 + (x - g.x0) / g.sc))
            local h = max(MIN_H, min(MAX_H, g.h0 - (y - g.y0) / g.sc))
            f:SetSize(floor(w), floor(h))
            P:Layout()
        end)
    end)
    grip:SetScript("OnMouseUp", function(self)
        self:SetScript("OnUpdate", nil)
        P.sizing = false
        ns.db.pulse.w, ns.db.pulse.h = floor(f:GetWidth() + 0.5), floor(f:GetHeight() + 0.5)
        P:Refresh()
    end)
    grip:SetScript("OnDoubleClick", function() P:ResetSize() end)
    f.grip = grip
    local function drag(self)
        if ns.db.general.locked then return end
        P.dragging = true
        f:StartMoving()
    end
    local function stop() P.dragging = false; f:StopMovingOrSizing(); P:SavePos() end
    for _, fr in ipairs({ f, f.xp, f.gold }) do
        fr:SetScript("OnDragStart", drag)
        fr:SetScript("OnDragStop", stop)
        fr:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then P:OpenMenu(fr) end end)
    end
    local pos = ns.db.pulse.pos
    f:ClearAllPoints()
    if pos and pos[1] then f:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0)
    else f:SetPoint("TOP", UIParent, "TOP", 0, -8) end
    local acc, since = 0, SAMPLE_EVERY
    f:SetScript("OnUpdate", function(_, dt)
        P:HoverStep(dt)
        acc = acc + dt
        if acc < 1 then return end
        since = since + acc; acc = 0
        local sample = since >= SAMPLE_EVERY
        if sample then since = 0 end
        P:Refresh(sample)
    end)
    self.frame = f
    self:Layout()
end

function P:ResetSize()
    if not self.frame then return end
    ns.db.pulse.w, ns.db.pulse.h = nil, nil
    self.frame:SetSize(WIDTH, HEIGHT)
    self:Layout()
    self:Refresh()
end

function P:OpenMenu(anchor)
    if not (ns.Menu and ns.Menu.Open) then return end
    ns.Menu:Open(anchor, {
        { text = "Evertally pace", header = true },
        { text = "Style: speed gauge", onClick = function() ns.db.pulse.style = "gauge"; P:Refresh() end },
        { text = "Style: history graph", onClick = function() ns.db.pulse.style = "graph"; P:Refresh() end },
        { text = "Reset XP session", onClick = function() P:Reset("xp") end },
        { text = "Reset gold session", onClick = function() P:Reset("gold") end },
        { text = "Reset both", onClick = function() P:Reset("both") end },
        { text = "Undo last reset", onClick = function() ns:Print(ns:Undo() and "Restored the last reset." or "Nothing to undo.") end },
        { text = (ns.db.pulse.expand == false) and "Expand details on hover: off (click to turn on)" or "Expand details on hover: on (click to turn off)",
          onClick = function() ns.db.pulse.expand = (ns.db.pulse.expand == false) and true or false end },
        { text = "Reset bar size", onClick = function() P:ResetSize() end },
        { text = "Show full windows instead", onClick = function() P:SetDisplay("full") end },
        { text = "Minimap only (hide this)", onClick = function() P:SetDisplay("minimap") end },
        { text = "Settings...", onClick = function() ns.Config:Toggle() end },
    })
end

function P:SetDisplay(mode)
    ns.db.general.display = mode
    ns:UpdateVisibility()
    if ns.Config and ns.Config.RefreshPage then pcall(ns.Config.RefreshPage, ns.Config) end
end

function P:UpdateVisibility()
    if not ns.db then return end
    ns.db.pulse = ns.db.pulse or { style = "gauge" }
    local g = ns.db.general
    local show = g.shown and g.display == "compact" and not (g.hideInCombat and ns.inCombat)
    if show then
        self:Create()
        self.frame:Show()
        self:Refresh()
    elseif self.frame then
        self.frame:Hide()
    end
end

-- start-up: UpdateVisibility is called from Init once the modules are running
