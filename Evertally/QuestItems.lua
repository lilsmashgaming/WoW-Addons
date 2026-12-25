-- Quest items: which quest an item in your bags belongs to, the quest's own note (what to do with it), and which quest items
-- no quest in your log needs any more (safe to delete). Read-only: it only adds lines to item tooltips and lists items.
local ADDON, ns = ...
local Q = {}
ns.QItems = Q

local function lib() return _G.LibQuestieDB end
local function get(E, id, k)
    local L = lib()
    local e = L and L[E]
    if not (e and e.Get) then return nil end
    local ok, v = pcall(e.Get, id, k)
    if ok then return v end
end
local function secret(v) return _G.issecretvalue and issecretvalue(v) end

-- item id -> { {qid, title, role}, ... } for the quests in your log. Rebuilt when the log changes.
local index, dirty = nil, true
local ev = CreateFrame("Frame")
ev:RegisterEvent("QUEST_LOG_UPDATE"); ev:RegisterEvent("QUEST_ACCEPTED"); ev:RegisterEvent("QUEST_REMOVED"); ev:RegisterEvent("QUEST_TURNED_IN")
ev:SetScript("OnEvent", function() dirty = true end)

-- the quests in your log (id and title)
local function logQuests()
    local out = {}
    local C = _G.C_QuestLog
    if not (C and C.GetNumQuestLogEntries and C.GetInfo) then return out end
    local ok, n = pcall(C.GetNumQuestLogEntries)
    for i = 1, (ok and tonumber(n)) or 0 do
        local okI, info = pcall(C.GetInfo, i)
        if okI and type(info) == "table" and not info.isHeader and type(info.questID) == "number" and not secret(info.questID) then
            out[#out + 1] = { id = info.questID, title = info.title }
        end
    end
    return out
end

-- item id to the quests in your log that use it (rebuilt when the log changes)
function Q.Index()
    if index and not dirty then return index end
    index, dirty = {}, false
    local function add(item, q, role)
        if type(item) ~= "number" then return end
        index[item] = index[item] or {}
        local t = index[item]
        for _, e in ipairs(t) do if e.qid == q.id then return end end
        t[#t + 1] = { qid = q.id, title = q.title or get("Quest", q.id, "name") or ("quest " .. q.id), role = role }
    end
    for _, q in ipairs(logQuests()) do
        local obj = get("Quest", q.id, "objectives")
        if type(obj) == "table" and type(obj[3]) == "table" then
            for _, it in ipairs(obj[3]) do if type(it) == "table" then add(it[1], q, "collect") end end
        end
        local req = get("Quest", q.id, "requiredSourceItems")
        if type(req) == "table" then for _, id in ipairs(req) do add(id, q, "use") end end
        local src = get("Quest", q.id, "sourceItemId")
        if tonumber(src) and src > 0 then add(src, q, "given") end
    end
    return index
end

local function classOf(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    if not fn then return nil end
    local ok, _, _, _, _, _, cls = pcall(fn, id)
    if ok then return cls end
end

-- the quest's own note from your quest log (the text under "Objectives"), else the database's
local function questNote(qid)
    local C = _G.C_QuestLog
    if C and C.GetLogIndexForQuestID and _G.GetQuestLogQuestText then
        local ok, idx = pcall(C.GetLogIndexForQuestID, qid)
        if ok and idx and idx > 0 then
            local okT, _, obj = pcall(GetQuestLogQuestText, idx)
            if okT and type(obj) == "string" and obj ~= "" and not secret(obj) then return obj end
        end
    end
    local t = get("Quest", qid, "objectivesText")
    if type(t) == "table" then t = table.concat(t, " ") end
    if type(t) == "string" and t ~= "" then return t end
end

-- extra objectives the quest database lists for a quest
local function extraSteps(qid)
    local out = {}
    local ex = get("Quest", qid, "extraObjectives")
    if type(ex) == "table" then
        for _, e in ipairs(ex) do
            local txt = type(e) == "table" and e[3]
            if type(txt) == "string" and txt ~= "" then out[#out + 1] = txt end
        end
    end
    return out
end

-- every quest in the database that asks for an item (not just your log), built once in small slices so nothing stutters
local allUses, allBuilding = nil, false
-- the list of every quest item, built a slice at a time
local function buildAll()
    if allUses or allBuilding then return end
    local Z = ns.Zones
    local ix = Z and Z.index
    if not (ix and ix.byId) then return end
    allBuilding = true
    local ids = {}
    for id in pairs(ix.byId) do ids[#ids + 1] = id end
    local acc, pos = {}, 1
    -- one slice of building the list
    local function slice()
        local stop = math.min(#ids, pos + 250)
        for i = pos, stop do
            local qid = ids[i]
            local function add(item)
                if type(item) == "number" then acc[item] = acc[item] or {}; local t = acc[item]; if #t < 4 then t[#t + 1] = qid end end
            end
            local obj = get("Quest", qid, "objectives")
            if type(obj) == "table" and type(obj[3]) == "table" then
                for _, it in ipairs(obj[3]) do if type(it) == "table" then add(it[1]) end end
            end
            local req = get("Quest", qid, "requiredSourceItems")
            if type(req) == "table" then for _, it in ipairs(req) do add(it) end end
        end
        pos = stop + 1
        if pos > #ids then allUses, allBuilding = acc, false
        else C_Timer.After(0, slice) end
    end
    slice()
end

local function done(qid)
    local C = _G.C_QuestLog
    if not (C and C.IsQuestFlaggedCompleted) then return false end
    local ok, v = pcall(C.IsQuestFlaggedCompleted, qid)
    return ok and v == true
end

-- the first quest you have not done yet that asks for this item (nil if none, or if the list is not built yet)
local function openQuestFor(id)
    if not allUses then buildAll(); return nil, true end
    for _, qid in ipairs(allUses[id] or {}) do
        if not done(qid) then return qid end
    end
end

local function sellPrice(id)
    if not (C_Item and C_Item.GetItemInfo) then return 0 end
    local ok, r = pcall(function() return select(11, C_Item.GetItemInfo(id)) end)
    if ok and type(r) == "number" and not secret(r) then return r end
    return 0
end
local function ahPrice(id)
    local A = ns.Auction
    if A and A.GetPrice then local ok, v = pcall(A.GetPrice, A, id); if ok and type(v) == "number" then return v end end
    return 0
end

-- what to say about an item no quest in your log needs:
--   "later": another quest you have not done uses it (keep)
--   "value": it sells (keep to sell, or sell it)
--   "junk":  a quest item with no use left and no value (safe to delete)
function Q.Status(id)
    if not id then return nil end
    local ix = Q.Index()
    if ix[id] then return nil end
    local starts = get("Item", id, "startQuest")
    local qStart = tonumber(starts) and starts > 0 and starts
    if qStart and not done(qStart) then return nil end           -- the game already says "This item begins a quest"
    local isQuestItem = (classOf(id) == 12) or qStart
    if not isQuestItem then return nil end
    local q, pending = openQuestFor(id)
    if q then
        local nm = get("Quest", q, "name") or ("quest " .. q)
        return "later", nm
    end
    if pending then return nil end
    local ah, vend = ahPrice(id), sellPrice(id)
    if ah > 0 or vend > 0 then return "value", math.max(ah, vend), ah > 0 end
    return "junk", qStart and "starts a quest you have already done" or "no quest needs it any more"
end

function Q.Unneeded(id)
    local st, why = Q.Status(id)
    return st == "junk", why
end

-- quest lines in an item tooltip
function Q.TooltipLines(tip, id)
    if not (tip and id) or secret(id) then return end
    local uses = Q.Index()[id]
    if uses then
        tip:AddLine(" ")
        for k, u in ipairs(uses) do
            if k > 2 then break end
            local role = (u.role == "use" and "You use this for") or (u.role == "given" and "Given for") or "Collect for"
            tip:AddLine(("|cffffd24aEvertally:|r %s |cffffffff%s|r"):format(role, u.title), 1, 0.82, 0.29)
            local note = questNote(u.qid)
            if note then tip:AddLine(note, 0.85, 0.85, 0.85, true) end
            for _, step in ipairs(extraSteps(u.qid)) do tip:AddLine("- " .. step, 0.6, 0.85, 1, true) end
        end
        return
    end
    local st, a, b = Q.Status(id)
    if st == "later" then
        tip:AddLine(" ")
        tip:AddLine("|cffffd24aEvertally:|r |cff7fe08aKeep|r - needed for " .. a .. " (not in your log yet).", 0.8, 0.8, 0.8, true)
    elseif st == "value" then
        local money = (GetCoinTextureString and GetCoinTextureString(a)) or tostring(a)
        tip:AddLine(" ")
        tip:AddLine(("|cffffd24aEvertally:|r No quest needs it, but it is worth %s%s. Keep it or sell it."):format(money, b and " on the auction house" or " at a vendor"), 0.8, 0.8, 0.8, true)
    elseif st == "junk" then
        tip:AddLine(" ")
        tip:AddLine("|cffffd24aEvertally:|r |cffff7a70Not needed|r - " .. a .. ", and it is worth nothing. Safe to delete.", 1, 0.5, 0.45, true)
    end
end

-- every quest item in your bags that nothing needs: { {id, name, count, why, bag, slot}, ... }
function Q.BagUnneeded()
    local out, seen = {}, {}
    local C = _G.C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
    local last = _G.NUM_BAG_SLOTS or 4
    local E = _G.Enum and Enum.BagIndex
    if E and type(E.ReagentBag) == "number" and E.ReagentBag > last then last = E.ReagentBag end
    for bag = 0, last do
        local okN, n = pcall(C.GetContainerNumSlots, bag)
        for slot = 1, (okN and tonumber(n)) or 0 do
            local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
            local id = ok and type(info) == "table" and info.itemID
            if id and not secret(id) then
                local no, why = Q.Unneeded(id)
                if no then
                    if seen[id] then seen[id].count = seen[id].count + (info.stackCount or 1)
                    else
                        local nm = get("Item", id, "name")
                        if C_Item and C_Item.GetItemInfo then local okI, n2 = pcall(C_Item.GetItemInfo, id); if okI and type(n2) == "string" and not secret(n2) then nm = n2 end end
                        local e = { id = id, name = nm or ("item " .. id), count = info.stackCount or 1, why = why, bag = bag, slot = slot, icon = info.iconFileID }
                        seen[id] = e; out[#out + 1] = e
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- tooltip hook (the same safe one the Ledger uses)
local hooked
-- hook the item tooltip once
function Q.Hook()
    if hooked or (ns.Off and ns.Off("tooltip")) then return end
    local TDP, ET = _G.TooltipDataProcessor, _G.Enum and Enum.TooltipDataType
    if not (TDP and TDP.AddTooltipPostCall and ET and ET.Item) then return end
    hooked = true
    TDP.AddTooltipPostCall(ET.Item, function(tooltip, data)
        pcall(function()
            if InCombatLockdown and InCombatLockdown() then return end
            if not (data and data.id) or secret(data.id) then return end
            if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then return end
            Q.TooltipLines(tooltip, data.id)
        end)
    end)
end
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function() Q.Hook(); C_Timer.After(20, buildAll) end)
