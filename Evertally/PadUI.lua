-- Wayfarer mode (/et pad): one switch that makes the game comfortable to play away from the desk, e.g. from an iPad with a controller (Sunshine + Moonlight).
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
    if not d.hubScale then d.hubScale = 1.25 end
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

-- Quest Compass: smaller (so it takes less of the screen) while Wayfarer mode is on (its own size and rows settings are put back afterwards)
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
        ns.db.general.hubScale = d.hubScale
        if ns.Hub and ns.Hub.ApplyScale then ns.Hub:ApplyScale() end
        if d.layout and d.layout ~= "" then goLayout(d.layout) end
        ns:Print("Wayfarer mode ON. You are on the road. Return to camp the same way (minimap button, or /et pad).")
    else
        if p then
            if p.use then pcall(SetCVar, "useUiScale", p.use) end
            if p.ui then pcall(SetCVar, "uiScale", p.ui) end
        end
        barScale(false)
        if p and p.cRows then setCompass(p.cScale, p.cRows) end
        if p and p.display and ns.Pulse and ns.Pulse.SetDisplay then ns.Pulse:SetDisplay(p.display) end
        ns.db.general.hubScale = (p and p.hubScale) or nil
        if ns.Hub and ns.Hub.ApplyScale then ns.Hub:ApplyScale() end
        if d.layoutOff and d.layoutOff ~= "" then goLayout(d.layoutOff)
        elseif p and p.layout and d.layout and d.layout ~= "" then
            local names = P.Layouts()
            if names[p.layout] then goLayout(names[p.layout]) end
        end
        ns:Print("Wayfarer mode OFF. Back at camp, your earlier settings are back.")
    end
    if ns.Hub and ns.Hub.frame and ns.Hub.current == "pad" then ns.Hub:RefreshPage() end
end

