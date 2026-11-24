-- iPad / gamepad mode: one switch that makes the game comfortable to play from an iPad with a controller (Sunshine + Moonlight).
-- It turns the game's controller mode on, sets the game's UI scale, and scales the gamepad action bar. Turning it off puts back what
-- it changed. Everything happens out of combat. Behind the "padscale" safe switch (/et safe padscale).
local ADDON, ns = ...
local P = {}
ns.Pad = P
local Art, W = ns.Art, ns.Widgets
local ACCENT = (Art and Art.GOLD) or { 0.91, 0.70, 0.31 }

local function inCombat() return InCombatLockdown and InCombatLockdown() end

-- saved settings (per account)
function P.D()
    local d = ns.db.pad
    if not d then d = {}; ns.db.pad = d end
    if d.controller == nil then d.controller = true end
    if d.setUI == nil then d.setUI = true end
    if not d.barScale then d.barScale = 1.25 end
    if not d.uiScale then d.uiScale = tonumber(GetCVar("uiScale")) or 1 end
    return d
end

-- which game setting turns controller mode on (the name differs between clients)
function P.ControllerCVar()
    for _, n in ipairs({ "GamePadEnable", "GamePadEnabled" }) do
        local ok, v = pcall(GetCVar, n)
        if ok and v ~= nil then return n end
    end
end

function P.Probe()
    local names = { "GamePadEnable", "GamePadEnabled", "GamePadCursorEnable", "GamePadEmulateShift", "GamePadEmulateCtrl",
        "GamePadEmulateAlt", "GamePadCursorLeftClick", "GamePadCursorRightClick", "GamePadUIScale", "GamePadTouchpadCursor" }
    for _, n in ipairs(names) do
        local ok, v = pcall(GetCVar, n)
        ns:Print(n .. ": " .. ((ok and v ~= nil) and tostring(v) or "not on this client"))
    end
end

function P.IsOn() return ns.db and ns.db.pad and ns.db.pad.on and true or false end

-- put the gamepad bar's size to what the page says (or back to the game's own size when off)
local function barScale(on)
    local g = ns.db.general
    if on then g.padScale = P.D().barScale; ns:ApplyPadScale()
    else
        g.padScale = nil
        local f = _G.GamepadMainActionBarFrame
        if f and not inCombat() then pcall(f.SetScale, f, g.padScaleOrig or 1) end
    end
end

function P:Apply(on)
    if ns.Off("padscale") then ns:Print("iPad mode is switched off by /et safe padscale. Turn that switch back on and /reload.") return false end
    if inCombat() then ns:Print("The game does not allow these changes during combat. Try again when it ends.") return false end
    local d = P.D()
    local cv = P.ControllerCVar()
    if on then
        d.prev = { use = GetCVar("useUiScale"), ui = GetCVar("uiScale"), pad = cv and GetCVar(cv) or nil, padName = cv }
        if d.controller then
            if cv then pcall(SetCVar, cv, "1") else ns:Print("This client has no controller switch I can reach. Type /et pad probe and send me what it prints.") end
        end
        if d.setUI then pcall(SetCVar, "useUiScale", "1"); pcall(SetCVar, "uiScale", tostring(d.uiScale)) end
        barScale(true)
        d.on = true
        ns:Print("iPad mode ON. Turn it off the same way (minimap button > iPad mode, or /et pad).")
    else
        local p = d.prev
        if p then
            if p.padName and p.pad then pcall(SetCVar, p.padName, p.pad) end
            if p.use then pcall(SetCVar, "useUiScale", p.use) end
            if p.ui then pcall(SetCVar, "uiScale", p.ui) end
        elseif d.controller and cv then pcall(SetCVar, cv, "0") end
        barScale(false)
        d.on = false
        ns:Print("iPad mode OFF. Your earlier settings are back.")
    end
    if ns.Hub and ns.Hub.frame and ns.Hub.current == "pad" then ns.Hub:RefreshPage() end
    return true
