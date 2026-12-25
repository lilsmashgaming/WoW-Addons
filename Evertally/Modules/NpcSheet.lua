-- NPC info sheet: a small stat card for whoever you are talking to (quest NPC, vendor, trainer ...).
-- Everything on it is read live from the game ("npc" unit) or from QuestieDB. A line only appears when the game
-- really supplies the value; nothing is guessed. Attack / spell power are not exposed by the game for NPCs, so there is
-- no line for them.
local ADDON, ns = ...
local Art = ns.Art
local floor, max = math.floor, math.max

local S = {}
ns.NpcSheet = S

local GOLD = { 0.91, 0.70, 0.31 }
local ROW_H, MAX_ROWS, W = 18, 16, 204

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

local function commas(n)
    n = floor(tonumber(n) or 0)
    local s = tostring(n)
    local r
    repeat s, r = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until r == 0
    return s
end

local POWER_NAME = { [0] = "Mana", [1] = "Rage", [2] = "Focus", [3] = "Energy" }
local FLAG_LABEL = {
    VENDOR = "Vendor", FLIGHT_MASTER = "Flight master", TRAINER = "Trainer", SPIRIT_HEALER = "Spirit healer",
    INNKEEPER = "Innkeeper", BANKER = "Banker", BATTLEMASTER = "Battlemaster", AUCTIONEER = "Auctioneer",
    STABLEMASTER = "Stable master", REPAIR = "Repairs", TABARD_DESIGNER = "Tabards", PETITIONER = "Petitions",
    BARBER = "Barber", TRANSMOGRIFIER = "Transmogrifier",
}
local FLAG_ORDER = { "VENDOR", "REPAIR", "TRAINER", "FLIGHT_MASTER", "INNKEEPER", "BANKER", "AUCTIONEER", "STABLEMASTER",
    "BATTLEMASTER", "SPIRIT_HEALER", "TABARD_DESIGNER", "PETITIONER", "BARBER", "TRANSMOGRIFIER" }
-- QuestieDB's own bits (Forever / Era flavour), used only if the library does not publish its enum
local FALLBACK_FLAGS = { VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, SPIRIT_HEALER = 32, INNKEEPER = 128, BANKER = 256,
    PETITIONER = 512, TABARD_DESIGNER = 1024, BATTLEMASTER = 2048, AUCTIONEER = 4096, STABLEMASTER = 8192, REPAIR = 16384 }

local function bitSet(v, bit) return v and bit and bit > 0 and floor(v / bit) % 2 == 1 end

function S.NpcId(unit)
    local g = call(UnitGUID, unit or "npc")
    if type(g) ~= "string" then return nil end
    local kind, id = g:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" then return nil end
    return tonumber(id)
end

-- This client hands back "secret" values for some unit stats (a secret number cannot be compared, added or formatted by
-- an addon; it can only be handed to a text field). plain() drops them, raw rows pass them straight to the text field.
local issecret = _G.issecretvalue or function() return false end
local function plain(v)
    if v ~= nil and issecret(v) then return nil end
    return v
end
local function try(fn, ...)
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

