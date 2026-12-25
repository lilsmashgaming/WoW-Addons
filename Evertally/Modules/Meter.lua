-- Meter: a damage and healing meter built on the game's own damage meter data (C_DamageMeter).
-- This client does not let addons read the combat log, so every number here comes from the game's meter plus the one thing an
-- addon can still see, your own spell casts. Click a name to see that player's spells, click a spell for its detail.
-- In combat the game hides some amounts from addons ("secret values"); those are passed straight to the bars and never compared.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local floor, max, min = math.floor, math.max, math.min

local Mt = {}
ns.Meter = Mt

local issecret = _G.issecretvalue or function() return false end
local C = function() return _G.C_DamageMeter end

-- what can be shown, in menu order: label, Enum.DamageMeterType key, "per second" partner, unit word
local VIEWS = {
    { key = "DamageDone", label = "Damage done", icon = "skull" },
    { key = "Dps", label = "Damage per second", icon = "skull" },
    { key = "HealingDone", label = "Healing done", icon = "star" },
    { key = "Hps", label = "Healing per second", icon = "star" },
    { key = "DamageTaken", label = "Damage taken", icon = "skull" },
    { key = "AvoidableDamageTaken", label = "Avoidable damage taken", icon = "skull" },
    { key = "EnemyDamageTaken", label = "Damage taken by enemies", icon = "skull" },
    { key = "Absorbs", label = "Absorbs", icon = "star" },
    { key = "Interrupts", label = "Interrupts", icon = "star" },
    { key = "Dispels", label = "Dispels", icon = "star" },
    { key = "Deaths", label = "Deaths", icon = "skull" },
}
local ROWS, ROW_H, WIDTH = 14, 22, 440
local SPELL_ROWS = 11

Mt.state = { view = 1, segment = "current", unit = nil, spell = nil }   -- unit = {guid,name,class}; spell = spellID

---------------------------------------------------------------------
-- Casts: the one per-spell number an addon can still count itself (your own spells only)
---------------------------------------------------------------------
Mt.casts = { cur = {}, all = {} }
local ev = CreateFrame("Frame")
if not (ev.RegisterUnitEvent and pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")) then ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED") end   -- your own casts only
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("DAMAGE_METER_RESET")
ev:RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED")
ev:RegisterEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED")
local dirty = false
ev:SetScript("OnEvent", function(_, e, unit, _, spellID)
    if e == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" and type(spellID) == "number" and not issecret(spellID) then
            Mt.casts.cur[spellID] = (Mt.casts.cur[spellID] or 0) + 1
            Mt.casts.all[spellID] = (Mt.casts.all[spellID] or 0) + 1
        end
    elseif e == "PLAYER_REGEN_DISABLED" then
        Mt.casts.cur = {}
    elseif e == "DAMAGE_METER_RESET" then
        Mt.casts = { cur = {}, all = {} }
        Mt.state.unit, Mt.state.spell = nil, nil
        dirty = true
    else
        dirty = true
    end
end)

