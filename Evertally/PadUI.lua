-- Wayfarer mode (/et pad): one switch that makes the game comfortable to play away from the desk, e.g. from an iPad with a controller (Sunshine + Moonlight).
-- It turns the game's controller mode on, sets the game's UI scale, and scales the gamepad action bar. Turning it off puts back what
-- it changed. Everything happens out of combat. Behind the "padscale" safe switch (/et safe padscale).
local ADDON, ns = ...
local P = {}
ns.Pad = P
local Art, W = ns.Art, ns.Widgets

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
    if d.noTalk == nil then d.noTalk = true end
    if d.ask == nil then d.ask = true end
    d.profiles = d.profiles or {}
    if not d.mig2 then   -- the first version saved a bigger Compass (1.4, 6 rows); the new default is smaller, with your own row count
        d.mig2 = true
        d.compassScale = 0.8
        d.compassRows = (d.prev and d.prev.cRows) or (ns.NextUp and ns.NextUp.db and ns.NextUp.db.rows) or 10
    end
    if not d.uiScale then d.uiScale = tonumber(GetCVar("uiScale")) or 1 end
    return d
end

-- Device profiles: each Edit Mode layout you pick for the road keeps its own Wayfarer settings (UI scale, bar size,
-- Compass size and rows, window size, the switches). Pick the layout, and the sliders become that device's.
local PROFILE_KEYS = { "controller", "setUI", "uiScale", "barScale", "setCompass", "compassScale", "compassRows", "hidePulse", "hubScale", "noTalk" }
local function profileName(d) return (d.layout and d.layout ~= "") and d.layout or "(no layout)" end
function P.SaveProfile()
    local d = P.D()
    local pr = {}
    for _, k in ipairs(PROFILE_KEYS) do pr[k] = d[k] end
    d.profiles[profileName(d)] = pr
end
function P.LoadProfile()
    local d = P.D()
    local pr = d.profiles[profileName(d)]
    if not pr then P.SaveProfile() return false end      -- a new profile starts from the current sliders
    for _, k in ipairs(PROFILE_KEYS) do if pr[k] ~= nil then d[k] = pr[k] end end
    return true
end
function P.Set(k, v) P.D()[k] = v; P.SaveProfile() end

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

-- every gamepad setting this client has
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
        -- the Talk window does not work well with a controller: turn the module off on the road, back on at camp
        local tm = ns.modules and ns.modules.talk
        if d.noTalk and tm and tm.enabled then
            if p then p.talkWas = true end
            pcall(ns.DisableModule, ns, "talk")
        end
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
        if p and p.talkWas then p.talkWas = nil; pcall(ns.EnableModule, ns, "talk") end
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

-- switch Wayfarer mode on or off: scale, controller and the settings it changes
function P:Apply(on)
    if ns.Off("padscale") then ns:Print("Wayfarer mode is switched off by /et safe padscale. Turn that switch back on and /reload.") return false end
    if inCombat() then ns:Print("The game does not allow these changes during combat. Try again when it ends.") return false end
    local d = P.D()
    local cv = P.ControllerCVar()
    -- keep your camp settings only when leaving camp: taking to the road again while already on it must not overwrite
    -- them with the road settings (that left the UI scale and controller mode on after coming back)
    if on and (not d.on or not d.prev) then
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
            C_Timer.After(3, function()                     -- only runs if no reload happened
                if not d.stage then return end
                P:Stage2(d.stage == "on")
                -- this client did not reload by itself: the controller interface only switches after a reload, so offer one
                if StaticPopup_Show then StaticPopup_Show("EVERTALLY_PAD_RELOAD", on and "on" or "off") end
            end)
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

