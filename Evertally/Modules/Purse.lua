-- Purse: gold per hour with income/expense split by where the money moved.
-- Money seen while a bank, auction house, trade, mail, vendor, trainer or flight window is open
-- is attributed to that source. Bank/guild-bank moves are ignored entirely (they are transfers).
local ADDON, ns = ...
local F = ns.Format
local floor, max = math.floor, math.max

local M = ns:NewModule("purse", "Purse", {
    short = "Gold",
    alias = { "gold", "purse" },
    defaults = {
        resetOnLogin = true,
        afkPause = true,
        warmup = 30,
        countVendor = true,
        countAuction = true,
    },
    options = {
        { type = "check", key = "resetOnLogin", label = "Reset on fresh login (kept through /reload)" },
        { type = "check", key = "afkPause", label = "Pause timer while AFK" },
        { type = "check", key = "countVendor", label = "Count vendor sales as farmed gold" },
        { type = "check", key = "countAuction", label = "Count auction house profit (sales minus buys) as farmed gold" },
        { type = "slider", key = "warmup", label = "Warm-up before rates (s)", min = 0, max = 120, step = 5 },
    },
})

local INCOME_KINDS = { "loot", "vendor", "mail", "trade", "auction" }
local EXPENSE_KINDS = { "vendor", "repair", "trainer", "flight", "mail", "trade", "auction", "other" }

local INCOME_LABEL = {
    loot = "Looted / quests", vendor = "Vendor sales", mail = "Mail", trade = "Trade", auction = "Auction house",
}
local EXPENSE_LABEL = {
    vendor = "Vendor purchases", repair = "Repairs", trainer = "Training", flight = "Flights", mail = "Mail",
    trade = "Trade", auction = "Auction house", other = "Other",
}

-- window open/close events -> context flag
local CONTEXT_EVENTS = {
    MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
    MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
    TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
    GUILDBANKFRAME_OPENED = { "bank", true }, GUILDBANKFRAME_CLOSED = { "bank", false },
    TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
    TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
}

---------------------------------------------------------------------
-- State
---------------------------------------------------------------------
local function fresh()
    return {
        initialized = true,
        startMoney = GetMoney(),
        adjust = 0,          -- signed sum of ignored (transfer) money
        inc = {}, exp = {},
        clock = {},
    }
end

function M:ResetData()
    self:NewChar(fresh())
    self.last = GetMoney()
    self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
end

function M:OnRestore() self.last = GetMoney() end

function M:OnPauseChanged(paused)
    if not paused then self.last = GetMoney() end
end

function M:OnEnable()
    self.ctx = {}
    if not self.char.initialized then
        self:NewChar(fresh())
    else
        self:Bind()
    end
    self.last = GetMoney()
    self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
    self:HookRepairs()
    self:HookMail()
    self:RegisterEvent("PLAYER_MONEY", "OnMoney")
    self:RegisterEvent("PLAYER_FLAGS_CHANGED", "OnFlags")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnterWorld")
    for event in pairs(CONTEXT_EVENTS) do self:RegisterEvent(event, "OnContext") end
end

-- Repairs are money out at a vendor like a purchase, so they are told apart by watching the repair calls
function M:HookRepairs()
    if M.hooked then return end
    M.hooked = true
    local function mark() M.repairT = GetTime and GetTime() or 0 end
    if _G.RepairAllItems then hooksecurefunc("RepairAllItems", mark) end
    if _G.PickupInventoryItem then hooksecurefunc("PickupInventoryItem", function() if _G.InRepairMode and InRepairMode() then mark() end end) end
    if _G.C_Container and C_Container.PickupContainerItem then hooksecurefunc(C_Container, "PickupContainerItem", function() if _G.InRepairMode and InRepairMode() then mark() end end) end
    if _G.PickupContainerItem then hooksecurefunc("PickupContainerItem", function() if _G.InRepairMode and InRepairMode() then mark() end end) end
end

-- money taken from an auction sale mail is auction income, not plain mail: note it just before the money arrives
function M:HookMail()
    if M.mailHooked then return end
    M.mailHooked = true
    local function mark(i)
        if not (_G.GetInboxInvoiceInfo and i) then return end
        local ok, itype = pcall(GetInboxInvoiceInfo, i)
        if ok and itype == "seller" then M.mailAucT = GetTime() end
    end
    if _G.TakeInboxMoney then hooksecurefunc("TakeInboxMoney", mark) end
    if _G.AutoLootMailItem then hooksecurefunc("AutoLootMailItem", mark) end
end

function M:OnEnterWorld(event, isLogin)
    if isLogin and self.db.resetOnLogin then
        self:ResetData()
    else
        self.last = GetMoney()
    end
end

function M:OnFlags(event, unit)
    if unit == nil or unit == "player" then
        self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
    end
end

function M:OnContext(event)
    local c = CONTEXT_EVENTS[event]
    if c then self.ctx[c[1]] = c[2] end
end

-- where a money change came from: auction, trade, mail, vendor, trainer, flight or loot
function M:Source(delta)
    local x = self.ctx
    if x.bank then return "ignore" end
    if x.auction then return "auction" end
    if x.trade then return "trade" end
    if x.mail then return "mail" end
    if x.merchant then return "vendor" end
    if x.trainer then return "trainer" end
    if x.taxi then return "flight" end
    return delta > 0 and "loot" or "other"
