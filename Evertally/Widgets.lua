-- Evertally widgets: tiny flat controls with no Blizzard template dependencies,
-- so they keep working if the client's stock templates change.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local floor = math.floor

local W = {}
ns.Widgets = W

local ACCENT = { 0.9, 0.65, 0.3 }

---------------------------------------------------------------------
-- Tooltips: appear after a short hover delay (Settings > General > Tooltip delay).
-- W.Tip(frame, title, text)   title/text may be strings or functions returning a string / list of lines
-- W.ShowTip(owner, fill)      for lists: fill(GameTooltip) adds the lines; return false to show nothing
---------------------------------------------------------------------
local tipToken = 0

function W.TipDelay()
    local g = ns.db and ns.db.general
    local d = g and g.tipDelay
    if type(d) ~= "number" then d = 0.35 end
    return d
end

function W.ShowTip(owner, fill, anchor)
    if ns.db and ns.db.general and ns.db.general.tooltip == "off" then return end
    tipToken = tipToken + 1
    local token = tipToken
    local function show()
        if token ~= tipToken or not GameTooltip then return end
        if owner.IsShown and not owner:IsShown() then return end
        if owner.IsMouseOver and not owner:IsMouseOver() then return end
        GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        if fill(GameTooltip) == false then GameTooltip:Hide() return end
        GameTooltip:Show()
    end
    local delay = W.TipDelay()
    if delay <= 0 or not (C_Timer and C_Timer.After) then show() else C_Timer.After(delay, show) end
end

function W.HideTip()
    tipToken = tipToken + 1
    if GameTooltip then GameTooltip:Hide() end
end

local function tipValue(v, frame)
    if type(v) == "function" then return v(frame) end
    return v
end

function W.Tip(frame, title, text, anchor)
    frame.tipTitle, frame.tipText = title, text
    if frame.tipHooked then return end
    frame.tipHooked = true
    frame:HookScript("OnEnter", function(self)
        W.ShowTip(self, function(tt)
            local t, body = tipValue(self.tipTitle, self), tipValue(self.tipText, self)
            if not t and not body then return false end
            if t then tt:AddLine(t, 1, 0.82, 0) end
            if type(body) == "table" then
                for _, line in ipairs(body) do tt:AddLine(line, 0.8, 0.8, 0.8, true) end
            elseif body then
                tt:AddLine(body, 0.8, 0.8, 0.8, true)
            end
        end, anchor)
    end)
    frame:HookScript("OnLeave", function() W.HideTip() end)
end