-- the game's controller interface only changes after a reload; when the game does not reload by itself, ask
StaticPopupDialogs["EVERTALLY_PAD_RELOAD"] = {
    text = "Evertally: the rest of Wayfarer is done. The game's controller interface switches %s after a reload. Reload now?",
    button1 = "Reload", button2 = "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- a key / controller binding (Esc > Options > Keybindings > AddOns > Evertally) and the global it calls
_G.BINDING_HEADER_EVERTALLY = "Evertally"
_G.BINDING_NAME_EVERTALLY_WAYFARER = "Wayfarer: open the big screen (then press A)"
function _G.Evertally_ToggleWayfarer()
    if ns.Pad and ns.db then ns.Pad:ShowBig() end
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
    P.SaveProfile()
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
    -- repaint the Wayfarer panel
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
        help = "Wayfarer mode is for playing away from your desk, for example streamed to an iPad with a controller. Taking to the road turns the game's gamepad interface on, sets the game's UI scale, resizes the gamepad bar, shrinks the Quest Compass, hides the XP / Gold bar, turns the Talk window off and loads the Edit Mode layout you pick. Each layout is a device profile: its sliders and switches are kept with it, so make one Edit Mode layout per device and pick it here. Returning to camp puts it all back. It works out of combat only. The screen size itself is handled by the Sunshine script on your PC, not by Evertally.",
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
            local big = W.Button(top, "Big buttons", 160, function() if ns.Hub and ns.Hub.frame then ns.Hub.frame:Hide() end; P:ShowBig() end)
            big:SetHeight(44); big:SetPoint("RIGHT", toggle, "LEFT", -10, 0)
            big:SetTip("Big buttons", "Opens Wayfarer with large rows for a finger or a controller: D-pad to move, A to accept, B to close.")
            toggle:SetTip("Wayfarer mode", "Switches the gamepad interface, the UI scale, the gamepad bar size, the trackers, the Talk module and the Edit Mode layout together. Out of combat only. The game reloads the interface once when the gamepad option changes.")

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
            local cb1 = chk(g, "Use the gamepad interface (Beta)", function() return D().controller end, function(v) P.Set("controller", v) end, -34)
            local cb2 = chk(g, "Change the game's UI scale", function() return D().setUI end, function(v) P.Set("setUI", v) end, -34 - ROW)
            local s1 = sld(g, "Game UI scale", 0.6, 1.15, 0.05, function() return D().uiScale end, function(v) P.Set("uiScale", v) end, -34 - ROW * 2)
            local s2 = sld(g, "Gamepad bar size", 0.6, 2.0, 0.05, function() return D().barScale end, function(v)
                P.Set("barScale", v)
                if P.IsOn() and not inCombat() then barScale(true) end
            end, -34 - ROW * 3)
            local s5 = sld(g, "Evertally windows", 1.0, 1.5, 0.05, function() return D().hubScale end, function(v)
                local d = D(); P.Set("hubScale", v)
                if d.on then ns.db.general.hubScale = v; if ns.Hub and ns.Hub.ApplyScale then ns.Hub:ApplyScale() end end
            end, -34 - ROW * 4)

            -- trackers
            local t = card(body, LW + GAP, y0, RW, CH, "On-screen trackers")
            local cb3 = chk(t, "Shrink the Quest Compass", function() return D().setCompass end, function(v) P.Set("setCompass", v) end, -34)
            local s3 = sld(t, "Compass size", 0.5, 1.8, 0.05, function() return D().compassScale end, function(v)
                local d = D(); P.Set("compassScale", v)
                if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end
            end, -34 - ROW)
            local s4 = sld(t, "Compass rows", 3, 20, 1, function() return D().compassRows end, function(v)
                local d = D(); P.Set("compassRows", v)
                if d.on and d.setCompass then setCompass(d.compassScale, d.compassRows) end
            end, -34 - ROW * 2)
            local cb4 = chk(t, "Hide the XP / Gold bar", function() return D().hidePulse end, function(v) P.Set("hidePulse", v) end, -34 - ROW * 3)
            local cb5 = chk(t, "Turn off Talk on the road (back on at camp)", function() return D().noTalk end, function(v) P.Set("noTalk", v) end, -34 - ROW * 4)

            -- layouts
            local y1 = y0 - CH - GAP
            local l = card(body, 0, y1, LW, 40 + ROW * 2, "Device profile (Edit Mode layout)")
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
            local lay = cyc(l, "On the road", layoutOptions("(don't change)"), function() return D().layout or "" end, function(v)
                P.SaveProfile()                                   -- keep the current device's sliders
                D().layout = (v ~= "" and v) or nil
                local had = P.LoadProfile()                       -- and switch to this device's
                if body.pad then body.pad.refresh(); for _, c in ipairs({ body.pad.cb1, body.pad.cb2, body.pad.cb3, body.pad.cb4, body.pad.cb5 }) do if c and c.Refresh then c:Refresh() end end end
                if P.IsOn() and not inCombat() then
                    P:ApplySizes()
                    if D().layout then goLayout(D().layout) end
                end
                ns:Print(had and ("Wayfarer profile \"" .. (D().layout or "(no layout)") .. "\" loaded.") or ("New Wayfarer profile \"" .. (D().layout or "(no layout)") .. "\": set its sliders, they are kept for this layout."))
            end, -36)
            W.Tip(lay, "Device profile", "Pick the Edit Mode layout you made for this device (iPad, Steam Deck...). Its Wayfarer settings (UI scale, bar size, Compass, windows, switches) are kept with it, so picking the layout picks the whole setup.")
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

            body.pad = { s1 = s1, s2 = s2, s3 = s3, s4 = s4, s5 = s5, cb1 = cb1, cb2 = cb2, cb3 = cb3, cb4 = cb4, cb5 = cb5, lay = lay, layOff = layOff, paint = paint }
            body.pad.refresh = function()
                s1.Refresh(s1); s2.Refresh(s2); s3.Refresh(s3); s4.Refresh(s4); s5.Refresh(s5)
            end
            paint()
        end,
        refresh = function(body)
            local p = body.pad
            if p then
                p.s1.Refresh(p.s1); p.s2.Refresh(p.s2); p.s3.Refresh(p.s3); p.s4.Refresh(p.s4); p.s5.Refresh(p.s5)
                p.cb1:Refresh(); p.cb2:Refresh(); p.cb3:Refresh(); p.cb4:Refresh(); if p.cb5 then p.cb5:Refresh() end; p.lay:Refresh(); p.layOff:Refresh()
            end
            paint()
        end,
    }
end

---------------------------------------------------------------------
-- The big screen: Wayfarer with large rows that work by finger or controller.
-- D-pad or left stick moves the gold frame, left and right change a value, A accepts, B closes.
-- It can also ask "take to the road?" when the screen size changes, which is what a stream to a tablet or TV does.
---------------------------------------------------------------------
local CW, ROWH, GAPY = 620, 58, 8
local couch

local KEYS = {
    PADDUP = "up", PADLSTICKUP = "up", PADDDOWN = "down", PADLSTICKDOWN = "down",
    PADDLEFT = "left", PADLSTICKLEFT = "left", PADDRIGHT = "right", PADLSTICKRIGHT = "right",
    PAD1 = "accept", PAD2 = "back",
}

-- the controller only reaches the game while GamePadEnable is on: switch it on while this screen is up, then put it back
local function padListen(on)
    local cv = P.ControllerCVar()
    if not cv or ns.Off("padscale") then return end
    if on then
        if GetCVar(cv) == "0" and not ns.PadBarActive() and pcall(SetCVar, cv, "1") then couch.restore = cv end
    elseif couch.restore then
        pcall(SetCVar, couch.restore, "0")
        couch.restore = nil
    end
end

local function clamp(v, lo, hi, step)
    v = math.floor(v / step + 0.5) * step
    return math.max(lo, math.min(hi, v))
end

-- a slider row for the Wayfarer panel
local function slider(label, key, lo, hi, apply)
    return {
        text = function() return label end,
        value = function() return ("%.2f"):format(P.D()[key]) end,
        step = function(dir)
            P.Set(key, clamp(P.D()[key] + dir * 0.05, lo, hi, 0.05))
            if P.IsOn() and not inCombat() and apply then apply() end
        end,
    }
