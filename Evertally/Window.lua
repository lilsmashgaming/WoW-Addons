-- Evertally windows. A window shows an ordered list of rows chosen by the user.
-- Rows come from modules; any row can live in any window, so one docked panel can be
-- split into several independent windows (each with its own size, scale, opacity, rows).
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local Media, F, W = ns.Media, ns.Format, ns.Widgets
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Window = {}
Window.__index = Window
ns.Window = Window

local PAD = 8

-- small icon in front of a row label (set appearance.rowIcons = false to turn off)
local ROW_ICONS = {
    rate = "star", rolling = "star", gained = "star", remaining = "star",
    eta = "clock", timer = "clock",
    last = "skull", k2l_last = "skull", k2l_avg = "skull", kills = "skull",
    wallet = "coin", farm_rate = "coin", farmed = "coin", spent = "coin", net = "coin", net_rate = "coin",
    firstaid = "prof:First Aid", cooking = "prof:Cooking", fishing = "prof:Fishing", mining = "prof:Mining",
    herbalism = "prof:Herbalism", skinning = "prof:Skinning", alchemy = "prof:Alchemy", blacksmithing = "prof:Blacksmithing",
    enchanting = "prof:Enchanting", engineering = "prof:Engineering", leatherworking = "prof:Leatherworking", tailoring = "prof:Tailoring",
}

local EDGES = {
    thin = { file = "Interface\\Buttons\\WHITE8X8", size = 1, inset = 1 },
    tooltip = { file = "Interface\\Tooltips\\UI-Tooltip-Border", size = 12, inset = 3 },
}

-- create a tracker window
function Window.New(data, index)
    local self = setmetatable({}, Window)
    self.data, self.index = data, index
    self.pools = { text = {}, header = {}, bar = {}, btn = {} }
    self.used = { text = 0, header = 0, bar = 0, btn = 0 }
    self.active, self.sig, self.cache, self.acc = {}, "", {}, 0
    self:CreateFrame()
    self:ApplyStyle()
    self:Rebuild()
    return self
end

---------------------------------------------------------------------
-- Frame, position, backdrop
---------------------------------------------------------------------
function Window:CreateFrame()
    local f = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    self.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function()
        if ns.db.general.locked then return end
        self.dragging = true
        f:StartMoving()
    end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        self.dragging = false
        self:SavePosition()
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then self:OpenMenu(self.frame) end
    end)
    f:SetScript("OnUpdate", function(_, dt) self:OnUpdate(dt) end)

    ns.Art.Panel(f, { corner = 22 })
    self.titleLine = f:CreateTexture(nil, "ARTWORK", nil, 1)
    self.titleLine:SetTexture(ns.Art.tex("divider"))
    self.titleLine:SetHeight(10)

    self.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.title:SetJustifyH("LEFT")
    self.collapse = W.Button(f, "-", 16, function()
        self.data.collapsed = not self.data.collapsed
        self:Rebuild()
    end)
    self.menuBtn = W.Button(f, "+", 16, function() self:OpenMenu(self.menuBtn) end)
    self.collapse:SetTip("Collapse / expand", "Shows only the title bar. Your numbers keep tracking.")
    self.menuBtn:SetTip("Window menu", "Rows, size, opacity, split into a new window, and settings. Right-clicking the window opens it too.")

    -- Resize grip (bottom-right): drag right/left = width, drag down/up = text size.
    local g = CreateFrame("Button", nil, f)
    g:SetSize(14, 14)
    g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    g:SetFrameLevel(f:GetFrameLevel() + 5)
    g.tex = g:CreateTexture(nil, "OVERLAY")
    g.tex:SetAllPoints(g)
    g.tex:SetTexture(ns.Art.tex("grip"))
    g.tex:SetVertexColor(0.91, 0.70, 0.31, 0.5)
    g:SetScript("OnEnter", function(b)
        b.tex:SetVertexColor(1, 0.85, 0.5, 1)
        W.ShowTip(b, function(tt)
            tt:AddLine("Drag to resize")
            tt:AddLine("left/right = width, up/down = text size", 0.7, 0.7, 0.7)
        end)
    end)
    g:SetScript("OnLeave", function(b)
        if not self.sizing then b.tex:SetVertexColor(0.91, 0.70, 0.31, 0.5) end
        W.HideTip()
    end)
    g:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local x, y = GetCursorPosition()
        self.sizing = { x = x, y = y, w = self.data.width, fs = self.data.fontSize }
        self.dragging = true
    end)
    g:SetScript("OnMouseUp", function() self:StopSizing() end)
    self.grip = g
    self:RestorePosition()
