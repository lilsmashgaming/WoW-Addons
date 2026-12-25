-- Sharing: your auction prices and gathering spots, swapped with Battle.net friends who also run Evertally and play on
-- your realm and faction (the same auction house). Whoever scanned last updates the other. Nothing personal is sent: no
-- bags, gold, mail or sales, only item prices (lowest, usual, how many listed, when), their price history points, and
-- mining/herb spots. Messages are hidden addon messages (never in chat), only what changed since the last swap, sent slowly
-- in the background, and paused in combat and in instances, where the game does not allow them.
local ADDON, ns = ...
local floor, max, min = math.floor, math.max, math.min

local M = ns:NewModule("share", "Sharing", {
    short = "Sharing",
    alias = { "sync", "share" },
    noSession = true,
    defaults = { prices = true, nodes = true, announce = true },
    options = {
        { type = "check", key = "prices", label = "Share auction prices with friends who run Evertally (same realm and faction)" },
        { type = "check", key = "nodes", label = "Share mining and herb spots" },
        { type = "check", key = "announce", label = "A chat line when a swap brings in new prices or spots" },
    },
})
ns.Share = M

local PREFIX = "EVTSHARE"
local VER = 2
local CHUNK = 3800            -- characters per message (Battle.net game data allows about 4000)
local GAP = 0.5               -- seconds between messages: slow on purpose
local HIST_DAYS = 3           -- price history sent on a first swap (each of you keeps building your own)

