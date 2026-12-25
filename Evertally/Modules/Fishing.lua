-- Fishing: a catch journal, and one click to swap into your fishing gear and back.
--   * the journal: every fish you pull up (read from the loot window), what it is worth (vendor price or your last Ledger scan,
--     whichever is higher), per day, per spot and over time. Everything stays on this PC.
--   * the gear swap: remember your fishing pole (and fishing-named gear) once, then equip it and put your normal weapons back
--     with a click on the button, the page or /et fish. Nothing is ever equipped by itself, and never in combat.
--   * a quiet prompt where you have fished before: "Equip your pole?" with a button. It only ever asks.
-- The window is in FishingUI.lua.
local ADDON, ns = ...
local floor, max, min = math.floor, math.max, math.min
local function nowT0() return (_G.time and _G.time()) or 0 end
local function dateOf(fmt, t) return (_G.date and _G.date(fmt, t)) or "" end

local M = ns:NewModule("fishing", "Fishing", {
    short = "Fishing",
    alias = { "fish", "fishing", "angling" },
    noSession = true,
    defaults = { macroSwap = true, macroCast = true, tracker = true, trackerCombat = true, closeOnUnequip = true, backOnClose = true, backAfterCombat = false,
        equipAtSpot = false, promptRange = 15, prompt = true, promptBack = true, cheer = true, spaceKey = true, fishKey = "SPACE", hookWith = "target", softHook = true, pole = nil, mapPins = true },
    options = {
        { type = "check", key = "macroSwap", label = "Fishing macro: put on my fishing gear" },
        { type = "check", key = "macroCast", label = "Fishing macro: cast Fishing when the pole is on" },
        { type = "check", key = "tracker", label = "Fishing macro: open the Fishing Hole tracker" },
        { type = "check", key = "trackerCombat", label = "Close the tracker when combat starts" },
        { type = "check", key = "closeOnUnequip", label = "Close the tracker when I take my pole off" },
        { type = "check", key = "backOnClose", label = "Put my normal gear back when I close the tracker" },
        { type = "check", key = "backAfterCombat", label = "Put my normal gear back by itself after combat" },
        { type = "check", key = "equipAtSpot", label = "Put on my fishing gear by itself at a hole I have fished before" },
        { type = "check", key = "prompt", label = "Ask to equip my fishing gear at a hole I have fished before" },
        { type = "slider", key = "promptRange", label = "Fishing hole prompt distance (yards)", min = 5, max = 60, step = 5 },
        { type = "check", key = "promptBack", label = "Ask to put my normal gear back after combat" },
        { type = "check", key = "spaceKey", label = "The fishing key works the fishing button while the tracker is open" },
        { type = "cycle", key = "fishKey", label = "Fishing key", choices = { { "SPACE", "Space (Shift+Space jumps)" }, { "BUTTON3", "Middle mouse button" }, { "BUTTON4", "Mouse side button 1" }, { "BUTTON5", "Mouse side button 2" }, { "F", "F" }, { "G", "G" }, { "X", "X" } } },
        { type = "check", key = "softHook", label = "The fishing key hooks with soft-target interact (controller style)" },
        { type = "cycle", key = "hookWith", label = "The fishing key hooks the fish by", choices = { { "target", "Interact with target" }, { "mouse", "Interact with mouseover" } } },
        { type = "check", key = "mapPins", label = "Show my fishing holes on the world map" },
        { type = "check", key = "cheer", label = "Say something in chat for a valuable catch or a milestone" },
    },
})
ns.Fishing = M
function M:ResetData() end

local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
local function num(v) return type(v) == "number" and safe(v) and v or nil end
local function say(msg) if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then DEFAULT_CHAT_FRAME:AddMessage("|cff6fb7ffEvertally Fishing|r  " .. msg) end end
M.Say = say

-- catch counts that earn a medal, and the title each one gives
M.MILESTONES = {
    { 1, "First Cast" }, { 25, "Dock Hand" }, { 100, "Angler" }, { 250, "Seasoned Angler" },
    { 500, "Master Angler" }, { 1000, "Old Salt" }, { 2500, "Legend of the Lake" }, { 5000, "Fisher King" },
}

---------------------------------------------------------------------
-- Saved data (account wide; the gear sets are per character)
---------------------------------------------------------------------
function M:Data()
    local d = ns.db
    if not d then return nil end
    d.fishing = d.fishing or {}
    local f = d.fishing
    f.total = f.total or { casts = 0, catches = 0, copper = 0, seconds = 0 }
    f.items = f.items or {}
    f.zones = f.zones or {}
    f.spots = f.spots or {}
    f.days = f.days or {}
    f.recent = f.recent or {}
    f.gear = f.gear or {}
    f.medals = f.medals or {}
    return f
end

local function today() return dateOf("%Y-%m-%d", nowT0()) end
function M:CharKey()
    return ((UnitName and UnitName("player")) or "?") .. "-" .. ((GetNormalizedRealmName and GetNormalizedRealmName()) or "")
end

---------------------------------------------------------------------
-- What a catch is worth: the vendor price or the Ledger's cheapest scanned price after the cut, whichever pays more
---------------------------------------------------------------------
function M:ValueOf(id, n, link)
    n = n or 1
    local A = ns.Auction
    local vendor, ah = 0, 0
    local okI, _, _, _, _, _, _, _, _, _, _, sp = pcall(function() return C_Item.GetItemInfo(link or id) end)
    if A and A.SellFor then vendor = (A:SellFor(id, okI and sp or nil)) or 0 elseif okI and num(sp) then vendor = sp end
    if A and A.GetPrice then
        local okP, lo = pcall(A.GetPrice, A, id)
        if okP and num(lo) and lo > 0 then ah = floor(lo * (1 - (A.Cut and A:Cut() or 0.05))) end
    end
    return max(vendor, ah) * n, (ah > vendor) and "auction" or "vendor"
end

---------------------------------------------------------------------
-- Casting and catching
---------------------------------------------------------------------
local FISH_SPELL
local function isFishingSpell(id, name)
    if num(id) then
        local nm
        if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id); nm = ok and n or nil end
        if not nm and GetSpellInfo then local ok, n = pcall(GetSpellInfo, id); nm = ok and n or nil end
        if type(nm) == "string" and safe(nm) then return nm == "Fishing" end
    end
    return type(name) == "string" and safe(name) and name == "Fishing"
end

