-- Mail: Evertally's panel beside the game's mailbox.
--   Send to   - pick who to mail: your characters, Battle.net friends' characters (remembered after Evertally has seen
--               them once), in-game friends, guild, recent recipients, and your starred favourites. One click fills "To:".
--   Collect   - take gold, items or both from every mail, one at a time, skipping cash-on-delivery and (unless you say so)
--               mail from other players. Stops when your bags are full.
--   Mailboxes - what is waiting in each of your characters' mailboxes, and when the oldest mail runs out.
-- The game's own mail window keeps working as before; this only adds to it.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local Mx = {}
ns.Mail = Mx

local ROW_H, ROWS = 20, 19
local function secret(v) return _G.issecretvalue and issecretvalue(v) end
local function plain(v) if v == nil or secret(v) then return nil end return v end
local function now() return (GetServerTime and GetServerTime()) or time() end
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end
local function myName() return (UnitName and UnitName("player")) or "?" end
local function myRealm() return (GetRealmName and GetRealmName()) or "" end
local function myFaction() return (UnitFactionGroup and UnitFactionGroup("player")) or "?" end

-- the Mail module's saved settings, created on first use
local function D()
    ns.db = ns.db or {}
    local d = ns.db.mail
    if not d then d = {}; ns.db.mail = d end
    d.chars = d.chars or {}       -- "Name-Realm" -> { name, realm, faction, class, level, t }
    d.bn = d.bn or {}             -- battleTag -> { account, chars = { "Name-Realm" -> { name, realm, faction, class, level, t } } }
    d.recent = d.recent or {}     -- list of names, newest first
    d.fav = d.fav or {}           -- name -> true
    d.nick = d.nick or {}         -- battleTag -> your own name for that friend
    d.boxes = d.boxes or {}       -- "Name-Realm" -> { t, n, gold, items, soon }
    if d.players == nil then d.players = false end
    return d
end

local function classHex(file)
    local c = file and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS) and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[file]
    if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
    return "|cffe0e0e6"
end
-- the name to type in "To:": just the name on your own realm, Name-Realm elsewhere
local function mailName(name, realm)
    if not realm or realm == "" or realm == myRealm() then return name end
    return name .. "-" .. realm:gsub("%s", "")
end

---------------------------------------------------------------------
-- learning who exists
---------------------------------------------------------------------
function Mx.NoteMe()
    local d = D()
    local _, cls = UnitClass("player")
    d.chars[myName() .. "-" .. myRealm()] = { name = myName(), realm = myRealm(), faction = myFaction(), class = cls,
        level = UnitLevel and UnitLevel("player"), t = now() }
    -- characters Ledger has seen (listing snapshots are kept per character)
    local A = ns.Auction
    local s = A and A.Store and select(2, pcall(A.Store, A))
    if type(s) == "table" and type(s.mine) == "table" then
        for key in pairs(s.mine) do
            local nm, fac = tostring(key):match("^(.-)%-(%a+)$")
            if nm and nm ~= "" and fac == myFaction() and not d.chars[nm .. "-" .. myRealm()] then
                d.chars[nm .. "-" .. myRealm()] = { name = nm, realm = myRealm(), faction = fac, t = 0 }
            end
        end
    end
end

-- the account's last name (this server gives characters one, like "Kaelra Ashvale"): the game's own lines show it,
-- e.g. "Kaelra Ashvale rolls 44 (1-100)". Learned from those lines, or set by hand (right-click one of your characters).
function Mx.LearnSurname(text)
    if type(text) ~= "string" or secret(text) then return end
    local first = myName():match("^(%S+)")
    if not first then return end
    local sur = text:match("%f[%w]" .. first .. " (%u[%a']+)%f[^%a']")
    if not sur or sur == "rolls" then return end
    local d = D()
    local key = myName() .. "-" .. myRealm()
    if d.chars[key] then d.chars[key].full = first .. " " .. sur end
    if not d.surnameSet then d.surname = sur end
end

function Mx.SeedSurname()
    local d = D()
    if d.surname then return end
    if _G.UnitPVPName then local ok, n = pcall(UnitPVPName, "player"); if ok then Mx.LearnSurname(n) end end
    local roll = ns.db and ns.db.roll
    for _, line in ipairs((roll and roll.diag) or {}) do if not d.surname then Mx.LearnSurname(line) end end
end

