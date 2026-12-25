-- Pace: XP per hour, time to level, kills to level.
-- XP is classified as kill / quest / other WITHOUT relying on readable chat (Forever restricts
-- some chat/combat data): quest turn-in events and combat state do the work; the XP chat
-- message is used only as an extra positive hint when it happens to be readable.
local ADDON, ns = ...
local F = ns.Format
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

local M = ns:NewModule("pace", "Pace", {
    short = "XP",
    alias = { "xp", "pace" },
    defaults = {
        resetOnLogin = true,
        afkPause = true,
        hideAtMax = true,
        restedAware = true,
        warmup = 30,
        killWindow = 10,
        rollingMinutes = 15,
        etaBasis = "level",
    },
    options = {
        { type = "check", key = "resetOnLogin", label = "Reset on fresh login (kept through /reload)" },
        { type = "check", key = "afkPause", label = "Pause timer while AFK" },
        { type = "check", key = "hideAtMax", label = "Hide XP rows at max level" },
        { type = "check", key = "restedAware", label = "Rested-aware kills to level" },
        { type = "slider", key = "warmup", label = "Warm-up before rates (s)", min = 0, max = 120, step = 5 },
        { type = "slider", key = "killWindow", label = "Kills averaged", min = 3, max = 30, step = 1 },
        { type = "cycle", key = "rollingMinutes", label = "Rolling window (min)", values = { 5, 10, 15, 30, 60 } },
        { type = "cycle", key = "etaBasis", label = "ETA based on",
          choices = { { "session", "Session rate" }, { "rolling", "Rolling rate" }, { "level", "This level's rate" } } },
    },
})

---------------------------------------------------------------------
-- State
---------------------------------------------------------------------
local function fresh()
    return {
        initialized = true,
        total = 0, killXP = 0, questXP = 0, otherXP = 0,
        killCount = 0, lastKill = 0, lastKillBase = 0,
        kills = {},          -- recent kills, normalized to base (non-rested) XP
        clock = {},
    }
end

function M:SyncBaseline()
    self.lastXP = UnitXP("player") or 0
    self.lastMax = UnitXPMax("player") or 0
    self.lastRested = GetXPExhaustion() or 0
end

function M:ResetData()
    self:NewChar(fresh())
    self.samples = {}
    self:SyncBaseline()
    self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
end

function M:OnRestore()
    self:SyncBaseline()
end

function M:OnPauseChanged(paused)
    if not paused then self:SyncBaseline() end
end

---------------------------------------------------------------------
-- Lifecycle / events
---------------------------------------------------------------------
function M:OnEnable()
    -- the time-to-level default moved from the whole-session average (dragged down by idle time) to this level's pace
    if not self.db.etaMigrated then
        self.db.etaMigrated = true
        if self.db.etaBasis == "session" then self.db.etaBasis = "level" end
    end
    self.samples = {}
    self.questT, self.killMsgT, self.combatEndT = -1000, -1000, -1000
    if not self.char.initialized then
        self:NewChar(fresh())
    else
        self:Bind()
    end
    self:SyncBaseline()
    self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
    self:RegisterEvent("PLAYER_XP_UPDATE", "OnXP")
    self:RegisterEvent("PLAYER_LEVEL_UP", "OnLevelUp")
    self:RegisterEvent("PLAYER_FLAGS_CHANGED", "OnFlags")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnterWorld")
    self:RegisterEvent("QUEST_TURNED_IN", "OnQuest")
    self:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN", "OnKillMsg")
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnRegenEnabled")
    self:StartLevelClock()
end

function M:OnEnterWorld(event, isLogin, isReload)
    if isLogin and self.db.resetOnLogin then
        self:ResetData()
    else
        self:SyncBaseline()
    end
end

function M:OnFlags(event, unit)
    if unit == nil or unit == "player" then
        self.clock:SetAFK(self.db.afkPause and ns.IsAFK() and true or false)
    end
end

function M:OnQuest() self.questT = GetTime() end
function M:OnKillMsg() self.killMsgT = GetTime() end
function M:OnRegenEnabled() self.combatEndT = GetTime() end