function W.Label(parent, text, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end

function W.Header(parent, text)
    local fs = W.Label(parent, text, "GameFontNormal")
    fs:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    return fs
end

function W.Button(parent, text, width, onClick)
    -- native stone/gold button when the client has the template, flat fallback otherwise
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if ok and b and b.GetFontString and b:GetFontString() then
        b:SetSize(width or 80, 22)
        b.text = b:GetFontString()
        if b.text and b.text.SetFontObject then b.text:SetFontObject("GameFontNormalSmall") end
        b:SetText(text or "")
        function b:SetActive(flag)
            self.active = flag and true or false
            if self.LockHighlight then if self.active then self:LockHighlight() else self:UnlockHighlight() end end
            if self.text and self.text.SetTextColor then
                if self.active then self.text:SetTextColor(1, 1, 1) else self.text:SetTextColor(1, 0.82, 0) end
            end
        end
        function b:SetLabel(t) self:SetText(t) end
        function b:SetTip(title, tx) W.Tip(self, title, tx) end
        b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
        return b
    end
    b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 80, 22)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetAllPoints(b)
    b.edge:SetColorTexture(0.42, 0.33, 0.16, 1)
    b.bg = b:CreateTexture(nil, "BORDER")
    b.bg:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.bg:SetColorTexture(0.16, 0.15, 0.20, 1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(text or "")
    local function paint(self, hover)
        if self.active then self.bg:SetColorTexture(0.42, 0.29, 0.10, 1)
        elseif hover then self.bg:SetColorTexture(0.28, 0.25, 0.32, 1)
        else self.bg:SetColorTexture(0.16, 0.15, 0.20, 1) end
    end
    b:SetScript("OnEnter", function(self) paint(self, true) end)
    b:SetScript("OnLeave", function(self) paint(self, false) end)
    function b:SetActive(flag) self.active = flag and true or false; paint(self, false) end
    b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
    function b:SetLabel(t) self.text:SetText(t) end
    function b:SetTip(title, tx) W.Tip(self, title, tx) end
    return b
end

-- A flat tab with a small icon, a label and a gold underline while it is the open one. Used for page strips.
-- iconName is an Art icon name (see Art.lua); a missing icon just leaves the label.
function W.IconTab(parent, iconName, label, onClick)
    local t = CreateFrame("Button", nil, parent)
    t.hl = t:CreateTexture(nil, "BACKGROUND")
    t.hl:SetAllPoints(t)
    t.hl:SetColorTexture(1, 1, 1, 0)
    t.line = t:CreateTexture(nil, "ARTWORK")
    t.line:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 2, 0)
    t.line:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -2, 0)
    t.line:SetHeight(2)
    t.line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0)
    t.icon = t:CreateTexture(nil, "OVERLAY")
    t.icon:SetSize(16, 16)
    t.icon:SetPoint("LEFT", t, "LEFT", 7, 1)
    local hasIcon = false
    if iconName and ns.Art and ns.Art.SetIcon then
        ns.Art.SetIcon(t.icon, iconName)
        hasIcon = t.icon:GetTexture() ~= nil
    end
    t.icon:SetShown(hasIcon)
    t.text = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t.text:SetPoint("LEFT", t, "LEFT", hasIcon and 27 or 8, 1)
    t.text:SetText(label or "")
    local w = (t.text.GetStringWidth and t.text:GetStringWidth()) or 0
    if type(w) ~= "number" or w <= 0 then w = 7 * #(label or "") end
    t:SetSize(math.floor(w) + (hasIcon and 27 or 8) + 10, 26)
    local function paint(self, hover)
        if self.active then
            self.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
            self.line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
            self.text:SetTextColor(1, 1, 1)
            self.icon:SetAlpha(1)
        else
            self.hl:SetColorTexture(1, 1, 1, hover and 0.07 or 0)
            self.line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0)
            self.text:SetTextColor(0.8, 0.72, 0.5)
            self.icon:SetAlpha(hover and 1 or 0.75)
        end
    end
    t:SetScript("OnEnter", function(self) paint(self, true) end)
    t:SetScript("OnLeave", function(self) paint(self, false) end)
    t:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
    function t:SetActive(flag) self.active = flag and true or false; paint(self, false) end
    function t:SetTip(title, tx) W.Tip(self, title, tx) end
    paint(t, false)
    return t
end

-- A round-ish icon button with an optional caption to its left (shown only while it differs from the idle text).
function W.IconButton(parent, iconName, size, idleLabel, onClick)
    size = size or 26
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetAllPoints(b)
    b.edge:SetColorTexture(0.42, 0.33, 0.16, 1)
    b.bg = b:CreateTexture(nil, "BORDER")
    b.bg:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.bg:SetColorTexture(0.16, 0.15, 0.20, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(size - 8, size - 8)
    b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
    if ns.Art and ns.Art.SetIcon then ns.Art.SetIcon(b.icon, iconName) end
    b.caption = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.caption:SetPoint("RIGHT", b, "LEFT", -8, 0)
    b.caption:SetTextColor(1, 0.82, 0)
    b.idle = idleLabel
    b:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.28, 0.25, 0.32, 1) end)
    b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.16, 0.15, 0.20, 1) end)
    b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
    function b:SetLabel(t) self.caption:SetText((t and t ~= self.idle) and t or "") end
    function b:SetTip(title, tx) W.Tip(self, title, tx) end
    return b
end

