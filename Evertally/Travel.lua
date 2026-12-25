-- Travel helper for the Zones module: remembers the flight paths you have discovered (read from the
-- flight map whenever you open one) and turns that into "how do I get to <zone>" directions.
-- Nothing here is guessed about routes: only flight paths the client has shown you are used.
local ADDON, ns = ...
local Z = ns.Zones
local T = {}
Z.Travel = T
local floor, sqrt = math.floor, math.sqrt

-- QuestieDB's Era/Forever npcFlags are its own packed bits: 8 = flight master (8192 is the STABLE master).
local FLIGHTMASTER = 8
local DEFAULT_SPEED = 7          -- yards per second on foot

local function split(name)
    local short, zone = tostring(name or ""):match("^(.-),%s*(.+)$")
    return short or tostring(name or ""), zone
end

-- Taxi labels abbreviate zones ("Tirisfal", "Stranglethorn"): match a label to a zone name loosely.
local function zoneLabelMatches(label, zoneName)
    if not (label and zoneName) then return false end
    label, zoneName = label:lower(), zoneName:lower()
    if label == zoneName then return true end
    if #label >= 4 and zoneName:sub(1, #label) == label then return true end
    return false
end
T.ZoneLabelMatches = zoneLabelMatches

local function lookupZone(label, nameToZone)
    if not label then return nil end
    if nameToZone[label] then return nameToZone[label] end
    for name, zone in pairs(nameToZone) do
        if zoneLabelMatches(label, name) then return zone end
    end
end

-- saved flight paths
local function store()
    local c = Z.char
    c.taxi = c.taxi or {}
    local t = c.taxi
    t.nodes = t.nodes or {}      -- [full name] = { known = true, seen = time }
    t.links = t.links or {}      -- [from full name][to full name] = hops
    if (t.rev or 0) < 2 then
        -- 0.7.1 also stored nodes the map listed as DISTANT (which can mean "not discovered"); rebuild from links
        t.nodes = {}
        for from, tos in pairs(t.links) do
            t.nodes[from] = { known = true, seen = 0 }
            for to in pairs(tos) do t.nodes[to] = { known = true, seen = 0 } end
        end
        t.rev = 2
    end
    return t
end