function M:AtMax()
    local lvl = UnitLevel("player") or 1
    local cap = GetMaxPlayerLevel and GetMaxPlayerLevel() or nil
    if cap and lvl >= cap then return true end
    local mx = UnitXPMax("player")
    return (not mx) or mx <= 0
end

-- Time spent on this level: persists across logins (kept on the character, not the session). Counts
-- time you are logged in and not AFK. Starts at zero the first time Pace sees a level.
function M:LevelRec()
    local lvl = UnitLevel("player") or 1
    local r = ns.char.paceLevel
    if not r or r.level ~= lvl then
        r = { level = lvl, secs = 0 }
        ns.char.paceLevel = r
    end
    return r
end

function M:LevelSecs() return self:LevelRec().secs end

-- XP earned on this level so far, and the rate it implies
function M:LevelRate()
    local r = self:LevelRec()
    local cur = UnitXP("player") or 0
    if r.secs < 60 or cur <= 0 then return nil end
    return cur / r.secs * 3600
end

-- start the time-played-this-level clock
function M:StartLevelClock()
    if self.lvlFrame then return end
    self.lvlFrame = CreateFrame("Frame")
    self.lvlFrame:SetScript("OnUpdate", function(_, dt)
        if not M.enabled then return end
        M.lvlAcc = (M.lvlAcc or 0) + dt
        if M.lvlAcc < 1 then return end
        local d = M.lvlAcc; M.lvlAcc = 0
        if d > 5 then return end                        -- a long hitch or loading screen is not played time
        if ns.IsAFK() then return end
        local r = M:LevelRec()
        r.secs = r.secs + d
    end)
end

function M:OnLevelUp()
    local c = self.char
    c.kills, c.lastKill, c.lastKillBase = {}, 0, 0
    ns:RefreshAll(true)
end

function M:OnXP()
    local cur, mx = UnitXP("player") or 0, UnitXPMax("player") or 0
    local crossed = (mx ~= self.lastMax)
    local delta = cur - self.lastXP
    if crossed or delta < 0 then
        delta = (self.lastMax - self.lastXP) + cur
        crossed = true
    end
    local restedBefore = self.lastRested
    self.lastXP, self.lastMax = cur, mx
    self.lastRested = GetXPExhaustion() or 0
    if delta <= 0 or self.clock:IsPaused() then return end

    self.clock:Start()
    local c = self.char
    c.total = c.total + delta
    local stamp = GetTime()
    table.insert(self.samples, { t = stamp, amt = delta })
    C_Timer.After(0.3, function()
        if self.enabled and self.char == c then
            self:Classify(delta, stamp, restedBefore, crossed)
        end
    end)
end

-- Decide whether an XP gain was a kill, a quest turn-in, or something else (gathering/exploration).
function M:Classify(delta, stamp, restedBefore, crossed)
    local c = self.char
    local kind
    if abs(self.killMsgT - stamp) < 0.8 then
        kind = "kill"
    elseif abs(self.questT - stamp) < 1.5 then
        kind = "quest"
    elseif UnitAffectingCombat("player") or abs(self.combatEndT - stamp) < 3 then
        kind = "kill"
    else
        kind = "other"
    end

    if kind == "kill" then
        c.killCount = c.killCount + 1
        c.killXP = c.killXP + delta
        if not crossed then
            -- Normalize away the rested bonus so averages and predictions stay comparable.
            local base = delta
            if self.db.restedAware and restedBefore > 0 then
                if restedBefore >= delta / 2 then base = delta / 2 else base = delta - restedBefore end
            end
            c.lastKill, c.lastKillBase = delta, base
            table.insert(c.kills, base)
            local limit = 60
            while #c.kills > limit do table.remove(c.kills, 1) end
        end
    elseif kind == "quest" then
        c.questXP = c.questXP + delta
    else
        c.otherXP = c.otherXP + delta
    end
end

---------------------------------------------------------------------
-- Calculations
---------------------------------------------------------------------
function M:Elapsed() return self.clock:Elapsed() end

function M:Warm()
    return self.char.total > 0 and self:Elapsed() >= self.db.warmup
end