function W.Checkbox(parent, label, get, set)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(240, 22)
    -- a framed box: gold rim, dark inside, and a gold tick only while it is on
    c.rim = c:CreateTexture(nil, "BACKGROUND")
    c.rim:SetSize(18, 18)
    c.rim:SetPoint("LEFT", c, "LEFT", 0, 0)
    c.rim:SetColorTexture(0.55, 0.45, 0.25, 1)
    c.box = c:CreateTexture(nil, "BORDER")
    c.box:SetPoint("TOPLEFT", c.rim, "TOPLEFT", 1, -1)
    c.box:SetPoint("BOTTOMRIGHT", c.rim, "BOTTOMRIGHT", -1, 1)
    c.box:SetColorTexture(0.06, 0.055, 0.05, 1)
    c.mark = c:CreateTexture(nil, "OVERLAY")
    c.mark:SetSize(26, 26)
    c.mark:SetPoint("CENTER", c.rim, "CENTER", 0, 0)
    c.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    c.text = W.Label(c, label)
    c.text:SetPoint("LEFT", c.rim, "RIGHT", 8, 0)
    local function paint(self, hover)
        if hover then self.rim:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        else self.rim:SetColorTexture(0.55, 0.45, 0.25, 1) end
    end
    c:SetScript("OnEnter", function(self) paint(self, true) end)
    c:SetScript("OnLeave", function(self) paint(self, false) end)
    function c:Refresh()
        local on = get() and true or false
        self.mark:SetShown(on)
        self.text:SetTextColor(on and 1 or 0.72, on and 1 or 0.72, on and 1 or 0.74)
    end
    c:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
    end)
    c:Refresh()
    return c
end

-- Left/right arrows stepping through a list of options.
-- options: array of { value=, text= } or a function returning one.
function W.Cycle(parent, label, options, get, set)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(290, 22)
    f.label = W.Label(f, label)
    f.label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f.label:SetWidth(130)
    f.prev = W.Button(f, "<", 20, function() f:Step(-1) end)
    f.prev:SetPoint("LEFT", f, "LEFT", 134, 0)
    f.value = W.Label(f, "", "GameFontNormalSmall")
    f.value:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.value:SetWidth(100)
    f.value:SetJustifyH("CENTER")
    f.next = W.Button(f, ">", 20, function() f:Step(1) end)
    f.next:SetPoint("LEFT", f.value, "RIGHT", 4, 0)

    local function opts() return type(options) == "function" and options() or options end

    function f:Refresh()
        local cur = get()
        for i, e in ipairs(opts()) do
            if e.value == cur then
                self.value:SetText(e.text)
                self.index = i
                return
            end
        end
        self.index = nil
        self.value:SetText(tostring(cur))
    end

    function f:Step(dir)
        local o = opts()
        if #o == 0 then return end
        local i = (self.index or 0) + dir
        if i < 1 then i = #o elseif i > #o then i = 1 end
        set(o[i].value)
        self:Refresh()
    end

    f:Refresh()
    return f
end

function W.Slider(parent, label, minV, maxV, step, get, set, fmt)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(290, 22)
    f.label = W.Label(f, label)
    f.label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f.label:SetWidth(130)

    local s = CreateFrame("Slider", nil, f)
    s:SetSize(130, 20)
    s:SetHitRectInsets(-8, -8, -10, -10)   -- a bigger area to grab with a finger
    s:SetPoint("LEFT", f, "LEFT", 134, 0)
    s:SetOrientation("HORIZONTAL")
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetHeight(6)
    track:SetColorTexture(0.2, 0.2, 0.25, 1)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(14, 22)
    thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    s:SetThumbTexture(thumb)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    f.slider = s

    f.val = W.Label(f, "", "GameFontNormalSmall")
    f.val:SetPoint("LEFT", s, "RIGHT", 8, 0)

    local function show(v)
        if type(fmt) == "function" then return fmt(v) end
        if fmt then return string.format(fmt, v) end
        if step >= 1 then return string.format("%d", floor(v + 0.5)) end
        return string.format("%.2f", v)
    end

    s:SetScript("OnValueChanged", function(self, v)
        if f.updating then return end
        v = floor(v / step + 0.5) * step
        v = tonumber(string.format("%.3f", v))
        set(v)
        f.val:SetText(show(v))
    end)

    function f:Refresh()
        self.updating = true
        local v = get()
        s:SetValue(v)
        self.val:SetText(show(v))
        self.updating = false
    end

    f:Refresh()
    return f
end