StaticPopupDialogs.EVERTALLY_MAIL_SURNAME = {
    text = "Last name for your characters (mail is sent to the full name, like \"Bank Ashvale\"). Leave empty for none.",
    button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
    hasEditBox = true, maxLetters = 24,
    OnShow = function(self) local eb = self.editBox or self.EditBox; if eb then eb:SetText(D().surname or ""); eb:HighlightText() end end,
    OnAccept = function(self)
        local eb = self.editBox or self.EditBox
        local v = (eb and eb:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        local d = D()
        d.surname = (v ~= "") and v or nil
        d.surnameSet = true
        for _, c in pairs(d.chars) do c.full = nil end
        Mx.Refresh()
    end,
    EditBoxOnEnterPressed = function(self) local p = self:GetParent(); if p and p.button1 then p.button1:Click() end end,
    EditBoxOnEscapePressed = function(self) local p = self:GetParent(); if p then p:Hide() end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- Battle.net friends: the game only tells addons the character a friend is on right now, so remember each one seen
function Mx.NoteBN()
    local d = D()
    local B = _G.C_BattleNet
    if not (B and B.GetFriendAccountInfo and BNGetNumFriends) then return end
    local ok, n = pcall(BNGetNumFriends)
    for i = 1, (ok and tonumber(n)) or 0 do
        local okA, acc = pcall(B.GetFriendAccountInfo, i)
        if okA and type(acc) == "table" then
            local tag = plain(acc.battleTag) or plain(acc.accountName)
            local nGame = 0
            if B.GetFriendNumGameAccounts then local okG, g = pcall(B.GetFriendNumGameAccounts, i); nGame = (okG and tonumber(g)) or 0 end
            for j = 1, nGame do
                local okI, ga = pcall(B.GetFriendGameAccountInfo, i, j)
                if okI and type(ga) == "table" and plain(ga.clientProgram) == (BNET_CLIENT_WOW or "WoW") then
                    local nm, rl = plain(ga.characterName), plain(ga.realmName)
                    if tag and nm and nm ~= "" then
                        local e = d.bn[tag] or { chars = {} }
                        d.bn[tag] = e
                        -- the real name comes as a protected string that only shows right while logged in; keep the tag, look the name up live
                        e.account = nil
                        e.short = tag:gsub("#%d+$", "")
                        local cls = plain(ga.className)
                        local file
                        if cls and LOCALIZED_CLASS_NAMES_MALE then
                            for f, l in pairs(LOCALIZED_CLASS_NAMES_MALE) do if l == cls then file = f end end
                        end
                        e.chars[nm .. "-" .. (rl or "")] = { name = nm, realm = rl, region = plain(ga.regionID), faction = plain(ga.factionName), class = file,
                            level = plain(ga.characterLevel), t = now(), online = true }
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------
-- the list for "Send to"
---------------------------------------------------------------------
-- rows: { head = "text" } or { name, to, sub, class, fav, key }
function Mx.BuildList(filter)
    local d = D()
    filter = filter and filter:lower() or ""
    local function ok(name, extra) return filter == "" or name:lower():find(filter, 1, true) or (extra and extra:lower():find(filter, 1, true)) end
    local out, seen = {}, {}
    local function add(group, rows)
        if #rows == 0 then return end
        out[#out + 1] = { head = group }
        for _, r in ipairs(rows) do out[#out + 1] = r end
    end
    local function row(name, realm, sub, class)
        local to = mailName(name, realm)
        if seen[to] or not ok(to, sub) then return nil end
        return { name = to, to = to, sub = sub, class = class, fav = d.fav[to] }
    end
    local fac, me = myFaction(), myName()

    -- my characters (same faction, not this one)
    local mine = {}
    for _, c in pairs(d.chars) do
        if c.name ~= me and c.name ~= (me:match("^(%S+)") or me) and (c.faction == nil or c.faction == fac) then
            local full = c.full or (d.surname and (c.name .. " " .. d.surname)) or c.name
            local r = row(full, c.realm, c.level and ("level " .. c.level) or "", c.class)
            if r then r.mine = true; mine[#mine + 1] = r end
        end
    end
    table.sort(mine, function(a, b) return a.name < b.name end)

    -- Battle.net friends' characters: only ones mail can reach (your region, your realm or a realm connected to it)
    local bn = {}
    local live = Mx.LiveBN()
    local reach = Mx.Realms()
    local region = _G.GetCurrentRegion and select(2, pcall(GetCurrentRegion))
    for tag, e in pairs(d.bn) do
        local who = d.nick[tag] or live[tag] or e.short or tostring(tag):gsub("#%d+$", "")
        for _, c in pairs(e.chars) do
            local sameRegion = not (c.region and type(region) == "number") or c.region == region
            local sameRealm = c.realm and reach[(c.realm:gsub("[%s%-']", "")):lower()]
            if (c.faction == nil or c.faction == fac) and sameRegion and sameRealm then
                local r = row(c.name, c.realm, who .. (c.level and (", " .. c.level) or ""), c.class)
                if r then r.tag = tag end
                if r then bn[#bn + 1] = r end
            end
        end
    end
    table.sort(bn, function(a, b) return a.name < b.name end)

    -- in-game friends
    local fr = {}
    local F = _G.C_FriendList
    if F and F.GetNumFriends and F.GetFriendInfoByIndex then
        local okN, n = pcall(F.GetNumFriends)
        for i = 1, (okN and tonumber(n)) or 0 do
            local okI, info = pcall(F.GetFriendInfoByIndex, i)
            if okI and type(info) == "table" and plain(info.name) then
                local nm, rl = info.name:match("^([^%-]+)%-?(.*)$")
                local file
                local cls = plain(info.className)
                if cls and LOCALIZED_CLASS_NAMES_MALE then for f, l in pairs(LOCALIZED_CLASS_NAMES_MALE) do if l == cls then file = f end end end
                local r = row(nm, rl ~= "" and rl or nil, (info.connected and "online" or "friend") .. (plain(info.level) and (", " .. info.level) or ""), file)
                if r then fr[#fr + 1] = r end
            end
        end
    end
    table.sort(fr, function(a, b) return a.name < b.name end)

    -- guild
    local gu = {}
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        local okN, n = pcall(GetNumGuildMembers)
        for i = 1, math.min((okN and tonumber(n)) or 0, 500) do
            local okI, full, rank, _, lvl, _, _, _, _, online, _, file = pcall(GetGuildRosterInfo, i)
            full = okI and plain(full)
            if full then
                local nm, rl = full:match("^([^%-]+)%-?(.*)$")
                if nm and nm ~= me then
                    local r = row(nm, rl ~= "" and rl or nil, (online and "online, " or "") .. (plain(rank) or "guild"), plain(file))
                    if r then r.online = online; gu[#gu + 1] = r end
                end
            end
        end
    end
    table.sort(gu, function(a, b) if (a.online and 1 or 0) ~= (b.online and 1 or 0) then return a.online and true or false end return a.name < b.name end)

    -- recent
    local rec = {}
    for _, nm in ipairs(d.recent) do
        local r = row(nm, nil, "mailed before")
        if r then rec[#rec + 1] = r end
    end

    -- favourites first, pulled from wherever they are
    local fav = {}
    for _, list in ipairs({ mine, bn, fr, gu, rec }) do
        for _, r in ipairs(list) do if r.fav and not seen[r.to] then fav[#fav + 1] = r; seen[r.to] = true end end
    end
    for nm in pairs(d.fav) do
        if not seen[nm] and ok(nm) then fav[#fav + 1] = { name = nm, to = nm, sub = "favourite", fav = true }; seen[nm] = true end
    end
    local function rest(list) local t = {} for _, r in ipairs(list) do if not seen[r.to] then seen[r.to] = true; t[#t + 1] = r end end return t end
    add("Favourites", fav)
    add("My characters", rest(mine))
    add("Battle.net friends", rest(bn))
    add("Friends", rest(fr))
    add("Recent", rest(rec))
    add("Guild", rest(gu))
    return out
end

-- battleTag -> the friend's name as the game shows it right now (their real name for Real ID friends, else their tag)
-- Works for offline friends too: they stay in the friends list.
function Mx.LiveBN()
    local out = {}
    local B = _G.C_BattleNet
    if not (B and B.GetFriendAccountInfo and BNGetNumFriends) then return out end
    local ok, n = pcall(BNGetNumFriends)
    for i = 1, (ok and tonumber(n)) or 0 do
        local okA, acc = pcall(B.GetFriendAccountInfo, i)
        if okA and type(acc) == "table" then
            local tag = plain(acc.battleTag)
            if tag then
                local note = plain(acc.note)
                out[tag] = (note and note ~= "" and note) or acc.accountName or tag:gsub("#%d+$", "")
            end
        end
    end
    return out
end

-- realms mail can reach from here: your own and the ones connected to it (names without spaces, dashes or apostrophes, lower case)
function Mx.Realms()
    local t = {}
    local function add(r) if type(r) == "string" and r ~= "" then t[(r:gsub("[%s%-']", "")):lower()] = true end end
    add(myRealm())
    if _G.GetNormalizedRealmName then add(select(2, pcall(GetNormalizedRealmName))) end
    if _G.GetAutoCompleteRealms then
        local ok, list = pcall(GetAutoCompleteRealms)
        if ok and type(list) == "table" then for _, r in ipairs(list) do add(r) end end
    end
    return t
end

-- your own name for a Battle.net friend (right-click a friend's character > Name this friend)
StaticPopupDialogs.EVERTALLY_MAIL_NICK = {
    text = "What do you call this friend?\n%s",
    button1 = OKAY or "OK", button2 = CANCEL or "Cancel",
    hasEditBox = true, maxLetters = 24,
    OnShow = function(self, tag)
        local eb = self.editBox or self.EditBox
        if eb then eb:SetText(D().nick[tag] or ""); eb:HighlightText() end
    end,
    OnAccept = function(self, tag)
        local eb = self.editBox or self.EditBox
        local v = eb and eb:GetText() or ""
        v = v:gsub("^%s+", ""):gsub("%s+$", "")
        D().nick[tag] = (v ~= "") and v or nil
        Mx.Refresh()
    end,
    EditBoxOnEnterPressed = function(self)
        local p = self:GetParent()
        if p and p.button1 then p.button1:Click() end
    end,
    EditBoxOnEscapePressed = function(self) local p = self:GetParent(); if p then p:Hide() end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- fill "To:" on the game's Send Mail tab
function Mx.SendTo(name)
    local onSend = SendMailFrame and SendMailFrame:IsShown()
    if _G.MailFrameTab2 and not onSend and ns.MayOpenGameUI(nil) then pcall(MailFrameTab2.Click, MailFrameTab2)
    elseif not onSend and ns.Print then ns:Print(name .. " is in the To: box. Switch to the Send Mail tab to finish the letter.") end
    local box = _G.SendMailNameEditBox
    if box then
        box:SetText(name)
        if box.SetCursorPosition then box:SetCursorPosition(#name) end
        local nextBox = _G.SendMailSubjectEditBox
        -- with a controller, hand control back to the game's mail form (attach items, send); no keyboard focus then
        local me = _G.EvertallyMail
        local padNav = me and ns.Nav and ns.Nav.State and ns.Nav.State().target == me
        if padNav then pcall(ns.Nav.Release, me)
        elseif nextBox and nextBox.SetFocus then nextBox:SetFocus() end
    end
end

local function noteRecent(name)
    name = plain(name)
    if type(name) ~= "string" or name == "" then return end
    local d = D()
    for i = #d.recent, 1, -1 do if d.recent[i]:lower() == name:lower() then table.remove(d.recent, i) end end
    table.insert(d.recent, 1, name)
    while #d.recent > 12 do table.remove(d.recent) end
end

---------------------------------------------------------------------
-- collecting
---------------------------------------------------------------------
local function freeSlots()
    local C = _G.C_Container
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local ok, f = pcall(C and C.GetContainerNumFreeSlots or GetContainerNumFreeSlots, bag)
        n = n + ((ok and tonumber(f)) or 0)
    end
    return n
end

local function header(i)
    local ok, _, _, sender, subject, cash, cod, daysLeft, hasItem, _, _, _, canReply, isGM = pcall(GetInboxHeaderInfo, i)
    if not ok then return nil end
    return { sender = plain(sender), subject = plain(subject), money = plain(cash) or 0, cod = plain(cod) or 0,
        days = plain(daysLeft), items = plain(hasItem), player = (plain(canReply) and not plain(isGM)) and true or false }
end

Mx.run = nil
function Mx.Collect(mode)   -- "all", "gold", "items"
    if Mx.run then return end
    if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
    Mx.run = { mode = mode, gold = 0, items = 0, steps = 0, tries = {} }
    Mx.Status("Collecting...")
    Mx.Step()
end

function Mx.Stop(why)
    local r = Mx.run
    if not r then return end
    Mx.run = nil
    local msg = ("Collected %s%s."):format(money(r.gold), r.items > 0 and (" and " .. r.items .. " item stack" .. (r.items == 1 and "" or "s")) or "")
    if why then msg = msg .. " " .. why end
    Mx.Status(msg)
    if r.gold > 0 or r.items > 0 then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 120, "Master") end
end

-- one step of a mail run: send the next letter and wait for the game to confirm before the next
function Mx.Step()
    local r = Mx.run
    if not r then return end
    if not (MailFrame and MailFrame:IsShown()) then return Mx.Stop("The mailbox was closed.") end
    r.steps = r.steps + 1
    if r.steps > 300 then return Mx.Stop() end
    local okN, n = pcall(GetInboxNumItems)
    n = (okN and tonumber(n)) or 0
    local players = D().players
    for i = n, 1, -1 do
        local h = header(i)
        if h and h.cod == 0 and (players or not h.player) then
            local key = i .. "|" .. tostring(h.sender) .. "|" .. tostring(h.subject)
            if (r.tries[key] or 0) < 3 then
                if r.mode ~= "items" and h.money > 0 then
                    r.tries[key] = (r.tries[key] or 0) + 1
                    pcall(TakeInboxMoney, i)
                    r.gold = r.gold + h.money
                    Mx.Status(("Collecting... %s so far"):format(money(r.gold)))
                    C_Timer.After(0.45, Mx.Step)
                    return
                end
                if r.mode ~= "gold" and h.items and h.items > 0 then
                    if freeSlots() == 0 then return Mx.Stop("Your bags are full.") end
                    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                        local okI, name = pcall(GetInboxItem, i, a)
                        if okI and name then
                            r.tries[key] = (r.tries[key] or 0) + 1
                            pcall(TakeInboxItem, i, a)
                            r.items = r.items + 1
                            Mx.Status(("Collecting... %d item stack%s so far"):format(r.items, r.items == 1 and "" or "s"))
                            C_Timer.After(0.45, Mx.Step)
                            return
                        end
                    end
                end
            end
        end
    end
    Mx.Stop()
end

---------------------------------------------------------------------
-- mailbox overview: what waits for each character
---------------------------------------------------------------------
function Mx.NoteBox()
    if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
    local okN, n, total = pcall(GetInboxNumItems)
    n = (okN and tonumber(n)) or 0
    local gold, items, soon = 0, 0, nil
    for i = 1, n do
        local h = header(i)
        if h then
            gold = gold + h.money
            items = items + (h.items or 0)
            if h.days and (not soon or h.days < soon) then soon = h.days end
        end
    end
    D().boxes[myName() .. "-" .. myRealm()] = { t = now(), n = (tonumber(total) or n), gold = gold, items = items, soon = soon, name = myName() }
end

---------------------------------------------------------------------
-- the panel
---------------------------------------------------------------------
local F
local function setTab(id)
    F.tab = id
    for k, b in pairs(F.tabs) do if b.SetActive then b:SetActive(k == id) end end
    F.send:SetShown(id == "send"); F.coll:SetShown(id == "collect"); F.boxes:SetShown(id == "boxes"); F.att:SetShown(id == "attach")
    Mx.Refresh()
end

function Mx.Status(t) if F and F.status then F.status:SetText(t or "") end end

function Mx.Create()
    if F then return F end
    F = CreateFrame("Frame", "EvertallyMail", UIParent)
    F:SetSize(300, 470)
    F:SetFrameStrata("MEDIUM")
    F:EnableMouse(true)
    if Art and Art.Panel then Art.Panel(F, { divider = 30 }) end
    local t = F:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", F, "TOPLEFT", 12, -10)
    t:SetText("|cffe8b34fEvertally|r mail")
    local x = CreateFrame("Button", nil, F, "UIPanelCloseButton")
    x:SetPoint("TOPRIGHT", F, "TOPRIGHT", -2, -2)
    x:SetScript("OnClick", function() F:Hide(); F.userClosed = true end)
    -- tied to the mail window: when it goes away, so does this (whatever the reason, event or not)
    F:SetScript("OnUpdate", function(self, dt)
        self.chk = (self.chk or 0) + (dt or 0)
        if self.chk < 0.25 then return end
        self.chk = 0
        if not (MailFrame and MailFrame:IsShown()) then
            if Mx.run then Mx.Stop("The mailbox was closed.") end
            self:Hide()
        end
    end)

    -- tabs
    F.tabs = {}
    local x = 10
    for _, tb in ipairs({ { "send", "Send to", 66 }, { "attach", "Attach", 62 }, { "collect", "Collect", 66 }, { "boxes", "Mailboxes", 80 } }) do
        local b = W.Button(F, tb[2], tb[3], function() setTab(tb[1]) end)
        b:SetPoint("TOPLEFT", F, "TOPLEFT", x, -34)
        x = x + tb[3] + 4
        F.tabs[tb[1]] = b
    end

    -- Send to
    local s = CreateFrame("Frame", nil, F)
    s:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -62); s:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
    F.send = s
    local search = CreateFrame("EditBox", nil, s, "InputBoxTemplate")
    search:SetSize(232, 20); search:SetPoint("TOPLEFT", s, "TOPLEFT", 18, -2)
    search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function() s.offset = 0; Mx.Refresh() end)
    search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    search.hint:SetPoint("LEFT", search, "LEFT", 4, 0); search.hint:SetText("Search names")
    s.search = search
    s.offset = 0
    s.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, s)
        r:SetSize(246, ROW_H)
        r:SetPoint("TOPLEFT", s, "TOPLEFT", 12, -28 - (i - 1) * ROW_H)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(r); r.hl:SetColorTexture(1, 1, 1, 0)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", r, "LEFT", 4, 0); r.name:SetJustifyH("LEFT"); r.name:SetWidth(130)
        r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.sub:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.sub:SetJustifyH("RIGHT"); r.sub:SetWidth(110)
        r.sub:SetTextColor(0.6, 0.6, 0.65)
        r:SetScript("OnEnter", function(self) if self.e and not self.e.head then self.hl:SetColorTexture(1, 1, 1, 0.08) end end)
        r:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0) end)
        r:SetScript("OnClick", function(self, btn)
            local e = self.e
            if not e or e.head then return end
            if btn == "RightButton" then
                local d = D()
                local items = {
                    { text = e.fav and "Remove from favourites" or "Add to favourites", onClick = function() d.fav[e.to] = (not e.fav) or nil; Mx.Refresh() end },
                    { text = "Remove from recent", onClick = function()
                        for k = #d.recent, 1, -1 do if d.recent[k] == e.to then table.remove(d.recent, k) end end
                        Mx.Refresh()
                    end },
                }
                if e.tag then
                    items[#items + 1] = { text = "Name this friend", hint = "instead of " .. (tostring(e.tag):gsub("#%d+$", "")), onClick = function()
                        StaticPopup_Show("EVERTALLY_MAIL_NICK", tostring(e.tag), nil, e.tag) end }
                end
                if e.mine then
                    items[#items + 1] = { text = "Set the last name", hint = D().surname and ("now " .. D().surname) or "for all your characters", onClick = function()
                        StaticPopup_Show("EVERTALLY_MAIL_SURNAME") end }
                end
                if ns.Menu then ns.Menu:Open(self, items) end
                return
            end
            Mx.SendTo(e.to)
        end)
        s.rows[i] = r
    end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, delta)
        s.offset = math.max(0, math.min((s.total or 0) - ROWS, s.offset - delta * 3))
        Mx.Refresh()
    end)
    local tip = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tip:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 14, 10)
    tip:SetTextColor(0.55, 0.55, 0.6)
    tip:SetText("Click: send to.  Right-click: favourite.")

    -- Collect
    local c = CreateFrame("Frame", nil, F)
    c:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -62); c:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
    F.coll = c
    local y = -6
    for _, m in ipairs({ { "all", "Collect everything" }, { "gold", "Collect gold only" }, { "items", "Collect items only" } }) do
        local b = W.Button(c, m[2], 236, function() Mx.Collect(m[1]) end)
        b:SetHeight(26)
        b:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y)
        y = y - 32
    end
    local stop = W.Button(c, "Stop", 236, function() Mx.Stop("Stopped.") end)
    stop:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y); y = y - 36
    local cb = W.Checkbox(c, "Include mail from other players", function() return D().players end, function(v) D().players = v end)
    cb:SetPoint("TOPLEFT", c, "TOPLEFT", 14, y); y = y - 34
    c.cb = cb
    local note = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", c, "TOPLEFT", 16, y); note:SetWidth(236); note:SetJustifyH("LEFT")
    note:SetTextColor(0.6, 0.6, 0.65)
    note:SetText("Cash on delivery mail is never touched. Mail from other players is left alone unless the box above is ticked, so you can read it first. Auction sales land in Ledger as usual.")
    F.status = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    F.status:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 16, 16); F.status:SetWidth(236); F.status:SetJustifyH("LEFT")

    -- Mailboxes
    local b = CreateFrame("Frame", nil, F)
    b:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -62); b:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
    F.boxes = b
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetPoint("TOPLEFT", b, "TOPLEFT", 16, -6); b.text:SetWidth(240); b.text:SetJustifyH("LEFT")
    if b.text.SetSpacing then b.text:SetSpacing(3) end

    -- Attach: your bags as a list; A (or a click) puts the item in the letter, like right-clicking it with a mouse
    local a = CreateFrame("Frame", nil, F)
    a:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -62); a:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
    F.att = a
    a.offset = 0
    local qx = 12
    a.quick = {}
    for _, q in ipairs({ { "cloth", "Cloth" }, { "herb", "Herbs" }, { "ore", "Ore" }, { "leather", "Leather" }, { "ench", "Dust" } }) do
        local b = W.Button(a, q[2], 52, function() Mx.AttachKind(q[1]) end)
        b:SetPoint("TOPLEFT", a, "TOPLEFT", qx, -2)
        if b.SetTip then b:SetTip("Attach all " .. q[2]:lower(), "Puts every stack of " .. q[2]:lower() .. " from your bags into the letter, until its 12 slots are full.") end
        qx = qx + 55
        a.quick[#a.quick + 1] = b
    end
    a.slots = a:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    a.slots:SetPoint("TOPLEFT", a, "TOPLEFT", 14, -32); a.slots:SetTextColor(0.6, 0.6, 0.65)
    a.rows = {}
    local AROWS = 15
    for i = 1, AROWS do
        local r = CreateFrame("Button", nil, a)
        r:SetSize(276, 21)
        r:SetPoint("TOPLEFT", a, "TOPLEFT", 12, -48 - (i - 1) * 21)
        r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(r); r.hl:SetColorTexture(1, 1, 1, 0)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.name:SetWidth(200); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.n = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.n:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.n:SetTextColor(0.7, 0.7, 0.75)
        r:SetScript("OnEnter", function(self)
            self.hl:SetColorTexture(1, 1, 1, 0.08)
            if self.e and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                pcall(GameTooltip.SetBagItem, GameTooltip, self.e.bag, self.e.slot)
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); if GameTooltip then GameTooltip:Hide() end end)
        r:SetScript("OnClick", function(self) if self.e then Mx.Attach(self.e.bag, self.e.slot) end end)
        a.rows[i] = r
    end
    a.prev = W.Button(a, "< Prev", 70, function() a.offset = math.max(0, a.offset - AROWS); Mx.Refresh() end)
    a.prev:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", 12, 10)
    a.next = W.Button(a, "Next >", 70, function() a.offset = a.offset + AROWS; Mx.Refresh() end)
    a.next:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", -12, 10)
    a.page = a:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    a.page:SetPoint("BOTTOM", a, "BOTTOM", 0, 16); a.page:SetTextColor(0.6, 0.6, 0.65)
    a:EnableMouseWheel(true)
    a:SetScript("OnMouseWheel", function(_, d) a.offset = math.max(0, a.offset - d * 3); Mx.Refresh() end)
    a.per = AROWS

    setTab("send")
    F:Hide()
    return F