end

function P:Toggle() return self:Apply(not P.IsOn()) end

-- apply the two sizes again after you move a slider
function P:ApplySizes()
    local d = P.D()
    if not d.on then return end
    if ns.Off("padscale") or inCombat() then ns:Print("Not now (combat, or the padscale safe switch is off).") return end
    if d.setUI then pcall(SetCVar, "useUiScale", "1"); pcall(SetCVar, "uiScale", tostring(d.uiScale)) end
    barScale(true)
end

---------------------------------------------------------------------
-- hub page
---------------------------------------------------------------------
function P.Page()
    local status, toggle
    local function paint()
        local on = P.IsOn()
        if status then
            status:SetText(on and "iPad mode is ON" or "iPad mode is OFF")
            if on then status:SetTextColor(0.45, 0.9, 0.5) else status:SetTextColor(0.75, 0.75, 0.78) end
        end
        if toggle then toggle:SetLabel(on and "Turn iPad mode OFF" or "Turn iPad mode ON") end
    end
    return {
        id = "pad", title = "iPad / Gamepad", icon = "dot", sub = "One switch for playing from an iPad with a controller.",
        help = "iPad mode turns the game's controller mode on, sets the game's UI scale and enlarges the gamepad action bar. Turning it off puts back the settings it changed. It works out of combat only. The screen size itself is handled by the Sunshine script on your PC, not by Evertally.",
        build = function(body)
            local y = -6
            status = W.Header(body, "")
            status:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            y = y - 28
            toggle = W.Button(body, "", 220, function() P:Toggle(); paint() end)
            toggle:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            toggle:SetTip("iPad mode", "Switches controller mode, the UI scale and the gamepad bar size together. Out of combat only.")
            y = y - 40

            local cb1 = W.Checkbox(body, "Switch the game to controller mode", function() return P.D().controller end, function(v) P.D().controller = v end)
            cb1:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y); cb1:SetWidth(380)
            y = y - 26
            local cb2 = W.Checkbox(body, "Change the game's UI scale", function() return P.D().setUI end, function(v) P.D().setUI = v end)
            cb2:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y); cb2:SetWidth(380)
            y = y - 30

            local s1 = W.Slider(body, "Game UI scale", 0.6, 1.15, 0.05, function() return P.D().uiScale end, function(v) P.D().uiScale = v end)
            s1:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            y = y - 28
            local s2 = W.Slider(body, "Gamepad bar size", 0.6, 2.0, 0.05, function() return P.D().barScale end, function(v)
                P.D().barScale = v
                if P.IsOn() and not inCombat() then barScale(true) end
            end)
            s2:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            y = y - 34

            local apply = W.Button(body, "Apply sizes now", 140, function() P:ApplySizes() end)
            apply:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            apply:SetTip("Apply sizes now", "Applies the UI scale slider while iPad mode is on. The bar size follows its slider right away.")
            local probe = W.Button(body, "Check controller settings", 170, function() P.Probe() end)
            probe:SetPoint("LEFT", apply, "RIGHT", 10, 0)
            probe:SetTip("Check controller settings", "Prints which controller settings this game client has, in chat.")
            y = y - 40

            local note = W.Label(body, "Streaming from an iPad: the screen resolution is switched by the Sunshine script on your PC when the stream starts. Changing the UI scale can move your other windows a little; turning iPad mode off puts the old scale back. Typing in chat needs the iPad keyboard (three-finger tap in Moonlight).", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            note:SetWidth(620)
            note:SetTextColor(0.7, 0.7, 0.74)
            body.pad = { s1 = s1, s2 = s2, cb1 = cb1, cb2 = cb2, paint = paint }
            paint()
        end,
        refresh = function(body)
            if body.pad then
                body.pad.s1.Refresh(body.pad.s1); body.pad.s2.Refresh(body.pad.s2)
                body.pad.cb1:Refresh(); body.pad.cb2:Refresh()
            end
            paint()
        end,
    }
end