end

-- move to the next or previous Wayfarer profile
local function profileStep(dir)
    local d = P.D()
    local names = { "" }
    for _, n in ipairs((P.Layouts())) do names[#names + 1] = n end
    local at = 1
    for i, n in ipairs(names) do if n == (d.layout or "") then at = i end end
    local v = names[(at - 1 + dir) % #names + 1]
    P.SaveProfile()
    d.layout = (v ~= "" and v) or nil
    P.LoadProfile()
    if P.IsOn() and not inCombat() then
        P:ApplySizes()
        if d.layout then goLayout(d.layout) end
    end
end

local function screenKey()
    if not GetPhysicalScreenSize then return nil end
    local w, h = GetPhysicalScreenSize()
    if not w or not h or w <= 0 then return nil end
    return ("%dx%d"):format(math.floor(w + 0.5), math.floor(h + 0.5))
end

local function close() if couch then couch:Hide() end end

-- accept the Wayfarer settings
local function accept()
    local on = P.IsOn()
    close()                      -- puts the controller setting back before the switch reads it
    if not on then       -- remember which screen is the road one, and which one you came from (your desk)
        local d = P.D()
        d.roadScreen = screenKey()
        if d.prevScreen and d.prevScreen ~= d.roadScreen then d.deskScreen = d.prevScreen end
    end
    P:Toggle()
end

local ROWS = {
    full = {
        { big = true, text = function() return P.IsOn() and "Return to camp" or "Take to the road" end, click = accept },
        { text = function() return "Device profile" end, value = function() return P.D().layout or "(don't change)" end, step = profileStep },
        slider("Game UI scale", "uiScale", 0.6, 1.15, function() P:ApplySizes() end),
        slider("Gamepad bar size", "barScale", 0.6, 2.0, function() barScale(true) end),
        slider("Quest Compass size", "compassScale", 0.5, 1.8, function() local d = P.D(); if d.setCompass then setCompass(d.compassScale, d.compassRows) end end),
        slider("Evertally window size", "hubScale", 1.0, 1.5, function() ns.db.general.hubScale = P.D().hubScale; if ns.Hub and ns.Hub.ApplyScale then ns.Hub:ApplyScale() end end),
        { text = function() return "Ask me when the screen size changes" end, value = function() return P.D().ask and "On" or "Off" end,
          step = function() local d = P.D(); d.ask = not d.ask end },
        { text = function() return "Open the Evertally menu" end, click = function() close(); if ns.Hub then ns.Hub:Open(ns.Hub.current or "home") end end },
        { text = function() return "Control on-screen panels" end, click = function() close(); if ns.Nav then ns.Nav.ControlScreen() end end },
        { text = function() return "Close" end, click = close },
    },
    ask = {
        { big = true, text = function() return P.IsOn() and "A   Yes, return to camp" or "A   Yes, take to the road" end, click = accept },
        { big = true, plain = true, text = function() return "B   Not now" end, click = close },
    },
}

-- repaint the couch menu
local function paintCouch()
    local rows = ROWS[couch.mode]
    for i, b in ipairs(couch.rows) do
        local r = rows[i]
        if r then
            local focus = (i == couch.focus)
            b.label:SetText(r.text())
            b.value:SetText(r.value and r.value() or "")
            for _, e in ipairs(b.edges) do e:SetShown(focus) end
            if r.big and not r.plain then b.bg:SetColorTexture(0.52, 0.10, 0.08, 1)
            elseif focus then b.bg:SetColorTexture(0.26, 0.22, 0.14, 1)
            else b.bg:SetColorTexture(0.14, 0.13, 0.17, 1) end
        end
    end
    if couch.mode == "ask" then
        couch.title:SetText(P.IsOn() and "Back at your desk?" or "Playing on another screen?")
        couch.hint:SetText("Press A or B on the controller, or tap.")
    else
        couch.title:SetText(P.IsOn() and "Wayfarer mode is ON" or "Wayfarer mode is OFF")
        couch.hint:SetText("D-pad: move    Left / right: change    A: accept    B: close    or tap")
    end
end

-- run a couch menu action
local function press(action)
    local rows = ROWS[couch.mode]
    local r = rows[couch.focus]
    if action == "up" then couch.focus = (couch.focus - 2) % #rows + 1
    elseif action == "down" then couch.focus = couch.focus % #rows + 1
    elseif action == "back" then
        if couch.mode == "ask" then rows[2].click() else close() end
        return
    elseif action == "accept" then
        if r.click then r.click() return end
        r.step(1)
    elseif (action == "left" or action == "right") then
        if r.step then r.step(action == "right" and 1 or -1)
        elseif couch.mode == "ask" then return end
    end
    paintCouch()
end

local function smallButton(parent, text, x, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(62, ROWH - 10)
    b:SetPoint("RIGHT", parent, "RIGHT", x, 0)
    local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(b); bg:SetColorTexture(0.30, 0.25, 0.14, 1)
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); t:SetPoint("CENTER", b, "CENTER", 0, 1); t:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function build()
    local f = CreateFrame("Frame", "EvertallyCouch", UIParent)
    couch = f
    f:Hide()
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:EnableMouse(true)
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -2); edge:SetAllPoints(f); edge:SetColorTexture(0.42, 0.33, 0.16, 1)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3); bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3); bg:SetColorTexture(0.07, 0.06, 0.09, 0.98)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); f.title:SetPoint("TOP", f, "TOP", 0, -20)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); f.hint:SetPoint("BOTTOM", f, "BOTTOM", 0, 16)
    f.rows = {}
    for i = 1, #ROWS.full do
        local b = CreateFrame("Button", nil, f)
        b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(b)
        b.edges = {}
        for k, s in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 4 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 4 }, { "TOPLEFT", "BOTTOMLEFT", 4 }, { "TOPRIGHT", "BOTTOMRIGHT", 4 } }) do
            local e = b:CreateTexture(nil, "OVERLAY")
            e:SetPoint(s[1], b, s[1], 0, 0); e:SetPoint(s[2], b, s[2], 0, 0)
            if s[3] then e:SetWidth(s[3]) else e:SetHeight(s[4]) end
            e:SetColorTexture(1, 0.82, 0.2, 1)
            b.edges[k] = e
        end
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        b.minus = smallButton(b, "<", -214, function() f.focus = i; press("left") end)
        b.plus = smallButton(b, ">", -8, function() f.focus = i; press("right") end)
        b:SetScript("OnEnter", function() f.focus = i; paintCouch() end)
        b:SetScript("OnClick", function() f.focus = i; press("accept") end)
        f.rows[i] = b
    end
    f:SetScript("OnGamePadButtonDown", function(self, button)
        local action = KEYS[button]
        if self.SetPropagateKeyboardInput and not inCombat() then self:SetPropagateKeyboardInput(not action) end
        if action then press(action) end
    end)
    f:SetScript("OnKeyDown", function(self, key)
        if key:find("^PAD") then return end
        local esc = key == "ESCAPE"
        if self.SetPropagateKeyboardInput and not inCombat() then self:SetPropagateKeyboardInput(not esc) end
        if esc then self:Hide() end
    end)
    f:SetScript("OnHide", function(self)
        if self.EnableGamePadButton then self:EnableGamePadButton(false) end
        self:EnableKeyboard(false)
        padListen(false)
    end)
    -- the game does not let an addon swallow or pass on buttons during combat, so get out of the way
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:SetScript("OnEvent", function(self) self:Hide() end)
end

