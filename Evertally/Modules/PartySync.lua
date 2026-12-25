-- Party Sync: compare quest logs with party members who also run Evertally.
-- The game only says whether a party member is on a quest you hold; it never shows their log. So each Evertally sends the other the
-- list of quest ids in its log over the party addon channel (invisible in chat) and this window lines the two lists up:
--   "They have, you don't"  -> quests to pick up so you can do them together
--   "You have, they don't"  -> quests you could share with them
-- Nothing is sent unless you press Sync or the window is open, and the messages carry nothing but quest numbers.
local ADDON, ns = ...
local W = ns.Widgets
local Art = ns.Art

local S = {}
ns.PartySync = S

local PREFIX = "EVTSYNC"
local CHUNK = 200            -- characters of quest ids per message (the game allows 255 bytes)
S.theirs = {}                -- [short name] = { ids = {[qid]=true}, n = count, at = GetTime() }
S.buf = {}                   -- chunks still arriving, per sender
local members                -- (defined below)

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function short(name)
    if type(name) ~= "string" then return nil end
    if _G.Ambiguate then local ok, n = pcall(Ambiguate, name, "short"); if ok and n then return n end end
    return (name:gsub("%-.*$", ""))
end

local function channel()
    if _G.IsInGroup and IsInGroup(_G.LE_PARTY_CATEGORY_INSTANCE or 2) then return "INSTANCE_CHAT" end
    if _G.IsInRaid and IsInRaid() then return "RAID" end
    if _G.IsInGroup and IsInGroup() then return "PARTY" end
end

