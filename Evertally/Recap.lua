-- Session recap: what your last time playing came to. While you play, Evertally keeps a small running tally for this
-- character (time, gold made and spent, experience, levels, best auction sale, fish, gathers). The next time you log in
-- to that character, a card shows how the last session went. /et recap shows the session so far.
local ADDON, ns = ...
local R = {}
ns.Recap = R
local floor, max = math.floor, math.max

local function now() return (GetServerTime and GetServerTime()) or time() end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function int(n) return (ns.Format and ns.Format.Num and ns.Format.Num(n)) or tostring(n) end
local function key() return ((UnitName and UnitName("player")) or "?") .. "-" .. ((GetRealmName and GetRealmName()) or "") end
local function D()
    ns.db.recap = ns.db.recap or {}
    local r = ns.db.recap[key()] or {}
    ns.db.recap[key()] = r
    return r
end
local function fishTotal() local F = ns.Fishing; local f = F and F.Data and F:Data(); return f and f.total and f.total.catches or 0 end
local function gatherTotal()
    local G = ns.Gather
    if not (G and G.Data) then return 0 end
    local n = 0
    for _, k in ipairs({ "mining", "herb", "skin" }) do local ok, d = pcall(G.Data, G, k); if ok and d then n = n + (d.nodes or 0) end end
    return n
end

-- the running tally for this session
local cur
local function start()
    local okM, m = pcall(GetMoney)
    cur = { t0 = now(), t1 = now(), money0 = okM and m or 0, earned = 0, spent = 0, xp = 0, levels = 0,
        level0 = UnitLevel and UnitLevel("player"), fish0 = fishTotal(), gather0 = gatherTotal(), fish = 0, gather = 0 }
    D().cur = cur
end

local lastMoney, lastXP, lastMax
-- add to this session's tally (time, gold, XP, fish, gathering)
local function update(event)
    if not cur then return end
    cur.t1 = now()
    local okM, m = pcall(GetMoney)
    if okM and type(m) == "number" then
        if lastMoney then
            local d = m - lastMoney
            if d > 0 then cur.earned = cur.earned + d elseif d < 0 then cur.spent = cur.spent - d end
        end
        lastMoney = m
    end
    local xp, mx = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
    if type(xp) == "number" and not (_G.issecretvalue and issecretvalue(xp)) then
        if lastXP then
            if event == "PLAYER_LEVEL_UP" or xp < lastXP then cur.xp = cur.xp + max(0, (lastMax or 0) - lastXP) + xp
            else cur.xp = cur.xp + (xp - lastXP) end
        end
        lastXP, lastMax = xp, mx
    end
    if event == "PLAYER_LEVEL_UP" then cur.levels = cur.levels + 1 end
    cur.fish = max(0, fishTotal() - (cur.fish0 or 0))
    cur.gather = max(0, gatherTotal() - (cur.gather0 or 0))
    -- best auction sale since the session began (sales are read from auction mail)
    local A = ns.Auction
    local s = A and A.Store and select(2, pcall(A.Store, A))
    if type(s) == "table" and s.sales then
        for i = #s.sales, 1, -1 do
            local e = s.sales[i]
            if (e.t or 0) < cur.t0 then break end
            if e.kind == "ah" and (e.net or 0) > ((cur.best and cur.best.net) or 0) then cur.best = { name = e.name, n = e.n, net = e.net } end
        end
    end
end