function M:Rate()
    if not self:Warm() then return nil end
    local e = self:Elapsed()
    if e <= 0 then return nil end
    return self.char.total / e * 3600
end

-- XP per hour over the recent minutes
function M:RollingRate()
    if not self:Warm() then return nil end
    local window = self.db.rollingMinutes * 60
    local now, s, sum = GetTime(), self.samples, 0
    while #s > 0 and now - s[1].t > window do table.remove(s, 1) end
    for i = 1, #s do sum = sum + s[i].amt end
    local e = min(self:Elapsed(), window)
    if e <= 0 then return nil end
    return sum / e * 3600
end

function M:Remaining()
    local cur, mx = UnitXP("player") or 0, UnitXPMax("player") or 0
    return max(0, mx - cur), cur, mx
end

function M:AvgKill()
    local k = self.char.kills
    local n = #k
    local start = max(1, n - self.db.killWindow + 1)
    local sum, cnt = 0, 0
    for i = start, n do sum = sum + k[i]; cnt = cnt + 1 end
    if cnt == 0 then return 0, 0 end
    return sum / cnt, cnt
end

-- Kills needed to cover `remaining` XP, optionally modelling the rested bonus pool.
local function killsNeeded(remaining, base, rested, aware)
    if base <= 0 then return nil end
    if remaining <= 0 then return 0 end
    if not aware or rested <= 0 then return ceil(remaining / base) end
    local doubled = floor(rested / base)          -- kills that still get the 2x bonus
    local gain = doubled * base * 2
    if remaining <= gain then return ceil(remaining / (base * 2)) end
    return doubled + ceil((remaining - gain) / base)
end

---------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------
local function hidden() return M.db.hideAtMax and M:AtMax() end

local function atMaxText() return "Max level" end

M:RegisterRow({ key = "bar", kind = "bar", label = "XP bar", default = true, hidden = hidden,
    bar = function()
        local cur, mx = UnitXP("player") or 0, UnitXPMax("player") or 0
        return cur, mx, GetXPExhaustion() or 0
    end })

M:RegisterRow({ key = "rate", label = "XP / hr", default = true, hidden = hidden,
    get = function()
        local r = M:Rate()
        return r and F.Num(r) or "--"
    end })

M:RegisterRow({ key = "rolling", label = "XP / hr (rolling)", default = false, hidden = hidden,
    get = function()
        local r = M:RollingRate()
        return r and F.Num(r) or "--"
    end })

M:RegisterRow({ key = "eta", label = "Time to level", default = true, hidden = hidden,
    get = function()
        local rate
        if M.db.etaBasis == "rolling" then rate = M:RollingRate()
        elseif M.db.etaBasis == "level" then rate = M:LevelRate() or M:RollingRate() or M:Rate()
        else rate = M:Rate() end
        if not rate or rate <= 0 then return "--" end
        local rem = M:Remaining()
        return F.Duration(rem / rate * 3600)
    end })

M:RegisterRow({ key = "remaining", label = "XP to level", default = true, hidden = hidden,
    get = function()
        local rem, cur, mx = M:Remaining()
        if mx <= 0 then return atMaxText() end
        return string.format("%s  |cff9a9a9a(%.1f%%)|r", F.Num(rem), cur / mx * 100)
    end })

M:RegisterRow({ key = "level_xp", label = "XP this level", default = true, hidden = hidden,
    get = function()
        local _, cur, mx = M:Remaining()
        if mx <= 0 then return atMaxText() end
        return string.format("%s / %s", F.Num(cur), F.Num(mx))
    end })

M:RegisterRow({ key = "level_time", label = "Time this level", default = true, hidden = hidden,
    get = function() return F.Duration(M:LevelSecs()) end })

M:RegisterRow({ key = "level_rate", label = "XP / hr (this level)", default = false, hidden = hidden,
    get = function()
        local r = M:LevelRate()
        return r and F.Num(r) or "--"
    end })

M:RegisterRow({ key = "last", label = "Last kill XP", default = true, hidden = hidden,
    get = function()
        local lk = M.char.lastKill
        return lk > 0 and F.Num(lk) or "--"
    end })

