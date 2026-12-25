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
    -- collect the texts of a frame and its children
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

-- read honor and rank numbers from the PvP window texts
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

-- a stat card for the PvP page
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
        if not ns.MayOpenGameUI("Open your character panel's PvP tab from the game menu.") then return end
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
    -- the entries of a game statistic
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
    -- find a game statistic by name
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

-- a tab button for the PvP page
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

-- a card for the PvP page (made once, reused)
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

-- a row in a PvP card (made once, reused)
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
