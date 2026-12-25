-- Quest log clean-up page: your logged quests sorted into "drop these first" and "keep", with the reason, a Show button
-- (opens the quest in the game's log) and a two-click Drop button. Class and profession quests and hand-ins are always kept.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local C = {}
ns.Clean = C

local ROW_H = 34
local function inCombat() return InCombatLockdown and InCombatLockdown() end

-- abandon a quest (not in combat)
local function abandon(id)
    if inCombat() then ns:Print("Not in combat.") return false end
    local Q = _G.C_QuestLog
    local ok = pcall(function()
        if Q and Q.SetSelectedQuest and Q.SetAbandonQuest and Q.AbandonQuest then
            Q.SetSelectedQuest(id); Q.SetAbandonQuest(); Q.AbandonQuest()
        elseif Q and Q.GetLogIndexForQuestID and _G.SelectQuestLogEntry and _G.SetAbandonQuest and _G.AbandonQuest then
            SelectQuestLogEntry(Q.GetLogIndexForQuestID(id)); SetAbandonQuest(); AbandonQuest()
        else error("no abandon call") end
    end)
    return ok
end

C.checked, C.seen = {}, {}

-- is the quest still in the log?
local function inLog(id)
    local Q = _G.C_QuestLog
    if Q and Q.GetLogIndexForQuestID then
        local ok, i = pcall(Q.GetLogIndexForQuestID, id)
        return ok and type(i) == "number" and i > 0
    end
    return false
end

-- abandon one quest the way the game's own window does it: select, mark, abandon, with a short pause between each
-- (back to back, the game ignores the abandon). Then check the log and try once more if it is still there.
local function abandonSlow(id, done, tries)
    tries = tries or 1
    local Q = _G.C_QuestLog
    if not (Q and Q.SetSelectedQuest and Q.SetAbandonQuest and Q.AbandonQuest) then return done(abandon(id)) end
    pcall(Q.SetSelectedQuest, id)
    C_Timer.After(0.15, function()
        if inCombat() then return done(false) end
        pcall(Q.SetAbandonQuest)
        C_Timer.After(0.15, function()
            pcall(Q.AbandonQuest)
            C_Timer.After(0.6, function()
                if not inLog(id) then return done(true) end
                if tries < 2 then return abandonSlow(id, done, tries + 1) end
                done(false)
            end)
        end)
    end)
end

-- drop every ticked quest, one at a time
function C.DropChecked()
    if inCombat() then ns:Print("Not in combat.") return end
    local ids = {}
    for id, v in pairs(C.checked) do if v then ids[#ids + 1] = id end end
    if #ids == 0 then return end
    local i, n, failed = 0, 0, {}
    -- abandon the next quest in the list
    local function step()
        i = i + 1
        local id = ids[i]
        if not id then
            if #failed == 0 then ns:Print(("Dropped %d quest%s."):format(n, n == 1 and "" or "s"))
            else ns:Print(("Dropped %d. %d would not leave the log (the game refused): %s"):format(n, #failed, table.concat(failed, ", "))) end
            C.checked = {}
            C_Timer.After(0.5, function() C.Refresh() end)
            return
        end
        if not inLog(id) then C.checked[id] = nil; return step() end
        abandonSlow(id, function(ok)
            if ok then n = n + 1; C.checked[id] = nil else failed[#failed + 1] = tostring(id) end
            C.Refresh()
            C_Timer.After(0.2, step)
        end)
    end
    step()
end

-- the quest log clean-up page
function C.Page()
    local rows = {}
    local body, child, summary
    -- a row of the clean-up list (made once, reused)
    local function row(i)
        local r = rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, child)
        r:SetSize(750, ROW_H)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(r); r.bg:SetColorTexture(1, 1, 1, 0.04)
        r.chk = W.Checkbox(r, "", function() return r.q and C.checked[r.q.id] end, function(v) if r.q then C.checked[r.q.id] = v or nil; C.PaintCount() end end)
        r.chk:SetPoint("LEFT", r, "LEFT", 8, 0); r.chk:SetSize(24, 24)
        r.title = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -4); r.title:SetWidth(560); r.title:SetJustifyH("LEFT")
        r.why = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.why:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -19); r.why:SetWidth(560); r.why:SetJustifyH("LEFT"); r.why:SetTextColor(0.65, 0.65, 0.7)
        r.show = W.Button(r, "Show", 60, function() if r.q and ns.Zones then ns.Zones:OpenQuest(r.q.id) end end)
        r.show:SetPoint("RIGHT", r, "RIGHT", -6, 0)
        r:EnableMouse(true)
        r:SetScript("OnMouseUp", function() if r.q then C.checked[r.q.id] = (not C.checked[r.q.id]) or nil; r.chk:Refresh(); C.PaintCount() end end)
        rows[i] = r
        return r
    end

    local heads = {}
    local function head(i, text)
        local h = heads[i]
        if not h then h = W.Header(child, text); heads[i] = h end
        h:SetText(text)
        return h
    end

    function C.Refresh()
        if not child then return end
        local Z = ns.Zones
        local drop, keepN, kept = Z and Z.DropAdvice and Z:DropAdvice()
        for _, r in ipairs(rows) do r:Hide() end
        for _, h in ipairs(heads) do h:Hide() end
        if not drop then summary:SetText("Quest data is not ready yet. Open this page again in a moment."); return end
        local total = #drop + (keepN or 0)
        local nStrong = 0; for _, q in ipairs(drop) do if q.strong then nStrong = nStrong + 1 end end
        summary:SetText(("%d quests in your log: %d to drop, %d your call, %d to keep (on your route, class, or ready to hand in)."):format(total, nStrong, #drop - nStrong, keepN or 0))
        local y, n = -4, 0
        -- place a list of quests under its heading
        local function place(list, isDrop)
            for _, q in ipairs(list) do
                n = n + 1
                local r = row(n)
                r.q = q
                if isDrop and q.strong and C.checked[q.id] == nil and not C.seen[q.id] then C.checked[q.id] = true end
                C.seen[q.id] = true
                r.chk:Refresh()
                r:ClearAllPoints(); r:SetPoint("TOPLEFT", child, "TOPLEFT", 4, y)
                local col = (isDrop and q.strong and "|cffff9a70") or (isDrop and "|cffffd24a") or "|cff7fe08a"
                r.title:SetText(("|cff9a9aa5[%d]|r %s%s|r  |cff8a8a95%s|r"):format(q.lvl or 0, col, q.name or "?", q.zone or ""))
                r.why:SetText(isDrop and q.why or ("Keep: " .. (q.why or "")))
                r:Show()
                y = y - ROW_H - 2
            end
        end
        local strong, weak = {}, {}
        for _, q in ipairs(drop) do if q.strong then strong[#strong + 1] = q else weak[#weak + 1] = q end end
        if #drop > 0 then
            local h = head(1, #strong > 0 and "DROP THESE FIRST" or "NOTHING CLEARLY WORTH DROPPING")
            h:ClearAllPoints(); h:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y); h:Show()
            y = y - 24
            place(strong, true)
            if #weak > 0 then
                y = y - 8
                local hw = head(5, "YOUR CALL (NOT TICKED)"); hw:ClearAllPoints(); hw:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y); hw:Show()
                y = y - 24
                place(weak, true)
            end
        else
            local h = head(1, "NOTHING TO DROP"); h:ClearAllPoints(); h:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y); h:Show()
            y = y - 24
        end
        y = y - 8
        local h2 = head(2, "KEEP"); h2:ClearAllPoints(); h2:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y); h2:Show()
        y = y - 24
        place(kept or {}, false)
        -- quest items in your bags that nothing needs
        local junk = ns.QItems and ns.QItems.BagUnneeded() or {}
        C.junkRows = C.junkRows or {}
        for _, r in ipairs(C.junkRows) do r:Hide() end
        y = y - 8
        local h3 = head(3, #junk > 0 and ("QUEST ITEMS YOU CAN DELETE (" .. #junk .. ")") or "QUEST ITEMS: NOTHING TO DELETE")
        h3:ClearAllPoints(); h3:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y); h3:Show()
        y = y - 24
        for k, it in ipairs(junk) do
            local r = C.junkRows[k]
            if not r then
                r = CreateFrame("Frame", nil, child); r:SetSize(750, 26)
                r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(r); r.bg:SetColorTexture(1, 0.4, 0.3, 0.05)
                r.ic = r:CreateTexture(nil, "ARTWORK"); r.ic:SetSize(22, 22); r.ic:SetPoint("LEFT", r, "LEFT", 8, 0)
                r.t = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); r.t:SetPoint("LEFT", r.ic, "RIGHT", 8, 0); r.t:SetWidth(680); r.t:SetJustifyH("LEFT")
                r:EnableMouse(true)
                r:SetScript("OnEnter", function(self)
                    if not self.it then return end
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    pcall(GameTooltip.SetBagItem, GameTooltip, self.it.bag, self.it.slot)
                    GameTooltip:Show()
                end)
                r:SetScript("OnLeave", function() GameTooltip:Hide() end)
                C.junkRows[k] = r
            end
            r.it = it
            r.ic:SetTexture(it.icon or 134400)
            r.t:SetText(("|cffff9a70%s|r%s  |cff8a8a95%s|r"):format(it.name, it.count > 1 and (" x" .. it.count) or "", it.why))
            r:ClearAllPoints(); r:SetPoint("TOPLEFT", child, "TOPLEFT", 4, y); r:Show()
            y = y - 28
        end
        if #junk > 0 then
            local h4 = head(4, "")
            h4:SetFontObject("GameFontHighlightSmall")
            h4:SetText("|cff9a9aa5Delete these yourself from your bags (an addon is not allowed to delete items).|r")
            h4:ClearAllPoints(); h4:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y - 2); h4:Show()
            y = y - 22
        end
        child:SetHeight(-y + 20)
        -- forget ticks for quests that left the log
        local live = {}
        for _, q in ipairs(drop) do live[q.id] = true end
        for _, q in ipairs(kept or {}) do live[q.id] = true end
        for id in pairs(C.checked) do if not live[id] then C.checked[id] = nil end end
        C.PaintCount()
    end

    return {
        id = "cleanup", title = "Quest log", icon = "log",
        sub = "Your log is full? Tick the quests to drop, then press Drop at the bottom. Suggestions come pre-ticked.",
        help = "Every quest in your log is sorted into drop-first or keep. A quest is suggested for dropping when its zone is not among the next stops of your Level route, when it is well above your level, when it is a dungeon (group) quest, or when it is grey. Class and profession quests and anything you can hand in are always kept. The suggested ones come pre-ticked; tick or untick any row (click the row or the box). The Drop button at the bottom asks once more, then abandons every ticked quest. Show opens a quest in the game's quest log. You can pick an abandoned quest up again later.",
        build = function(b)
            body = b
            summary = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            summary:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -4)
            local rf = W.Button(b, "Refresh", 80, function() C.Refresh() end)
            rf:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -2)
            -- bottom bar: tick helpers and the one button that drops everything ticked
            local bar = CreateFrame("Frame", nil, b)
            bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); bar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0); bar:SetHeight(46)
            local bbg = bar:CreateTexture(nil, "BACKGROUND"); bbg:SetAllPoints(bar); bbg:SetColorTexture(0, 0, 0, 0.45)
            local all = W.Button(bar, "Tick suggested", 120, function()
                local d = ns.Zones and ns.Zones:DropAdvice()
                for _, q in ipairs(d or {}) do if q.strong then C.checked[q.id] = true end end
                C.Refresh()
            end)
            all:SetPoint("LEFT", bar, "LEFT", 8, 0)
            local none = W.Button(bar, "Untick all", 90, function() for id in pairs(C.checked) do C.checked[id] = false end; C.Refresh() end)
            none:SetPoint("LEFT", all, "RIGHT", 8, 0)
            local go = W.Button(bar, "", 240, function(self)
                local n = 0; for _, v in pairs(C.checked) do if v then n = n + 1 end end
                if n == 0 then return end
                if not self.armed then
                    self.armed = true; self:SetLabel(("Click again to drop %d"):format(n))
                    C_Timer.After(3, function() self.armed = false; C.PaintCount() end)
                    return
                end
                self.armed = false
                C.DropChecked()
            end)
            go:SetHeight(32)
            go:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
            local note = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            note:SetPoint("LEFT", none, "RIGHT", 12, 0); note:SetPoint("RIGHT", go, "LEFT", -12, 0); note:SetJustifyH("LEFT")
            note:SetTextColor(0.6, 0.6, 0.65)
            note:SetText("Abandoned quests can be picked up again from the quest giver.")
            function C.PaintCount()
                local n = 0; for _, v in pairs(C.checked) do if v then n = n + 1 end end
                if go.armed then return end
                go:SetLabel(n > 0 and ("Drop %d checked quest%s"):format(n, n == 1 and "" or "s") or "Tick quests to drop")
                if go.SetEnabled then go:SetEnabled(n > 0) end
            end
            local sf = CreateFrame("ScrollFrame", nil, b)
            sf:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -34)
            sf:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 50)
            child = CreateFrame("Frame", nil, sf)
            child:SetSize(770, 100)
            sf:SetScrollChild(child)
            sf:EnableMouseWheel(true)
            sf:SetScript("OnMouseWheel", function(self, delta)
                local max = math.max(0, child:GetHeight() - self:GetHeight())
                local cur = self:GetVerticalScroll() - delta * 60
                if cur < 0 then cur = 0 elseif cur > max then cur = max end
                self:SetVerticalScroll(cur)
            end)
            local ev = CreateFrame("Frame")
            ev:RegisterEvent("QUEST_LOG_UPDATE")
            local due
            ev:SetScript("OnEvent", function()
                if body and body:IsVisible() and not due then due = true; C_Timer.After(0.8, function() due = false; if body:IsVisible() then C.Refresh() end end) end
            end)
        end,
        onShow = function() C.Refresh() end,
        refresh = function() end,
    }
end