function P:ShowBig(mode)
    if inCombat() then ns:Print("Wayfarer can only be changed out of combat.") return false end
    if not couch then build() end
    if couch:IsShown() then couch:Hide() end
    couch.mode, couch.focus = mode or "full", 1
    local rows = ROWS[couch.mode]
    local y = -62
    for i, b in ipairs(couch.rows) do
        local r = rows[i]
        b:SetShown(r ~= nil)
        if r then
            local h = r.big and (ROWH + 22) or ROWH
            b:SetSize(CW - 40, h)
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", couch, "TOPLEFT", 20, y)
            b.label:ClearAllPoints(); b.value:ClearAllPoints()
            if r.step then
                b.label:SetPoint("LEFT", b, "LEFT", 18, 0)
                b.value:SetPoint("CENTER", b, "RIGHT", -142, 0)
                b.value:SetWidth(138); b.value:SetHeight(20)
            else
                b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
            end
            b.minus:SetShown(r.step ~= nil); b.plus:SetShown(r.step ~= nil)
            y = y - h - GAPY
        end
    end
    local height = -y + 46
    couch:SetSize(CW, height)
    -- as big as is comfortable: up to 1.5 times, never taller or wider than 92% of the screen
    local sh, sw = UIParent:GetHeight() or 768, UIParent:GetWidth() or 1366
    couch:SetScale(math.min(1.5, sh * 0.92 / height, sw * 0.92 / CW))
    padListen(true)
    couch:EnableKeyboard(true)
    if couch.EnableGamePadButton and not (ns.GameNavActive and ns.GameNavActive()) then couch:EnableGamePadButton(true) end
    couch:Show()
    paintCouch()
    return true
end

function P.Big() return couch end

-- Ask when the screen changes size (streaming to a tablet or TV switches the resolution). It only asks: nothing changes without A or a tap.
local pendingAsk
-- after a resolution change, ask whether the screen looks right
local function checkScreen()
    pendingAsk = nil
    if not ns.db or ns.Off("padscale") or inCombat() then return end
    local d = P.D()
    local key = screenKey()
    if not key or key == d.lastScreen then return end      -- kept across reloads, so switching modes does not ask again
    d.prevScreen, d.lastScreen = d.lastScreen, key
    if d.stage then return end
    local on = P.IsOn()
    if not d.deskScreen and not on then d.deskScreen = key return end      -- the first screen seen at camp is your desk
    if not d.ask then return end
    if couch and couch:IsShown() then couch:Hide() end
    if not on and key ~= d.deskScreen then P:ShowBig("ask")
    elseif on and key == d.deskScreen and key ~= d.roadScreen then P:ShowBig("ask") end
end

local screenWatch = CreateFrame("Frame")
screenWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
screenWatch:RegisterEvent("DISPLAY_SIZE_CHANGED")
screenWatch:SetScript("OnEvent", function()
    if pendingAsk or not (C_Timer and C_Timer.After) then return end
    pendingAsk = true
    C_Timer.After(4, checkScreen)          -- let the new resolution settle, and the loading screen finish
end)

---------------------------------------------------------------------
-- Controller and keyboard navigation for every Evertally screen while Wayfarer mode is on.
-- One gold frame moves over whatever can be clicked. Controller: D-pad / left stick move, A select, X right-click (more),
-- Y move or resize the panel, B close, LB/RB previous / next page, triggers or right stick scroll.
-- Keyboard: arrows, Enter or Space, Backspace for more, M to move, Escape to close, Tab / Shift+Tab, Page Up / Down.
---------------------------------------------------------------------
local Nav = {}
ns.Nav = Nav