---------------------------------------------------------------------
-- Data
---------------------------------------------------------------------
local function pc(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, r = pcall(fn, ...)
    if ok then return r end
end

function Mt:Available()
    local api = C()
    if not api then return false end
    if api.IsDamageMeterAvailable then
        local ok, a, why = pcall(api.IsDamageMeterAvailable)
        if ok and a == false then return false, why end
    end
    return true
end

-- damage meter fights the game has kept
function Mt:Sessions()
    local list = pc(C() and C().GetAvailableCombatSessions) or {}
    local out = {}
    for i, s in ipairs(type(list) == "table" and list or {}) do
        local id = type(s) == "table" and (s.sessionID or s.id or s.combatSessionID) or nil
        local nm = type(s) == "table" and s.name
        local dur = type(s) == "table" and s.durationSeconds
        if not issecret(nm) and type(nm) == "string" and nm ~= "" then nm = nm else nm = nil end
        out[#out + 1] = { id = id, index = i, name = nm, dur = (type(dur) == "number" and not issecret(dur)) and dur or nil }
    end
    return out
end

-- the segment chosen in the menu -> a session call
function Mt:Session(typeKey)
    local api, T, ST = C(), Enum and Enum.DamageMeterType, Enum and Enum.DamageMeterSessionType
    if not (api and T and ST and T[typeKey]) then return nil end
    local seg = self.state.segment
    if seg == "current" then return pc(api.GetCombatSessionFromType, ST.Current, T[typeKey]) end
    if seg == "overall" then return pc(api.GetCombatSessionFromType, ST.Overall, T[typeKey]) end
    return pc(api.GetCombatSessionFromID, seg, T[typeKey])
end

function Mt:SpellData(typeKey, guid)
    local api, T, ST = C(), Enum and Enum.DamageMeterType, Enum and Enum.DamageMeterSessionType
    if not (api and T and ST and T[typeKey]) then return nil end
    local seg = self.state.segment
    if seg == "current" then return pc(api.GetCombatSessionSourceFromType, ST.Current, T[typeKey], guid) end
    if seg == "overall" then return pc(api.GetCombatSessionSourceFromType, ST.Overall, T[typeKey], guid) end
    return pc(api.GetCombatSessionSourceFromID, seg, T[typeKey], guid)
end

local function readable(v) return type(v) == "number" and not issecret(v) end

local function short(n)
    if not readable(n) then return nil end
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e4 then return ("%.1fK"):format(n / 1e3) end
    return tostring(floor(n + 0.5))
end

-- a number for the screen, even when the game hides it (the abbreviation helpers accept hidden values)
local function show(n)
    local s = short(n)
    if s then return s end
    if _G.AbbreviateNumbers then
        local ok, r = pcall(AbbreviateNumbers, n)
        if ok and r then return r end
    end
    return "?"
end

local function spellInfo(id)
    local nm, icon
    if _G.C_Spell and C_Spell.GetSpellInfo and readable(id) then
        local ok, i = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(i) == "table" then nm, icon = i.name, i.iconID end
    end
    return nm or ("Spell " .. tostring(readable(id) and id or "?")), icon or 134400
end

local function classColor(file)
    local t = _G.RAID_CLASS_COLORS and type(file) == "string" and not issecret(file) and RAID_CLASS_COLORS[file]
    if t then return t.r, t.g, t.b end
    return 0.55, 0.55, 0.62
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
local function segmentLabel(self)
    local seg = self.state.segment
    if seg == "current" then return "Current fight" end
    if seg == "overall" then return "Whole session" end
    for _, s in ipairs(self:Sessions()) do
        if s.id == seg then return s.name or ("Fight " .. s.index) end
    end
    return "Earlier fight"
end

function Mt:Create()
    local f = CreateFrame("Frame", "EvertallyMeter", UIParent)
    self.frame = f
    f:SetSize(WIDTH, 78 + ROWS * ROW_H + 8)
    f:SetPoint("CENTER", UIParent, "CENTER", 320, -40)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    Art.Panel(f, { divider = 27 })
    ns.EscClose("EvertallyMeter")

    f.title = W.Header(f, "")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -12)
    f.close = W.Button(f, "X", 22, function() f:Hide() end)
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    f.back = W.Button(f, "Back", 56, function() Mt.state.unit, Mt.state.spell = nil, nil; Mt:Refresh() end)
    f.back:SetPoint("TOPRIGHT", f.close, "TOPLEFT", -6, 0)

    f.viewBtn = W.Button(f, "", 180, function() Mt:ViewMenu() end)
    f.viewBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -38)
    f.segBtn = W.Button(f, "", 140, function() Mt:SegmentMenu() end)
    f.segBtn:SetPoint("LEFT", f.viewBtn, "RIGHT", 8, 0)
    f.reset = W.Button(f, "Reset", 52, function() local api = C(); if api and api.ResetAllCombatSessions then pcall(api.ResetAllCombatSessions) end; Mt.casts = { cur = {}, all = {} }; Mt:Refresh() end)
    f.reset:SetPoint("LEFT", f.segBtn, "RIGHT", 8, 0)
    f.reset:SetTip("Reset", "Clears every fight the game's meter holds, including the game's own meter window.")

    f.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetSize(WIDTH - 28, ROW_H - 2)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(66 + (i - 1) * ROW_H))
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        r.bg:SetColorTexture(0.05, 0.05, 0.08, 0.75)
        r.bar = CreateFrame("StatusBar", nil, r)
        r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -1)
        r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -1, 1)
        r.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        r.bar:SetMinMaxValues(0, 1)
        r.bar:EnableMouse(false)
        -- text and icon live on a frame above the bar, so the bar never covers them
        r.over = CreateFrame("Frame", nil, r)
        r.over:SetAllPoints(r)
        r.over:SetFrameLevel(r.bar:GetFrameLevel() + 2)
        r.over:EnableMouse(false)
        local function fs()
            local t = r.over:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            t:SetShadowColor(0, 0, 0, 1)
            t:SetShadowOffset(1, -1)
            return t
        end
        r.icon = r.over:CreateTexture(nil, "OVERLAY")
        r.icon:SetSize(ROW_H - 4, ROW_H - 4)
        r.icon:SetPoint("LEFT", r, "LEFT", 3, 0)
        r.rank = fs()
        r.rank:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
        r.name = fs()
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 24, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWidth(170)
        r.val = fs()
        r.val:SetPoint("RIGHT", r, "RIGHT", -6, 0)
        r.val:SetJustifyH("RIGHT")
        r.c2 = fs()
        r.c2:SetJustifyH("RIGHT")
        r.c3 = fs()
        r.c3:SetJustifyH("RIGHT")
        r:SetScript("OnClick", function(self) Mt:RowClick(self) end)
        r:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.25, 0.25, 0.32, 0.9) end)
        r:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.05, 0.05, 0.08, 0.75) end)
        r:Hide()
        f.rows[i] = r
    end

    f.detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.detail:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(66 + SPELL_ROWS * ROW_H + 8))
    f.detail:SetWidth(WIDTH - 36)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetJustifyV("TOP")
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.empty:SetPoint("TOP", f, "TOP", 0, -110)
    f.empty:SetWidth(WIDTH - 60)

    f.acc = 0
    f:SetScript("OnUpdate", function(self, dt)
        self.acc = self.acc + dt
        if self.acc >= (dirty and 0.25 or 1.0) then
            self.acc = 0
            dirty = false
            Mt:Refresh()
        end
    end)
    f:SetScript("OnShow", function() Mt:Refresh() end)
    return f