end

-- put a window back where it was saved
function Window:RestorePosition()
    local p = self.data.point
    local f = self.frame
    f:ClearAllPoints()
    if p then
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        local off = (self.index - 1) * 40
        f:SetPoint("CENTER", UIParent, "CENTER", off, -off)
    end
end

-- save where a window is
function Window:SavePosition()
    local f = self.frame
    local left, top = f:GetLeft(), f:GetTop()
    if left and top then
        -- Normalize to TOPLEFT/BOTTOMLEFT so resizing grows right/down and position stays put.
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        self.data.point = { "TOPLEFT", "BOTTOMLEFT", floor(left + 0.5), floor(top + 0.5) }
    else
        local point, _, rel, x, y = f:GetPoint()
        if point then self.data.point = { point, rel, floor(x + 0.5), floor(y + 0.5) } end
    end
end

function Window:StopSizing()
    if not self.sizing then return end
    self.sizing = nil
    self.dragging = false
    self.grip.tex:SetVertexColor(0.91, 0.70, 0.31, 0.5)
    self:SavePosition()
    if ns.Config and ns.Config.RefreshOpen then ns.Config:RefreshOpen() end
end

-- resize a window while it is being dragged
function Window:UpdateSizing()
    local s = self.sizing
    if not s then return end
    local x, y = GetCursorPosition()
    local scale = max(0.1, self.frame:GetEffectiveScale())
    local w = floor((s.w + (x - s.x) / scale) / 5 + 0.5) * 5
    local fs = floor(s.fs + (s.y - y) / (scale * 12) + 0.5)
    w = max(160, min(520, w))
    fs = max(9, min(20, fs))
    if w ~= self.data.width or fs ~= self.data.fontSize then
        self.data.width, self.data.fontSize = w, fs
        self.frame:SetWidth(w)
        self:Rebuild()
    end
end

-- apply the look: border, colours, font, transparency
function Window:ApplyStyle()
    local d, a, f = self.data, ns.db.appearance, self.frame
    local oldScale = f:GetScale() or 1
    if oldScale ~= d.scale and f:GetLeft() and f:GetTop() then
        local sl, st = f:GetLeft() * oldScale, f:GetTop() * oldScale
        f:SetScale(d.scale)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", sl / d.scale, st / d.scale)
        self:SavePosition()
    else
        f:SetScale(d.scale)
    end
    f:SetWidth(d.width)
    local ornate = (a.border == "ornate")
    ns.Art.PanelShown(f, ornate, d.bgAlpha)
    if ornate then
        if f.SetBackdrop then f:SetBackdrop(nil) end
    elseif f.SetBackdrop then
        local e = EDGES[a.border]
        local bd = { bgFile = "Interface\\Buttons\\WHITE8X8" }
        local inset = 1
        if e then
            bd.edgeFile, bd.edgeSize, inset = e.file, e.size, e.inset
        end
        bd.insets = { left = inset, right = inset, top = inset, bottom = inset }
        f:SetBackdrop(bd)
        f:SetBackdropColor(0.04, 0.04, 0.06, d.bgAlpha)
        if e then
            local r, g, b = Media:Color(a.accentColor)
            if a.border == "thin" then f:SetBackdropBorderColor(r, g, b, 0.8)
            else f:SetBackdropBorderColor(0.7, 0.7, 0.7, 1) end
        end
    end
end

-- style a text with the window's font settings
function Window:Style(fs, size)
    local a = ns.db.appearance
    local flags = Media:OutlineFlags(a.outline)
    local ok = fs:SetFont(Media:FontPath(a.font), size, flags)
    if ok == false then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
    if a.shadow then
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    else
        fs:SetShadowOffset(0, 0)
    end
end