end

---------------------------------------------------------------------
-- attaching from your bags (pick up the item, drop it in a free letter slot: the same as right-clicking it)
---------------------------------------------------------------------
local MAXSEND = 12
local function slotsUsed()
    local n = 0
    for i = 1, (_G.ATTACHMENTS_MAX_SEND or MAXSEND) do
        local ok, name = pcall(GetSendMailItem, i)
        if ok and name then n = n + 1 end
    end
    return n
end
local function freeSlot()
    for i = 1, (_G.ATTACHMENTS_MAX_SEND or MAXSEND) do
        local ok, name = pcall(GetSendMailItem, i)
        if ok and not name then return i end
    end
end

-- kind of trade good, from the item's class: cloth, herb, ore (metal and stone), leather, ench (enchanting)
local SUB = { [5] = "cloth", [9] = "herb", [7] = "ore", [6] = "leather", [12] = "ench" }
local function kindOf(id)
    local ok, _, _, _, _, _, classID, subID = pcall(C_Item.GetItemInfoInstant, id)
    if ok and classID == 7 then return SUB[subID] end
end

-- what in the bags can be mailed: not soulbound, not quest items
function Mx.BagItems()
    local out = {}
    local C = _G.C_Container
    if not C then return out end
    for bag = 0, (_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4) do
        local okN, n = pcall(C.GetContainerNumSlots, bag)
        for slot = 1, (okN and tonumber(n)) or 0 do
            local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
            if ok and type(info) == "table" and plain(info.itemID) and not plain(info.isBound) then
                local okI, name, _, quality = pcall(C_Item.GetItemInfo, info.itemID)
                local okQ, isQuest = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
                local quest = okQ and type(isQuest) == "table" and (isQuest.isQuestItem or isQuest.questID)
                if not quest then
                    out[#out + 1] = { bag = bag, slot = slot, id = info.itemID, n = plain(info.stackCount) or 1, icon = plain(info.iconFileID),
                        name = (okI and plain(name)) or ("item " .. info.itemID), q = okI and plain(quality) or 1, kind = kindOf(info.itemID) }
                end
            end
        end
    end
    table.sort(out, function(x, y) if x.name ~= y.name then return x.name < y.name end return x.n > y.n end)
    return out
