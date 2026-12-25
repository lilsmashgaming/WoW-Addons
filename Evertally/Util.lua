-- Evertally utilities: number/time/money formatting and media (fonts, textures, colors).
local ADDON, ns = ...
local floor, abs = math.floor, math.abs

-- Evertally's own tooltip. Using the game's shared GameTooltip from addon code leaves it "tainted", and the game then
-- refuses to read hidden values when it draws a player or NPC tooltip (the "UnitPlayerControlled ... secret values" error).
function ns.OwnTooltip()
    if ns.ownTip then return ns.ownTip end
    local tip = CreateFrame("GameTooltip", "EvertallyTooltip", UIParent, "GameTooltipTemplate")
    tip:SetFrameStrata("TOOLTIP")
    ns.ownTip = tip
    -- Shift (the game's "compare items" key) shows what you are wearing next to an item, as it does on the game's own tooltip
    if _G.ShoppingTooltip1 then tip.shoppingTooltips = { _G.ShoppingTooltip1, _G.ShoppingTooltip2 } end
    -- show the compare tooltip when Shift is held
    local function compare()
        if not (tip:IsShown() and tip.GetItem and tip:GetItem()) then return end
        local want = (IsModifiedClick and IsModifiedClick("COMPAREITEMS")) or (IsShiftKeyDown and IsShiftKeyDown())
        if want then
            pcall(function()
                if _G.GameTooltip_ShowCompareItem then GameTooltip_ShowCompareItem(tip) end
            end)
        else
            for _, st in ipairs(tip.shoppingTooltips or {}) do if st and st.Hide then st:Hide() end end
        end
    end
    tip:HookScript("OnShow", compare)
    tip:HookScript("OnHide", function()
        for _, st in ipairs(tip.shoppingTooltips or {}) do if st and st.Hide then st:Hide() end end
    end)
    local mod = CreateFrame("Frame")
    mod:RegisterEvent("MODIFIER_STATE_CHANGED")
    mod:SetScript("OnEvent", compare)
    return tip
end

-- AFK flag that never touches a hidden value (the game hides some unit state from addons)
function ns.IsAFK()
    if not UnitIsAFK then return false end
    local ok, v = pcall(UnitIsAFK, "player")
    if not ok or (issecretvalue and issecretvalue(v)) then return false end
    return v and true or false
end

---------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------
local F = {}
ns.Format = F

-- 1234567 -> "1,234,567"
function F.Int(n)
    n = floor((n or 0) + 0.5)
    local neg = n < 0
    if neg then n = -n end
    local out = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (neg and "-" or "") .. out
end

-- Respects the "numberFormat" setting.
function F.Num(n)
    n = n or 0
    if ns.db and ns.db.general.numberFormat == "short" then
        local a = abs(n)
        if a >= 1000000 then return string.format("%.2fM", n / 1000000) end
        if a >= 10000 then return string.format("%.1fk", n / 1000) end
    end
    return F.Int(n)
end

-- seconds as "1h 05m"
function F.Duration(sec)
    if not sec or sec ~= sec or sec == math.huge or sec < 0 then return "--" end
    sec = floor(sec)
    local h = floor(sec / 3600)
    local m = floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format("%dh %02dm", h, m) end
    if m > 0 then return string.format("%dm %02ds", m, s) end
    return string.format("%ds", s)
end

-- Copper -> "12,345 g 30 s" style colored text. signed adds +/-.
function F.Money(copper, signed)
    copper = copper or 0
    local neg = copper < 0
    local c = floor(abs(copper) + 0.5)
    local g = floor(c / 10000)
    local s = floor((c % 10000) / 100)
    local cc = c % 100
    local txt
    if g > 0 then
        txt = string.format("|cffffd700%s|rg |cffc7c7cf%d|rs", F.Int(g), s)
    elseif s > 0 then
        txt = string.format("|cffc7c7cf%d|rs |cffeda55f%d|rc", s, cc)
    else
        txt = string.format("|cffeda55f%d|rc", cc)
    end
    if signed then
        if c == 0 then return txt end
        return (neg and "|cffff5555-|r" or "|cff55ff55+|r") .. txt
    elseif neg then
        return "-" .. txt
    end
    return txt
end

---------------------------------------------------------------------
-- Media
---------------------------------------------------------------------
local Media = {}
ns.Media = Media

local FONTS = {
    { "Default", nil },
    { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
    { "Arial Narrow", "Fonts\\ARIALN.TTF" },
    { "Skurri", "Fonts\\skurri.ttf" },
    { "Morpheus", "Fonts\\MORPHEUS.ttf" },
}

local TEXTURES = {
    { "Evertally", "Interface\\AddOns\\Evertally\\Art\\bar" },
    { "Flat", "Interface\\Buttons\\WHITE8X8" },
    { "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar" },
    { "Raid", "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
}

local COLORS = {
    white  = { 1, 1, 1 },
    gray   = { 0.72, 0.72, 0.75 },
    gold   = { 1, 0.82, 0 },
    bronze = { 0.9, 0.65, 0.3 },
    cyan   = { 0.2, 0.8, 1 },
    green  = { 0.4, 1, 0.4 },
    red    = { 1, 0.4, 0.4 },
    purple = { 0.58, 0, 0.55 },
    blue   = { 0.2, 0.5, 1 },
}
local TEXT_COLORS = { "white", "gray", "gold", "bronze", "cyan", "green", "class" }
local BAR_COLORS = { "purple", "blue", "green", "red", "gold", "bronze", "class" }

local function LSM()
    return LibStub and LibStub("LibSharedMedia-3.0", true) or nil
end

local function toOptions(list)
    local o = {}
    for i, name in ipairs(list) do o[i] = { value = name, text = name } end
    return o
end

-- font choices: built in and from other addons
function Media:FontOptions()
    local o, seen = {}, {}
    for _, f in ipairs(FONTS) do
        o[#o + 1] = { value = f[1], text = f[1] }
        seen[f[1]] = true
    end
    local lsm = LSM()
    if lsm then
        for _, name in ipairs(lsm:List("font")) do
            if not seen[name] then
                o[#o + 1] = { value = name, text = name }
                seen[name] = true
            end
        end
    end
    return o
end

-- the file of a font by name
function Media:FontPath(name)
    for _, f in ipairs(FONTS) do
        if f[1] == name then return f[2] or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF" end
    end
    local lsm = LSM()
    if lsm then
        local p = lsm:Fetch("font", name, true)
        if p then return p end
    end
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

function Media:OutlineFlags(name)
    if name == "OUTLINE" then return "OUTLINE" end
    if name == "THICK" then return "THICKOUTLINE" end
    return ""
end

function Media:OutlineOptions()
    return { { value = "NONE", text = "None" }, { value = "OUTLINE", text = "Outline" }, { value = "THICK", text = "Thick" } }
end

function Media:TextureOptions()
    local o = {}
    for i, t in ipairs(TEXTURES) do o[i] = { value = t[1], text = t[1] } end
    return o
end

function Media:TexturePath(name)
    for _, t in ipairs(TEXTURES) do
        if t[1] == name then return t[2] end
    end
    return TEXTURES[1][2]
end

function Media:TextColorOptions() return toOptions(TEXT_COLORS) end
function Media:BarColorOptions() return toOptions(BAR_COLORS) end

-- a colour by name (class colour too)
function Media:Color(name)
    if name == "class" then
        local _, classFile = UnitClass("player")
        local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
        if c then return c.r, c.g, c.b end
        return 1, 1, 1
    end
    local c = COLORS[name] or COLORS.white
    return c[1], c[2], c[3]
end

---------------------------------------------------------------------
-- Performance meter: cheap wall-clock timing of the heavier jobs, shown in the Debug panel (Performance report).
-- Costs two clock reads per timed call; nothing is stored beyond a few numbers per job.
---------------------------------------------------------------------
local Perf = { jobs = {}, order = {}, since = 0 }
ns.Perf = Perf
local clock = debugprofilestop or function() return (GetTime and GetTime() or 0) * 1000 end

-- time a function, kept for the performance report
function Perf.Run(name, fn, ...)
    local t0 = clock()
    local a, b, c, d = fn(...)
    local dt = clock() - t0
    local j = Perf.jobs[name]
    if not j then
        j = { n = 0, total = 0, max = 0, last = 0 }
        Perf.jobs[name] = j
        Perf.order[#Perf.order + 1] = name
        if Perf.since == 0 and GetTime then Perf.since = GetTime() end
    end
    j.n, j.total, j.last = j.n + 1, j.total + dt, dt
    if dt > j.max then j.max = dt end
    return a, b, c, d
end

function Perf.Reset()
    Perf.jobs, Perf.order, Perf.since = {}, {}, GetTime and GetTime() or 0
end

-- Addon memory in KB (nil when the client does not offer it)
function Perf.Memory()
    local ok, kb = pcall(function()
        if UpdateAddOnMemoryUsage then UpdateAddOnMemoryUsage() end
        return GetAddOnMemoryUsage and GetAddOnMemoryUsage(ADDON)
    end)
    return ok and type(kb) == "number" and kb or nil
end

-- lines for the performance report
function Perf.Lines()
    local L = {}
    local secs = (GetTime and Perf.since > 0) and (GetTime() - Perf.since) or 0
    local mem = Perf.Memory()
    L[#L + 1] = ("Evertally memory: %s; timed for %d s"):format(mem and ("%.0f KB"):format(mem) or "not reported by this client", floor(secs))
    local total = 0
    for _, name in ipairs(Perf.order) do
        local j = Perf.jobs[name]
        total = total + j.total
        L[#L + 1] = ("%-18s %6d runs  avg %6.2f ms  last %6.2f ms  worst %6.2f ms  total %7.0f ms"):format(name, j.n, j.n > 0 and j.total / j.n or 0, j.last, j.max, j.total)
    end
    if secs > 5 then L[#L + 1] = ("timed jobs together: %.0f ms over %d s = %.3f%% of one core (a 60 fps frame is 16.7 ms)"):format(total, floor(secs), total / (secs * 10)) end
    return L
end


-- Is the mouse over this frame? The client has no global MouseIsOver here, so use the frame's own method,
-- or compare the cursor with the frame's rectangle.
function ns.IsOver(fr)
    if not fr then return false end
    if _G.MouseIsOver then return _G.MouseIsOver(fr) and true or false end
    if fr.IsMouseOver then
        local ok, r = pcall(fr.IsMouseOver, fr)
        if ok then return r and true or false end
    end
    if fr.GetRect and _G.GetCursorPosition then
        local l, b, w, h = fr:GetRect()
        if not l then return false end
        local x, y = GetCursorPosition()
        local sc = fr:GetEffectiveScale() or 1
        x, y = x / sc, y / sc
        return x >= l and x <= l + w and y >= b and y <= b + h
    end
    return false
end

-- Close a window with Escape WITHOUT putting it in the game's UISpecialFrames list. Adding names to that list taints the game's own
-- close-windows code (the taint log named EvertallyTalkFrame), and tainted code later fails on "secret" values. Here the window listens for
-- Escape itself, only while it is shown, and lets every other key through to the game.
function ns.EscClose(name)
    local f = _G[name]
    if not (f and f.HookScript and f.EnableKeyboard and not f.evEsc) then return end
    f.evEsc = true
    local function listen() if f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(true) end; f:EnableKeyboard(true) end
    f:HookScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and self:IsShown() then
            if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
            self:Hide()
        elseif self.SetPropagateKeyboardInput then
            self:SetPropagateKeyboardInput(true)
        end
    end)
    f:HookScript("OnShow", listen)
    f:HookScript("OnHide", function() f:EnableKeyboard(false) end)
    if f:IsShown() then listen() else f:EnableKeyboard(false) end
end