-- the quest ids in your own log
function S.MyQuests()
    local ids, list = {}, {}
    local C = _G.C_QuestLog
    if not (C and C.GetNumQuestLogEntries and C.GetInfo) then return ids, list end
    local n = call(C.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C.GetInfo, i)
        if type(info) == "table" and not info.isHeader and tonumber(info.questID) then
            local id = info.questID
            if not ids[id] then ids[id] = true; list[#list + 1] = id end
        end
    end
    return ids, list
end

S.stat = { sent = 0, got = 0, result = nil, regResult = nil, lastFrom = nil, whispered = false }

-- send on the party channel, or (target given) straight to one player; remembers what the game answered
local function send(text, target)
    local ch = target and "WHISPER" or channel()
    if not ch then return false end
    local fn = (_G.C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
    if not fn then S.stat.result = "no send call"; return false end
    local ok, res = pcall(fn, PREFIX, text, ch, target)
    S.stat.sent = S.stat.sent + 1
    S.stat.result = ok and (res == nil and "sent" or tostring(res)) or ("error: " .. tostring(res))
    return true
end

-- the party channel did not get an answer: talk to each missing player directly instead
local function whisperMissing()
    local any = false
    for _, nm in ipairs(members()) do
        if not S.theirs[nm] then
            any = true
            send("R", nm)
            local _, list = S.MyQuests()
            local msg = ("L|1|1|%s"):format(table.concat(list, ","))
            if #msg <= 250 then send(msg, nm) end
        end
    end
    if any then S.stat.whispered = true end
end

-- send my list in a few small messages; "L|part|parts|ids"
function S:SendMine()
    if not channel() then return false end
    local _, list = S.MyQuests()
    local parts, cur = {}, {}
    local len = 0
    for _, id in ipairs(list) do
        local s = tostring(id)
        if len + #s + 1 > CHUNK and #cur > 0 then parts[#parts + 1] = table.concat(cur, ","); cur, len = {}, 0 end
        cur[#cur + 1] = s; len = len + #s + 1
    end
    parts[#parts + 1] = table.concat(cur, ",")
    for i, body in ipairs(parts) do
        local msg = ("L|%d|%d|%s"):format(i, #parts, body)
        if i == 1 then send(msg)
        elseif _G.C_Timer and C_Timer.After then C_Timer.After(0.2 * (i - 1), function() send(msg) end)
        else send(msg) end
    end
    S.sentAt = GetTime and GetTime() or 0
    return true
end

-- press Sync: ask everyone for their list and send mine
function S:Sync()
    if not channel() then ns:Print("Party Sync: you are not in a party."); return false end
    S.asked = GetTime and GetTime() or 0
    S.stat.whispered = false
    send("R")
    self:SendMine()
    self:Refresh()
    if _G.C_Timer and C_Timer.After then
        C_Timer.After(3, function() whisperMissing(); S:Refresh() end)
        C_Timer.After(7, function() S:Refresh() end)
    end
    return true
end

-- a message from a party member running Evertally: a request or their quest list
local function onMessage(prefix, text, _, sender)
    if prefix ~= PREFIX or type(text) ~= "string" then return end
    S.stat.got = S.stat.got + 1
    S.stat.lastFrom = tostring(sender)
    local name = short(sender)
    if not name or name == (UnitName and UnitName("player")) then return end
    -- only people in your party: an addon whisper can come from anyone on the realm
    local inParty = false
    for _, m in ipairs(members()) do if m == name then inParty = true; break end end
    if not inParty or #text > 255 then return end
    if text == "R" then
        -- answer a request at most once every 10 seconds per person, so nobody can make you send over and over
        local t = GetTime and GetTime() or 0
        S.askedAt = S.askedAt or {}
        if t - (S.askedAt[name] or -99) < 10 then return end
        S.askedAt[name] = t
        S:SendMine()
        -- answer by whisper as well when the sender reached us that way
        if name and not S.theirs[name] and _G.C_Timer and C_Timer.After then
            C_Timer.After(1, function()
                local _, list = S.MyQuests()
                local msg = ("L|1|1|%s"):format(table.concat(list, ","))
                if #msg <= 250 then send(msg, name) end
            end)
        end
        return
    end
    local part, parts, body = text:match("^L|(%d+)|(%d+)|(.*)$")
    part, parts = tonumber(part), tonumber(parts)
    if not part or not parts then return end
    local b = S.buf[name]
    if part == 1 or not b then b = { ids = {}, n = 0 }; S.buf[name] = b end
    for id in body:gmatch("%d+") do
        id = tonumber(id)
        if id and id > 0 and id < 1000000 and not b.ids[id] and b.n < 200 then b.ids[id] = true; b.n = b.n + 1 end   -- a quest log holds far fewer
    end
    if part >= parts then
        S.theirs[name] = { ids = b.ids, n = b.n, at = GetTime and GetTime() or 0 }
        S.buf[name] = nil
        S:Refresh()
    end
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
local function questName(id)
    local t = _G.C_QuestLog and C_QuestLog.GetTitleForQuestID and call(C_QuestLog.GetTitleForQuestID, id)
    if type(t) == "string" and t ~= "" and not (_G.issecretvalue and issecretvalue(t)) then return t end
    if _G.C_QuestLog and C_QuestLog.RequestLoadQuestByID then S.wantNames = true; pcall(C_QuestLog.RequestLoadQuestByID, id) end
    return "quest " .. id
end

local function done(id)
    return _G.C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and call(C_QuestLog.IsQuestFlaggedCompleted, id) and true or false
end

members = function()
    local out = {}
    local n = _G.GetNumSubgroupMembers and call(GetNumSubgroupMembers) or 0
    for i = 1, n do
        local nm = _G.UnitName and call(UnitName, "party" .. i)
        if type(nm) == "string" and not (_G.issecretvalue and issecretvalue(nm)) then out[#out + 1] = nm end
    end
    return out
end

local function capLines(list, max)
    local out = {}
    for i, l in ipairs(list) do
        if i > max then out[#out + 1] = ("  ...and %d more"):format(#list - max); break end
        out[#out + 1] = l
    end
    return out
end

-- the Party Sync window text: quests you share and the ones only one of you has
function S:Text()
    local lines = {}
    local mine = S.MyQuests()
    local who = members()
    if #who == 0 then return "You are not in a party. Join one, then press Sync." end
    local seen = {}
    for _, nm in ipairs(who) do
        local t = S.theirs[nm]
        if t then
            seen[nm] = true
            local theyOnly, meOnly, both = {}, {}, 0
            for id in pairs(t.ids) do
                if mine[id] then both = both + 1
                elseif done(id) then -- you already finished it: nothing to match
                else theyOnly[#theyOnly + 1] = id end
            end
            for id in pairs(mine) do if not t.ids[id] then meOnly[#meOnly + 1] = id end end
            table.sort(theyOnly); table.sort(meOnly)
            lines[#lines + 1] = ("|cffffd24a%s|r  |cff9a9aa5%d quests in their log, %d in common|r"):format(nm, t.n, both)
            local a = {}
            for _, id in ipairs(theyOnly) do a[#a + 1] = "  |cff8fd0ff" .. questName(id) .. "|r" end
            lines[#lines + 1] = ("|cff7fe08aThey have, you don't|r  (%d)"):format(#a)
            if #a == 0 then lines[#lines + 1] = "  |cff9a9aa5nothing, you have all their quests or finished them|r" end
            for _, l in ipairs(capLines(a, 40)) do lines[#lines + 1] = l end
            local b = {}
            for _, id in ipairs(meOnly) do b[#b + 1] = "  |cffffffff" .. questName(id) .. "|r" end
            lines[#lines + 1] = ("|cffffb060You have, they don't|r  (%d)"):format(#b)
            if #b == 0 then lines[#lines + 1] = "  |cff9a9aa5nothing|r" end
            for _, l in ipairs(capLines(b, 40)) do lines[#lines + 1] = l end
            lines[#lines + 1] = ""
        end
    end
    local missing = {}
    for _, nm in ipairs(who) do if not seen[nm] then missing[#missing + 1] = nm end end
    if #missing > 0 then
        local waiting = S.asked and ((GetTime and GetTime() or 0) - S.asked) < 6
        lines[#lines + 1] = waiting and ("|cff9a9aa5Waiting for: " .. table.concat(missing, ", ") .. "|r")
            or ("|cff9a9aa5No answer from " .. table.concat(missing, ", ") .. ". They need Evertally (this version) to sync.|r")
        local st = S.stat
        lines[#lines + 1] = ("|cff6a6a74Link check: sent %d, game said '%s', answers received %d%s%s|r"):format(st.sent, tostring(st.result), st.got,
            st.lastFrom and (", last from " .. st.lastFrom) or "", st.whispered and ", tried direct whispers too" or "")
    end
    return table.concat(lines, "\n")
end

function S:Create()
    local f = CreateFrame("Frame", "EvertallyPartySync", UIParent)
    self.frame = f
    f:SetSize(440, 420)
    f:SetPoint("CENTER", UIParent, "CENTER", -260, 20)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    Art.Panel(f, { divider = 27 })
    ns.EscClose("EvertallyPartySync")
    local title = W.Header(f, Art.icon("compass", 22) .. " Party Sync")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)
    local close = W.Button(f, "X", 22, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    local sync = W.Button(f, "Sync now", 90, function() S:Sync() end)
    sync:SetPoint("TOPRIGHT", close, "TOPLEFT", -8, 0)
    sync:SetTip("Sync quest lists", "Asks your party members (who also run Evertally) for their quest list and sends yours. Only quest numbers are sent.")

    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -46)
    f.scroll:SetSize(400, 356)
    local child = CreateFrame("Frame", nil, f.scroll)
    child:SetSize(396, 10)
    f.scroll:SetScrollChild(child)
    f.text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -4)
    f.text:SetWidth(386)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.child = child
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.min(max, math.max(0, cur - delta * 42)))
    end)
    f:SetScript("OnShow", function() S:Sync() end)
    return f
end

function S:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    f.text:SetText(self:Text())
    f.child:SetHeight((f.text:GetStringHeight() or 20) + 12)
end

function S:Toggle()
    local f = self.frame or self:Create()
    if f:IsShown() then f:Hide() else f:Show() end
end

function S:Command(arg)
    self:Toggle()
end

---------------------------------------------------------------------
-- Events
---------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("QUEST_LOG_UPDATE")
ev:RegisterEvent("QUEST_DATA_LOAD_RESULT")
local pending
ev:SetScript("OnEvent", function(_, event, a, b, c, d)
    if event == "PLAYER_LOGIN" then
        local reg = (_G.C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
        if reg then local ok, r = pcall(reg, PREFIX); S.stat.regResult = ok and tostring(r) or "error" end
    elseif event == "CHAT_MSG_ADDON" then
        onMessage(a, b, c, d)
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- forget people who left
        local here = {}
        for _, nm in ipairs(members()) do here[nm] = true end
        for nm in pairs(S.theirs) do if not here[nm] then S.theirs[nm] = nil end end
        S:Refresh()
    elseif event == "QUEST_LOG_UPDATE" then
        -- the window is open: keep the other side current (at most one send every few seconds)
        if S.frame and S.frame:IsShown() and not pending and _G.C_Timer and C_Timer.After then
            pending = true
            C_Timer.After(4, function() pending = false; if S.frame and S.frame:IsShown() then S:SendMine(); S:Refresh() end end)
        end
    elseif event == "QUEST_DATA_LOAD_RESULT" then
        if S.wantNames and S.frame and S.frame:IsShown() and not S.namePending and _G.C_Timer and C_Timer.After then
            S.namePending = true
            C_Timer.After(0.5, function() S.namePending = false; S:Refresh() end)
        end
    end
end)