---------------------------------------------------------------------
-- Widget pools
---------------------------------------------------------------------
function Window:Create(kind)
    local f = self.frame
    local w = {}
    if kind == "text" then
        w.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.label:SetJustifyH("LEFT")
        w.value:SetJustifyH("RIGHT")
        w.label:SetWordWrap(false)
        w.value:SetWordWrap(false)
        w.stripe = f:CreateTexture(nil, "BACKGROUND", nil, -4)
        w.stripe:SetColorTexture(1, 1, 1, 0.045)
        w.parts = { w.label, w.value, w.stripe }
    elseif kind == "header" then
        w.fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.fs:SetJustifyH("LEFT")
        w.line = f:CreateTexture(nil, "ARTWORK")
        w.line:SetHeight(1)
        w.line:SetColorTexture(0.91, 0.70, 0.31, 0.35)
        w.parts = { w.fs, w.line }
    elseif kind == "bar" then
        w.rest = CreateFrame("StatusBar", nil, f)
        w.bar = CreateFrame("StatusBar", nil, f)
        for _, sb in ipairs({ w.rest, w.bar }) do
            sb:SetMinMaxValues(0, 1)
            sb:SetValue(0)
        end
        w.rest:SetFrameLevel(f:GetFrameLevel() + 1)
        w.bar:SetFrameLevel(f:GetFrameLevel() + 2)
        w.bg = w.rest:CreateTexture(nil, "BACKGROUND")
        w.bg:SetAllPoints(w.rest)
        w.bg:SetColorTexture(0, 0, 0, 0.5)
        w.bgLine = w.rest:CreateTexture(nil, "BACKGROUND", nil, 1)
        w.bgLine:SetAllPoints(w.rest)
        w.bgLine:Hide()
        w.text = w.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.text:SetPoint("CENTER", w.bar, "CENTER", 0, 0)
        w.curMain, w.curRest, w.tMain, w.tRest = 0, 0, 0, 0
        w.parts = { w.rest, w.bar }
    elseif kind == "btn" then
        w.button = W.Button(f, "", 60, function() self:OnButton(w) end)
        w.parts = { w.button }
    end
    return w
end

-- take a row part from the pool (reused, never made again)
function Window:Acquire(kind)
    local u = self.used[kind] + 1
    self.used[kind] = u
    local w = self.pools[kind][u]
    if not w then
        w = self:Create(kind)
        self.pools[kind][u] = w
    end
    for _, p in ipairs(w.parts) do p:Show() end
    return w
end

function Window:ReleaseAll()
    for kind, pool in pairs(self.pools) do
        for _, w in ipairs(pool) do
            for _, p in ipairs(w.parts) do p:Hide() end
            w.def, w.module = nil, nil
        end
        self.used[kind] = 0
    end
end

function Window:OnButton(w)
    local m = w.module
    if not m then return end
    if w.action == "reset" then
        ns:ResetModules({ m.id })
    elseif w.action == "pause" then
        m:TogglePause()
        ns:RefreshAll(false)
    end
end

