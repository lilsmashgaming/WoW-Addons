-- Diagnostics: the Evertally page (rail > ADDON > Diagnostics, also /et debug) that replaces the old debug window.
--   Capture   : one button that runs every report and saves the result so it can be read without copy and paste
--   Safe mode : switch features that reach into the game's own systems off, one by one, to find what causes an error
--   Reports   : one button per check; the result appears below, selected so Ctrl+C copies it
local ADDON, ns = ...
local W = ns.Widgets
local D = ns.Debug
if not (W and D) then return end

local SAFE_INFO = {
    { "settings", "Game options entry", "Evertally's own entry in the game's Options window." },
    { "tooltip", "Item tooltip lines", "Vendor, craft and auction price lines added to the game's item tooltips." },
    { "itembtn", "Quest item button", "The Compass's click-to-use button for quest items." },
    { "map", "World map features", "Waymarks pins, Compass area drawing and click-to-open-map." },
    { "bindings", "Key borrowing", "Fishing keys such as Space, borrowed while you fish." },
    { "party", "Party reading", "The Compass reading your party's quest progress and group quests." },
    { "tracker", "Hide the game's tracker", "The Compass hiding the game's own quest tracker." },
    { "padscale", "Gamepad bar scaling", "Wayfarer mode's resizing of the game's gamepad bar." },
}

local function offSet()
    local g = ns.db and ns.db.general
    return g and g.off or {}
end

-- true when the switches now differ from what was in force when the game loaded: a reload is needed
local function pendingReload()
    local now, was = offSet(), D.loadOff or {}
    for _, row in ipairs(SAFE_INFO) do
        local k = row[1]
        if (now[k] and true or false) ~= (was[k] and true or false) then return true end
    end
    return false
end

