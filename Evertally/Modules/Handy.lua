-- Waymarks: your own pins on the world map and minimap (a good farming spot, where mobs give great XP, ...)
-- plus a "Find" list of trainers / vendors / flight masters / innkeepers built from QuestieDB.
--   * notes live in two layers shown together: Shared (every character) and This character
--   * the Find list needs nothing bundled: NPCs, locations and trainer ranks ("Artisan Enchanter") come from QuestieDB
-- This file: data, pins, services index. The window, the add/edit dialog and export/import are in HandyUI.lua.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local W, Art, Z = ns.Widgets, ns.Art, ns.Zones
local floor, max, min, abs, sqrt, sin, cos = math.floor, math.max, math.min, math.abs, math.sqrt, math.sin, math.cos

local M = ns:NewModule("handy", "Waymarks", {
    short = "Notes",
    alias = { "waymarks", "waymark", "handy", "pins", "pin", "markers" },
    noSession = true,
    defaults = {
        showMap = true,
        showMinimap = true,
        pinSize = 24,
        ownFaction = true,     -- Find: hide NPCs that only the other faction can use
        nextId = 1,
        notes = {},            -- Shared layer (every character on this account)
    },
    options = {
        { type = "check", key = "showMap", label = "Show notes on the world map" },
        { type = "check", key = "showMinimap", label = "Show notes on the minimap" },
        { type = "slider", key = "pinSize", label = "Pin size", min = 12, max = 32, step = 2 },
        { type = "check", key = "ownFaction", label = "Find: only NPCs my faction can use" },
    },
})
ns.Handy = M
function M:ResetData() end          -- notes are not session data: session resets leave them alone

-- category key -> label, icon (from the Evertally icon sheet)
M.CATS = {
    { key = "farm", label = "Farming spot", icon = "coin" },
    { key = "xp", label = "Good XP / mobs", icon = "star" },
    { key = "rare", label = "Rare / elite", icon = "skull" },
    { key = "gather", label = "Herbs / ore / gathering", icon = "compass" },
    { key = "quest", label = "Quest hub", icon = "quest" },
    { key = "dungeon", label = "Dungeon / instance", icon = "lock" },
    { key = "danger", label = "Danger / avoid", icon = "skull" },
    { key = "trainer", label = "Trainer", icon = "crown" },
    { key = "vendor", label = "Vendor", icon = "coin" },
    { key = "flight", label = "Flight path", icon = "flight" },
    { key = "boat", label = "Boat / zeppelin", icon = "boat" },
    { key = "inn", label = "Inn / rest spot", icon = "clock" },
    { key = "other", label = "Other", icon = "pin" },
}
local CAT = {}
for _, c in ipairs(M.CATS) do CAT[c.key] = c end
M.CATBYKEY = CAT

-- icons a note can use (any icon on the Evertally sheet) and the friendly names shown in the picker
M.ICON_LABELS = { bronze = "Bronze", silver = "Silver", gold = "Gold", platinum = "Platinum", quest = "Quest", turnin = "Turn-in",
    log = "Log", flight = "Flight", boat = "Boat", zeppelin = "Zeppelin", walk = "Walk", crown = "Crown", skull = "Skull",
    check = "Check", lock = "Lock", star = "Star", compass = "Compass", pin = "Pin", arrow = "Arrow", dot = "Dot", coin = "Coin", clock = "Clock" }
local ICONOK = {}
for _, n in ipairs(Art.ICON_NAMES or {}) do ICONOK[n] = true end

-- the icon a note draws with: its own pick, else its preset's
function M:IconOf(note)
    if note.icon and ICONOK[note.icon] then return note.icon end
    return (CAT[note.cat] or CAT.other).icon
end

---------------------------------------------------------------------
-- Notes
---------------------------------------------------------------------
function M:List(layer)
    if layer == "char" then
        self.char.notes = self.char.notes or {}
        return self.char.notes
    end
    self.db.notes = self.db.notes or {}
    return self.db.notes
end

-- fn(note, layer) for every note in both layers
function M:Each(fn)
    for _, layer in ipairs({ "shared", "char" }) do
        for _, n in ipairs(self:List(layer)) do fn(n, layer) end
    end
end

function M:Count()
    return #self:List("shared") + #self:List("char")
end

function M:Add(layer, note)
    self.db.nextId = (self.db.nextId or 1) + 1
    note.id = self.db.nextId
    note.cat = CAT[note.cat] and note.cat or "other"
    if note.icon and not ICONOK[note.icon] then note.icon = nil end
    table.insert(self:List(layer), note)
    self:Changed()
    return note
end

function M:Remove(layer, note)
    local list = self:List(layer)
    for i, n in ipairs(list) do
        if n == note then table.remove(list, i); self:Changed(); return true end
    end
end

-- Move (or copy) a note to the other layer.
function M:Transfer(note, from, to, copy)
    if from == to then return end
    local n = {}
    for k, v in pairs(note) do if k:sub(1, 1) ~= "_" then n[k] = v end end
    if not copy then self:Remove(from, note) end
    return self:Add(to, n)
end

function M:Changed()
    self.dirty = true
    if self.UI and self.UI.Refresh then self.UI:Refresh() end
end

function M:MapName(map)
    local n
    if map and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        if ok and info then n = info.name end
    end
    return n or ("map " .. tostring(map))
end

-- map id and 0-1 position of the player
function M:PlayerSpot()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, map, x, y = pcall(function()
        local m = C_Map.GetBestMapForUnit("player")
        if not m then return nil end
        local pos = C_Map.GetPlayerMapPosition(m, "player")
        if not pos then return nil end
        local px, py = pos:GetXY()
        return m, px, py
    end)
    if ok and map and x and (x > 0 or y > 0) then return map, x, y end
end

-- World position (continent id, x, y in yards) of a map spot given as 0-1 fractions; nil when the client can't say
function M:WorldPoint(map, x, y)
    if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if ok and cont and pos then
        local wx, wy = pos:GetXY()
        return { cont, wx, wy }
    end
end

local wcache = setmetatable({}, { __mode = "k" })
function M:WorldOf(obj, map, x, y)        -- cached per note / service record
    local w = wcache[obj]
    if w == nil then w = self:WorldPoint(map, x, y) or false; wcache[obj] = w end
    return w
end

function M:PlayerWorld()
    local map, x, y = self:PlayerSpot()
    if not map then return nil end
    return self:WorldPoint(map, x, y)
end

-- straight-line yards between the player and a world point; nil when on another continent or unknown
function M.Dist(pw, w)
    if not (pw and w) or pw[1] ~= w[1] then return nil end
    local dx, dy = pw[2] - w[2], pw[3] - w[3]
    return math.sqrt(dx * dx + dy * dy)
end

function M.FormatDist(d)
    if not d then return nil end
    if d < 1000 then return ("%d yd"):format(floor(d / 5 + 0.5) * 5) end
    return ("%.1fk yd"):format(d / 1000)
end

function M:NoteDist(n, pw)
    return M.Dist(pw, self:WorldOf(n, n.map, n.x, n.y))
end

