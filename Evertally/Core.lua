-- Evertally core: namespace, saved variables, module registry, event routing, row registry, undo.
local ADDON, ns = ...
_G.Evertally = ns

ns.name = ADDON
ns.version = "0.42.0"
ns.modules, ns.moduleOrder = {}, {}
ns.rows, ns.rowOrder = {}, {}
ns.windows = {}        -- window id -> live Window object
ns.seenErrors = {}

local PREFIX = "|cffe6a64dEvertally|r: "

-- Safe mode switches (/et safe): features that reach into the game's own systems can be turned off one by one to find which of them makes
-- the action bars log "taint from Evertally". They take effect after /reload. ns.Off("name") is true when that feature is switched off.
ns.SAFE = { "settings", "tooltip", "itembtn", "map", "bindings", "party", "tracker", "padscale" }
function ns.Off(name)
    local g = ns.db and ns.db.general
    return g and g.off and g.off[name] and true or false
end

---------------------------------------------------------------------
-- Printing / errors
---------------------------------------------------------------------
function ns:Print(msg)
    print(PREFIX .. tostring(msg))
end

function ns:Debug(...)
    if not (ns.db and ns.db.general.debug) then return end
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    print("|cff888888[Evertally debug]|r " .. table.concat(parts, " "))
end

-- Report an error once per unique message (so a bad row does not spam every tick).
function ns:Error(where, err)
    local msg = tostring(where) .. ": " .. tostring(err)
    ns.lastError = msg
    if ns.seenErrors[msg] then return end
    ns.seenErrors[msg] = true
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(msg) else print("|cffff5555Evertally error:|r " .. msg) end
end

-- Call fn(...) protected; returns up to three results, or nil after reporting.
function ns.Safe(where, fn, ...)
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    ns:Error(where, a)
end

---------------------------------------------------------------------
-- Table helpers
---------------------------------------------------------------------
function ns.DeepCopy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = ns.DeepCopy(v) end
    return c
end

-- Fill missing keys in dst from src; a value of the wrong type counts as missing.
function ns.MergeDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil or type(dst[k]) ~= type(v) then
            dst[k] = ns.DeepCopy(v)          -- missing, or damaged (wrong kind of value): take the default
        elseif type(v) == "table" then
            ns.MergeDefaults(dst[k], v)
        end
    end
end

---------------------------------------------------------------------
-- Defaults and saved variables
---------------------------------------------------------------------
ns.DEFAULTS = {
    dbVersion = 1,
    windowSeq = 0,
    minimap = { show = true, angle = 200 },
    pulse = { style = "gauge" },   -- compact tracker line
    travelNotes = {},
    general = {
        locked = false,
        shown = true,
        hideInCombat = false,
        display = "compact",     -- compact | full | minimap
        numberFormat = "full",   -- full | short
        tooltip = "full",        -- off | basic | full
        tipDelay = 0.35,         -- seconds to hover before a tooltip appears
        debug = false,
    },
    appearance = {
        font = "Default",
        outline = "NONE",        -- NONE | OUTLINE | THICK
        shadow = true,
        labelColor = "gray",
        valueColor = "white",
        accentColor = "bronze",
        barTexture = "Evertally",
        barColor = "purple",
        barHeight = 14,
        barText = "percent",     -- percent | curmax | remaining | none
        border = "ornate",       -- none | thin | tooltip | ornate
        rowIcons = true,         -- small icon in front of tracker row labels
        valueAlign = "right",
    },
    modules = {},
    knownRows = {},
}

ns.WINDOW_DEFAULTS = {
    name = "Window",
    rows = {},
    width = 250,
    scale = 1,
    fontSize = 12,
    bgAlpha = 0.8,
    showTitle = true,
    showButtons = true,
    showHeaders = true,
    fadeOut = false,
    collapsed = false,
}

function ns:NewWindowData(name)
    ns.db.windowSeq = (ns.db.windowSeq or 0) + 1
    local w = ns.DeepCopy(ns.WINDOW_DEFAULTS)
    w.id = "w" .. ns.db.windowSeq
    w.name = name or ("Window " .. ns.db.windowSeq)
    return w
end

function ns:GetWindowData(id)
    for _, d in ipairs(ns.db.windows) do
        if d.id == id then return d end
    end
end