-- screens that open because you asked for them: they take the controller while they are up, the first one listed wins
local WINDOWS = {
    "EvertallyKeys", "StaticPopup", "EvertallyMenu", "EvertallyArtPreview", "EvertallyHandyShare", "EvertallyHandyEdit", "EvertallyDebug",
    "EvertallyDebugPanel", "questCard", "EvertallyPartySync", "EvertallyMixer", "EvertallyTalkFrame", "EvertallyPricesWindow",
    "EvertallyConfig", "EvertallyZones", "EvertallyHandy", "EvertallyHub", "ledgerPanel", "EvertallyRecap", "EvertallyMail",
}
-- panels that sit on screen while you play: they only take the controller after you ask ("Control on-screen panels")
local HUD = {
    "EvertallyNextUp", "EvertallyPulse", "EvertallyPulsePanel", "EvertallyMeter", "EvertallyRollButton", "EvertallyMinimapButton",
    "EvertallyNpcSheet", "EvertallyScanToast",
}

local released = {}        -- frames you backed out of with B that cannot be closed
local state = { on = false, hud = false, move = false, target = nil, focus = nil, hudIndex = 1 }
local driver, hl, bar, keys

-- a game window by name
local function get(name)
    if name == "StaticPopup" then
        for i = 1, 4 do
            local p = _G["StaticPopup" .. i]
            if p and p:IsShown() and p.which and tostring(p.which):find("EVERTALLY") then return p end
        end
        return nil
    end
    if name == "questCard" then return ns.navQuestCard end
    if name == "ledgerPanel" then local a = ns.modules and ns.modules.auction; return a and a.panel end
    return _G[name]
end

local function visible(f) return f and f.IsVisible and f:IsVisible() end

local function windowNow()
    for _, n in ipairs(WINDOWS) do
        local f = get(n)
        if visible(f) then
            if not released[f] then return f end
        elseif f then released[f] = nil end
    end
end

