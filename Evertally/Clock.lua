-- Evertally active-time clock. Starts on the first gain, pauses on AFK or manual pause.
-- The persisted state table holds only plain numbers/booleans so it survives /reload.
local ADDON, ns = ...

local Clock = {}
Clock.__index = Clock

-- state: persisted table { active = seconds, running = bool, paused = bool }
function ns.NewClock(state)
    state.active = state.active or 0
    return setmetatable({ s = state, t = nil, afk = false }, Clock)
end

-- Accumulate elapsed time since the last tick (only while running, not paused, not AFK).
function Clock:Tick()
    local now = GetTime()
    local s = self.s
    if s.running and self.t and not s.paused and not self.afk then
        s.active = s.active + (now - self.t)
    end
    self.t = now
end

function Clock:Start()
    if not self.s.running then
        self.s.running = true
        self.t = GetTime()
    end
end

function Clock:Elapsed()
    self:Tick()
    return self.s.active
end

function Clock:IsRunning() return self.s.running and true or false end
function Clock:IsPaused() return self.s.paused and true or false end

function Clock:SetPaused(p)
    self:Tick()
    self.s.paused = p and true or false
end

function Clock:SetAFK(a)
    self:Tick()
    self.afk = a and true or false
end
