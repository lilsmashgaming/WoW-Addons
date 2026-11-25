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
    if d.setCompass == nil then d.setCompass = true end
    if not d.compassScale then d.compassScale = 0.8 end
    if not d.compassRows then d.compassRows = (ns.NextUp and ns.NextUp.db and ns.NextUp.db.rows) or 10 end
    if d.hidePulse == nil then d.hidePulse = true end
    if not d.mig2 then   -- the first version saved a bigger Compass (1.4, 6 rows); the new default is smaller, with your own row count
        d.mig2 = true
        d.compassScale = 0.8
        d.compassRows = (d.prev and d.prev.cRows) or (ns.NextUp and ns.NextUp.db and ns.NextUp.db.rows) or 10
    end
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

-- The "Enable Gamepad UI (Beta)" checkbox is a Settings-menu entry, not a console variable (found with /et pad find)
local PADUI = "GAMEPAD_INTERFACE_TOGGLE"
local function padUIGet()
    if not (Settings and Settings.GetValue) then return nil end
    local ok, v = pcall(Settings.GetValue, PADUI)
    if ok then return v end
end
local function padUISet(on)
    if not (Settings and Settings.SetValue) then return false end
    return (pcall(Settings.SetValue, PADUI, on and true or false))
end

function P.Probe()
    -- every game setting with "gamepad" in its name, found from the game's own list of console commands
    local found = {}
    local getAll = (C_Console and C_Console.GetAllCommands) or _G.ConsoleGetAllCommands
    if getAll then
        local ok, all = pcall(getAll)
        if ok and type(all) == "table" then
            for _, c in ipairs(all) do
                local n = c.command
                if type(n) == "string" and n:lower():find("gamepad") then found[#found + 1] = n end
            end
        end
    end
    if #found == 0 then
        found = { "GamePadEnable", "GamePadEnabled", "GamePadUIEnable", "GamePadUI", "GamePadCursorEnable", "GamePadEmulateShift",
            "GamePadEmulateCtrl", "GamePadEmulateAlt", "GamePadCursorLeftClick", "GamePadCursorRightClick", "GamePadUIScale", "GamePadTouchpadCursor" }
        ns:Print("I could not read the game's full list, so I am trying common names.")
    end
    table.sort(found)
    local pv = padUIGet()
    ns:Print("Enable Gamepad UI (Beta) setting: " .. (pv == nil and "not readable" or tostring(pv)))
    for _, n in ipairs(found) do
        local ok, v = pcall(GetCVar, n)
        ns:Print(n .. ": " .. ((ok and v ~= nil) and tostring(v) or "(no value)"))
    end
    ns:Print(("%d gamepad settings listed."):format(#found))
end

-- /et pad find: point at the "Enable Gamepad UI" checkbox in Options within 6 seconds and this prints the setting behind it
function P.Find()
    ns:Print("Move the mouse over the Enable Gamepad UI (Beta) checkbox now. Reading in 6 seconds...")
    C_Timer.After(6, function()
        local f
        if GetMouseFoci then local t = GetMouseFoci(); f = t and t[1] elseif GetMouseFocus then f = GetMouseFocus() end
        if not f then ns:Print("Nothing under the mouse.") return end
        local seen = 0
        local cur = f
        for depth = 0, 6 do
            if not cur then break end
            local name = (cur.GetName and cur:GetName()) or "(no name)"
            local var, desc
            local d = cur.data
            if type(d) == "table" then
                local st = d.setting
                if type(st) == "table" and st.GetVariable then
                    local ok, v = pcall(st.GetVariable, st); if ok then var = v end
                end
                if type(d.name) == "string" then desc = d.name end
            end
            if not var and cur.GetSetting then
                local ok, st = pcall(cur.GetSetting, cur)
                if ok and type(st) == "table" and st.GetVariable then local ok2, v = pcall(st.GetVariable, st); if ok2 then var = v end end
            end
            if var then
                local ok, val = pcall(GetCVar, tostring(var))
                ns:Print(("Found: setting '%s'%s, game value: %s"):format(tostring(var), desc and (" (" .. desc .. ")") or "", (ok and val ~= nil) and tostring(val) or "not a game setting"))
                seen = seen + 1
                break
            end
            ns:Print(("  level %d: %s"):format(depth, name))
            cur = cur.GetParent and cur:GetParent() or nil
        end
        if seen == 0 then ns:Print("I could not read a setting name from that frame. Send me a screenshot of these lines.") end
    end)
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

-- Quest Compass: smaller (so it takes less of the screen) while iPad mode is on (its own size and rows settings are put back afterwards)
local function setCompass(scale, rows)
    local N = ns.NextUp
    if not (N and N.db) then return end
    N.db.rows = rows
    if scale and N.db.scale ~= scale then
        local f = N.frame
        local old = N.db.scale or 1
        N.db.scale = scale
        if f then
            local r, t = f:GetRight(), f:GetTop()
            f:SetScale(scale)
            if r and t then f:ClearAllPoints(); f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", r * old / scale, t * old / scale) end
        end
    end
    if N.Refresh then pcall(N.Refresh, N, true) end
end

-- Edit Mode layouts: the list the game shows in Edit Mode (presets first, then yours), and which one is active
function P.Layouts()
    local list, active = {}, nil
    local mgr = _G.EditModeManagerFrame
    if mgr and mgr.GetLayouts then
        local ok, l = pcall(mgr.GetLayouts, mgr)
        if ok and type(l) == "table" then
            for i, e in ipairs(l) do list[i] = tostring(e.layoutName or ("Layout " .. i)) end
            active = mgr.layoutInfo and mgr.layoutInfo.activeLayout
        end
    end
    if #list == 0 and C_EditMode and C_EditMode.GetLayouts then
        local ok, info = pcall(C_EditMode.GetLayouts)
        if ok and type(info) == "table" and info.layouts then
            list[1], list[2] = "Modern", "Classic"     -- the two built-in presets come first
            for i, e in ipairs(info.layouts) do list[#list + 1] = tostring(e.layoutName or ("Layout " .. i)) end
            active = info.activeLayout
        end
    end
    return list, active
end

local function setLayout(idx)
    if not idx or not (C_EditMode and C_EditMode.SetActiveLayout) then return false end
    return pcall(C_EditMode.SetActiveLayout, idx)
end

local function layoutIndex(name)
    if not name or name == "" then return nil end
    for i, n in ipairs((P.Layouts())) do if n == name then return i end end
end

function P.PrintLayouts()
    local list, active = P.Layouts()
    if #list == 0 then ns:Print("This client did not give me the Edit Mode layout list.") return end
    for i, n in ipairs(list) do ns:Print(("%d: %s%s"):format(i, n, i == active and "   (active)" or "")) end
end

-- switch to a named layout; right after a reload Edit Mode may not be ready, so try a few times
local function goLayout(name, tries)
    local idx = layoutIndex(name)
    local ok = false
    if idx then
        if idx == select(2, P.Layouts()) then return end
        ok = setLayout(idx)
    end
    if (not idx or not ok) and (tries or 0) < 4 and C_Timer and C_Timer.After then
        C_Timer.After(2, function() if not inCombat() then goLayout(name, (tries or 0) + 1) end end)
    elseif not ok and name and name ~= "" then
        ns:Print("The game would not switch to the Edit Mode layout \"" .. tostring(name) .. "\". While the gamepad UI is on, only the gamepad layouts can be chosen. Pick it in Edit Mode instead.")
    end
end

-- Step two: everything except the gamepad option itself. Switching "Enable Gamepad UI (Beta)" makes the game reload the interface, so
-- this part runs after that reload (or straight away when the option did not need to change).
function P:Stage2(on)
    local d = P.D()
    if inCombat() then d.stage = on and "on" or "off"; ns.padStagePending = true return end
    d.stage, ns.padStagePending = nil, nil
    local p = d.prev
    if on then
        if d.setUI then pcall(SetCVar, "useUiScale", "1"); pcall(SetCVar, "uiScale", tostring(d.uiScale)) end
        barScale(true)
        if d.setCompass then setCompass(d.compassScale, d.compassRows) end
        if d.hidePulse and ns.Pulse and ns.Pulse.SetDisplay then ns.Pulse:SetDisplay("minimap") end
        if d.layout and d.layout ~= "" then goLayout(d.layout) end
        ns:Print("iPad mode ON. Turn it off the same way (minimap button > iPad mode, or /et pad).")
    else
        if p then
            if p.use then pcall(SetCVar, "useUiScale", p.use) end
            if p.ui then pcall(SetCVar, "uiScale", p.ui) end
        end
        barScale(false)
        if p and p.cRows then setCompass(p.cScale, p.cRows) end
        if p and p.display and ns.Pulse and ns.Pulse.SetDisplay then ns.Pulse:SetDisplay(p.display) end
        if d.layoutOff and d.layoutOff ~= "" then goLayout(d.layoutOff)
        elseif p and p.layout and d.layout and d.layout ~= "" then
            local names = P.Layouts()
            if names[p.layout] then goLayout(names[p.layout]) end
        end
        ns:Print("iPad mode OFF. Your earlier settings are back.")
    end
    if ns.Hub and ns.Hub.frame and ns.Hub.current == "pad" then ns.Hub:RefreshPage() end
end

function P:Apply(on)
    if ns.Off("padscale") then ns:Print("iPad mode is switched off by /et safe padscale. Turn that switch back on and /reload.") return false end
    if inCombat() then ns:Print("The game does not allow these changes during combat. Try again when it ends.") return false end
    local d = P.D()
    local cv = P.ControllerCVar()
    if on then
        local N = ns.NextUp
        d.prev = { use = GetCVar("useUiScale"), ui = GetCVar("uiScale"), pad = cv and GetCVar(cv) or nil, padName = cv,
            layout = select(2, P.Layouts()), cScale = N and N.db and N.db.scale, cRows = N and N.db and N.db.rows, display = ns.db.general.display,
            padUI = padUIGet() }
    end
    d.on = on
    local cur = padUIGet()
    if d.controller and cur ~= nil and cur ~= on then
        -- the game reloads the interface when this option changes: do the rest afterwards
        d.stage = on and "on" or "off"
        ns:Print("Switching the gamepad UI " .. (on and "on" or "off") .. ". The game will reload the interface, then the rest is applied.")
        if C_Timer and C_Timer.After then
            C_Timer.After(3, function() if d.stage then P:Stage2(d.stage == "on") end end)   -- only runs if no reload happened
        end
        padUISet(on)
        return true
    end
    if d.controller and cur == nil then
        if cv then pcall(SetCVar, cv, on and "1" or "0")
        else ns:Print("This client has no controller switch I can reach. Type /et pad probe and take a screenshot of what it prints.") end
    end
    P:Stage2(on)
    return true
end

-- after the reload the game does when the gamepad option changes, finish the job
local stageWatch = CreateFrame("Frame")
stageWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
stageWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
stageWatch:SetScript("OnEvent", function(_, event)
    local d = ns.db and ns.db.pad
    if not (d and d.stage) then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(2, function() if d.stage then P:Stage2(d.stage == "on") end end)
    end
end)

function P:Toggle() return self:Apply(not P.IsOn()) end

-- put the sliders back to sensible starting values (your game's own scale, the bar's normal size, a smaller Compass)
function P:ResetSliders()
    local d = P.D()
    local p = d.prev
    d.uiScale = (d.on and p and tonumber(p.ui)) or tonumber(GetCVar("uiScale")) or 1
    d.barScale = ns.db.general.padScaleOrig or 1
    d.compassScale = 0.8
    d.compassRows = (d.on and p and p.cRows) or (ns.NextUp and ns.NextUp.db and ns.NextUp.db.rows) or 10
    if d.on then P:ApplySizes() end
    ns:Print("iPad sliders reset.")
end

-- apply the two sizes again after you move a slider
function P:ApplySizes()
    local d = P.D()
    if not d.on then return end
    if ns.Off("padscale") or inCombat() then ns:Print("Not now (combat, or the padscale safe switch is off).") return end
    if d.setUI then pcall(SetCVar, "useUiScale", "1"); pcall(SetCVar, "uiScale", tostring(d.uiScale)) end
    barScale(true)
    if d.setCompass then setCompass(d.compassScale, d.compassRows) end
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
        help = "iPad mode turns the game's controller mode on, sets the game's UI scale and enlarges the gamepad action bar. Turning it off puts back every setting it changed: controller mode, the UI scale, the gamepad bar size, the Quest Compass size and rows, and the XP / Gold bar. It works out of combat only. The screen size itself is handled by the Sunshine script on your PC, not by Evertally.",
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
            local cb3 = W.Checkbox(body, "Shrink the Quest Compass to take less room", function() return P.D().setCompass end, function(v) P.D().setCompass = v end)
            cb3:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y); cb3:SetWidth(380)
            y = y - 28
            local s3 = W.Slider(body, "Compass size", 0.5, 1.8, 0.05, function() return P.D().compassScale end, function(v) local d = P.D(); d.compassScale = v; if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end end)
            s3:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            y = y - 28
            local s4 = W.Slider(body, "Compass rows", 3, 20, 1, function() return P.D().compassRows end, function(v) local d = P.D(); d.compassRows = v; if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end end)
            s4:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            y = y - 28
            local cb4 = W.Checkbox(body, "Hide the XP / Gold bar at the top", function() return P.D().hidePulse end, function(v) P.D().hidePulse = v end)
            cb4:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y); cb4:SetWidth(380)
            y = y - 28
            local layoutCycle = W.Cycle(body, "Edit Mode layout", function()
                local o = { { value = "", text = "(don't change)" } }
                for _, n in ipairs((P.Layouts())) do o[#o + 1] = { value = n, text = n } end
                return o
            end, function() return P.D().layout or "" end, function(v) P.D().layout = (v ~= "" and v) or nil end)
            layoutCycle:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            layoutCycle.value:SetWidth(170)
            y = y - 28
            local layoutOff = W.Cycle(body, "Layout when off", function()
                local o = { { value = "", text = "(your previous one)" } }
                for _, n in ipairs((P.Layouts())) do o[#o + 1] = { value = n, text = n } end
                return o
            end, function() return P.D().layoutOff or "" end, function(v) P.D().layoutOff = (v ~= "" and v) or nil end)
            layoutOff:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            layoutOff.value:SetWidth(170)
            y = y - 34

            local apply = W.Button(body, "Apply sizes now", 140, function() P:ApplySizes() end)
            apply:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            apply:SetTip("Apply sizes now", "Applies the UI scale slider while iPad mode is on. The bar size and the Compass sliders apply as you move them.")
            local reset = W.Button(body, "Reset sliders", 110, function() P:ResetSliders(); if body.pad then body.pad.refresh() end end)
            reset:SetPoint("LEFT", apply, "RIGHT", 10, 0)
            reset:SetTip("Reset sliders", "Puts the sliders back to their starting values. It does not turn iPad mode on or off.")
            local probe = W.Button(body, "Check controller settings", 170, function() P.Probe() end)
            probe:SetPoint("LEFT", reset, "RIGHT", 10, 0)
            probe:SetTip("Check controller settings", "Prints which controller settings this game client has, in chat.")
            y = y - 40

            local note = W.Label(body, "Streaming from an iPad: the screen resolution is switched by the Sunshine script on your PC when the stream starts. Changing the UI scale can move your other windows a little. Turning iPad mode off puts everything it changed back, including your old Compass size and rows. Typing in chat needs the iPad keyboard (three-finger tap in Moonlight).", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", body, "TOPLEFT", 8, y)
            note:SetWidth(620)
            note:SetTextColor(0.7, 0.7, 0.74)
            body.pad = { s1 = s1, s2 = s2, s3 = s3, s4 = s4, cb1 = cb1, cb2 = cb2, cb3 = cb3, cb4 = cb4, lay = layoutCycle, layOff = layoutOff, paint = paint }
            body.pad.refresh = function()
                body.pad.s1.Refresh(body.pad.s1); body.pad.s2.Refresh(body.pad.s2); body.pad.s3.Refresh(body.pad.s3); body.pad.s4.Refresh(body.pad.s4)
            end
            paint()
        end,
        refresh = function(body)
            if body.pad then
                body.pad.s1.Refresh(body.pad.s1); body.pad.s2.Refresh(body.pad.s2)
                body.pad.s3.Refresh(body.pad.s3); body.pad.s4.Refresh(body.pad.s4)
                body.pad.cb1:Refresh(); body.pad.cb2:Refresh(); body.pad.cb3:Refresh(); body.pad.cb4:Refresh(); body.pad.lay:Refresh(); body.pad.layOff:Refresh()
            end
            paint()
        end,
    }
end
