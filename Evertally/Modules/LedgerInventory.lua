-- Ledger: where your items are. Remembers what each of your characters carries, wears, keeps in the bank and has in the mailbox,
-- so an item tooltip can say "you have 7: 5 in bags, 2 in the bank" and which other characters hold some.
-- Read-only: it only reads your own bags, bank, mailbox and equipped gear while you are logged in. It never moves anything.
-- A character's bank and mail are only known after that character has opened the bank / the mailbox once.
local ADDON, ns = ...
local M = ns.Auction
if not M then return end
local floor, max = math.floor, math.max

local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
local function num(v) return type(v) == "number" and safe(v) and v or nil end
local function now() return (_G.time and time()) or 0 end

-- characters are saved in one list; the realm name is never kept or shown
local function realmName() return "all" end

-- this character's saved record
function M:Inv(create)
    local d = self.db
    if not d then return nil end
    if not self.mergedStrays then self:MergeStrays() end
    d.inventory = d.inventory or {}
    local realm = realmName()
    d.inventory[realm] = d.inventory[realm] or {}
    local name = (UnitName and UnitName("player")) or "?"
    local rec = d.inventory[realm][name]
    if not rec and create then
        rec = { bags = {}, bank = {}, equipped = {}, mail = {}, t = {} }
        d.inventory[realm][name] = rec
    end
    if rec then
        rec.bags = rec.bags or {}; rec.bank = rec.bank or {}; rec.equipped = rec.equipped or {}; rec.mail = rec.mail or {}; rec.t = rec.t or {}
        local _, class = UnitClass and UnitClass("player")
        rec.class = class or rec.class
        rec.faction = (UnitFactionGroup and UnitFactionGroup("player")) or rec.faction
    end
    return rec, realm, name
end

---------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------
local function addTo(t, id, n) if id and n and n > 0 then t[id] = (t[id] or 0) + n end end

