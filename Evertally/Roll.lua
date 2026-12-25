-- Roll: a dice button for /roll with a slot-machine style reveal. The numbers spin fast, slow down with ticking sounds,
-- then land on your real roll with a pop, a burst and a sound that fits (jackpot for the top, a groan for a 1).
-- Other players' rolls show on a small board under it, highest first, so loot rolls in a group are easy to read.
local ADDON, ns = ...
local R = {}
ns.Roll = R

local SPIN = 1.5          -- seconds of spinning before the number lands
local LEAD = 0.3          -- the roll is sent this long before the spin ends, so the chat line and the landing happen together
local HOLD = 5            -- seconds the result stays up
local function secret(v) return _G.issecretvalue and issecretvalue(v) end
local function snd(kitName, fallback)
    local K = _G.SOUNDKIT or {}
    pcall(PlaySound, K[kitName] or fallback, "Master")
end
local function D()
    ns.db = ns.db or {}
    ns.db.roll = ns.db.roll or { shown = true, max = 100 }
    return ns.db.roll
end
local function short(name) return (tostring(name or "?"):gsub("%-.*$", "")) end

-- "Name rolls 57 (1-100)" in the game's own language
local PAT
local function pattern()
    if PAT then return PAT end
    local fmt = _G.RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%?%*])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    PAT = "^" .. p .. "$"
    return PAT
end

---------------------------------------------------------------------
-- the show
---------------------------------------------------------------------
local show
-- the roll board (built once)
local function makeShow()
    if show then return show end
    local f = CreateFrame("Frame", "EvertallyRollShow", UIParent)
    f:SetSize(240, 150)
    f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(f); f.bg:SetColorTexture(0.03, 0.03, 0.05, 0.9)
    f.top = f:CreateTexture(nil, "BORDER"); f.top:SetPoint("TOPLEFT"); f.top:SetPoint("TOPRIGHT"); f.top:SetHeight(2)
    f.top:SetColorTexture(0.95, 0.75, 0.25, 1)
    f.bot = f:CreateTexture(nil, "BORDER"); f.bot:SetPoint("BOTTOMLEFT"); f.bot:SetPoint("BOTTOMRIGHT"); f.bot:SetHeight(2)
    f.bot:SetColorTexture(0.95, 0.75, 0.25, 1)
    -- burst behind the number
    f.burst = f:CreateTexture(nil, "ARTWORK")
    f.burst:SetTexture("Interface\\Cooldown\\star4")
    f.burst:SetBlendMode("ADD")
    f.burst:SetSize(180, 180)
    f.burst:SetPoint("CENTER", f, "CENTER", 0, 8)
    f.burst:SetAlpha(0)
    f.die = f:CreateTexture(nil, "ARTWORK")
    f.die:SetTexture("Interface\\Icons\\INV_Misc_Dice_02")
    f.die:SetSize(34, 34)
    f.die:SetPoint("LEFT", f, "LEFT", 14, 8)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", f, "TOP", 0, -8)
    f.num = f:CreateFontString(nil, "OVERLAY")
    f.num:SetFont("Fonts\\FRIZQT__.TTF", 56, "THICKOUTLINE")
    f.num:SetPoint("CENTER", f, "CENTER", 6, 6)
    f.word = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.word:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
    -- other players' rolls
    f.board = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.board:SetPoint("TOP", f, "BOTTOM", 0, -6)
    f.board:SetJustifyH("CENTER")
    f.board:SetShadowColor(0, 0, 0, 1); f.board:SetShadowOffset(1, -1)
    f:Hide()
    show = f
    return f
end

-- a colour from red to green by how high the roll is
local function colorFor(v, hi)
    local p = (hi > 1) and (v - 1) / (hi - 1) or 1
    if v == hi then return 1, 0.82, 0.1 end
    if v == 1 then return 0.75, 0.2, 0.2 end
    if p >= 0.9 then return 1, 0.5, 0.0 end          -- orange, like an epic-ish feel
    if p >= 0.7 then return 0.64, 0.21, 0.93 end      -- purple
    if p >= 0.4 then return 0.0, 0.44, 0.87 end       -- blue
    if p >= 0.15 then return 0.12, 1, 0.0 end         -- green
    return 0.75, 0.75, 0.75