---------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------
-- Rows in this window that are currently visible, with group headers interleaved.
function Window:ActiveList()
    local list, prevGroup = {}, nil
    for _, id in ipairs(self.data.rows) do
        local def = ns.rows[id]
        if def and def.module.enabled then
            local hide = def.hidden and ns.Safe("hidden " .. id, def.hidden)
            if not hide then
                if self.data.showHeaders and def.group ~= prevGroup then
                    list[#list + 1] = { kind = "header", id = "hdr:" .. tostring(def.group), text = def.group }
                    prevGroup = def.group
                end
                list[#list + 1] = def
            end
        end
    end
    return list
end

function Window:Signature(list, collapsed)
    local ids = {}
    for i, it in ipairs(list) do ids[i] = it.id end
    return table.concat(ids, "|") .. (collapsed and "!c" or "")
end

-- rebuild a window's rows
function Window:Rebuild()
    local d, f, a = self.data, self.frame, ns.db.appearance
    local list = self:ActiveList()
    local collapsed = d.collapsed and d.showTitle
    self.active = list
    self.sig = self:Signature(list, collapsed)
    self:ReleaseAll()
    self.cache = {}

    local fs = d.fontSize
    local lineH = fs + 4
    local innerW = d.width - PAD * 2
    local y = PAD
    local lr, lg, lb = Media:Color(a.labelColor)
    local vr, vg, vb = Media:Color(a.valueColor)
    local ar, ag, ab = Media:Color(a.accentColor)

    if d.showTitle then
        self.title:Show()
        self:Style(self.title, fs + 1)
        self.title:SetTextColor(ar, ag, ab)
        self.title:SetText(ns.Art.icon("compass", fs + 6) .. " " .. d.name)
        self.title:ClearAllPoints()
        self.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
        self.collapse:Show()
        self.collapse:ClearAllPoints()
        self.collapse:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD + 2, -y + 1)
        self.collapse:SetLabel(d.collapsed and "+" or "-")
        self.menuBtn:Show()
        self.menuBtn:ClearAllPoints()
        self.menuBtn:SetPoint("RIGHT", self.collapse, "LEFT", -3, 0)
        self.title:SetWidth(max(40, innerW - 44))
        y = y + lineH + 2
        self.titleLine:ClearAllPoints()
        self.titleLine:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y - 1))
        self.titleLine:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y - 1))
        self.titleLine:SetShown(a.border == "ornate" and not collapsed)
        y = y + 6
    else
        self.title:Hide()
        self.titleLine:Hide()
        self.collapse:Hide()
        self.menuBtn:Hide()
    end

    local textRows = 0
    if not collapsed then
        for _, it in ipairs(list) do
            if it.kind == "header" then
                local w = self:Acquire("header")
                w.fs:ClearAllPoints()
                w.fs:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
                self:Style(w.fs, max(9, fs - 1))
                w.fs:SetTextColor(ar, ag, ab)
                w.fs:SetText(it.text)
                w.line:ClearAllPoints()
                w.line:SetPoint("LEFT", w.fs, "LEFT", w.fs:GetStringWidth() + 8, 0)
                w.line:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
                w.line:SetPoint("TOP", w.fs, "CENTER", 0, 0)
                y = y + lineH
            elseif it.kind == "bar" then
                local w = self:Acquire("bar")
                w.def = it
                local cr, cg, cb = Media:Color(a.barColor)
                for _, sb in ipairs({ w.rest, w.bar }) do
                    sb:ClearAllPoints()
                    sb:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
                    sb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -y)
                    sb:SetHeight(a.barHeight)
                    sb:SetStatusBarTexture(Media:TexturePath(a.barTexture))
                end
                w.bar:SetStatusBarColor(cr, cg, cb, 1)
                w.rest:SetStatusBarColor(0.25, 0.55, 1, 0.55)
                if a.barTexture == "Evertally" then
                    w.bg:SetColorTexture(0, 0, 0, 0)
                    w.bgLine:SetTexture(ns.Art.tex("barbg"))
                    w.bgLine:Show()
                else
                    w.bg:SetColorTexture(0, 0, 0, 0.5)
                    w.bgLine:Hide()
                end
                self:Style(w.text, max(9, fs - 1))
                w.text:SetTextColor(1, 1, 1)
                y = y + a.barHeight + 3
            else
                local w = self:Acquire("text")
                w.def = it
                w.y = -y
                w.label:ClearAllPoints()
                w.value:ClearAllPoints()
                w.label:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
                w.value:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -y)
                w.label:SetWidth(floor(innerW * 0.48))
                w.value:SetWidth(floor(innerW * 0.52))
                self:Style(w.label, fs)
                self:Style(w.value, fs)
                w.label:SetTextColor(lr, lg, lb)
                w.value:SetTextColor(vr, vg, vb)
                local icon = a.rowIcons and ROW_ICONS[it.key]
                w.label:SetText(icon and (ns.Art.icon(icon, fs + 4) .. " " .. it.label) or it.label)
                w.value:SetText("")
                textRows = textRows + 1
                w.stripe:ClearAllPoints()
                w.stripe:SetPoint("TOPLEFT", f, "TOPLEFT", PAD - 3, -(y - 1))
                w.stripe:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD - 3), -(y - 1))
                w.stripe:SetHeight(lineH)
                w.stripe:SetShown(textRows % 2 == 0)
                y = y + lineH
            end
        end
        self:LayoutValues(innerW)
        if d.showButtons then y = y + self:LayoutButtons(y) end
    end

    f:SetHeight(y + PAD + (collapsed and 0 or 2))
    self:UpdateGrip()
    self:Refresh()
end

function Window:UpdateGrip()
    local show = not ns.db.general.locked and not (self.data.collapsed and self.data.showTitle)
    if self.grip then self.grip:SetShown(show) end
end

