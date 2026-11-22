-- Gathering: what Mining, Herbalism and Skinning give you, and where.
-- Reads the loot window after you gather (nothing is looted, cast or clicked for you) and keeps, per profession,
-- the last items, totals per item, and the zone each item came from most.
local ADDON, ns = ...
local F = ns.Format
local floor, max = math.floor, math.max

local M = ns:NewModule("gather", "Gathering", {
    short = "Gathering",
    alias = { "mining", "herbalism", "skinning", "gather" },
    defaults = { announce = false },
    options = {
        { type = "check", key = "announce", label = "Print a chat line for each gather (item, amount, zone)" },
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

function M:OnEnable()
    self:RegisterEvent("UNIT_SPELLCAST_START", "OnCast")
    self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", "OnCast")
    self:RegisterEvent("LOOT_OPENED", "OnLoot")
end

local function spellName(id)
    local nm
    if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id); nm = ok and n or nil end
    if not nm and GetSpellInfo then local ok, n = pcall(GetSpellInfo, id); nm = ok and n or nil end
    return type(nm) == "string" and safe(nm) and nm or nil
end

function M:OnCast(event, unit, _, spellID)
    if unit ~= "player" then return end
    local kind = BY_SPELL[spellName(spellID) or ""]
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
                if self.db.announce and ns.Print then ns:Print(("%s: %s x%d in %s"):format(c.kind, name, qty, zone)) end
            end
        end
    end
    if got > 0 then
        d.nodes = d.nodes + 1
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
        help = "After you mine, pick an herb or skin a creature, Evertally reads the loot window and keeps the items, how many, and the zone. The right side shows what you found most of and the zone it came from most. Prices, when shown, are from your own auction scans. Evertally only reads; it never gathers, loots or casts for you.",
        build = function(body) M:BuildPage(body) end,
        refresh = function(body) M:PaintPage(body) end,
        onShow = function(body) M:PaintPage(body) end,
    }
end
ns.Gather = M
