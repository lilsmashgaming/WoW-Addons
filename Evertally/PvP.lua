-- PvP overview: rank, Rank Points, Honor, kills (lifetime / today / yesterday), season and a 14 day kill chart.
-- Everything shown is read from this client:
--   GetPVPLifetimeStats / GetPVPSessionStats / GetPVPYesterdayStats   kills (verified on 1.60.1)
--   currency 1792 Honor and 3468 Rank Points                          C_CurrencyInfo
--   GetCurrentArenaSeason                                             season number
--   the native PVPRankFrame (Character window, PvP tab)               rank name, points toward the next rank, weekly cap, next reward
-- The rank name and cap exist only as text in that frame, so Evertally reads the text and remembers it; nothing is guessed.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local P = {}
ns.PvP = P
local floor, max, min = math.floor, math.max, math.min

local ACCENT = { 0.91, 0.70, 0.31 }
local HONOR_ID, RANK_ID = 1792, 3468

-- Blizzard's published rank rewards (news post "How PvP Progression in World of Warcraft: Forever Works", Oct 2026)
local REWARDS = {
    "Tabard", "PvP Trinket", "Cloaks", "Necklace", "Combat Potions", "Tabard", "Battle Standard",
    "Epic Bracers / Belt upgrade token", "Epic Boots upgrade token", "Epic Gloves upgrade token", "Mounts",
    "Epic Legs / Shoulders upgrade token", "Epic Chest / Helm upgrade token", "Epic Weapons",
}
P.REWARDS = REWARDS