-- lines describing a session
function R:Lines(s)
    local L = {}
    local mins = floor(((s.t1 or s.t0) - s.t0) / 60)
    local net = (s.earned or 0) - (s.spent or 0)
    L[#L + 1] = { "Played", mins >= 60 and ("%dh %02dm"):format(floor(mins / 60), mins % 60) or (mins .. " min") }
    L[#L + 1] = { "Gold", (net >= 0 and "|cff73d98c+" or "|cffe0705a-") .. money(math.abs(net)) .. "|r  |cff8a8a94(made " .. money(s.earned or 0) .. ", spent " .. money(s.spent or 0) .. ")|r" }
    if (s.xp or 0) > 0 then L[#L + 1] = { "Experience", int(s.xp) .. ((s.levels or 0) > 0 and ("  |cffffd24a+" .. s.levels .. " level" .. (s.levels == 1 and "" or "s") .. "|r") or "") } end
    if s.best then L[#L + 1] = { "Best sale", ("%s%s  %s"):format(s.best.name or "?", (s.best.n or 1) > 1 and (" x" .. s.best.n) or "", money(s.best.net)) } end
    if (s.fish or 0) > 0 then L[#L + 1] = { "Fish caught", int(s.fish) } end
    if (s.gather or 0) > 0 then L[#L + 1] = { "Gathered", int(s.gather) .. " times" } end
    return L
end

-- the card
local card
function R:Show(s, title)
    if not s then return end
    if not card then
        card = CreateFrame("Frame", "EvertallyRecap", UIParent)
        card:SetSize(320, 60)
        card:SetPoint("TOP", UIParent, "TOP", 0, -140)
        card:SetFrameStrata("DIALOG")
        if ns.Art and ns.Art.Panel then ns.Art.Panel(card) else
            local bg = card:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(card); bg:SetColorTexture(0.05, 0.05, 0.07, 0.94)
        end
        card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
        card.rows = {}
        local x = CreateFrame("Button", nil, card, "UIPanelCloseButton")
        x:SetPoint("TOPRIGHT", card, "TOPRIGHT", -2, -2)
        x:SetScript("OnClick", function() card:Hide() end)
        card:EnableMouse(true)
        card:SetScript("OnMouseUp", function() card:Hide() end)
        if ns.EscClose then pcall(ns.EscClose, "EvertallyRecap") end
    end
    card.title:SetText(title or "Last time you played")
    local L = self:Lines(s)
    for i, l in ipairs(L) do
        local r = card.rows[i]
        if not r then
            r = { k = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), v = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight") }
            r.k:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -38 - (i - 1) * 20); r.k:SetTextColor(0.56, 0.58, 0.64)
            r.v:SetPoint("TOPLEFT", card, "TOPLEFT", 104, -37 - (i - 1) * 20); r.v:SetWidth(200); r.v:SetJustifyH("LEFT"); r.v:SetWordWrap(false)
            card.rows[i] = r
        end
        r.k:SetText(l[1]); r.v:SetText(l[2]); r.k:Show(); r.v:Show()
    end
    for i = #L + 1, #card.rows do card.rows[i].k:Hide(); card.rows[i].v:Hide() end
    card:SetHeight(48 + #L * 20)
    card:Show()
    -- goes away by itself after a while (click it or press Esc to close sooner)
    card.until_ = GetTime() + 25
    card:SetScript("OnUpdate", function(self) if GetTime() > (self.until_ or 0) then self:Hide(); self:SetScript("OnUpdate", nil) end end)
end

function R:ShowNow() update(); self:Show(cur, "This session so far") end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT", "MAIL_INBOX_UPDATE", "LOOT_CLOSED" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, isLogin, isReload)
    if e == "PLAYER_ENTERING_WORLD" then
        if not (isLogin or isReload) then return end          -- a loading screen inside the same session
        local d = D()
        local prev = d.cur
        if isReload and prev and prev.t0 then
            cur = prev                                        -- /reload: the same session carries on
        else
            -- the session before this login, if it was a real one (5 minutes or more), becomes "last time"
            if prev and prev.t0 and ((prev.t1 or prev.t0) - prev.t0) >= 300 then d.last = prev end
            start()
        end
        local okM, m = pcall(GetMoney); lastMoney = okM and m or nil
        lastXP, lastMax = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
        if d.last and not d.last.shown and ns.db.recapOff ~= true then
            d.last.shown = true
            C_Timer.After(8, function() pcall(R.Show, R, d.last) end)
        end
    else
        pcall(update, e)
    end
end)
