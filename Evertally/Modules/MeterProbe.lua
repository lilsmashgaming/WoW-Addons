-- Meter probe: finds out what this client lets an addon see about your damage, before a damage meter is built on it.
-- /etprobe        prints what it has seen so far (events counted, and whether the values are hidden "secret" values)
-- /etprobe dump   reads the game's own damage meter data for your last fight and lists the fields of each spell
-- /etprobe save   keeps the report in the saved variables (reloads the UI) so Claude can read it
-- It only counts and lists field names; it records no chat and no names other than your own spells.
local ADDON, ns = ...
local P = {}
ns.MeterProbe = P

local issecret = _G.issecretvalue or function() return false end
local seen = {}          -- [eventName] = { n, secretArgs, firstArgs }
local function note(ev, ...)
    local t = seen[ev]
    if not t then t = { n = 0, secret = 0, shape = nil, inCombat = 0 }; seen[ev] = t end
    t.n = t.n + 1
    if InCombatLockdown and InCombatLockdown() then t.inCombat = t.inCombat + 1 end
    local n = select("#", ...)
    for i = 1, n do if issecret((select(i, ...))) then t.secret = t.secret + 1 end end
    if not t.shape then
        local parts = {}
        for i = 1, min(n, 14) do
            local v = select(i, ...)
            parts[#parts + 1] = issecret(v) and "secret" or type(v)
        end
        t.shape = table.concat(parts, ",")
    end
end

local f = CreateFrame("Frame")
local EVENTS = { "UNIT_COMBAT", "COMBAT_TEXT_UPDATE", "UNIT_SPELLCAST_SUCCEEDED", "DAMAGE_METER_COMBAT_SESSION_UPDATED",
    "DAMAGE_METER_CURRENT_SESSION_UPDATED", "DAMAGE_METER_RESET", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
for _, e in ipairs(EVENTS) do pcall(f.RegisterEvent, f, e) end
-- COMBAT_LOG_EVENT_UNFILTERED is deliberately NOT registered: on this client the game answers with a
-- "blocked from an action only available to the Blizzard UI" popup (seen on the first run of this probe).
P.cleuRegistered = "not tried: the game blocks addons from the combat log (popup seen on the first run)"
f:SetScript("OnEvent", function(_, ev, ...)
    if ev == "COMBAT_LOG_EVENT_UNFILTERED" then
        local t = { pcall(CombatLogGetCurrentEventInfo) }
        local ok = table.remove(t, 1)
        if ok then note(ev, unpack(t)) else note(ev) end
        local e = seen[ev]
        if ok and not e.sample and #t > 0 and not issecret(t[2]) then e.sample = tostring(t[2]) end
    elseif ev == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit = ...
        if unit == "player" then note(ev, ...) end
    elseif ev == "UNIT_COMBAT" then
        local unit = ...
        if unit == "player" or unit == "target" then note(ev, ...) end
    else
        note(ev, ...)
    end
end)

local function describe(v, depth, out, indent)
    if issecret(v) then out[#out + 1] = indent .. "(secret value)"; return end
    if type(v) ~= "table" then out[#out + 1] = indent .. type(v); return end
    if depth > 3 then out[#out + 1] = indent .. "{...}"; return end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local val = v[k]
        if type(val) == "table" and not issecret(val) then
            out[#out + 1] = indent .. k .. " = table"
            describe(val, depth + 1, out, indent .. "    ")
        else
            out[#out + 1] = indent .. k .. " = " .. (issecret(val) and "SECRET" or type(val)) .. (type(val) == "number" and not issecret(val) and (" (" .. tostring(val) .. ")") or "")
        end
    end
end

function P:Dump()
    local out = {}
    local function add(s) out[#out + 1] = s end
    add("client: " .. tostring(select(4, GetBuildInfo())) .. "  in combat: " .. tostring(InCombatLockdown and InCombatLockdown()))
    add("CLEU registered without error: " .. tostring(P.cleuRegistered))
    add("C_DamageMeter present: " .. tostring(_G.C_DamageMeter ~= nil) .. "   Enum.DamageMeterType: " .. tostring(Enum and Enum.DamageMeterType ~= nil))
    if Enum and Enum.DamageMeterType then
        local names = {}
        for k, v in pairs(Enum.DamageMeterType) do names[#names + 1] = k .. "=" .. tostring(v) end
        table.sort(names); add("DamageMeterType: " .. table.concat(names, ", "))
    end
    if Enum and Enum.DamageMeterSessionType then
        local names = {}
        for k, v in pairs(Enum.DamageMeterSessionType) do names[#names + 1] = k .. "=" .. tostring(v) end
        table.sort(names); add("DamageMeterSessionType: " .. table.concat(names, ", "))
    end
    local C = _G.C_DamageMeter
    if C then
        local fn = {}
        for k, v in pairs(C) do if type(v) == "function" then fn[#fn + 1] = k end end
        table.sort(fn); add("C_DamageMeter functions: " .. table.concat(fn, ", "))
        local okS, sess = pcall(C.GetAvailableCombatSessions)
        add("available sessions: " .. (okS and type(sess) == "table" and tostring(#sess) or tostring(sess)))
        local ST, DT = Enum.DamageMeterSessionType, Enum.DamageMeterType
        if ST and DT and C.GetCombatSessionFromType then
            local ok, s = pcall(C.GetCombatSessionFromType, ST.Current, DT.DamageDone)
            add("current session ok: " .. tostring(ok))
            if ok and type(s) == "table" and not issecret(s) then
                add("session fields:"); describe(s, 1, out, "  ")
                local me
                for _, src in ipairs(s.combatSources or {}) do if src.isLocalPlayer then me = src; break end end
                if me then
                    add("my source fields:"); local o2 = {}; describe(me, 2, o2, "  ")
                    for _, l in ipairs(o2) do add(l) end
                    if C.GetCombatSessionSourceFromType and me.sourceGUID then
                        local ok2, det = pcall(C.GetCombatSessionSourceFromType, ST.Current, DT.DamageDone, me.sourceGUID)
                        add("per-spell call ok: " .. tostring(ok2))
                        if ok2 and type(det) == "table" then
                            add("per-spell result (first spell only):")
                            local first = det.combatSpells and det.combatSpells[1]
                            local shown = { maxAmount = det.maxAmount, totalAmount = det.totalAmount }
                            local o3 = {}
                            describe(det, 1, o3, "  ")
                            for i = 1, min(#o3, 60) do add(o3[i]) end
                            if first then add("first spell fields:"); local o4 = {}; describe(first, 2, o4, "  "); for _, l in ipairs(o4) do add(l) end end
                        end
                    end
                else add("no local player in the current session (fight first, then /etprobe dump)") end
            end
        end
    end
    return out
end

function P:Report()
    local out = {}
    for ev, t in pairs(seen) do
        out[#out + 1] = ("%-40s seen %d, during combat %d, hidden values %d, args: %s%s"):format(ev, t.n, t.inCombat, t.secret, t.shape or "-", t.sample and ("  sample token " .. t.sample) or "")
    end
    table.sort(out)
    table.insert(out, 1, "CLEU registered without error: " .. tostring(P.cleuRegistered))
    return out
end

local function save()
    local lines = P:Report()
    lines[#lines + 1] = "----- dump -----"
    for _, l in ipairs(P:Dump()) do lines[#lines + 1] = l end
    ns.db = ns.db or _G.EvertallyDB or {}
    ns.db.probe = { when = date and date("%Y-%m-%d %H:%M:%S") or "?", lines = lines }
    return lines
end

SLASH_EVTPROBE1 = "/etprobe"
SlashCmdList["EVTPROBE"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "dump" then
        for _, l in ipairs(P:Dump()) do print("|cff9a9aa5" .. l .. "|r") end
    elseif msg == "save" then
        save()
        print("Evertally probe saved. Reloading so it is written to disk...")
        if ReloadUI then ReloadUI() end
    else
        print("|cffffd24aEvertally probe|r  (fight something, then /etprobe save)")
        for _, l in ipairs(P:Report()) do print("  " .. l) end
    end
end