function M:ServiceDist(r, pw)
    local map = self:ServiceMap(r)
    if not map then return nil end
    return M.Dist(pw, self:WorldOf(r, map, r.x / 100, r.y / 100))
end

-- Set a waypoint to a note (Zone Guide does the work: TomTom if present, else the game's own waypoint)
function M:Waypoint(note)
    local title = (note.title ~= "" and note.title) or "note"
    local uiMap = note.map
    if TomTom and TomTom.AddWaypoint then
        if pcall(TomTom.AddWaypoint, TomTom, uiMap, note.x, note.y, { title = title }) then
            if Z then Z:ShowMap(uiMap, true) end
            return true
        end
    end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, note.x, note.y))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end)
    if ok then
        ns:Print(("Waypoint set: %s (%.1f, %.1f)"):format(title, note.x * 100, note.y * 100))
        if Z then Z:ShowMap(uiMap, true) end
        return true
    end
    ns:Print("Couldn't set a waypoint for that note.")
    return false
end

---------------------------------------------------------------------
-- Pin tooltip and menu (shared by world map and minimap pins)
---------------------------------------------------------------------
local function layerName(layer) return layer == "char" and "This character" or "Shared" end

function M:FillTip(tt, note, layer)
    local c = CAT[note.cat] or CAT.other
    tt:AddLine((note.title ~= "" and note.title) or c.label, 1, 0.82, 0)
    if note.text and note.text ~= "" then tt:AddLine(note.text, 0.9, 0.9, 0.9, true) end
    tt:AddLine(c.label .. "  -  " .. layerName(layer), 0.6, 0.6, 0.66)
    tt:AddLine(("%.1f, %.1f"):format(note.x * 100, note.y * 100), 0.5, 0.5, 0.55)
    return true
end

-- right-click menu of a pin: edit, move to shared or this character, remove
function M:PinMenu(anchor, note, layer)
    local other = (layer == "char") and "shared" or "char"
    ns.Menu:Open(anchor, {
        { text = (note.title ~= "" and note.title) or "Note", header = true },
        { text = "Set waypoint", onClick = function() M:Waypoint(note) end },
        { text = "Edit...", onClick = function() M.UI:Edit(note, layer) end },
        { text = (other == "shared" and "Move to Shared (all characters)" or "Move to This character"),
          onClick = function() M:Transfer(note, layer, other) end },
        { text = (other == "shared" and "Copy to Shared" or "Copy to This character"),
          onClick = function() M:Transfer(note, layer, other, true) end },
        { text = "Delete", color = { 1, 0.45, 0.45 }, onClick = function() M:Remove(layer, note) end },
    })
end

---------------------------------------------------------------------
-- World map pins
---------------------------------------------------------------------
local mapPins = {}
-- a waymark pin button for the world map or minimap
local function newPin(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.evRight = true
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b)
    b.hl:SetColorTexture(1, 1, 1, 0.25)
    b:SetScript("OnEnter", function(self)
        if not self.note then return end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            M:FillTip(GameTooltip, self.note, self.layerKey)
            if self.interactive then GameTooltip:AddLine("Left-click: waypoint   Right-click: edit / move / delete", 0.45, 0.45, 0.5) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", function(self, button)
        if not self.interactive or not self.note then return end
        if button == "RightButton" then M:PinMenu(self, self.note, self.layerKey) else M:Waypoint(self.note) end
    end)
    return b
end

function M:MapCanvas()
    local wm = _G.WorldMapFrame
    if not wm then return nil end
    local c = wm.GetCanvas and wm:GetCanvas()
    if not c and wm.ScrollContainer then c = wm.ScrollContainer.Child end
    return c
end

-- draw the waymark pins for the map being shown
function M:UpdateMapPins()
    local layer = self.mapLayer
    local wm = _G.WorldMapFrame
    if not (layer and wm and wm:IsShown()) then return end
    for _, p in ipairs(mapPins) do p:Hide() end
    if not self.db.showMap then return end
    local map = wm.GetMapID and wm:GetMapID()
    local cw, ch = self.canvas:GetWidth(), self.canvas:GetHeight()
    if not map or not cw or cw <= 0 then return end
    local scale = (wm.GetCanvasScale and wm:GetCanvasScale()) or 1
    if not scale or scale <= 0 then scale = 1 end
    local size, i = self.db.pinSize or 20, 0
    self:Each(function(n, lay)
        if n.map == map then
            i = i + 1
            local p = mapPins[i]
            if not p then p = newPin(layer); mapPins[i] = p end
            p.note, p.layerKey, p.interactive = n, lay, true
            p:SetSize(size, size)
            p:SetScale(1 / scale)
            Art.SetIcon(p.icon, M:IconOf(n))
            p:ClearAllPoints()
            p:SetPoint("CENTER", layer, "TOPLEFT", n.x * cw * scale, -n.y * ch * scale)
            p:Show()
        end
    end)
    self.mapKey = table.concat({ tostring(map), tostring(scale), tostring(i), tostring(size) }, ":")
end

-- while the world map is open: redraw pins when the map or zoom changes
local function mapTick(self, dt)
    M.mapAcc = (M.mapAcc or 0) + dt
    if M.mapAcc < 0.2 then return end
    M.mapAcc = 0
    if InCombatLockdown and InCombatLockdown() then M.dirty = true; return end   -- leave the map alone in combat; redraw right after
    local wm = _G.WorldMapFrame
    if not (wm and wm:IsShown()) then return end
    local map = wm.GetMapID and wm:GetMapID()
    local scale = (wm.GetCanvasScale and wm:GetCanvasScale()) or 1
    local key = table.concat({ tostring(map), tostring(scale) }, ":")
    if M.dirty or M.lastMapKey ~= key then
        M.lastMapKey = key
        M:UpdateMapPins()
    end
    M.dirty = false
end

-- map id and 0-1 position under the mouse on the world map
function M:CursorSpot()
    local c, wm = self.canvas, _G.WorldMapFrame
    local map = wm and wm.GetMapID and wm:GetMapID()
    if not (c and map) then return nil end
    local x, y = GetCursorPosition()
    local s = c:GetEffectiveScale()
    local l, t = c:GetLeft(), c:GetTop()
    if not (l and t and s and s > 0) then return nil end
    local fx, fy = (x / s - l) / c:GetWidth(), (t - y / s) / c:GetHeight()
    if fx < 0 or fx > 1 or fy < 0 or fy > 1 then return nil end
    return map, fx, fy
end

-- "Waymarks" button on the map plus click-to-place mode
function M:StartPlacing()
    local c = self.canvas
    if not c then ns:Print("Couldn't find the map canvas; use /et pin while standing on the spot instead."); return end
    if not self.catcher then
        local f = CreateFrame("Frame", nil, c)
        f:SetAllPoints(c)
        f:SetFrameLevel((c:GetFrameLevel() or 1) + 80)
        f:EnableMouse(true)
        f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        f.hint:SetPoint("TOP", f, "TOP", 0, -10)
        f.hint:SetText("|cffffd24aClick the map to place your note|r  |cff9a9aa5(right-click cancels)|r")
        f:SetScript("OnMouseUp", function(self, button)
            self:Hide()
            if button ~= "LeftButton" then return end
            local map, fx, fy = M:CursorSpot()
            if map then M.UI:Edit(nil, nil, { map = map, x = fx, y = fy }) end
        end)
        self.catcher = f
    end
    self.catcher:Show()
