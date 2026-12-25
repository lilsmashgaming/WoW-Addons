-- Characters: every character of yours at a glance. Gold on hand, what their bags, bank and mailbox are worth at your
-- auction prices, their professions, and when you last played them. Each character is read while you play it (bank and
-- mail once you have opened them), so a character you have not logged into since installing shows what was last seen.
local ADDON, ns = ...
local C = {}
ns.Characters = C
local floor, max = math.floor, math.max
local A = ns.Auction

local function now() return (GetServerTime and GetServerTime()) or time() end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function moneyShort(c)
    c = c or 0
    if c >= 10000 then return ("%s|cffe8c050g|r"):format(floor(c / 10000)) end
    if c >= 100 then return ("%s|cffc0c0c8s|r"):format(floor(c / 100)) end
    return c .. "|cffc08050c|r"
end
local function ago(t)
    if not t or t <= 0 then return "|cff8a8a94never|r" end
    local d = max(0, now() - t)
    if d < 300 then return "|cff73d98cnow|r" end
    if d < 3600 then return floor(d / 60) .. " min ago" end
    if d < 86400 then return floor(d / 3600) .. " h ago" end
    return floor(d / 86400) .. " days ago"
end
local function classHex(file)
    local c = file and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS) and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[file]
    if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
    return "|cffe0e0e6"
end

-- keep this character's gold, level and last-played time with its inventory record
local function note()
    if not (A and A.Inv) then return end
    local ok, rec = pcall(A.Inv, A, true)
    if not (ok and rec) then return end
    local okM, m = pcall(GetMoney)
    if okM and type(m) == "number" then rec.money = m end
    rec.level = UnitLevel and UnitLevel("player") or rec.level
    rec.seen = now()
    local okZ, z = pcall(GetZoneText)
    if okZ and type(z) == "string" and z ~= "" then rec.zone = z end
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGOUT" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function() pcall(note) end)

-- worth of a list of { [itemID] = count } at your prices (auction lowest, else vendor)
local function worth(list)
    local total, priced = 0, 0
    for id, n in pairs(list or {}) do
        local p = A and A.Market and select(1, A:Market(id))
        if not p then
            local ok, sell = pcall(function() return select(11, C_Item.GetItemInfo(id)) end)
            p = ok and type(sell) == "number" and sell or nil
        end
        if p then total = total + p * n; priced = priced + 1 end
    end
    return total, priced
end

-- every character on this account and faction, with gold, worth of their items, professions and when last played
function C:List()
    local out = {}
    local d = A and A.db
    local inv = d and d.inventory and d.inventory.all
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    local me = UnitName and UnitName("player")
    local mail = ns.db and ns.db.mail
    for name, rec in pairs(inv or {}) do
        if not (fac and rec.faction and rec.faction ~= fac) then
            local bags = worth(rec.bags)
            local bank = worth(rec.bank)
            local mailItems = worth(rec.mail)
            local box
            for key, b in pairs((mail and mail.boxes) or {}) do if b.name == name or key:match("^" .. name .. "%-") then box = b end end
            local sk = d.skills and d.skills[name .. "-" .. (fac or "?")]
            local profs = {}
            for p, v in pairs((sk and sk.list) or {}) do profs[#profs + 1] = ("%s %d"):format(p, v[1]) end
            table.sort(profs)
            out[#out + 1] = { name = name, class = rec.class, level = rec.level, money = rec.money, bags = bags, bank = bank,
                bankSeen = rec.t and rec.t.bank, mail = mailItems + ((box and box.gold) or 0), mailN = box and box.n, mailSoon = box and box.soon,
                profs = profs, seen = (name == me) and now() or rec.seen, zone = rec.zone, me = name == me }
        end
    end
    table.sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        return ((a.money or 0) + a.bags + a.bank + a.mail) > ((b.money or 0) + b.bags + b.bank + b.mail)
    end)
    return out
end

---------------------------------------------------------------------
-- page
---------------------------------------------------------------------
local FW, ROWH, ROWS = 778, 44, 10
local COLS = { 16, 220, 320, 420, 520, 620 }
local MUTED = { 0.56, 0.58, 0.64 }