function P:Apply(on)
    if ns.Off("padscale") then ns:Print("Wayfarer mode is switched off by /et safe padscale. Turn that switch back on and /reload.") return false end
    if inCombat() then ns:Print("The game does not allow these changes during combat. Try again when it ends.") return false end
    local d = P.D()
    local cv = P.ControllerCVar()
    if on then
        local N = ns.NextUp
        d.prev = { use = GetCVar("useUiScale"), ui = GetCVar("uiScale"), pad = cv and GetCVar(cv) or nil, padName = cv,
            layout = select(2, P.Layouts()), cScale = N and N.db and N.db.scale, cRows = N and N.db and N.db.rows, display = ns.db.general.display, hubScale = ns.db.general.hubScale or false,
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

-- a key / controller binding (Esc > Options > Keybindings > AddOns > Evertally) and the global it calls
_G.BINDING_HEADER_EVERTALLY = "Evertally"
_G.BINDING_NAME_EVERTALLY_WAYFARER = "Wayfarer mode: take to the road / return to camp"
function _G.Evertally_ToggleWayfarer()
    if ns.Pad and ns.db then ns.Pad:Toggle() end
end

-- put the sliders back to sensible starting values (your game's own scale, the bar's normal size, a smaller Compass)
function P:ResetSliders()
    local d = P.D()
    local p = d.prev
    d.uiScale = (d.on and p and tonumber(p.ui)) or tonumber(GetCVar("uiScale")) or 1
    d.barScale = ns.db.general.padScaleOrig or 1
    d.compassScale = 0.8
    d.hubScale = 1.25
    d.compassRows = (d.on and p and p.cRows) or (ns.NextUp and ns.NextUp.db and ns.NextUp.db.rows) or 10
    if d.on then P:ApplySizes() end
    ns:Print("Wayfarer sliders reset.")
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
    local status, sub, toggle, dot
    local function paint()
        local on = P.IsOn()
        if status then
            status:SetText(on and "Wayfarer mode is ON" or "Wayfarer mode is OFF")
            if on then status:SetTextColor(0.45, 0.9, 0.5) else status:SetTextColor(0.85, 0.85, 0.88) end
        end
        if sub then sub:SetText(on and "On the road: controller interface, trimmed trackers, your road layout." or "At camp: your normal interface.") end
        if dot then if on then dot:SetColorTexture(0.35, 0.85, 0.45, 1) else dot:SetColorTexture(0.45, 0.45, 0.5, 1) end end
        if toggle then toggle:SetLabel(on and "Return to camp" or "Take to the road"); toggle:SetActive(on) end
    end
    local function card(body, x, y, w, h, title)
        local c = ns.Hub.Card(body, w, h)
        c:SetPoint("TOPLEFT", body, "TOPLEFT", x, y)
        if title then
            local t = W.Header(c, title)
            t:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -9)
        end
        return c
    end
    return {
        id = "pad", title = "Wayfarer", icon = "dot", sub = "Play from a tablet or a couch: controller interface and trimmed screen, in one switch.",
        help = "Wayfarer mode is for playing away from your desk, for example streamed to an iPad with a controller. Taking to the road turns the game's gamepad interface on, sets the game's UI scale, resizes the gamepad bar, shrinks the Quest Compass, hides the XP / Gold bar and loads the Edit Mode layout you pick. Returning to camp puts it all back. It works out of combat only. The screen size itself is handled by the Sunshine script on your PC, not by Evertally.",
        build = function(body)
            local D = P.D
            local LW, RW, GAP = 386, 386, 12
            local ROW = 38                         -- touch-sized rows
            -- status
            local top = card(body, 0, -4, LW + RW + GAP, 76)
            dot = top:CreateTexture(nil, "ARTWORK"); dot:SetSize(14, 14); dot:SetPoint("TOPLEFT", top, "TOPLEFT", 18, -16)
            status = W.Header(top, ""); status:SetPoint("LEFT", dot, "RIGHT", 8, 0)
            sub = W.Label(top, "", "GameFontHighlightSmall"); sub:SetPoint("TOPLEFT", top, "TOPLEFT", 18, -42); sub:SetTextColor(0.7, 0.7, 0.74)
            toggle = W.Button(top, "", 220, function() P:Toggle(); paint() end)
            toggle:SetHeight(44)
            toggle:SetPoint("RIGHT", top, "RIGHT", -16, 0)
            toggle:SetTip("Wayfarer mode", "Switches the gamepad interface, the UI scale, the gamepad bar size, the trackers and the Edit Mode layout together. Out of combat only. The game reloads the interface once when the gamepad option changes.")

            local function chk(c, label, get, set, y)
                local b = W.Checkbox(c, label, get, set)
                b:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y); b:SetSize(350, 34)
                b.rim:SetSize(22, 22)
                return b
            end
            local function sld(c, label, lo, hi, step, get, set, y)
                local f = W.Slider(c, label, lo, hi, step, get, set)
                f:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y); f:SetHeight(32)
                return f
            end

            local y0 = -90
            local CH = 40 + ROW * 5
            -- the game
            local g = card(body, 0, y0, LW, CH, "The game")
            local cb1 = chk(g, "Use the gamepad interface (Beta)", function() return D().controller end, function(v) D().controller = v end, -34)
            local cb2 = chk(g, "Change the game's UI scale", function() return D().setUI end, function(v) D().setUI = v end, -34 - ROW)
            local s1 = sld(g, "Game UI scale", 0.6, 1.15, 0.05, function() return D().uiScale end, function(v) D().uiScale = v end, -34 - ROW * 2)
            local s2 = sld(g, "Gamepad bar size", 0.6, 2.0, 0.05, function() return D().barScale end, function(v)
                D().barScale = v
                if P.IsOn() and not inCombat() then barScale(true) end
            end, -34 - ROW * 3)
            local s5 = sld(g, "Evertally windows", 1.0, 1.5, 0.05, function() return D().hubScale end, function(v)
                local d = D(); d.hubScale = v
                if d.on then ns.db.general.hubScale = v; if ns.Hub and ns.Hub.ApplyScale then ns.Hub:ApplyScale() end end
            end, -34 - ROW * 4)

            -- trackers
            local t = card(body, LW + GAP, y0, RW, CH, "On-screen trackers")
            local cb3 = chk(t, "Shrink the Quest Compass", function() return D().setCompass end, function(v) D().setCompass = v end, -34)
            local s3 = sld(t, "Compass size", 0.5, 1.8, 0.05, function() return D().compassScale end, function(v)
                local d = D(); d.compassScale = v
                if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end
            end, -34 - ROW)
            local s4 = sld(t, "Compass rows", 3, 20, 1, function() return D().compassRows end, function(v)
                local d = D(); d.compassRows = v
                if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end
            end, -34 - ROW * 2)
            local cb4 = chk(t, "Hide the XP / Gold bar", function() return D().hidePulse end, function(v) D().hidePulse = v end, -34 - ROW * 3)

            -- layouts
            local y1 = y0 - CH - GAP
            local l = card(body, 0, y1, LW, 40 + ROW * 2, "Edit Mode layouts")
            local function layoutOptions(first)
                return function()
                    local o = { { value = "", text = first } }
                    for _, n in ipairs((P.Layouts())) do o[#o + 1] = { value = n, text = n } end
                    return o
                end
            end
            local function cyc(c, label, opts, get, set, y)
                local f = W.Cycle(c, label, opts, get, set)
                f:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y); f:SetHeight(32)
                f.value:SetWidth(130)
                f.prev:SetSize(38, 30); f.next:SetSize(38, 30)
                return f
            end
            local lay = cyc(l, "On the road", layoutOptions("(don't change)"), function() return D().layout or "" end, function(v) D().layout = (v ~= "" and v) or nil end, -36)
            local layOff = cyc(l, "At camp", layoutOptions("(your previous one)"), function() return D().layoutOff or "" end, function(v) D().layoutOff = (v ~= "" and v) or nil end, -36 - ROW)

            -- tools
            local k = card(body, LW + GAP, y1, RW, 40 + ROW * 2, "Tools")
            local apply = W.Button(k, "Apply UI scale now", 170, function() P:ApplySizes() end)
            apply:SetHeight(32); apply:SetPoint("TOPLEFT", k, "TOPLEFT", 16, -36)
            apply:SetTip("Apply UI scale now", "Applies the UI scale slider while Wayfarer mode is on. The other sliders apply as you move them.")
            local reset = W.Button(k, "Reset sliders", 150, function() P:ResetSliders(); if body.pad then body.pad.refresh() end end)
            reset:SetHeight(32); reset:SetPoint("LEFT", apply, "RIGHT", 10, 0)
            reset:SetTip("Reset sliders", "Puts the sliders back to their starting values. It does not turn Wayfarer mode on or off.")
            local probe = W.Button(k, "Check gamepad settings", 220, function() P.Probe() end)
            probe:SetHeight(32); probe:SetPoint("TOPLEFT", k, "TOPLEFT", 16, -36 - ROW)
            probe:SetTip("Check gamepad settings", "Prints which gamepad settings this game client has, in chat.")

            local note = W.Label(body, "Streaming from an iPad? The screen resolution is switched by the Sunshine script on your PC when the stream starts. Changing the UI scale can move other windows a little; returning to camp puts everything back, including your old Compass size and rows. Typing in chat needs the iPad keyboard (three-finger tap in Moonlight).", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", body, "TOPLEFT", 6, y1 - (40 + ROW * 2) - 14)
            note:SetWidth(770)
            note:SetTextColor(0.62, 0.62, 0.68)

            body.pad = { s1 = s1, s2 = s2, s3 = s3, s4 = s4, s5 = s5, cb1 = cb1, cb2 = cb2, cb3 = cb3, cb4 = cb4, lay = lay, layOff = layOff, paint = paint }
            body.pad.refresh = function()
                s1.Refresh(s1); s2.Refresh(s2); s3.Refresh(s3); s4.Refresh(s4); s5.Refresh(s5)
            end
            paint()
        end,
        refresh = function(body)
            local p = body.pad
            if p then
                p.s1.Refresh(p.s1); p.s2.Refresh(p.s2); p.s3.Refresh(p.s3); p.s4.Refresh(p.s4); p.s5.Refresh(p.s5)
                p.cb1:Refresh(); p.cb2:Refresh(); p.cb3:Refresh(); p.cb4:Refresh(); p.lay:Refresh(); p.layOff:Refresh()
            end
            paint()
        end,
    }
end