end

function M:MapButtonMenu(anchor)
    ns.Menu:Open(anchor, {
        { text = "Waymarks", header = true },
        { text = "Add note where I'm standing", onClick = function() M.UI:AddHere() end },
        { text = "Add note by clicking the map  (or Alt+click)", onClick = function() M:StartPlacing() end },
        { text = "Open the notes list", onClick = function() M.UI:Open() end },
        { text = "Find a trainer / vendor...", onClick = function() M.UI:Open("find") end },
    })
end

-- hook the world map once: a layer for pins and the right-click to add a note
function M:HookMap()
    if self.mapReady then return true end
    if ns.Off and ns.Off("map") then return false end
    local wm = _G.WorldMapFrame
    if not wm then return false end
    local canvas = self:MapCanvas()
    if not canvas then return false end
    self.canvas = canvas
    local layer = CreateFrame("Frame", nil, canvas)
    layer:SetAllPoints(canvas)
    layer:SetFrameLevel(8000)                -- above the game's own quest markers, which would otherwise hide our pins
    layer:SetScript("OnUpdate", mapTick)
    self.mapLayer = layer
    -- a small icon button on the map's fixed viewport (not the canvas, which pans and zooms)
    local host = wm.ScrollContainer or wm
    local btn = CreateFrame("Button", nil, host)
    btn:SetSize(32, 32)
    btn:SetFrameLevel(9000)
    btn:SetPoint("TOPLEFT", host, "TOPLEFT", 6, -46)
    btn:RegisterForClicks("LeftButtonUp")
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    btn.bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)
    local GOLD = Art.GOLD or { 0.91, 0.70, 0.31 }
    local function edge(p1, p2, w, h)
        local t = btn:CreateTexture(nil, "BORDER")
        t:SetPoint(p1, btn, p1, 0, 0)
        t:SetPoint(p2, btn, p2, 0, 0)
        if w then t:SetWidth(w) else t:SetHeight(h) end
        t:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1); edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1); edge("TOPRIGHT", "BOTTOMRIGHT", 1)
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetSize(22, 22)
    btn.icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    Art.SetIcon(btn.icon, "pin")
    btn.hl = btn:CreateTexture(nil, "HIGHLIGHT")
    btn.hl:SetAllPoints(btn)
    btn.hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.22)
    btn:SetScript("OnClick", function(b) M:MapButtonMenu(b) end)
    W.Tip(btn, "Waymarks", "Alt+click anywhere on the map to add a note there. This menu also adds a note where you stand and opens your notes and the trainer / vendor finder.", "ANCHOR_RIGHT")
    self.mapButton = btn
    -- Alt+click on the map adds a note at the cursor (a click, not a drag: the map pans with the mouse)
    local sc = wm.ScrollContainer
    if type(sc) == "table" and sc.HookScript then
        pcall(sc.HookScript, sc, "OnMouseDown", function(_, button)
            if button == "LeftButton" and IsAltKeyDown() and M.enabled then M.altDown = { GetCursorPosition() } else M.altDown = nil end
        end)
        pcall(sc.HookScript, sc, "OnMouseUp", function(_, button)
            local d = M.altDown
            M.altDown = nil
            if not (d and button == "LeftButton" and M.enabled and IsAltKeyDown()) then return end
            local x, y = GetCursorPosition()
            if abs(x - d[1]) > 6 or abs(y - d[2]) > 6 then return end
            local map, fx, fy = M:CursorSpot()
            if map then M.UI:Edit(nil, nil, { map = map, x = fx, y = fy }) end
        end)
    end
    if wm.HookScript then
        wm:HookScript("OnShow", function() M.dirty = true end)
        wm:HookScript("OnHide", function() if M.catcher then M.catcher:Hide() end end)
    end
    self.mapReady = true
    self.dirty = true
    return true
end

---------------------------------------------------------------------
-- Minimap pins
---------------------------------------------------------------------
-- Visible span of the minimap in yards (diameter), by zoom level. Same figures other minimap-pin addons use.
local SPAN_OUT = { [0] = 466.67, [1] = 400, [2] = 333.33, [3] = 266.67, [4] = 200, [5] = 133.33 }
local SPAN_IN = { [0] = 300, [1] = 240, [2] = 180, [3] = 120, [4] = 80, [5] = 50 }
local miniPins = {}
local mapSizeCache = {}

-- how many yards a map is across (cached), for minimap distances
local function mapYards(map)
    local c = mapSizeCache[map]
    if c == nil then
        c = false
        if C_Map and C_Map.GetMapWorldSize then
            local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
            if ok and w and w > 0 and h and h > 0 then c = { w, h } end
        end
        mapSizeCache[map] = c
    end
    return c
end

-- minimap pins: place the notes that are close enough, a few times a second
local function miniTick(self, dt)
    M.miniAcc = (M.miniAcc or 0) + dt
    if M.miniAcc < 0.1 then return end
    M.miniAcc = 0
    for _, p in ipairs(miniPins) do p:Hide() end
    if not M.db.showMinimap or not Minimap or not Minimap:IsVisible() then return end
    if M:Count() == 0 then return end
    local map, px, py = M:PlayerSpot()
    if not map then return end
    local size = mapYards(map)
    if not size then return end
    local zoom = (Minimap.GetZoom and Minimap:GetZoom()) or 0
    local indoors = IsIndoors and IsIndoors()
    local span = (indoors and SPAN_IN or SPAN_OUT)[zoom] or SPAN_OUT[0]
    local radiusYards = span / 2
    local mw = Minimap:GetWidth()
    local ppy = mw / span                           -- pixels per yard
    local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
    local f = 0
    if rotate and GetPlayerFacing then f = GetPlayerFacing() or 0 end
    local sf, cf = sin(f), cos(f)
    local psize = max(10, (M.db.pinSize or 20) - 4)
    local i = 0
    M:Each(function(n, lay)
        if n.map ~= map then return end
        local east = (n.x - px) * size[1]
        local north = -(n.y - py) * size[2]
        if sqrt(east * east + north * north) > radiusYards * 0.96 then return end
        local right, forward = east, north
        if rotate then right, forward = east * cf + north * sf, -east * sf + north * cf end
        i = i + 1
        local p = miniPins[i]
        if not p then p = newPin(M.miniLayer); miniPins[i] = p end
        p.note, p.layerKey, p.interactive = n, lay, false
        p:SetSize(psize, psize)
        Art.SetIcon(p.icon, M:IconOf(n))
        p:ClearAllPoints()
        p:SetPoint("CENTER", Minimap, "CENTER", right * ppy, forward * ppy)
        p:Show()
    end)
end

function M:HookMinimap()
    if self.miniLayer or not Minimap then return end
    local l = CreateFrame("Frame", nil, Minimap)
    l:SetAllPoints(Minimap)
    l:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
    l:SetScript("OnUpdate", miniTick)
    self.miniLayer = l
end