-- the Diagnostics page: save a report for Claude, switch parts off to find a cause, run single checks
function D:Page()
    local box, saveBtn, saveInfo, reloadBtn, note
    local edit, scroll, status
    local checks = {}

    local function card(body, x, y, w, h, title)
        local c = ns.Hub.Card(body, w, h)
        c:SetPoint("TOPLEFT", body, "TOPLEFT", x, y)
        if title then
            local t = W.Header(c, title)
            t:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -9)
        end
        return c
    end

    -- show when a report was last saved and whether a reload is needed
    local function paint()
        local p = ns.db and ns.db.diag
        if saveInfo then
            saveInfo:SetText(p and ("Last saved " .. tostring(p.when) .. ", " .. #p.lines .. " lines.") or "Nothing saved yet.")
        end
        local need = pendingReload()
        if reloadBtn then reloadBtn:SetShown(need) end
        if note then
            note:SetText(need and "|cffe8b34fReload needed:|r the switches changed since the game loaded." or "|cff9a9aa5Changes take effect after a reload.|r")
        end
        for _, cb in ipairs(checks) do if cb.Refresh then cb:Refresh() end end
    end

    -- show report lines in the text box, selected for copying
    local function show(lines)
        edit:SetText(table.concat(lines, "\n"))
        local rows = 2
        for _, l in ipairs(lines) do rows = rows + math.max(1, math.ceil(#l / 96)) end
        edit:SetHeight(math.max(scroll:GetHeight(), rows * 14 + 20))
        scroll:SetVerticalScroll(0)
        edit:SetFocus()
        edit:HighlightText()
        status:SetText(("%d lines. The text is selected: Ctrl+C copies it."):format(#lines))
    end
    D.showLines = show

    return {
        id = "diag", title = "Diagnostics", icon = "dot", sub = "Find out what is going wrong, and send it to Claude without copy and paste.",
        help = "Capture saves every report into Evertally's saved data and reloads the game so the file is written; Claude reads it from your PC. Safe mode switches features off one at a time: if an error stops after you turn one off and reload, that feature is involved. Reports run one check at a time and show the result in the box.",
        build = function(body)
            local LW, RW, GAP = 386, 386, 12

            -- capture
            local top = card(body, 0, -4, LW + RW + GAP, 84)
            local th = W.Header(top, "Capture"); th:SetPoint("TOPLEFT", top, "TOPLEFT", 16, -9)
            saveBtn = W.Button(top, "Save for Claude (reloads)", 250, function() D:SaveForClaude() end)
            saveBtn:SetHeight(40)
            saveBtn:SetPoint("TOPLEFT", top, "TOPLEFT", 16, -32)
            saveBtn:SetTip("Save for Claude", "Runs every report, stores the result in Evertally's saved data and reloads the UI so it is written to disk. Use it right after the problem happens, ideally in the dungeon. Also: /et savediag.")
            saveInfo = W.Label(top, "", "GameFontHighlightSmall")
            saveInfo:SetPoint("LEFT", saveBtn, "RIGHT", 14, 6)
            saveInfo:SetTextColor(0.7, 0.7, 0.74)
            local tl = W.Checkbox(top, "Taint log", function() return D:TaintLogOn() end, function(v)
                ns.db.general.taintLog = v or nil
                if SetCVar then pcall(SetCVar, "taintLog", v and "2" or "0") end
            end)
            tl:SetPoint("TOPRIGHT", top, "TOPRIGHT", -150, -14); tl:SetSize(130, 30); tl.rim:SetSize(22, 22)
            checks[#checks + 1] = tl
            local cd = W.Checkbox(top, "Chat debug", function() return ns.db.general.debug and true or false end, function(v) ns.db.general.debug = v end)
            cd:SetPoint("TOPRIGHT", top, "TOPRIGHT", -16, -14); cd:SetSize(130, 30); cd.rim:SetSize(22, 22)
            checks[#checks + 1] = cd
            local tn = W.Label(top, "Taint log writes Logs\\taint.log. Turn it off when finished: it grows.", "GameFontHighlightSmall")
            tn:SetPoint("BOTTOMRIGHT", top, "BOTTOMRIGHT", -16, 8); tn:SetTextColor(0.55, 0.55, 0.6)

            -- safe mode
            local MH = 300
            local sm = card(body, 0, -96, LW, MH, "Safe mode  |cff9a9aa5untick to switch a feature off, then reload|r")
            for i, row in ipairs(SAFE_INFO) do
                local key = row[1]
                local cb = W.Checkbox(sm, row[2], function() return not offSet()[key] end, function(v)
                    local g = ns.db.general
                    g.off = g.off or {}
                    g.off[key] = (not v) or nil
                    paint()
                end)
                cb:SetPoint("TOPLEFT", sm, "TOPLEFT", 16, -34 - (i - 1) * 26)
                cb:SetSize(LW - 32, 24)
                cb.rim:SetSize(18, 18)
                if cb.SetTip then cb:SetTip(row[2], row[3]) end
                checks[#checks + 1] = cb
            end
            local y = -34 - 8 * 26 - 4
            local alloff = W.Button(sm, "Turn all off", 110, function()
                local g = ns.db.general; g.off = {}
                for _, r in ipairs(SAFE_INFO) do g.off[r[1]] = true end
                paint()
            end)
            alloff:SetHeight(26); alloff:SetPoint("TOPLEFT", sm, "TOPLEFT", 16, y)
            local allon = W.Button(sm, "Restore all", 110, function() ns.db.general.off = {}; paint() end)
            allon:SetHeight(26); allon:SetPoint("LEFT", alloff, "RIGHT", 8, 0)
            reloadBtn = W.Button(sm, "Reload now", 110, function() if ReloadUI then ReloadUI() end end)
            reloadBtn:SetHeight(26); reloadBtn:SetPoint("LEFT", allon, "RIGHT", 8, 0)
            note = W.Label(sm, "", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", sm, "TOPLEFT", 16, y - 32); note:SetWidth(LW - 32); note:SetJustifyH("LEFT")

            -- reports
            local rp = card(body, LW + GAP, -96, RW, MH, "Reports")
            local entries = { { "Everything", "all" } }
            for _, r in ipairs(D.REPORTS) do entries[#entries + 1] = { r[1], r[2] } end
            local per = math.ceil(#entries / 2)
            for i, e in ipairs(entries) do
                local col, rowi = math.floor((i - 1) / per), (i - 1) % per
                local b = W.Button(rp, e[1], 172, function() show(D:Collect(e[2])) end)
                b:SetHeight(26)
                b:SetPoint("TOPLEFT", rp, "TOPLEFT", 16 + col * 182, -34 - rowi * 30)
            end

            -- result
            local RY = -96 - MH - 8
            local res = card(body, 0, RY, LW + RW + GAP, 588 + RY)
            scroll = CreateFrame("ScrollFrame", nil, res)
            scroll:SetPoint("TOPLEFT", res, "TOPLEFT", 14, -12)
            scroll:SetPoint("BOTTOMRIGHT", res, "BOTTOMRIGHT", -14, 26)
            local bg = scroll:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(scroll); bg:SetColorTexture(0.03, 0.03, 0.05, 0.7)
            edit = CreateFrame("EditBox", nil, scroll)
            edit:SetMultiLine(true); edit:SetAutoFocus(false)
            edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
            edit:SetWidth(740); edit:SetTextInsets(6, 6, 6, 6)
            edit:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
            scroll:SetScrollChild(edit)
            scroll:EnableMouseWheel(true)
            scroll:SetScript("OnMouseWheel", function(self, delta)
                local cur = self:GetVerticalScroll()
                local max = math.max(0, edit:GetHeight() - self:GetHeight())
                self:SetVerticalScroll(math.min(max, math.max(0, cur - delta * 42)))
            end)
            status = W.Label(res, "Pick a report above. The result appears here.", "GameFontHighlightSmall")
            status:SetPoint("BOTTOMLEFT", res, "BOTTOMLEFT", 16, 8); status:SetTextColor(0.6, 0.6, 0.66)
            paint()
        end,
        refresh = function() paint() end,
        onShow = function()
            paint()
            local want = D.want
            D.want = nil
            if want and edit then show(D:Collect(want)) end
        end,
    }
end
