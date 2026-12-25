-- Ledger: what your bags are worth, shift-for-stack tooltips, and the tab on the auction house window.
-- Read-only: it only reads your bags, your saved scans and the auction window's frames. It never clicks, buys, bids or posts.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = ns.Auction
if not M then return end
local floor, min, max = math.floor, math.min, math.max
local ACCENT = { 0.91, 0.70, 0.31 }
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff", "00ccff" }

local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function int(n) return (ns.Format and ns.Format.Int and ns.Format.Int(n)) or tostring(n) end
local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end

---------------------------------------------------------------------
-- Bags: every stack you carry, with its auction and vendor value
---------------------------------------------------------------------
-- vendor sell price of one item: the game's number when it is readable (and saved), otherwise the saved one
function M:SellFor(id, sell)
    local pr = self.Prices and self:Prices()
    if type(sell) == "number" and safe(sell) then
        if pr and sell > 0 then pr.sells = pr.sells or {}; pr.sells[id] = sell end
        return sell
    end
    return pr and pr.sells and pr.sells[id] or nil
end

-- Returns list, totals. One row per item (stacks are added together).
function M:BagItems()
    local out, byId = {}, {}
    local C = _G.C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out, { n = 0, ah = 0, net = 0, best = 0, vendor = 0, unpriced = 0, bound = 0 } end
    local cut = self:Cut()
    -- carried bags 0-4, plus the reagent bag slot (bag 5 on this client) when there is one
    local lastBag = (_G.NUM_BAG_SLOTS or 4)
    local E = _G.Enum and Enum.BagIndex
    if E and type(E.ReagentBag) == "number" and E.ReagentBag > lastBag then lastBag = E.ReagentBag end
    if type(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS) == "number" and _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS > lastBag then lastBag = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS end
    for bag = 0, lastBag do
        local okN, slots = pcall(C.GetContainerNumSlots, bag)
        if okN and type(slots) == "number" then
            for slot = 1, slots do
                local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
                if ok and type(info) == "table" and info.itemID and safe(info.itemID) then
                    local id = info.itemID
                    local r = byId[id]
                    if not r then
                        r = { id = id, count = 0, bound = false, quality = info.quality, icon = info.iconFileID, link = info.hyperlink }
                        byId[id] = r
                        out[#out + 1] = r
                    end
                    local sc = tonumber(info.stackCount) or 1
                    r.count = r.count + sc
                    if info.isBound then r.bound = true
                    elseif not r.sellSlot or sc > r.sellCount then r.sellBag, r.sellSlot, r.sellCount = bag, slot, sc end   -- the biggest stack that can be auctioned
                end
            end
        end
    end
    local T = { n = #out, ah = 0, net = 0, best = 0, vendor = 0, unpriced = 0, bound = 0 }
    for _, r in ipairs(out) do
        local _, _, q, _, _, _, _, _, _, icon, sell = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
        if C_Item and C_Item.GetItemInfo then
            local okI, n1, _, q1, _, _, _, _, _, _, ic, sp = pcall(C_Item.GetItemInfo, r.id)
            if okI then
                -- while the auction window is open the game can hand back hidden ("secret") values; those draw as blanks, so they are dropped
                if not (type(n1) == "string" and n1 ~= "" and safe(n1)) then n1 = nil end
                if not (type(q1) == "number" and safe(q1)) then q1 = nil end
                if not (ic and safe(ic)) then ic = nil end
                if not (type(sp) == "number" and safe(sp)) then sp = nil end
                r.name, r.quality, r.icon, sell = n1, r.quality or q1, r.icon or ic, sp; q = q1
            end
        end
        if not r.icon and C_Item and C_Item.GetItemIconByID then
            local okC, tex = pcall(C_Item.GetItemIconByID, r.id)
            if okC then r.icon = tex end
        end
        if not r.name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r.id) end
        -- Names come from the game's item info or from names saved earlier, never cut out of the item link:
        -- text taken from a link can be drawn blank inside the auction window.
        if r.name then
            if self.RememberName then self:RememberName(r.id, r.name) end
        elseif self.ItemName then
            r.name = self:ItemName(r.id)
        end
        if not r.name then r.name = "Loading name..."; r.loading = true end
        r.vendorEach = self:SellFor(r.id, sell) or 0
        r.vendorTotal = r.vendorEach * r.count
        local lo, _, _, _, ptime = self:GetPrice(r.id)
        local pp = self:Prices()
        r.stale = (lo and ptime and pp and pp.time and ptime < pp.time - 60) and true or false      -- older than the newest scan: that scan did not list it
        r.each = (not r.bound and lo and lo > 0) and lo or nil
        r.total = r.each and r.each * r.count or nil
        r.net = r.total and floor(r.total * (1 - cut)) or nil
        if r.net and r.net > r.vendorTotal then r.way = "auction"; r.value = r.net
        elseif r.vendorTotal > 0 then r.way = "vendor"; r.value = r.vendorTotal
        else r.way = r.bound and "bound" or "none"; r.value = 0 end
        if r.total then T.ah = T.ah + r.total; T.net = T.net + r.net end
        T.vendor = T.vendor + r.vendorTotal
        T.best = T.best + r.value
        if r.bound then T.bound = T.bound + 1 elseif not r.each then T.unpriced = T.unpriced + 1 end
        if r.each and r.stale then T.stale = (T.stale or 0) + 1 end
    end
    table.sort(out, function(a, b)
        if (a.total or -1) ~= (b.total or -1) then return (a.total or -1) > (b.total or -1) end
        if a.vendorTotal ~= b.vendorTotal then return a.vendorTotal > b.vendorTotal end
        return a.name < b.name
    end)
    return out, T
end

---------------------------------------------------------------------
-- Bags page
---------------------------------------------------------------------
local ROW_H = 24
local COL = { name = 30, count = 250, each = 305, stack = 405, vend = 520, vtot = 615, way = 715 }

-- card colour follows the look: warm brown on the parchment, the hub's neutral dark elsewhere
function M:cardTint(docked)
    local P = self.panel
    local pg = P and P.pages and P.pages.bags
    if not (pg and pg.cards) then return end
    for _, c in ipairs(pg.cards) do
        if docked then c.bg:SetColorTexture(0.16, 0.11, 0.06, 0.85) else c.bg:SetColorTexture(0.11, 0.11, 0.15, 1) end
    end
end

function M:BuildBagsPage(page)
    local W = ns.Widgets
    local P = self.panel
    page.cards = {}
    local labels = { "On the auction house", "After the auction cut", "Selling each the best way" }
    local tips = {
        "What your unbound items would sell for at the cheapest price from your last scan, before the auction cut.",
        "The same total after the auction house takes its cut.",
        "Each stack counted at whichever is higher: the auction (after the cut) or the vendor. Soulbound items count at vendor value.",
    }
    local cw = (786 - 24 - 16) / 3
    for i = 1, 3 do
        local c = CreateFrame("Frame", nil, page)
        c:SetSize(cw, 56)
        c:SetPoint("TOPLEFT", page, "TOPLEFT", 12 + (i - 1) * (cw + 8), -48)
        c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints(c); c.bg:SetColorTexture(0.11, 0.11, 0.15, 1)
        c.bar = c:CreateTexture(nil, "BORDER"); c.bar:SetPoint("TOPLEFT"); c.bar:SetPoint("BOTTOMLEFT"); c.bar:SetWidth(3)
        c.bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        c.l = W.Label(c, labels[i]); c.l:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -8); c.l:SetTextColor(0.6, 0.6, 0.66)
        c.v = W.Label(c, "", "GameFontNormalLarge"); c.v:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 8)
        c:EnableMouse(true)
        W.Tip(c, labels[i], tips[i], "ANCHOR_BOTTOM")
        page.cards[i] = c
    end
    page.sub = W.Label(page, "")
    page.sub:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -112)
    page.sub:SetTextColor(0.65, 0.65, 0.7)
    -- column heads
    local heads = { { "Item", COL.name, "LEFT" }, { "You carry", COL.count, "LEFT" }, { "AH each", COL.each, "LEFT" }, { "AH stack", COL.stack, "LEFT" }, { "Vendor each", COL.vend, "LEFT" }, { "Vendor stack", COL.vtot, "LEFT" }, { "Best", COL.way, "LEFT" } }
    for _, h in ipairs(heads) do
        local t = W.Label(page, h[1]); t:SetPoint("TOPLEFT", page, "TOPLEFT", 12 + h[2], -132); t:SetTextColor(0.55, 0.55, 0.6)
    end
    local line = page:CreateTexture(nil, "ARTWORK"); line:SetColorTexture(1, 1, 1, 0.08)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, -146); line:SetSize(762, 1)
    page.list = W.List(page, 762, ROW_H * 12, {
        rowHeight = ROW_H,
        render = function(row, it)
            if not row.icon then
                row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(20, 20); row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
                row.cnt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.cnt:SetPoint("LEFT", row, "LEFT", COL.count, 0)
                row.ea = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.ea:SetPoint("LEFT", row, "LEFT", COL.each, 0)
                row.st = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.st:SetPoint("LEFT", row, "LEFT", COL.stack, 0)
                row.ve = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.ve:SetPoint("LEFT", row, "LEFT", COL.vend, 0)
                row.vt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.vt:SetPoint("LEFT", row, "LEFT", COL.vtot, 0)
                row.wy = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.wy:SetPoint("LEFT", row, "LEFT", COL.way, 0)
                row.zebra = row:CreateTexture(nil, "BACKGROUND"); row.zebra:SetAllPoints(row)
            end
            row.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.left:ClearAllPoints()
            row.left:SetPoint("LEFT", row, "LEFT", COL.name, 0)
            row.left:SetWidth(COL.count - COL.name - 8)
            -- plain text plus a text colour: no colour escapes inside the string. If the game still draws nothing, try again another way.
            local hex = QUALITY[it.quality or 1] or "ffffff"
            row.left:SetTextColor(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255)
            row.left:SetText(it.name)
            local okG, got = pcall(row.left.GetText, row.left)
            if okG and (got == nil or got == "") and it.name ~= "" then
                M.blankHits = (M.blankHits or 0) + 1
                if row.left.SetFormattedText then pcall(row.left.SetFormattedText, row.left, "%s", it.name) end
                local okG2, got2 = pcall(row.left.GetText, row.left)
                if okG2 and (got2 == nil or got2 == "") then M.blankStill = (M.blankStill or 0) + 1 end
            end
            row.right:SetText("")
            row.cnt:SetText("x" .. int(it.count))
            row.ea:SetText(it.each and (money(it.each) .. (it.stale and " |cffff8060old|r" or "")) or (it.bound and "|cff8a8a94soulbound|r" or "|cff8a8a94not scanned|r"))
            row.st:SetText(it.total and money(it.total) or "")
            row.ve:SetText(it.vendorEach > 0 and money(it.vendorEach) or "|cff8a8a94none|r")
            row.vt:SetText(it.vendorTotal > 0 and money(it.vendorTotal) or "")
            local way = it.way == "auction" and "|cff73d98cAuction|r" or (it.way == "vendor" and "|cffe8b34fVendor|r" or "|cff8a8a94-|r")
            row.wy:SetText(way)
            row.zebra:SetColorTexture(1, 1, 1, (row.item and (((row.item.rank or 0) % 2) == 0)) and 0.03 or 0)
        end,
        onClick = function(it)
            if M:AuctionOpen() then M:SellItem(it); return end
            M:ShowPage("market"); M:SelectItem(it.id); if P and P.list then P.list:Redraw() end
        end,
        onEnter = function(it, row)
            if not GameTooltip then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. it.id)
            if not ok then GameTooltip:ClearLines(); GameTooltip:AddLine(it.name) end
            GameTooltip:AddLine(" ")
            if M:AuctionOpen() then
                if it.sellSlot then GameTooltip:AddLine("Click to sell it: opens the Sell tab with this stack and a suggested price.", 0.6, 0.9, 0.6)
                else GameTooltip:AddLine("Soulbound: it cannot be put on the auction house.", 0.8, 0.6, 0.6) end
                GameTooltip:AddLine("To see its price history, search for it on the Market page.", 0.6, 0.6, 0.66)
            else
                GameTooltip:AddLine("Click for the price history.", 0.6, 0.9, 0.6)
            end
            GameTooltip:Show()
        end,
        onLeave = function() if GameTooltip then GameTooltip:Hide() end end,
    })
    page.list:SetPoint("TOPLEFT", page, "TOPLEFT", 12, -150)
    page.empty = W.Label(page, "", "GameFontHighlight")
    page.empty:SetPoint("TOPLEFT", page, "TOPLEFT", 40, -190)
    page.empty:SetWidth(700); page.empty:SetJustifyH("LEFT"); page.empty:SetTextColor(0.7, 0.7, 0.75)
    page:SetScript("OnShow", function() M:FitBags() end)
    if P then P:HookScript("OnSizeChanged", function() if page:IsShown() then M:FitBags() end end) end