end
local function wordFor(v, hi)
    local p = (hi > 1) and (v - 1) / (hi - 1) or 1
    if v == hi then return "JACKPOT!" end
    if v == 1 then return "Ouch..." end
    if p >= 0.9 then return "Huge roll!" end
    if p >= 0.7 then return "Nice!" end
    if p >= 0.4 then return "Not bad" end
    return "Better luck next time"
end

-- recent rolls by everyone, newest kept for a minute
R.recent = {}
-- paint the roll board
local function paintBoard()
    local f = makeShow()
    local now = GetTime()
    local keep = {}
    for _, r in ipairs(R.recent) do if now - r.t < 60 then keep[#keep + 1] = r end end
    R.recent = keep
    if #keep < 2 then f.board:SetText(""); return end
    local sorted = {}
    for i, r in ipairs(keep) do sorted[i] = r end
    table.sort(sorted, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.t < b.t end)
    local L = {}
    for i, r in ipairs(sorted) do
        if i > 8 then break end
        local cr, cg, cb = colorFor(r.v, r.hi)
        L[#L + 1] = ("%s|cff%02x%02x%02x%s %d|r  |cff8a8a95(%d-%d)|r"):format(i == 1 and "|cffffd24a> |r" or "", cr * 255, cg * 255, cb * 255, short(r.name), r.v, r.lo, r.hi)
    end
    f.board:SetText(table.concat(L, "\n"))
end

-- state of the current spin
local spin = nil   -- { start, lo, hi, result, landed, landAt, nextTick, shown }

-- show the real roll result
local function land(f, s)
    s.landed = true
    s.landAt = GetTime()
    local v = s.result
    f.num:SetText(tostring(v))
    local r, g, b = colorFor(v, s.hi)
    f.num:SetTextColor(r, g, b)
    f.word:SetText(wordFor(v, s.hi))
    f.word:SetTextColor(r, g, b)
    f.burst:SetVertexColor(r, g, b)
    local p = (s.hi > 1) and (v - 1) / (s.hi - 1) or 1
    if v == s.hi then snd("LEVELUP", 888)
    elseif v == 1 then snd("IG_QUEST_FAILED", 847)
    elseif p >= 0.7 then snd("UI_EPICLOOT_TOAST", 31578)
    else snd("LOOT_WINDOW_COIN_SOUND", 120) end
end

-- spin the numbers, slowing down until they land
local function onUpdate(f, elapsed)
    local s = spin
    if not s then return end
    local now = GetTime()
    local t = now - s.start
    if not s.landed then
        f.die:SetRotation((t * 14) % (2 * math.pi))
        -- ticks get slower as the spin runs out (from about 30 a second down to 5)
        if now >= s.nextTick then
            local frac = math.min(1, t / SPIN)
            local gap = 0.03 + 0.17 * frac * frac
            s.nextTick = now + gap
            local fake = math.random(s.lo, s.hi)
            f.num:SetText(tostring(fake))
            local r, g, b = colorFor(fake, s.hi)
            f.num:SetTextColor(r * 0.7 + 0.3, g * 0.7 + 0.3, b * 0.7 + 0.3)
            snd("IG_MAINMENU_OPTION_CHECKBOX_ON", 856)
        end
        if s.sendAt and now >= s.sendAt then s.sendAt = nil; s.sentAt = now; R.Send(s.lo, s.hi) end
        if s.result and not s.sendAt then land(f, s)
        elseif s.sentAt and now - s.sentAt > 4 and not s.result then
            R.Log("no result after " .. math.floor(t) .. "s")
            f.num:SetText("?"); f.num:SetTextColor(0.7, 0.7, 0.7)
            f.word:SetText(s.secretSeen and "The game hid the result from addons" or "Could not read the result (/et roll debug)")
            f.word:SetTextColor(0.7, 0.7, 0.7)
            s.landed, s.landAt = true, now
        end
        return
    end
    -- landed: pop the number, flare the burst, then fade
    local lt = now - s.landAt
    local pop = (lt < 0.25) and (1.7 - 0.7 * (lt / 0.25)) or 1
    f.num:SetScale(pop)
    f.die:SetRotation(0)
    if lt < 0.9 then
        f.burst:SetAlpha(0.9 * (1 - lt / 0.9))
        f.burst:SetRotation(lt * 2)
        f.burst:SetSize(120 + 160 * lt, 120 + 160 * lt)
    else
        f.burst:SetAlpha(0)
    end
    if lt > HOLD then
        local a = 1 - (lt - HOLD) / 0.6
        if a <= 0 then f:Hide(); f:SetAlpha(1); f:SetScript("OnUpdate", nil); spin = nil; return end
        f:SetAlpha(a)
    end
end

-- start the roll show
local function startShow(lo, hi, who)
    local f = makeShow()
    f:SetAlpha(1)
    f.num:SetScale(1)
    f.burst:SetAlpha(0)
    f.title:SetText(who and (short(who) .. " rolls " .. lo .. "-" .. hi) or ("Rolling " .. lo .. "-" .. hi))
    f.word:SetText("")
    spin = { start = GetTime(), lo = lo, hi = hi, nextTick = 0 }
    f:SetScript("OnUpdate", onUpdate)
    paintBoard()
    f:Show()
    return f
end

---------------------------------------------------------------------
-- rolling and reading results
---------------------------------------------------------------------
local function logLine(t)
    local d = D()
    d.diag = d.diag or {}
    table.insert(d.diag, 1, date("%H:%M:%S") .. " " .. t)
    while #d.diag > 12 do table.remove(d.diag) end
end
R.Log = logLine

-- send /roll
local function sendRoll(lo, hi)
    local ok = pcall(function()
        if _G.RandomRoll then RandomRoll(lo, hi)
        elseif C_RandomRoll and C_RandomRoll.RandomRoll then C_RandomRoll.RandomRoll(lo, hi)
        else error("no roll") end
    end)
    local how = ok and "RandomRoll" or "none"
    if not ok and SlashCmdList and SlashCmdList.RANDOM then
        local ok2 = pcall(SlashCmdList.RANDOM, lo .. " " .. hi)
        how = ok2 and "slash" or "failed"
    end
    logLine(("roll %d-%d sent by %s"):format(lo, hi, how))
    if R.pending then R.pending.at = GetTime() end
end
R.Send = sendRoll

-- the spin starts at once; the real /roll goes out near the end of it, and the number lands the moment the game answers,
-- so your chat line and the big number appear together
function R.Roll(hi, lo)
    lo, hi = tonumber(lo) or 1, tonumber(hi) or D().max or 100
    if hi < lo then lo, hi = hi, lo end
    if spin and not spin.landed then return end      -- one roll at a time
    R.pending = { lo = lo, hi = hi, at = GetTime() }
    startShow(lo, hi)
    spin.sendAt = GetTime() + SPIN - LEAD
    snd("IG_ABILITY_PAGE_TURN", 836)
end

-- read a roll line: the game's own wording first, then a looser match ("<name> ... 57 (1-100)")
local function parse(msg)
    local clean = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    local who, v, lo, hi = clean:match(pattern())
    if not who then
        v, lo, hi = clean:match("(%d+)%s*%((%d+)%s*[%-\226\128\147]+%s*(%d+)%)")
        if v then who = clean:match("^%s*([^%s]+)") end
    end
    return who, tonumber(v), tonumber(lo), tonumber(hi)
end
R.Parse = parse

-- the last few system lines, kept so a "no answer" can be looked into (/et roll debug)
local function note(kind, msg)
    local text = (type(msg) == "string" and not secret(msg)) and msg:sub(1, 120) or ("<" .. (secret(msg) and "secret" or type(msg)) .. ">")
    R.Log(kind .. ": " .. text)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_SYSTEM", "CHAT_MSG_TEXT_EMOTE" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, msg)
    if R.pending and GetTime() - R.pending.at < 6 then note(event, msg) end
    if type(msg) ~= "string" or secret(msg) then
        if spin and not spin.result and secret(msg) then spin.secretSeen = true end
        return
    end
    local who, v, lo, hi = parse(msg)
    if not (who and v and lo and hi) then return end
    table.insert(R.recent, { name = who, v = v, lo = lo, hi = hi, t = GetTime() })
    -- this client puts a surname after the name ("Kaelra Ashvale rolls 86"), so match on the first name
    local me = UnitName and UnitName("player")
    local first = short(who):match("^(%S+)") or short(who)
    local mine = me and (short(who) == me or first == me)
    if mine and spin and not spin.result and spin.lo == lo and spin.hi == hi then
        spin.result = v
        paintBoard()
        return
    end
    -- someone else's roll (or yours from typing /roll): show it straight away without the long spin
    if not (spin and not spin.landed) then
        local f = startShow(lo, hi, not mine and who or nil)
        spin.start = GetTime() - SPIN + (mine and 0.6 or 0.35)   -- a short spin
        spin.result = v
    else
        paintBoard()
    end
end)

---------------------------------------------------------------------
-- the button
---------------------------------------------------------------------
local RANGES = { 100, 20, 6, 1000 }
-- the roll button
function R.Button()
    if R.btn then return R.btn end
    local b = CreateFrame("Button", "EvertallyRollButton", UIParent)
    b:SetSize(40, 40)
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true); b:SetClampedToScreen(true)
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.evRight = true
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints(b)
    b.icon:SetTexture("Interface\\Icons\\INV_Misc_Dice_02")
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.ring = b:CreateTexture(nil, "OVERLAY")
    b.ring:SetPoint("TOPLEFT", -2, 2); b.ring:SetPoint("BOTTOMRIGHT", 2, -2)
    b.ring:SetColorTexture(0.95, 0.75, 0.25, 0.0)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetPoint("TOPLEFT", -2, 2); b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
    b.edge:SetColorTexture(0.95, 0.75, 0.25, 0.9)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.lbl = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.lbl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    local function paint() b.lbl:SetText(tostring(D().max or 100)) end
    b:SetScript("OnDragStart", function(self) if IsShiftKeyDown() or not D().locked then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        D().pos = { p, rp, x, y }
    end)
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            local items = { { text = "Roll range", header = true } }
            for _, n in ipairs(RANGES) do
                items[#items + 1] = { text = "1 - " .. n, checked = (D().max == n), onClick = function() D().max = n; paint() end }
            end
            items[#items + 1] = { separator = true }
            items[#items + 1] = { text = "Hide this button  (/et roll show brings it back)", onClick = function() D().shown = false; self:Hide() end }
            if ns.Menu then ns.Menu:Open(self, items) end
            return
        end
        R.Roll(D().max or 100)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Roll 1-" .. (D().max or 100))
        GameTooltip:AddLine("Click: roll    Right-click: range    Drag: move", 0.7, 0.7, 0.75)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local pos = D().pos
    if pos then b:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else b:SetPoint("CENTER", UIParent, "CENTER", 260, -140) end
    paint()
    R.btn = b
    return b
end

-- /et roll commands
function R.Slash(arg)
    arg = tostring(arg or ""):lower()
    if arg == "show" then D().shown = true; R.Button():Show(); return end
    if arg == "hide" then D().shown = false; if R.btn then R.btn:Hide() end; return end
    if arg == "debug" then
        ns:Print("Roll: the game's roll wording is: " .. tostring(_G.RANDOM_ROLL_RESULT) .. "   match pattern: " .. pattern())
        for i, line in ipairs(D().diag or {}) do print(("  %d. %s"):format(i, line)) end
        if not (D().diag and D().diag[1]) then print("  (no system lines seen during a roll yet)") end
        return
    end
    local a, b = arg:match("^(%d+)%s*%-?%s*(%d*)$")
    if a then
        if b and b ~= "" then R.Roll(tonumber(b), tonumber(a)) else R.Roll(tonumber(a)) end
        return
    end
    R.Roll(D().max or 100)
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function()
    local b = R.Button()
    if D().shown == false then b:Hide() else b:Show() end
end)