local function int(n) return (ns.Format and ns.Format.Int and ns.Format.Int(n)) or tostring(n) end
local function num(s) return tonumber((tostring(s or ""):gsub("[,%s]", ""))) end
local function strip(t) return (tostring(t or ""):gsub("\194\160", " "):gsub("\n", " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function store()
    if not ns.db then return {} end
    ns.db.pvp = ns.db.pvp or { days = {}, last = {} }
    ns.db.pvp.days = ns.db.pvp.days or {}
    ns.db.pvp.last = ns.db.pvp.last or {}
    return ns.db.pvp
end
local function today() return date("%Y-%m-%d", time()) end

---------------------------------------------------------------------
-- reading
---------------------------------------------------------------------
local function currency(id)
    local CI = _G.C_CurrencyInfo
    if not (CI and CI.GetCurrencyInfo) then return nil end
    local ok, info = pcall(CI.GetCurrencyInfo, id)
    if ok and type(info) == "table" then return info end
end

-- every piece of text in the native rank window
local function frameTexts()
    local root = _G.PVPRankFrame
    if not root then return nil end
    local out, seen = {}, {}
    local function walk(fr, depth)
        if depth > 6 or seen[fr] then return end
        seen[fr] = true
        if fr.GetRegions then
            for _, r in ipairs({ fr:GetRegions() }) do
                if r.GetText then
                    local t = strip(r:GetText())
                    if t ~= "" then out[#out + 1] = t end
                end
            end
        end
        if fr.GetChildren then for _, c in ipairs({ fr:GetChildren() }) do walk(c, depth + 1) end end
    end
    pcall(walk, root, 0)
    return out
end

function P.Texts() return frameTexts() or {} end

local function parseTexts(texts, into)
    local found = false
    for _, t in ipairs(texts or {}) do
        local s = t:match("^Season (%d+)$")
        if s then into.season = tonumber(s); found = true end
        local n = t:match("Next Rewards at Rank (%d+)")
        if n then into.nextRank = tonumber(n); found = true end
        local e = t:match("^Season ends in:%s*(.+)$")
        if e and not e:match("^0 ") then into.endsIn = e; found = true end
        if not into.rankName and not t:match("^Season") and not t:match("Rank Points") and not t:match("^Cap ") and not t:match("^Next ")
            and not t:match("^Each week") and not t:match("^Rewards ") and not t:match("^[%d%s/,]+$") and not t:match("^Faction") and #t < 24 then
            into.rankName = t; found = true
        end
    end
    local all = table.concat(texts or {}, " ")
    local a, b = all:match("Rank Points:?%s*([%d,]+)%s*/%s*([%d,]+)")
    if a then into.rankPts, into.rankMax = num(a), num(b); found = true end
    local c = all:match("Cap increase this week:?%s*([%d,]+)")
    if c then into.capInc = num(c); found = true end
    local m, r = all:match("maximum of ([%d,]+)%s*for Rank (%d+)")
    if m then into.capMax, into.topRank = num(m), tonumber(r); found = true end
    return found
end

-- one complete reading: live numbers plus the last-known window text
function P:Read()
    local r = {}
    local st = store()
    if GetPVPLifetimeStats then local hk, dk = GetPVPLifetimeStats(); r.life, r.dk = tonumber(hk), tonumber(dk) end
    if GetPVPSessionStats then r.today = tonumber((GetPVPSessionStats())) end
    if GetPVPYesterdayStats then r.yday = tonumber((GetPVPYesterdayStats())) end
    local h = currency(HONOR_ID)
    if h then r.honor, r.honorMax = h.quantity, h.maxQuantity end
    local rp = currency(RANK_ID)
    if rp then r.rpTotal, r.rpWeek = rp.quantity, rp.quantityEarnedThisWeek end
    if GetCurrentArenaSeason then local ok, s = pcall(GetCurrentArenaSeason); if ok then r.season = tonumber(s) end end
    r.faction = UnitFactionGroup and UnitFactionGroup("player") or nil
    -- the native window: fresh when it has text, otherwise what we saw last time
    local fresh = {}
    local got = parseTexts(frameTexts(), fresh) and fresh.rankName
    if not got and not P.triedInit then
        -- the game fills its PvP tab only when it is first shown: run its own show handler once, quietly
        P.triedInit = true
        local fr = _G.PVPRankFrame
        local h = fr and fr.GetScript and fr:GetScript("OnShow")
        if h then pcall(h, fr) end
        fresh = {}
        got = parseTexts(frameTexts(), fresh) and fresh.rankName
    end
    if got then
        for k, v in pairs(st.last or {}) do if fresh[k] == nil then fresh[k] = v end end   -- keep details a partial read lacks
        st.last = fresh
        st.lastSeen = time()
        r.seen = "now"
    else
        fresh = st.last or {}
        r.seen = st.lastSeen and "earlier" or nil
    end
    for k, v in pairs(fresh) do if r[k] == nil then r[k] = v end end
    if fresh.season and not r.season then r.season = fresh.season end
    r.rank = r.nextRank and max(0, r.nextRank - 1) or nil
    -- remember the day's kill total so the chart can show kills per day
    if r.life then st.days[today()] = r.life; self:Prune() end
    return r
end

function P:Prune()
    local st = store()
    local keys = {}
    for k in pairs(st.days) do keys[#keys + 1] = k end
    if #keys <= 40 then return end
    table.sort(keys)
    for i = 1, #keys - 40 do st.days[keys[i]] = nil end
end

-- kills per day for the last n days, oldest first: { {label, kills or nil, date}, ... }
function P:Series(n, r)
    local st = store()
    local out = {}
    local now = time()
    for i = n - 1, 0, -1 do
        local t = now - i * 86400
        local d = date("%Y-%m-%d", t)
        local prev = date("%Y-%m-%d", t - 86400)
        local k
        if d == today() and r and r.today then k = r.today
        elseif st.days[d] and st.days[prev] then k = max(0, st.days[d] - st.days[prev])
        elseif d == date("%Y-%m-%d", now - 86400) and r and r.yday then k = r.yday end
        out[#out + 1] = { date("%d", t), k, d }
    end
    return out
end

---------------------------------------------------------------------
-- events: keep the day totals current while you play
---------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_PVP_KILLS_CHANGED", "CHAT_MSG_COMBAT_HONOR_GAIN", "CURRENCY_DISPLAY_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e)
    if not ns.db then return end
    if e == "PLAYER_ENTERING_WORLD" and _G.PVPRankFrame and _G.PVPRankFrame.HookScript and not P.hooked then
        P.hooked = true
        pcall(_G.PVPRankFrame.HookScript, _G.PVPRankFrame, "OnShow", function()
            if C_Timer and C_Timer.After then C_Timer.After(0.3, function() P:Read(); if ns.Hub and ns.Hub.current == "pvp" then ns.Hub:RefreshPage() end end) end
        end)
    end
    P:Read()
end)

---------------------------------------------------------------------
-- the hub page
---------------------------------------------------------------------
local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

local function bigFont(fs, size)
    local f, _, fl = fs:GetFont()
    if f then fs:SetFont(f, size, fl) end
end

local function tip(f, title, text) if ns.Widgets and ns.Widgets.Tip then ns.Widgets.Tip(f, title, text) end end

-- a horizontal bar: frame with .set(frac)
local function bar(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    solid(f, "BACKGROUND", 0.42, 0.33, 0.16, 1):SetAllPoints(f)
    local back = solid(f, "BORDER", 0.03, 0.03, 0.03, 1)
    back:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.fill = solid(f, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    f.fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); f.fill:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    f.fill:SetWidth(1)
    f.shine = solid(f, "OVERLAY", 1, 1, 1, 0.12)
    f.shine:SetPoint("TOPLEFT", f.fill, "TOPLEFT", 0, 0); f.shine:SetPoint("TOPRIGHT", f.fill, "TOPRIGHT", 0, 0); f.shine:SetHeight(math.max(1, floor(h / 3)))
    f.txt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.txt:SetPoint("CENTER", f, "CENTER", 0, 0)
    function f.set(frac, text)
        frac = max(0, min(1, frac or 0))
        f.fill:SetWidth(max(1, (w - 2) * frac))
        f.fill:SetShown(frac > 0)
        f.shine:SetShown(frac > 0)
        f.txt:SetText(text or "")
    end
    return f
end

local FACTION_ICON = { Horde = "Interface\\Icons\\Achievement_PVP_H_01", Alliance = "Interface\\Icons\\Achievement_PVP_A_01" }

local function tile(parent, x, y, w, h, caption, helpTitle, helpText)
    local H = ns.Hub
    local c = H.Card(parent, w, h)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    c.cap = H.Text(c, caption, "GameFontNormalSmall", 14, -9, w - 20, ACCENT)
    c.val = H.Text(c, "-", "GameFontHighlightLarge", 14, -26, w - 20)
    bigFont(c.val, 24)
    c.sub = H.Text(c, "", "GameFontHighlightSmall", 14, -h + 20, w - 20, { 0.7, 0.7, 0.75 })
    c:EnableMouse(true)
    tip(c, helpTitle, helpText)
    return c
end

function P:Build(body)
    local H = ns.Hub
    local ui = {}
    body.ui = ui
    local FW = 778

    -- banner ---------------------------------------------------------
    local ban = H.Card(body, FW, 138)
    ban:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ui.ban = ban
    local crestEdge = solid(ban, "ARTWORK", 0.55, 0.45, 0.25, 1)
    crestEdge:SetSize(86, 86); crestEdge:SetPoint("TOPLEFT", ban, "TOPLEFT", 20, -26)
    local crestIn = solid(ban, "ARTWORK", 0, 0, 0, 1)
    crestIn:SetSize(82, 82); crestIn:SetPoint("CENTER", crestEdge, "CENTER", 0, 0)
    ui.crest = ban:CreateTexture(nil, "OVERLAY")
    ui.crest:SetSize(78, 78); ui.crest:SetPoint("CENTER", crestEdge, "CENTER", 0, 0)
    ui.badge = ban:CreateTexture(nil, "OVERLAY", nil, 2)
    ui.badge:SetSize(28, 28); ui.badge:SetPoint("BOTTOM", crestEdge, "BOTTOM", 0, -12)
    ui.badge:SetColorTexture(0.12, 0.09, 0.04, 1)
    ui.badgeTxt = ban:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ui.badgeTxt:SetPoint("CENTER", ui.badge, "CENTER", 0, 0)

    ui.season = H.Text(ban, "Season", "GameFontNormal", 128, -14, 400, ACCENT)
    ui.rankName = H.Text(ban, "Rank", "GameFontHighlightLarge", 128, -32, 420)
    bigFont(ui.rankName, 26)
    ui.rankSub = H.Text(ban, "", "GameFontHighlightSmall", 128, -62, 440, { 0.7, 0.7, 0.75 })
    ui.rpBar = bar(ban, 460, 18)
    ui.rpBar:SetPoint("TOPLEFT", ban, "TOPLEFT", 128, -82)
    tip(ui.rpBar, "Rank Points", "Your progress, as shown in the game's own PvP tab. Rank Points come from battlegrounds and PvP quests, and they are limited by a weekly cap.")
    ui.rpBar:EnableMouse(true)
    ui.rpCap = H.Text(ban, "", "GameFontHighlightSmall", 128, -106, 600, { 0.7, 0.7, 0.75 })

    -- next reward box (right side of the banner)
    local nr = CreateFrame("Frame", nil, ban)
    nr:SetSize(150, 80); nr:SetPoint("TOPRIGHT", ban, "TOPRIGHT", -14, -14)
    solid(nr, "BACKGROUND", 0.42, 0.33, 0.16, 0.9):SetAllPoints(nr)
    local nrf = solid(nr, "BORDER", 0.09, 0.08, 0.07, 1)
    nrf:SetPoint("TOPLEFT", nr, "TOPLEFT", 1, -1); nrf:SetPoint("BOTTOMRIGHT", nr, "BOTTOMRIGHT", -1, 1)
    H.Text(nr, "Next reward", "GameFontNormalSmall", 10, -8, 130, ACCENT)
    ui.nrRank = H.Text(nr, "", "GameFontHighlight", 10, -26, 132)
    ui.nrName = H.Text(nr, "", "GameFontHighlightSmall", 10, -46, 132, { 0.85, 0.85, 0.9 })
    ui.nrName:SetHeight(30)
    nr:EnableMouse(true)
    tip(nr, "Next reward", "The next rank that unlocks something, and what it is. Rewards are bought at the Hall of Legends with Honor.")

    ui.open = ns.Widgets.Button(ban, "Open PvP tab", 150, function()
        -- the game's own toggle, the same one the keybinding uses; it opens the tab when closed and closes it when open
        local fr = _G.PVPRankFrame
        local shown = fr and fr.IsVisible and fr:IsVisible()
        local ok = false
        if ToggleCharacter then ok = pcall(ToggleCharacter, "PVPRankFrame", not shown) end
        if not ok then
            if shown then pcall(HideUIPanel, CharacterFrame)
            else pcall(function() ShowUIPanel(CharacterFrame); CharacterFrame_ShowSubFrame("PVPRankFrame") end) end
        end
        if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if ns.Hub then ns.Hub:RefreshPage() end end) end
    end)
    ui.open:SetPoint("BOTTOMRIGHT", ban, "BOTTOMRIGHT", -14, 10)
    ui.open:SetTip("Open the game's PvP tab", "Opens the PvP tab of the Character window. Evertally reads your rank, cap and next reward from it and remembers them.")

    -- tiles ----------------------------------------------------------
    local tw = floor((FW - 24) / 4)
    ui.t1 = tile(body, 4, -148, tw, 82, "Lifetime kills", "Lifetime honorable kills", "Every honorable kill you have made, ever. This is the game's own counter.")
    ui.t2 = tile(body, 4 + (tw + 8), -148, tw, 82, "Kills today", "Kills today", "Honorable kills since the daily reset, from the game's own counter.")
    ui.t3 = tile(body, 4 + (tw + 8) * 2, -148, tw, 82, "Kills yesterday", "Kills yesterday", "Honorable kills yesterday, from the game's own counter.")
    ui.t4 = tile(body, 4 + (tw + 8) * 3, -148, tw, 82, "Honor", "Honor", "Honor buys PvP gear. The game limits how much you can hold; this shows how full you are.")
    ui.honorBar = bar(ui.t4, tw - 28, 8)
    ui.honorBar:SetPoint("BOTTOMLEFT", ui.t4, "BOTTOMLEFT", 14, 10)

    -- season card ----------------------------------------------------
    local sc = H.Card(body, 384, 150)
    sc:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -240)
    ui.sc = sc
    H.Text(sc, "This season", "GameFontNormal", 14, -9, 300, ACCENT)
    ui.sLines = {}
    for i = 1, 6 do
        local l = H.Text(sc, "", "GameFontHighlightSmall", 14, -28 - (i - 1) * 19, 360)
        ui.sLines[i] = l
    end
    sc:EnableMouse(true)
    tip(sc, "This season", "Season, rank and Rank Point numbers. The rank name, cap and next reward are read from the game's own PvP tab (open it once with C so Evertally can see it).")

    -- kills chart ----------------------------------------------------
    local cc = H.Card(body, 386, 150)
    cc:SetPoint("TOPLEFT", body, "TOPLEFT", 396, -240)
    ui.cc = cc
    H.Text(cc, "Kills per day", "GameFontNormal", 14, -9, 200, ACCENT)
    ui.chartNote = H.Text(cc, "", "GameFontHighlightSmall", 150, -10, 226, { 0.6, 0.6, 0.66 })
    ui.chartNote:SetJustifyH("RIGHT")
    ui.bars, ui.barLbl = {}, {}
    local bw = 22
    for i = 1, 14 do
        local b = CreateFrame("Frame", nil, cc)
        b:SetSize(bw, 96)
        b:SetPoint("BOTTOMLEFT", cc, "BOTTOMLEFT", 14 + (i - 1) * 26.5, 26)
        b.fill = solid(b, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 0.95)
        b.fill:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0); b.fill:SetHeight(1)
        b.base = solid(b, "BACKGROUND", 1, 1, 1, 0.05); b.base:SetAllPoints(b)
        b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.num:SetPoint("BOTTOM", b.fill, "TOP", 0, 1)
        b:EnableMouse(true)
        ui.bars[i] = b
        local l = cc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOP", b, "BOTTOM", 0, -3)
        l:SetTextColor(0.7, 0.7, 0.75)
        ui.barLbl[i] = l
    end

    -- rank ladder ----------------------------------------------------
    local lad = H.Card(body, FW, 134)
    lad:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -400)
    ui.lad = lad
    H.Text(lad, "Rank ladder", "GameFontNormal", 14, -9, 200, ACCENT)
    ui.ladNote = H.Text(lad, "", "GameFontHighlightSmall", 14, -108, FW - 28, { 0.7, 0.7, 0.75 })
    ui.cells = {}
    local cw = floor((FW - 28 - 13 * 4) / 14)
    for i = 1, 14 do
        local c = CreateFrame("Frame", nil, lad)
        c:SetSize(cw, 60)
        c:SetPoint("TOPLEFT", lad, "TOPLEFT", 14 + (i - 1) * (cw + 4), -34)
        c.edge = solid(c, "BACKGROUND", 0.42, 0.33, 0.16, 0.9); c.edge:SetAllPoints(c)
        c.fill = solid(c, "BORDER", 0.09, 0.08, 0.07, 1)
        c.fill:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.fill:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
        c.glow = solid(c, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
        c.glow:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1); c.glow:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1); c.glow:Hide()
        c.n = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        c.n:SetPoint("CENTER", c, "CENTER", 0, 6); c.n:SetText(i)
        c.s = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        c.s:SetPoint("BOTTOM", c, "BOTTOM", 0, 6)
        c:EnableMouse(true)
        tip(c, "Rank " .. i, "Reward: " .. (REWARDS[i] or "?") .. ". Bought at the Hall of Legends with Honor once you reach this rank.")
        ui.cells[i] = c
    end