---------------------------------------------------------------------
-- Services (Find): trainers, vendors, flight masters, innkeepers ... from QuestieDB
---------------------------------------------------------------------
local FLAGS = { vendor = 4, flight = 8, trainer = 16, inn = 128, bank = 256, ah = 4096, stable = 8192, repair = 16384 }
local FLAG_NAMES = {
    vendor = { "VENDOR" }, flight = { "FLIGHT_MASTER", "FlightMaster" }, trainer = { "TRAINER" }, inn = { "INNKEEPER" },
    bank = { "BANKER" }, ah = { "AUCTIONEER" }, stable = { "STABLE_MASTER", "STABLEMASTER" }, repair = { "REPAIR" },
}
local CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local PROFS = {
    { "Alchemy", { "alchem" } }, { "Blacksmithing", { "blacksmith", "weaponsmith", "armorsmith" } },
    { "Cooking", { "cook", "chef" } }, { "Enchanting", { "enchant" } }, { "Engineering", { "engineer" } },
    { "First Aid", { "first aid" } }, { "Fishing", { "fishing", "fisherman" } }, { "Herbalism", { "herbalis" } },
    { "Leatherworking", { "leatherwork" } }, { "Mining", { "mining", "miner" } }, { "Skinning", { "skinn" } },
    { "Tailoring", { "tailor" } },
}
local TIERS = { { "grand master", 6 }, { "master", 5 }, { "artisan", 4 }, { "expert", 3 }, { "journeyman", 2 }, { "apprentice", 1 } }

function M.TierOf(sub)
    local s = (sub or ""):lower()
    for _, t in ipairs(TIERS) do if s:find(t[1], 1, true) then return t[2] end end
    return 0
end

-- Profession ranks (the same on WoW Forever as in classic): the skill you need to train a rank, the cap it lifts you to,
-- and the character level it asks for (gathering professions ask for less). A trainer teaches its own rank and below.
M.RANKS = {
    { name = "Apprentice", at = 1,   cap = 75,  lvl = 5,  gather = 1 },
    { name = "Journeyman", at = 50,  cap = 150, lvl = 10, gather = 1 },
    { name = "Expert",     at = 125, cap = 225, lvl = 20, gather = 10 },
    { name = "Artisan",    at = 200, cap = 300, lvl = 35, gather = 25 },
}
local GATHERING = { Mining = true, Herbalism = true, Skinning = true }

-- "Expert 125-225 (level 20)" for a trainer rank, nil when the rank is unknown
function M.RankRange(tier, prof)
    local R = M.RANKS[tier or 0]
    if not R then return nil end
    local lvl = (prof and GATHERING[prof]) and R.gather or R.lvl
    return ("%s %d-%d (level %d)"):format(R.name, R.at == 1 and 1 or R.at, R.cap, lvl)
end

-- your skill and cap in a profession, read from the game (nil when you do not have it)
function M.MySkill(prof)
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local list = { pcall(GetProfessions) }
    for i = 2, #list do
        local idx = list[i]
        if idx then
            local ok, name, _, rank, cap = pcall(GetProfessionInfo, idx)
            if ok and name == prof and type(rank) == "number" and type(cap) == "number" then return rank, cap end
        end
    end
end