end

-- the list takes whatever height the panel has (taller in the hub than inside the auction window)
function M:FitBags()
    local P = self.panel
    local page = P and P.pages and P.pages.bags
    if not page then return end
    local h = P:GetHeight() or 446
    page.list:SetVisible(max(4, floor((h - 150 - 26) / ROW_H)))
    page.list:Redraw()
end

function M:PaintBags()
    local P = self.panel
    local page = P and P.pages and P.pages.bags
    if not page then return end
    local list, T = self:BagItems()
    for i, r in ipairs(list) do r.rank = i end
    page.list:SetItems(list, true)
    local p = self:Prices()
    local scanned = p and p.time and p.time > 0
    page.cards[1].v:SetText(T.ah > 0 and money(T.ah) or "-")
    page.cards[2].v:SetText(T.net > 0 and money(T.net) or "-")
    page.cards[3].v:SetText(T.best > 0 and money(T.best) or "-")
    local bits = { ("%d items in your bags"):format(T.n) }
    if T.bound > 0 then bits[#bits + 1] = T.bound .. " soulbound" end
    if T.unpriced > 0 then bits[#bits + 1] = T.unpriced .. " no price" end
    if scanned then bits[#bits + 1] = "last scan " .. (M.Ago and M.Ago(p.time) or "") end
    if (T.stale or 0) > 0 then bits[#bits + 1] = T.stale .. " |cffff8060old|r" end
    page.sub:SetText(table.concat(bits, "  -  "))
    if T.n == 0 then
        page.empty:SetText("Your bags are empty."); page.empty:Show()
    elseif not scanned then
        page.empty:SetText("No prices yet. Open the auction house and press Scan prices once; every item here then shows its auction value."); page.empty:Show()
    else
        page.empty:Hide()
    end
end

-- keep the page fresh while it is open
local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
pcall(ev.RegisterEvent, ev, "GET_ITEM_INFO_RECEIVED")      -- a name we were waiting for has arrived
-- bags change in bursts (looting, sorting): repaint once, half a second after the burst, and only while the Bags page is open
ev:SetScript("OnEvent", function()
    if not (M.panel and M.panel:IsShown() and M.page == "bags") or M.bagsDue then return end
    M.bagsDue = true
    C_Timer.After(0.5, function()
        M.bagsDue = nil
        if M.panel and M.panel:IsShown() and M.page == "bags" then pcall(M.PaintBags, M) end
    end)
end)

---------------------------------------------------------------------
-- Tooltip: hold Shift for the whole stack
---------------------------------------------------------------------
-- hooks the game's own tooltip, so it is set up on enable (and skipped by /et safe tooltip), not when the file loads
function M:HookBagTip()
    if self.bagTipHooked or not (_G.GameTooltip and _G.hooksecurefunc) then return end
    self.bagTipHooked = true
    pcall(hooksecurefunc, _G.GameTooltip, "SetBagItem", function(_, bag, slot) M.tipBag, M.tipSlot = bag, slot end)
    if _G.GameTooltip.HookScript then
        pcall(_G.GameTooltip.HookScript, _G.GameTooltip, "OnHide", function() M.tipBag, M.tipSlot = nil, nil end)
    end
end

-- stack size of the bag slot under the cursor for this item, or nil
function M:TipStack(itemID)
    local C = _G.C_Container
    if not (C and C.GetContainerItemInfo) then return nil end
    local function try(bag, slot)
        if type(bag) ~= "number" or type(slot) ~= "number" then return nil end
        local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and info.itemID == itemID and safe(info.stackCount) then return tonumber(info.stackCount) end
    end
    -- the button under the mouse knows its own bag and slot; this does not depend on the order the tooltip hooks run in
    local gt = _G.GameTooltip                          -- the game's own tooltip: the bag slot under the mouse
    local owner = gt and gt.GetOwner and gt:GetOwner()
    if owner then
        local okB, bag = pcall(function()
            if owner.GetBagID then return owner:GetBagID() end
            local par = owner.GetParent and owner:GetParent()
            return par and par.GetID and par:GetID()
        end)
        local okS, slot = pcall(function() return owner.GetID and owner:GetID() end)
        local n = okB and okS and try(bag, slot)
        if n then return n end
    end
    return try(self.tipBag, self.tipSlot)
end

-- Shift shows what the whole stack is worth. There is no on-screen hint for it; it is just there.
function M:StackLine(tooltip, itemID, lo)
    if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
    local n = self:TipStack(itemID)
    if not (n and n > 1 and lo) then return end
    local total = lo * n
    local net = floor(total * (1 - self:Cut()))
    tooltip:AddDoubleLine("|cffe8b34fStack of " .. n .. ":|r", money(total) .. " |cffd4d4dc(" .. money(net) .. " after cut)|r")
end

-- pressing or releasing Shift or Ctrl while the tooltip is showing redraws it
local mod = CreateFrame("Frame")
mod:RegisterEvent("MODIFIER_STATE_CHANGED")
mod:SetScript("OnEvent", function(_, _, key)
    if not (key == "LSHIFT" or key == "RSHIFT" or key == "LCTRL" or key == "RCTRL") then return end
    -- Ours: run the owner's own OnEnter (an Evertally frame). The game's: never run the owner's OnEnter from here, because that is
    -- the game's own protected code (action buttons, bag slots) and running it from an addon taints it (the combat cooldown errors).
    local ours = GameTooltip
    if ours and ours:IsShown() then
        local owner = ours:GetOwner()
        local onEnter = owner and owner.GetScript and owner:GetScript("OnEnter")
        if onEnter then pcall(onEnter, owner) elseif ours.RefreshData then pcall(ours.RefreshData, ours) end
    end
    local game = _G.GameTooltip
    if game and game ~= ours and game:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
        local isItem = game.GetItem and select(2, pcall(game.GetItem, game))
        if isItem and game.RefreshData then pcall(game.RefreshData, game) end     -- only an item tooltip, the one we add lines to
    end
end)

---------------------------------------------------------------------
-- Extra tooltip lines: vendor price, which way pays more, and how the item has been selling
---------------------------------------------------------------------
-- how it sells, from the Ledger's Demand estimate (an addon cannot see who bought, so every wording says estimate)
-- one word for how an item sells, with a colour: Good (green), Moderate (yellow), Bad (red), Unknown (grey)
function M:SpeedWord(d)
    local g = d and d.grade or "unknown"
    if g == "good" then return "Good", "|cff73d98c" end
    if g == "moderate" then return "Moderate", "|cffe8c050" end
    if g == "bad" then return "Bad", "|cffe0705a" end
    return "Unknown", "|cff9a9aa5"
end

-- the evidence behind the word, for hover tooltips: short lines, numbers you can check
function M:SpeedDetails(tooltip, d)
    if not d then return end
    local o = d.own or {}
    local L, V = { 0.75, 0.75, 0.8 }, { 1, 1, 1 }
    local function row(a, b) tooltip:AddDoubleLine(a, b, L[1], L[2], L[3], V[1], V[2], V[3]) end
    if o.sold + (o.expired or 0) > 0 then
        row("You sold (30 days)", tostring(o.sold))
        if o.expired > 0 then
            local parts = {}
            if o.expCut > 0 then parts[#parts + 1] = o.expCut .. " undercut" end
            if o.expFair > 0 then parts[#parts + 1] = o.expFair .. " at the lowest price" end
            if o.expUnknown > 0 then parts[#parts + 1] = o.expUnknown .. " reason not known" end
            row("You had expire", o.expired .. " (" .. table.concat(parts, ", ") .. ")")
        end
        if d.sellThrough then row("Sold at a fair price", ("%d%%"):format(floor(d.sellThrough * 100 + 0.5))) end
    end
    if d.marketPerDay then
        row("Market (whole server)", ("~%s a day leave, %s listed"):format(floor(d.marketPerDay + 0.5), floor((d.supply or 0) + 0.5)))
    end
    if d.usual then row("Usual price", money(d.usual)) end
    if d.spike then tooltip:AddLine(("Price is %d%% above usual: may fall back"):format(floor(d.spike * 100 + 0.5)), 0.9, 0.8, 0.4) end
    if d.underPriced then tooltip:AddLine("Most of your expiries were undercut: it sells, price it lower", 0.45, 0.85, 0.55, true) end
    if d.grade == "unknown" then tooltip:AddLine("Not enough scans or sales yet.", 0.75, 0.75, 0.8) end
    tooltip:AddLine(d.basis == "you" and "Graded from your own sales." or (d.basis == "market" and "Graded from the market (you have few sales of it)." or ""), 0.55, 0.55, 0.6)
end

function M:SpeedLine(tooltip, itemID)
    local d = self.Demand and self:Demand(itemID)
    local word, col = self:SpeedWord(d)
    tooltip:AddDoubleLine("|cffe8b34fSelling:|r", col .. word .. "|r")
end

-- vendor price, with which way pays more on the right
function M:VendorLine(tooltip, itemID, lo)
    local sell
    if C_Item and C_Item.GetItemInfo then
        local ok, _, _, _, _, _, _, _, _, _, _, sp = pcall(C_Item.GetItemInfo, itemID)
        if ok then sell = self:SellFor(itemID, sp) end
    end
    if not sell then sell = self:SellFor(itemID, nil) end
    if not (sell and sell > 0) then return end
    tooltip:AddDoubleLine("|cffe8b34fVendor:|r", money(sell))
    if IsShiftKeyDown and IsShiftKeyDown() then
        local net = lo and floor(lo * (1 - self:Cut())) or nil
        if net and net ~= sell then
            tooltip:AddDoubleLine("|cffe8b34fPays more:|r", net > sell and ("|cff73d98cauction (+" .. money(net - sell) .. ")|r") or ("|cffe8b34fvendor (+" .. money(sell - net) .. ")|r"))
        end
    end
end

function M:ExtraLines(tooltip, itemID, lo)
    if self.DisenchantLines and self:TipOn("tipDE") and (not self.CanDisenchant or self:CanDisenchant()) then pcall(self.DisenchantLines, self, tooltip, itemID, lo) end
    if self.StackLine then self:StackLine(tooltip, itemID, lo) end
end

---------------------------------------------------------------------
-- Sell from the Bags page. This only fills in the game's own Sell tab (item and a suggested price);
-- the Post button stays yours to press, so nothing is ever posted by the addon.
---------------------------------------------------------------------
function M:AuctionOpen()
    local AH = _G.AuctionHouseFrame
    return AH and AH.IsShown and AH:IsShown() or false
end

local function say(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then DEFAULT_CHAT_FRAME:AddMessage("|cffe8b34fEvertally|r  " .. msg) end
end

-- put a bag item into the auction house sell box
function M:SellItem(it)
    local AH = _G.AuctionHouseFrame
    if not (AH and AH:IsShown()) then return end
    if not it.sellSlot then say(it.name .. " is soulbound, so it cannot be auctioned."); return end
    if not (_G.ItemLocation and ItemLocation.CreateFromBagAndSlot and AH.SetPostItem) then
        say("This client has no SetPostItem, so drag the item into the Sell tab yourself. (Details are in /et debug, Ledger.)"); return
    end
    local ok, err = pcall(function()
        local loc = ItemLocation:CreateFromBagAndSlot(it.sellBag, it.sellSlot)
        AH:SetPostItem(loc)
    end)
    if not ok then say("Could not open the Sell tab for " .. it.name .. ": " .. tostring(err)); return end
    -- the price comes from what the auction house shows right now, never from an old scan: the Sell tab searches the item
    -- itself, and once those results are in, the price is set to one copper under the cheapest. Until then the game's
    -- own price stays, and the warning under the price box (see the guard below) says if it is far off.
    M.sellWant = { id = it.id, at = GetTime and GetTime() or 0, name = it.name }
    M:GuardStart()
    say(it.name .. " is in the Sell tab. The price is set from the live listings in a moment; check it and press Post yourself.")
end

---------------------------------------------------------------------
-- Sell tab guard: the cheapest listing right now, the price you are about to post at, and a red warning when they are far apart.
---------------------------------------------------------------------
local function sellFrames()
    local AH = _G.AuctionHouseFrame
    if not AH then return {} end
    return { AH.CommoditiesSellFrame, AH.ItemSellFrame }
end

local function sellItemID(f)
    local okL, loc = pcall(function() return f.GetItem and f:GetItem() end)
    if okL and loc and _G.C_Item and C_Item.GetItemID then
        local ok, id = pcall(C_Item.GetItemID, loc)
        if ok and type(id) == "number" and safe(id) then return id end
    end
end

-- the cheapest price for ONE item that the auction house is showing right now (nil until its results are in)
function M:LiveLowest(id)
    local C = _G.C_AuctionHouse
    if not (C and id) then return nil end
    if C.GetNumCommoditySearchResults and C.GetCommoditySearchResultInfo then
        local okN, n = pcall(C.GetNumCommoditySearchResults, id)
        if okN and type(n) == "number" and safe(n) and n > 0 then
            for i = 1, math.min(n, 5) do
                local ok, r = pcall(C.GetCommoditySearchResultInfo, id, i)
                -- skip your own listings: undercutting yourself only lowers your price
                if ok and type(r) == "table" and safe(r.unitPrice) and r.unitPrice and not (safe(r.containsOwnerItem) and r.containsOwnerItem and (r.numOwnerItems or 0) >= (r.quantity or 1)) then
                    return r.unitPrice
                end
            end
        end
    end
    if C.MakeItemKey and C.GetNumItemSearchResults and C.GetItemSearchResultInfo then
        local okK, key = pcall(C.MakeItemKey, id)
        if okK and key then
            local okN, n = pcall(C.GetNumItemSearchResults, key)
            if okN and type(n) == "number" and safe(n) and n > 0 then
                local best
                for i = 1, math.min(n, 20) do
                    local ok, r = pcall(C.GetItemSearchResultInfo, key, i)
                    if ok and type(r) == "table" and safe(r.buyoutAmount) and r.buyoutAmount and not (safe(r.containsOwnerItem) and r.containsOwnerItem) then
                        local per = r.buyoutAmount / math.max(1, (safe(r.quantity) and r.quantity) or 1)
                        if not best or per < best then best = per end
                    end
                end
                return best and floor(best)
            end
        end
    end
end

local guard
-- the sell guard: watch the auction house sell box and warn when the price is far off
function M:GuardStart()
    if guard then guard:Show(); return end
    guard = CreateFrame("Frame", nil, UIParent)
    guard:SetSize(1, 1)
    guard.labels = {}
    guard:SetScript("OnUpdate", function(self, dt)
        self.t = (self.t or 0) + (dt or 0)
        if self.t < 0.15 then return end
        self.t = 0
        if not M:AuctionOpen() then return end
        for _, f in ipairs(sellFrames()) do
            local shown = f and f.IsShown and f:IsShown()
            local lbl = f and self.labels[f]
            if shown and f.PriceInput then
                if not lbl then
                    lbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    lbl:SetPoint("TOPLEFT", f.PriceInput, "BOTTOMLEFT", 0, -2)
                    lbl:SetWidth(260); lbl:SetJustifyH("LEFT")
                    self.labels[f] = lbl
                end
                local id = sellItemID(f)
                local live = id and M:LiveLowest(id)
                local pin = f.PriceInput
                -- the price Evertally was asked to fill: set it once the live results are in
                local w = M.sellWant
                if w and w.id == id and live and live > 1 and pin.SetAmount then
                    pcall(pin.SetAmount, pin, live - 1)
                    M.sellWant = nil
                elseif w and (GetTime() - (w.at or 0)) > 8 then
                    M.sellWant = nil
                end
                local okA, amt = pcall(function() return pin.GetAmount and pin:GetAmount() end)
                amt = okA and type(amt) == "number" and amt or nil
                if live and amt and amt > 0 then
                    if amt > live * 1.5 then
                        lbl:SetText(("|cffff5050%s above the cheapest (%s). It will likely not sell.|r"):format(
                            amt >= live * 3 and (floor(amt / live + 0.5) .. "x") or (floor((amt / live - 1) * 100 + 0.5) .. "%"), money(live)))
                    elseif amt < live * 0.7 then
                        lbl:SetText(("|cffffd24a%d%% under the cheapest (%s).|r"):format(floor((1 - amt / live) * 100 + 0.5), money(live)))
                    else
                        lbl:SetText("")              -- a normal price: nothing extra under the game's own boxes
                    end
                    lbl:SetShown(lbl:GetText() ~= "")
                elseif lbl then lbl:Hide() end
            elseif lbl then lbl:Hide() end
        end
    end)
end

-- the guard runs whenever the auction house is open, also for items put in the Sell tab by hand
do
    local g = CreateFrame("Frame")
    pcall(g.RegisterEvent, g, "AUCTION_HOUSE_SHOW")
    pcall(g.RegisterEvent, g, "AUCTION_HOUSE_CLOSED")
    g:SetScript("OnEvent", function(_, e)
        if e == "AUCTION_HOUSE_SHOW" then M:GuardStart()
        elseif guard then guard:Hide(); M.sellWant = nil end
    end)
end