end

local function ago(t)
    if not t then return "" end
    local d = max(0, time() - t)
    if d < 90 then return "just now" end
    if d < 5400 then return floor(d / 60 + 0.5) .. " min ago" end
    if d < 172800 then return floor(d / 3600 + 0.5) .. " h ago" end
    return floor(d / 86400 + 0.5) .. " days ago"
end

function P:Paint(body)
    local ui = body.ui
    if not ui then return end
    local r = self:Read()
    -- banner
    local fi = FACTION_ICON[r.faction or ""]
    if fi then ui.crest:SetTexture(fi); ui.crest:SetTexCoord(0.07, 0.93, 0.07, 0.93) else ui.crest:SetTexture(nil) end
    ui.badgeTxt:SetText(r.rank or "?")
    ui.season:SetText(r.season and ("Season " .. r.season) or "PvP season")
    ui.rankName:SetText(r.rankName or "Rank unknown")
    local fac = r.faction and (r.faction .. "  |  ") or ""
    if r.rankName then
        ui.rankSub:SetText(fac .. "Rank " .. (r.rank or "?") .. (r.topRank and (" of " .. r.topRank) or ""))
    else
        ui.rankSub:SetText("Open the PvP tab once (press C, then the PvP tab) so Evertally can read your rank.")
    end
    if r.rankMax and r.rankMax > 0 then
        ui.rpBar.set((r.rankPts or 0) / r.rankMax, ("%s / %s Rank Points"):format(int(r.rankPts or 0), int(r.rankMax)))
    else
        ui.rpBar.set(0, (r.rpTotal and (int(r.rpTotal) .. " Rank Points")) or "Rank Points: not read yet")
    end
    local capTxt = {}
    if r.capInc then capTxt[#capTxt + 1] = "The weekly cap grows by " .. int(r.capInc) .. " this week" end
    if r.capMax then capTxt[#capTxt + 1] = "up to " .. int(r.capMax) .. (r.topRank and (" for Rank " .. r.topRank) or "") end
    ui.rpCap:SetText(#capTxt > 0 and (table.concat(capTxt, ", ") .. ".") or "")
    if r.nextRank then
        ui.nrRank:SetText("Rank " .. r.nextRank)
        ui.nrName:SetText(REWARDS[r.nextRank] or "")
    else
        ui.nrRank:SetText("-"); ui.nrName:SetText("Read from the PvP tab")
    end
    -- tiles
    ui.t1.val:SetText(r.life and int(r.life) or "-")
    ui.t1.sub:SetText(r.dk and r.dk > 0 and (int(r.dk) .. " dishonorable") or "honorable kills")
    ui.t2.val:SetText(r.today and int(r.today) or "-")
    ui.t2.sub:SetText("since the daily reset")
    ui.t3.val:SetText(r.yday and int(r.yday) or "-")
    ui.t3.sub:SetText("yesterday")
    ui.t4.val:SetText(r.honor and int(r.honor) or "-")
    ui.t4.sub:SetText("")
    if r.honor and r.honorMax and r.honorMax > 0 then ui.honorBar.set(r.honor / r.honorMax, int(r.honor) .. " / " .. int(r.honorMax)) else ui.honorBar.set(0, "") end
    -- season lines
    local L = ui.sLines
    L[1]:SetText("|cffe8b34fSeason|r   " .. (r.season and ("Season " .. r.season) or "unknown"))
    L[2]:SetText("|cffe8b34fSeason ends|r   " .. (r.endsIn or "not shown by the game yet"))
    L[3]:SetText("|cffe8b34fRank|r   " .. (r.rankName and (r.rankName .. (r.rank and (" (Rank " .. r.rank .. ")") or "")) or "unknown"))
    L[4]:SetText("|cffe8b34fRank Points|r   " .. (r.rpTotal and int(r.rpTotal) or "-") .. ((r.rpWeek and r.rpWeek > 0) and ("   (" .. int(r.rpWeek) .. " earned this week)") or ""))
    L[5]:SetText("|cffe8b34fCap increase this week|r   " .. (r.capInc and int(r.capInc) or "-"))
    L[6]:SetText("|cff9a9aa5" .. (r.seen == "now" and "Rank details read just now." or (r.seen and ("Rank details last read " .. ago(ns.db and ns.db.pvp and ns.db.pvp.lastSeen) .. ".") or "Open the PvP tab once to read your rank details.")) .. "|r")
    -- chart
    local series = self:Series(14, r)
    local top = 1
    for _, p in ipairs(series) do if p[2] and p[2] > top then top = p[2] end end
    local known = 0
    for i, p in ipairs(series) do
        local b = ui.bars[i]
        local v = p[2]
        if v then known = known + 1 end
        b.fill:SetHeight(max(1, ((v or 0) / top) * 90))
        b.fill:SetAlpha(v and 0.95 or 0.2)
        b.num:SetText(v and v > 0 and v or "")
        ui.barLbl[i]:SetText(p[1])
        tip(b, p[3], v and (v .. " honorable kill" .. (v == 1 and "" or "s")) or "No data for this day. Evertally records kills only on days you play with it loaded.")
    end
    ui.chartNote:SetText(known <= 2 and "fills in as you play" or "last 14 days")
    -- ladder
    local cur = r.rank
    for i, c in ipairs(ui.cells) do
        local reached = cur and i <= cur
        local isNext = cur and i == cur + 1
        c.glow:SetShown(reached and true or false)
        c.edge:SetColorTexture(isNext and 1 or 0.42, isNext and 0.85 or 0.33, isNext and 0.4 or 0.16, 0.95)
        c.n:SetTextColor(reached and 1 or 0.6, reached and 0.9 or 0.6, reached and 0.6 or 0.6)
        c.s:SetText(reached and "|cff7ad98cdone|r" or (isNext and "|cffe8b34fnext|r" or ""))
    end
    local note
    if cur then note = (cur >= 14) and "Top rank reached." or ("Next: Rank " .. (cur + 1) .. " - " .. (REWARDS[cur + 1] or ""))
    else note = "Your rank shows here once Evertally has read the PvP tab." end
    ui.ladNote:SetText(note)
end

function P.Page()
    return {
        id = "pvp", title = "PvP", icon = "rail:pvp", sub = "Rank, Honor, kills and the season at a glance.",
        help = "Everything here comes from the game: kills from its own counters, Honor and Rank Points from your currencies, and rank, weekly cap and next reward from the PvP tab of the Character window. Evertally only reads; it never queues, targets or acts for you. The chart fills in over the days you play.",
        build = function(body) P:Build(body) end,
        refresh = function(body) P:Paint(body) end,
        onShow = function(body) P:Paint(body) end,
    }
end

---------------------------------------------------------------------
-- Statistics page (kept in this file so a /reload picks it up without a client restart)
---------------------------------------------------------------------
do
-- Statistics page: the game's own Statistics sheet (Character window) as cards in the hub.
-- Read-only. Everything comes from this client's achievement-statistics API (verified on 1.60.1):
--   GetStatisticsCategoryList()      every category id
--   GetCategoryInfo(id)              name, parent id (-1 = top level)
--   GetCategoryNumAchievements(id)   number of entries
--   GetAchievementInfo(id, index)    the entry's id and name
--   GetStatistic(entryId)            the value, as the game's own text
local ADDON, ns = ...
local S = {}
ns.Stats = S

local ACCENT = { 0.55, 0.78, 0.55 }
local FW, COLW, ROWH = 778, 382, 15
local floor, max, min = math.floor, math.max, math.min

local function safeStr(v)
    if type(v) ~= "string" and type(v) ~= "number" then return nil end
    if _G.issecretvalue and _G.issecretvalue(v) then return nil end
    return tostring(v)
end

---------------------------------------------------------------------
-- reading
---------------------------------------------------------------------
local function isZero(v) return v == nil or v == "--" or v == "0" or v == "" end

-- returns { tops = { {id,name,own={entries},subs={ {id,name,entries} }} }, find = function }
function S:Read()
    if not (_G.GetStatisticsCategoryList and _G.GetCategoryInfo and _G.GetCategoryNumAchievements and _G.GetAchievementInfo) then return nil end
    local okL, list = pcall(_G.GetStatisticsCategoryList)
    if not okL or type(list) ~= "table" then return nil end
    local cats, order = {}, {}
    for _, id in ipairs(list) do
        local ok, name, parent = pcall(_G.GetCategoryInfo, id)
        name = ok and safeStr(name) or nil
        if name then
            cats[id] = { id = id, name = name, parent = tonumber(parent) or -1, entries = {}, subs = {} }
            order[#order + 1] = id
        end
    end
    local function entries(id)
        local out = {}
        local okN, n = pcall(_G.GetCategoryNumAchievements, id)
        n = okN and tonumber(n) or 0
        for i = 1, n do
            local r = { pcall(_G.GetAchievementInfo, id, i) }
            if r[1] then
                local eid, nm = r[2], r[3]
                if type(eid) ~= "number" then eid, nm = nil, nil end
                if eid and type(nm) == "string" then
                    local okV, val = pcall(_G.GetStatistic, eid)
                    val = okV and safeStr(val) or "--"
                    out[#out + 1] = { id = eid, name = nm, value = val }
                end
            end
        end
        return out
    end
    for _, id in ipairs(order) do cats[id].entries = entries(id) end
    local tops = {}
    for _, id in ipairs(order) do
        local c = cats[id]
        local p = cats[c.parent]
        if p then p.subs[#p.subs + 1] = c else tops[#tops + 1] = c end
    end
    local function byName(a, b) return a.name < b.name end
    table.sort(tops, byName)
    for _, t in ipairs(tops) do table.sort(t.subs, byName) end
    local function find(pattern)
        local first
        for _, id in ipairs(order) do
            for _, e in ipairs(cats[id].entries) do
                if e.name:lower():find(pattern, 1, true) then
                    if not isZero(e.value) then return e end
                    first = first or e
                end
            end
        end
        return first
    end
    return { tops = tops, find = find }
end


---------------------------------------------------------------------
-- UI
---------------------------------------------------------------------
local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

local HIGHLIGHTS = {
    { "quests completed", "Quests completed", "Interface\\GossipFrame\\ActiveQuestIcon" },
    { "creatures killed", "Creatures killed", "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" },
    { "fish caught", "Fish caught", "Interface\\Icons\\Trade_Fishing" },
    { "total deaths", "Deaths", "Interface\\Icons\\INV_Misc_Bone_01" },
}

function S:Build(body)
    local H = ns.Hub
    local ui = { cards = {}, tabs = {} }
    body.ui = ui
    S.selected = S.selected or 1

    -- highlights banner
    local ban = H.Card(body, FW, 74)
    ban:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ban.bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    ui.tiles = {}
    local tw = (FW - 30) / #HIGHLIGHTS
    for i, h in ipairs(HIGHLIGHTS) do
        local t = CreateFrame("Frame", nil, ban)
        t:SetSize(tw - 6, 56)
        t:SetPoint("TOPLEFT", ban, "TOPLEFT", 14 + (i - 1) * tw, -9)
        t.icon = t:CreateTexture(nil, "ARTWORK")
        t.icon:SetSize(34, 34); t.icon:SetPoint("LEFT", t, "LEFT", 2, 0)
        t.icon:SetTexture(h[3]); t.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        t.val = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        t.val:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 8, 1); t.val:SetJustifyH("LEFT")
        t.lbl = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t.lbl:SetPoint("TOPLEFT", t.val, "BOTTOMLEFT", 0, -3); t.lbl:SetJustifyH("LEFT")
        t.lbl:SetTextColor(0.7, 0.7, 0.75); t.lbl:SetText(h[2])
        t.val:SetTextColor(ACCENT[1] + 0.3, ACCENT[2] + 0.15, ACCENT[3] + 0.3)
        ui.tiles[i] = t
    end

    -- tab strip
    ui.tabHost = CreateFrame("Frame", nil, body)
    ui.tabHost:SetSize(FW, 26)
    ui.tabHost:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -82)

    -- card area
    -- the cards live in a scrolling area (mouse wheel), so tall categories such as Wealth never run off the window
    local okS, area = pcall(CreateFrame, "ScrollFrame", nil, body)
    if not okS or not area then area = CreateFrame("Frame", nil, body) end
    ui.area = area
    area:SetSize(FW, 410)
    area:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -114)
    ui.content = CreateFrame("Frame", nil, area)
    ui.content:SetSize(FW, 410)
    if area.SetScrollChild then area:SetScrollChild(ui.content) end
    if area.EnableMouseWheel then
        area:EnableMouseWheel(true)
        area:SetScript("OnMouseWheel", function(self, delta)
            local cur = self:GetVerticalScroll() or 0
            local top = max(0, (ui.content:GetHeight() or 0) - 410)
            self:SetVerticalScroll(min(top, max(0, cur - delta * 45)))
        end)
    end

    ui.empty = H.Text(body, "", "GameFontHighlight", 20, -140, 700, { 0.8, 0.8, 0.8 })
end

local function makeTab(host, i, text, w, onClick)
    local b = CreateFrame("Button", nil, host)
    b:SetSize(w, 24)
    b:SetPoint("TOPLEFT", host, "TOPLEFT", (i - 1) * (w + 3), 0)
    b.edge = solid(b, "BACKGROUND", 0.42, 0.33, 0.16, 1); b.edge:SetAllPoints(b)
    b.fill = solid(b, "BORDER", 0.09, 0.08, 0.07, 1)
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.glow = solid(b, "ARTWORK", 1, 1, 1, 0); b.glow:SetAllPoints(b)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0); b.text:SetWidth(w - 6); b.text:SetText((text:gsub("Dungeons & Raids", "Raids"):gsub("Player vs. Player", "PvP")))
    function b:SetActive(on)
        self.fill:SetColorTexture(on and 0.17 or 0.09, on and 0.22 or 0.08, on and 0.14 or 0.07, 1)
        self.edge:SetColorTexture(on and ACCENT[1] or 0.42, on and ACCENT[2] or 0.33, on and ACCENT[3] or 0.16, 1)
    end
    b:SetScript("OnEnter", function(self) self.glow:SetColorTexture(1, 1, 1, 0.12) end)
    b:SetScript("OnLeave", function(self) self.glow:SetColorTexture(1, 1, 1, 0) end)
    b:SetScript("OnClick", function() onClick(i) end)
    return b
end

local function getCard(ui, i)
    local c = ui.cards[i]
    if c then return c end
    local H = ns.Hub
    c = H.Card(ui.content or ui.area, COLW, 60)
    c.bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    c.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.title:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -9); c.title:SetTextColor(ACCENT[1] + 0.25, ACCENT[2] + 0.12, ACCENT[3] + 0.25)
    c.count = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.count:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -10); c.count:SetTextColor(0.6, 0.6, 0.65)
    c.rows = {}
    ui.cards[i] = c
    return c
