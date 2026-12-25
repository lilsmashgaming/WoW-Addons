-- Evertally debug panel: /et debug.  Buttons run the checks; the result is selected so Ctrl+C copies it.
local ADDON, ns = ...
local W = ns.Widgets
local Art = ns.Art
local D = {}
ns.Debug = D

local ERR_MAX = 200
D.errors = {}
D.anyErrors = {}           -- every Lua error this session from any addon, counted (newest last), for the saved diagnostic

-- A short trail of the moments Evertally changes gear, macros, key bindings or game settings (the only things that make the game
-- fire action-bar events from inside Evertally's own code). Times match the lines in Logs\taint.log, so a taint line can be tied to an action.
local TRAIL_MAX = 60
D.trail = {}
function ns.Trail(msg)
    local t = D.trail
    if #t >= TRAIL_MAX then table.remove(t, 1) end
    local combat = InCombatLockdown and InCombatLockdown() and "combat" or "calm"
    t[#t + 1] = ("%s [%s] %s"):format(date and date("%H:%M:%S") or "?", combat, tostring(msg))
end

function D:TrailReport()
    local L = { "Evertally actions that can set off game action-bar events (newest last). Match the time against Logs\\taint.log.",
        "Taint log: " .. (self:TaintLogOn() and "ON" or "off") }
    if #self.trail == 0 then L[#L + 1] = "(nothing recorded yet this session)" end
    for _, l in ipairs(self.trail) do L[#L + 1] = l end
    return L
end

-- text that is safe to show in an edit box: no hidden values, colour codes, textures or links
local function clean(s)
    -- the game hides some strings from addons ("secret" values); they cannot be searched or edited, so show a stand-in
    if issecretvalue and issecretvalue(s) then return "(hidden by the game)" end
    s = tostring(s or "")
    if issecretvalue and issecretvalue(s) then return "(hidden by the game)" end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
    -- a lone "|" in an edit box starts a formatting code and can blank the whole box; "||" shows as one "|"
    s = s:gsub("|", "||")
    return s
end
D.Clean = clean

local function yn(v) return v and "yes" or "NO" end

-- Who has written into the game's own tables? issecurevariable names the addon that last touched a variable. Blizzard code that reads
-- something an addon wrote runs "tainted" and then cannot read hidden values (the "secret values ... untainted execution" error).
local SCAN_TABLES = { "GameTooltip", "TooltipDataProcessor", "TooltipUtil", "C_TooltipInfo", "Enum", "StaticPopupDialogs", "UISpecialFrames", "SlashCmdList",
    "Settings", "UIParent", "WorldFrame", "TooltipDataHandlerMixin", "GameTooltipDataMixin", "UNIT_POPUP", "CompactUnitFrame", "UnitPopupManager" }
-- list global variables that addons have overwritten (a common cause of the game blocking actions)
function D:TaintScan()
    local L = {}
    if not issecurevariable then return { "issecurevariable is not available on this client." } end
    local byAddon = {}
    local function check(t, k)
        local ok, secure, by = pcall(issecurevariable, t, k)
        if ok and secure == false then return by or "?" end
    end
    for k in pairs(_G) do
        if type(k) == "string" then
            local by = check(nil, k)
            if by then
                byAddon[by] = byAddon[by] or {}
                byAddon[by][#byAddon[by] + 1] = k
            end
        end
    end
    local names = {}
    for by in pairs(byAddon) do names[#names + 1] = by end
    table.sort(names)
    L[#L + 1] = "Globals written by addons (count per addon):"
    for _, by in ipairs(names) do L[#L + 1] = ("  %s: %d"):format(by, #byAddon[by]) end
    local mine = byAddon["Evertally"] or {}
    table.sort(mine)
    if #mine > 0 then
        L[#L + 1] = "Evertally globals: " .. table.concat(mine, ", ", 1, math.min(#mine, 80))
    end
    L[#L + 1] = ""
    L[#L + 1] = "Entries inside the game's own tables that an addon wrote (table.key = addon):"
    local any = false
    for _, tn in ipairs(SCAN_TABLES) do
        local t = _G[tn]
        if type(t) == "table" then
            local n = 0
            local okp = pcall(function()
                for k in pairs(t) do
                    if (type(k) == "string" or type(k) == "number") then
                        local by = check(t, k)
                        if by then
                            n = n + 1; any = true
                            if n <= 25 then L[#L + 1] = ("  %s.%s = %s"):format(tn, tostring(k), by) end
                        end
                    end
                end
            end)
            if n > 25 then L[#L + 1] = ("  %s: ... and %d more"):format(tn, n - 25) end
        end
    end
    if not any then L[#L + 1] = "  (none found in the tables checked)" end
    return L
end

-- remember Lua errors that mention Evertally (the previous handler still runs, so nothing is hidden)
-- taint logging: writes Logs\taint.log so "action blocked" errors can be traced. Remembered and re-applied at login.
function D:ApplyTaintLog()
    if not (SetCVar and ns.db and ns.db.general) then return end
    if ns.db.general.taintLog then pcall(SetCVar, "taintLog", "2") end
end

function D:TaintLogOn()
    local v = GetCVar and GetCVar("taintLog")
    return v ~= nil and v ~= "0"
end

-- errors and blocked actions kept in the saved data, so they are still there after a reload (or after the game
-- offers to turn Evertally off). The newest 40, with the date.
function D:Keep(kind, text, stack)
    if not ns.db then return end
    local L = type(ns.db.errlog) == "table" and ns.db.errlog or {}
    ns.db.errlog = L
    local now = date and date("%Y-%m-%d %H:%M:%S") or "?"
    local last = L[#L]
    if last and last.text == text then last.count = (last.count or 1) + 1; last.last = now; return end
    L[#L + 1] = { when = now, kind = kind, text = tostring(text):sub(1, 1500), stack = stack and tostring(stack):sub(1, 6000) or nil,
        version = ns.version, client = (GetBuildInfo and select(1, GetBuildInfo())) or "?" }
    while #L > 40 do table.remove(L, 1) end
end

-- set up error capture: blocked actions and Lua errors are kept in the saved variables with a stack
function D:Install()
    self:ApplyTaintLog()
    -- the game's "Evertally has been blocked from an action" (the box that offers to disable it): which call, from where
    if not self.blockWatch then
        self.blockWatch = CreateFrame("Frame")
        pcall(self.blockWatch.RegisterEvent, self.blockWatch, "ADDON_ACTION_BLOCKED")
        pcall(self.blockWatch.RegisterEvent, self.blockWatch, "ADDON_ACTION_FORBIDDEN")
        pcall(self.blockWatch.RegisterEvent, self.blockWatch, "MACRO_ACTION_BLOCKED")
        self.blockWatch:SetScript("OnEvent", function(_, event, addon, func)
            pcall(D.Keep, D, event, ("%s: %s tried %s"):format(event, tostring(addon), tostring(func)), debugstack and debugstack(3, 60, 0))
            if D.TaintScan and tostring(addon) == ADDON then
                local okS, lines = pcall(D.TaintScan, D)
                if okS then pcall(D.Keep, D, "taintscan", table.concat(lines, "\n")) end
            end
        end)
    end
    if self.installed or not (seterrorhandler and geterrorhandler) then return end
    self.installed = true
    local old = geterrorhandler()
    seterrorhandler(function(msg)
        local m = tostring(msg)
        pcall(function()
            local key = m:sub(1, 300)
            for _, e in ipairs(D.anyErrors) do
                if e.key == key then e.count = e.count + 1; e.last = date and date("%H:%M:%S") or "?"; return end
            end
            if #D.anyErrors >= 15 then table.remove(D.anyErrors, 1) end
            D.anyErrors[#D.anyErrors + 1] = { key = key, text = m:sub(1, 1800), count = 1, first = date and date("%H:%M:%S") or "?", last = date and date("%H:%M:%S") or "?" }
        end)
        if not D.scanned and m:find("untainted execution", 1, true) and D.TaintScan then
            -- the game's secret-values error: take the taint scan right now, while it is still true, so the Errors report carries it
            D.scanned = true
            local okS, lines = pcall(D.TaintScan, D)
            if okS then
                D.errors[#D.errors + 1] = ("[%s] secret-values error seen; taint scan follows"):format(date and date("%H:%M:%S") or "?")
                for _, l in ipairs(lines) do D.errors[#D.errors + 1] = l end
            end
        end
        if m:find("Evertally", 1, true) or m:find("untainted execution", 1, true) or m:find("secret", 1, true) then
            pcall(D.Keep, D, "error", m, debugstack and debugstack(3, 60, 0))
        end
        if m:find("Evertally", 1, true) then
            local n = #D.errors
            if n >= ERR_MAX then table.remove(D.errors, 1) end
            D.errors[#D.errors + 1] = ("[%s] %s"):format(date and date("%H:%M:%S") or "?", m)
        end
        if old then return old(msg) end
    end)
end

---------------------------------------------------------------------
-- Reports (each returns a list of lines)
---------------------------------------------------------------------
function D:Environment()
    local L = {}
    local function add(s) L[#L + 1] = s end
    add(("Evertally v%s"):format(tostring(ns.version)))
    if GetBuildInfo then
        local ok, v, b, d, toc = pcall(GetBuildInfo)
        if ok then add(("Client %s build %s (%s), interface %s"):format(tostring(v), tostring(b), tostring(d), tostring(toc))) end
    end
    add(("Player: %s %s level %s, %s"):format(tostring(UnitRace and select(2, UnitRace("player"))), tostring(UnitClass and select(2, UnitClass("player"))),
        tostring(UnitLevel and UnitLevel("player")), tostring(UnitFactionGroup and UnitFactionGroup("player"))))
    local mods = {}
    for _, id in ipairs(ns.moduleOrder or {}) do
        local m = ns.modules[id]
        mods[#mods + 1] = id .. (m.enabled and "=on" or "=off")
    end
    add("Modules: " .. table.concat(mods, ", "))
    add(("Optional addons: QuestieDB %s, Questie %s, TomTom %s"):format(yn(_G.LibQuestieDB or _G.QuestieDB), yn(_G.Questie), yn(_G.TomTom)))
    add(("Blizzard frames: WorldMapFrame %s, QuestFrame %s, GossipFrame %s, FlightMapFrame/TaxiFrame %s"):format(
        yn(_G.WorldMapFrame), yn(_G.QuestFrame), yn(_G.GossipFrame), yn(_G.TaxiFrame)))
    add(("Map APIs: C_Map %s, GetWorldPosFromMapPos %s, SetUserWaypoint %s, GetMapWorldSize %s"):format(
        yn(_G.C_Map), yn(C_Map and C_Map.GetWorldPosFromMapPos), yn(C_Map and C_Map.SetUserWaypoint), yn(C_Map and C_Map.GetMapWorldSize)))
    local H = ns.Handy
    if H and H.db then add(("Waymarks notes: %d shared, %d this character"):format(#H:List("shared"), #H:List("char"))) end
    add(("Lua errors captured this session: %d"):format(#D.errors))
    if ns.lastError then add("Last Evertally error: " .. clean(ns.lastError)) end
    return L
end

function D:WaymarksReport()
    local H = ns.Handy
    if not (H and H.Probe) then return { "Waymarks is not loaded." } end
    local ok, L = pcall(H.Probe, H)
    return ok and L or { "Waymarks probe failed: " .. tostring(L) }
end

function D:TalkReport()
    local T = ns.Talk
    if not (T and T.Probe) then return { "Talk is not loaded." } end
    local ok, L = pcall(T.Probe, T)
    return ok and L or { "Talk probe failed: " .. tostring(L) }
end

function D:NextReport()
    local N = ns.NextUp
    if not (N and N.Probe) then return { "Quest Compass is not loaded." } end
    local ok, L = pcall(N.Probe, N)
    return ok and L or { "Quest Compass probe failed: " .. tostring(L) }
end

function D:PerfReport()
    local L = ns.Perf and ns.Perf.Lines() or { "Performance meter is not loaded." }
    L[#L + 1] = "Meaning: 'avg' is the cost of one run, 'total' what it has cost since login. Near-zero total on a job means it hardly runs."
    L[#L + 1] = "To measure a busy minute: do your normal questing for a few minutes, then run this report again."
    return L
end

function D:TravelReport()
    local T = ns.Zones and ns.Zones.Travel
    if not (T and T.DebugLines) then return { "Zone Guide / travel is not loaded." } end
    local ok, L = pcall(T.DebugLines, T)
    return ok and L or { "Travel report failed: " .. tostring(L) }
end

function D:FishingReport()
    local F = ns.Fishing
    if not (F and F.Report) then return { "Fishing is not loaded." } end
    local ok, L = pcall(F.Report, F)
    return ok and L or { "Fishing report failed: " .. tostring(L) }
end

-- what this client offers for the game's own Statistics sheet (names only, plus a few read-only calls)
function D:StatsReport()
    local L = {}
    local function add(t) L[#L + 1] = t end
    add("Statistics / achievement functions in this client:")
    local names = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and (k:find("Statistic") or k:find("^GetCategory") or k:find("^GetAchievement") or k:find("^GetNumCompletedAchievements") or k:find("^GetTotalAchievement")) and type(v) == "function" then names[#names + 1] = k end
    end
    table.sort(names)
    add("  " .. (#names > 0 and table.concat(names, ", ") or "none"))
    for _, nsn in ipairs({ "C_AchievementInfo", "C_Statistic", "C_Statistics" }) do
        local t = _G[nsn]
        if type(t) == "table" then
            local ks = {}
            for k in pairs(t) do ks[#ks + 1] = k end
            table.sort(ks)
            add("  " .. nsn .. ": " .. table.concat(ks, ", "))
        end
    end
    add("Character window tabs:")
    for i = 1, 10 do
        local t = _G["CharacterFrameTab" .. i]
        if t then add(("  tab %d: %s  (%s)"):format(i, tostring(t.GetText and t:GetText()), tostring(t.GetName and t:GetName()))) end
    end
    if GetStatisticsCategoryList then
        local ok, list = pcall(GetStatisticsCategoryList)
        add("GetStatisticsCategoryList: " .. (ok and type(list) == "table" and (#list .. " categories") or tostring(list)))
        if ok and type(list) == "table" then
            for i, id in ipairs(list) do
                local okC, name, parent, flags = pcall(GetCategoryInfo, id)
                local okN, num = pcall(GetCategoryNumAchievements, id)
                add(("  category %s: %s (parent %s) entries %s"):format(tostring(id), okC and tostring(name) or "?", okC and tostring(parent) or "?", okN and tostring(num) or "?"))
            end
        end
    end
    -- a few sample entries: what GetAchievementInfo(category, index) and GetStatistic(id) return
    if GetStatisticsCategoryList and GetAchievementInfo and GetStatistic then
        local okL, list = pcall(GetStatisticsCategoryList)
        local shown = 0
        for _, id in ipairs(okL and list or {}) do
            local okC, name = pcall(GetCategoryInfo, id)
            if okC and (name == "Wealth" or name == "Secondary Skills") and shown < 2 then
                shown = shown + 1
                for i = 1, 4 do
                    local r = { pcall(GetAchievementInfo, id, i) }
                    local parts = {}
                    for k = 2, math.min(#r, 12) do parts[#parts + 1] = tostring(r[k]):sub(1, 40) end
                    local ach = r[2]
                    local okS, val = pcall(GetStatistic, ach)
                    add(("  sample %s #%d: %s  =>  GetStatistic(%s) = %s"):format(tostring(name), i, table.concat(parts, " | "), tostring(ach), okS and tostring(val) or "error"))
                end
            end
        end
    end
    for _, nm in ipairs({ "StatsFrame", "CharacterStatsFrame", "AchievementFrame", "StatisticsFrame", "PaperDollFrame", "CharacterStatisticsFrame" }) do
        local f = _G[nm]
        add(("frame %s: %s"):format(nm, f and (f.IsShown and f:IsShown() and "shown" or "exists") or "no"))
    end
    -- any frame whose name mentions Statistic
    local fr = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and k:find("Statistic") and type(v) == "table" and v.GetObjectType and not k:find("^Evertally") then fr[#fr + 1] = k end
        if #fr > 40 then break end
    end
    table.sort(fr)
    add("frames named *Statistic*: " .. (#fr > 0 and table.concat(fr, ", ") or "none"))
    return L
end

function D:AuctionReport()
    local A = ns.Auction
    if not (A and A.Probe) then return { "Auctions is not loaded." } end
    local ok, L = pcall(A.Probe, A)
    return ok and L or { "Auctions probe failed: " .. tostring(L) }
end

-- Group Finder events we simply count since login (passive: we only listen, we never act on them)
local LFG_EVENTS = { "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_RESULT_UPDATED", "LFG_LIST_SEARCH_FAILED", "LFG_LIST_APPLICANT_LIST_UPDATED",
    "LFG_LIST_APPLICANT_UPDATED", "LFG_LIST_ACTIVE_ENTRY_UPDATE", "LFG_LIST_APPLICATION_STATUS_UPDATED", "LFG_LIST_AVAILABILITY_UPDATE",
    "LFG_LIST_ENTRY_CREATION_FAILED", "LFG_LIST_ENTRY_EXPIRED_TOO_MANY_PLAYERS", "LFG_LIST_ENTRY_EXPIRED_TIMEOUT", "LFG_LIST_JOINED_GROUP",
    "LFG_LIST_ROLE_UPDATE", "GROUP_ROSTER_UPDATE", "PARTY_INVITE_REQUEST" }
D.lfgEvents = D.lfgEvents or {}
do
    local fr = CreateFrame("Frame")
    D.lfgEventFrame = fr
    for _, e in ipairs(LFG_EVENTS) do
        if pcall(fr.RegisterEvent, fr, e) then D.lfgEvents[e] = { n = 0, t = 0 } end
    end
    fr:SetScript("OnEvent", function(_, e)
        local r = D.lfgEvents[e]
        if r then r.n = r.n + 1; r.t = (GetTime and GetTime()) or 0 end
    end)
end

-- What the client lets an addon do with the game's Group Finder (read-only: it never searches, lists or applies for you)
function D:GroupFinderReport()
    local L = {}
    local function add(x) L[#L + 1] = x end
    local function safe(v) return not (_G.issecretvalue and issecretvalue(v)) end
    -- one value as short, readable text for a report
    local function show(v)
        if not safe(v) then return "<secret>" end
        local t = type(v)
        if t == "string" then return v == "" and "(empty)" or (#v > 70 and (v:sub(1, 67) .. "...") or v) end
        if t == "table" then
            local n = 0
            for _ in pairs(v) do n = n + 1 end
            return "table(" .. n .. ")"
        end
        return tostring(v)
    end
    local function sortedKeys(t) local k = {} for key in pairs(t) do k[#k + 1] = tostring(key) end table.sort(k) return k end
    -- every field of a table with its value, skipping nothing
    local function fields(t, indent, only)
        for _, k in ipairs(sortedKeys(t)) do
            local v = t[k]
            if v == nil then v = t[tonumber(k)] end
            if not only or only[k] then add(("%s%s = %s"):format(indent, k, show(v))) end
        end
    end
    local function pc(fn, ...) if type(fn) ~= "function" then return false end return pcall(fn, ...) end

    add("Group Finder probe. Nothing here searches, lists you, or applies to anything.")
    add(("namespaces: C_LFGList %s, C_LFGInfo %s, C_PartyInfo %s, C_ChatInfo %s"):format(yn(_G.C_LFGList), yn(_G.C_LFGInfo), yn(_G.C_PartyInfo), yn(_G.C_ChatInfo)))
    add(("frames: LFGListFrame %s, LFGParentFrame %s, LFDParentFrame %s, PVEFrame %s, GroupFinderFrame %s, LookingForGroupFrame %s"):format(
        yn(_G.LFGListFrame), yn(_G.LFGParentFrame), yn(_G.LFDParentFrame), yn(_G.PVEFrame), yn(_G.GroupFinderFrame), yn(_G.LookingForGroupFrame)))
    local C = _G.C_LFGList
    if type(C) ~= "table" then
        add("C_LFGList is absent, so the game's Group Finder cannot be read this way. Other globals that mention LFG:")
        local names = {}
        for k, v in pairs(_G) do if type(k) == "string" and k:find("^LFG") and type(v) == "function" then names[#names + 1] = k end end
        table.sort(names)
        add(#names > 0 and table.concat(names, ", ", 1, math.min(#names, 60)) or "none")
        return L
    end
    local names = {}
    for k, v in pairs(C) do if type(v) == "function" then names[#names + 1] = k end end
    table.sort(names)
    add(("C_LFGList has %d functions"):format(#names))

    ---------------------------------------------------------------- what the game says about itself
    add("")
    add("== The game's own answers ==")
    for _, fn in ipairs({ "IsPremadeGroupFinderEnabled", "IsPlayerAuthenticatedForLFG", "HasActivityList", "GetPremadeGroupFinderStyle", "GetNumApplicants", "GetNumApplications", "HasActiveEntryInfo" }) do
        local ok, v = pc(C[fn])
        if type(C[fn]) == "function" then add(("%s() = %s"):format(fn, ok and show(v) or "call failed")) end
    end
    if type(C.GetAvailableRoles) == "function" then
        local ok, t, h, d = pc(C.GetAvailableRoles)
        add(("GetAvailableRoles() = tank %s, healer %s, dps %s"):format(ok and show(t) or "?", ok and show(h) or "?", ok and show(d) or "?"))
    end
    if type(C.GetAvailableLanguageSearchFilter) == "function" then
        local ok, v = pc(C.GetAvailableLanguageSearchFilter)
        add("language filters: " .. (ok and type(v) == "table" and (function() local o = {} for k, x in pairs(v) do o[#o + 1] = tostring(k) .. "=" .. tostring(x) end table.sort(o) return table.concat(o, " ") end)() or "none"))
    end
    local mp = { "C_PartyInfo.InviteUnit", "C_PartyInfo.ConfirmInviteUnit", "C_PartyInfo.GetActiveCategories", "C_ChatInfo.SendAddonMessage", "C_ChatInfo.RegisterAddonMessagePrefix",
        "C_ChatInfo.IsAddonMessagePrefixRegistered", "C_ChatInfo.SendAddonMessageLogged", "C_ChatInfo.GetChannelInfoFromIdentifier" }
    local mh = {}
    for _, path in ipairs(mp) do
        local ns_, fn = path:match("^(.-)%.(.+)$")
        mh[#mh + 1] = fn .. (type(_G[ns_]) == "table" and type(_G[ns_][fn]) == "function" and "=yes" or "=NO")
    end
    add("party and messaging: " .. table.concat(mh, ", "))

    ---------------------------------------------------------------- categories and activities
    add("")
    add("== Categories and activities ==")
    local cats
    if type(C.GetAvailableCategories) == "function" then
        local ok, c = pc(C.GetAvailableCategories)
        if ok and type(c) == "table" then cats = c end
    end
    local sampleInfo
    for _, cid in ipairs(cats or {}) do
        local nm
        if type(C.GetLfgCategoryInfo) == "function" then
            local ok, info = pc(C.GetLfgCategoryInfo, cid)
            if ok and type(info) == "table" then nm = info.name; if not D.lfgCatFields then D.lfgCatFields = sortedKeys(info) end end
        end
        local ok, acts = pc(C.GetAvailableActivities, cid)
        acts = ok and type(acts) == "table" and acts or {}
        add(("category %s %s: %d activities"):format(tostring(cid), nm and safe(nm) and tostring(nm) or "", #acts))
        if cid ~= 118 then
            local line = {}
            for _, aid in ipairs(acts) do
                local okI, info = pc(C.GetActivityInfoTable, aid)
                if okI and type(info) == "table" then
                    sampleInfo = sampleInfo or info
                    local nmA = info.fullName or info.shortName or "?"
                    local lv = (info.minLevel and info.minLevel > 0) and (" L" .. info.minLevel .. (info.maxLevel and info.maxLevel > 0 and ("-" .. info.maxLevel) or "")) or ""
                    line[#line + 1] = ("%s=%s%s"):format(tostring(aid), safe(nmA) and tostring(nmA) or "?", lv)
                else line[#line + 1] = tostring(aid) end
                if #line == 8 then add("   " .. table.concat(line, "; ")); line = {} end
            end
            if #line > 0 then add("   " .. table.concat(line, "; ")) end
        end
        if type(C.GetAvailableActivityGroups) == "function" then
            local okG, groups = pc(C.GetAvailableActivityGroups, cid)
            if okG and type(groups) == "table" then add(("   activity groups: %d"):format(#groups)) end
        end
    end
    if D.lfgCatFields then add("category info fields: " .. table.concat(D.lfgCatFields, ", ")) end
    if sampleInfo then add("activity info fields: " .. table.concat(sortedKeys(sampleInfo), ", ")) end

    ---------------------------------------------------------------- quests in your log
    add("")
    add("== Your quest log against the game's quest groups ==")
    local QL = _G.C_QuestLog
    if QL and QL.GetNumQuestLogEntries and QL.GetInfo and type(C.GetActivityIDForQuestID) == "function" then
        local okN, n = pcall(QL.GetNumQuestLogEntries)
        local shown, withAct = 0, 0
        for i = 1, (okN and tonumber(n) or 0) do
            local okI, info = pcall(QL.GetInfo, i)
            if okI and type(info) == "table" and not info.isHeader and info.questID and safe(info.questID) then
                local okA, act = pc(C.GetActivityIDForQuestID, info.questID)
                local okC, can = pc(C.CanCreateQuestGroup, info.questID)
                shown = shown + 1
                if okA and act and act ~= 0 then withAct = withAct + 1 end
                add(("   [%s] %s: activity %s, can create group %s"):format(tostring(info.questID), safe(info.title) and tostring(info.title) or "?",
                    okA and tostring(act) or "error", okC and tostring(can) or "error"))
            end
        end
        add(("%d quests in your log, %d have a quest-group activity"):format(shown, withAct))
    else add("quest log or GetActivityIDForQuestID unavailable") end

    ---------------------------------------------------------------- search results held right now
    add("")
    add("== Listings the game holds right now (open the Group Finder and press Search first) ==")
    if type(C.GetSearchResults) == "function" then
        local ok, n, results = pc(C.GetSearchResults)
        local list = ok and ((type(n) == "table" and n) or (type(results) == "table" and results)) or {}
        local count = ok and ((type(n) == "number" and n) or #list) or 0
        add(("%s listings held"):format(ok and tostring(count) or "call failed"))
        local maxName, maxComment, withComment = 0, 0, 0
        for idx, id in ipairs(list) do
            local o2, info = pc(C.GetSearchResultInfo, id)
            if o2 and type(info) == "table" then
                if type(info.name) == "string" and safe(info.name) then maxName = math.max(maxName, #info.name) end
                if type(info.comment) == "string" and safe(info.comment) then
                    maxComment = math.max(maxComment, #info.comment)
                    if #info.comment > 0 then withComment = withComment + 1 end
                end
                if idx <= 6 then
                    add(("-- listing %s"):format(tostring(id)))
                    if idx == 1 then fields(info, "   ")
                    else
                        add(("   name = %s | comment = %s | leader = %s | members = %s | age = %s | autoAccept = %s | crossFaction = %s | faction = %s | ilvl = %s"):format(
                            show(info.name), show(info.comment), show(info.leaderName), show(info.numMembers), show(info.age), show(info.autoAccept),
                            show(info.crossFactionListing), show(info.leaderFactionGroup), show(info.requiredItemLevel)))
                    end
                    if type(info.activityIDs) == "table" then
                        local an = {}
                        for _, aid in ipairs(info.activityIDs) do
                            local okA, ai = pc(C.GetActivityInfoTable, aid)
                            an[#an + 1] = tostring(aid) .. ":" .. ((okA and type(ai) == "table" and safe(ai.fullName)) and tostring(ai.fullName) or "?")
                        end
                        add("   activities: " .. table.concat(an, "; "))
                    end
                    local oc, c1, c2, c3 = pc(C.GetSearchResultMemberCounts, id)
                    if oc then add(("   member counts: %s"):format(type(c1) == "table" and (function() local o = {} for k, v in pairs(c1) do o[#o + 1] = tostring(k) .. "=" .. show(v) end table.sort(o) return table.concat(o, ", ") end)() or (show(c1) .. "," .. show(c2) .. "," .. show(c3)))) end
                    if idx == 1 then
                        local ol, li = pc(C.GetSearchResultLeaderInfo, id)
                        if ol and type(li) == "table" then add("   leader info fields:"); fields(li, "      ") end
                        local op, pi = pc(C.GetSearchResultPlayerInfo, id, 1)
                        if op and type(pi) == "table" then add("   first member fields:"); fields(pi, "      ") end
                        local oe, ee = pc(C.GetSearchResultEncounterInfo, id)
                        if oe then add("   encounter info: " .. show(ee)) end
                    end
                end
            end
        end
        add(("longest title seen: %d characters, longest comment seen: %d characters, %d of %d listings have a comment"):format(maxName, maxComment, withComment, count))
    end

    ---------------------------------------------------------------- your own listing and applicants
    add("")
    add("== Your own listing ==")
    local oe, entry = pc(C.GetActiveEntryInfo)
    if oe and type(entry) == "table" then
        add("you are listed:")
        fields(entry, "   ")
        local oa, apps = pc(C.GetApplicants)
        if oa and type(apps) == "table" then
            add(("applicants: %d"):format(#apps))
            for i, aid in ipairs(apps) do
                if i > 3 then break end
                local o1, ai = pc(C.GetApplicantInfo, aid)
                if o1 and type(ai) == "table" then add("   applicant " .. tostring(aid) .. ":"); fields(ai, "      ") end
                local o2, mi = pc(C.GetApplicantMemberInfo, aid, 1)
                if o2 then add("      member 1: " .. (type(mi) == "table" and table.concat(sortedKeys(mi), ", ") or show(mi))) end
            end
        end
    else add("not listed (list a group in the game, then run this again to see the applicant fields)") end
    local oap, apps2 = pc(C.GetApplications)
    add("your applications: " .. (oap and type(apps2) == "table" and #apps2 or "?"))

    ---------------------------------------------------------------- events
    add("")
    add("== Group Finder events seen since login ==")
    local ev = {}
    for _, e in ipairs(LFG_EVENTS) do
        local r = D.lfgEvents[e]
        if r then ev[#ev + 1] = ("%s x%d"):format(e, r.n) else ev[#ev + 1] = e .. " (not an event here)" end
    end
    add(table.concat(ev, "; "))

    ---------------------------------------------------------------- globals, constants
    add("")
    add("== Other things the game publishes ==")
    local consts = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and type(v) == "number" and safe(v) and k:find("LFG") then consts[#consts + 1] = k .. "=" .. v end
    end
    table.sort(consts)
    add("LFG numbers: " .. (#consts > 0 and table.concat(consts, ", ", 1, math.min(#consts, 40)) or "none"))
    local gl = {}
    for k, v in pairs(_G) do if type(k) == "string" and type(v) == "function" and (k:find("^LFGList") or k:find("^LFG_")) then gl[#gl + 1] = k end end
    table.sort(gl)
    add(("global LFG list functions: %d%s"):format(#gl, #gl > 0 and (": " .. table.concat(gl, ", ", 1, math.min(#gl, 50))) or ""))
    add("all C_LFGList functions: " .. table.concat(names, ", "))
    return L
end

-- saved errors and blocked actions (kept across reloads) followed by this session's errors
function D:ErrorReport()
    local L = {}
    local kept = ns.db and ns.db.errlog
    if type(kept) == "table" and #kept > 0 then
        L[#L + 1] = ("Saved errors and blocked actions (kept across reloads, newest last, %d):"):format(#kept)
        for _, e in ipairs(kept) do
            L[#L + 1] = ("[%s] v%s client %s %s%s: %s"):format(e.when or "?", tostring(e.version), tostring(e.client), e.kind or "?", (e.count or 1) > 1 and (" x" .. e.count) or "", e.text or "")
            if e.stack then L[#L + 1] = "    " .. e.stack:gsub("\n", "\n    ") end
        end
        L[#L + 1] = ""
    end
    if #self.errors == 0 then L[#L + 1] = "No Evertally Lua errors captured since login."
    else
        L[#L + 1] = ("%d Lua error(s) naming Evertally captured since login:"):format(#self.errors)
        for _, e in ipairs(self.errors) do L[#L + 1] = e end
    end
    L[#L + 1] = ""
    L[#L + 1] = "Every Lua error from any addon this session (counted, newest last):"
    if #self.anyErrors == 0 then L[#L + 1] = "  (none)" end
    for _, e in ipairs(self.anyErrors) do
        L[#L + 1] = ("  x%d  first %s  last %s"):format(e.count, e.first, e.last)
        for line in tostring(e.text):gmatch("[^\n]+") do L[#L + 1] = "    " .. line end
    end
    return L
end

-- which of the game's own textures and templates this client has (for the hub window's look)
function D:UIReport()
    local L = {}
    local function add(x) L[#L + 1] = x end
    add("Native UI pieces this client has (for the hub window's art)")
    local C = _G.C_Texture
    add(("C_Texture.GetFileIDFromPath: %s, C_Texture.GetAtlasInfo: %s, BackdropTemplateMixin: %s"):format(
        yn(C and C.GetFileIDFromPath), yn(C and C.GetAtlasInfo), yn(_G.BackdropTemplateMixin)))
    local paths = {
        "Interface\\DialogFrame\\UI-DialogBox-Background", "Interface\\DialogFrame\\UI-DialogBox-Border", "Interface\\DialogFrame\\UI-DialogBox-Header",
        "Interface\\Tooltips\\UI-Tooltip-Border", "Interface\\Tooltips\\UI-Tooltip-Background", "Interface\\FrameGeneral\\UI-Background-Rock",
        "Interface\\FrameGeneral\\UI-Background-Marble", "Interface\\QuestFrame\\QuestBG", "Interface\\Buttons\\UI-Panel-Button-Up",
        "Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "Interface\\Icons\\INV_Misc_Book_09", "Interface\\Icons\\Trade_Mining",
        "Interface\\Icons\\Ability_Mount_Wyvern_01", "Interface\\Icons\\INV_Crown_02", "Interface\\MoneyFrame\\UI-GoldIcon",
        "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\Glues\\Common\\Glue-Tooltip-Border", "Interface\\Minimap\\UI-Minimap-Background",
        "Interface\\Buttons\\UI-Quickslot2", "Interface\\Common\\Common-Input-Border",
    }
    if C and C.GetFileIDFromPath then
        local have, miss = {}, {}
        for _, p in ipairs(paths) do
            local ok, id = pcall(C.GetFileIDFromPath, p)
            local short = p:gsub("^Interface\\", "")
            if ok and id and id ~= 0 then have[#have + 1] = short else miss[#miss + 1] = short end
        end
        add("textures found (" .. #have .. "): " .. table.concat(have, ", "))
        add("textures NOT found (" .. #miss .. "): " .. table.concat(miss, ", "))
    else
        add("cannot check texture files from here")
    end
    local templates = { "BackdropTemplate", "ButtonFrameTemplate", "PortraitFrameTemplate", "BasicFrameTemplateWithInset", "InsetFrameTemplate",
        "UIPanelButtonTemplate", "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate", "UIPanelCloseButton", "UIPanelScrollFrameTemplate" }
    local ok, bad = {}, {}
    for _, t in ipairs(templates) do
        -- button templates must be probed on a Button (their OnLoad calls IsEnabled), others on a Frame
        local kind = (t:find("ButtonTemplate$") or t:find("CloseButton$")) and "Button" or (t:find("ScrollFrameTemplate$") and "ScrollFrame" or "Frame")
        local good, f = pcall(CreateFrame, kind, nil, UIParent, t)
        if good and f and f.Hide then f:Hide() end
        if good then ok[#ok + 1] = t else bad[#bad + 1] = t end
    end
    add("frame templates that work: " .. (#ok > 0 and table.concat(ok, ", ") or "none"))
    add("frame templates missing: " .. (#bad > 0 and table.concat(bad, ", ") or "none"))
    local atl = { "UI-Frame-DiamondMetal-CornerTopLeft", "common-iconmask", "Garr_InfoBoxBorder-TopLeft", "UI-HUD-ActionBar-Frame-Divider" }
    if C and C.GetAtlasInfo then
        local a, b = {}, {}
        for _, n in ipairs(atl) do local r = pcall(function() return C.GetAtlasInfo(n) end) and C.GetAtlasInfo(n); if r then a[#a + 1] = n else b[#b + 1] = n end end
        add("sample atlases found: " .. (#a > 0 and table.concat(a, ", ") or "none") .. "; missing: " .. (#b > 0 and table.concat(b, ", ") or "none"))
    end
    local f = CreateFrame("Frame", nil, UIParent)
    add("SetBackdrop on a plain frame: " .. yn(f.SetBackdrop))
    return L
end

-- what this client offers for PvP: names only plus a few harmless read-only calls
function D:PvPReport()
    local L = {}
    local function add(x) L[#L + 1] = x end
    local function try(label, f, ...)
        local r = { pcall(f, ...) }
        if not r[1] then add(label .. ": error " .. tostring(r[2]):sub(1, 80)); return end
        local out = {}
        for i = 2, math.min(#r, 12) do out[#out + 1] = tostring(r[i]) end
        add(label .. " = " .. (#out > 0 and table.concat(out, ", ") or "(nothing)"))
    end
    add("PvP data this client offers (read-only)")
    local fns = { "GetPVPLifetimeStats", "GetPVPSessionStats", "GetPVPYesterdayStats", "GetPVPThisWeekStats", "GetPVPLastWeekStats",
        "GetHonorCurrency", "UnitHonorLevel", "UnitHonor", "UnitHonorMax", "GetPVPRankInfo", "GetPVPRankProgress", "UnitPVPRank", "GetPVPDesired", "GetPVPTimer" }
    local have, miss = {}, {}
    for _, n in ipairs(fns) do if type(_G[n]) == "function" then have[#have + 1] = n else miss[#miss + 1] = n end end
    add("functions present: " .. (#have > 0 and table.concat(have, ", ") or "none"))
    add("functions missing: " .. table.concat(miss, ", "))
    for _, n in ipairs(have) do try(n .. "()", _G[n]) end
    try("GetPVPLifetimeStats(player)", GetPVPLifetimeStats or function() end, "player")
    local CI = _G.C_CurrencyInfo
    for _, id in ipairs({ 3468, 1792 }) do
        if CI and CI.GetCurrencyInfo then
            local ok, info = pcall(CI.GetCurrencyInfo, id)
            if ok and type(info) == "table" then
                add(("currency %d: %s qty=%s max=%s weekly=%s earnedWeek=%s totalEarned=%s"):format(id, tostring(info.name), tostring(info.quantity),
                    tostring(info.maxQuantity), tostring(info.maxWeeklyQuantity), tostring(info.quantityEarnedThisWeek), tostring(info.totalEarned)))
            else add("currency " .. id .. ": " .. tostring(info)) end
        else add("C_CurrencyInfo.GetCurrencyInfo missing") end
    end
    local CR = _G.C_Reputation
    if CR and CR.GetFactionDataByID then
        local ok, d = pcall(CR.GetFactionDataByID, 2800)
        if ok and type(d) == "table" then
            local parts = {}
            for k, v in pairs(d) do if type(v) ~= "table" then parts[#parts + 1] = k .. "=" .. tostring(v) end end
            table.sort(parts)
            add("faction 2800: " .. table.concat(parts, " "))
        else add("faction 2800: " .. tostring(d)) end
    else add("C_Reputation.GetFactionDataByID missing") end
    for _, nsn in ipairs({ "C_PvP", "C_PvPRank", "C_Seasons", "C_PlayerInteractionManager" }) do
        local t = _G[nsn]
        if type(t) == "table" then
            local names = {}
            for k, v in pairs(t) do
                if type(v) == "function" and (nsn ~= "C_PvP" or k:find("Honor") or k:find("Rank") or k:find("Season") or k:find("Stat") or k:find("Kill")
                    or k:find("Score") or k:find("Progress") or k:find("Journey") or k:find("Legacy") or k:find("Weekly") or k:find("Task") or k:find("Cap")) then
                    names[#names + 1] = k
                end
            end
            table.sort(names)
            add(nsn .. " (" .. #names .. "): " .. table.concat(names, ", "))
        else add(nsn .. ": not present") end
    end
    return L
end

-- PvP windows and helper functions this client has (open the PvP window first)
function D:PvPFramesReport()
    local L = {}
    local function add(x) L[#L + 1] = x end
    add("PvP windows and helper functions (open the PvP window first)")
    -- global functions that mention pvp/honor/rank/season
    local g = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and type(v) == "function" and (k:find("Honor") or k:find("Rank") or k:find("Season") or k:find("Lifetime") or k:find("PVPStats")) and not k:find("^C_") then g[#g + 1] = k end
    end
    table.sort(g)
    add("global functions with PVP/Honor (" .. #g .. "): " .. table.concat(g, ", "):sub(1, 1400))
    -- frames
    local fr = {}
    local f = EnumerateFrames and EnumerateFrames()
    local n = 0
    while f and n < 20000 do
        n = n + 1
        local nm = f.GetName and f:GetName()
        if type(nm) ~= "string" then nm = nil end
        if nm and (nm:find("PVP") or nm:find("Honor") or nm:find("PvP") or nm:find("Rank") or nm:find("Season")) and not nm:find("^Evertally") then
            if not nm:find("%d$") or #fr < 40 then fr[#fr + 1] = nm .. (f.IsShown and f:IsShown() and "*" or "") end
        end
        f = EnumerateFrames(f)
    end
    add("frames (* = shown) (" .. #fr .. "): " .. table.concat(fr, ", "):sub(1, 1400))
    return L
end

-- the texts and fields of the PvP rank window (shown when you press H)
function D:PvPWindowReport()
    local L = {}
    local function add(x) L[#L + 1] = x end
    local root = _G.PVPRankFrame
    if not root then add("PVPRankFrame not found"); return L end
    add("PVPRankFrame shown=" .. tostring(root:IsShown()) .. " parent=" .. tostring(root:GetParent() and root:GetParent():GetName()))
    local keys = {}
    for k, v in pairs(root) do
        local t = type(v)
        if t == "number" or t == "string" or t == "boolean" then keys[#keys + 1] = tostring(k) .. "=" .. tostring(v)
        elseif t == "table" and v.GetObjectType then keys[#keys + 1] = tostring(k) .. ":" .. v:GetObjectType() end
    end
    table.sort(keys)
    add("fields: " .. table.concat(keys, ", "):sub(1, 900))
    local seen, n = {}, 0
    -- collect the visible texts of a frame and its children, up to a limit
    local function walk(fr, depth)
        if n > 160 or depth > 6 or seen[fr] then return end
        seen[fr] = true
        for _, r in ipairs({ fr:GetRegions() }) do
            if r.GetText then
                local t = r:GetText()
                if t and t ~= "" then n = n + 1; add(("text [%s/%s]: %s"):format(tostring(fr:GetName() or fr.GetObjectType and fr:GetObjectType()), tostring(r:GetName() or "?"), t:gsub("\n", " "):sub(1, 90))) end
            end
        end
        for _, c in ipairs({ fr:GetChildren() }) do walk(c, depth + 1) end
    end
    walk(root, 0)
    if ns.PvP then
        local r = ns.PvP:Read()
        local parts = {}
        for k, v in pairs(r) do if type(v) ~= "table" then parts[#parts + 1] = k .. "=" .. tostring(v) end end
        table.sort(parts)
        add("Evertally parsed: " .. table.concat(parts, " "))
        local texts = ns.PvP.Texts and ns.PvP.Texts() or {}
        for _, t in ipairs(texts) do
            if t:find("Rank Points") or t:find("Cap") then
                local codes = {}
                for i = 1, math.min(#t, 40) do codes[#codes + 1] = t:byte(i) end
                add("raw '" .. t .. "' bytes: " .. table.concat(codes, ","))
            end
        end
    end
    for _, fn in ipairs({ "GetCurrentArenaSeason", "GetPreviousArenaSeason", "GetPromotionRank", "GetDemotionRank", "PVPHonorSystem_GetNextReward" }) do
        if type(_G[fn]) == "function" then
            local r = { pcall(_G[fn]) }
            local out = {}
            for i = 2, math.min(#r, 8) do out[#out + 1] = tostring(r[i]) end
            add(fn .. "() = " .. (r[1] and table.concat(out, ", ") or ("error " .. tostring(r[2]):sub(1, 60))))
        end
    end
    return L
end

local REPORTS = {
    { "Environment", "Environment" },
    { "Waymarks", "WaymarksReport" },
    { "Talk", "TalkReport" },
    { "Zone Guide", "TravelReport" },
    { "Quest Compass", "NextReport" },
    { "Performance", "PerfReport" },
    { "Ledger", "AuctionReport" },
    { "Fishing", "FishingReport" },
    { "Statistics", "StatsReport" },
    { "UI pieces", "UIReport" },
    { "PvP", "PvPReport" },
    { "PvP frames", "PvPFramesReport" },
    { "PvP window", "PvPWindowReport" },
    { "Group Finder", "GroupFinderReport" },
    { "Taint trail", "TrailReport" },
    { "Taint scan", "TaintScan" },
    { "Errors", "ErrorReport" },
}

D.REPORTS = REPORTS

-- run the chosen report (or all of them) and return its lines, each one safe to copy
function D:Collect(which)
    local out = {}
    for _, r in ipairs(REPORTS) do
        if which == "all" or which == r[2] then
            if which == "all" then out[#out + 1] = "===== " .. r[1] .. " =====" end
            local okr, res = pcall(self[r[2]], self)
            if not okr then res = { "report failed: " .. tostring(res) } end
            for _, l in ipairs(res) do out[#out + 1] = clean(l) end
            if which == "all" then out[#out + 1] = "" end
        end
    end
    return out
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
function D:Show(which)
    -- the Diagnostics page in the hub replaces the old window; the window stays only as a fallback if the hub is missing
    if ns.Hub and ns.Hub.Open and not self.forceWindow then
        self.want = which or "all"
        ns.Hub:Open("diag")
        return
    end
    local f = self.frame or self:Create()
    f:Show()
    self:Run(which or "all")
end

-- run a report and show it in the debug panel, selected so Ctrl+C copies it
function D:Run(which)
    local f = self.frame
    local lines = self:Collect(which)
    f.edit:SetText(table.concat(lines, "\n"))
    local rows = 2
    for _, l in ipairs(lines) do rows = rows + math.max(1, math.ceil(#l / 100)) end
    f.edit:SetHeight(math.max(f.scroll:GetHeight(), rows * 14 + 20))
    f.scroll:SetVerticalScroll(0)
    f.edit:SetFocus()
    f.edit:HighlightText()
    f.status:SetText(("%d lines. The text is selected: press Ctrl+C, then paste it into a bug report."):format(#lines))
end

-- Runs every report and stores the result in the saved variables, then reloads the UI so the game writes it to disk.
-- (An addon cannot write other files; the saved-variables file Evertally.lua in WTF\\Account\\<account>\\SavedVariables is what gets read.)
function D:SaveForClaude(noReload)
    local lines = self:Collect("all")
    ns.db.diag = { when = date and date("%Y-%m-%d %H:%M:%S") or "?", version = ns.version, lines = lines }
    if self.frame and self.frame.status then self.frame.status:SetText(("Saved %d lines for Claude. Reloading the UI to write them to disk..."):format(#lines)) end
    if noReload then return #lines end
    if InCombatLockdown and InCombatLockdown() then
        ns:Print(("Diagnostics saved (%d lines). You are in combat: type /reload when it is safe so they reach the disk."):format(#lines))
        return #lines
    end
    ns:Print(("Diagnostics saved (%d lines). Reloading so they reach the disk."):format(#lines))
    if C_Timer and C_Timer.After then C_Timer.After(0.6, ReloadUI) elseif ReloadUI then ReloadUI() end
    return #lines
end

function D:Create()
    local f = CreateFrame("Frame", "EvertallyDebugPanel", UIParent)
    self.frame = f
    f:SetSize(1040, 520)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    Art.Panel(f, { divider = 27 })
    ns.EscClose("EvertallyDebugPanel")
    local title = W.Header(f, Art.icon("compass", 22) .. " Evertally  |cff9a9aa5Debug|r")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)
    local close = W.Button(f, "X", 22, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)

    -- report picker: one drop-down instead of a row of buttons
    local cur = "Everything"
    local pick = W.Button(f, "Report: Everything  v", 260, function() end)
    pick:SetHeight(24)
    pick:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -44)
    pick:SetTip("Choose a report", "Pick which check to run. The result appears in the box below, already selected so you can copy it with Ctrl+C.")
    local menu = CreateFrame("Frame", nil, f)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 0, -2)
    menu:SetSize(260, (#REPORTS + 1) * 26 + 10)
    menu:EnableMouse(true)
    menu:Hide()
    local mbg = menu:CreateTexture(nil, "BACKGROUND")
    mbg:SetAllPoints(menu)
    mbg:SetColorTexture(0.04, 0.04, 0.07, 0.97)
    local function choose(label, key)
        cur = label
        pick:SetLabel("Report: " .. label .. "  v")
        menu:Hide()
        D:Run(key)
    end
    local entries = { { "Everything", "all" } }
    for _, r in ipairs(REPORTS) do entries[#entries + 1] = { r[1], r[2] } end
    for i, e in ipairs(entries) do
        local b = W.Button(menu, e[1], 248, function() choose(e[1], e[2]) end)
        b:SetHeight(24)
        b:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -5 - (i - 1) * 26)
    end
    pick:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
    f:HookScript("OnHide", function() menu:Hide() end)
    f.menu = menu
    local save = W.Button(f, "Save for Claude (reloads)", 230, function() D:SaveForClaude() end)
    save:SetHeight(24)
    save:SetPoint("LEFT", pick, "RIGHT", 12, 0)
    save:SetTip("Save for Claude", "Runs every report, stores the result in Evertally's saved data and reloads the UI so it is written to disk, where Claude can read it. Use it right after the problem happens, ideally in the dungeon.")
    f.save = save
    f.chat = W.Button(f, "", 170, function()
        ns.db.general.debug = not ns.db.general.debug
        D:Paint()
    end)
    f.chat:SetHeight(24)
    f.chat:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 10)
    f.chat:SetTip("Chat debug messages", "Prints extra [Evertally debug] lines in your chat while you play. Off is normal.")

    f.taint = W.Button(f, "", 200, function()
        local on = not D:TaintLogOn()
        ns.db.general.taintLog = on or nil
        if SetCVar then pcall(SetCVar, "taintLog", on and "2" or "0") end
        D:Paint()
    end)
    f.taint:SetHeight(24)
    f.taint:SetPoint("RIGHT", f.chat, "LEFT", -8, 0)
    f.taint:SetTip("Taint log", "Writes blocked-action errors to Logs\\taint.log (same as /console taintLog 2). Stays on at every login until you switch it off here. Turn it off when you are done: the file grows.")

    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -80)
    f.scroll:SetSize(1000, 392)
    local bg = f.scroll:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f.scroll)
    bg:SetColorTexture(0.03, 0.03, 0.05, 0.7)
    local edit = CreateFrame("EditBox", nil, f.scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    edit:SetWidth(984)
    edit:SetTextInsets(6, 6, 6, 6)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    f.scroll:SetScrollChild(edit)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local max = math.max(0, edit:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.min(max, math.max(0, cur - delta * 42)))
    end)
    f.edit = edit

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 22, 14)
    f.status:SetTextColor(0.6, 0.6, 0.66)
    f:SetScript("OnShow", function() D:Paint() end)
    return f
end

function D:Paint()
    local f = self.frame
    if not f then return end
    f.chat:SetLabel(ns.db.general.debug and "Chat debug: ON" or "Chat debug: off")
    f.chat:SetActive(ns.db.general.debug and true or false)
    local t = self:TaintLogOn()
    f.taint:SetLabel(t and "Taint log: ON" or "Taint log: off")
    f.taint:SetActive(t and true or false)
end

local starter = CreateFrame("Frame")
starter:RegisterEvent("PLAYER_LOGIN")
starter:SetScript("OnEvent", function()
    D:Install()
    -- which safe switches were in force when the game loaded, so the page can tell when a reload is needed
    D.loadOff = {}
    for k, v in pairs((ns.db and ns.db.general and ns.db.general.off) or {}) do D.loadOff[k] = v end
end)