function M:OnEnable()
    self:Data()
    -- 15 Nov: closing the tracker now puts your normal gear back by default (earlier installs saved "off")
    if not self.db.gearBackV2 then self.db.backOnClose = true; self.db.gearBackV2 = true end
    self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START", "OnCast")
    self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP", "OnCastEnd")
    self:RegisterEvent("LOOT_OPENED", "OnLoot")
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "OnGear")
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombatEnd")
    self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatStart")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnWorld")
    pcall(self.RegisterEvent, self, "PLAYER_DEAD", "OnGear")
    pcall(self.RegisterEvent, self, "PLAYER_ALIVE", "OnGear")
    pcall(self.RegisterEvent, self, "PLAYER_UNGHOST", "OnGear")
    -- the session survives a /reload or a short logout: it only starts over after 30 minutes without fishing
    if not self.session then
        local f = self:Data()
        local old = f and f.session
        if old and old.lastAt and nowT0() - old.lastAt < 1800 then
            self.session = old
        else
            self.session = { t0 = nowT0(), casts = 0, catches = 0, copper = 0, seconds = 0, lastAt = nowT0() }
        end
        if f then f.session = self.session end
    end
    if self.StartWatcher then self:StartWatcher() end
end

function M:OnCast(event, unit, _, spellID)
    if unit ~= "player" then return end
    local nm = nil
    if not isFishingSpell(spellID, nm) then return end
    local f = self:Data()
    if not f then return end
    local nowT = GetTime and GetTime() or 0
    local s = self.session
    f.total.casts = f.total.casts + 1
    s.casts = s.casts + 1
    s.lastAt = nowT0()
    local z = self:Zone()
    local zr = z and self:ZoneRec(z)
    -- time spent fishing: the gaps between casts, as long as they are short (kept per zone too, for gold per hour by place)
    if self.lastCast and nowT - self.lastCast < 90 then
        local gap = nowT - self.lastCast
        f.total.seconds = f.total.seconds + gap; s.seconds = s.seconds + gap
        if zr and self.lastZone == z then zr.seconds = (zr.seconds or 0) + gap end
    end
    self.lastCast = nowT
    self.castAt = nowT
    self.lastZone = z
    if zr then zr.casts = (zr.casts or 0) + 1 end
    pcall(self.NoteSkill, self, f)
    self:NoteSpot(false)
    self.castCount = (self.castCount or 0) + 1
    if self.OnChanged then self:OnChanged() end
end

function M:OnCastEnd(event, unit)
    if unit ~= "player" then return end
    self.castEnded = GetTime and GetTime() or 0
end

function M:Zone()
    local z = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText())
    if type(z) == "string" and safe(z) and z ~= "" then return z end
end

function M:ZoneRec(z)
    local f = self:Data()
    f.zones[z] = f.zones[z] or { casts = 0, catches = 0, copper = 0, items = {} }
    return f.zones[z]
end

-- where the player stands as { map, x, y } in map fractions
function M:Where()
    local CM = _G.C_Map
    if not (CM and CM.GetBestMapForUnit and CM.GetPlayerMapPosition) then return nil end
    local okM, map = pcall(CM.GetBestMapForUnit, "player")
    if not okM or not num(map) then return nil end
    local okP, pos = pcall(CM.GetPlayerMapPosition, map, "player")
    if not okP or type(pos) ~= "table" or not pos.GetXY then return nil end
    local okX, x, y = pcall(pos.GetXY, pos)
    if okX and num(x) and num(y) and (x > 0 or y > 0) then return map, x, y end
end

-- remember a place you fished at: a hole is every cast within about 3% of the map of the first one
function M:NoteSpot(caught)
    local map, x, y = self:Where()
    if not map then return end
    local f = self:Data()
    local key
    for k, sp in pairs(f.spots) do
        if sp.map == map then
            local dx, dy = sp.x - x, sp.y - y
            if dx * dx + dy * dy < 0.0009 then key = k; break end
        end
    end
    if not key then
        key = map .. ":" .. floor(x * 100) .. ":" .. floor(y * 100)
        f.spots[key] = { map = map, x = x, y = y, n = 0, casts = 0, copper = 0, items = {}, zone = self:Zone(), sub = (GetSubZoneText and GetSubZoneText()) or nil }
    end
    local sp = f.spots[key]
    sp.items = sp.items or {}; sp.copper = sp.copper or 0
    sp.casts = (sp.casts or 0) + (caught and 0 or 1)
    sp.t = nowT0()
    return key
end

-- a readable name for a hole
function M:HoleName(sp)
    local nm = (sp.sub and sp.sub ~= "" and sp.sub) or sp.zone or "Unknown water"
    return nm .. " (" .. floor((sp.x or 0) * 100 + 0.5) .. ", " .. floor((sp.y or 0) * 100 + 0.5) .. ")"
end