end

-- meter view menu: damage, healing and so on
function Mt:ViewMenu()
    local items = {}
    for i, v in ipairs(VIEWS) do
        items[#items + 1] = { text = v.label, checked = (self.state.view == i), onClick = function()
            self.state.view, self.state.unit, self.state.spell = i, nil, nil
            self:Refresh()
        end }
    end
    ns.Menu:Open(self.frame.viewBtn, items)
end

-- meter segment menu: current fight, overall, earlier fights
function Mt:SegmentMenu()
    local items = {
        { text = "Current fight", checked = self.state.segment == "current", onClick = function() self.state.segment = "current"; self.state.unit, self.state.spell = nil, nil; self:Refresh() end },
        { text = "Whole session", checked = self.state.segment == "overall", onClick = function() self.state.segment = "overall"; self.state.unit, self.state.spell = nil, nil; self:Refresh() end },
    }
    local list = self:Sessions()
    for i = #list, 1, -1 do
        local s = list[i]
        if s.id then
            local label = s.name or ("Fight " .. s.index)
            if s.dur then label = label .. ("  (%d:%02d)"):format(floor(s.dur / 60), floor(s.dur % 60)) end
            items[#items + 1] = { text = label, checked = self.state.segment == s.id, onClick = function() self.state.segment = s.id; self.state.unit, self.state.spell = nil, nil; self:Refresh() end }
        end
    end
    ns.Menu:Open(self.frame.segBtn, items)
end

-- click on a meter row: show that player's spells, or go back
function Mt:RowClick(r)
    local st = self.state
    if not st.unit then
        if r.guid and not issecret(r.guid) then
            st.unit = { guid = r.guid, name = r.unitName, class = r.class }
            st.spell = nil
            self:Refresh()
        end
    else
        if readable(r.spellID) then st.spell = (st.spell == r.spellID) and nil or r.spellID; self:Refresh() end
    end
end

-- place the value columns of a meter row
local function placeCols(r, spellView)
    r.val:ClearAllPoints(); r.c2:ClearAllPoints(); r.c3:ClearAllPoints()
    r.val:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.val:SetWidth(60)
    if spellView then
        r.c2:SetPoint("RIGHT", r.val, "LEFT", -6, 0); r.c2:SetWidth(46)
        r.c3:SetPoint("RIGHT", r.c2, "LEFT", -6, 0); r.c3:SetWidth(44)
        r.name:SetWidth(150)
    else
        r.c2:SetPoint("RIGHT", r.val, "LEFT", -6, 0); r.c2:SetWidth(52)
        r.c3:SetPoint("RIGHT", r.c2, "LEFT", -6, 0); r.c3:SetWidth(1)
        r.name:SetWidth(180)
    end
    r.c2:Show(); r.c3:Show()
end

-- the window is only as tall as the rows it shows (plus the detail box in the spell view)
function Mt:Fit(f, n, detail)
    local rows = n or 0
    local h = 78 + max(rows, 3) * ROW_H + 8 + (detail and 118 or 0)
    f:SetHeight(h)
end

function Mt:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local st = self.state
    local view = VIEWS[st.view]
    f.viewBtn:SetLabel(view.label)
    f.segBtn:SetLabel(segmentLabel(self))
    f.back:SetShown(st.unit ~= nil)
    f.empty:SetText("")
    f.detail:SetText("")
    local okA, why = self:Available()
    for _, r in ipairs(f.rows) do r:Hide() end
    if not okA then
        f.title:SetText(Art.icon("star", 22) .. " Meter")
        f.empty:SetText("The game's damage meter is turned off. Turn it on in the game's options (Gameplay > Combat > Damage Meter), then reopen this window.")
        return
    end
    self:Fit(f, 0)
    if st.unit then return self:RefreshSpells(f, view) end
    f.title:SetText(Art.icon("star", 22) .. " Meter")
    local s = self:Session(view.key)
    local src = s and s.combatSources
    if type(src) ~= "table" or #src == 0 then
        f.empty:SetText("Nothing recorded yet. Fight something and it will show up here.")
        return
    end
    local top = (s and s.maxAmount) or 1
    local total = s and s.totalAmount
    self:Fit(f, min(#src, ROWS))
    placeCols(f.rows[1], false)
    for i = 1, min(#src, ROWS) do
        local d, r = src[i], f.rows[i]
        placeCols(r, false)
        r.guid, r.spellID, r.unitName, r.class = d.sourceGUID, nil, d.name, d.classFilename
        local cr, cg, cb = classColor(d.classFilename)
        r.bar:SetStatusBarColor(cr * 0.55, cg * 0.55, cb * 0.55, 0.95)
        pcall(r.bar.SetMinMaxValues, r.bar, 0, top)
        pcall(r.bar.SetValue, r.bar, d.totalAmount or 0)
        local ic = r.icon
        if _G.CLASS_ICON_TCOORDS and type(d.classFilename) == "string" and not issecret(d.classFilename) and CLASS_ICON_TCOORDS[d.classFilename] then
            ic:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
            local tc = CLASS_ICON_TCOORDS[d.classFilename]
            ic:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
        else ic:SetTexture(nil) end
        r.rank:SetText(i)
        r.name:SetText(d.name or "?")
        local per = (view.key == "Dps" or view.key == "Hps") and "" or ""
        r.val:SetText(show(d.totalAmount))
        local pct = (readable(d.totalAmount) and readable(total) and total > 0) and ("%d%%"):format(floor(d.totalAmount / total * 100 + 0.5)) or ""
        local ps = d.amountPerSecond
        if view.key == "Dps" or view.key == "Hps" then
            r.val:SetText(show(d.amountPerSecond)); r.c2:SetText(pct)
        else
            r.c2:SetText(readable(ps) and (short(ps) .. "/s") or pct)
        end
        r.name:SetTextColor(1, 1, 1)
        if d.isLocalPlayer then r.name:SetTextColor(1, 0.9, 0.45) end
        r:Show()
    end
end

function Mt:RefreshSpells(f, view)
    local st = self.state
    f.title:SetText(("%s  |cffa0a0aa%s|r"):format(st.unit.name or "?", view.label))
    local det = self:SpellData(view.key, st.unit.guid)
    local spells = det and det.combatSpells
    if type(spells) ~= "table" or #spells == 0 then
        f.empty:SetText("No spells recorded for this player in this fight.")
        return
    end
    local top = det.maxAmount or 1
    local total = det.totalAmount
    local shown = min(#spells, SPELL_ROWS)
    self:Fit(f, shown, true)
    f.detail:ClearAllPoints()
    f.detail:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(66 + shown * ROW_H + 8))
    local mine = false
    for _, d in ipairs(spells) do end
    local seg = self.state.segment
    local castTable = (seg == "current" and self.casts.cur) or (seg == "overall" and self.casts.all) or nil
    local pg = _G.UnitGUID and UnitGUID("player")
    mine = castTable ~= nil and pg == st.unit.guid
    local sel
    for i = 1, min(#spells, SPELL_ROWS) do
        local d, r = spells[i], f.rows[i]
        placeCols(r, true)
        r.guid, r.spellID, r.spellData = nil, d.spellID, d
        local nm, icon = spellInfo(d.spellID)
        local cr, cg, cb = classColor(st.unit.class)
        r.bar:SetStatusBarColor(cr * 0.55, cg * 0.55, cb * 0.55, 0.95)
        pcall(r.bar.SetMinMaxValues, r.bar, 0, top)
        pcall(r.bar.SetValue, r.bar, d.totalAmount or 0)
        r.icon:SetTexCoord(0, 1, 0, 1)
        r.icon:SetTexture(icon)
        r.rank:SetText("")
        local label = nm
        if type(d.creatureName) == "string" and not issecret(d.creatureName) and d.creatureName ~= "" then label = label .. " |cff9a9aa5(" .. d.creatureName .. ")|r" end
        r.name:SetText(label)
        r.val:SetText(show(d.totalAmount))
        local pct = (readable(d.totalAmount) and readable(total) and total > 0) and ("%d%%"):format(floor(d.totalAmount / total * 100 + 0.5)) or ""
        r.c2:SetText(pct)
        local casts = mine and readable(d.spellID) and castTable[d.spellID] or nil
        r.c3:SetText(casts and (casts .. "x") or "")
        if readable(d.spellID) and st.spell == d.spellID then r.name:SetTextColor(1, 0.9, 0.5); sel = d else r.name:SetTextColor(1, 1, 1) end
        r:Show()
    end
    if sel then
        local nm = spellInfo(sel.spellID)
        local lines = { "|cffffd24a" .. nm .. "|r" }
        local function add(k, v) if v then lines[#lines + 1] = ("|cff9a9aa5%s|r  %s"):format(k, v) end end
        add("Total", show(sel.totalAmount))
        if readable(sel.totalAmount) and readable(total) and total > 0 then add("Share of this player's total", ("%.1f%%"):format(sel.totalAmount / total * 100)) end
        if readable(sel.amountPerSecond) then add("Per second over the fight", short(sel.amountPerSecond)) end
        if readable(sel.overkillAmount) and sel.overkillAmount > 0 then add("Overkill", short(sel.overkillAmount)) end
        if mine and readable(sel.spellID) then
            local c = castTable[sel.spellID]
            if c and c > 0 then
                add("Casts (counted by Evertally)", tostring(c))
                if readable(sel.totalAmount) then add("Average per cast", short(sel.totalAmount / c) .. (" |cff6a6a74(damage over time and area spells hit more than once per cast)|r")) end
            end
        end
        add("Hit size and crit", "|cff6a6a74not given to addons on this client|r")
        f.detail:SetText(table.concat(lines, "\n"))
    else
        f.detail:SetText("|cff6a6a74Click a spell for its detail.  Casts are counted by Evertally for your own spells only.|r")
    end
end

function Mt:Toggle()
    local f = self.frame or self:Create()
    if f:IsShown() then f:Hide() else f:Show() end
end

function Mt:Command() self:Toggle() end