-- Value column: "column" puts values right after the longest label; "right" pins them to the edge.
function Window:LayoutValues(innerW)
    local mode = ns.db.appearance.valueAlign or "right"
    local widest = 0
    for i = 1, self.used.text do
        widest = max(widest, self.pools.text[i].label:GetStringWidth())
    end
    local labelW = min(floor(innerW * 0.6), floor(widest) + 12)
    for i = 1, self.used.text do
        local w = self.pools.text[i]
        w.value:ClearAllPoints()
        if mode == "right" then
            w.label:SetWidth(floor(innerW * 0.48))
            w.value:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -PAD, w.y)
            w.value:SetWidth(floor(innerW * 0.52))
            w.value:SetJustifyH("RIGHT")
        else
            w.label:SetWidth(labelW)
            w.value:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD + labelW, w.y)
            w.value:SetWidth(innerW - labelW)
            w.value:SetJustifyH("LEFT")
        end
    end
end

-- Reset / Pause buttons for each module that has a visible row in this window.
function Window:LayoutButtons(y)
    local mods, seen = {}, {}
    for _, it in ipairs(self.active) do
        local m = it.module
        if m and not seen[m] and not m.noSession then
            seen[m] = true
            mods[#mods + 1] = m
        end
    end
    if #mods == 0 then return 0 end
    local f, d = self.frame, self.data
    local h = 18
    local x, rowY = PAD, y + 3
    local maxX = d.width - PAD
    local size = max(9, d.fontSize - 2)
    for _, m in ipairs(mods) do
        for _, action in ipairs({ "reset", "pause" }) do
            local w = self:Acquire("btn")
            w.module, w.action = m, action
            self:Style(w.button.text, size)
            local label = (action == "reset") and ("Reset " .. m.short) or "Pause"
            w.button:SetLabel(label)
            if action == "reset" then
                w.button:SetTip("Reset " .. m.short, "Clears this session's " .. m.short .. " numbers and restarts the timer. /et undo brings them back.")
            else
                w.button:SetTip("Pause / resume", "Stops the clock and the tracking for " .. m.short .. " (for AFK or a vendor run) without losing anything.")
            end
            local bw = (action == "reset") and max(48, w.button.text:GetStringWidth() + 14) or 56
            if x + bw > maxX and x > PAD then
                x = PAD
                rowY = rowY + h + 2
            end
            w.button:SetSize(bw, h)
            w.button:ClearAllPoints()
            w.button:SetPoint("TOPLEFT", f, "TOPLEFT", x, -rowY)
            x = x + bw + 4
        end
    end
    return (rowY + h) - y
end

---------------------------------------------------------------------
-- Live updates
---------------------------------------------------------------------
function Window:Refresh()
    local list = self:ActiveList()
    local collapsed = self.data.collapsed and self.data.showTitle
    if self:Signature(list, collapsed) ~= self.sig then
        self:Rebuild()
        return
    end
    if collapsed then return end

    local tp = self.pools.text
    for i = 1, self.used.text do
        local w = tp[i]
        local v = ns.Safe("row " .. tostring(w.def.id), w.def.get)
        if v == nil then v = "--" end
        if self.cache[w] ~= v then
            self.cache[w] = v
            w.value:SetText(v)
        end
    end

    local bp = self.pools.bar
    local mode = ns.db.appearance.barText
    for i = 1, self.used.bar do
        local w = bp[i]
        local cur, mx, rested = ns.Safe("bar " .. tostring(w.def.id), w.def.bar)
        if cur and mx and mx > 0 then
            rested = rested or 0
            w.tMain = min(1, cur / mx)
            w.tRest = min(1, (cur + rested) / mx)
            local txt
            if mode == "percent" then txt = string.format("%.1f%%", cur / mx * 100)
            elseif mode == "curmax" then txt = F.Num(cur) .. " / " .. F.Num(mx)
            elseif mode == "remaining" then txt = F.Num(mx - cur) .. " left"
            else txt = "" end
            if self.cache[w.text] ~= txt then
                self.cache[w.text] = txt
                w.text:SetText(txt)
            end
        end
    end

    local btn = self.pools.btn
    for i = 1, self.used.btn do
        local w = btn[i]
        if w.action == "pause" then
            local label = w.module:IsPaused() and "Resume" or "Pause"
            if self.cache[w] ~= label then
                self.cache[w] = label
                w.button:SetLabel(label)
            end
        end
    end

    if self.over and self.tipShown then self:ShowTooltip() end
end

function Window:OnUpdate(dt)
    if self.sizing then self:UpdateSizing() end
    -- smooth bar fill every frame
    local k = min(1, dt * 10)
    for i = 1, self.used.bar do
        local w = self.pools.bar[i]
        if w.curMain ~= w.tMain then
            w.curMain = w.curMain + (w.tMain - w.curMain) * k
            if abs(w.tMain - w.curMain) < 0.0005 then w.curMain = w.tMain end
            w.bar:SetValue(w.curMain)
        end
        if w.curRest ~= w.tRest then
            w.curRest = w.curRest + (w.tRest - w.curRest) * k
            if abs(w.tRest - w.curRest) < 0.0005 then w.curRest = w.tRest end
            w.rest:SetValue(w.curRest)
        end
    end

    -- hover detection (polling avoids child-frame OnLeave quirks)
    local over = ns.IsOver(self.frame)
    if over ~= self.over then
        self.over = over
        if over then
            self.tipAt = ((GetTime and GetTime()) or 0) + W.TipDelay()
        else
            self.tipAt, self.tipShown = nil, false
            self:HideTooltip()
        end
    end
    if over and self.tipAt and ((GetTime and GetTime()) or 0) >= self.tipAt then
        self.tipAt, self.tipShown = nil, true
        self.tipNext = ((GetTime and GetTime()) or 0) + 1
        self:ShowTooltip()
    elseif over and self.tipShown and self.tipNext and ((GetTime and GetTime()) or 0) >= self.tipNext then
        -- keep the tooltip live while you hover: figures such as time to level tick every second
        self.tipNext = ((GetTime and GetTime()) or 0) + 1
        if GameTooltip:GetOwner() == self.frame and not self.dragging then self:ShowTooltip() end
    end

    -- optional fade when the mouse is away
    local target = (self.data.fadeOut and not over and not self.dragging) and 0.35 or 1
    local alpha = self.frame:GetAlpha()
    if abs(alpha - target) > 0.01 then
        self.frame:SetAlpha(alpha + (target - alpha) * min(1, dt * 6))
    elseif alpha ~= target then
        self.frame:SetAlpha(target)
    end

    self.acc = self.acc + dt
    if self.acc >= 0.25 then
        self.acc = 0
        self:UpdateGrip()
        self:Refresh()
    end
end

---------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------
function Window:ShowTooltip()
    local mode = ns.db.general.tooltip
    if mode == "off" or self.dragging then return end
    local tt = GameTooltip
    local cx = self.frame:GetCenter()
    local half = (GetScreenWidth() * UIParent:GetEffectiveScale()) / 2
    local anchor = "ANCHOR_RIGHT"
    if cx and (cx * self.frame:GetEffectiveScale()) > half then anchor = "ANCHOR_LEFT" end
    tt:SetOwner(self.frame, anchor)
    tt:AddLine(self.data.name, 1, 0.82, 0)
    if mode == "full" then
        local seen = {}
        for _, it in ipairs(self.active) do
            local m = it.module
            if m and not seen[m] and m.FillTooltip then
                seen[m] = true
                ns.Safe("tooltip " .. m.id, m.FillTooltip, m, tt)
            end
        end
    end
    tt:AddLine(" ")
    tt:AddLine("Drag: move   Right-click: settings", 0.6, 0.6, 0.6)
    tt:Show()
end

function Window:HideTooltip()
    if GameTooltip:GetOwner() == self.frame then GameTooltip:Hide() end
end

function Window:Destroy()
    self:HideTooltip()
    self.frame:SetScript("OnUpdate", nil)
    self.frame:Hide()
end

---------------------------------------------------------------------
-- Window manager (on ns)
---------------------------------------------------------------------
---------------------------------------------------------------------
-- Window menu (the "+" button, or right-click anywhere on the window)
---------------------------------------------------------------------
function Window:OpenMenu(anchor)
    local d = self.data
    local items = {}
    local function add(t) items[#items + 1] = t end

    add({ text = d.name, header = true })
    add({ text = "New empty window", onClick = function()
        local nd = ns:AddWindow()
        nd.rows = {}
        ns:PlaceBeside(nd, self)
        ns.windows[nd.id]:Rebuild()
        ns.Config:Open("windows", nd.id)
    end })

    -- one "split off" entry per module that has rows here (only useful with 2+ modules)
    local mods, seen = {}, {}
    for _, it in ipairs(self.active) do
        local m = it.module
        if m and not seen[m] then seen[m] = true; mods[#mods + 1] = m end
    end
    if #mods > 1 then
        for _, m in ipairs(mods) do
            add({ text = "Move " .. m.short .. " to a new window", onClick = function()
                ns:SplitWindow(d, m)
            end })
        end
    end

    add({ text = d.collapsed and "Expand" or "Collapse", onClick = function()
        d.collapsed = not d.collapsed
        self:Rebuild()
    end })
    add({ text = ns.db.general.locked and "Unlock windows" or "Lock windows", onClick = function()
        ns.db.general.locked = not ns.db.general.locked
        ns:RefreshAll(true)
    end })
    add({ text = "Zone Guide...", onClick = function() ns.Zones.UI:Open() end })
    add({ text = "Settings...", onClick = function() ns.Config:Open("windows", d.id) end })
    if #ns.db.windows > 1 then
        add({ text = "Delete this window", color = { 1, 0.45, 0.4 }, onClick = function()
            ns:RemoveWindow(d.id)
        end })
    end
    ns.Menu:Open(anchor, items)
end

-- Put a new window just right of an existing one.
function ns:PlaceBeside(newData, srcWindow)
    local f = srcWindow.frame
    local left, top = f:GetLeft(), f:GetTop()
    if not (left and top) then return end
    local x = left + (srcWindow.data.width * (srcWindow.data.scale or 1)) + 8
    newData.point = { "TOPLEFT", "BOTTOMLEFT", floor(x + 0.5), floor(top + 0.5) }
    newData.width, newData.fontSize, newData.scale = srcWindow.data.width, srcWindow.data.fontSize, srcWindow.data.scale
    local w = ns.windows[newData.id]
    if w then w:ApplyStyle(); w:RestorePosition() end
end

-- Move every row belonging to `module` out of `srcData` into a brand-new window.
function ns:SplitWindow(srcData, module)
    local moved, kept = {}, {}
    for _, id in ipairs(srcData.rows) do
        local def = ns.rows[id]
        if def and def.module == module then moved[#moved + 1] = id else kept[#kept + 1] = id end
    end
    if #moved == 0 then return end
    srcData.rows = kept
    local nd = ns:AddWindow(module.title or module.short)
    nd.rows = moved
    local src = ns.windows[srcData.id]
    if src then ns:PlaceBeside(nd, src) end
    ns:RefreshAll(true)
    return nd
end

function ns:BuildWindows()
    for _, w in pairs(ns.windows) do w:Destroy() end
    ns.windows = {}
    for i, data in ipairs(ns.db.windows) do
        ns.windows[data.id] = Window.New(data, i)
    end
    ns:UpdateVisibility()
end

function ns:AddWindow(name)
    local d = ns:NewWindowData(name)
    table.insert(ns.db.windows, d)
    ns.windows[d.id] = Window.New(d, #ns.db.windows)
    ns:UpdateVisibility()
    return d
end

-- remove a tracker window (one always stays)
function ns:RemoveWindow(id)
    if #ns.db.windows <= 1 then return false end
    for i, d in ipairs(ns.db.windows) do
        if d.id == id then table.remove(ns.db.windows, i) break end
    end
    local w = ns.windows[id]
    if w then w:Destroy() end
    ns.windows[id] = nil
    return true
end

function ns:RefreshAll(rebuild)
    for _, w in pairs(ns.windows) do
        if rebuild then w:Rebuild() else w:Refresh() end
    end
end

function ns:StyleAll()
    for _, w in pairs(ns.windows) do
        w:ApplyStyle()
        w:Rebuild()
    end
end

-- put every window back in its default place
function ns:ResetPositions()
    for i, d in ipairs(ns.db.windows) do
        d.point = nil
        local w = ns.windows[d.id]
        if w then
            w.index = i
            w:RestorePosition()
        end
    end
end

function ns:UpdateVisibility()
    local g = ns.db.general
    local show = g.shown and g.display == "full" and not (g.hideInCombat and ns.inCombat)
    for _, w in pairs(ns.windows) do
        w.frame:SetShown(show)
    end
    if ns.Pulse then ns.Pulse:UpdateVisibility() end
end