function M:OnLoot()
    local fishing = false
    if _G.IsFishingLoot then local ok, v = pcall(IsFishingLoot); fishing = ok and v and true or false end
    if not fishing then
        -- no such call: count loot that opens soon after a cast
        fishing = self.castAt and GetTime and (GetTime() - self.castAt) < 40 or false
    end
    -- while the tracker window is open, what comes out of a box you open (trunks, crates) counts too, however long after
    if not fishing and self.TrackerShown and self:TrackerShown() and _G.GetLootSourceInfo then
        for i = 1, ((GetNumLootItems and GetNumLootItems()) or 0) do
            local ok, guid = pcall(GetLootSourceInfo, i)
            if ok and type(guid) == "string" and safe(guid) and guid:find("^Item%-") then fishing = true; break end
        end
    end
    if not fishing then return end
    local nowT = GetTime and GetTime() or 0
    if self.lootAt and nowT - self.lootAt < 0.6 then return end      -- the window can announce itself twice
    self.lootAt = nowT
    local f = self:Data()
    if not f then return end
    local count = (GetNumLootItems and GetNumLootItems()) or 0
    local zone = self:Zone()
    local got = {}
    for i = 1, count do
        local kind = GetLootSlotType and GetLootSlotType(i)
        if kind == nil or kind == 1 then
            local link = GetLootSlotLink and GetLootSlotLink(i)
            local icon, name, qty = nil, nil, 1
            if GetLootSlotInfo then
                local a, b, c = GetLootSlotInfo(i)
                icon, name = a, b
                if num(c) then qty = c end
            end
            local id = type(link) == "string" and safe(link) and tonumber(link:match("item:(%d+)")) or nil
            if id then
                if type(name) ~= "string" or not safe(name) or name == "" then
                    local okN, nm = pcall(function() return C_Item.GetItemInfo(link) end)
                    name = okN and type(nm) == "string" and safe(nm) and nm or ("item " .. id)
                end
                local quality
                local okQ, _, _, q = pcall(function() return C_Item.GetItemInfo(link) end)
                if okQ and num(q) then quality = q end
                got[#got + 1] = { id = id, n = qty, name = name, icon = icon, quality = quality, link = link }
            end
        end
    end
    if #got == 0 then return end
    local before = f.total.catches
    local key = self:NoteSpot(true)
    for _, g in ipairs(got) do g.spot = key; self:Record(g, zone) end
    self:CheckMedals(before)
    if self.OnChanged then self:OnChanged() end
end

-- save one caught fish or item: count, value, zone and the best catch
function M:Record(g, zone)
    local f = self:Data()
    local value, via = self:ValueOf(g.id, g.n, g.link)
    local s = self.session
    f.total.catches = f.total.catches + g.n
    f.total.copper = f.total.copper + value
    s.catches = s.catches + g.n; s.copper = s.copper + value
    s.lastAt = nowT0()
    local it = f.items[g.id] or { n = 0, copper = 0 }
    it.n = it.n + g.n; it.copper = it.copper + value; it.name = g.name; it.quality = g.quality or it.quality
    it.icon = (type(g.icon) == "string" or num(g.icon)) and g.icon or it.icon
    f.items[g.id] = it
    local day = f.days[today()] or { c = 0, g = 0 }
    day.c = day.c + g.n; day.g = day.g + value
    f.days[today()] = day
    if zone then
        local zr = self:ZoneRec(zone)
        zr.catches = zr.catches + g.n; zr.copper = zr.copper + value
        zr.items[g.id] = (zr.items[g.id] or 0) + g.n
    end
    if g.spot and f.spots[g.spot] then
        local sp = f.spots[g.spot]
        sp.n = sp.n + g.n; sp.copper = (sp.copper or 0) + value
        sp.items = sp.items or {}
        sp.items[g.id] = (sp.items[g.id] or 0) + g.n
        if not sp.best or value > (sp.best.v or 0) then sp.best = { id = g.id, name = g.name, v = value, n = g.n } end
    end
    local trip = self.trip
    if trip then
        trip.catches = trip.catches + g.n; trip.copper = trip.copper + value
        local ti = trip.items[g.id] or { n = 0, copper = 0 }
        ti.n = ti.n + g.n; ti.copper = ti.copper + value; ti.name = g.name; ti.quality = g.quality; ti.icon = g.icon; ti.via = via
        trip.items[g.id] = ti
        trip.last = g.id
    end
    f.recent[#f.recent + 1] = { t = nowT0(), id = g.id, n = g.n, v = value, zone = zone, who = (UnitName and UnitName("player")) }
    while #f.recent > 60 do table.remove(f.recent, 1) end
    -- records
    if not f.best or value > (f.best.v or 0) then f.best = { id = g.id, name = g.name, v = value, t = nowT0(), n = g.n } end
    local td = today()
    if not f.bestDay or day.c > (f.bestDay.c or 0) then f.bestDay = { d = td, c = day.c, g = day.g } end
    if self.db.cheer and ((g.quality or 0) >= 3 or value >= 50000) and value > 0 then
        say(("A fine catch! %s worth about %s."):format(g.link or g.name, money(value)))
    end
end

-- note medals reached by the total number of catches (shown quietly, no pop-up)
function M:CheckMedals(before)
    local f = self:Data()
    for _, m in ipairs(self.MILESTONES) do
        if before < m[1] and f.total.catches >= m[1] and not f.medals[m[1]] then
            f.medals[m[1]] = nowT0()
            -- (no chat line for medals any more; the Records tab still shows them)
            if self.trip then self.trip.medal = m[2] end          -- shown quietly in the Fishing Hole tracker, no pop-up
        end
    end
end

-- title for the number of fish caught so far, and the next medal
-- the game's own lifetime "Fish caught" statistic (Character > Statistics). Evertally only counts what it has seen since it
-- was installed, so the game's number is the true lifetime total. Cached for a minute.
function M:GameCaught()
    local now = _G.GetTime and _G.GetTime() or 0
    if self.gcAt and now - self.gcAt < 60 then return self.gc end
    self.gcAt = now
    self.gc = nil
    local S = ns.Stats
    if S and S.Read then
        local ok, d = pcall(S.Read, S)
        local e = ok and d and d.find and d.find("fish caught")
        if e and e.value then self.gc = tonumber((tostring(e.value):gsub("[,%s]", ""))) end
    end
    return self.gc
end

-- title for the number of fish caught so far, and the next one
function M:Title()
    local f = self:Data()
    local c = f and f.total.catches or 0
    local g = self:GameCaught()
    if g and g > c then c = g end
    local cur, nxt
    for _, m in ipairs(self.MILESTONES) do
        if c >= m[1] then cur = m else nxt = nxt or m end
    end
    return cur and cur[2] or "Landlubber", nxt, c
end

---------------------------------------------------------------------
-- Gear: pole detection, saving the set, swapping
---------------------------------------------------------------------
local SLOT_MAIN, SLOT_OFF, SLOT_RANGED = 16, 17, 18

function M:IsPole(id)
    if not num(id) then return false end
    local okC, _, _, _, _, _, class, sub = pcall(function() return C_Item.GetItemInfoInstant(id) end)
    if okC and num(class) and num(sub) then
        if class == 2 and sub == 20 then return true end
    end
    local okN, name = pcall(function() return C_Item.GetItemInfo(id) end)
    return okN and type(name) == "string" and safe(name) and (name:find("Fishing Pole") or name:find("Fishing Rod")) and true or false
end

local function equippedId(slot)
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    return ok and num(id) or nil
end

function M:Wearing()
    local id = equippedId(SLOT_MAIN)
    return id and self:IsPole(id) and id or nil
end

local function itemName(id)
    local ok, n = pcall(function() return C_Item.GetItemInfo(id) end)
    return ok and type(n) == "string" and safe(n) and n or nil
end

-- every stack in your bags as { id = { bag, slot } } (first one found)
function M:BagIndex()
    local out = {}
    local C = _G.C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
    for bag = 0, (_G.NUM_BAG_SLOTS or 4) do
        local okN, n = pcall(C.GetContainerNumSlots, bag)
        for slot = 1, (okN and num(n) or 0) do
            local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
            if ok and type(info) == "table" and num(info.itemID) and not out[info.itemID] then out[info.itemID] = { bag, slot } end
        end
    end
    return out
end

function M:GearRec()
    local f = self:Data()
    local k = self:CharKey()
    f.gear[k] = f.gear[k] or { set = {}, back = {} }
    local g = f.gear[k]
    g.set = g.set or {}; g.back = g.back or {}
    return g
end

-- the pole in your bags, if you did not save one
function M:FindPoleInBags()
    for id in pairs(self:BagIndex()) do if self:IsPole(id) then return id end end
end

-- Save what you are wearing as your fishing gear: the pole, plus anything with "Fish" in its name (a fishing hat, lucky gear)
function M:SaveSet()
    local g = self:GearRec()
    if not self:Wearing() then return false, "Put on your fishing pole (and any fishing gear) first, then save." end
    local set = {}
    for slot = 1, 19 do
        local id = equippedId(slot)
        if id then
            local nm = itemName(id) or ""
            if slot == SLOT_MAIN or slot == SLOT_OFF or slot == SLOT_RANGED and self:IsPole(id) or nm:find("Fish") then set[slot] = id end
        end
    end
    g.set = set
    local names = {}
    for slot, id in pairs(set) do names[#names + 1] = itemName(id) or ("item " .. id) end
    table.sort(names)
    return true, "Fishing gear saved: " .. table.concat(names, ", ")
end

function M:CanSwap()
    if InCombatLockdown and InCombatLockdown() then return false, "You cannot change gear in combat." end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return false, "You cannot change gear while dead." end
    return true
end

-- a short, quiet step list: each step equips one saved item. Steps run a moment apart so the game can finish each swap.
local function trail(msg) if ns.Trail then ns.Trail(msg) end end

-- run equip steps one after another, each waiting until the game has done the last
local function runSteps(steps, done)
    local i = 0
    -- run the next step
    local function nextStep()
        i = i + 1
        local s = steps[i]
        if not s then if done then done() end; return end
        -- combat can start between steps: stop right there. Changing gear from addon code in combat makes the game run its
        -- action-bar updates under Evertally's taint ("action blocked in combat because of taint").
        if InCombatLockdown and InCombatLockdown() then
            trail("gear swap stopped: combat started after step " .. (i - 1))
            say("Combat started, so the gear swap stopped. Finish it by hand or press the button again after combat.")
            return
        end
        pcall(s)
        if _G.C_Timer and C_Timer.After then C_Timer.After(0.35, nextStep) else nextStep() end
    end
    nextStep()
end

-- put on one item from your bags into a slot
function M:Equip(id, slot, bags)
    if InCombatLockdown and InCombatLockdown() then trail("equip refused (combat) item " .. tostring(id)); return false end
    trail("equip item " .. tostring(id) .. " slot " .. tostring(slot))
    local pos = bags[id]
    if pos and _G.C_Container and C_Container.UseContainerItem then
        pcall(C_Container.UseContainerItem, pos[1], pos[2])
        return true
    end
    if EquipItemByName then pcall(EquipItemByName, id, slot); return true end
    return false
end

-- toggles: fishing gear on (remembering what it replaces) or normal gear back
function M:Swap()
    local ok, why = self:CanSwap()
    if not ok then say(why); return false end
    local g = self:GearRec()
    local bags = self:BagIndex()
    local wearing = self:Wearing()
    local steps, report = {}, {}
    if wearing then
        -- back to normal
        local n = 0
        for slot, id in pairs(g.back) do
            if equippedId(slot) ~= id then
                n = n + 1
                steps[#steps + 1] = function() self:Equip(id, slot, M:BagIndex()) end
                report[#report + 1] = itemName(id) or ("item " .. id)
            end
        end
        if n == 0 then say("Nothing saved to put back. Your normal gear is whatever you wore before the last swap."); return false end
        runSteps(steps, function()
            g.back = {}
            if self.OnChanged then self:OnChanged() end
            say("Back to normal gear: " .. table.concat(report, ", "))
        end)
        return true
    end
    -- fishing gear on
    local set = g.set
    if not next(set) then
        local pole = self:FindPoleInBags()
        if not pole then say("No fishing pole found in your bags. Put one on, wear any fishing gear, and press 'Save worn gear' on the Fishing page."); return false end
        set = { [SLOT_MAIN] = pole }
    end
    local back = {}
    for slot, id in pairs(set) do
        local cur = equippedId(slot)
        if cur ~= id then
            if not bags[id] then say("Cannot find " .. (itemName(id) or ("item " .. id)) .. " in your bags."); else
                if cur then back[slot] = cur end
                steps[#steps + 1] = function() self:Equip(id, slot, M:BagIndex()) end
                report[#report + 1] = itemName(id) or ("item " .. id)
            end
        end
    end
    -- a two-handed pole pushes the off hand out: remember it so it comes back
    local off = equippedId(SLOT_OFF)
    if off and not back[SLOT_OFF] and set[SLOT_MAIN] and self:IsPole(set[SLOT_MAIN]) and not set[SLOT_OFF] then back[SLOT_OFF] = off end
    if #steps == 0 then say("Your fishing gear is already on."); return false end
    for slot, id in pairs(back) do g.back[slot] = id end
    runSteps(steps, function()
        if self.OnChanged then self:OnChanged() end
        say("Fishing gear on: " .. table.concat(report, ", ") .. ". Good luck!")
    end)
    return true
end

function M:OnGear()
    self:Arm()
    if self.OnChanged then self:OnChanged() end
    if self.HidePrompt and self:Wearing() then self:HidePrompt("equip") end
end

-- combat starts: the game forbids changing gear now, so all we can do is close the tracker
function M:OnCombatStart()
    trail("combat started")
    if self.db.trackerCombat and self.CloseTracker then self:CloseTracker(true) end
end

function M:OnCombatEnd()
    trail("combat ended")
    self:Arm()
    if not (self:Wearing() and not (IsMounted and IsMounted())) then return end
    local g = self:GearRec()
    if not next(g.back) then return end
    if self.db.backAfterCombat then
        if _G.C_Timer and C_Timer.After then C_Timer.After(1.2, function() if M:Wearing() and not (InCombatLockdown and InCombatLockdown()) then M:Swap() end end) end
    elseif self.db.promptBack and self.Prompt then
        self:Prompt("back")
    end
end

---------------------------------------------------------------------
-- The fishing macro: a real game macro the player drags onto an action bar.
-- It clicks a hidden Evertally button (which equips the gear and opens the tracker) and, once a pole is on, casts Fishing.
-- Each press is the player's own key press; Evertally never casts or equips by itself.
---------------------------------------------------------------------
local MACRO_NAME = "Fishing"

-- The one fishing button. It is a secure button, so the game itself runs what it says, one action per press:
--   pole not on  -> equip your fishing pole      pole on -> cast Fishing
-- Evertally only changes what the NEXT press will do (out of combat), it never presses anything.
-- The icon follows your gear: Fishing (the spell) once a pole is on, your pole's own icon while it is not. The spell shows
-- greyed out without a pole, so the pole icon is what you see until the press has put it on.
function M:MacroBody()
    local nm = self.PoleId and select(2, pcall(function() local id = self:PoleId(); return id and itemName(id) end))
    if type(nm) == "string" and nm ~= "" and not nm:find("[;\n]") then
        return "#showtooltip [equipped:Fishing Poles] Fishing; " .. nm .. "\n/click EvertallyFishBtn"
    end
    return "#showtooltip Fishing\n/click EvertallyFishBtn"
end

-- keep an existing Fishing macro's text in step with your pole (out of combat only; never creates one)
function M:SyncMacro()
    if InCombatLockdown and InCombatLockdown() then return end
    if not (GetMacroIndexByName and GetMacroBody and EditMacro) then return end
    local okI, idx = pcall(GetMacroIndexByName, MACRO_NAME)
    idx = okI and tonumber(idx) or 0
    if not idx or idx < 1 then return end
    local body = self:MacroBody()
    -- the pole's name is not always loaded yet: never swap a good macro for the plain one because of that
    if not body:find("equipped:", 1, true) then return end
    local okB, cur = pcall(GetMacroBody, idx)
    if not okB or type(cur) ~= "string" then return end
    local function norm(t) return (t:gsub("\r", ""):gsub("%s+$", "")) end
    if norm(cur) == norm(body) then return end
    -- write each new text once; if the game keeps reporting it differently, leave the macro alone
    if self.macroWrote == body then return end
    self.macroWrote = body
    trail("fishing macro text updated")
    -- keep the macro's own icon (passing nil can reset it on some clients)
    local icon
    if GetMacroInfo then local okM, _, ic = pcall(GetMacroInfo, idx); icon = okM and ic or nil end
    pcall(EditMacro, idx, MACRO_NAME, icon, body)
end

local btn = CreateFrame("Button", "EvertallyFishBtn", UIParent, "SecureActionButtonTemplate")
btn:SetSize(1, 1); btn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
btn:RegisterForClicks("AnyUp", "AnyDown")
if btn.SetAttribute then btn:SetAttribute("type", "macro") end
btn:HookScript("PreClick", function() pcall(function() M:MacroClick() end) end)
M.button = btn

-- the pole this button uses: the one you picked, else what you wear, else one in your bags
-- Each character remembers its own pole; a pole this character does not carry is never used (it used to be shared, so a
-- second character kept trying to equip a pole it did not have and the pole had to be picked again).
function M:HasItem(id)
    if not id then return false end
    if equippedId(SLOT_MAIN) == id then return true end
    return self:BagIndex()[id] and true or false
end

function M:ChosenPole()
    local g = self:GearRec()
    if g.pole and self:IsPole(g.pole) and self:HasItem(g.pole) then return g.pole end
    local acc = self.db.pole
    if acc and self:IsPole(acc) and self:HasItem(acc) then return acc end
    return nil
end

function M:PoleId()
    return self:ChosenPole() or self:Wearing() or self:FindPoleInBags()
end

function M:IsFishing()
    if not UnitChannelInfo then return false end
    local ok, name, _, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
    if not ok or not name or not safe(name) then return false end
    return isFishingSpell(spellID, name)
end

-- what the next press does
function M:IsDead()
    return (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false
end

function M:ButtonText()
    if self:IsDead() then return "" end          -- dead or a ghost: the button does nothing at all
    if not self.db.macroSwap and not self.db.macroCast then return "" end
    -- pole not on: the press itself equips it (PreClick, see MacroClick), so there is nothing for the game to run
    if not self:Wearing() and self.db.macroSwap then return "" end
    if self.db.macroCast then return "/cast Fishing" end
    return ""
end

-- set the macro text and the Space key for the current moment (never in combat: the game does not allow it)
function M:Arm()
    if not self.enabled then return end
    if InCombatLockdown and InCombatLockdown() then self.armLater = true; return end
    local text = self:ButtonText()
    if text ~= self.armed and btn.SetAttribute then
        btn:SetAttribute("macrotext", text)
        self.armed = text
    end
    self:CheckPole()
    self:UpdateKeys()
    -- the macro only needs checking when the button text changed, or now and then in case something else edited it
    local t = GetTime and GetTime() or 0
    if text ~= self.syncedText or t - (self.syncAt or 0) > 10 then
        self.syncedText, self.syncAt = text, t
        pcall(self.SyncMacro, self)
    end
end

-- the tracker lives as long as the pole is in your hand: once it has been worn and then comes off, the tracker closes
-- (if the pole never goes on, the tracker closes after half a minute rather than sitting there)
function M:CheckPole()
    if not (self.db.closeOnUnequip and self.TrackerShown and self:TrackerShown()) then self.poleSeen = nil; return end
    local now = GetTime and GetTime() or 0
    if self:Wearing() then self.poleSeen = true; return end
    if self.poleSeen or (self.trip and self.trip.t0 and now - self.trip.t0 > 30) then
        self.poleSeen = nil
        if self.CloseTracker then self:CloseTracker(InCombatLockdown and InCombatLockdown() or false) end
    end
end

-- Space is only borrowed while the Fishing Hole tracker is open and your pole is on:
--   line not out -> Space presses the fishing button (cast)      line out -> Space hooks the fish
-- It is given back the moment you close the tracker, take the pole off, or combat starts.
function M:UpdateKeys()
    if ns.Off and ns.Off("bindings") then return end
    local want
    if self.enabled and not self:IsDead() and self.db.spaceKey and self.TrackerShown and self:TrackerShown() and self:Wearing() then
        want = self:IsFishing() and ("hook:" .. (self.db.hookWith or "target")) or "cast"
        want = want .. "@" .. (self.db.fishKey or "SPACE")
    end
    if want == self.keyState and want and not self:KeyLost(want) then return end
    if want == self.keyState and not want then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if want and want == self.keyState then
        local t = GetTime and GetTime() or 0
        if self.keyFixAt and t - self.keyFixAt < 5 then return end      -- at most every 5 seconds
        self.keyFixAt = t
        trail("fishing key was cleared by something else; setting it again")
    end
    self.keyState = want
    trail("fishing keys: " .. tostring(want) .. (self.db.softHook and " (soft-target setting)" or ""))
    -- experimental: soft-target interact is what lets one button hook a bobber on a controller; borrow it while fishing, then give it back
    if want and self.db.softHook and GetCVar and SetCVar and not (ns.PadBarActive and ns.PadBarActive()) then
        if self.softPrev == nil then self.softPrev = GetCVar("SoftTargetInteract") or false; pcall(SetCVar, "SoftTargetInteract", "3") end
    elseif self.softPrev ~= nil then
        if self.softPrev then pcall(SetCVar, "SoftTargetInteract", self.softPrev) end
        self.softPrev = nil
    end
    if _G.ClearOverrideBindings then pcall(ClearOverrideBindings, btn) end
    if not want then return end
    local key = self.db.fishKey or "SPACE"
    if want:sub(1, 4) == "cast" then
        if _G.SetOverrideBindingClick then pcall(SetOverrideBindingClick, btn, true, key, "EvertallyFishBtn") end
    elseif _G.SetOverrideBinding then
        pcall(SetOverrideBinding, btn, true, key, self.db.hookWith == "mouse" and "INTERACTMOUSEOVER" or "INTERACTTARGET")
    end
    -- the key is borrowed, so keep a way to jump: Shift+Space while Space is the fishing key
    if key == "SPACE" and _G.SetOverrideBinding then pcall(SetOverrideBinding, btn, true, "SHIFT-SPACE", "JUMP") end
end

-- true when the fishing key no longer does what Evertally set (the game, a loading screen or controller mode can clear overrides)
function M:KeyLost(want)
    if not GetBindingAction then return false end
    local key = self.db.fishKey or "SPACE"
    local ok, act = pcall(GetBindingAction, key, true)
    if not ok or type(act) ~= "string" or not safe(act) then return false end
    if want:sub(1, 4) == "cast" then return not act:find("EvertallyFishBtn", 1, true) end
    return act ~= (self.db.hookWith == "mouse" and "INTERACTMOUSEOVER" or "INTERACTTARGET")
end

local tickF, tickT = CreateFrame("Frame"), 0
tickF:SetScript("OnUpdate", function(_, dt)
    tickT = tickT + (dt or 0)
    if tickT < 0.4 then return end
    tickT = 0
    if M.enabled then pcall(M.Arm, M) end
end)

-- the fishing button was clicked: put the pole on if needed, then cast or hook
function M:MacroClick()
    if not self.enabled then return end
    local now = GetTime and GetTime() or 0
    if self.lastClick and now - self.lastClick < 0.3 then return end       -- a click can arrive on both press and release
    self.lastClick = now
    if self:IsDead() then say("You are dead. The fishing button waits until you are back on your feet."); return end
    if not self:Wearing() and self.db.macroSwap then
        local ok = self:EquipFishing()
        if ok and _G.C_Timer and C_Timer.After then
            -- confirm the pole really went on a moment after the press
            C_Timer.After(1.6, function()
                if not M.enabled or M:IsDead() then return end
                if M:Wearing() then say("Fishing pole is on. Press again to cast.")
                else say("The pole did not go on (in combat, bags full or the pole is missing). Pick your pole again on the Fishing page.") end
            end)
        end
    end
    if self.db.tracker and self.OpenTracker and not (InCombatLockdown and InCombatLockdown()) then self:OpenTracker() end
end

-- put the fishing gear on: the pole you chose (alone), or your saved set. Uses the bag-item function (the /equip command does not
-- work on this client). Remembers what it replaces so "gear back" works.
function M:EquipFishing()
    local g = self:GearRec()
    local chosen = self:ChosenPole() or self:FindPoleInBags()
    -- a saved set whose pole this character no longer carries (or never did) gets the pole it does carry
    if g.set[SLOT_MAIN] and not self:HasItem(g.set[SLOT_MAIN]) then g.set[SLOT_MAIN] = nil end
    if chosen and self:IsPole(chosen) and not next(g.set) then
        g.set = { [SLOT_MAIN] = chosen }
    elseif chosen and self:IsPole(chosen) and g.set[SLOT_MAIN] ~= chosen and not self:Wearing() then
        g.set[SLOT_MAIN] = chosen
    end
    return self:Swap()
end

-- choose the pole: pick it up in your bags, then click the pole slot on the Fishing page
function M:PickPoleFromCursor()
    if not GetCursorInfo then return false, "Cannot read the cursor here." end
    local ok, kind, id = pcall(GetCursorInfo)
    if not ok or kind ~= "item" or not num(id) then
        return false, "Pick up your fishing pole in your bags (left-click it), then click this slot."
    end
    if not self:IsPole(id) then
        if ClearCursor then pcall(ClearCursor) end
        return false, "That is not a fishing pole."
    end
    self.db.pole = id
    self:GearRec().pole = id
    if ClearCursor then pcall(ClearCursor) end
    self.armed = nil
    self:Arm()
    return true, "Fishing pole set: " .. (itemName(id) or ("item " .. id)) .. "."
end

-- create (or update) the macro and put it on the cursor, ready to drop on an action bar
function M:MakeMacro()
    if InCombatLockdown and InCombatLockdown() then return false, "Macros cannot be changed in combat." end
    if not (CreateMacro and GetMacroIndexByName) then return false, "This client has no macro functions." end
    local body = self:MacroBody()
    trail("fishing macro created or updated")
    local okI, idx = pcall(GetMacroIndexByName, MACRO_NAME)
    idx = okI and num(idx) or 0
    if idx and idx > 0 then
        pcall(EditMacro, idx, MACRO_NAME, nil, body)
    else
        local ok, new = pcall(CreateMacro, MACRO_NAME, "INV_MISC_QUESTIONMARK", body, false)
        if not ok or not num(new) then return false, "Could not create the macro (the macro list may be full): " .. tostring(new) end
        idx = new
    end
    if PickupMacro then pcall(PickupMacro, idx) end
    return true, "The Fishing macro is on your cursor. Click an action bar slot to drop it there."
end

function M:OnWorld() self.promptAfter = (GetTime and GetTime() or 0) + 8; self.keyState = nil; self.armed = nil end

---------------------------------------------------------------------
-- Diagnostics for /et debug
---------------------------------------------------------------------
function M:Report()
    local out = {}
    local function add(s) out[#out + 1] = s end
    add("macro functions: CreateMacro " .. tostring(type(CreateMacro)) .. ", EditMacro " .. tostring(type(EditMacro)) .. ", GetMacroIndexByName " .. tostring(type(GetMacroIndexByName)) .. ", PickupMacro " .. tostring(type(PickupMacro)) .. ", GetNumMacros " .. tostring(type(GetNumMacros)))
    if GetMacroIndexByName then local ok, i = pcall(GetMacroIndexByName, MACRO_NAME); add("macro '" .. MACRO_NAME .. "' index: " .. tostring(ok and i or "error")) end
    add("soft-target interact now: " .. tostring(GetCVar and GetCVar("SoftTargetInteract")) .. " (saved to restore: " .. tostring(self.softPrev) .. ")")
    add("one-button: type " .. tostring(btn.GetAttribute and btn:GetAttribute("type")) .. ", next press: " .. tostring(btn.GetAttribute and btn:GetAttribute("macrotext")) .. ", Space state: " .. tostring(self.keyState) .. ", pole chosen: " .. tostring(self.db.pole))
    add("hook: SoftTargetInteract=" .. tostring(GetCVar and GetCVar("SoftTargetInteract")) .. ", INTERACTTARGET key=" .. tostring(GetBindingKey and select(1, GetBindingKey("INTERACTTARGET"))) .. ", INTERACTMOUSEOVER key=" .. tostring(GetBindingKey and select(1, GetBindingKey("INTERACTMOUSEOVER"))) .. ", SetOverrideBinding " .. tostring(type(_G.SetOverrideBinding)) .. ", InteractUnit " .. tostring(type(_G.InteractUnit)))
    add("ActionButtonUseKeyDown: " .. tostring(GetCVar and GetCVar("ActionButtonUseKeyDown")))
    add("fishing events: UNIT_SPELLCAST_CHANNEL_START, LOOT_OPENED, PLAYER_EQUIPMENT_CHANGED (module " .. (self.enabled and "on" or "OFF") .. ")")
    for _, fn in ipairs({ "IsFishingLoot", "GetLootSlotType", "GetLootSlotLink", "GetLootSlotInfo", "GetNumLootItems", "EquipItemByName", "InCombatLockdown", "GetInventoryItemID" }) do
        add("  " .. fn .. ": " .. tostring(type(_G[fn])))
    end
    add("  C_Item.GetItemInfoInstant: " .. tostring(type(C_Item and C_Item.GetItemInfoInstant)) .. "   C_Container.UseContainerItem: " .. tostring(type(C_Container and C_Container.UseContainerItem)))
    local mainId = equippedId(SLOT_MAIN)
    local instant = ""
    if mainId then
        local ok, _, _, _, _, _, class, sub = pcall(function() return C_Item.GetItemInfoInstant(mainId) end)
        instant = ok and ("class " .. tostring(class) .. " subclass " .. tostring(sub)) or "no info"
    end
    add("main hand: " .. (mainId and ((itemName(mainId) or "?") .. " (" .. mainId .. ") " .. instant .. ", pole: " .. tostring(self:IsPole(mainId))) or "empty"))
    local pole = self:FindPoleInBags()
    add("pole in bags: " .. (pole and ((itemName(pole) or "?") .. " (" .. pole .. ")") or "none"))
    local f = self:Data()
    if f then
        local g = self:GearRec()
        local set, back = {}, {}
        for slot, id in pairs(g.set) do set[#set + 1] = slot .. "=" .. (itemName(id) or id) end
        for slot, id in pairs(g.back) do back[#back + 1] = slot .. "=" .. (itemName(id) or id) end
        add("saved fishing set: " .. (#set > 0 and table.concat(set, ", ") or "none") .. "   to put back: " .. (#back > 0 and table.concat(back, ", ") or "none"))
        local n = 0
        for _ in pairs(f.spots) do n = n + 1 end
        add(("journal: %d casts, %d fish, %s, %d spots, %d kinds"):format(f.total.casts, f.total.catches, money(f.total.copper), n, (function() local k = 0 for _ in pairs(f.items) do k = k + 1 end return k end)()))
    end
    local skill = self:Skill()
    add("fishing skill read: " .. (skill and (skill.rank .. " / " .. skill.max .. " via " .. skill.via) or "not found"))
    for _, fn in ipairs({ "GetNumSkillLines", "GetSkillLineInfo", "GetProfessions", "GetProfessionInfo" }) do add("  " .. fn .. ": " .. tostring(type(_G[fn]))) end
    add("  C_TradeSkillUI.GetProfessionInfoBySkillLineID: " .. tostring(type(C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID)) .. "   C_SkillLine: " .. tostring(type(_G.C_SkillLine)))
    if GetProfessions and GetProfessionInfo then
        local ok, list = pcall(function() return { GetProfessions() } end)
        if ok then
            for k = 1, 6 do
                if num(list[k]) then
                    local okI, name, _, rank, maxRank = pcall(GetProfessionInfo, list[k])
                    add(("  profession slot %d: %s"):format(k, okI and (tostring(name) .. " " .. tostring(rank) .. "/" .. tostring(maxRank)) or "error"))
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local okN, n = pcall(GetNumSkillLines)
        local names = {}
        for i = 1, (okN and num(n) or 0) do local ok, nm = pcall(GetSkillLineInfo, i); if ok and type(nm) == "string" then names[#names + 1] = nm end end
        add("  skill list entries: " .. #names .. (#names > 0 and (" (" .. table.concat(names, ", "):sub(1, 300) .. ")") or ""))
    end
    return out
end

-- fishing skill: the game has changed how it lists skills over the years, so try each way and use the first that answers
-- casts per skill point: when the skill goes up, the casts since the last rise are noted (the last 8 rises are kept)
function M:NoteSkill(f)
    local sk = self:Skill()
    if not (sk and sk.rank and sk.rank > 0) then return end
    local L = f.skillLog or {}
    f.skillLog = L
    if L.rank and sk.rank > L.rank and L.casts and L.max == sk.max then
        local per = (f.total.casts - L.casts) / (sk.rank - L.rank)
        L.per = L.per or {}
        L.per[#L.per + 1] = per
        while #L.per > 8 do table.remove(L.per, 1) end
    end
    if L.rank ~= sk.rank or L.max ~= sk.max then L.rank, L.max, L.casts = sk.rank, sk.max, f.total.casts end
end

-- the skill-up guide: casts per point lately, points and casts to the cap, how well this water treats you, and what to do at the cap
function M:SkillGuide()
    local f = self:Data()
    local sk = self:Skill()
    if not (f and sk and sk.max and sk.max > 0) then return nil end
    local g = { rank = sk.rank, max = sk.max, toCap = max(0, sk.max - sk.rank) }
    local L = f.skillLog
    if L and L.per and #L.per >= 2 then
        local t = {}
        for i, v in ipairs(L.per) do t[i] = v end
        table.sort(t)
        g.perPoint = t[math.ceil(#t / 2)]
        g.castsToCap = floor(g.perPoint * g.toCap + 0.5)
    end
    local z = self:Zone()
    local zr = z and f.zones[z]
    if zr and (zr.casts or 0) >= 15 then
        g.zone, g.hereRate, g.hereCasts = z, min(100, floor((zr.catches or 0) / zr.casts * 100 + 0.5)), zr.casts
    end
    if sk.max >= 300 and sk.rank >= 300 then
        g.step = "Fishing is at its cap. Nothing left to train."
    elseif sk.max == 75 then
        g.step = "Visit a fishing trainer for Journeyman Fishing (up to 150) before you reach 75."
    elseif sk.max == 150 then
        g.step = "At 150 you need Expert Fishing: the book \"Expert Fishing - The Bass and You\" from Old Man Heming in Booty Bay (lowest level, near the inn). It raises the cap to 225."
    elseif sk.max == 225 then
        g.step = "At 225 Artisan Fishing comes from Nat Pagle in Dustwallow Marsh (his quest raises the cap to 300)."
    end
    if g.hereRate and g.hereRate < 45 then
        g.hereTip = "Many fish get away here. Water where more casts land a catch levels you faster, since points come from catches."
    end
    return g
end

-- gold per hour for a zone: from the time actually spent there; older zones (before time was kept) are estimated from casts
function M:ZoneRate(zr)
    local f = self:Data()
    local secs, est = zr.seconds or 0, false
    if secs < 60 then
        local perCast = (f.total.seconds or 0) / max(1, f.total.casts or 0)
        secs = (zr.casts or 0) * (perCast > 0 and perCast or 20)
        est = true
    end
    if secs < 60 then return nil end
    return floor((zr.copper or 0) / secs * 3600), est, secs
end

-- whether this character has Cooking (asked at most once a minute)
function M:HasCooking()
    if self.cookChecked and GetTime and GetTime() - self.cookChecked < 60 then return self.cook end
    self.cookChecked = GetTime and GetTime() or 0
    self.cook = false
    if GetProfessions and GetProfessionInfo then
        local ok, list = pcall(function() return { GetProfessions() } end)
        if ok then
            for k = 1, 6 do
                local idx = list[k]
                if num(idx) then
                    local okI, name = pcall(GetProfessionInfo, idx)
                    if okI and type(name) == "string" and safe(name) and name == "Cooking" then self.cook = true end
                end
            end
        end
    end
    if not self.cook and GetNumSkillLines and GetSkillLineInfo then
        local okN, n = pcall(GetNumSkillLines)
        for i = 1, (okN and num(n)) or 0 do
            local ok, name = pcall(GetSkillLineInfo, i)
            if ok and name == "Cooking" then self.cook = true end
        end
    end
    return self.cook
end

-- what to do with a catch: auction house or vendor, by which pays more per item (and "or cook it" for raw fish if you cook)
function M:SellTip(id, name)
    local okI, _, _, _, _, _, _, _, _, _, _, vend = pcall(function() return C_Item.GetItemInfo(id) end)
    vend = okI and num(vend) or 0
    local A = ns.Auction
    local ah = A and A.GetPrice and select(2, pcall(A.GetPrice, A, id))
    ah = num(ah)
    local net = ah and floor(ah * 0.95) or nil                  -- after the auction house cut
    local tipText
    if net and net > vend * 1.25 and net > 0 then tipText = "Auction house, about " .. money(net) .. " each after the cut"
    elseif vend > 0 then tipText = "Vendor, " .. money(vend) .. " each" .. (net and net > 0 and " (auction house pays less)" or "")
    elseif net and net > 0 then tipText = "Auction house, about " .. money(net) .. " each"
    else tipText = "No price known yet (scan the auction house)" end
    if type(name) == "string" and name:find("^Raw ") and self:HasCooking() then tipText = tipText .. ", or cook it for skill" end
    return tipText
end

-- your fishing skill, read from whichever skill API this client has
function M:Skill()
    -- 1. the old skill list
    if GetNumSkillLines and GetSkillLineInfo then
        local okN, n = pcall(GetNumSkillLines)
        if okN and num(n) then
            for i = 1, n do
                local ok, name, isHeader, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, i)
                if ok and not isHeader and type(name) == "string" and safe(name) and name == "Fishing" then
                    return { rank = num(rank) or 0, max = num(maxRank) or 0, via = "skill list" }
                end
            end
        end
    end
    -- 2. the professions list (primary, secondary, archaeology, fishing, cooking)
    if GetProfessions and GetProfessionInfo then
        local ok, list = pcall(function() return { GetProfessions() } end)
        if ok then
            for k = 1, 6 do
                local idx = list[k]
                if num(idx) then
                    local okI, name, _, rank, maxRank = pcall(GetProfessionInfo, idx)
                    if okI and type(name) == "string" and safe(name) and name == "Fishing" then
                        return { rank = num(rank) or 0, max = num(maxRank) or 0, via = "professions" }
                    end
                end
            end
        end
    end
    -- 3. the profession line by number (Fishing is skill line 356)
    local T = _G.C_TradeSkillUI
    if T and T.GetProfessionInfoBySkillLineID then
        local ok, info = pcall(T.GetProfessionInfoBySkillLineID, 356)
        if ok and type(info) == "table" and num(info.skillLevel) and (info.skillLevel > 0 or (num(info.maxSkillLevel) or 0) > 0) then
            return { rank = info.skillLevel, max = num(info.maxSkillLevel) or 0, via = "skill line 356" }
        end
    end
end