end

local function getRow(card, i)
    local r = card.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, card)
    r:SetHeight(ROWH)
    r.hl = solid(r, "BACKGROUND", 1, 1, 1, 0); r.hl:SetAllPoints(r)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r, "LEFT", 0, 0); r.name:SetJustifyH("LEFT")
    if r.name.SetWordWrap then r.name:SetWordWrap(false) end
    r.val = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.val:SetPoint("RIGHT", r, "RIGHT", 0, 0); r.val:SetJustifyH("RIGHT")
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        self.hl:SetColorTexture(1, 1, 1, 0.07)
        if self.full and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.full, 1, 0.82, 0.3, true)
            GameTooltip:AddLine(self.fullVal or "", 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
    card.rows[i] = r
    return r
end

-- fill one card; cols = 1 or 2 inner columns
local function fillCard(card, title, entries, cols, w)
    local n = #entries
    local per = math.ceil(n / cols)
    local rw = (w - 34 - (cols - 1) * 18) / cols
    card:SetWidth(w)
    card.title:SetText(title)
    card.count:SetText(n .. (n == 1 and " stat" or " stats"))
    for i = 1, max(n, #card.rows) do
        local e = entries[i]
        local r = getRow(card, i)
        if e then
            local col = floor((i - 1) / per)
            local row = (i - 1) % per
            r:SetWidth(rw)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", card, "TOPLEFT", 16 + col * (rw + 18), -30 - row * ROWH)
            r.name:SetWidth(rw * 0.62)
            r.name:SetText(e.name)
            local dim = isZero(e.value)
            r.name:SetTextColor(dim and 0.55 or 0.85, dim and 0.55 or 0.85, dim and 0.58 or 0.88)
            r.val:SetText(e.value)
            r.val:SetTextColor(dim and 0.5 or 1, dim and 0.5 or 0.93, dim and 0.52 or 0.6)
            r.full, r.fullVal = e.name, e.value
            r:Show()
        else
            r:Hide()
        end
    end
    card:SetHeight(30 + per * ROWH + 10)
    card:Show()
end

function S:Layout(body)
    local ui = body.ui
    if not (ui and self.data) then return end
    local top = self.data.tops[self.selected] or self.data.tops[1]
    for _, c in ipairs(ui.cards) do c:Hide() end
    if not top then return end
    local blocks = {}
    if #top.entries > 0 then blocks[#blocks + 1] = { top.name, top.entries } end
    for _, s in ipairs(top.subs) do
        if #s.entries > 0 then blocks[#blocks + 1] = { s.name, s.entries } end
    end
    local colY = { 0, 0 }
    local wide, idx = {}, 0
    for _, b in ipairs(blocks) do
        if #b[2] > 18 then wide[#wide + 1] = b
        else
            idx = idx + 1
            local c = getCard(ui, idx)
            fillCard(c, b[1], b[2], 1, COLW)
            local col = (colY[1] <= colY[2]) and 1 or 2
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", ui.content, "TOPLEFT", (col - 1) * (COLW + 14), -colY[col])
            colY[col] = colY[col] + c:GetHeight() + 8
        end
    end
    local y = max(colY[1], colY[2])
    for _, b in ipairs(wide) do
        idx = idx + 1
        local c = getCard(ui, idx)
        fillCard(c, b[1], b[2], 2, FW)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", ui.content, "TOPLEFT", 0, -y)
        y = y + c:GetHeight() + 8
    end
    ui.content:SetHeight(max(410, y + 4))
    if ui.area.SetVerticalScroll then ui.area:SetVerticalScroll(0) end
end

function S:Paint(body)
    local ui = body and body.ui
    if not ui then return end
    self.data = self:Read()
    if not self.data then
        ui.empty:SetText("This client does not list statistics, so there is nothing to show here.")
        return
    end
    ui.empty:SetText(#self.data.tops == 0 and "The game returned no statistics yet. Open the Character window once, then come back." or "")
    for i, h in ipairs(HIGHLIGHTS) do
        local e = self.data.find(h[1])
        ui.tiles[i].val:SetText(e and e.value or "-")
    end
    -- tabs (built once the categories are known)
    if #ui.tabs ~= #self.data.tops then
        for _, t in ipairs(ui.tabs) do t:Hide() end
        ui.tabs = {}
        local n = #self.data.tops
        local w = floor((FW - (n - 1) * 3) / max(n, 1))
        for i, t in ipairs(self.data.tops) do
            ui.tabs[i] = makeTab(ui.tabHost, i, t.name, w, function(k)
                S.selected = k
                S:Paint(body)
            end)
        end
    end
    if self.selected > #self.data.tops then self.selected = 1 end
    for i, t in ipairs(ui.tabs) do t:SetActive(i == self.selected) end
    self:Layout(body)
end

function S.Page()
    return {
        id = "stats", title = "Statistics", icon = "rail:stats", sub = "The game's Statistics sheet, as cards.",
        help = "These are the same numbers as the Statistics tab of your Character window (press C), laid out as cards. Evertally only reads them. Greyed rows are zero or not started yet. Hover a row to see its full name.",
        build = function(body) S:Build(body) end,
        refresh = function(body) S:Paint(body) end,
        onShow = function(body) S:Paint(body) end,
    }
end

end

---------------------------------------------------------------------
-- Tallies: tiered milestones built from the game's own Statistics, with points and a shareable card.
-- Everything is read from this client (the Statistics sheet) and nothing is sent anywhere by itself.
---------------------------------------------------------------------
do
local ADDON, ns = ...
local T = {}
ns.Tally = T
local floor, max, min = math.floor, math.max, math.min
local GOLDC = { 1, 0.82, 0.3 }
local PTS = { 10, 35, 85, 185, 385, 785 }                       -- total points after reaching tier 1..6
local TIERN = { "I", "II", "III", "IV", "V", "VI" }
local G = 10000
T.TITLES = { { 0, "Newcomer" }, { 100, "Wanderer" }, { 250, "Adventurer" }, { 500, "Veteran" }, { 900, "Champion" }, { 1500, "Legend" } }

-- id, name, stat (lower-case text to find), kind ("n" count or "m" money), tiers, icon, what
local IC = "Interface\\Icons\\"
T.LIST = {
    { "fish", "Line & Hook", { "fish caught" }, "n", { 25, 100, 250, 500, 1000, 2500 }, IC .. "Trade_Fishing", "fish caught" },
    { "quests", "Pathfinder", { "quests completed" }, "n", { 10, 50, 150, 300, 600, 1000 }, "Interface\\GossipFrame\\ActiveQuestIcon", "quests completed" },
    { "kills", "Slayer", { "creatures killed" }, "n", { 100, 500, 2000, 5000, 10000, 25000 }, IC .. "INV_Misc_Bone_HumanSkull_01", "creatures killed" },
    { "gold", "Treasury", { "total gold acquired" }, "m", { 10 * G, 50 * G, 100 * G, 500 * G, 1000 * G, 5000 * G }, IC .. "INV_Misc_Coin_01", "gold earned in all" },
    { "bounty", "Bounty Hunter", { "gold from quest rewards" }, "m", { 5 * G, 25 * G, 75 * G, 200 * G, 500 * G, 1500 * G }, IC .. "INV_Misc_Note_01", "gold from quest rewards" },
    { "vendor", "Merchant's Friend", { "gold from vendors" }, "m", { 5 * G, 25 * G, 75 * G, 200 * G, 500 * G, 1500 * G }, IC .. "INV_Misc_Bag_08", "gold from vendors" },
    { "auction", "Market Hand", { "auctions posted" }, "n", { 5, 25, 100, 250, 500, 1000 }, IC .. "INV_Misc_Coin_02", "auctions posted" },
    { "food", "Hearty Eater", { "food eaten" }, "n", { 10, 50, 200, 500, 1000, 2500 }, IC .. "INV_Misc_Food_15", "meals eaten" },
    { "drink", "Well Hydrated", { "beverages consumed" }, "n", { 10, 50, 200, 500, 1000, 2500 }, IC .. "INV_Misc_PocketWatch_01", "drinks taken" },
    { "potion", "Potion Belt", { "health potions consumed" }, "n", { 5, 25, 100, 250, 500, 1000 }, IC .. "Spell_Holy_SealOfSalvation", "health potions used" },
    { "mount", "Stablemaster", { "mounts owned" }, "n", { 1, 2, 4, 8, 15, 25 }, IC .. "Ability_Rogue_Sprint", "mounts owned" },
    { "camp", "Campfire Regular", { "times camped" }, "n", { 10, 50, 100, 250, 500, 1000 }, IC .. "INV_Misc_Map02", "times you logged out" },
    { "honor", "Honor Guard", { "lifetime honorable kills", "honorable kills" }, "n", { 10, 100, 500, 1000, 5000, 10000 }, IC .. "Ability_DualWield", "honorable kills" },
    { "deaths", "Ghost Walker", { "total deaths" }, "n", { 1, 10, 25, 50, 100, 250 }, IC .. "INV_Misc_Bone_01", "deaths (everyone has some)" },
}

local function int(n) return (ns.Format and ns.Format.Int and ns.Format.Int(n)) or tostring(floor(n)) end
local function moneyText(c)
    if ns.Format and ns.Format.Money then return ns.Format.Money(c) end
    return int(floor(c / G)) .. "g"
end

-- the game's text for a statistic -> a number (money text is turned into copper)
function T.Parse(text, kind)
    if type(text) ~= "string" then return nil end
    if kind == "m" then
        local c, found = 0, false
        for n, unit in text:gmatch("(%d[%d,]*)%s*|T[^|]*UI%-(%a+)Icon") do
            n = tonumber((n:gsub(",", ""))) or 0
            found = true
            if unit == "Gold" then c = c + n * G elseif unit == "Silver" then c = c + n * 100 else c = c + n end
        end
        if found then return c end
        local g = text:match("^%s*(%d[%d,]*)%s*[gG]")
        if g then return (tonumber((g:gsub(",", ""))) or 0) * G end
        return nil
    end
    local n = text:match("^%s*(%d[%d,]*)")
    if not n then return nil end
    return tonumber((n:gsub(",", "")))
end

-- one tally's standing for a value
function T.Standing(def, value)
    local tiers = def[5]
    local reached = 0
    for i, thr in ipairs(tiers) do if value and value >= thr then reached = i end end
    local nextT = tiers[reached + 1]
    local prev = reached > 0 and tiers[reached] or 0
    return { tier = reached, points = reached > 0 and PTS[reached] or 0, nextAt = nextT, frac = nextT and ((value or 0) - prev) / (nextT - prev) or 1 }
end

function T.TitleFor(score)
    local cur, nxt = T.TITLES[1], nil
    for i, t in ipairs(T.TITLES) do if score >= t[1] then cur = t; nxt = T.TITLES[i + 1] end end
    return cur[2], nxt
end

-- read everything: { rows = { {def, value, st} }, score, title, nextTitle, earned, total }
function T.Read()
    local S = ns.Stats
    local data = S and S.Read and S:Read()
    local out = { rows = {}, score = 0, earned = 0, total = #T.LIST, have = data and true or false }
    for _, def in ipairs(T.LIST) do
        local value
        if data then
            for _, pat in ipairs(def[3]) do
                local e = data.find(pat)
                if e then value = T.Parse(e.value, def[4]); if value then break end end
            end
        end
        local st = T.Standing(def, value)
        out.rows[#out.rows + 1] = { def = def, value = value, st = st }
        out.score = out.score + st.points
        if st.tier > 0 then out.earned = out.earned + 1 end
    end
    out.title, out.nextTitle = T.TitleFor(out.score)
    return out
end

local function fmtValue(def, v)
    if v == nil then return "-" end
    if def[4] == "m" then return moneyText(v) end
    return int(v)
end
-- plain text (no colour codes), for the shareable card
local function plainValue(def, v)
    if def[4] == "m" then return int(floor((v or 0) / G)) .. "g" end
    return int(v or 0)
end

-- a short line to paste in chat or Discord
function T.Card(r)
    local name = (UnitName and UnitName("player")) or "?"
    local lvl = UnitLevel and UnitLevel("player")
    local rows = {}
    for _, x in ipairs(r.rows) do if x.st.tier > 0 then rows[#rows + 1] = x end end
    table.sort(rows, function(a, b) if a.st.tier ~= b.st.tier then return a.st.tier > b.st.tier end return (a.value or 0) > (b.value or 0) end)
    local bits = {}
    for i = 1, min(4, #rows) do
        local x = rows[i]
        bits[#bits + 1] = ("%s %s (%s)"):format(x.def[2], TIERN[x.st.tier], plainValue(x.def, x.value))
    end
    local line = ("Evertally | %s%s - %s, %d Tally pts | %s"):format(name, lvl and (" L" .. lvl) or "", r.title, r.score, #bits > 0 and table.concat(bits, " - ") or "just starting")
    if #line > 250 then line = line:sub(1, 247) .. "..." end
    return line
end

-- remember this character's score (for alts, and for comparing later)
function T.Save(r)
    if not ns.db then return end
    ns.db.tallies = ns.db.tallies or {}
    local key = (GetRealmName and GetRealmName() or "?") .. "-" .. tostring(UnitName and UnitName("player") or "?")
    ns.db.tallies[key] = { score = r.score, title = r.title, earned = r.earned, at = time and time() or 0 }
end

---------------------------------------------------------------------
-- page
---------------------------------------------------------------------
local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

local CW, CH = 250, 84
local TCOL = { { 0.7, 0.45, 0.25 }, { 0.75, 0.78, 0.82 }, { 1, 0.82, 0.3 }, { 0.45, 0.85, 0.95 }, { 0.75, 0.5, 1 }, { 1, 0.45, 0.35 } }

function T:Build(body)
    local H = ns.Hub
    local ui = { cards = {} }
    body.ui = ui
    local ban = H.Card(body, 778, 100)
    ban:SetPoint("TOPLEFT", body, "TOPLEFT", 4, 0)
    ban.bar:SetColorTexture(GOLDC[1], GOLDC[2], GOLDC[3], 1)
    local edge = solid(ban, "ARTWORK", 0.55, 0.45, 0.25, 1); edge:SetSize(70, 70); edge:SetPoint("TOPLEFT", ban, "TOPLEFT", 20, -16)
    local inner = solid(ban, "ARTWORK", 0.05, 0.045, 0.04, 1); inner:SetSize(66, 66); inner:SetPoint("CENTER", edge, "CENTER", 0, 0)
    ui.crest = ban:CreateTexture(nil, "OVERLAY"); ui.crest:SetSize(54, 54); ui.crest:SetPoint("CENTER", edge, "CENTER", 0, 0)
    ui.crest:SetTexture(IC .. "INV_Misc_Coin_01"); ui.crest:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    ui.kicker = H.Text(ban, "Tallies", "GameFontNormal", 106, -12, 300, GOLDC)
    ui.title = H.Text(ban, "", "GameFontHighlightLarge", 106, -28, 330)
    ui.sub = H.Text(ban, "", "GameFontHighlightSmall", 106, -56, 420, { 0.7, 0.7, 0.75 })
    ui.bar = CreateFrame("Frame", nil, ban); ui.bar:SetSize(300, 10); ui.bar:SetPoint("TOPLEFT", ban, "TOPLEFT", 106, -76)
    ui.bar.bg = solid(ui.bar, "BACKGROUND", 0.12, 0.11, 0.1, 1); ui.bar.bg:SetAllPoints(ui.bar)
    ui.bar.fill = solid(ui.bar, "ARTWORK", GOLDC[1], GOLDC[2], GOLDC[3], 0.9); ui.bar.fill:SetPoint("TOPLEFT"); ui.bar.fill:SetPoint("BOTTOMLEFT"); ui.bar.fill:SetWidth(1)
    ui.barTxt = H.Text(ban, "", "GameFontHighlightSmall", 414, -74, 200, { 0.75, 0.75, 0.8 })
    -- the card: a line you can copy and paste anywhere
    ui.cardLbl = H.Text(ban, "Your card", "GameFontNormalSmall", 480, -12, 280, GOLDC)
    local eb = CreateFrame("EditBox", nil, ban, "InputBoxTemplate")
    eb:SetSize(262, 20); eb:SetPoint("TOPLEFT", ban, "TOPLEFT", 486, -30)
    eb:SetAutoFocus(false); eb:SetMaxLetters(0)
    if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
    eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnChar", function(self) if self.keep then self:SetText(self.keep); self:HighlightText() end end)
    ui.card = eb
    ui.cardHint = H.Text(ban, "Click the box, press Ctrl+C, then paste it in chat or Discord for friends.", "GameFontHighlightSmall", 486, -54, 270, { 0.6, 0.6, 0.66 })
    if ui.cardHint.SetWordWrap then ui.cardHint:SetWordWrap(true) end

    ui.grid = CreateFrame("Frame", nil, body)
    ui.grid:SetSize(778, 430)
    ui.grid:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -110)
    for i = 1, #T.LIST do
        local c = H.Card(ui.grid, CW, CH)
        local col, row = (i - 1) % 3, floor((i - 1) / 3)
        c:SetPoint("TOPLEFT", ui.grid, "TOPLEFT", col * (CW + 14), -row * (CH + 8))
        c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetSize(38, 38); c.icon:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -10)
        c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormal"); c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 60, -10); c.name:SetJustifyH("LEFT"); c.name:SetWidth(120)
        c.tier = c:CreateFontString(nil, "OVERLAY", "GameFontNormal"); c.tier:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -10); c.tier:SetJustifyH("RIGHT")
        c.val = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge"); c.val:SetPoint("TOPLEFT", c, "TOPLEFT", 60, -27); c.val:SetJustifyH("LEFT")
        c.pips = {}
        for k = 1, 6 do
            local p = solid(c, "ARTWORK", 0.2, 0.18, 0.16, 1); p:SetSize(16, 5)
            p:SetPoint("TOPLEFT", c, "TOPLEFT", 14 + (k - 1) * 18, -56)
            c.pips[k] = p
        end
        c.prog = CreateFrame("Frame", nil, c); c.prog:SetSize(CW - 140, 5); c.prog:SetPoint("TOPLEFT", c, "TOPLEFT", 126, -56)
        c.prog.bg = solid(c.prog, "BACKGROUND", 0.12, 0.11, 0.1, 1); c.prog.bg:SetAllPoints(c.prog)
        c.prog.fill = solid(c.prog, "ARTWORK", 0.55, 0.78, 0.55, 0.95); c.prog.fill:SetPoint("TOPLEFT"); c.prog.fill:SetPoint("BOTTOMLEFT"); c.prog.fill:SetWidth(1)
        c.note = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); c.note:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -66); c.note:SetTextColor(0.6, 0.6, 0.66); c.note:SetWidth(CW - 28); c.note:SetJustifyH("LEFT")
        if c.note.SetWordWrap then c.note:SetWordWrap(false) end
        c:EnableMouse(true)
        c:SetScript("OnEnter", function(self)
            if not self.row or not GameTooltip then return end
            local def = self.row.def
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(def[2], 1, 0.82, 0.3)
            GameTooltip:AddLine(("%s %s"):format(fmtValue(def, self.row.value), def[7]), 1, 1, 1)
            GameTooltip:AddLine(" ")
            for k, thr in ipairs(def[5]) do
                local got = self.row.st.tier >= k
                GameTooltip:AddDoubleLine(("Tier %s: %s"):format(TIERN[k], fmtValue(def, thr)), got and ("|cff74e07f+" .. PTS[k] - (k > 1 and PTS[k - 1] or 0) .. " pts|r") or ("|cff77777a+" .. PTS[k] - (k > 1 and PTS[k - 1] or 0) .. " pts|r"), got and 1 or 0.6, got and 1 or 0.6, got and 1 or 0.6)
            end
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        ui.cards[i] = c
    end
end

function T:Paint(body)
    local ui = body and body.ui
    if not ui then return end
    local r = self:Read()
    self.last = r
    T.Save(r)
    ui.title:SetText(r.title)
    ui.sub:SetText(r.have and ("%s Tally points  |  %d of %d tallies earned"):format(int(r.score), r.earned, r.total) or "This client does not list statistics, so Tallies cannot be read.")
    if r.nextTitle then
        local cur = 0
        for _, t in ipairs(T.TITLES) do if r.score >= t[1] then cur = t[1] end end
        ui.bar.fill:SetWidth(max(1, 300 * (r.score - cur) / max(1, r.nextTitle[1] - cur)))
        ui.barTxt:SetText(("%s in %s more"):format(r.nextTitle[2], int(r.nextTitle[1] - r.score)))
    else
        ui.bar.fill:SetWidth(300); ui.barTxt:SetText("Top title reached")
    end
    local line = T.Card(r)
    if ui.card.keep ~= line then ui.card.keep = line; ui.card:SetText(line); ui.card:SetCursorPosition(0) end
    for i, row in ipairs(r.rows) do
        local c = ui.cards[i]
        if c then
            c.row = row
            local def, st = row.def, row.st
            c.icon:SetTexture(def[6])
            c.name:SetText(def[2])
            c.val:SetText(fmtValue(def, row.value))
            local col = st.tier > 0 and TCOL[st.tier] or { 0.5, 0.5, 0.55 }
            c.tier:SetText(st.tier > 0 and TIERN[st.tier] or "-")
            c.tier:SetTextColor(col[1], col[2], col[3])
            c.icon:SetDesaturated(row.value == nil or st.tier == 0)
            for k, p in ipairs(c.pips) do
                local on = st.tier >= k
                local pc = TCOL[k]
                p:SetColorTexture(on and pc[1] or 0.2, on and pc[2] or 0.18, on and pc[3] or 0.16, 1)
            end
            c.prog.fill:SetWidth(max(1, (CW - 140) * min(1, max(0, st.frac))))
            if row.value == nil then c.note:SetText("Not on your Statistics sheet yet")
            elseif st.nextAt then c.note:SetText(("%s to tier %s  |  %d pts"):format(fmtValue(def, max(0, st.nextAt - row.value)), TIERN[st.tier + 1], st.points))
            else c.note:SetText(("Maxed  |  %d pts"):format(st.points)) end
        end
    end
end

function T.Page()
    return {
        id = "tally", title = "Tallies", icon = "rail:tally", sub = "Milestones, points and a card to share.",
        help = "Tallies turn the numbers your game already keeps (the Statistics tab) into tiers and points. Each tally has six tiers; every tier you reach adds points, and your total gives you a title. Nothing is sent anywhere: the card is just a line of text you can copy and paste to a friend.",
        build = function(body) T:Build(body) end,
        refresh = function(body) T:Paint(body) end,
        onShow = function(body) T:Paint(body) end,
    }
end
end