-- load the saved variables, repair anything damaged, fill in defaults and run one-time upgrades
function ns:InitDB()
    -- a damaged or hand-edited saved-variables file must never stop the addon from loading
    if type(EvertallyDB) ~= "table" then EvertallyDB = {} end
    if type(EvertallyCharDB) ~= "table" then EvertallyCharDB = {} end
    ns.db, ns.char = EvertallyDB, EvertallyCharDB
    ns.MergeDefaults(ns.db, ns.DEFAULTS)
    if type(ns.char.modules) ~= "table" then ns.char.modules = {} end
    if type(ns.db.windows) ~= "table" then ns.db.windows = {} end
    for i = #ns.db.windows, 1, -1 do
        if type(ns.db.windows[i]) ~= "table" then table.remove(ns.db.windows, i) end
    end
    if #ns.db.windows == 0 then
        ns.db.windows = { ns:NewWindowData("Main") }
    end
    for _, d in ipairs(ns.db.windows) do ns.MergeDefaults(d, ns.WINDOW_DEFAULTS) end
    -- 0.2.2: "column" value layout did not follow window width; default back to the right edge once.
    if (ns.db.uiRev or 0) < 2 then
        ns.db.appearance.valueAlign = "right"
        ns.db.uiRev = 2
    end
    -- 0.9.1: tracker gets the new look once (ornate frame, Evertally bar). Change it back under Appearance if you prefer.
    if (ns.db.uiRev or 0) < 3 then
        ns.db.appearance.border = "ornate"
        ns.db.appearance.barTexture = "Evertally"
        ns.db.uiRev = 3
    end
end

---------------------------------------------------------------------
-- Event routing: one frame, dispatching only to enabled modules
---------------------------------------------------------------------
local listeners = {}   -- event -> { [module] = true }
local eventFrame = CreateFrame("Frame")

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local set = listeners[event]
    if not set then return end
    for m in pairs(set) do
        local h = m.events[event]
        if type(h) == "string" then h = m[h] end
        if h then
            local ok, err = pcall(h, m, event, ...)
            if not ok then ns:Error(m.id .. ":" .. event, err) end
        end
    end
end)

-- Spell-cast events fire for every unit nearby (party, target, nameplates); every Evertally handler only wants
-- your own casts, so those are registered for the player alone and the game never sends the rest.
local function register(event)
    if event:find("^UNIT_SPELLCAST") and eventFrame.RegisterUnitEvent then
        if pcall(eventFrame.RegisterUnitEvent, eventFrame, event, "player") then return true end
    end
    return pcall(eventFrame.RegisterEvent, eventFrame, event)
end

local function addListener(event, m)
    if not listeners[event] then
        listeners[event] = {}
        if not register(event) then ns:Debug("could not register event", event) end
    end
    listeners[event][m] = true
end

-- the last module listening lets go: stop receiving the event at all
local function removeListener(event, m)
    local set = listeners[event]
    if not set then return end
    set[m] = nil
    if next(set) == nil then
        listeners[event] = nil
        pcall(eventFrame.UnregisterEvent, eventFrame, event)
    end
end

---------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------
local Module = {}
Module.__index = Module

-- create a module: its settings, events, rows and on/off state. Modules register themselves at load
function ns:NewModule(id, title, spec)
    spec = spec or {}
    local m = setmetatable({
        id = id,
        title = title,
        short = spec.short or title,
        alias = spec.alias or {},
        defaults = spec.defaults or {},
        optionSchema = spec.options or {},
        noSession = spec.noSession,      -- true: no timer/session data (no Reset/Pause buttons)
        events = {},
        enabled = false,
    }, Module)
    m.defaults.enabled = (m.defaults.enabled == nil) and true or m.defaults.enabled
    ns.modules[id] = m
    table.insert(ns.moduleOrder, id)
    return m
end

function ns:FindModule(name)
    name = (name or ""):lower()
    if ns.modules[name] then return ns.modules[name] end
    for _, m in pairs(ns.modules) do
        for _, a in ipairs(m.alias) do
            if a == name then return m end
        end
    end
end

function Module:RegisterEvent(event, handler)
    self.events[event] = handler
    addListener(event, self)
end

function Module:UnregisterAllEvents()
    for event in pairs(self.events) do removeListener(event, self) end
    self.events = {}
end

function Module:RegisterRow(def)
    def.module = self
    def.id = self.id .. "." .. def.key
    def.kind = def.kind or "text"
    def.group = def.group or self.short
    if ns.rows[def.id] then return end
    ns.rows[def.id] = def
    table.insert(ns.rowOrder, def.id)
end

-- Replace this module's saved session table (reset / undo).
function Module:NewChar(tbl)
    ns.char.modules[self.id] = tbl
    self.char = tbl
    self:Bind()