local function hudList()
    local out = {}
    local function add(f) if visible(f) then out[#out + 1] = f end end
    for _, n in ipairs(HUD) do add(_G[n]) end
    for _, w in pairs(ns.windows or {}) do add(w.frame) end
    for f in pairs(ns.navHud or {}) do add(f) end
    return out
end

---------------------------------------------------------------------
-- what can be selected
---------------------------------------------------------------------
local function script(o, name)
    if o.HasScript and not o:HasScript(name) then return nil end
    return o.GetScript and o:GetScript(name)
end

local function kindOf(o) return o.GetObjectType and o:GetObjectType() end

-- whether controller navigation can press this button
local function usable(o)
    if o.IsProtected and o:IsProtected() then return false end          -- the game does not let an addon press these
    local k = kindOf(o)
    if k == "Slider" or k == "EditBox" then return true end
    if k == "Button" or k == "CheckButton" then
        if o.IsEnabled and not o:IsEnabled() then return false end
        if o.IsMouseEnabled and not o:IsMouseEnabled() then return false end
        if script(o, "OnClick") then return true end
        return script(o, "OnEnter") ~= nil and script(o, "OnMouseDown") == nil        -- a hover-only explanation
    end
    return script(o, "OnMouseUp") ~= nil and o.IsMouseEnabled ~= nil and o:IsMouseEnabled() and script(o, "OnDragStart") == nil
end

-- screen rectangle of a frame, in real pixels
local function rect(o)
    local l, b, w, h = o:GetLeft(), o:GetBottom(), o:GetWidth(), o:GetHeight()
    if not (l and b and w and h) then return nil end
    local s = o:GetEffectiveScale() or 1
    return l * s, b * s, w * s, h * s
end

-- every button controller navigation can reach in a window
local function collect(root)
    local out = {}
    -- walk a frame's children, depth first
    local function walk(f, depth)
        if depth > 12 or not f.GetChildren then return end
        for _, c in ipairs({ f:GetChildren() }) do
            if c:IsShown() and not (c.IsForbidden and c:IsForbidden()) then
                if usable(c) then
                    local l, b, w, h = rect(c)
                    if l and w > 8 and h > 6 then out[#out + 1] = { o = c, x = l + w / 2, y = b + h / 2, w = w, h = h } end
                end
                walk(c, depth + 1)
            end
        end
    end
    walk(root, 1)
    if usable(root) then
        local l, b, w, h = rect(root)
        if l then out[#out + 1] = { o = root, x = l + w / 2, y = b + h / 2, w = w, h = h, root = true } end
    end
    table.sort(out, function(a, c) if math.abs(a.y - c.y) > 4 then return a.y > c.y end return a.x < c.x end)
    return out
end
Nav.Collect = collect
function Nav.State() return state end

-- the next item in a direction: nearest along that direction, strongly preferring the same row or column
local function nextIn(list, from, dir)
    local best, bestScore
    local fl, fb, fw, fh = rect(from)
    if not fl then return nil end
    local fx, fy = fl + fw / 2, fb + fh / 2
    for _, e in ipairs(list) do
        if e.o ~= from then
            local dx, dy = e.x - fx, e.y - fy
            local along, across, overlap
            if dir == "up" or dir == "down" then
                along = dir == "up" and dy or -dy
                overlap = math.min(fl + fw, e.x + e.w / 2) - math.max(fl, e.x - e.w / 2)
                across = math.abs(dx)
            else
                along = dir == "right" and dx or -dx
                overlap = math.min(fb + fh, e.y + e.h / 2) - math.max(fb, e.y - e.h / 2)
                across = math.abs(dy)
            end
            if along > 2 then
                local score = along + (overlap > 0 and across * 0.3 or across * 3 + 400)
                if not bestScore or score < bestScore then best, bestScore = e.o, score end
            end
        end
    end
    return best
end

local function ancestor(o, test)
    local p = o
    for _ = 1, 8 do
        if not p then return nil end
        if test(p) then return p end
        p = p.GetParent and p:GetParent()
    end
end

-- scroll a settings page so the selected widget is in view
local function reveal(o)
    local sf = ancestor(o, function(p) return kindOf(p) == "ScrollFrame" end)
    if not sf then return end
    local top, bottom = sf:GetTop(), sf:GetBottom()
    local t, b = o:GetTop(), o:GetBottom()
    if not (top and bottom and t and b) then return end
    local cur, want = sf:GetVerticalScroll() or 0, nil
    if t > top then want = cur - (t - top) - 8 elseif b < bottom then want = cur + (bottom - b) + 8 end
    if not want then return end
    want = math.max(0, math.min(want, (sf.GetVerticalScrollRange and sf:GetVerticalScrollRange()) or want))
    sf:SetVerticalScroll(want)
    local wheel = script(sf, "OnMouseWheel")
    if wheel then pcall(wheel, sf, 0) end          -- lets the page redraw its scroll bar
end

---------------------------------------------------------------------
-- highlight and hint bar
---------------------------------------------------------------------
local function setFocus(o)
    local old = state.focus
    if old == o then return end
    if old then local leave = script(old, "OnLeave"); if leave then pcall(leave, old) end end
    state.focus = o
    hl:ClearAllPoints()
    if not o then hl:Hide() return end
    reveal(o)
    hl:SetPoint("TOPLEFT", o, "TOPLEFT", -3, 3)
    hl:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT", 3, -3)
    hl:Show()
    local enter = script(o, "OnEnter")
    if enter then pcall(enter, o) end
end

local function hint()
    if state.move then return "MOVE PANEL   D-pad: move   LB / RB: smaller / bigger   A or B: done" end
    local t = "A: select   X: more   B: " .. (state.hud and "back to the game" or "close") .. "   Y: move panel   triggers: scroll"
    if state.hud and #hudList() > 1 then t = t .. "   LB / RB: next panel" elseif state.target == _G.EvertallyHub then t = t .. "   LB / RB: page" end
    return t
end

---------------------------------------------------------------------
-- actions
---------------------------------------------------------------------
local function press(o, button)
    local k = kindOf(o)
    if k == "EditBox" then Nav.Keyboard(o) return end
    if k == "Slider" then return end
    if button == "RightButton" then
        -- only where a real right-click does something: the control itself, else the panel around it
        if o.evRight then local f = script(o, "OnClick"); if f then pcall(f, o, "RightButton", false) end return end
        local p = o
        while p and p ~= UIParent do
            local up = script(p, "OnMouseUp")
            if up then pcall(up, p, "RightButton", true) return end
            if p == state.target then return end
            p = p.GetParent and p:GetParent()
        end
        return
    end
    if (k == "Button" or k == "CheckButton") and script(o, "OnClick") then o:Click("LeftButton") return end
    local down, up = script(o, "OnMouseDown"), script(o, "OnMouseUp")
    if down then pcall(down, o, button) end
    if up then pcall(up, o, button, true) end
end

local function slide(o, dir)
    local lo, hi = o:GetMinMaxValues()
    local step = o.GetValueStep and o:GetValueStep() or 0
    if not step or step <= 0 then step = (hi - lo) / 20 end
    o:SetValue(math.max(lo, math.min(hi, o:GetValue() + dir * step)))
end

-- a list that only builds the rows on screen: moving past its first or last row scrolls it
local function listStep(o, dir)
    if dir ~= "up" and dir ~= "down" then return false end
    local p = o.GetParent and o:GetParent()
    if not (p and p.items and p.rows and p.Redraw and p.offset) then return false end
    local i
    for n, row in ipairs(p.rows) do if row == o then i = n end end
    if not i then return false end
    if dir == "down" and i >= p.visible and p.offset + p.visible < #p.items then p.offset = p.offset + 1
    elseif dir == "up" and i == 1 and p.offset > 0 then p.offset = p.offset - 1
    else return false end
    p:Redraw()
    local enter = script(o, "OnEnter")
    if enter then pcall(enter, o) end
    return true
end

-- scroll the window being controlled
local function scroll(delta)
    local function try(f) local w = f and script(f, "OnMouseWheel"); if w then pcall(w, f, delta) return true end end
    local from = state.focus and ancestor(state.focus, function(p) return script(p, "OnMouseWheel") ~= nil end)
    if try(from) then return end
    -- find a frame that scrolls
    local function find(f, depth)
        if depth > 12 or not f.GetChildren then return end
        for _, c in ipairs({ f:GetChildren() }) do
            if c:IsShown() then
                if script(c, "OnMouseWheel") and kindOf(c) ~= "Slider" then return c end
                local r = find(c, depth + 1)
                if r then return r end
            end
        end
    end
    if state.target then try(script(state.target, "OnMouseWheel") and state.target or find(state.target, 1)) end
end

local function savePosition(f)
    local stop = script(f, "OnDragStop")
    if stop then pcall(stop, f) return end
    if f == _G.EvertallyNextUp and ns.NextUp and ns.NextUp.db then
        local p, _, rp, x, y = f:GetPoint(1)
        if p then ns.NextUp.db.pos = { p, rp, x, y } end
    end
end

local function moveBy(dx, dy)
    local f = state.target
    local p, rel, rp, x, y = f:GetPoint(1)
    if not p then return end
    f:ClearAllPoints()
    f:SetPoint(p, rel or UIParent, rp, (x or 0) + dx, (y or 0) + dy)
    savePosition(f)
end

-- resize the window being controlled
local function resize(dir)
    local f = state.target
    for _, w in pairs(ns.windows or {}) do
        if w.frame == f and w.data then
            w.data.width = math.max(120, math.min(600, (w.data.width or f:GetWidth()) + dir * 10))
            w:Rebuild()
            return
        end
    end
    if f == _G.EvertallyPulse and ns.db.pulse and ns.Pulse and ns.Pulse.Layout then
        ns.db.pulse.w = math.max(200, math.min(900, math.floor(f:GetWidth()) + dir * 20))
        f:SetSize(ns.db.pulse.w, f:GetHeight())
        ns.Pulse:Layout()
        return
    end
    if f == _G.EvertallyNextUp and ns.NextUp and ns.NextUp.db then
        local s = math.max(0.5, math.min(1.8, (ns.NextUp.db.scale or 1) + dir * 0.05))
        ns.NextUp.db.scale = s; f:SetScale(s); savePosition(f)
        return
    end
    f:SetScale(math.max(0.6, math.min(1.6, (f:GetScale() or 1) + dir * 0.05)))
end

local function movable(f) return f and f.IsMovable and f:IsMovable() and not (f.IsProtected and f:IsProtected()) end

-- close the window being controlled
local function close()
    local f = state.target
    if not f then return end
    if state.hud then state.hud = false
    elseif f == _G.EvertallyMenu and ns.Menu then ns.Menu:Close()
    elseif f.which then f:Hide()
    elseif f.GetName and f:GetName() then f:Hide()
    elseif f == ns.navQuestCard then f:Hide()
    else released[f] = true end           -- the panel inside the auction window: give the controller back
end

local function hubPage(dir)
    local H = ns.Hub
    if not (H and H.order) then return false end
    local at = 1
    for i, id in ipairs(H.order) do if id == H.current then at = i end end
    H:Open(H.order[(at - 1 + dir) % #H.order + 1])
    return true
end

local update
-- one controller action on the window being controlled
local function act(a)
    local f = state.target
    if not f then return end
    if state.move then
        if a == "up" then moveBy(0, 16) elseif a == "down" then moveBy(0, -16)
        elseif a == "left" then moveBy(-16, 0) elseif a == "right" then moveBy(16, 0)
        elseif a == "prev" then resize(-1) elseif a == "next" then resize(1)
        elseif a == "accept" or a == "back" or a == "move" then state.move = false end
        update()
        return
    end
    local o = state.focus
    if a == "up" or a == "down" or a == "left" or a == "right" then
        if o and kindOf(o) == "Slider" and (a == "left" or a == "right") then slide(o, a == "right" and 1 or -1)
        elseif o and listStep(o, a) then -- the list scrolled under the frame
        else
            local n = o and nextIn(collect(f), o, a)
            if n then setFocus(n) end
        end
    elseif a == "accept" then if o then press(o, "LeftButton") end
    elseif a == "more" then press(o or f, "RightButton")
    elseif a == "back" then close()
    elseif a == "move" then if movable(f) then state.move = true end
    elseif a == "scrollup" then scroll(1)
    elseif a == "scrolldown" then scroll(-1)
    elseif a == "prev" or a == "next" then
        local dir = a == "next" and 1 or -1
        if state.hud then
            local list = hudList()
            state.hudIndex = (state.hudIndex - 1 + dir) % math.max(1, #list) + 1
        elseif f == _G.EvertallyHub then hubPage(dir)
        elseif o then
            local list = collect(f)
            for i, e in ipairs(list) do if e.o == o then setFocus(list[(i - 1 + dir) % #list + 1].o) break end end
        end
    end
    update()
end
Nav.Act = act

---------------------------------------------------------------------
-- on-screen keyboard, for search boxes and notes
---------------------------------------------------------------------
Nav.NextIn = function(a, b, c) return nextIn(a, b, c) end
local ROWS_OF_KEYS = { "1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.-" }
-- the on-screen keyboard for typing in a text box with a controller
function Nav.Keyboard(box)
    if not keys then
        local f = CreateFrame("Frame", "EvertallyKeys", UIParent)
        keys = f
        f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetFrameLevel(950)
        f:SetSize(10 * 52 + 24, 5 * 50 + 70)
        f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 90)
        f:EnableMouse(true)
        local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(f); bg:SetColorTexture(0.07, 0.06, 0.09, 0.98)
        f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        f.text:SetPoint("TOP", f, "TOP", 0, -14)
        local function type_(s)
            f.value = s
            f.text:SetText(s .. "|cffffd24a_|r")
            f.box:SetText(s)
            local changed = script(f.box, "OnTextChanged")
            if changed then pcall(changed, f.box, true) end
        end
        f.type = type_
        local function key(label, x, y, w, fn)
            local b = CreateFrame("Button", nil, f)
            b:SetSize(w, 46); b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
            local t = b:CreateTexture(nil, "BACKGROUND"); t:SetAllPoints(b); t:SetColorTexture(0.2, 0.18, 0.14, 1)
            local s = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); s:SetPoint("CENTER"); s:SetText(label)
            b:SetScript("OnClick", fn)
        end
        for r, row in ipairs(ROWS_OF_KEYS) do
            for i = 1, #row do
                local ch = row:sub(i, i)
                key(ch, 12 + (i - 1) * 52, -44 - (r - 1) * 50, 48, function() type_(f.value .. ch) end)
            end
        end
        local y = -44 - 4 * 50
        key("Space", 12, y, 152, function() type_(f.value .. " ") end)
        key("Delete", 168, y, 100, function() type_((f.value:gsub("[%z\1-\127\194-\244][\128-\191]*$", ""))) end)
        key("Clear", 272, y, 100, function() type_("") end)
        key("Done", 376, y, 154, function()
            local enter = script(f.box, "OnEnterPressed")
            if enter then pcall(enter, f.box) end
            f:Hide()
        end)
    end
    keys.box, keys.value = box, box:GetText() or ""
    keys.text:SetText(keys.value .. "|cffffd24a_|r")
    keys:Show()
    update()
end

---------------------------------------------------------------------
-- taking and giving back the controller and keyboard
---------------------------------------------------------------------
local PAD = {
    PADDUP = "up", PADLSTICKUP = "up", PADDDOWN = "down", PADLSTICKDOWN = "down", PADDLEFT = "left", PADLSTICKLEFT = "left",
    PADDRIGHT = "right", PADLSTICKRIGHT = "right", PAD1 = "accept", PAD2 = "back", PAD3 = "more", PAD4 = "move",
    PADLSHOULDER = "prev", PADRSHOULDER = "next", PADLTRIGGER = "scrollup", PADRTRIGGER = "scrolldown",
    PADRSTICKUP = "scrollup", PADRSTICKDOWN = "scrolldown",
}
local KEY = {
    UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "accept", SPACE = "accept", ESCAPE = "back",
    BACKSPACE = "more", M = "move", PAGEUP = "scrollup", PAGEDOWN = "scrolldown", TAB = "next",
}

-- start or stop listening to controller buttons
local function listen(on)
    if state.on == on then return end
    state.on = on
    local f = driver
    if on then
        local cv = P.ControllerCVar()
        if cv and GetCVar(cv) == "0" and not ns.Off("padscale") and not ns.PadBarActive() and pcall(SetCVar, cv, "1") then state.restore = cv end
        f:EnableKeyboard(true)
        if f.EnableGamePadButton then f:EnableGamePadButton(true) end
    else
        f:EnableKeyboard(false)
        if f.EnableGamePadButton then f:EnableGamePadButton(false) end
        if state.restore and not ns.PadBarActive() then pcall(SetCVar, state.restore, "0") end
        state.restore = nil
    end
end

local function idle()
    setFocus(nil)
    state.target, state.move = nil, false
    bar:Hide()
    listen(false)
end

-- follow the open windows and keep the controller focus on the right one
update = function()
    if not driver then return end
    -- the game's own controller navigation is running: leave the controller to it (it reaches Evertally's windows too)
    if ns.GameNavActive and ns.GameNavActive() then return idle() end
    if inCombat() or not P.IsOn() or (couch and couch:IsShown()) then
        if inCombat() then state.hud = false end
        return idle()
    end
    if keys and keys:IsShown() and not visible(keys.box) then keys:Hide() end
    local f = windowNow()
    if f then state.hud = false
    elseif state.hud then
        local list = hudList()
        if #list == 0 then state.hud = false else
            if state.hudIndex > #list then state.hudIndex = 1 end
            f = list[state.hudIndex]
        end
    end
    if not f then return idle() end
    if f ~= state.target then setFocus(nil); state.target, state.move = f, false end
    listen(true)
    local o = state.focus
    if not (o and visible(o) and usable(o)) then
        local list = collect(f)
        -- start on the first thing that is not a small title-bar button
        local pick
        for _, e in ipairs(list) do if not e.root and e.w > 40 then pick = e.o break end end
        state.focus = nil
        setFocus(pick or (list[1] and list[1].o))
    end
    if state.move then bar.text:SetText(hint()); hl:SetPoint("TOPLEFT", f, "TOPLEFT", -3, 3) else bar.text:SetText(hint()) end
    bar:SetWidth(math.max(200, bar.text:GetStringWidth() + 28))
    bar:Show()
end
Nav.Update = update

-- give the controller back to the game for this panel (B does the same); it takes it again next time the panel opens
function Nav.Release(f)
    if not f then return end
    released[f] = true
    if update then pcall(update) end
end

function Nav.ControlScreen()
    if inCombat() then ns:Print("Not during combat.") return end
    if not P.IsOn() then ns:Print("Controller navigation works in Wayfarer mode. Take to the road first.") return end
    state.hud, state.hudIndex = true, 1
    if #hudList() == 0 then state.hud = false; ns:Print("No Evertally panels are on screen to control.") return end
    update()
end

local function onInput(self, a, raw)
    if self.SetPropagateKeyboardInput and not inCombat() then self:SetPropagateKeyboardInput(not a) end
    if a then act(a) end
end

do
    driver = CreateFrame("Frame", "EvertallyNav", UIParent)
    driver:SetFrameStrata("TOOLTIP")
    driver:SetSize(1, 1)
    driver:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    driver:SetScript("OnGamePadButtonDown", function(self, b)
        if ns.navTest then ns:Print("Button received: " .. tostring(b)) end
        onInput(self, PAD[b])
    end)
    driver:SetScript("OnKeyDown", function(self, k)
        if k:find("^PAD") then return end
        local a = KEY[k]
        if k == "TAB" and IsShiftKeyDown and IsShiftKeyDown() then a = "prev" end
        onInput(self, a)
    end)
    driver:EnableKeyboard(false)
    if driver.EnableGamePadButton then driver:EnableGamePadButton(false) end

    hl = CreateFrame("Frame", nil, UIParent)
    hl:SetFrameStrata("TOOLTIP")
    hl:Hide()
    for _, s in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 3 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 3 }, { "TOPLEFT", "BOTTOMLEFT", 3 }, { "TOPRIGHT", "BOTTOMRIGHT", 3 } }) do
        local e = hl:CreateTexture(nil, "OVERLAY")
        e:SetPoint(s[1], hl, s[1], 0, 0); e:SetPoint(s[2], hl, s[2], 0, 0)
        if s[3] then e:SetWidth(s[3]) else e:SetHeight(s[4]) end
        e:SetColorTexture(1, 0.82, 0.2, 1)
    end

    bar = CreateFrame("Frame", nil, UIParent)
    bar:SetFrameStrata("TOOLTIP")
    bar:SetSize(600, 26)
    bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 6)
    local bg = bar:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(bar); bg:SetColorTexture(0.05, 0.04, 0.07, 0.94)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bar.text:SetPoint("CENTER")
    bar:Hide()

    -- windows open and close in many places, so look a few times a second instead of hooking each one
    local watch = CreateFrame("Frame")
    local t = 0
    watch:SetScript("OnUpdate", function(_, dt)
        t = t + (dt or 0)
        if t < 0.15 then return end
        t = 0
        update()
    end)
    watch:RegisterEvent("PLAYER_REGEN_DISABLED")      -- fires just before combat locks input changes
    watch:SetScript("OnEvent", function() state.hud = false; setFocus(nil); state.target = nil; bar:Hide(); listen(false) end)
    Nav.watch = watch
end

_G.BINDING_NAME_EVERTALLY_PANELS = "Wayfarer: control on-screen panels"
function _G.Evertally_ControlPanels()
    if ns.db then ns.Nav.ControlScreen() end
end
