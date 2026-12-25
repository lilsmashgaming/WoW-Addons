-- Gathering: what Mining, Herbalism and Skinning give you, and where.
-- Reads the loot window after you gather (nothing is looted, cast or clicked for you) and keeps, per profession,
-- the last items, totals per item, and the zone each item came from most.
local ADDON, ns = ...
local F = ns.Format
local floor, max = math.floor, math.max

local M = ns:NewModule("gather", "Gathering", {
    short = "Gathering",
    alias = { "mining", "herbalism", "skinning", "gather" },
    defaults = { announce = false, mapMining = true, mapHerb = true },
    options = {
        { type = "check", key = "announce", label = "Print a chat line for each gather (item, amount, zone)" },
        { type = "check", key = "mapMining", label = "Show the mining nodes you have found on the world map" },
        { type = "check", key = "mapHerb", label = "Show the herbs you have found on the world map" },
    },
})

local KINDS = {
    { key = "mining", title = "Mining", spell = "Mining", icon = "prof:Mining", tex = "Interface\\Icons\\Trade_Mining" },
    { key = "herb", title = "Herbalism", spell = "Herb Gathering", icon = "prof:Herbalism", tex = "Interface\\Icons\\Trade_Herbalism" },
    { key = "skin", title = "Skinning", spell = "Skinning", icon = "prof:Skinning", tex = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
}
local BY_SPELL = {}
for _, k in ipairs(KINDS) do BY_SPELL[k.spell] = k.key end
M.kinds = KINDS

local LAST_MAX, WINDOW = 40, 25      -- kept entries per profession; seconds a loot window counts after the cast starts

local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
local function num(v) return type(v) == "number" and safe(v) end
local function stamp() return (time and time()) or 0 end

-- gathering data for one kind (mining, herb, skinning), created on first use
function M:Data(key)
    local d = self.db
    d.data = type(d.data) == "table" and d.data or {}
    local r = d.data[key]
    if type(r) ~= "table" then r = {}; d.data[key] = r end
    r.items = type(r.items) == "table" and r.items or {}
    r.zones = type(r.zones) == "table" and r.zones or {}
    r.last = type(r.last) == "table" and r.last or {}
    r.nodes = tonumber(r.nodes) or 0
    return r
end

local function spellName(id)
    local nm
    if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id); nm = ok and n or nil end
    if not nm and GetSpellInfo then local ok, n = pcall(GetSpellInfo, id); nm = ok and n or nil end
    return type(nm) == "string" and safe(nm) and nm or nil
end

-- gathering spells by id too (the name can differ on this client): Mining, Herb Gathering, Skinning and their ranks
local BY_ID = { [2575] = "mining", [2576] = "mining", [3564] = "mining", [10248] = "mining", [29354] = "mining", [32606] = "mining",
    [2366] = "herb", [2368] = "herb", [3570] = "herb", [11993] = "herb", [28695] = "herb", [32605] = "herb",
    [8613] = "skin", [8617] = "skin", [8618] = "skin", [10768] = "skin", [32678] = "skin" }
-- which gathering skill a spell is (by spell id, then by name)
local function kindOf(spellID)
    if type(spellID) == "number" and safe(spellID) and BY_ID[spellID] then return BY_ID[spellID] end
    local nm = spellName(spellID)
    if not nm then return nil end
    if BY_SPELL[nm] then return BY_SPELL[nm] end
    local l = nm:lower()
    if l:find("mining") then return "mining" end
    if l:find("herb") then return "herb" end
    if l:find("skinning") then return "skin" end
end

function M:OnEnable()
    self:RegisterEvent("UNIT_SPELLCAST_START", "OnCast")
    self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", "OnCast")
    self:RegisterEvent("LOOT_OPENED", "OnLoot")
    self:RegisterEvent("UNIT_SPELLCAST_SENT", "OnSent")
end

-- the node's own name ("Copper Vein", "Peacebloom") comes with the cast as its target
function M:OnSent(event, unit, target, _, spellID)
    if unit ~= "player" then return end
    local kind = kindOf(spellID)
    if kind and type(target) == "string" and safe(target) and target ~= "" then self.sentName, self.sentKind = target, kind end
end

---------------------------------------------------------------------
-- Nodes: where you gathered, so they can go on the map (like GatherMate). Nodes closer than about a few steps merge.
---------------------------------------------------------------------
local MERGE = 0.006          -- map units (0..1); about 5-10 yards in a normal zone
local PER_MAP = 500