-- where you stand in a profession and what to train next, as one line (nil when you do not have it).
-- Returns the line and the rank number you need from a trainer next (nil at the top rank).
function M.NextRank(prof)
    local rank, cap = M.MySkill(prof)
    if not rank then return nil end
    local nextI
    for i, R in ipairs(M.RANKS) do if R.cap > cap then nextI = i; break end end
    local head = ("%s %d/%d"):format(prof, rank, cap)
    if not nextI then return head .. ": top rank, nothing more to train", nil end
    local R = M.RANKS[nextI]
    local need = GATHERING[prof] and R.gather or R.lvl
    local lvl = UnitLevel and UnitLevel("player") or 1
    local skillOK, lvlOK = rank >= R.at, lvl >= need
    local state
    if skillOK and lvlOK then state = "|cff73d98cready to train now|r"
    elseif skillOK then state = ("|cffff8855reach level %d first|r"):format(need)
    elseif lvlOK then state = ("|cffffd24a%d more skill|r"):format(R.at - rank)
    else state = ("|cffff8855%d more skill|r"):format(R.at - rank) end
    -- short: it sits on one line above the trainer list (the trainer rows show each rank's full range)
    return ("%s  |cff6a6a74>|r  %s at %d, level %d: %s"):format(head, R.name, R.at, need, state), nextI
end

local function profOf(sub)
    local s = (sub or ""):lower()
    for _, p in ipairs(PROFS) do
        for _, pat in ipairs(p[2]) do if s:find(pat, 1, true) then return p[1] end end
    end
end

local function classOf(sub)
    local s = sub or ""
    for _, c in ipairs(CLASSES) do
        if s == c .. " Trainer" or s == c .. " Trainers" then return c end
    end
end

local function bitSet(v, bit) return v and bit and floor(v / bit) % 2 == 1 end

-- faction bits used by QuestieDB for NPCs
function M:FlagBits(lib)
    local bits = {}
    local en = lib.Enum and lib.Enum.npcFlags
    for k, fallback in pairs(FLAGS) do
        local b = fallback
        if en then
            for _, name in ipairs(FLAG_NAMES[k]) do if en[name] then b = en[name]; break end end
        end
        bits[k] = b
    end
    return bits
end

-- trainers, vendors, innkeepers and other services from QuestieDB (built once)
function M:Services()
    if self.services then return self.services end
    local ix = Z and Z:BuildIndex()
    if not ix then return nil, Z and Z.indexError or "Waymarks needs the QuestieDB addon (it comes with Questie)." end
    local E = ix.lib.Npc
    local bits = self:FlagBits(ix.lib)
    local mask = 0
    local list = {}
    local ok, ids = pcall(E.GetAllIds)
    if not ok or type(ids) ~= "table" then return nil, "QuestieDB has no NPC list." end
    for _, id in ipairs(ids) do
        local flags = E.Get(id, "npcFlags")
        if flags and flags > 0 then
            local isSvc
            for _, b in pairs(bits) do if bitSet(flags, b) then isSvc = true; break end end
            if isSvc then
                local spawns = E.Get(id, "spawns")
                local area, pt
                if type(spawns) == "table" then
                    for a, pts in pairs(spawns) do
                        if pts[1] and (not area or a < area) then area, pt = a, pts[1] end   -- stable pick when an NPC has several spawns
                    end
                end
                if area then
                    local sub = E.Get(id, "subName") or ""
                    local rec = {
                        id = id, name = E.Get(id, "name") or ("NPC " .. id), sub = sub, area = area,
                        zone = ix.root(area), x = pt[1], y = pt[2], friendly = E.Get(id, "friendlyToFaction") or "",
                        tier = M.TierOf(sub),
                    }
                    for k, b in pairs(bits) do rec[k] = bitSet(flags, b) or nil end
                    if rec.trainer then
                        rec.prof = profOf(sub)
                        rec.class = classOf(sub)
                    end
                    list[#list + 1] = rec
                end
            end
        end
    end
    self.services = list
    return list
end

---------------------------------------------------------------------
-- Items for sale: search a pattern / recipe / any item by name and see which vendors sell it, from QuestieDB.
-- The item list is walked a slice per frame the first time (so the game never stalls) and kept for the session.
---------------------------------------------------------------------
local ITEM_SLICE = 500

-- build the item search index from QuestieDB a slice at a time
function M:StartItemIndex()
    if self.itemIx then return self.itemIx end
    local lib = _G.LibQuestieDB
    local ix = { names = {}, lower = {}, pos = 0, total = 0, found = 0, done = false }
    self.itemIx = ix
    if not (lib and lib.Item and lib.Item.Get) then ix.done, ix.err = true, "Item search needs the QuestieDB addon (it comes with Questie)." return ix end
    local ok, ids = pcall(function() return lib.Item.GetAllIds and lib.Item.GetAllIds() end)
    local list = {}
    if ok and type(ids) == "table" then
        for _, id in ipairs(ids) do list[#list + 1] = id end
        if #list == 0 then for id in pairs(ids) do if type(id) == "number" then list[#list + 1] = id end end end
    end
    if #list == 0 then
        -- no id list on this build: fall back to items Ledger already knows (priced, bought from vendors, in your recipes)
        local seen = {}
        local A = ns.Auction
        local p = A and A.Prices and A:Prices()
        for id in pairs(p and p.items or {}) do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
        for id in pairs(p and p.names or {}) do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
        ix.partial = true
    end
    ix.ids, ix.total = list, #list
    local f = CreateFrame("Frame")
    ix.frame = f
    f:SetScript("OnUpdate", function(self)
        local lib2 = _G.LibQuestieDB
        local stop = math.min(ix.total, ix.pos + ITEM_SLICE)
        while ix.pos < stop do
            ix.pos = ix.pos + 1
            local id = ix.ids[ix.pos]
            local okV, vs = pcall(lib2.Item.Get, id, "vendors")
            if okV and type(vs) == "table" and #vs > 0 then
                local okN, nm = pcall(lib2.Item.Get, id, "name")
                if okN and type(nm) == "string" and nm ~= "" then
                    ix.names[id] = nm
                    ix.lower[id] = nm:lower()
                    ix.found = ix.found + 1
                end
            end
        end
        if ix.pos >= ix.total then
            ix.done = true
            self:SetScript("OnUpdate", nil)
            if M.UI and M.UI.frame and M.UI.frame:IsShown() and M.UI.RefreshFind then M.UI:RefreshFind() end
        elseif M.UI and M.UI.frame and M.UI.frame:IsShown() and ix.pos % (ITEM_SLICE * 8) == 0 and M.UI.RefreshFind then
            M.UI:RefreshFind()
        end
    end)
    return ix
end

-- vendors of one item as Find rows (honours the faction filter)
function M:ItemVendors(id, fac, pw, ixz)
    local lib = _G.LibQuestieDB
    local out = {}
    local ok, ids = pcall(lib.Item.Get, id, "vendors")
    if not (ok and type(ids) == "table") then return out end
    local N = lib.Npc
    for _, npc in ipairs(ids) do
        local okN, name = pcall(N.Get, npc, "name")
        if okN and name then
            local okF, fr = pcall(N.Get, npc, "friendlyToFaction")
            local hide = self.db.ownFaction and fac and okF and type(fr) == "string" and fr ~= "" and not fr:find(fac, 1, true)
            local okS, spawns = pcall(N.Get, npc, "spawns")
            local area, pt
            if okS and type(spawns) == "table" then
                for a, pts in pairs(spawns) do
                    if pts[1] and (not area or a < area) then area, pt = a, pts[1] end
                end
            end
            if area and not hide then
                local okB, sub = pcall(N.Get, npc, "subName")
                local r = { id = npc, name = name, sub = (okB and type(sub) == "string") and sub or "", area = area, zone = ixz and ixz.root(area) or area,
                    x = pt[1], y = pt[2], friendly = (okF and type(fr) == "string") and fr or "", tier = 0, vendor = true, itemId = id }
                r.dist = self:ServiceDist(r, pw)
                out[#out + 1] = r
            end
        end
    end
    return out
end

-- search items by name: who sells or drops them and where
function M:SearchItems(query)
    local q = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local ix = self:StartItemIndex()
    if ix.err then return nil, ix.err end
    if #q < 2 then return {}, nil, nil, "Type at least two letters of an item or pattern name, for example the name of a pattern or recipe." end
    local matches = {}
    for id, low in pairs(ix.lower) do
        local at = low:find(q, 1, true)
        if at then matches[#matches + 1] = { id = id, name = ix.names[id], at = at, len = #low } end
    end
    table.sort(matches, function(a, b)
        if a.at ~= b.at then return a.at < b.at end         -- names that start with the text first
        if a.len ~= b.len then return a.len < b.len end
        return a.name < b.name
    end)
    local fac = M.PlayerFaction and M.PlayerFaction()
    local pw = self:PlayerWorld()
    local ixz = Z and Z:BuildIndex()
    local out = {}
    local shown = 0
    for _, m in ipairs(matches) do
        if shown >= 12 then break end
        local rows = self:ItemVendors(m.id, fac, pw, ixz)
        if #rows > 0 then
            shown = shown + 1
            table.sort(rows, function(a, b)
                local da, db = a.dist or math.huge, b.dist or math.huge
                if da ~= db then return da < db end
                return a.name < b.name
            end)
            for i = 1, math.min(#rows, 6) do
                local r = rows[i]
                r.itemName = m.name
                r.more = (i == 1 and #rows > 6) and (#rows - 6) or nil
                out[#out + 1] = r
            end
        end
    end
    local note
    if not ix.done then note = ("Still reading the item list (%d%%); more results may appear."):format(ix.total > 0 and math.floor(ix.pos / ix.total * 100) or 0)
    elseif ix.partial then note = "This QuestieDB build has no full item list, so only items Evertally has already seen can be searched." end
    return out, nil, nil, note, #matches
end

-- Find categories: { key, label, test(rec) }
M.FIND = {}
M.FIND[1] = { key = "item", label = "Items and patterns", test = function() return false end, item = true }
for _, p in ipairs(PROFS) do
    local name = p[1]
    M.FIND[#M.FIND + 1] = { key = "prof:" .. name, label = name .. " trainers", test = function(r) return r.trainer and r.prof == name end, prof = true }
end
M.FIND[#M.FIND + 1] = { key = "class", label = "Class trainers", test = function(r) return r.trainer and r.class end, cls = true }
M.FIND[#M.FIND + 1] = { key = "flight", label = "Flight masters", test = function(r) return r.flight end }
M.FIND[#M.FIND + 1] = { key = "inn", label = "Innkeepers", test = function(r) return r.inn end }
M.FIND[#M.FIND + 1] = { key = "bank", label = "Bankers", test = function(r) return r.bank end }
M.FIND[#M.FIND + 1] = { key = "ah", label = "Auctioneers", test = function(r) return r.ah end }
M.FIND[#M.FIND + 1] = { key = "stable", label = "Stable masters", test = function(r) return r.stable end }
M.FIND[#M.FIND + 1] = { key = "repair", label = "Repair vendors", test = function(r) return r.repair end }
M.FIND[#M.FIND + 1] = { key = "vendor", label = "All vendors", test = function(r) return r.vendor end }
M.FIND[#M.FIND + 1] = { key = "trainers", label = "Other trainers", test = function(r) return r.trainer and not r.prof and not r.class end }
M.FIND[#M.FIND + 1] = { key = "all", label = "Everything", test = function() return true end }

local function playerFaction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Alliance" then return "A" elseif f == "Horde" then return "H" end
end
M.PlayerFaction = playerFaction

-- Results for a find category + search text.
-- opts.sort: "near" (default) | "rank" | "zone";  opts.tier: only that trainer rank (1-6)
-- Each result gets .dist (straight-line yards from the player, nil if unknown / other continent).
function M:Search(catKey, query, opts)
    opts = opts or {}
    if catKey == "item" then return self:SearchItems(query) end
    local svc, why = self:Services()
    if not svc then return nil, why end
    local cat
    for _, c in ipairs(M.FIND) do if c.key == catKey then cat = c; break end end
    cat = cat or M.FIND[#M.FIND]
    local q = (query or ""):lower()
    local fac = playerFaction()
    local myClass
    if UnitClass then local _; _, myClass = UnitClass("player") end
    myClass = myClass and (myClass:sub(1, 1) .. myClass:sub(2):lower())
    local pw = self:PlayerWorld()
    local out = {}
    for _, r in ipairs(svc) do
        if cat.test(r) then
            local keep = true
            if self.db.ownFaction and fac and r.friendly ~= "" and not r.friendly:find(fac, 1, true) then keep = false end
            if keep and opts.tier and r.tier ~= opts.tier then keep = false end
            if keep and q ~= "" then
                keep = r.name:lower():find(q, 1, true) or r.sub:lower():find(q, 1, true) or (Z:ZoneName(r.zone) or ""):lower():find(q, 1, true)
            end
            if keep then
                r.dist = self:ServiceDist(r, pw)
                out[#out + 1] = r
            end
        end
    end
    local sort = opts.sort or "near"
    local function zname(r) return Z:ZoneName(r.zone) or "" end
    local FAR = math.huge
    table.sort(out, function(a, b)
        if cat.cls then
            local am, bm = (a.class == myClass) and 0 or 1, (b.class == myClass) and 0 or 1
            if am ~= bm then return am < bm end
        end
        if sort == "rank" and a.tier ~= b.tier then return a.tier > b.tier end
        if sort == "zone" then
            local za, zb = zname(a), zname(b)
            if za ~= zb then return za < zb end
        end
        local da, db = a.dist or FAR, b.dist or FAR
        if da ~= db then return da < db end
        if a.tier ~= b.tier then return a.tier > b.tier end
        local za, zb = zname(a), zname(b)
        if za ~= zb then return za < zb end
        return a.name < b.name
    end)
    return out, nil, cat
end

function M:ServiceLoc(r)
    return { npc = r.name, area = r.area, x = r.x, y = r.y }
end

-- uiMap for a service record (nil when the client has no map for it)
function M:ServiceMap(r)
    local ix = Z.index
    if not ix then return nil end
    return (Z.Travel and Z.Travel:MapFor(r.area)) or ix.areaToMap[r.area]
end

---------------------------------------------------------------------
-- Dungeon entrances: locations from QuestieDB, level ranges from AtlasLoot when it is installed
---------------------------------------------------------------------
-- QuestieDB also lists later expansions; these are the ones that belong to this game
local INSTANCES = {
    209, 491, 717, 718, 719, 721, 722, 796, 1176, 1337, 1477, 1581, 1583, 1584, 2017, 2057, 2100, 2437, 2557,
    16544, 16550, 16554, 16611, 16620, 16667, 16732, 16842, 16919,
}
local RAIDS = { 1977, 2159, 2677, 2717, 3428, 3429, 3456 }
local ONLY = { [717] = "A", [2437] = "H" }        -- city dungeons the other faction cannot walk into

local function key(s)
    s = tostring(s or ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return (s:lower():gsub("^%s*the%s+", ""):gsub("[^%a%d]", ""))
end

-- level ranges by area id and by name
local function atlasLevels()
    local byId, byName = {}, {}
    local A = _G.AtlasLoot
    if not (A and A.ItemDB) then return byId, byName, false end
    local addon = "AtlasLootClassic_DungeonsAndRaids"
    if not A.ItemDB:Get(addon) then
        local load = (_G.C_AddOns and _G.C_AddOns.LoadAddOn) or _G.LoadAddOn
        if load then pcall(load, addon) end
    end
    local store = A.ItemDB:Get(addon)
    if not store then return byId, byName, false end
    for _, k in ipairs(A.ItemDB:GetModuleList(addon)) do
        local c = store[k]
        local r = c and type(c.LevelRange) == "table" and c.LevelRange
        if r and r[2] and r[3] then
            local name = key((c.GetName and c:GetName(true)) or c.name or k)
            local e = (c.MapID and byId[c.MapID]) or byName[name] or { lo = r[2], hi = r[3] }
            e.lo, e.hi = min(e.lo, r[2]), max(e.hi, r[3])      -- several wings share one entrance
            if c.MapID then byId[c.MapID] = e end
            byName[name] = e
        end
    end
    return byId, byName, true
end

-- dungeons and raids with their level range and entrance (built once)
function M:Dungeons()
    if self.dungeonList then return self.dungeonList end
    local ix = Z and Z:BuildIndex()
    if not ix then return {} end
    local byId, byName, haveLevels = atlasLevels()
    local out = {}
    -- add one dungeon or raid to the list
    local function add(id, raid)
        local d = ix.dungeons[id]
        if not (d and d[1] and type(d[4]) == "table") then return end
        local lv = byId[id] or byName[key(d[1])]
        local sub = raid and "Raid" or "Dungeon"
        if lv then sub = ("%s, level %d-%d"):format(sub, lv.lo, lv.hi) end
        for _, at in ipairs(d[4]) do
            if at[1] and at[2] and at[3] and at[2] >= 0 then
                out[#out + 1] = { id = -id, name = d[1], sub = sub, area = at[1], zone = ix.root(at[1]), x = at[2], y = at[3],
                    friendly = ONLY[id] or "", tier = 0, dungeon = true, raid = raid or nil,
                    lo = lv and lv.lo or (raid and 60) or 99, hi = lv and lv.hi or (raid and 60) or 99 }
            end
        end
    end
    for _, id in ipairs(INSTANCES) do add(id, false) end
    for _, id in ipairs(RAIDS) do add(id, true) end
    if haveLevels then self.dungeonList = out end     -- otherwise look again next time, AtlasLoot may load late
    return out
end

---------------------------------------------------------------------
-- The Find tree and its grouped results
---------------------------------------------------------------------
M.CLASSES, M.PROF_NAMES = CLASSES, {}
for _, p in ipairs(PROFS) do M.PROF_NAMES[#M.PROF_NAMES + 1] = p[1] end

M.TREE = {
    { key = "here", label = "In this zone", icon = "compass" },
    { key = "dungeon", label = "Dungeons & raids", icon = "lock" },
    { group = "prof", label = "Professions", icon = "prof:Blacksmithing", kids = {} },
    { group = "class", label = "Class trainers", icon = "crown", kids = {} },
    { group = "travel", label = "Travel", icon = "flight", kids = {
        { key = "flight", label = "Flight masters", icon = "flight" }, { key = "inn", label = "Innkeepers", icon = "inn" },
        { key = "stable", label = "Stable masters", icon = "stable" } } },
    { group = "service", label = "Services", icon = "coin", kids = {
        { key = "bank", label = "Bankers", icon = "bag" }, { key = "ah", label = "Auctioneers", icon = "flip" },
        { key = "repair", label = "Repair vendors", icon = "repair" }, { key = "vendor", label = "All vendors", icon = "coin" },
        { key = "trainers", label = "Other trainers", icon = "log" } } },
    { key = "item", label = "Items and patterns", icon = "craft" },
    { key = "all", label = "Everything", icon = "rail:zones" },
}
for _, name in ipairs(M.PROF_NAMES) do
    local kids = M.TREE[3].kids
    kids[#kids + 1] = { key = "prof:" .. name, label = name, icon = "prof:" .. name }
end
for _, c in ipairs(CLASSES) do
    local kids = M.TREE[4].kids
    kids[#kids + 1] = { key = "class:" .. c, label = c, icon = "class:" .. c }
    M.FIND[#M.FIND + 1] = { key = "class:" .. c, label = c .. " trainers", test = function(r) return r.trainer and r.class == c end }
end
M.FIND[#M.FIND + 1] = { key = "dungeon", label = "Dungeons & raids", test = function(r) return r.dungeon end }
M.FIND[#M.FIND + 1] = { key = "here", label = "In this zone", test = function() return true end }

local function findCat(k)
    for _, c in ipairs(M.FIND) do if c.key == k then return c end end
end

function M:FactionHides(r, fac)
    return self.db.ownFaction and fac and r.friendly ~= "" and not r.friendly:find(fac, 1, true) and true or false
end

-- how many results each tree entry holds (faction filter applied)
function M:Counts()
    local svc = self:Services()
    if not svc then return {} end
    local fac, out = M.PlayerFaction(), {}
    local function bump(k) out[k] = (out[k] or 0) + 1 end
    local here = Z:CurrentZone()
    local seen = {}
    -- count a result in its category unless it belongs to the other faction
    local function count(r)
        if self:FactionHides(r, fac) then return end
        if here and r.zone == here then bump("here") end
        if r.dungeon then                          -- a place with two entrances is still one dungeon
            if seen[r.id] then return end
            seen[r.id] = true
        end
        bump("all")
        if r.dungeon then bump("dungeon") end
        if r.trainer and r.prof then bump("prof:" .. r.prof) end
        if r.trainer and r.class then bump("class:" .. r.class) end
        if r.trainer and not r.prof and not r.class then bump("trainers") end
        for _, k in ipairs({ "flight", "inn", "stable", "bank", "ah", "repair", "vendor" }) do if r[k] then bump(k) end end
    end
    for _, r in ipairs(svc) do count(r) end
    for _, r in ipairs(self:Dungeons()) do count(r) end
    return out
end

-- which ways a category can be grouped
function M.Modes(catKey)
    if catKey == "here" then return { "kind", "near" } end
    if catKey == "item" then return { "item" } end
    if catKey == "dungeon" then return { "zone", "level", "near" } end
    if catKey:sub(1, 5) == "prof:" then return { "zone", "rank", "near" } end
    return { "zone", "near" }
end

local RANK_NAME = { [6] = "Grand Master", [5] = "Master", [4] = "Artisan", [3] = "Expert", [2] = "Journeyman", [1] = "Apprentice", [0] = "No rank listed" }
local KINDS = { "Dungeons & raids", "Profession trainers", "Class trainers", "Travel", "Bank, auction and repair", "Other trainers", "Vendors" }
local function kindOf(r)
    if r.dungeon then return 1 end
    if r.trainer and r.prof then return 2 end
    if r.trainer and r.class then return 3 end
    if r.flight or r.inn or r.stable then return 4 end
    if r.bank or r.ah or r.repair then return 5 end
    if r.trainer then return 6 end
    return 7
end

-- Grouped results for the window.
--   opts.mode: one of M.Modes(catKey);  opts.open: { [groupKey] = true/false } overrides;  opts.all: true/false opens or closes every group
-- returns rows ({header=true,...} or records), info { total, here (zone name), groups }, error, note
function M:Grouped(catKey, query, opts)
    opts = opts or {}
    local mode = opts.mode or M.Modes(catKey)[1]
    local q = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local here = Z and Z:BuildIndex() and Z:CurrentZone() or nil
    local list, note = {}, nil
    if catKey == "item" then
        local found, why, _, itemNote = self:SearchItems(query)
        if not found then return nil, nil, why end
        list, note = found, itemNote
    else
        local svc, why = self:Services()
        if not svc then return nil, nil, why end
        local cat = findCat(catKey) or findCat("all")
        local fac, pw = M.PlayerFaction(), self:PlayerWorld()
        local function take(r)
            if not cat.test(r) or self:FactionHides(r, fac) then return end
            if catKey == "here" and r.zone ~= here then return end
            if q ~= "" and not (r.name:lower():find(q, 1, true) or r.sub:lower():find(q, 1, true)
                or (Z:ZoneName(r.zone) or ""):lower():find(q, 1, true)) then return end
            r.dist = self:ServiceDist(r, pw)
            list[#list + 1] = r
        end
        for _, r in ipairs(svc) do take(r) end
        if catKey == "dungeon" or catKey == "all" or catKey == "here" then
            for _, r in ipairs(self:Dungeons()) do take(r) end
        end
    end

    local FAR = math.huge
    local function nearer(a, b)
        local da, db = a.dist or FAR, b.dist or FAR
        if da ~= db then return da < db end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end
    local total, seen = 0, {}
    for _, r in ipairs(list) do
        if not r.dungeon or not seen[r.id] then total = total + 1 end
        if r.dungeon then seen[r.id] = true end
    end
    local info = { total = total, here = here and Z:ZoneName(here) or nil, groups = 0 }
    if mode == "near" then
        table.sort(list, nearer)
        return list, info, nil, note
    end

    if mode == "level" then                    -- one line per dungeon: its nearer entrance
        local best, order = {}, {}
        for _, r in ipairs(list) do
            local b = best[r.id]
            if not b then order[#order + 1] = r.id end
            if not b or nearer(r, b) then best[r.id] = r end
        end
        list = {}
        for _, id in ipairs(order) do list[#list + 1] = best[id] end
    end

    local groups, byKey = {}, {}
    for _, r in ipairs(list) do
        local k, title, order
        if mode == "rank" then k, title, order = r.tier, RANK_NAME[r.tier] or "Other", -r.tier
        elseif mode == "kind" then local n = kindOf(r); k, title, order = n, KINDS[n], n
        elseif mode == "level" then k, title, order = r.raid and 2 or 1, r.raid and "Raids" or "Dungeons", r.raid and 2 or 1
        elseif mode == "item" then k, title, order = r.itemId, r.itemName, #groups + 1
        else k, title = r.zone, Z:ZoneName(r.zone) or "?" end
        local g = byKey[k]
        if not g then
            g = { header = true, clickable = true, key = tostring(catKey) .. ":" .. mode .. ":" .. tostring(k), title = title, order = order,
                here = (mode == "zone" and k == here) or nil, items = {} }
            byKey[k] = g
            groups[#groups + 1] = g
        end
        g.items[#g.items + 1] = r
        if r.dist and (not g.dist or r.dist < g.dist) then g.dist = r.dist end
    end

    table.sort(groups, function(a, b)
        if mode == "zone" then
            if (a.here or false) ~= (b.here or false) then return a.here and true or false end
            local da, db = a.dist or FAR, b.dist or FAR
            if da ~= db then return da < db end
            return a.title < b.title
        end
        return a.order < b.order
    end)

    local rows = {}
    for i, g in ipairs(groups) do
        if mode ~= "item" then
            table.sort(g.items, function(a, b)
                if mode == "zone" and a.tier ~= b.tier then return a.tier > b.tier end
                if mode == "level" and a.lo ~= b.lo then return a.lo < b.lo end
                if mode == "rank" and here then
                    local ha, hb = a.zone == here, b.zone == here
                    if ha ~= hb then return ha end
                end
                return nearer(a, b)
            end)
        end
        local open
        if mode == "zone" then open = g.here or (i == 1)
        elseif mode == "kind" then open = g.order ~= 7 or #groups == 1
        else open = true end
        -- your own zone has nothing: also open the nearest zone that does
        if mode == "zone" and i == 2 and groups[1].here and #groups[1].items < 3 then open = true end
        if q ~= "" then open = true end
        if opts.all ~= nil then open = opts.all end
        if opts.open and opts.open[g.key] ~= nil then open = opts.open[g.key] end
        g.open, g.count = open and true or false, #g.items
        rows[#rows + 1] = g
        if g.open then for _, r in ipairs(g.items) do rows[#rows + 1] = r end end
    end
    info.groups = #groups
    return rows, info, nil, note
end

---------------------------------------------------------------------
-- Enable / probe
---------------------------------------------------------------------
function M:OnEnable()
    self.char.notes = self.char.notes or {}
    self.db.notes = self.db.notes or {}
    if not self.db.sizeMigrated then                 -- pins read small next to the game's markers
        if self.db.pinSize == 20 then self.db.pinSize = 24 end
        self.db.sizeMigrated = true
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnWorld")
    self:RegisterEvent("ADDON_LOADED", "OnAddonLoaded")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", "OnZone")
    self:HookMinimap()
    self:HookMap()
    self.dirty = true
end

function M:OnWorld() self:HookMap(); self:HookMinimap() end
function M:OnZone()
    local UI = self.UI
    if UI and UI.frame and UI.frame:IsShown() then UI.open = {}; UI:Refresh() end
end
function M:OnAddonLoaded(_, name) if name == "Blizzard_WorldMap" then self:HookMap() end end

function M:OnDisable()
    for _, p in ipairs(mapPins) do p:Hide() end
    for _, p in ipairs(miniPins) do p:Hide() end
    if self.mapButton then self.mapButton:Hide() end
    if self.mapLayer then self.mapLayer:Hide() end
    if self.miniLayer then self.miniLayer:Hide() end
    if self.UI and self.UI.frame then self.UI.frame:Hide() end
end

local function yn(v) return v and "|cff6fe07ayes|r" or "|cffff6060NO|r" end

-- the Waymarks report: which QuestieDB parts this client has
function M:Probe()
    local L = {}
    local function add(s) L[#L + 1] = s end
    add("|cffe8b34fWaymarks: what this client has|r")
    local wm = _G.WorldMapFrame
    add(("world map: frame %s, canvas %s, GetMapID %s, canvas scale %s"):format(yn(wm), yn(self.canvas), yn(wm and wm.GetMapID),
        yn(wm and wm.GetCanvasScale)))
    local map, x, y = self:PlayerSpot()
    add(("your position: %s"):format(map and ("%s %.1f, %.1f"):format(self:MapName(map), x * 100, y * 100) or "|cffff6060unknown|r (cannot place notes at your feet here)"))
    local size = map and mapYards(map)
    add(("map size in yards (needed for the minimap): %s"):format(size and ("%d x %d"):format(size[1], size[2]) or "|cffff6060unknown|r (minimap pins will not show)"))
    add(("minimap: zoom %s, rotate %s, facing %s, indoors call %s"):format(Minimap and Minimap.GetZoom and tostring(Minimap:GetZoom()) or "?",
        GetCVar and tostring(GetCVar("rotateMinimap")) or "?", GetPlayerFacing and "yes" or "NO", yn(IsIndoors)))
    local p1 = mapPins[1]
    if p1 then
        local function g(o, m, ...) if o and o[m] then local ok, v = pcall(o[m], o, ...); return ok and tostring(v) or "?" end return "-" end
        add(("first map pin: shown %s, size %s, scale %s, effective scale %s, alpha %s, level %s, strata %s, left %s, top %s, icon %s"):format(
            g(p1, "IsShown"), g(p1, "GetWidth"), g(p1, "GetScale"), g(p1, "GetEffectiveScale"), g(p1, "GetEffectiveAlpha"), g(p1, "GetFrameLevel"),
            g(p1, "GetFrameStrata"), g(p1, "GetLeft"), g(p1, "GetTop"), g(p1.icon, "GetTexture")))
    else
        add("first map pin: none built yet (open the world map on a map that has a note)")
    end
    add(("notes: %d shared, %d on this character"):format(#self:List("shared"), #self:List("char")))
    local svc, why = self:Services()
    if svc then
        local parts = {}
        for _, key in ipairs({ "flight", "inn", "bank", "ah", "stable", "repair" }) do
            for _, c in ipairs(M.FIND) do
                if c.key == key then
                    local n = 0
                    for _, r in ipairs(svc) do if c.test(r) then n = n + 1 end end
                    parts[#parts + 1] = c.label .. " " .. n
                end
            end
        end
        add("Find data: " .. #svc .. " NPCs. " .. table.concat(parts, ", "))
        local enchant = self:Search("prof:Enchanting", "")
        if enchant then
            local names = {}
            for i = 1, min(4, #enchant) do names[#names + 1] = enchant[i].sub .. " (" .. enchant[i].name .. ")" end
            add("Enchanting trainers found: " .. #enchant .. (#names > 0 and (", e.g. " .. table.concat(names, ", ")) or ""))
        end
    else
        add("Find data: |cffff6060" .. tostring(why) .. "|r")
    end
    return L
end

-- /et handy commands
function M:Command(arg, rest)
    if arg == "probe" then
        for _, l in ipairs(self:Probe()) do print(l) end
    elseif not self.enabled then
        ns:Print("Waymarks is switched off (settings > Modules).")
    elseif arg == "find" then
        self.UI:Open("find")
    elseif arg == "list" or arg == "" and (rest or "") == "" then
        self.UI:Open()
    else
        self.UI:AddHere(rest ~= "" and rest or arg)
    end
end