function C:Build(body)
    local H = ns.Hub
    local ui = {}
    body.ui = ui
    local top = H.Card(body, FW, 78)
    top:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ui.total = H.Text(top, "", "GameFontHighlightLarge", 18, -14, 400)
    ui.totalSub = H.Text(top, "", "GameFontHighlightSmall", 18, -44, 740, MUTED)
    local heads = { "Character", "Gold", "Bags", "Bank", "Mail", "Last played" }
    local card = H.Card(body, FW, 30 + ROWS * ROWH)
    card:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -86)
    if card.bar then card.bar:Hide() end
    for i, h in ipairs(heads) do
        local fs = H.Text(card, h:upper(), "GameFontNormalSmall", COLS[i], -12, 96, MUTED)
        if i > 1 then fs:SetJustifyH("LEFT") end
    end
    ui.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, card)
        r:SetSize(FW - 16, ROWH)
        r:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -30 - (i - 1) * ROWH)
        r.line = r:CreateTexture(nil, "BACKGROUND"); r.line:SetColorTexture(1, 1, 1, 0.05)
        r.line:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0); r.line:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0); r.line:SetHeight(1)
        r.name = H.Text(r, "", "GameFontHighlight", COLS[1] - 8, -7, 196)
        r.sub = H.Text(r, "", "GameFontHighlightSmall", COLS[1] - 8, -25, 196, MUTED)
        r.cells = {}
        for c = 2, 6 do
            r.cells[c] = H.Text(r, "", "GameFontHighlight", COLS[c] - 8, -7, 98)
            r.cells[c].sub = H.Text(r, "", "GameFontHighlightSmall", COLS[c] - 8, -25, 150, MUTED)
        end
        r:Hide()
        ui.rows[i] = r
    end
    ui.empty = H.Text(card, "", "GameFontHighlight", 16, -44, 740, MUTED)
end

function C:Paint(body)
    local ui = body and body.ui
    if not ui then return end
    pcall(note)
    local list = self:List()
    local gold, items = 0, 0
    for _, c in ipairs(list) do gold = gold + (c.money or 0); items = items + c.bags + c.bank + c.mail end
    ui.total:SetText(("%s  |cff9a9aa5on %d character%s|r"):format(money(gold), #list, #list == 1 and "" or "s"))
    ui.totalSub:SetText(("Gold on hand. Items in bags, banks and mail are worth about %s more at your auction prices."):format(money(items)))
    for i, r in ipairs(ui.rows) do
        local c = list[i]
        if c then
            r:Show()
            r.name:SetText(classHex(c.class) .. c.name .. "|r" .. (c.level and ("  |cff9a9aa5" .. c.level .. "|r") or ""))
            r.sub:SetText(#c.profs > 0 and table.concat(c.profs, ", ") or (c.zone or ""))
            r.cells[2]:SetText(c.money and moneyShort(c.money) or "|cff8a8a94?|r"); r.cells[2].sub:SetText(c.money and "" or "log in once")
            r.cells[3]:SetText(moneyShort(c.bags)); r.cells[3].sub:SetText("")
            r.cells[4]:SetText(c.bankSeen and moneyShort(c.bank) or "|cff8a8a94?|r"); r.cells[4].sub:SetText(c.bankSeen and "" or "open the bank once")
            local soon = c.mailSoon and c.mailSoon <= 3
            r.cells[5]:SetText(c.mailN and (c.mailN > 0 and moneyShort(c.mail) or "|cff8a8a94empty|r") or "|cff8a8a94?|r")
            r.cells[5].sub:SetText(c.mailN and c.mailN > 0 and ((soon and "|cffff6060" or "") .. c.mailN .. " mail" .. (c.mailN == 1 and "" or "s") .. (soon and ", expiring|r" or "")) or (c.mailN and "" or "open a mailbox once"))
            r.cells[6]:SetText(ago(c.seen)); r.cells[6].sub:SetText(c.me and "" or (c.zone or ""))
        else
            r:Hide()
        end
    end
    ui.empty:SetText(#list == 0 and "Log in to each of your characters once and they appear here." or "")
end

function C.Page()
    return {
        id = "chars", title = "Characters", icon = "rail:purse", sub = "All your characters: gold, what they carry, and when you last played them.",
        help = "Each character is read while you play it: gold and bags always, the bank once you open it, the mailbox once you open one. Item worth uses your auction prices (or the vendor price for items with none). Only characters of your current faction are shown.",
        build = function(body) C:Build(body) end,
        refresh = function(body) C:Paint(body) end,
        onShow = function(body) C:Paint(body) end,
    }
end