end

function M:OnMoney()
    local now = GetMoney()
    local d = now - self.last
    self.last = now
    if d == 0 then return end
    local c = self.char
    if self.clock:IsPaused() then
        c.adjust = c.adjust + d          -- paused: keep it out of every figure
        return
    end
    local kind = self:Source(d)
    if kind == "mail" and d > 0 and self.mailAucT and (GetTime() - self.mailAucT) < 2 then kind = "auction" end
    if kind == "vendor" and d < 0 and self.repairT and (GetTime() - self.repairT) < 2 then kind = "repair" end
    if kind == "ignore" then
        c.adjust = c.adjust + d
        return
    end
    self.clock:Start()
    if d > 0 then
        c.inc[kind] = (c.inc[kind] or 0) + d
    else
        c.exp[kind] = (c.exp[kind] or 0) - d
    end
end

---------------------------------------------------------------------
-- Calculations
---------------------------------------------------------------------
function M:Elapsed() return self.clock:Elapsed() end

function M:Farmed()
    local i = self.char.inc
    local v = (i.loot or 0)
    if self.db.countVendor then v = v + (i.vendor or 0) end
    if self.db.countAuction then v = v + self:AuctionNet() end
    return v
end

-- auction house profit this session: what sales paid out minus what you spent buying (can be negative)
function M:AuctionNet()
    return (self.char.inc.auction or 0) - (self.char.exp.auction or 0)
end

function M:Spent()
    local s = 0
    for _, v in pairs(self.char.exp) do s = s + v end
    return s
end

function M:Net()
    return (GetMoney() - self.char.startMoney) - self.char.adjust
end

function M:Warm()
    local c = self.char
    local any = next(c.inc) ~= nil or next(c.exp) ~= nil
    return any and self:Elapsed() >= self.db.warmup
end

function M:PerHour(amount)
    if not self:Warm() then return nil end
    local e = self:Elapsed()
    if e <= 0 then return nil end
    return amount / e * 3600
end

---------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------
M:RegisterRow({ key = "wallet", label = "Gold on hand", default = true,
    get = function() return F.Money(GetMoney()) end })

M:RegisterRow({ key = "farm_rate", label = "Gold / hr (farmed)", default = true,
    get = function()
        local r = M:PerHour(M:Farmed())
        return r and F.Money(r) or "--"
    end })

M:RegisterRow({ key = "farmed", label = "Farmed", default = true,
    get = function() return F.Money(M:Farmed()) end })

M:RegisterRow({ key = "spent", label = "Spent", default = true,
    get = function() return F.Money(M:Spent()) end })

M:RegisterRow({ key = "vendor_in", label = "Vendor sales", default = true,
    get = function() return F.Money(M.char.inc.vendor or 0) end })

M:RegisterRow({ key = "repairs", label = "Repairs", default = true,
    get = function() return F.Money(M.char.exp.repair or 0) end })

M:RegisterRow({ key = "mail_in", label = "From mail", default = true,
    get = function() return F.Money(M.char.inc.mail or 0) end })

M:RegisterRow({ key = "ah_in", label = "From auction house", default = true,
    get = function() return F.Money(M.char.inc.auction or 0) end })

M:RegisterRow({ key = "ah_net", label = "Auction profit", default = true,
    get = function() return F.Money(M:AuctionNet(), true) end })

M:RegisterRow({ key = "ah_out", label = "Spent at auction house", default = false,
    get = function() return F.Money(M.char.exp.auction or 0) end })

M:RegisterRow({ key = "net", label = "Net change", default = true,
    get = function() return F.Money(M:Net(), true) end })

M:RegisterRow({ key = "net_rate", label = "Net / hr", default = false,
    get = function()
        local r = M:PerHour(M:Net())
        return r and F.Money(r, true) or "--"
    end })

M:RegisterRow({ key = "timer", label = "Gold timer", default = true,
    get = function()
        local txt = F.Duration(M:Elapsed())
        if M.clock:IsPaused() then return txt .. " |cffffaa00(paused)|r" end
        if M.clock.afk then return txt .. " |cffffaa00(AFK)|r" end
        if not M.clock:IsRunning() then return "waiting" end
        return txt
    end })

---------------------------------------------------------------------
-- Tooltip detail
---------------------------------------------------------------------
function M:FillTooltip(tt)
    local c = self.char
    tt:AddLine(" ")
    tt:AddLine("Purse", 1, 0.82, 0)
    tt:AddDoubleLine("Active time", F.Duration(self:Elapsed()), 0.7, 0.7, 0.7, 1, 1, 1)
    for _, k in ipairs(INCOME_KINDS) do
        if (c.inc[k] or 0) > 0 then
            tt:AddDoubleLine("+ " .. INCOME_LABEL[k], F.Money(c.inc[k]), 0.5, 1, 0.5, 1, 1, 1)
        end
    end
    for _, k in ipairs(EXPENSE_KINDS) do
        if (c.exp[k] or 0) > 0 then
            tt:AddDoubleLine("- " .. EXPENSE_LABEL[k], F.Money(c.exp[k]), 1, 0.5, 0.5, 1, 1, 1)
        end
    end
    if c.adjust ~= 0 then
        tt:AddDoubleLine("Ignored (bank/paused)", F.Money(c.adjust, true), 0.6, 0.6, 0.6, 1, 1, 1)
    end
end