end

-- put one bag item into the next free attachment slot of the letter being written
function Mx.Attach(bag, slot, quiet)
    if InCombatLockdown and InCombatLockdown() then return false end
    if not (MailFrame and MailFrame:IsShown()) then return false end
    local i = freeSlot()
    if not i then if not quiet then Mx.Status("The letter is full (12 items).") ; ns:Print("The letter is full: 12 items is the most one letter can carry.") end return false end
    if CursorHasItem and CursorHasItem() then ClearCursor() end
    local C = _G.C_Container
    pcall(C.PickupContainerItem, bag, slot)
    if not (CursorHasItem and CursorHasItem()) then return false end
    pcall(ClickSendMailItemButton, i)
    if CursorHasItem and CursorHasItem() then ClearCursor()   -- it did not go in: put it back
        if not quiet then ns:Print("That could not be attached. Open the Send Mail tab and try again.") end
        return false
    end
    if C_Timer then C_Timer.After(0.2, function() Mx.Refresh() end) end
    return true
end

-- every stack of one kind, a little apart so the game keeps up
function Mx.AttachKind(kind)
    local list = {}
    for _, e in ipairs(Mx.BagItems()) do if e.kind == kind then list[#list + 1] = e end end
    if #list == 0 then ns:Print("Nothing of that kind in your bags.") return end
    local i, done = 0, 0
    -- attach the next item of a quick-attach list, one per frame so the game keeps up
    local function step()
        i = i + 1
        local e = list[i]
        if not e or not freeSlot() then
            ns:Print(("Attached %d stack%s.%s"):format(done, done == 1 and "" or "s", (e and not freeSlot()) and " The letter is full." or ""))
            Mx.Refresh()
            return
        end
        if Mx.Attach(e.bag, e.slot, true) then done = done + 1 end
        C_Timer.After(0.25, step)
    end
    step()
end

function Mx.Refresh()
    if not (F and F:IsShown()) then return end
    if F.tab == "send" then
        local s = F.send
        local q = s.search:GetText() or ""
        s.search.hint:SetShown(q == "")
        local list = Mx.BuildList(q)
        s.total = #list
        if s.offset > math.max(0, #list - ROWS) then s.offset = math.max(0, #list - ROWS) end
        for i = 1, ROWS do
            local r, e = s.rows[i], list[i + s.offset]
            r.e = e
            if not e then r:Hide()
            else
                r:Show()
                if e.head then
                    r.name:SetText("|cffe8b34f" .. e.head:upper() .. "|r"); r.sub:SetText("")
                else
                    r.name:SetText((e.fav and "|cffffd24a*|r " or "") .. classHex(e.class) .. e.name .. "|r")
                    r.sub:SetText(e.sub or "")
                end
            end
        end
        if #list == 0 then s.rows[1]:Show(); s.rows[1].e = nil; s.rows[1].name:SetText("|cff8a8a95Nobody to show yet.|r"); s.rows[1].sub:SetText("") end
    elseif F.tab == "attach" then
        local a = F.att
        local list = Mx.BagItems()
        local used = slotsUsed()
        local onSend = SendMailFrame and SendMailFrame:IsShown()
        a.slots:SetText(("%d of 12 slots used%s"):format(used, onSend and "" or "   |cffe8c050(open the Send Mail tab)|r"))
        if a.offset >= #list then a.offset = math.max(0, #list - a.per) end
        for i, r in ipairs(a.rows) do
            local e = list[i + a.offset]
            r.e = e
            if e then
                r:Show()
                r.icon:SetTexture(e.icon)
                local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[e.q or 1]
                r.name:SetText((c and c.hex or "|cffffffff") .. e.name .. "|r")
                r.n:SetText(e.n > 1 and ("x" .. e.n) or "")
            else r:Hide() end
        end
        local pages = math.max(1, math.ceil(#list / a.per))
        a.page:SetText(#list == 0 and "Nothing in your bags can be mailed." or ("page %d of %d"):format(math.floor(a.offset / a.per) + 1, pages))
        a.prev:SetShown(a.offset > 0); a.next:SetShown(a.offset + a.per < #list)
    elseif F.tab == "boxes" then
        local d = D()
        local L = {}
        local keys = {}
        for k in pairs(d.boxes) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local e = d.boxes[k]
            local age = (now() - (e.t or 0)) / 86400
            local left = e.soon and (e.soon - age)
            local when = (e.n or 0) == 0 and "|cff8a8a95empty|r"
                or (left and (left <= 3 and ("|cffff6060oldest runs out in %.0f d|r"):format(math.max(0, left)) or ("|cff9a9aa5oldest runs out in %.0f d|r"):format(left))) or ""
            local ch = d.chars[k]
            L[#L + 1] = ("%s%s|r  %d mail%s"):format(classHex(ch and ch.class), e.name or k, e.n or 0, (e.n or 0) == 1 and "" or "s")
            local bits = {}
            if (e.gold or 0) > 0 then bits[#bits + 1] = money(e.gold) end
            if (e.items or 0) > 0 then bits[#bits + 1] = e.items .. " items" end
            bits[#bits + 1] = when
            L[#L + 1] = "   " .. table.concat(bits, "  ") .. ("  |cff6a6a70(seen %s)|r"):format(age < 1 and "today" or (("%.0f d ago"):format(age)))
        end
        if #L == 0 then L[1] = "|cff8a8a95Open the mailbox on each character once and they show up here.|r" end
        F.boxes.text:SetText(table.concat(L, "\n"))
    end
end

-- /et mail          show or hide the panel (when the mailbox is open)
-- /et mail off|on   stop or start opening it with the mailbox
function Mx.Slash(arg)
    local d = D()
    arg = (arg or ""):lower()
    if arg == "pad off" then d.padOff = true; ns:Print("The mail panel stays hidden while you play with a controller. /et mail pad on brings it back.")
    elseif arg == "pad on" then d.padOff = nil; ns:Print("The mail panel shows with a controller too.")
    elseif arg == "off" then d.off = true; if F then F:Hide() end; ns:Print("Mail panel off. /et mail on brings it back.")
    elseif arg == "on" then d.off = nil; ns:Print("Mail panel on. It opens with the mailbox.")
    elseif MailFrame and MailFrame:IsShown() then
        local f = Mx.Create()
        if f:IsShown() then f:Hide(); f.userClosed = true else f.userClosed = nil; f:Show(); Mx.Refresh() end
    else ns:Print("Open a mailbox to see the mail panel. /et mail off stops it opening with the mailbox.") end
end

---------------------------------------------------------------------
-- events
---------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "PLAYER_LEVEL_UP", "CHAT_MSG_SYSTEM", "BAG_UPDATE_DELAYED", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, msg)
    if e == "CHAT_MSG_SYSTEM" then
        local me = D().chars[myName() .. "-" .. myRealm()]
        if not D().surname or (me and not me.full) then pcall(Mx.LearnSurname, msg) end
        return
    end
    if e == "PLAYER_LOGIN" then
        pcall(Mx.NoteMe); pcall(Mx.NoteBN); pcall(Mx.SeedSurname)
        -- remember who you send to (hooks only watch; they change nothing)
        if _G.SendMail then hooksecurefunc("SendMail", function(to) noteRecent(to) end) end
        if _G.C_Mail and C_Mail.SendMail then pcall(hooksecurefunc, C_Mail, "SendMail", function(to) noteRecent(to) end) end
    elseif e == "MAIL_SHOW" then
        if ns.db and ns.db.mail and ns.db.mail.off then return end
        if ns.db and ns.db.mail and ns.db.mail.padOff and ns.PadBarActive and ns.PadBarActive() then return end
        pcall(Mx.NoteMe); pcall(Mx.NoteBN)
        if GuildRoster then pcall(GuildRoster) elseif C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        local f = Mx.Create()
        if MailFrame and not Mx.hooked then
            Mx.hooked = true
            MailFrame:HookScript("OnHide", function() if F then F:Hide(); F.userClosed = nil end end)
        end
        if f.userClosed then return end
        f:ClearAllPoints()
        -- beside the mail window, not inside it: a frame of Evertally's inside the game's mail window ends up in the
        -- controller layout the game builds for it, and closing the mailbox then gets the controller bar blocked
        if f:GetParent() ~= UIParent then f:SetParent(UIParent); f:SetFrameStrata("MEDIUM") end
        if MailFrame then f:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 2, 0) else f:SetPoint("CENTER") end
        f:Show()
        Mx.Refresh()
    elseif e == "MAIL_CLOSED" then
        if Mx.run then Mx.Stop("The mailbox was closed.") end
        if F then F:Hide(); F.userClosed = nil end
    elseif e == "MAIL_INBOX_UPDATE" then
        pcall(Mx.NoteBox)
        Mx.Refresh()
    elseif e == "PLAYER_LEVEL_UP" then
        pcall(Mx.NoteMe)
    elseif e == "BAG_UPDATE_DELAYED" or e == "MAIL_SEND_INFO_UPDATE" or e == "MAIL_SEND_SUCCESS" then
        if F and F:IsShown() and F.tab == "attach" then Mx.Refresh() end
    else
        pcall(Mx.NoteBN)
    end
end)