---------------------------------------------------------------------
-- Reading the flight map (only available while one is open)
---------------------------------------------------------------------
-- Returns a list of { name, kind, hops, x, y } from whichever API this client has, plus the method used.
function T:ReadMap()
    local out = {}
    if type(NumTaxiNodes) == "function" and type(TaxiNodeName) == "function" then
        local ok = pcall(function()
            for i = 1, NumTaxiNodes() do
                local x, y
                if TaxiNodePosition then x, y = TaxiNodePosition(i) end
                out[#out + 1] = {
                    name = TaxiNodeName(i),
                    kind = TaxiNodeGetType and TaxiNodeGetType(i) or "?",
                    hops = GetNumRoutes and GetNumRoutes(i) or nil,
                    x = x, y = y,
                }
            end
        end)
        if ok and #out > 0 then return out, "legacy taxi API" end
        out = {}
    end
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        local mapID
        if GetTaxiMapID then pcall(function() mapID = GetTaxiMapID() end) end
        if not mapID and C_Map and C_Map.GetBestMapForUnit then mapID = C_Map.GetBestMapForUnit("player") end
        local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
        if ok and type(nodes) == "table" then
            for _, n in ipairs(nodes) do
                local state = n.state
                local kind = "?"
                if Enum and Enum.FlightPathState then
                    if state == Enum.FlightPathState.Current then kind = "CURRENT"
                    elseif state == Enum.FlightPathState.Reachable then kind = "REACHABLE"
                    elseif state == Enum.FlightPathState.Unreachable then kind = "DISTANT" end
                end
                local pos = n.position
                out[#out + 1] = { name = n.name, kind = kind, x = pos and pos.x, y = pos and pos.y }
            end
            if #out > 0 then return out, "C_TaxiMap" end
        end
    end
    return out, nil
end

-- Called on TAXIMAP_OPENED.
function T:Record()
    local list, how = self:ReadMap()
    if not how then return end
    local t = store()
    local current
    for _, n in ipairs(list) do
        if n.kind == "CURRENT" then current = n.name end
    end
    -- only CURRENT and REACHABLE are certain to be yours; DISTANT may simply be a node you have not found
    for _, n in ipairs(list) do
        if n.name and (n.kind == "CURRENT" or n.kind == "REACHABLE") and not n.name:find("^Generic") and not n.name:find("^zz") then
            t.nodes[n.name] = { known = true, seen = (time and time()) or 0 }
        end
    end
    if current then
        t.links[current] = {}
        for _, n in ipairs(list) do
            if n.kind == "REACHABLE" then t.links[current][n.name] = n.hops or 1 end
        end
    end
    t.lastHow = how
end

-- Everything useful for diagnosing the flight/route code, as a list of lines.
function T:DebugLines()
    local L = {}
    local function add(fmt, ...) L[#L + 1] = select("#", ...) > 0 and string.format(fmt, ...) or fmt end
    local function yes(v) return v and "yes" or "no" end
    add("Evertally %s debug", tostring(ns.version))
    if GetBuildInfo then
        local ok, v, b, d, toc = pcall(GetBuildInfo)
        if ok then add("Client: %s build %s (%s) interface %s", tostring(v), tostring(b), tostring(d), tostring(toc)) end
    end
    add("Player: %s %s level %s, faction %s",
        tostring((UnitRace and select(2, UnitRace("player")))), tostring((UnitClass and select(2, UnitClass("player")))),
        tostring(UnitLevel and UnitLevel("player")), tostring(UnitFactionGroup and UnitFactionGroup("player")))
    add("-- APIs")
    add("NumTaxiNodes=%s TaxiNodeName=%s TaxiNodeGetType=%s TaxiNodePosition=%s GetNumRoutes=%s",
        yes(type(NumTaxiNodes) == "function"), yes(type(TaxiNodeName) == "function"),
        yes(type(TaxiNodeGetType) == "function"), yes(type(TaxiNodePosition) == "function"), yes(type(GetNumRoutes) == "function"))
    add("C_TaxiMap.GetAllTaxiNodes=%s GetTaxiMapID=%s", yes(C_TaxiMap and C_TaxiMap.GetAllTaxiNodes), yes(type(GetTaxiMapID) == "function"))
    add("C_Map.GetWorldPosFromMapPos=%s GetMapWorldSize=%s CreateVector2D=%s",
        yes(C_Map and C_Map.GetWorldPosFromMapPos), yes(C_Map and C_Map.GetMapWorldSize), yes(type(CreateVector2D) == "function"))
    add("C_Map.GetMapPosFromWorldPos=%s GetMapInfo=%s", yes(C_Map and C_Map.GetMapPosFromWorldPos), yes(C_Map and C_Map.GetMapInfo))
    add("GetProfessions=%s GetSkillLineInfo=%s IsPlayerSpell=%s GetFactionInfoByID=%s",
        yes(type(GetProfessions) == "function"), yes(type(GetSkillLineInfo) == "function"),
        yes(type(IsPlayerSpell) == "function"), yes(type(GetFactionInfoByID) == "function"))
    add("Frames: TaxiFrame=%s FlightMapFrame=%s TaxiRouteMap=%s", yes(_G.TaxiFrame), yes(_G.FlightMapFrame), yes(_G.TaxiRouteMap))
    add("TAXIMAP_OPENED seen this session: %s", yes(Z.taxiSeen))

    add("C_Reputation.GetFactionDataByID=%s", yes(C_Reputation and C_Reputation.GetFactionDataByID))
    add("-- Position")
    pcall(Z.BuildIndex, Z)   -- zone lookup needs the quest index
    local m, px, py = Z:PlayerPos()
    add("map=%s x=%s y=%s zone=%s (%s)", tostring(m), px and string.format("%.1f", px) or "nil", py and string.format("%.1f", py) or "nil",
        tostring((Z:CurrentZone())), tostring(Z:CurrentZone() and Z:ZoneName((Z:CurrentZone()))))
    if m and px and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(px / 100, py / 100))
        if ok and cont and pos then
            local wx, wy = pos:GetXY()
            add("World position test: continent %s, x=%.0f y=%.0f", tostring(cont), wx, wy)
        else
            add("World position test: failed (%s)", tostring(cont))
        end
    end
    if m and px and C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(px / 100, py / 100))
        if ok and cont and pos then
            local ok2, map, mp = pcall(C_Map.GetMapPosFromWorldPos, cont, pos)
            add("Round trip test: map %s -> world -> map %s (zone %s)", tostring(m), tostring(ok2 and map),
                tostring(ok2 and map and Z:ZoneForMap(map) and Z:ZoneName((Z:ZoneForMap(map)))))
        end
    end
    if m and C_Map and C_Map.GetMapWorldSize then
        local ok, w, h = pcall(C_Map.GetMapWorldSize, m)
        add("Map world size test: %s %s", tostring(ok and w), tostring(ok and h))
    end

    add("-- Flight map (only while it is open)")
    local list, how = self:ReadMap()
    if how then
        add("Open via %s, %d nodes:", how, #list)
        for i, n in ipairs(list) do
            if i <= 60 then
                add("  %s [%s]%s pos=%s,%s", tostring(n.name), tostring(n.kind), n.hops and (" hops=" .. n.hops) or "",
                    tostring(n.x and string.format("%.3f", n.x)), tostring(n.y and string.format("%.3f", n.y)))
            end
        end
    else
        add("No flight map open (or no readable API).")
    end

    add("-- Remembered")
    local t = store()
    local names = {}
    for name in pairs(t.nodes) do names[#names + 1] = name end
    table.sort(names)
    add("%d discovered paths:", #names)
    for _, name in ipairs(names) do add("  %s", name) end
    local froms = {}
    for from in pairs(t.links) do froms[#froms + 1] = from end
    table.sort(froms)
    for _, from in ipairs(froms) do
        local tos = {}
        for to, h in pairs(t.links[from]) do tos[#tos + 1] = to .. "(" .. tostring(h) .. ")" end
        table.sort(tos)
        add("From %s reaches: %s", from, table.concat(tos, "; "))
    end
    local fms = self:FlightMasters()
    add("Flight masters in quest data: %s", tostring(fms and #fms or "n/a"))
    -- distances behind the "minutes away" numbers in Best for me
    local mark = #L
    add("-- Map art check (for a zone mini map) --")
    do
        local cm = _G.C_Map
        for _, fn in ipairs({ "GetMapArtID", "GetMapArtLayers", "GetMapArtLayerTextures", "GetMapArtBackgroundAtlas", "GetMapArtHelpTextPosition" }) do
            add("C_Map.%s: %s", fn, cm and cm[fn] and "yes" or "no")
        end
        local map = Z:CurrentZone() and self:MapFor(Z:CurrentZone())
        add("probe map id: %s", tostring(map))
        if map and cm then
            if cm.GetMapArtID then add("art id: %s", tostring(select(2, pcall(cm.GetMapArtID, map)))) end
            if cm.GetMapArtLayers then
                local ok, layers = pcall(cm.GetMapArtLayers, map)
                add("layers: %s", ok and type(layers) == "table" and tostring(#layers) or tostring(layers))
                if ok and type(layers) == "table" and layers[1] then
                    local l = layers[1]
                    add("layer1: tile %sx%s, layer %sx%s", tostring(l.tileWidth), tostring(l.tileHeight), tostring(l.layerWidth), tostring(l.layerHeight))
                end
            end
            if cm.GetMapArtLayerTextures then
                local ok, tex = pcall(cm.GetMapArtLayerTextures, map, 1)
                add("layer textures: %s", ok and type(tex) == "table" and (#tex .. " first=" .. tostring(tex[1])) or tostring(tex))
            end
        end
    end
    do
        local rname, rfile, rid = UnitRace("player")
        local P = Z:Profile()
        local lib = Z.index and Z.index.lib
        local masks = lib and lib.Enum and lib.Enum.raceMaskById
        add("-- Who the quest filter thinks you are --")
        add("UnitRace: %s / %s / id %s   mask used %s   (lib mask for id: %s)   class mask %s level %s faction %s", tostring(rname), tostring(rfile), tostring(rid),
            tostring(P.raceMask), tostring(masks and masks[rid]), tostring(P.classMask), tostring(P.level), tostring(P.faction))
        local rk = lib and lib.Enum and lib.Enum.raceKeys
        if rk then local t = {}; for k, v in pairs(rk) do t[#t + 1] = k .. "=" .. tostring(v) end; table.sort(t); add("raceKeys: %s", table.concat(t, " ")) end
        if masks then local t = {}; for k, v in pairs(masks) do t[#t + 1] = tostring(k) .. "=" .. tostring(v) end; table.sort(t); add("raceMaskById: %s", table.concat(t, " ")) end
    end
    add("-- Distance check (Best for me) --")
    local _, px, py = Z:PlayerPos()
    local here = Z:CurrentZone()
    add("You: zone %s map %s pos %s,%s speed %s", tostring(here), tostring(here and self:MapFor(here)), tostring(px), tostring(py), tostring(self:Speed()))
    local w = here and px and { self:World(here, px, py) }
    add("You world: %s", w and table.concat({ tostring(w[1]), tostring(w[2]), tostring(w[3]) }, ", ") or "n/a")
    local list = Z:ZoneList("fit")
    for _, st in ipairs(list or {}) do
        local hub = Z:FirstHub(st.zone)
        local hw = hub and { self:World(hub.area or st.zone, hub.x, hub.y) }
        local d
        if w and hw and w[1] and hw[1] == w[1] then d = math.sqrt((w[2] - hw[2]) ^ 2 + (w[3] - hw[3]) ^ 2) end
        add("%s: hub %s (%s,%s) area %s map %s world %s,%s,%s straight line %s yd, planner %s", st.name, hub and tostring(hub.npc) or "none",
            hub and tostring(hub.x) or "-", hub and tostring(hub.y) or "-", hub and tostring(hub.area) or "-",
            tostring(self:MapFor(hub and hub.area or st.zone)), hw and tostring(hw[1]) or "-", hw and tostring(hw[2]) or "-", hw and tostring(hw[3]) or "-",
            d and string.format("%.0f", d) or "n/a", st.travel and tostring(st.travel.min) or "n/a")
    end
    -- move the distance block to the top so it is the first thing you see
    local block = {}
    for i = #L, mark + 1, -1 do table.insert(block, 1, table.remove(L, i)) end
    for i = #block, 1, -1 do table.insert(L, 2, block[i]) end
    return L
end

function T:Dump()
    self:ShowDebug()
end

-- Copyable window: text is pre-selected, press Ctrl+C.
function T:ShowDebug()
    local lines = self:DebugLines()
    local f = self.debugFrame
    if not f then
        f = CreateFrame("Frame", "EvertallyDebug", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        self.debugFrame = f
        f:SetSize(680, 460)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        if f.SetBackdrop then
            f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            f:SetBackdropColor(0.06, 0.06, 0.08, 0.98)
            f:SetBackdropBorderColor(0.9, 0.65, 0.3, 0.9)
        end
        local title = ns.Widgets.Header(f, "Evertally debug info")
        title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
        local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
        hint:SetText("The text below is already selected: press Ctrl+C, then paste it into a bug report.")
        hint:SetTextColor(0.9, 0.75, 0.4)
        local close = ns.Widgets.Button(f, "Close", 70, function() f:Hide() end)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)

        local scroll = CreateFrame("ScrollFrame", nil, f)
        scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -56)
        scroll:SetSize(650, 392)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        edit:SetWidth(640)
        edit:SetTextInsets(4, 4, 4, 4)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        scroll:SetScrollChild(edit)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local cur = self:GetVerticalScroll()
            local max = math.max(0, edit:GetHeight() - self:GetHeight())
            self:SetVerticalScroll(math.min(max, math.max(0, cur - delta * 40)))
        end)
        f.edit = edit
        ns.EscClose("EvertallyDebug")
    end
    f.edit:SetText(table.concat(lines, "\n"))
    f.edit:SetHeight(math.max(392, (#lines + 1) * 14))
    f:Show()
    f.edit:SetFocus()
    f.edit:HighlightText()
end

-- A button that appears next to the flight map while it is open.
function T:ShowButton(show)
    local b = self.debugBtn
    if show and not b then
        b = ns.Widgets.Button(UIParent, "Evertally: copy debug info", 190, function() T:ShowDebug() end)
        b:SetHeight(24)
        b:SetFrameStrata("FULLSCREEN_DIALOG")
        self.debugBtn = b
    end
    if not b then return end
    if show then
        b:ClearAllPoints()
        local anchor = _G.TaxiFrame or _G.FlightMapFrame
        if anchor and anchor.GetObjectType then
            b:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
        else
            b:SetPoint("TOP", UIParent, "TOP", 0, -60)
        end
        b:Show()
    else
        b:Hide()
    end
end

---------------------------------------------------------------------
-- Flight masters from QuestieDB (locations only; no routes live there)
---------------------------------------------------------------------
function T:FlightMasters()
    if self.fms then return self.fms end
    local ix = Z:BuildIndex()
    if not ix then return nil end
    local E = ix.lib.Npc
    local flag = FLIGHTMASTER
    local en = ix.lib.Enum and ix.lib.Enum.npcFlags
    if en then flag = en.FLIGHT_MASTER or en.FlightMaster or flag end
    local list = {}
    local ok, ids = pcall(E.GetAllIds)
    if ok and type(ids) == "table" then
        for _, id in ipairs(ids) do
            local f = E.Get(id, "npcFlags")
            if f and floor(f / flag) % 2 == 1 then
                local spawns = E.Get(id, "spawns")
                local area, pt
                if type(spawns) == "table" then
                    for a, pts in pairs(spawns) do if pts[1] then area, pt = a, pts[1]; break end end
                end
                if area then
                    list[#list + 1] = { id = id, name = E.Get(id, "name"), friendly = E.Get(id, "friendlyToFaction") or "",
                        area = area, zone = ix.root(area), x = pt[1], y = pt[2] }
                end
            end
        end
    end
    self.fms = list
    return list
end

local function friendlyTo(fm, P)
    return fm.friendly:find(P.faction, 1, true) ~= nil
end

---------------------------------------------------------------------
-- Distances
---------------------------------------------------------------------
function T:Speed()
    local run
    if GetUnitSpeed then
        local ok, _, r = pcall(GetUnitSpeed, "player")
        if ok and type(r) == "number" and not (issecretvalue and issecretvalue(r)) and r > 0 then run = r end
    end
    return run or DEFAULT_SPEED
end

-- seconds to walk between two points (percent coords 0-100) on one zone map
function T:WalkSeconds(zone, x1, y1, x2, y2)
    local ix = Z.index
    local w, h = 1000, 670            -- rough zone size in yards when the client can't tell us
    local map = ix and self:MapFor(zone)
    if map and C_Map and C_Map.GetMapWorldSize then
        local ok, mw, mh = pcall(C_Map.GetMapWorldSize, map)
        if ok and mw and mw > 0 then w, h = mw, mh end
    end
    local dx, dy = (x2 - x1) / 100 * w, (y2 - y1) / 100 * h
    local yards = sqrt(dx * dx + dy * dy)
    return yards / self:Speed(), yards
end

local function fmtTime(sec)
    if sec < 60 then return "under a minute" end
    return string.format("about %d min", floor(sec / 60 + 0.5))
end

---------------------------------------------------------------------
-- Directions to a zone
---------------------------------------------------------------------
-- hub: the first hub location of the zone ({ x, y, area, npc }) or nil.
-- Returns { lines = {...}, waypoints = { { label, loc }, ... } }
function T:Plan(zone, hub)
    local P = Z.profile or Z:Profile()
    local zoneName = Z:ZoneName(zone)
    local lines, wps = {}, {}
    local here = Z:CurrentZone()
    local t = store()

    local fm, nfm = nil, 0
    local fms = self:FlightMasters()
    if fms then
        local best
        for _, f in ipairs(fms) do
            if f.zone == zone and friendlyTo(f, P) then
                nfm = nfm + 1
                local d = (hub and hub.x) and ((f.x - hub.x) ^ 2 + (f.y - hub.y) ^ 2) or 0
                if not best or d < best.d then best = { f = f, d = d } end
            end
        end
        fm = best and best.f
    end

    if here == zone then
        lines[#lines + 1] = "You are already in " .. zoneName .. "."
        if hub and hub.x then
            wps[#wps + 1] = { "Waypoint: " .. (hub.npc or "first stop"), hub }
            lines[#lines + 1] = "Head to " .. (hub.npc or "the first stop") .. string.format(" (%.0f, %.0f).", hub.x, hub.y)
        end
        return { lines = lines, waypoints = wps }
    end

    -- known flight path inside the destination zone?
    local destNode
    for name in pairs(t.nodes) do
        local _, z = split(name)
        if z and zoneLabelMatches(z, zoneName) then destNode = name break end
    end
    -- known direct link from a node in the zone you are in?
    local fromNode, hops
    if destNode and here then
        local hereName = Z:ZoneName(here)
        for from, to in pairs(t.links) do
            local _, fz = split(from)
            if zoneLabelMatches(fz, hereName) and to[destNode] then fromNode, hops = from, to[destNode]; break end
        end
    end

    if destNode and fromNode then
        local sf = split(fromNode)
        local st = split(destNode)
        lines[#lines + 1] = string.format("1. Take the flight from %s to %s%s.", sf, st,
            (hops and hops > 1) and (" (" .. hops .. " stops)") or "")
    elseif destNode then
        local st = split(destNode)
        lines[#lines + 1] = string.format("1. You know the %s flight path. Open the flight map at any flight master: if %s is listed, fly there.", st, st)
    else
        lines[#lines + 1] = string.format("1. You have no flight path in %s yet.", zoneName)
        if fm then
            lines[#lines + 1] = string.format("   Its flight master is %s at (%.0f, %.0f). Get there by land or by flying to the nearest town you know, then talk to them to unlock it.",
                fm.name, fm.x, fm.y)
        else
            lines[#lines + 1] = "   I have no flight master location for this zone in the quest data."
        end
        if not next(t.nodes) then
            lines[#lines + 1] = "   (Open the flight map at a flight master once, so I can learn the paths you already have.)"
        end
    end
    if fm then
        wps[#wps + 1] = { "Waypoint: flight master " .. fm.name, { x = fm.x, y = fm.y, area = fm.area, npc = fm.name } }
    end
    if hub and hub.x then
        if fm and fm.area == hub.area and not (destNode and nfm > 1) then
            local sec, yd = self:WalkSeconds(fm.area, fm.x, fm.y, hub.x, hub.y)
            lines[#lines + 1] = string.format("2. Walk from %s to %s (%.0f, %.0f): %s (~%d yards).",
                fm.name, hub.npc or "the first quest stop", hub.x, hub.y, fmtTime(sec), floor(yd + 0.5))
        else
            lines[#lines + 1] = string.format("2. Then head to %s (%.0f, %.0f).", hub.npc or "the first quest stop", hub.x, hub.y)
        end
        wps[#wps + 1] = { "Waypoint: " .. (hub.npc or "first quest stop"), hub }
    end
    return { lines = lines, waypoints = wps }
end

---------------------------------------------------------------------
-- Route planner: walk + flight paths you know + Horde zeppelins / neutral boat
-- Routes verified against Method's "All Travel Routes in WoW Forever" (Oct 2026):
--   Orgrimmar <-> Undercity, Undercity <-> Grom'gol, Orgrimmar <-> Grom'gol (zeppelins), Ratchet <-> Booty Bay (boat).
-- Alliance boats/trams are not modelled yet.
---------------------------------------------------------------------
local KALIMDOR = { [14] = 1, [17] = 1, [15] = 1, [16] = 1, [141] = 1, [148] = 1, [215] = 1, [331] = 1, [357] = 1,
    [361] = 1, [400] = 1, [405] = 1, [406] = 1, [440] = 1, [490] = 1, [618] = 1, [1377] = 1, [493] = 1,
    [1637] = 1, [1638] = 1, [1657] = 1 }
local function continentOf(zone) return KALIMDOR[zone] and "K" or "E" end

-- cities are separate maps next to their zone: (city zone) <-> (outside zone), minutes on foot
local ADJ = { [1497] = { 85, 2.5 }, [1637] = { 14, 3 }, [1638] = { 215, 2 }, [1657] = { 141, 3 } }
local function adjMinutes(a, b)
    if ADJ[a] and ADJ[a][1] == b then return ADJ[a][2] end
    if ADJ[b] and ADJ[b][1] == a then return ADJ[b][2] end
end

local TRANSPORT = {
    { group = "zep", kind = "zeppelin", town = "Undercity", zone = 85, npc = 3150, x = 61.78, y = 59.18, factions = "H" },
    { group = "zep", kind = "zeppelin", town = "Orgrimmar", zone = 14, npc = 9564, x = 50.82, y = 13.54, factions = "H" },
    { group = "zep", kind = "zeppelin", town = "Grom'gol", zone = 33, npc = 3149, x = 31.43, y = 29.91, factions = "H" },
    { group = "boat", kind = "boat", town = "Ratchet", zone = 17, npc = 9558, x = 63.54, y = 38.61, factions = "AH" },
    { group = "boat", kind = "boat", town = "Booty Bay", zone = 33, npc = 9559, x = 26.08, y = 73.35, factions = "AH" },
}
local TRANSPORT_MIN = { zeppelin = 5, boat = 5 }

-- UI map for a zone: QuestieDB's table, else a map with the same name (learned lazily)
function T:MapFor(zone)
    local ix = Z.index
    if not ix then return nil end
    local map = ix.areaToMap[zone]
    if map then return map end
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    if not ix.mapByName then
        ix.mapByName = {}
        for _, id in pairs(ix.areaToMap) do
            local ok, info = pcall(C_Map.GetMapInfo, id)
            if ok and info and info.name then ix.mapByName[info.name:lower()] = id end
        end
    end
    map = ix.mapByName[Z:ZoneName(zone):lower()]
    if map then ix.areaToMap[zone] = map end
    return map
end

-- world position of a point in a zone
function T:World(zone, x, y)
    local ix = Z.index
    local map = self:MapFor(zone)
    if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
    if ok and cont and pos then
        local wx, wy = pos:GetXY()
        return cont, wx, wy
    end
end

-- minutes to get from node a to node b on foot (or mount), nil when I can't tell
local CROSS_ZONE_DETOUR = 3.0
-- minutes to walk between two points
function T:WalkMinutes(a, b)
    if a.zone == b.zone then
        local sec = self:WalkSeconds(a.zone, a.x, a.y, b.x, b.y)
        return sec * 1.3 / 60
    end
    local adj = adjMinutes(a.zone, b.zone)
    if adj then return adj end
    if continentOf(a.zone) ~= continentOf(b.zone) then return nil end
    a.w = a.w or { self:World(a.zone, a.x, a.y) }
    b.w = b.w or { self:World(b.zone, b.x, b.y) }
    if a.w[1] and b.w[1] and a.w[1] == b.w[1] then
        local dx, dy = a.w[2] - b.w[2], a.w[3] - b.w[3]
        -- between zones the road is rarely straight (mountains, rivers, borders): allow a big detour
        return sqrt(dx * dx + dy * dy) * CROSS_ZONE_DETOUR / self:Speed() / 60
    end
end

-- Build the list of places the planner can use
function T:BuildNodes(P, startLoc, goal)
    local ix = Z.index
    local nodes = {}
    local t = store()
    nodes[#nodes + 1] = { kind = "start", label = "where you are", zone = startLoc.zone, x = startLoc.x, y = startLoc.y }
    nodes[#nodes + 1] = { kind = "goal", label = goal.npc or "your first quest stop", zone = goal.zone, x = goal.x, y = goal.y }

    local nameToZone = {}
    for zone in pairs(ix.byZone) do nameToZone[Z:ZoneName(zone)] = zone end
    for _, s in ipairs(Z.statList or {}) do nameToZone[s.name] = s.zone end
    -- cities have their own zone entries named like their taxi nodes
    local fms = self:FlightMasters() or {}
    local byZone = {}
    for _, f in ipairs(fms) do
        if friendlyTo(f, P) then
            byZone[f.zone] = byZone[f.zone] or {}
            table.insert(byZone[f.zone], f)
        end
    end
    for name in pairs(t.nodes) do
        -- cities have their own zone entry ("Undercity"); otherwise use the zone named after the comma
        local short, suffix = split(name)
        local zone = nameToZone[short]
        if not (zone and byZone[zone]) then zone = lookupZone(suffix, nameToZone) end
        local fm
        if zone and byZone[zone] then
            local list = byZone[zone]
            local ref = (zone == startLoc.zone and startLoc) or (zone == goal.zone and goal) or nil
            fm = list[1]
            if ref and ref.x then
                local bd
                for _, f in ipairs(list) do
                    local d = (f.x - ref.x) ^ 2 + (f.y - ref.y) ^ 2
                    if not bd or d < bd then fm, bd = f, d end
                end
            end
        end
        if fm then
            nodes[#nodes + 1] = { kind = "fp", name = name, short = split(name), zone = fm.zone, x = fm.x, y = fm.y,
                label = fm.name .. " (" .. split(name) .. " flight master)", fm = fm }
        end
    end
    for _, tr in ipairs(TRANSPORT) do
        if tr.factions:find(P.faction, 1, true) then
            local x, y = tr.x, tr.y
            nodes[#nodes + 1] = { kind = tr.kind, group = tr.group, town = tr.town, zone = tr.zone, x = x, y = y,
                label = "the " .. tr.town .. " " .. tr.kind .. " master", npcId = tr.npc }
        end
    end
    return nodes
end

-- flight-network components from the maps you have opened
local function components(t)
    local parent = {}
    local function find(a)
        parent[a] = parent[a] or a
        while parent[a] ~= a do parent[a] = parent[parent[a]]; a = parent[a] end
        return a
    end
    for from, tos in pairs(t.links) do
        for to in pairs(tos) do parent[find(from)] = find(to) end
        find(from)
    end
    return find
end

---------------------------------------------------------------------
-- Directions detail: compass heading, distance, zones crossed, and your own travel notes
---------------------------------------------------------------------
local WINDS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }

-- World coordinates: x grows to the north, y grows to the WEST.
local function heading(ax, ay, bx, by)
    local north, east = bx - ax, -(by - ay)
    local deg = math.deg(math.atan2 and math.atan2(east, north) or math.atan(east, north)) % 360
    return WINDS[floor((deg + 22.5) / 45) % 8 + 1]
end

-- zones the straight line passes through, in order (needs the client's world->map call)
function T:Crossings(a, b)
    if not (a.w and b.w and a.w[1] and a.w[1] == b.w[1]) then return nil end
    if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local cont, ax, ay, bx, by = a.w[1], a.w[2], a.w[3], b.w[2], b.w[3]
    local dist = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local n = math.min(60, floor(dist / 200) + 1)
    local names, last = {}, nil
    for i = 0, n do
        local f = i / n
        local ok, map = pcall(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(ax + (bx - ax) * f, ay + (by - ay) * f))
        if ok and map then
            local zone = Z:ZoneForMap(map)
            local name = zone and Z:ZoneName(zone)
            if name and name ~= last then
                names[#names + 1] = name
                last = name
            end
        end
    end
    return names
end

local function sameZoneText(a, b)
    if not (a and b) then return false end
    return a == b or zoneLabelMatches(a, b) or zoneLabelMatches(b, a)
end

-- Notes you wrote (/et note ...) that apply from one zone to another
function T:Notes(fromZone, toZone)
    local out = {}
    local list = ns.db and ns.db.travelNotes or {}
    local fz, tz = Z:ZoneName(fromZone), Z:ZoneName(toZone)
    for _, n in ipairs(list) do
        if sameZoneText(n.from, fz) and sameZoneText(n.to, tz) then out[#out + 1] = n.text end
    end
    return out
end

-- Long text for a walking leg
function T:DescribeWalk(a, b, mins)
    local parts = {}
    local name = b.label
    local where = Z:ZoneName(b.zone)
    local lead
    if a.w and b.w and a.w[1] and a.w[1] == b.w[1] then
        local dir = heading(a.w[2], a.w[3], b.w[2], b.w[3])
        local yards = sqrt((b.w[2] - a.w[2]) ^ 2 + (b.w[3] - a.w[3]) ^ 2)
        lead = string.format("Head %s from %s to %s (%.0f, %.0f) in %s: about %s yards, %d min.", dir,
            (a.kind == "start") and ("your position in " .. Z:ZoneName(a.zone)) or a.label,
            name, b.x, b.y, where, ns.Format and ns.Format.Num and ns.Format.Num(floor(yards)) or tostring(floor(yards)),
            math.max(1, floor(mins + 0.5)))
        local cross = self:Crossings(a, b)
        if cross and #cross > 1 then
            parts[#parts + 1] = "Route crosses: " .. table.concat(cross, " > ") .. "."
        end
    else
        lead = string.format("Go to %s (%.0f, %.0f) in %s - about %d min.", name, b.x, b.y, where, math.max(1, floor(mins + 0.5)))
    end
    local text = lead
    if #parts > 0 then text = text .. "\n   " .. table.concat(parts, " ") end
    for _, note in ipairs(self:Notes(a.zone, b.zone)) do
        text = text .. "\n   |cffffd27fYour note: " .. note .. "|r"
    end
    return text
end

function T:AddNote(from, to, text)
    ns.db.travelNotes = ns.db.travelNotes or {}
    table.insert(ns.db.travelNotes, { from = from, to = to, text = text })
    return #ns.db.travelNotes
end

function T:ListNotes()
    local list = ns.db.travelNotes or {}
    if #list == 0 then ns:Print("No travel notes yet. Add one: /et note Thunder Bluff > Desolace : go south-west to the cave...") return end
    for i, n in ipairs(list) do ns:Print(string.format("%d. %s > %s: %s", i, n.from, n.to, n.text)) end
end

function T:DeleteNote(i)
    local list = ns.db.travelNotes or {}
    if list[i] then table.remove(list, i); return true end
end

-- the quickest way to a place: walking, or flight paths you know
function T:Route(zone, hub)
    local P = Z.profile or Z:Profile()
    local ix = Z.index
    if not (ix and hub and hub.x) then return nil, "no destination stop" end
    local m, px, py = Z:PlayerPos()
    local here = Z:CurrentZone()
    if not (here and px) then return nil, "I can't read your position" end
    local goalZone = ix.root(hub.area or zone)
    local goal = { zone = goalZone, x = hub.x, y = hub.y, npc = hub.npc }
    local nodes = self:BuildNodes(P, { zone = here, x = px, y = py }, goal)
    local t = store()
    local find = components(t)

    local function hops(u, v)
        return (t.links[u.name] and t.links[u.name][v.name]) or (t.links[v.name] and t.links[v.name][u.name]) or 3
    end
    -- Dijkstra over the small node set
    local n = #nodes
    local dist, prev, edgeKind, done = {}, {}, {}, {}
    for i = 1, n do dist[i] = math.huge end
    dist[1] = 0
    for _ = 1, n do
        local u, best = nil, math.huge
        for i = 1, n do if not done[i] and dist[i] < best then u, best = i, dist[i] end end
        if not u then break end
        done[u] = true
        if u == 2 then break end
        local a = nodes[u]
        for v = 1, n do
            if not done[v] and v ~= u then
                local b = nodes[v]
                local cost, kind
                if a.kind == "fp" and b.kind == "fp" and find(a.name) == find(b.name) then
                    cost, kind = 2 + 1.2 * hops(a, b), "fly"
                elseif a.group and a.group == b.group and a.town ~= b.town then
                    cost, kind = TRANSPORT_MIN[a.kind] or 5, a.kind
                end
                local wm = self:WalkMinutes(a, b)
                if wm and (not cost or wm < cost) then cost, kind = wm, "walk" end
                if cost and best + cost < dist[v] then dist[v], prev[v], edgeKind[v] = best + cost, u, kind end
            end
        end
    end
    if dist[2] == math.huge then return nil, "no route found with what I know" end

    -- unwind
    local path, i = {}, 2
    while i do table.insert(path, 1, i); i = prev[i] end
    local steps, total = {}, dist[2]
    for k = 2, #path do
        local a, b, kind = nodes[path[k - 1]], nodes[path[k]], edgeKind[path[k]]
        local step = { kind = kind, to = b, from = a }
        local skip = false
        if kind == "walk" and a.kind == "start" and b.kind == "fp" and a.zone == b.zone then
            local _, yd = self:WalkSeconds(a.zone, a.x, a.y, b.x, b.y)
            if yd and yd < 35 then skip = true end   -- you are standing at the flight master already
        end
        if skip then
            -- nothing to walk
        elseif kind == "walk" then
            local mins = self:WalkMinutes(a, b)
            step.text = self:DescribeWalk(a, b, mins)
            step.target = { x = b.x, y = b.y, area = b.zone, npc = b.label }
        elseif kind == "fly" then
            local h = hops(a, b)
            local who = a.fm and a.fm.name
            local atFm = a.kind == "fp" and path[k - 2] == 1 and #steps == 0   -- first step, no walking needed
            step.text = string.format("%s fly to %s%s.",
                atFm and ("You are at the flight master" .. (who and (" (" .. who .. ")") or "") .. ". Talk to them and")
                    or (who and ("Talk to " .. who .. " (flight master) and") or "Talk to the flight master and"),
                b.short, h > 1 and (" (" .. h .. " stops)") or "")
        else
            step.text = string.format("Take the %s to %s (about %d min including the wait).", kind, b.town, TRANSPORT_MIN[kind] or 5)
        end
        if not skip then steps[#steps + 1] = step end
    end
    local notes = self:Notes(here, goalZone)
    return { steps = steps, total = total, goalZone = goalZone, notes = notes }
end

---------------------------------------------------------------------
-- Step-by-step navigation: sets a waypoint for each leg and moves on when you arrive
---------------------------------------------------------------------
function T:Announce()
    local nav = self.nav
    local step = nav and nav.steps[nav.idx]
    if not step then return end
    ns:Print(string.format("Step %d of %d: %s", nav.idx, #nav.steps, step.text))
    if step.target then Z:Waypoint(step.target, nav.idx == 1) end
end

function T:StopNavigation(silent)
    if self.ticker and self.ticker.Cancel then self.ticker:Cancel() end
    self.ticker, self.nav = nil, nil
    if not silent then ns:Print("Navigation stopped.") end
end

-- follow travel progress and update the next step
function T:Tick()
    local nav = self.nav
    if not nav then return end
    local step = nav.steps[nav.idx]
    local here = Z:CurrentZone()
    local finished = false
    if step.kind == "walk" then
        local _, px, py = Z:PlayerPos()
        if here == step.to.zone and px then
            local _, yards = self:WalkSeconds(here, px, py, step.to.x, step.to.y)
            finished = yards < 35
        end
    else
        finished = (here == step.to.zone) and not (UnitOnTaxi and UnitOnTaxi("player"))
    end
    if finished then
        nav.idx = nav.idx + 1
        if nav.idx > #nav.steps then
            ns:Print("You have arrived. Happy questing!")
            self:StopNavigation(true)
        else
            self:Announce()
        end
    end
end

function T:StartNavigation(route)
    self:StopNavigation(true)
    self.nav = { steps = route.steps, idx = 1 }
    self:Announce()
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(2, function() T:Tick() end)
    end
end