M:RegisterRow({ key = "k2l_last", label = "Kills to level (last)", default = true, hidden = hidden,
    get = function()
        local base = M.char.lastKillBase
        if base <= 0 then return "--" end
        local rem = M:Remaining()
        local n = killsNeeded(rem, base, GetXPExhaustion() or 0, M.db.restedAware)
        return n and F.Num(n) or "--"
    end })

M:RegisterRow({ key = "k2l_avg", label = "Kills to level (avg)", default = true, hidden = hidden,
    get = function()
        local avg, cnt = M:AvgKill()
        if cnt == 0 then return "--" end
        local rem = M:Remaining()
        local n = killsNeeded(rem, avg, GetXPExhaustion() or 0, M.db.restedAware)
        return n and string.format("%s (%d)", F.Num(n), cnt) or "--"
    end })

M:RegisterRow({ key = "gained", label = "XP this session", default = true, hidden = hidden,
    get = function() return F.Num(M.char.total) end })

M:RegisterRow({ key = "kills", label = "Kills", default = false, hidden = hidden,
    get = function() return F.Num(M.char.killCount) end })

M:RegisterRow({ key = "rested", label = "Rested XP", default = false, hidden = hidden,
    get = function()
        local r = GetXPExhaustion() or 0
        local mx = UnitXPMax("player") or 0
        if r <= 0 or mx <= 0 then return "none" end
        return string.format("%s (%.0f%%)", F.Num(r), r / mx * 100)
    end })

M:RegisterRow({ key = "timer", label = "XP timer", default = true, hidden = hidden,
    get = function()
        local txt = F.Duration(M:Elapsed())
        if M.clock:IsPaused() then return txt .. " |cffffaa00(paused)|r" end
        if M.clock.afk then return txt .. " |cffffaa00(AFK)|r" end
        if not M.clock:IsRunning() then return "waiting" end
        return txt
    end })

---------------------------------------------------------------------
-- Tooltip detail
---------------------------------------------------------------------
function M:FillTooltip(tt)
    local c = self.char
    tt:AddLine(" ")
    tt:AddLine("Pace", 1, 0.82, 0)
    tt:AddDoubleLine("Active time", F.Duration(self:Elapsed()), 0.7, 0.7, 0.7, 1, 1, 1)
    tt:AddDoubleLine("XP from kills", F.Num(c.killXP) .. "  (" .. F.Num(c.killCount) .. " kills)", 0.7, 0.7, 0.7, 1, 1, 1)
    tt:AddDoubleLine("XP from quests", F.Num(c.questXP), 0.7, 0.7, 0.7, 1, 1, 1)
    tt:AddDoubleLine("Other XP (gather/explore)", F.Num(c.otherXP), 0.7, 0.7, 0.7, 1, 1, 1)
    local avg, cnt = self:AvgKill()
    if cnt > 0 then
        tt:AddDoubleLine("Avg base kill XP (last " .. cnt .. ")", F.Num(avg), 0.7, 0.7, 0.7, 1, 1, 1)
    end
    -- time to level at each rate; the tooltip refreshes every second while you hover, so these tick live
    local rem, cur, mx = self:Remaining()
    if mx > 0 then
        tt:AddDoubleLine("Level " .. (UnitLevel("player") or "?"), F.Num(cur) .. " / " .. F.Num(mx) .. "  (" .. floor(cur / mx * 100) .. "%)", 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("Time on this level", F.Duration(self:LevelSecs()), 0.7, 0.7, 0.7, 1, 1, 1)
        local function eta(label, rate)
            if rate and rate > 0 then
                tt:AddDoubleLine("To level at " .. label, F.Duration(rem / rate * 3600) .. "  |cff9a9a9a(" .. F.Num(rate) .. "/hr)|r", 0.7, 0.7, 0.7, 0.55, 0.9, 1)
            end
        end
        eta("session pace", self:Rate())
        eta("rolling pace", self:RollingRate())
        eta("this level's pace", self:LevelRate())
    end
    local roll = self:RollingRate()
    if roll then
        tt:AddDoubleLine("Rolling XP/hr (" .. self.db.rollingMinutes .. "m)", F.Num(roll), 0.7, 0.7, 0.7, 1, 1, 1)
    end
end