-- where you are on the map, or nil with the reason in M.whyNot
local function here()
    local CM = _G.C_Map
    if not (CM and CM.GetBestMapForUnit and CM.GetPlayerMapPosition) then M.whyNot = "the game gives no map position here"; return nil end
    local okM, map = pcall(CM.GetBestMapForUnit, "player")
    if not (okM and num(map)) then M.whyNot = "no map for where you stand (" .. tostring(map) .. ")"; return nil end
    local okP, pos = pcall(CM.GetPlayerMapPosition, map, "player")
    if not (okP and pos) then M.whyNot = "no position on map " .. map .. " (" .. tostring(pos) .. ")"; return nil end
    local okX, x, y = pcall(pos.GetXY, pos)
    if not (okX and num(x) and num(y)) or (x == 0 and y == 0) then M.whyNot = "position unreadable (" .. tostring(okX) .. ", " .. (issecretvalue and issecretvalue(x) and "secret" or tostring(x)) .. ")"; return nil end
    return map, x, y
end

function M:NodeDB()
    local d = self.db
    d.nodes = type(d.nodes) == "table" and d.nodes or {}
    return d.nodes
end

-- note a gather at the player's spot; returns the node record
function M:NoteNode(kind, name, items)
    if kind ~= "mining" and kind ~= "herb" then return end
    M.whyNot = nil
    local map, x, y = here()
    if not map then return end
    local all = self:NodeDB()
    local list = all[map] or {}
    all[map] = list
    local best, bd
    for _, n in ipairs(list) do
        if n.k == kind and (n.name == name or not name) then
            local dx, dy = n.x - x, n.y - y
            local d = dx * dx + dy * dy
            if d < MERGE * MERGE and (not bd or d < bd) then best, bd = n, d end
        end
    end
    if not best then
        if #list >= PER_MAP then table.remove(list, 1) end
        best = { k = kind, name = name, x = x, y = y, n = 0 }
        list[#list + 1] = best
    else
        best.x, best.y = (best.x * 3 + x) / 4, (best.y * 3 + y) / 4      -- settle toward the true spot
    end
    best.n = best.n + 1
    best.t = stamp()
    best.items = best.items or {}
    for id, q in pairs(items or {}) do best.items[id] = (best.items[id] or 0) + q end
    if ns.MapPins then ns.MapPins:Refresh() end
    if not self.toldKept and ns.Print then
        self.toldKept = true
        ns:Print(("|cff73d98cGathering map:|r kept %s at %.1f, %.1f (open the map to see it)."):format(name or kind, x * 100, y * 100))
    end
    return best
end

-- a spot from a friend (Sharing): merge with one of yours nearby, or add it marked as theirs. True when it added or grew one.
function M:MergeNode(map, kind, name, x, y, n, t, who)
    local all = self:NodeDB()
    local list = all[map] or {}
    all[map] = list
    for _, e in ipairs(list) do
        if e.k == kind and (not name or not e.name or e.name == name) then
            local dx, dy = e.x - x, e.y - y
            if dx * dx + dy * dy < MERGE * MERGE then
                if (t or 0) > (e.t or 0) then e.t = t end
                if not e.name then e.name = name end
                return false
            end
        end
    end
    if #list >= PER_MAP then table.remove(list, 1) end
    list[#list + 1] = { k = kind, name = name, x = x, y = y, n = n or 1, t = t or 0, from = who }
    return true
end

function M:NodeCount(kind)
    local n = 0
    for _, list in pairs(self:NodeDB()) do for _, e in ipairs(list) do if e.k == kind then n = n + 1 end end end
    return n
end

local NODE_ICON = { mining = "Interface\\Icons\\Trade_Mining", herb = "Interface\\Icons\\INV_Misc_Flower_02" }
local function ago2(t)
    local d = stamp() - (t or 0)
    if d < 3600 then return ("%d min ago"):format(max(1, d / 60)) end
    if d < 86400 then return ("%d h ago"):format(d / 3600) end
    return ("%d days ago"):format(d / 86400)
end

-- pins for the world map
local function pinsFor(map)
    local out = {}
    if M.enabled == false then return out end
    local list = M.db and M.db.nodes and M.db.nodes[map]
    if not list then return out end
    for _, e in ipairs(list) do
        if (e.k == "mining" and M.db.mapMining) or (e.k == "herb" and M.db.mapHerb) then
            out[#out + 1] = { x = e.x, y = e.y, icon = NODE_ICON[e.k], size = 11, tip = function(tt)
                tt:AddLine(e.name or (e.k == "mining" and "Mining node" or "Herb"), 0.55, 0.85, 0.55)
                if e.from then
                    local who = ns.Share and ns.Share.Who and ns.Share:Who(e.from) or "a friend"
                    tt:AddLine(("Found by %s, %s"):format(who, ago2(e.t)), 0.6, 0.8, 1)
                else
                    tt:AddLine(("Gathered %d time%s, last %s"):format(e.n or 1, (e.n or 1) == 1 and "" or "s", ago2(e.t)), 0.85, 0.85, 0.85)
                end
                local d = M:Data(e.k)
                local l = {}
                for id, q in pairs(e.items or {}) do l[#l + 1] = { id, q } end
                table.sort(l, function(a, b) return a[2] > b[2] end)
                for i = 1, math.min(4, #l) do
                    local it = d.items[l[i][1]]
                    tt:AddLine("  " .. ((it and it.name) or ("item " .. l[i][1])) .. " x" .. l[i][2], 0.75, 0.75, 0.8)
                end
            end }
        end
    end
    return out
end
if ns.MapPins then ns.MapPins:Add("gather", pinsFor) end


-- a short note of what the game reported, so a gather that is not noticed can be looked into (/reload, then ask Claude)
function M:Diag(t)
    local d = self.db
    d.diag = type(d.diag) == "table" and d.diag or {}
    table.insert(d.diag, 1, date("%H:%M:%S") .. " " .. t)
    while #d.diag > 20 do table.remove(d.diag) end
end

function M:OnCast(event, unit, _, spellID)
    if unit ~= "player" then return end
    local kind = kindOf(spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        self:Diag(("%s id=%s name=%s -> %s"):format(event, safe(spellID) and tostring(spellID) or "secret", tostring(spellName(spellID)), tostring(kind)))
    end
    if kind then self.cast = { kind = kind, t = GetTime and GetTime() or 0 } end
end

function M:Zone()
    local z = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText())
    if type(z) == "string" and safe(z) and z ~= "" then return z end
    return "Unknown"
end

function M:Sub()
    local s = GetSubZoneText and GetSubZoneText()
    if type(s) == "string" and safe(s) and s ~= "" then return s end
end

function M:OnLoot()
    local c = self.cast
    self:Diag(("LOOT_OPENED cast=%s items=%s"):format(c and c.kind or "none", tostring(GetNumLootItems and GetNumLootItems())))
    if not c then return end
    local nowT = GetTime and GetTime() or 0
    if nowT - c.t > WINDOW then self.cast = nil; return end
    if self.lootAt and nowT - self.lootAt < 0.6 then return end      -- the window can announce itself twice
    self.lootAt = nowT
    self.cast = nil
    local count = (GetNumLootItems and GetNumLootItems()) or 0
    local zone, sub = self:Zone(), self:Sub()
    local d = self:Data(c.kind)
    local got = 0
    local nodeItems = {}
    for i = 1, count do
        local kind = GetLootSlotType and GetLootSlotType(i)
        if kind == nil or kind == 1 then
            local link = GetLootSlotLink and GetLootSlotLink(i)
            local icon, name, qty = nil, nil, 1
            if GetLootSlotInfo then
                local a, b, q = GetLootSlotInfo(i)
                icon, name = a, b
                if num(q) and q > 0 then qty = q end
            end
            local id = type(link) == "string" and safe(link) and tonumber(link:match("item:(%d+)")) or nil
            if id then
                if type(name) ~= "string" or not safe(name) or name == "" then
                    local ok, nm = pcall(function() return C_Item.GetItemInfo(link) end)
                    name = ok and type(nm) == "string" and safe(nm) and nm or ("item " .. id)
                end
                local it = d.items[id] or { n = 0 }
                it.n = it.n + qty; it.name = name
                if type(icon) == "string" or num(icon) then it.icon = icon end
                d.items[id] = it
                local z = d.zones[zone] or { n = 0, items = {} }
                z.n = z.n + qty; z.items[id] = (z.items[id] or 0) + qty
                d.zones[zone] = z
                d.last[#d.last + 1] = { t = stamp(), id = id, n = qty, name = name, zone = zone, sub = sub }
                got = got + qty
                nodeItems[id] = (nodeItems[id] or 0) + qty
                if self.db.announce and ns.Print then ns:Print(("%s: %s x%d in %s"):format(c.kind, name, qty, zone)) end
            end
        end
    end
    if got > 0 then
        d.nodes = d.nodes + 1
        local nodeName = (self.sentKind == c.kind) and self.sentName or nil
        self.sentName, self.sentKind = nil, nil
        local ok, rec = pcall(self.NoteNode, self, c.kind, nodeName, nodeItems)
        -- say once why a spot was not kept, so it is not a silent mystery
        if (c.kind == "mining" or c.kind == "herb") and not (ok and rec) and not self.toldWhy then
            self.toldWhy = true
            if ns.Print then ns:Print("|cffffd24aGathering map:|r this spot was not kept: " .. (ok and (self.whyNot or "unknown reason") or tostring(rec))) end
        end
        if ok and rec then self.toldWhy = nil end
        while #d.last > LAST_MAX do table.remove(d.last, 1) end
        if ns.Hub and ns.Hub.current == "gather" then ns.Hub:RefreshPage() end
    end
end

---------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------
function M:Recent(key, limit)
    local d = self:Data(key)
    local out = {}
    for i = #d.last, 1, -1 do
        out[#out + 1] = d.last[i]
        if #out >= (limit or 5) then break end
    end
    return out
end

-- items by total found, each with the zone it came from most
function M:Top(key, limit)
    local d = self:Data(key)
    local list = {}
    for id, it in pairs(d.items) do
        local bestZone, bestN = nil, 0
        for zone, z in pairs(d.zones) do
            local n = z.items[id] or 0
            if n > bestN then bestZone, bestN = zone, n end
        end
        list[#list + 1] = { id = id, name = it.name, n = it.n, zone = bestZone, zoneN = bestN, icon = it.icon }
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return (a.name or "") < (b.name or "") end)
    local out = {}
    for i = 1, math.min(#list, limit or 5) do out[i] = list[i] end
    return out
end

function M:Totals(key)
    local d = self:Data(key)
    local items = 0
    for _, it in pairs(d.items) do items = items + it.n end
    local bestZone, bestN = nil, 0
    for zone, z in pairs(d.zones) do if z.n > bestN then bestZone, bestN = zone, z.n end end
    return { items = items, nodes = d.nodes, zone = bestZone, zoneN = bestN }
end

function M:Reset(key)
    if self.db.data then self.db.data[key] = nil end
end

---------------------------------------------------------------------
-- Journal page: one card per profession
---------------------------------------------------------------------
local ACCENT = { 0.55, 0.78, 0.55 }
local FW, CARD_H = 778, 172

local function ago(t)
    local d = stamp() - (t or 0)
    if d < 90 then return "just now" end
    if d < 3600 then return ("%d min ago"):format(d / 60) end
    if d < 86400 then return ("%d h ago"):format(d / 3600) end
    return ("%d d ago"):format(d / 86400)
end

local function price(id)
    local a = ns.Auction
    if a and a.Market then
        local p = a:Market(id)
        if p and F and F.Money then return F.Money(p) end
    end
end

function M:BuildPage(body)
    local H = ns.Hub
    body.cards = {}
    for i, k in ipairs(KINDS) do
        local card = H.Card(body, FW, CARD_H)
        card:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -(i - 1) * (CARD_H + 6))
        local ico = card:CreateTexture(nil, "ARTWORK")
        ico:SetSize(34, 34); ico:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
        ico:SetTexture(k.tex); ico:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        card.title = H.Text(card, k.title, "GameFontNormalLarge", 58, -10, 300, ACCENT)
        card.sub = H.Text(card, "", "GameFontHighlightSmall", 58, -32, 700, nil, { 0.7, 0.7, 0.75 })
        H.Text(card, "Last gathered", "GameFontNormalSmall", 16, -58, 200, nil, { 0.85, 0.7, 0.4 })
        H.Text(card, "Most found, and where", "GameFontNormalSmall", 400, -58, 300, nil, { 0.85, 0.7, 0.4 })
        card.last, card.top = {}, {}
        for r = 1, 5 do
            local y = -76 - (r - 1) * 18
            card.last[r] = { when = H.Text(card, "", "GameFontHighlightSmall", 16, y, 70, nil, { 0.6, 0.6, 0.66 }),
                what = H.Text(card, "", "GameFontHighlightSmall", 90, y, 170), where = H.Text(card, "", "GameFontHighlightSmall", 262, y, 130, nil, { 0.7, 0.7, 0.75 }) }
            card.top[r] = { what = H.Text(card, "", "GameFontHighlightSmall", 400, y, 170), where = H.Text(card, "", "GameFontHighlightSmall", 574, y, 190, nil, { 0.7, 0.7, 0.75 }) }
        end
        card.msg = H.Text(card, "", "GameFontHighlightSmall", 16, -80, 740, nil, { 0.7, 0.7, 0.75 })
        if k.key ~= "skin" then
            local opt = k.key == "mining" and "mapMining" or "mapHerb"
            card.map = ns.Widgets.Button(card, "", 120, function()
                M.db[opt] = not M.db[opt]
                if ns.MapPins then ns.MapPins:Refresh() end
                M:PaintPage(body)
            end)
            card.map:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12)
            card.mapOpt = opt
            card.nodes = H.Text(card, "", "GameFontHighlightSmall", 10, -10, 200, nil, { 0.7, 0.7, 0.75 })
            card.nodes:ClearAllPoints(); card.nodes:SetPoint("RIGHT", card.map, "LEFT", -10, 0); card.nodes:SetJustifyH("RIGHT")
        end
        body.cards[k.key] = card
    end
end

function M:PaintPage(body)
    if not (body and body.cards) then return end
    for _, k in ipairs(KINDS) do
        local card = body.cards[k.key]
        local t = self:Totals(k.key)
        card.sub:SetText(t.items == 0 and "Nothing recorded yet." or
            ("%d items from %d gathers.%s"):format(t.items, t.nodes, t.zone and ("  Best zone so far: " .. t.zone .. " (" .. t.zoneN .. ").") or ""))
        local recent, top = self:Recent(k.key, 5), self:Top(k.key, 5)
        if card.map then
            local on = self.db[card.mapOpt]
            card.map:SetLabel(on and "Hide on map" or "Show on map")
            if card.map.SetTip then card.map:SetTip(on and "Hide these on the world map" or "Show these on the world map",
                "Every spot you have gathered at, as a mark on the world map (open it with M). Hover one for what it gave you.") end
            local n = self:NodeCount(k.key)
            card.nodes:SetText(n > 0 and (n .. " spots known") or "Spots are kept from now on")
        end
        card.msg:SetText(t.items == 0 and ("Gather with %s and what you get appears here. Evertally only reads the loot window after you gather."):format(k.title) or "")
        for r = 1, 5 do
            local e, p = recent[r], top[r]
            local L, T = card.last[r], card.top[r]
            if e then
                L.when:SetText(ago(e.t)); L.what:SetText(("%s x%d"):format(e.name or "?", e.n)); L.where:SetText(e.sub and (e.sub .. ", " .. e.zone) or e.zone)
            else L.when:SetText(""); L.what:SetText(""); L.where:SetText("") end
            if p then
                local v = price(p.id)
                T.what:SetText(("%s x%d%s"):format(p.name or "?", p.n, v and ("  |cff9a9aa6" .. v .. "|r") or ""))
                T.where:SetText(p.zone and ("most in " .. p.zone .. " (" .. p.zoneN .. ")") or "")
            else T.what:SetText(""); T.where:SetText("") end
        end
    end
end

function M.Page()
    return {
        id = "gather", title = "Gathering", icon = "prof:Mining", sub = "What Mining, Herbalism and Skinning gave you, and where.",
        help = "After you mine, pick an herb or skin a creature, Evertally reads the loot window and keeps the items, how many, and the zone. Mining and herb spots are also kept and shown on the world map (\"Show on map\"), so you can find them again. The right side shows what you found most of and the zone it came from most. Prices, when shown, are from your own auction scans. Evertally only reads; it never gathers, loots or casts for you.",
        build = function(body) M:BuildPage(body) end,
        refresh = function(body) M:PaintPage(body) end,
        onShow = function(body) M:PaintPage(body) end,
    }
end
ns.Gather = M