-- the bag numbers that hold the bank: the main bank (-1) and the extra bank bags after the carried bags
function M:BankBagIds()
    local ids = {}
    local E = _G.Enum and Enum.BagIndex
    if E and E.Bank then ids[#ids + 1] = E.Bank else ids[#ids + 1] = -1 end
    local first = (_G.NUM_BAG_SLOTS or 4) + 1
    if E and type(E.ReagentBag) == "number" and E.ReagentBag >= first then first = E.ReagentBag + 1 end   -- the reagent bag is not a bank bag
    local last = first + (_G.NUM_BANKBAGSLOTS or 7) - 1
    for b = first, last do ids[#ids + 1] = b end
    return ids
end

-- read every bag slot: item counts and free slots
local function scanBags(ids)
    local out, slots, used = {}, 0, 0
    local C = _G.C_Container
    if not (C and C.GetContainerItemInfo and C.GetContainerNumSlots) then return out, 0, 0 end
    for _, bag in ipairs(ids) do
        local okN, n = pcall(C.GetContainerNumSlots, bag)
        n = okN and num(n) or 0
        slots = slots + n
        for slot = 1, n do
            local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
            if ok and type(info) == "table" then
                local id, cnt = num(info.itemID), num(info.stackCount)
                if id then addTo(out, id, cnt or 1); used = used + 1 end
            end
        end
    end
    return out, slots, used
end

-- save what this character carries
function M:ScanBags()
    local rec = self:Inv(true)
    if not rec then return end
    local ids = {}
    for b = 0, (_G.NUM_BAG_SLOTS or 4) do ids[#ids + 1] = b end
    local out = scanBags(ids)
    -- the reagent bag slot of newer clients, when this client has one
    local E = _G.Enum and Enum.BagIndex
    if E and E.ReagentBag then local extra = scanBags({ E.ReagentBag }); for id, n in pairs(extra) do addTo(out, id, n) end end
    rec.bags = out
    rec.t.bags = now()
    self:ScanEquipped()
end

-- save what this character wears
function M:ScanEquipped()
    local rec = self:Inv(true)
    if not rec then return end
    local out = {}
    if GetInventoryItemID then
        for slot = 1, 19 do
            local ok, id = pcall(GetInventoryItemID, "player", slot)
            id = ok and num(id)
            if id then addTo(out, id, 1) end
        end
    end
    rec.equipped = out
    rec.t.equipped = now()
end

-- only counts as a bank scan when the bank is actually open: closed, the game reports empty bank bags
function M:BankOpen()
    if self.bankIsOpen then return true end
    local f = _G.BankFrame
    return f and f.IsShown and f:IsShown() or false
end

-- save the bank (only while it is open)
function M:ScanBank()
    if not self:BankOpen() then return end
    local rec = self:Inv(true)
    if not rec then return end
    local out, slots, used = scanBags(self:BankBagIds())
    if slots == 0 then return end
    rec.bank = out
    rec.t.bank = now()
    self.lastBankScan = ("%d slots, %d stacks"):format(slots, used)
end

-- save the mailbox items
function M:ScanMail()
    if not (GetInboxNumItems and GetInboxItem) then return end
    local rec = self:Inv(true)
    if not rec then return end
    local out = {}
    local okN, count = pcall(GetInboxNumItems)
    count = okN and num(count) or 0
    local per = _G.ATTACHMENTS_MAX_RECEIVE or 16
    for i = 1, count do
        for j = 1, per do
            local ok, _, id, _, cnt = pcall(GetInboxItem, i, j)
            id = ok and num(id)
            if id then addTo(out, id, num(cnt) or 1) end
        end
    end
    rec.mail = out
    rec.t.mail = now()
end

---------------------------------------------------------------------
-- Events
---------------------------------------------------------------------
local ev = CreateFrame("Frame")
local due
local function later(fn)
    if _G.C_Timer and C_Timer.After then C_Timer.After(0.5, fn) else fn() end
end

for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYERBANKSLOTS_CHANGED",
    "PLAYERBANKBAGSLOTS_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
M.invSeen = {}
ev:SetScript("OnEvent", function(_, event, arg)
    M.invSeen[event] = (M.invSeen[event] or 0) + 1
    if not M.db then return end
    if event == "BANKFRAME_OPENED" then
        M.bankIsOpen = true
        later(function() pcall(M.ScanBank, M) end)
    elseif event == "BANKFRAME_CLOSED" then
        pcall(M.ScanBank, M)
        M.bankIsOpen = false
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        -- newer clients open the bank through this event instead; the bank frame itself tells us
        later(function()
            local f = _G.BankFrame
            local open = f and f.IsShown and f:IsShown() or false
            if open then M.bankIsOpen = true; pcall(M.ScanBank, M) elseif M.bankIsOpen then M.bankIsOpen = false end
        end)
    elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERBANKBAGSLOTS_CHANGED" then
        if M:BankOpen() then later(function() pcall(M.ScanBank, M) end) end
    elseif event == "MAIL_INBOX_UPDATE" then
        later(function() pcall(M.ScanMail, M) end)
    elseif event == "MAIL_CLOSED" then
        pcall(M.ScanMail, M)
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        pcall(M.ScanEquipped, M)
    else
        -- logins, zoning and every bag change: coalesce into one scan
        if due then return end
        due = true
        later(function() due = false; pcall(M.ScanBags, M); if M:BankOpen() then pcall(M.ScanBank, M) end end)
    end
end)

---------------------------------------------------------------------
-- Reading it back
---------------------------------------------------------------------
-- { name, class, realm, bags, bank, equipped, mail, total, t, mine } for every character that holds some of this item.
-- Counts come from what was saved, so other characters show what they had when you last played them.
function M:Holdings(itemID)
    local d = self.db
    local out = {}
    if not (d and d.inventory and itemID) then return out end
    local myRealm, myName = realmName(), (UnitName and UnitName("player")) or "?"
    for realm, chars in pairs(d.inventory) do
        for name, rec in pairs(chars) do
            local b, k, e, m = rec.bags and rec.bags[itemID] or 0, rec.bank and rec.bank[itemID] or 0,
                rec.equipped and rec.equipped[itemID] or 0, rec.mail and rec.mail[itemID] or 0
            if b + k + e + m > 0 then
                local t = 0
                for _, v in pairs(rec.t or {}) do t = max(t, v) end
                out[#out + 1] = { name = name, realm = realm, class = rec.class, bags = b, bank = k, equipped = e, mail = m,
                    total = b + k + e + m, t = rec.t or {}, mine = (realm == myRealm and name == myName), sameRealm = true }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if a.sameRealm ~= b.sameRealm then return a.sameRealm end
        return a.name < b.name
    end)
    return out
end

local function agoText(t)
    if not t or t <= 0 then return "never" end
    local s = max(0, now() - t)
    if s < 120 then return "just now" end
    if s < 3600 then return floor(s / 60) .. " min ago" end
    if s < 86400 then return floor(s / 3600) .. " h ago" end
    return floor(s / 86400) .. " d ago"
end

local function where(h)
    local parts = {}
    if h.bags > 0 then parts[#parts + 1] = "bags " .. h.bags end
    if h.bank > 0 then parts[#parts + 1] = "bank " .. h.bank end
    if h.mail > 0 then parts[#parts + 1] = "mail " .. h.mail end
    if h.equipped > 0 then parts[#parts + 1] = "worn" end
    return table.concat(parts, "  |cff55555d.|r  ")
end

local function classColor(class)
    local c = _G.RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
    if c then return ("|cff%02x%02x%02x"):format(floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5)) end
    return "|cffd8d8e0"
end

-- the "you have" block. Returns true when it added lines.
function M:InventoryLines(tooltip, itemID)
    if not itemID then return false end
    local list = self:Holdings(itemID)
    local mine, others = nil, {}
    for _, h in ipairs(list) do if h.mine then mine = h else others[#others + 1] = h end end
    local rec = self:Inv(false)
    if not mine and #others == 0 then
        -- nothing anywhere: only worth a line once we have looked at least at the bags
        return false
    end
    if mine then
        tooltip:AddDoubleLine("|cffe8b34fYou have:|r", "|cffffffff" .. mine.total .. "|r  |cffd8d8e0" .. where(mine) .. "|r")
        -- a quiet hint for what has never been read, shown only a few times per session
        local missing = {}
        if rec and not (rec.t and rec.t.bank) then missing[#missing + 1] = "bank" end
        if rec and not (rec.t and rec.t.mail) then missing[#missing + 1] = "mailbox" end
        if #missing > 0 and (self.invHints or 0) < 4 then
            self.invHints = (self.invHints or 0) + 1
            tooltip:AddLine("|cffa8a8b0Open your " .. table.concat(missing, " and ") .. " once to count it here|r")
        end
    elseif rec then
        tooltip:AddDoubleLine("|cffe8b34fYou have:|r", "|cffc4c4ccnone|r")
    end
    local shown = 0
    for _, h in ipairs(others) do
        shown = shown + 1
        if shown > 8 then tooltip:AddLine("|cffc4c4ccand " .. (#others - 8) .. " more characters|r"); break end
        local nm = classColor(h.class) .. h.name .. "|r"
        local latest = 0
        for _, v in pairs(h.t) do latest = max(latest, v) end
        tooltip:AddDoubleLine("  " .. nm .. "  |cffffffff" .. h.total .. "|r", "|cffd8d8e0" .. where(h) .. "|r  |cffa8a8b0" .. agoText(latest) .. "|r")
    end
    return true
end

-- text for the Ledger debug report
function M:InvReport()
    local out = {}
    local function add(s) out[#out + 1] = s end
    local d = self.db
    add("inventory events seen: " .. (next(self.invSeen) and (function() local t = {} for k, v in pairs(self.invSeen) do t[#t + 1] = k .. "=" .. v end table.sort(t) return table.concat(t, ", ") end)() or "none yet"))
    add("bank bag ids: " .. table.concat(self:BankBagIds(), ","))
    add("bank open: " .. tostring(self:BankOpen()) .. "   last bank scan: " .. tostring(self.lastBankScan or "none this session"))
    if not (d and d.inventory) then add("no characters saved yet"); return out end
    local realms = {}
    for r in pairs(d.inventory) do realms[#realms + 1] = r end
    table.sort(realms)
    for _, r in ipairs(realms) do
        local names = {}
        for n in pairs(d.inventory[r]) do names[#names + 1] = n end
        table.sort(names)
        for _, n in ipairs(names) do
            local rec = d.inventory[r][n]
            local function cnt(t) local k, s = 0, 0 for _, v in pairs(t or {}) do k = k + 1; s = s + v end return k .. " kinds / " .. s .. " items" end
            add(("  %s-%s: bags %s; bank %s (%s); mail %s (%s); worn %s"):format(n, r, cnt(rec.bags), cnt(rec.bank), agoText(rec.t and rec.t.bank),
                cnt(rec.mail), agoText(rec.t and rec.t.mail), cnt(rec.equipped)))
        end
    end
    return out
end