-- Gather the facts. Returns { name, sub, levelLine, rows = { {label, text, raw}, ... } }
function S.Info(unit, opts)
    opts = opts or {}
    -- this client may not answer for the "npc" unit while a window is open; the NPC you talk to is normally also your target
    if not plain(call(UnitName, unit or "npc")) then
        local t = plain(call(UnitName, "target"))
        if t and (not opts.name or t == opts.name) then unit = "target" end
    end
    unit = unit or "npc"
    local d = { rows = {}, unit = unit, secret = 0 }
    local function row(l, v, raw)
        if raw ~= nil then d.rows[#d.rows + 1] = { l, nil, raw }
        elseif v and v ~= "" then d.rows[#d.rows + 1] = { l, v } end
    end
    -- a stat: show it as text when the game lets us read it, otherwise hand the secret value to the text field
    local function stat(label, v, fmt)
        if v == nil then return end
        if issecret(v) then d.secret = d.secret + 1; row(label, nil, v); return end
        if type(v) == "number" and v > 0 then row(label, fmt and fmt(v) or commas(v)) end
    end
    d.name = plain(call(UnitName, unit)) or opts.name or ""
    local lib = _G.LibQuestieDB
    local id = try(S.NpcId, unit)
    d.id = id
    if lib and lib.Npc and id then d.sub = try(lib.Npc.Get, id, "subName") end

    local bits = {}
    try(function()
        local lvl = call(UnitLevel, unit)
        if issecret(lvl) then d.secret = d.secret + 1; row("Level", nil, lvl)
        elseif lvl and lvl > 0 then bits[#bits + 1] = "Level " .. lvl
        elseif lvl == -1 then bits[#bits + 1] = "Level |cffff4040??|r" end
        local cls = plain(call(UnitClassification, unit))
        local clsText = type(cls) == "string" and ({ elite = "Elite", rare = "Rare", rareelite = "Rare Elite", worldboss = "Boss" })[cls]
        if clsText then bits[#bits + 1] = clsText end
        local ctype = plain(call(UnitCreatureType, unit))
        if type(ctype) == "string" and ctype ~= "" and ctype ~= "Not specified" then bits[#bits + 1] = ctype end
    end)
    d.levelLine = table.concat(bits, " ")

    try(function() stat("Health", call(UnitHealthMax, unit)) end)
    try(function()
        local pmax = call(UnitPowerMax, unit)
        local ptype = plain(call(UnitPowerType, unit))
        -- most NPCs have an empty rage or energy pool; a value we can't read is only shown for mana
        if issecret(pmax) and ptype ~= 0 then return end
        stat(POWER_NAME[type(ptype) == "number" and ptype or 0] or "Power", pmax)
    end)
    -- combat numbers: shown only if the game returns something (it normally does not for NPCs)
    try(function() stat("Attack power", call(UnitAttackPower, unit)) end)
    try(function() stat("Armor", call(UnitArmor, unit)) end)

    try(function()
        local react = plain(call(UnitReaction, "player", unit))
        if type(react) == "number" then
            row("Attitude", react >= 5 and "|cff6fe07aFriendly|r" or (react == 4 and "|cffffd24aNeutral|r" or "|cffff6060Hostile|r"))
        end
    end)

    if lib and lib.Npc and id then
        try(function()
            local flags = call(lib.Npc.Get, id, "npcFlags")
            if flags and flags > 0 then
                local enum = lib.Enum and lib.Enum.npcFlags or {}
                local out = {}
                for _, key in ipairs(FLAG_ORDER) do
                    local b = enum[key] or FALLBACK_FLAGS[key]
                    if bitSet(flags, b) then out[#out + 1] = FLAG_LABEL[key] end
                end
                if #out > 0 then row("Services", table.concat(out, ", ")) end
            end
        end)
        try(function()
            local starts = call(lib.Npc.Get, id, "questStarts")
            local ends = call(lib.Npc.Get, id, "questEnds")
            local ns_, ne = type(starts) == "table" and #starts or 0, type(ends) == "table" and #ends or 0
            if ns_ > 0 or ne > 0 then row("Quests", ("%d start, %d end here"):format(ns_, ne)) end
        end)
    end

    -- notable stock of the open vendor window
    if opts.merchant then
        try(function()
            local n = call(GetMerchantNumItems)
            if n and n > 0 then
                row("Sells", n .. " items")
                local best = {}
                for i = 1, n do
                    local link = call(GetMerchantItemLink, i)
                    if link then
                        local iname, _, q
                        if C_Item and C_Item.GetItemInfo then iname, _, q = call(C_Item.GetItemInfo, link) end
                        if not iname and GetItemInfo then iname, _, q = call(GetItemInfo, link) end
                        if iname and q and q >= 3 then best[#best + 1] = { iname, q } end
                    end
                end
                if #best > 0 then
                    table.sort(best, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
                    local names = {}
                    for i = 1, math.min(3, #best) do names[i] = best[i][1] end
                    row("Notable", table.concat(names, ", ") .. (#best > 3 and (" +" .. (#best - 3)) or ""))
                end
            end
        end)
    end
    return d
end

-- the NPC info card (built once)
function S:Frame()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "EvertallyNpcSheet", UIParent)
    self.frame = f
    f:SetSize(W, 120)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:Hide()
    Art.Panel(f, { corner = 18 })
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    f.title:SetWidth(W - 28)
    f.title:SetJustifyH("LEFT")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.sub:SetWidth(W - 28)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetTextColor(0.7, 0.7, 0.76)
    f.level = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.level:SetWidth(W - 28)
    f.level:SetJustifyH("LEFT")
    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetHeight(1)
    f.rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
    f.rows = {}
    for i = 1, MAX_ROWS do
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetJustifyH("LEFT")
        l:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        local v = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetJustifyH("LEFT")
        v:SetJustifyV("TOP")
        f.rows[i] = { l = l, v = v }
    end
    return f
end

-- anchor: frame to sit beside (to its right, or its left when there is no room)
function S:Show(anchor, opts)
    local f = self:Frame()
    local d = S.Info("npc", opts)
    self.lastUnit = d.unit
    if d.name == "" then self:Hide(); return end
    self.data = d
    f.title:SetText(d.name)
    f.sub:SetText(type(d.sub) == "string" and d.sub ~= "" and ("<" .. d.sub .. ">") or "")
    f.level:ClearAllPoints()
    f.level:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 0, -2)
    f.level:SetText(d.levelLine or "")
    f.rule:ClearAllPoints()
    f.rule:SetPoint("TOPLEFT", f.level, "BOTTOMLEFT", 0, -6)
    f.rule:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    -- secret numbers can't be compared, but a text field can tell us whether it ended up as "0" (an empty pool)
    f.probe = f.probe or f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.probe:Hide()
    local keep = {}
    for _, e in ipairs(d.rows) do
        local drop = false
        if e[3] ~= nil then
            local shown = e[3]
            local okF, formatted = pcall(_G.BreakUpLargeNumbers or function(x) return x end, shown)
            if okF and formatted ~= nil then shown = formatted end
            e.shown = shown
            if pcall(f.probe.SetText, f.probe, shown) then
                -- never compare the text when the game marked it secret: that comparison is what the game logs as taint
                local t = f.probe:GetText()
                if not (_G.issecretvalue and issecretvalue(t)) and (t == "0" or t == "" or t == nil) then drop = true end
            end
        end
        if not drop then keep[#keep + 1] = e end
    end
    d.rows = keep
    local y = 0
    local top = f.rule
    for i = 1, MAX_ROWS do
        local r, e = f.rows[i], d.rows[i]
        if e then
            r.l:ClearAllPoints(); r.v:ClearAllPoints()
            r.l:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -(i == 1 and 8 or 0) - y)
            r.l:SetText(e[1])
            r.l:SetWidth(64)
            r.v:SetPoint("TOPLEFT", r.l, "TOPRIGHT", 4, 0)
            r.v:SetWidth(W - 28 - 68)
            local h = ROW_H
            if e[3] ~= nil then
                -- secret value: let the game's own text field show it
                if not pcall(r.v.SetText, r.v, e.shown or e[3]) then r.v:SetText("|cff9a9aa5hidden by the game|r") end
            else
                r.v:SetText(e[2])
                local okH, hh = pcall(function()
                    local sh = r.v:GetStringHeight() or 12
                    if _G.issecretvalue and issecretvalue(sh) then return ROW_H end   -- the game hid the text, so its height is hidden too
                    return max(ROW_H, floor(sh + 4))
                end)
                if okH then h = hh end
            end
            r.l:Show(); r.v:Show()
            y = y + h
        else
            r.l:Hide(); r.v:Hide()
        end
    end
    local head = 14 + (f.title:GetStringHeight() or 16) + 2 + (f.sub:GetStringHeight() or 0) + 2 + (f.level:GetStringHeight() or 12) + 7
    f:SetHeight(head + (#d.rows > 0 and (8 + y) or 0) + 14)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
    f.anchor = anchor
    f:Show()
end

function S:Hide() if self.frame then self.frame:Hide() end end

---------------------------------------------------------------------
-- Vendor window: attach the sheet to Blizzard's merchant frame
---------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:SetScript("OnEvent", function(_, event)
    local T = ns.Talk
    local on = T and T.enabled and T.db and T.db.npcSheet and T.db.npcSheetVendors ~= false
    if event == "MERCHANT_SHOW" then
        if on and _G.MerchantFrame then S:Show(_G.MerchantFrame, { merchant = true }) end
    else
        S:Hide()
    end
end)