-- Virtualized scrolling list: a fixed pool of row buttons, mouse wheel + draggable-free scrollbar.
-- opts: rowHeight, onClick(item, button), onEnter(item, rowButton), onLeave(), render(row, item)
-- row has .left / .right font strings and .bar (texture) for the callback to fill in.
function W.List(parent, width, height, opts)
    opts = opts or {}
    local rowH = opts.rowHeight or 18
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, height)
    f.items, f.offset, f.rows = {}, 0, {}
    f.visible = math.max(1, floor(height / rowH))
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetColorTexture(0.03, 0.03, 0.05, 0.6)
    f:EnableMouseWheel(true)

    f.track = f:CreateTexture(nil, "ARTWORK")
    f.track:SetSize(4, height)
    f.track:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, 0)
    f.track:SetColorTexture(0.15, 0.15, 0.2, 1)
    f.thumb = f:CreateTexture(nil, "OVERLAY")
    f.thumb:SetSize(4, 20)
    f.thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)

    for i = 1, f.visible do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(width - 8, rowH)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * rowH)
        if opts.rightClick then b:RegisterForClicks("LeftButtonUp", "RightButtonUp"); b.evRight = true end
        b.bar = b:CreateTexture(nil, "BACKGROUND")
        b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
        b.bar:SetSize(1, rowH - 2)
        b.bar:Hide()
        b.hl = b:CreateTexture(nil, "BORDER")
        b.hl:SetAllPoints(b)
        b.hl:SetColorTexture(1, 1, 1, 0)
        b.left = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.left:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.left:SetJustifyH("LEFT")
        b.left:SetWordWrap(false)
        b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.right:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.right:SetJustifyH("RIGHT")
        b.right:SetWordWrap(false)
        b:SetScript("OnClick", function(self, button)
            if self.item and opts.onClick then opts.onClick(self.item, button, self) end
        end)
        b:SetScript("OnEnter", function(self)
            if self.item and self.item.clickable then self.hl:SetColorTexture(1, 1, 1, 0.08) end
            if self.item and opts.onEnter then opts.onEnter(self.item, self) end
        end)
        b:SetScript("OnLeave", function(self)
            self.hl:SetColorTexture(1, 1, 1, (self.item and self.item.selected) and 0.15 or 0)
            if opts.onLeave then opts.onLeave() end
        end)
        f.rows[i] = b
    end

    -- show fewer rows than were built (the list gets shorter; used when something is placed above it)
    function f:SetVisible(n)
        n = math.max(1, math.min(n, #self.rows))
        self.visible = n
        self:SetHeight(n * rowH)
        self.track:SetHeight(n * rowH)
        self:Redraw()
    end

    function f:SetItems(items, keepOffset)
        self.items = items or {}
        if not keepOffset then self.offset = 0 end
        self:Redraw()
    end

    function f:Redraw()
        local n = #self.items
        local maxOff = math.max(0, n - self.visible)
        if self.offset > maxOff then self.offset = maxOff end
        if self.offset < 0 then self.offset = 0 end
        for i, row in ipairs(self.rows) do
            local item = (i <= self.visible) and self.items[self.offset + i] or nil
            row.item = item
            if item then
                row:Show()
                row.bar:Hide()
                row.left:SetText("")
                row.right:SetText("")
                row.left:ClearAllPoints()
                row.left:SetPoint("LEFT", row, "LEFT", 4, 0)
                row.left:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                if opts.render then opts.render(row, item) end
            else
                row:Hide()
            end
        end
        if n > self.visible then
            self.track:Show()
            self.thumb:Show()
            local h = self.track:GetHeight()
            local th = math.max(14, h * self.visible / n)
            self.thumb:SetHeight(th)
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", -1, -((h - th) * (self.offset / maxOff)))
        else
            self.track:Hide()
            self.thumb:Hide()
        end
    end

    f:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 3
        self:Redraw()
    end)
    return f
end

function W.EditBox(parent, width, get, set)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width, 20)
    e:SetFontObject(GameFontHighlightSmall)
    e:SetAutoFocus(false)
    e:SetTextInsets(4, 4, 0, 0)
    e.bg = e:CreateTexture(nil, "BACKGROUND")
    e.bg:SetAllPoints(e)
    e.bg:SetColorTexture(0.12, 0.12, 0.15, 1)
    e:SetScript("OnEnterPressed", function(self)
        set(self:GetText())
        self:ClearFocus()
    end)
    e:SetScript("OnEscapePressed", function(self)
        self:SetText(get())
        self:ClearFocus()
    end)
    function e:Refresh() self:SetText(get() or "") end
    e:Refresh()
    return e
end