end

function Module:Bind()
    self.char.clock = self.char.clock or {}
    self.clock = ns.NewClock(self.char.clock)
end

function Module:IsPaused()
    return self.clock and self.clock:IsPaused() or false
end

function Module:TogglePause()
    local paused = not self:IsPaused()
    self.clock:SetPaused(paused)
    if self.OnPauseChanged then self:OnPauseChanged(paused) end
end

-- give each module its saved settings and per-character data, then enable the ones switched on
function ns:InitModules()
    for _, id in ipairs(ns.moduleOrder) do
        local m = ns.modules[id]
        ns.db.modules[id] = ns.db.modules[id] or {}
        ns.MergeDefaults(ns.db.modules[id], m.defaults)
        m.db = ns.db.modules[id]
        m.char = ns.char.modules[id] or {}
        ns.char.modules[id] = m.char
        m:Bind()
    end
end

function ns:EnableModule(id, silent)
    local m = ns.modules[id]
    if not m or m.enabled then return end
    m.enabled = true
    m.db.enabled = true
    if m.OnEnable then ns.Safe(id .. ":OnEnable", m.OnEnable, m) end
    if not silent then ns:RefreshAll(true) end
end

function ns:DisableModule(id)
    local m = ns.modules[id]
    if not m or not m.enabled then return end
    m.enabled = false
    m.db.enabled = false
    if m.OnDisable then ns.Safe(id .. ":OnDisable", m.OnDisable, m) end
    m:UnregisterAllEvents()
    ns:RefreshAll(true)
end

---------------------------------------------------------------------
-- Rows: a row is one line of information a module offers to windows
---------------------------------------------------------------------
-- New rows (first time seen) are appended to the first window when flagged default.
function ns:SyncKnownRows()
    local main = ns.db.windows[1]
    for _, id in ipairs(ns.rowOrder) do
        if not ns.db.knownRows[id] then
            ns.db.knownRows[id] = true
            if ns.rows[id].default and main then table.insert(main.rows, id) end
        end
    end
end

---------------------------------------------------------------------
-- Reset / undo
---------------------------------------------------------------------
function ns:ResetModules(ids, noUndo)
    local group = {}
    for _, id in ipairs(ids) do
        local m = ns.modules[id]
        if m and m.enabled and not m.noSession then
            table.insert(group, { id = id, snap = ns.DeepCopy(m.char) })
            m:ResetData()
        end
    end
    if #group > 0 and not noUndo then ns.undo = group end
    ns:RefreshAll(false)
    return #group
end

function ns:ResetAll()
    return ns:ResetModules(ns.moduleOrder)
end

-- put back the per-character data saved before the last reset
function ns:Undo()
    if not ns.undo then return false end
    for _, e in ipairs(ns.undo) do
        local m = ns.modules[e.id]
        if m then
            m:NewChar(e.snap)
            if m.OnRestore then m:OnRestore() end
        end
    end
    ns.undo = nil
    ns:RefreshAll(false)
    return true
end

-- True while the game's controller action bar is in use (gamepad interface). Changing some game settings from addon code
-- then makes that bar redraw "tainted", and the game blocks it with "Evertally has been blocked from an action". So
-- Evertally leaves those settings alone while the bar is up.
function ns.PadBarActive()
    -- only when the controller action bar is really on screen (the controller setting alone can be on at a PC too)
    local f = _G.GamepadMainActionBarFrame
    return (f and f.IsVisible and f:IsVisible()) and true or false
end

-- Opening the game's own windows (map, quest log, mail tab, character panel) from addon code taints the controller
-- interface's button layout, and the game then blocks its controller bar. With the controller bar up, Evertally says what
-- to open instead of opening it. Returns true when it is fine to open.
function ns.MayOpenGameUI(hint)
    if ns.PadBarActive and ns.PadBarActive() then
        if hint and ns.Print then ns:Print(hint) end
        return false
    end
    return true
end

-- True when the game's own controller navigation (smart navigation) is running. Then Evertally must not take the
-- controller buttons itself: the game tracks which window owns them, and a frame of Evertally's in that tracking makes
-- the game block its controller bar later ("Evertally has been blocked from an action").
function ns.GameNavActive()
    local A = _G.C_AddOns
    local ok, v = pcall(function() return A.IsAddOnLoaded("Blizzard_GamepadSmartNavigation") end)
    if ok and v then return ns.PadBarActive and ns.PadBarActive() end
    return false
end