local function secret(v) return _G.issecretvalue and issecretvalue(v) end
local function now() return (GetServerTime and GetServerTime()) or time() end
local function realm() return (GetRealmName and GetRealmName()) or "?" end
local function norm(r) return type(r) == "string" and (r:gsub("[%s%-']", "")):lower() or "" end
local function faction() return (UnitFactionGroup and UnitFactionGroup("player")) or "?" end
-- numbers in base 36: shorter messages
local D36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function e36(n)
    n = floor(tonumber(n) or 0)
    if n <= 0 then return "0" end
    local t = {}
    while n > 0 do local r = n % 36; t[#t + 1] = D36:sub(r + 1, r + 1); n = floor(n / 36) end
    return string.reverse(table.concat(t))
end
local function d36(s) return s and tonumber(s, 36) end

function M:Store()
    local d = self.db
    d.peers = type(d.peers) == "table" and d.peers or {}     -- battleTag -> { name, got = time of newest record from them, at, n }
    return d
end

---------------------------------------------------------------------
-- who: Battle.net friends online in WoW on this realm and faction
---------------------------------------------------------------------
function M:Friends()
    local out = {}
    local B = _G.C_BattleNet
    if not (B and B.GetFriendAccountInfo and BNGetNumFriends) then return out end
    local ok, n = pcall(BNGetNumFriends)
    for i = 1, (ok and tonumber(n)) or 0 do
        local okA, acc = pcall(B.GetFriendAccountInfo, i)
        if okA and type(acc) == "table" and not secret(acc.battleTag) then
            local okG, nGame = pcall(B.GetFriendNumGameAccounts, i)
            for j = 1, (okG and tonumber(nGame)) or 0 do
                local okI, ga = pcall(B.GetFriendGameAccountInfo, i, j)
                if okI and type(ga) == "table" and ga.isOnline and ga.clientProgram == (BNET_CLIENT_WOW or "WoW")
                    and not secret(ga.realmName) and norm(ga.realmName) == norm(realm()) and ga.gameAccountID
                    and (ga.factionName == nil or ga.factionName == faction()) then
                    out[#out + 1] = { id = ga.gameAccountID, tag = acc.battleTag, name = acc.accountName, char = ga.characterName }
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------
-- sending: one queue, one message every GAP seconds, paused when the game does not allow addon messages
---------------------------------------------------------------------
local queue, sender = {}, CreateFrame("Frame")
local function blocked()
    if _G.C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, l = pcall(C_ChatInfo.InChatMessagingLockdown); if ok and l then return true end
    end
    if InCombatLockdown and InCombatLockdown() then return true end
    local inInst = IsInInstance and select(1, IsInInstance())
    return inInst and true or false
end
sender:Hide()
sender:SetScript("OnUpdate", function(self, dt)
    self.t = (self.t or 0) + (dt or 0)
    if self.t < GAP then return end
    self.t = 0
    if blocked() then return end
    local m = table.remove(queue, 1)
    if not m then self:Hide(); return end
    if _G.BNSendGameData then pcall(BNSendGameData, m[1], PREFIX, m[2]) end
end)
local function send(to, text) queue[#queue + 1] = { to, text }; sender:Show() end
-- a long list of records, split into messages of about CHUNK characters: "K|rec;rec;rec"
local function sendList(to, kind, recs)
    local buf, size = {}, 0
    for _, r in ipairs(recs) do
        if size + #r + 1 > CHUNK and #buf > 0 then send(to, kind .. "|" .. table.concat(buf, ";")); buf, size = {}, 0 end
        buf[#buf + 1] = r; size = size + #r + 1
    end
    if #buf > 0 then send(to, kind .. "|" .. table.concat(buf, ";")) end
end

---------------------------------------------------------------------
-- what I have that is newer than `since`
---------------------------------------------------------------------
local function prices()
    local A = ns.Auction
    return A and A.Prices and A:Prices(true)
end

function M:Newest()
    local p, t = prices(), 0
    for _, e in pairs((p and p.items) or {}) do if type(e[5]) == "number" and e[5] > t then t = e[5] end end
    local G = ns.Gather
    for _, list in pairs((G and G.db and G.db.nodes) or {}) do for _, n in ipairs(list) do if (n.t or 0) > t then t = n.t end end end
    return t
end

-- send a friend every price, history point and gathering spot newer than since
function M:SendSince(to, since)
    local db = self.db
    local p = prices()
    local nItems, nHist, nNodes = 0, 0, 0
    if db.prices and p then
        local recs = {}
        for id, e in pairs(p.items or {}) do
            if type(e[5]) == "number" and e[5] > since and type(e[1]) == "number" then
                recs[#recs + 1] = e36(id) .. "," .. e36(e[1]) .. "," .. e36(tonumber(e[2]) or e[1]) .. "," .. e36(tonumber(e[3]) or 0) .. "," .. e36(e[5])
                nItems = nItems + 1
            end
        end
        sendList(to, "P", recs)
        local fromH = max(since, now() - HIST_DAYS * 86400) / 3600
        local hr = {}
        for id, l in pairs(p.hist or {}) do
            for i = 1, #l - 2, 3 do
                if l[i] > fromH then hr[#hr + 1] = e36(id) .. "," .. e36(l[i] * 4) .. "," .. e36(l[i + 1] or 0) .. "," .. e36(l[i + 2] or 0); nHist = nHist + 1 end
            end
        end
        sendList(to, "Y", hr)
    end
    local G = ns.Gather
    if db.nodes and G and G.db and G.db.nodes then
        local nr = {}
        for map, list in pairs(G.db.nodes) do
            for _, n in ipairs(list) do
                if (n.t or 0) > since and not n.from then
                    local name = tostring(n.name or ""):gsub("[;|,]", " ")
                    nr[#nr + 1] = ("%d,%s,%.4f,%.4f,%d,%d,%s"):format(map, n.k, n.x, n.y, n.n or 1, n.t or 0, name)
                    nNodes = nNodes + 1
                end
            end
        end
        sendList(to, "N", nr)
    end
    send(to, ("E|%d|%d|%d|%d"):format(self:Newest(), nItems, nHist, nNodes))
end

---------------------------------------------------------------------
-- taking in: newer wins for prices, new history points are added, spots merge with yours
---------------------------------------------------------------------
local inbox = {}       -- gameAccountID -> { items, hist, nodes } counts for this swap
-- take prices from a friend: newer wins, only sane values
function M:TakePrices(body, box)
    local p = prices()
    if not (p and self.db.prices) then return end
    p.items = p.items or {}
    for rec in body:gmatch("[^;]+") do
        local id, lo, typ, qty, t = rec:match("^(%w+),(%w+),(%w+),(%w+),(%w+)$")
        id, lo, typ, qty, t = d36(id), d36(lo), d36(typ), d36(qty), d36(t)
        -- only sane values: a real item id, a price under 100,000 gold, a time that is not in the future
        if id and lo and t and id < 1000000 and lo > 0 and lo < 1e9 and t > 0 and t <= now() + 600 then
            typ = (typ and typ > 0 and typ < 1e9) and typ or lo
            qty = (qty and qty < 1e7) and qty or 0
            local mine = p.items[id]
            if not mine or (type(mine[5]) == "number" and mine[5] < t) or type(mine[5]) ~= "number" then
                p.items[id] = { lo, typ, qty, mine and mine[4], t, false }
                box.items = box.items + 1
            end
        end
    end
end

-- take history points from a friend, kept in time order, only from the sharing window
function M:TakeHist(body, box)
    local p = prices()
    if not (p and self.db.prices) then return end
    p.hist = p.hist or {}
    for rec in body:gmatch("[^;]+") do
        local id, h, lo, q = rec:match("^(%w+),(%w+),(%w+),(%w+)$")
        id, h, lo, q = d36(id), d36(h), d36(lo), d36(q)
        if h then h = h / 4 end
        local nowH = now() / 3600
        -- only points from the sharing window, with a sane price, for a real item; at most 300 points per item
        if id and h and lo and id < 1000000 and lo > 0 and lo < 1e9 and (q or 0) < 1e7
            and h <= nowH + 0.2 and h >= nowH - (HIST_DAYS + 1) * 24 and #(p.hist[id] or {}) < 900 then
            local l = p.hist[id] or {}
            p.hist[id] = l
            local have = false
            for i = 1, #l - 2, 3 do if math.abs(l[i] - h) < 0.2 then have = true; break end end
            if not have then
                -- keep the list in time order
                local pos = #l + 1
                for i = 1, #l - 2, 3 do if l[i] > h then pos = i; break end end
                table.insert(l, pos, q); table.insert(l, pos, lo); table.insert(l, pos, h)
                box.hist = box.hist + 1
            end
        end
    end
end

-- take gathering spots from a friend and merge them with yours
function M:TakeNodes(body, box, who)
    local G = ns.Gather
    if not (G and G.MergeNode and self.db.nodes) then return end
    for rec in body:gmatch("[^;]+") do
        local map, k, x, y, n, t, name = rec:match("^(%d+),(%a+),([%d%.]+),([%d%.]+),(%d+),(%d+),(.*)$")
        map, x, y, n, t = tonumber(map), tonumber(x), tonumber(y), tonumber(n), tonumber(t)
        -- the name is shown in tooltips: no "|" codes (links, textures, colours), and kept short
        name = (name or ""):gsub("|", ""):sub(1, 40)
        if t and t > now() + 600 then t = now() end
        if map and x and y and map < 100000 and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (k == "mining" or k == "herb") then
            n = math.min(n or 1, 999)
            if G:MergeNode(map, k, name ~= "" and name or nil, x, y, n or 1, t or 0, who) then box.nodes = box.nodes + 1 end
        end
    end
end

function M:OnAddon(event, prefix, text, channel, senderID)
    if prefix ~= PREFIX or secret(text) or type(text) ~= "string" then return end
    local kind, body = text:match("^(%a)|(.*)$")
    if not kind then return end
    local peers = self:Store().peers
    local friend
    for _, f in ipairs(self:Friends()) do if f.id == senderID then friend = f end end
    if not friend then return end                     -- only friends on this realm and faction
    local pe = peers[friend.tag] or {}
    peers[friend.tag] = pe
    pe.name, pe.char, pe.seen = friend.name, friend.char, now()
    local box = inbox[senderID] or { items = 0, hist = 0, nodes = 0 }
    inbox[senderID] = box
    if kind == "H" then
        -- hello: "H|ver|newest I have" ; ask for what is newer than what I last took from them, and say hello back once
        local ver, newest = body:match("^(%d+)|(%d+)")
        newest = tonumber(newest) or 0
        if tonumber(ver) ~= VER then pe.oldVersion = true; return end      -- different Evertally: wait until you both update
        pe.oldVersion = nil
        if newest > (pe.got or 0) then send(senderID, ("R|%d"):format(pe.got or 0)) end
        if not pe.helloBack or now() - pe.helloBack > 60 then pe.helloBack = now(); send(senderID, ("H|%d|%d"):format(VER, self:Newest())) end
    elseif kind == "R" then
        -- send what they asked for at most once every 2 minutes per friend, so a request can never make you flood Battle.net
        if pe.sentAt and now() - pe.sentAt < 120 then return end
        local since = tonumber(body) or 0
        self:SendSince(senderID, since)
        pe.sentAt = now()
    elseif kind == "P" then self:TakePrices(body, box)
    elseif kind == "Y" then self:TakeHist(body, box)
    elseif kind == "N" then self:TakeNodes(body, box, friend.tag)
    elseif kind == "E" then
        local newest = math.min(tonumber(body:match("^(%d+)")) or 0, now() + 600)    -- never a time in the future
        pe.got = max(pe.got or 0, newest)
        -- their scan is newer than yours: the Ledger says "Last scan ... by <friend>"
        local p = prices()
        if p and box.items > 0 and newest > (p.time or 0) then p.time = newest; p.by = self:Who(friend.tag) end
        pe.at = now()
        pe.lastItems, pe.lastHist, pe.lastNodes = box.items, box.hist, box.nodes
        inbox[senderID] = nil
        if (box.items > 0 or box.nodes > 0) and self.db.announce and ns.Print then
            local bits = {}
            if box.items > 0 then bits[#bits + 1] = box.items .. " prices" end
            if box.nodes > 0 then bits[#bits + 1] = box.nodes .. " gathering spots" end
            ns:Print(("Shared with %s: %s came in."):format(self:Who(friend.tag), table.concat(bits, " and ")))
        end
        if ns.MapPins and box.nodes > 0 then ns.MapPins:Refresh() end
    end
end

-- a friend's name as you know them: your Mail nickname, else what the game shows
function M:Who(tag)
    local mail = ns.db and ns.db.mail
    local nick = mail and mail.nick and mail.nick[tag]
    if nick then return nick end
    local pe = self:Store().peers[tag]
    return (pe and pe.name) or tostring(tag):gsub("#%d+$", "")
end

-- say hello to every friend who could share: they answer if they run Evertally
function M:Hello()
    if not (self.db.prices or self.db.nodes) then return end
    local newest = self:Newest()
    for _, f in ipairs(self:Friends()) do send(f.id, ("H|%d|%d"):format(VER, newest)) end
    self.lastHello = now()
end

-- one line for the Ledger: who you share with and when
function M:StatusLine()
    if not self.enabled then return nil end
    local best
    for tag, pe in pairs(self:Store().peers) do if pe.at and (not best or pe.at > best.at) then best = { tag = tag, at = pe.at, n = pe.lastItems or 0 } end end
    if not best then return "Sharing: no friend with Evertally seen yet" end
    local d = now() - best.at
    local when = d < 120 and "just now" or (d < 3600 and (floor(d / 60) .. " min ago") or (d < 86400 and (floor(d / 3600) .. " h ago") or (floor(d / 86400) .. " days ago")))
    return ("Prices shared with %s, %s"):format(self:Who(best.tag), when)
end

function M:OnEnable()
    if _G.C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    self:RegisterEvent("BN_CHAT_MSG_ADDON", "OnAddon")
    self:RegisterEvent("BN_FRIEND_INFO_CHANGED", "OnFriend")
    self:Store()
    if C_Timer and C_Timer.After then C_Timer.After(20, function() pcall(M.Hello, M) end) end
    if C_Timer and C_Timer.NewTicker and not self.ticker then
        self.ticker = C_Timer.NewTicker(600, function() if M.enabled then pcall(M.Hello, M) end end)
    end
end

-- a friend just came online: say hello a little later (not more than once a minute)
function M:OnFriend()
    if self.helloSoon then return end
    if self.lastHello and now() - self.lastHello < 60 then return end
    self.helloSoon = true
    C_Timer.After(15, function() M.helloSoon = nil; pcall(M.Hello, M) end)
end

-- after your own scan: offer it right away
function M:AfterScan() if self.enabled then C_Timer.After(5, function() pcall(M.Hello, M) end) end end
