-- Zone Guide window (the Zones module's UI): tabs on top, zone list (left), where-to-go detail (right).
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local W = ns.Widgets
local Art = ns.Art
local Z = ns.Zones
local floor = math.floor

local UI = {}
Z.UI = UI
UI.collapsed = { done = true, skipped = true, locked = true }

local COLORS = {
    red = { 1, 0.3, 0.3 }, orange = { 1, 0.6, 0.25 }, yellow = { 1, 0.85, 0.1 },
    green = { 0.35, 0.85, 0.35 }, grey = { 0.6, 0.6, 0.6 },
}
local ACCENT = { 0.9, 0.65, 0.3 }
local WHITE = "Interface\\Buttons\\WHITE8X8"
local FRAME_W, FRAME_H = 920, 700
local ZONE_W = 290
local LEFT, TOP = 20, 80
local RX = LEFT + ZONE_W + 24
local RW = FRAME_W - RX - 22
-- right column, measured from the top of the frame (generous gaps so nothing sits on the banner)
local HEAD_Y = TOP + 8               -- banner top
local HEAD_H = 46                    -- banner height
local INFO_Y = HEAD_Y + HEAD_H + 12  -- "x of y done"
local NEXT_Y = INFO_Y + 26           -- "Start at ..." line
local BAR_Y = NEXT_Y + 32            -- progress bar
local WHY_Y = BAR_Y + 30             -- "Why this zone" box
local WHY_H = 98
local LIST_Y = WHY_Y + WHY_H + 8     -- quest list / travel panel
local FOOT = 40                      -- room for the footer line

local TABS = {
    { "route", "Level route" }, { "fit", "Best for me" }, { "almost", "Nearly done" }, { "progress", "In progress" },
    { "all", "All zones" }, { "dungeons", "Dungeons" }, { "class", "Class & Prof." },
}
local TAB_HELP = {
    route = "The classic levelling route, in order, like an online guide. The crowned stop is where to go now; grey stops are done. Counts are the quests that zone still has for you.",
    fit = "Ranked by quests you can do now + quests already in your log, minus travel time. Top pick first.",
    almost = "Zones that are 50% or more done, fewest quests left first.",
    progress = "Zones you have started but not finished.",
    all = "Every zone, lowest level first.",
    dungeons = "Dungeon quests (group content).",
    class = "Your own class quests and profession quests.",
}
local SORTS = { { "level", "Sort: level" }, { "nearest", "Sort: nearest" } }

local function labelFor(list, value)
    for _, e in ipairs(list) do if e[1] == value then return e[2] end end
    return tostring(value)
end

local function nextValue(list, value)
    local idx = 1
    for i, e in ipairs(list) do if e[1] == value then idx = i end end
    return list[(idx % #list) + 1][1]
end

local function hex(c) return string.format("|cff%02x%02x%02x", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255)) end

local function styleFS(fs, size)
    ns.Window.Style(nil, fs, size)
end

---------------------------------------------------------------------
-- Frame around a region: dark outline, bronze rim, inner shadow line, gold corner studs
---------------------------------------------------------------------
local function frameAround(parent, a, b, pad)
    pad = pad or 3
    local fr = CreateFrame("Frame", nil, parent)
    fr:SetPoint("TOPLEFT", a, "TOPLEFT", -pad, pad)
    fr:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", pad, -pad)
    fr:SetFrameLevel(math.max(0, parent:GetFrameLevel() + 1))
    local function line(layer, r, g, bl, al, thick, inset)
        for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true }, { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
            local t = fr:CreateTexture(nil, "OVERLAY", nil, layer)
            t:SetColorTexture(r, g, bl, al)
            local sx = e[1]:find("LEFT") and inset or -inset
            local sy = e[1]:find("TOP") and -inset or inset
            local ex = e[2]:find("LEFT") and inset or -inset
            local ey = e[2]:find("TOP") and -inset or inset
            t:SetPoint(e[1], fr, e[1], sx, sy); t:SetPoint(e[2], fr, e[2], ex, ey)
            if e[3] then t:SetHeight(thick) else t:SetWidth(thick) end
        end
    end
    line(0, 0.05, 0.03, 0.01, 1, 3, 0)          -- dark outer
    line(1, 0.70, 0.54, 0.25, 1, 1, 1)          -- bronze rim
    line(2, 0, 0, 0, 0.6, 1, 2)                 -- inner shadow
    for _, c in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local st = fr:CreateTexture(nil, "OVERLAY", nil, 3)
        st:SetColorTexture(0.95, 0.78, 0.35, 1); st:SetSize(5, 5)
        st:SetPoint("CENTER", fr, c, c:find("LEFT") and 1 or -1, c:find("TOP") and -1 or 1)
        local hi = fr:CreateTexture(nil, "OVERLAY", nil, 4)
        hi:SetColorTexture(1, 0.95, 0.7, 1); hi:SetSize(2, 2)
        hi:SetPoint("CENTER", st, "CENTER", -0.5, 0.5)
    end
    return fr
end

---------------------------------------------------------------------
-- Styled progress bar: bronze frame, dark track, glossy fill (flat textures only, so nothing can go missing)
---------------------------------------------------------------------
local function makeBar(parent, w, h)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(w, h)
    b.w, b.h = w, h
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetAllPoints(b)
    b.edge:SetColorTexture(0.62, 0.48, 0.22, 1)
    b.track = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.track:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.track:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.track:SetColorTexture(0.04, 0.035, 0.03, 0.96)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetTexture(WHITE)
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    b.shine = b:CreateTexture(nil, "OVERLAY")
    b.shine:SetTexture(WHITE)
    b.shine:SetPoint("TOPLEFT", b.fill, "TOPLEFT", 0, 0)
    b.shine:SetPoint("TOPRIGHT", b.fill, "TOPRIGHT", 0, 0)
    b.shine:SetHeight(math.max(1, floor(h / 2) - 1))
    b.shine:SetVertexColor(1, 1, 1, 0.22)
    function b:Set(pct, c)
        local fw = floor((self.w - 2) * math.max(0, math.min(1, pct or 0)) + 0.5)
        if fw < 1 then self.fill:Hide(); self.shine:Hide() else
            self.fill:Show(); self.shine:Show(); self.fill:SetWidth(fw)
        end
        c = c or { 0.3, 0.75, 0.35 }
        self.fill:SetVertexColor(c[1], c[2], c[3], 1)
    end
    return b
end

---------------------------------------------------------------------
-- Row rendering
---------------------------------------------------------------------
-- gold-rimmed level plaque: dark outline, bronze rim, tinted face with a little shine
local function ensureChip(row)
    if row.chip then return end
    row.chipOut = row:CreateTexture(nil, "ARTWORK", nil, 0)
    row.chipOut:SetColorTexture(0.06, 0.04, 0.02, 1)
    row.chipRim = row:CreateTexture(nil, "ARTWORK", nil, 1)
    row.chipRim:SetColorTexture(0.78, 0.6, 0.28, 1)
    row.chip = row:CreateTexture(nil, "ARTWORK", nil, 2)
    row.chip:SetTexture(WHITE)
    row.chip:SetSize(44, 15)
    row.chipOut:SetPoint("TOPLEFT", row.chip, "TOPLEFT", -2, 2); row.chipOut:SetPoint("BOTTOMRIGHT", row.chip, "BOTTOMRIGHT", 2, -2)
    row.chipRim:SetPoint("TOPLEFT", row.chip, "TOPLEFT", -1, 1); row.chipRim:SetPoint("BOTTOMRIGHT", row.chip, "BOTTOMRIGHT", 1, -1)
    row.chipShine = row:CreateTexture(nil, "ARTWORK", nil, 3)
    row.chipShine:SetTexture(WHITE)
    row.chipShine:SetPoint("TOPLEFT", row.chip, "TOPLEFT", 0, 0); row.chipShine:SetPoint("TOPRIGHT", row.chip, "TOPRIGHT", 0, 0)
    row.chipShine:SetHeight(6)
    row.chipShine:SetVertexColor(1, 1, 1, 0.22)
    row.chipText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.chipText:SetPoint("CENTER", row.chip, "CENTER", 0, 0)
    ns.Window.Style(nil, row.chipText, 10)
end

local function renderZone(row, item)
    local s = item.s
    ensureChip(row)
    row.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], item.selected and 0.20 or 0)
    row.bar:Hide()
    if not row.mb then
        row.mb = makeBar(row, ZONE_W - 128, 8)
        row.mb:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 60, 5)
        row.pct = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.pct:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 3)
        row.pct:SetJustifyH("RIGHT")
        row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.sub:SetJustifyH("LEFT")
        row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 60, 17)
        row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    end
    local tier = s.tier and s.tier > 0 and Z.TIERS[s.tier]
    local isRoute = (Z.db.listFilter == "route") and s.leg
    row.mb:SetShown(not isRoute); row.pct:SetShown(not isRoute)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 60, isRoute and 7 or 17)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.mb:Set(s.pct, tier and tier[3] or { 0.30, 0.72, 0.36 })
    row.pct:SetText(string.format("|cffd8d0b8%d%%|r", floor(s.pct * 100 + 0.5)))
    local filter = Z.db.listFilter
    local right
    if filter == "route" and s.leg then
        local l = s.leg
        if l.now and l.travel then right = (l.travel < 0.5) and "|cff73ccffYou are here|r" or string.format("|cffffd100~%d min|r", floor(l.travel + 0.5))
        else right = "" end
    elseif filter == "fit" then
        local tr = s.travel
        if not tr then right = ""
        elseif tr.kind == "here" then right = "|cff73ccffYou are here|r"
        elseif tr.min then
            local c = tr.min <= 6 and COLORS.green or (tr.min <= 14 and COLORS.yellow or COLORS.red)
            right = string.format("%s%s|r", hex(c), (Z.MinutesText(tr.min):gsub("about ", "~")))
        else right = "|cff9a9a9atravel ?|r" end
    elseif filter == "almost" then
        right = string.format("|cffb0b0b0%d left|r", s.total - s.done)
    else
        right = string.format("|cffb0b0b0%d/%d|r", s.done, s.total)
    end
    row.right:SetWidth(100)
    row.right:SetText(right)
    row.right:ClearAllPoints()
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -6)
    local bits = {}
    if filter == "route" and s.leg then
        local l = s.leg
        if l.empty then bits[#bits + 1] = "|cff8a8a8adone - skip|r"
        else
            if l.ready > 0 then bits[#bits + 1] = string.format("%s%d to pick up|r", hex(COLORS.yellow), l.ready) end
            if l.log > 0 then bits[#bits + 1] = string.format("|cff7fe08a%d in your log|r", l.log) end
        end
        if l.note then bits[#bits + 1] = "|cff9a9aa5" .. l.note .. "|r" end
    elseif (s.ready or 0) > 0 then bits[#bits + 1] = string.format("%s%d ready|r", hex(COLORS.yellow), s.ready) end
    if (s.log or 0) > 0 then bits[#bits + 1] = string.format("|cff7fe08a%d in your log|r", s.log) end
    if #bits == 0 then bits[1] = "|cff8a8a8anothing for your level yet|r" end
    row.sub:SetText(table.concat(bits, "  |cff666666-|r  "))
    row.left:ClearAllPoints()
    row.left:SetPoint("TOPLEFT", row, "TOPLEFT", 60, -6)
    row.left:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
    row.chip:ClearAllPoints()
    row.chip:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -8)
    local lo, hi = s.rlo or s.lo, s.rhi or s.hi
    local lvl = (Z.profile and Z.profile.level) or 0
    -- level chip: gold = your level fits, red = still too high, grey = you have outgrown it
    local cr, cg, cb = 0.95, 0.74, 0.30
    if lvl < lo then cr, cg, cb = 0.78, 0.30, 0.28 elseif lvl > hi then cr, cg, cb = 0.42, 0.42, 0.48 end
    row.chip:SetVertexColor(cr * 0.8, cg * 0.8, cb * 0.8, 1)
    row.chipRim:SetVertexColor(math.min(1, cr + 0.1), math.min(1, cg + 0.1), math.min(1, cb + 0.1), 1)
    row.chipText:SetText(string.format("%d-%d", lo, hi))
    row.chipText:SetTextColor(1, 1, 1)
    local name = s.name
    if filter == "route" and s.leg then
        name = (s.leg.now and (Art.icon("crown", 14) .. " |cffffd24a" .. name .. "|r  |cff7fe08aGO HERE NOW|r")) or (s.leg.empty and ("|cff6a6a70" .. name .. "|r")) or name
        if s.tier and s.tier > 0 then name = name .. " " .. Art.tier(s.tier, 14) end
        row.left:SetText(name)
        row.left:SetTextColor(1, 1, 1)
        return
    elseif s.rank == 1 then name = Art.icon("crown", 14) .. " " .. name
    elseif s.rank then name = string.format("|cff9a9a9a%d.|r %s", s.rank, name) end
    if s.tier and s.tier > 0 then name = name .. " " .. Art.tier(s.tier, 14) end
    if s.enemy then name = name .. " |cff886666(other faction)|r" end
    if s.zone == UI.hereZone then name = name .. " " .. Art.icon("pin", 13) end
    row.left:SetText(name)
    row.left:SetTextColor(1, 1, 1)
end

local function describe(e)
    local loc = e.loc
    if not loc or not loc.npc then return "" end
    if loc.x then return string.format("%s (%.0f, %.0f)", loc.npc, loc.x, loc.y) end
    return loc.npc
end

local function renderQuest(row, item)
    row.hl:SetColorTexture(1, 1, 1, 0)
    row.bar:Hide()
    row.right:SetWidth(210)
    row.left:ClearAllPoints()
    row.left:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    if item.kind == "header" then
        row.right:SetText("")
        row.left:SetText(item.text)
        row.left:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
        row.hl:SetColorTexture(1, 1, 1, 0.05)
        return
    elseif item.kind == "note" then
        row.right:SetText("")
        row.left:SetText(item.text)
        row.left:SetTextColor(0.6, 0.6, 0.65)
        return
    elseif item.kind == "hub" then
        row.left:SetText(string.format("%s |cffffffff%s|r  |cffb0b0b0%s|r", Art.icon("pin", 13), item.name,
            item.x and string.format("(%.0f, %.0f)", item.x, item.y) or ""))
        row.left:SetTextColor(1, 1, 1)
        local parts = {}
        if item.pick > 0 then parts[#parts + 1] = item.pick .. " to pick up" end
        if item.turn > 0 then parts[#parts + 1] = item.turn .. " to turn in" end
        row.right:SetText("|cff7fe08a" .. table.concat(parts, ", ") .. "|r")
        row.hl:SetColorTexture(0.3, 0.8, 0.4, 0.08)
        return
    end
    local e = item.e
    local rec = e.rec
    local ICON = { available = "quest", log = "log", done = "check", locked = "lock" }
    local pre = ICON[e.state] and (Art.icon(ICON[e.state], 13) .. " ") or "      "
    row.left:SetText(string.format("%s[%d] %s", pre, rec.lvl, rec.name))
    local c
    if e.state == "available" then c = COLORS[e.color] or COLORS.yellow
    elseif e.state == "log" then c = { 1, 0.85, 0.1 }
    elseif e.state == "done" then c = { 0.45, 0.75, 0.45 }
    elseif e.state == "skipped" then c = { 0.5, 0.5, 0.5 }
    else c = { 0.65, 0.65, 0.7 } end
    row.left:SetTextColor(c[1], c[2], c[3])
    local r
    if e.state == "available" then r = describe(e)
    elseif e.state == "log" then r = "turn in: " .. describe(e)
    elseif e.state == "locked" then r = e.why or ""
    elseif e.state == "skipped" then r = "skipped - right-click to restore"
    else r = describe(e) end
    row.right:SetText("|cffb0b0b0" .. r .. "|r")
end

local function tooltipFill(item, tt)
    if item.kind == "header" then
        tt:AddLine("Section", 1, 0.82, 0)
        tt:AddLine("Click to open or close this list.", 0.8, 0.8, 0.8)
        return
    elseif item.kind == "hub" then
        tt:AddLine(item.name, 1, 0.82, 0)
        tt:AddLine("A quest hub: several of your open quests start or finish here.", 0.8, 0.8, 0.8, true)
        tt:AddLine(string.format("%d to pick up, %d to turn in", item.pick or 0, item.turn or 0), 0.5, 0.9, 0.55)
        tt:AddLine("Click: set a map waypoint and open the map", 0.7, 0.7, 0.7)
        return
    elseif item.kind ~= "quest" then
        return false
    end
    local e = item.e
    local rec = e.rec
    local GameTooltip = tt
    GameTooltip:AddLine(rec.name)
    GameTooltip:AddLine(string.format("Quest level %d, requires level %d", rec.lvl, rec.minLvl), 0.8, 0.8, 0.8)
    local start, finish = Z:Locate(rec, "start"), Z:Locate(rec, "finish")
    if start and start.npc then
        GameTooltip:AddLine("Starts: " .. describe({ loc = start }), 0.6, 0.9, 0.6)
    end
    if finish and finish.npc then
        GameTooltip:AddLine("Turn in: " .. describe({ loc = finish }), 0.6, 0.8, 1)
    end
    if e.why then GameTooltip:AddLine("Locked: " .. e.why, 1, 0.6, 0.4) end
    for _, line in ipairs(Z:Requirements(rec)) do GameTooltip:AddLine(line, 0.6, 0.6, 0.65) end
    if e.state ~= "done" then
        GameTooltip:AddLine(e.state == "log" and "Click: open it in your quest log" or "Click: set a map waypoint and open the map", 0.7, 0.7, 0.7)
        GameTooltip:AddLine(e.state == "skipped" and "Right-click: count it again"
            or "Right-click: can't finish this one (removes it from the total)", 0.7, 0.7, 0.7)
    end
end

local function zoneTipFill(item, tt)
    local s = item.s
    tt:AddLine(s.name, 1, 0.82, 0)
    tt:AddLine(string.format("Levels %d-%d", s.rlo or s.lo, s.rhi or s.hi), 0.8, 0.8, 0.8)
    tt:AddLine(string.format("%d of %d quests done (%d%%)", s.done, s.total, floor(s.pct * 100 + 0.5)), 0.8, 0.8, 0.8)
    if s.ready and s.ready > 0 then
        tt:AddLine(string.format("%d quests you can do right now at your level", s.ready), 0.5, 0.9, 0.55)
    end
    if s.pros then
        tt:AddLine(" ")
        for _, t in ipairs(s.pros) do tt:AddLine("+ " .. t, 0.5, 0.9, 0.55) end
        for _, t in ipairs(s.cons or {}) do tt:AddLine("- " .. t, 1, 0.5, 0.45) end
    end
    if s.tier and s.tier > 0 then
        local T = Z.TIERS[s.tier]
        tt:AddLine(T[2] .. " reached", T[3][1], T[3][2], T[3][3])
    end
    if s.enemy then tt:AddLine("Mostly the other faction's zone", 0.9, 0.5, 0.5) end
    if s.zone == UI.hereZone then tt:AddLine("You are here", 0.45, 0.8, 1) end
    tt:AddLine("Click to see its quests", 0.7, 0.7, 0.7)
end

---------------------------------------------------------------------
-- Zone mini map: the game's own map art with a dot for every quest giver / turn-in spot
---------------------------------------------------------------------
local MAP_W = 392
local MAX_DOTS = 40

local function dotColor(h)
    if h.turn > 0 and h.pick == 0 then return 0.35, 0.95, 0.45 end        -- turn in only
    if h.turn > 0 then return 0.55, 0.95, 0.35 end                          -- both
    return 1, 0.84, 0.12                                                      -- pick up
end

function UI:BuildMap(f)
    local ph = FRAME_H - LIST_Y - FOOT
    local mp = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mp:SetSize(RW, ph)
    mp:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -LIST_Y)
    mp:SetFrameLevel(f:GetFrameLevel() + 20)
    mp:EnableMouse(true)
    Art.Panel(mp, { corner = 20, color = { 0.9, 0.65, 0.3 } })
    mp:Hide()
    self.mapPanel = mp
    mp.title = mp:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mp.title:SetPoint("TOPLEFT", mp, "TOPLEFT", 10, -10)
    local back = W.Button(mp, "Back to quests", 110, function() UI:SetMap(false) end)
    back:SetHeight(20)
    back:SetPoint("TOPRIGHT", mp, "TOPRIGHT", -8, -7)
    back:SetTip("Back to quests", "Hides the map and shows the quest list again. The Zone map button brings it back.")

    local mh = floor(MAP_W * 668 / 1002)
    local holder = CreateFrame("Frame", nil, mp)
    holder:SetSize(MAP_W, mh)
    holder:SetPoint("TOPLEFT", mp, "TOPLEFT", 10, -34)
    if holder.SetClipsChildren then pcall(holder.SetClipsChildren, holder, true) end
    holder.bg = holder:CreateTexture(nil, "BACKGROUND")
    holder.bg:SetAllPoints(holder)
    holder.bg:SetColorTexture(0.08, 0.07, 0.05, 1)
    holder.tiles = {}
    self.mapHolder, self.mapH = holder, mh
    holder.empty = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    holder.empty:SetPoint("CENTER", holder, "CENTER", 0, 0)
    holder.empty:SetText("No map picture for this zone,\nbut the dots still show where things are.")
    holder.empty:SetTextColor(0.7, 0.7, 0.7)
    -- grid so the dots always have something to sit on
    holder.grid = {}
    for i = 1, 9 do
        local v = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
        v:SetColorTexture(1, 1, 1, 0.05); v:SetSize(1, mh); v:SetPoint("TOPLEFT", holder, "TOPLEFT", floor(MAP_W * i / 10), 0)
        local hz = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
        hz:SetColorTexture(1, 1, 1, 0.05); hz:SetSize(MAP_W, 1); hz:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -floor(mh * i / 10))
        holder.grid[#holder.grid + 1] = v; holder.grid[#holder.grid + 1] = hz
    end
    local edge = CreateFrame("Frame", nil, mp)
    edge:SetPoint("TOPLEFT", holder, "TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 1, -1)
    edge:SetFrameLevel(holder:GetFrameLevel() + 6)
    for _, pt in ipairs({ { "TOPLEFT", "TOPRIGHT", 1, 0 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 1, 0 }, { "TOPLEFT", "BOTTOMLEFT", 0, 1 }, { "TOPRIGHT", "BOTTOMRIGHT", 0, 1 } }) do
        local t = edge:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(0.62, 0.48, 0.22, 1)
        t:SetPoint(pt[1], edge, pt[1]); t:SetPoint(pt[2], edge, pt[2])
        if pt[3] == 1 then t:SetHeight(1) else t:SetWidth(1) end
    end

    holder.dots = {}
    local dotLayer = CreateFrame("Frame", nil, holder)
    dotLayer:SetAllPoints(holder)
    dotLayer:SetFrameLevel(holder:GetFrameLevel() + 4)
    self.dotLayer = dotLayer
    for i = 1, MAX_DOTS do
        local d = CreateFrame("Button", nil, dotLayer)
        d:SetSize(16, 16)
        -- the game's own quest marks: a soft shadow, the mark, and a small number tag
        d.shadow = d:CreateTexture(nil, "ARTWORK")
        d.shadow:SetPoint("TOPLEFT", d, "TOPLEFT", 2, -2); d.shadow:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 2, -2)
        d.shadow:SetVertexColor(0, 0, 0, 0.65)
        d.fill = d:CreateTexture(nil, "OVERLAY")
        d.fill:SetAllPoints(d)
        d.tag = d:CreateTexture(nil, "OVERLAY", nil, 2)
        d.tag:SetSize(13, 13)
        d.tag:SetPoint("TOP", d, "BOTTOM", 0, 5)
        d.tag:SetColorTexture(0.05, 0.04, 0.03, 0.9)
        d.num = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        d.num:SetPoint("CENTER", d.tag, "CENTER", 0, 0)
        d.num:SetTextColor(1, 0.9, 0.5)
        d:SetScript("OnClick", function(self) if self.hub then Z:Waypoint(self.hub.loc) end end)
        d:SetScript("OnEnter", function(self)
            if not self.hub then return end
            W.ShowTip(self, function(tt)
                local h = self.hub
                tt:AddLine(h.name, 1, 0.82, 0)
                if h.x then tt:AddLine(string.format("(%.0f, %.0f)", h.x, h.y), 0.7, 0.7, 0.7) end
                for _, n in ipairs(h.names) do tt:AddLine(n.text, n.r, n.g, n.b) end
                tt:AddLine("Click: set a map waypoint", 0.6, 0.6, 0.6)
            end)
        end)
        d:SetScript("OnLeave", W.HideTip)
        d:Hide()
        holder.dots[i] = d
    end
    -- you are here
    local me = CreateFrame("Frame", nil, dotLayer)
    me:SetSize(12, 12)
    me:SetFrameLevel(dotLayer:GetFrameLevel() + 5)
    me:SetSize(22, 22)
    me.fill = me:CreateTexture(nil, "OVERLAY"); me.fill:SetAllPoints(me)
    Art.SetIcon(me.fill, "pin")
    me:Hide()
    self.mapMe = me

    -- right column: numbered stops
    local lx = 10 + MAP_W + 12
    mp.listTitle = mp:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mp.listTitle:SetPoint("TOPLEFT", mp, "TOPLEFT", lx, -36)
    mp.listTitle:SetText("Stops, busiest first")
    mp.listTitle:SetTextColor(0.9, 0.65, 0.3)
    mp.rows = {}
    for i = 1, 12 do
        local b = CreateFrame("Button", nil, mp)
        b:SetSize(RW - lx - 10, 20)
        b:SetPoint("TOPLEFT", mp, "TOPLEFT", lx, -52 - (i - 1) * 21)
        b.hl = b:CreateTexture(nil, "BACKGROUND"); b.hl:SetAllPoints(b); b.hl:SetColorTexture(1, 1, 1, 0)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b, "LEFT", 2, 0); b.text:SetPoint("RIGHT", b, "RIGHT", -2, 0)
        b.text:SetJustifyH("LEFT")
        b:SetScript("OnClick", function(self) if self.hub then Z:Waypoint(self.hub.loc) end end)
        b:SetScript("OnEnter", function(self) self.hl:SetColorTexture(1, 1, 1, 0.1) end)
        b:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0) end)
        b:Hide()
        mp.rows[i] = b
    end
    mp.legend = mp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mp.legend:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -8)
    mp.legend:SetWidth(RW - 20)
    mp.legend:SetJustifyH("LEFT")
    mp.legend:SetText(Art.icon("quest", 14) .. " pick up quests    " .. Art.icon("turnin", 14) .. " turn in    " .. Art.icon("pin", 14) .. " you.  Click a mark or a stop for a map waypoint; the numbers match.")
    mp.legend:SetTextColor(0.7, 0.7, 0.72)
end

function UI:SetMap(on)
    Z.db.mapOpen = on and true or false
    if self.mapBtn then self.mapBtn:SetActive(Z.db.mapOpen) end
    if on and self.travel then self.travel:Hide() end
    if self.mapPanel then
        if on then self.mapPanel:Show(); self:RefreshMap() else self.mapPanel:Hide() end
    end
end

-- paints the map art for a zone (cached per UI map id)
function UI:PaintMapArt(zone)
    local holder = self.mapHolder
    local map = Z.Travel and Z.Travel:MapFor(zone)
    local cm = _G.C_Map
    local tiles
    local lw, lh, tw, th = 1002, 668, 256, 256
    if map and cm and cm.GetMapArtLayers and cm.GetMapArtLayerTextures then
        local ok, layers = pcall(cm.GetMapArtLayers, map)
        local ok2, list = pcall(cm.GetMapArtLayerTextures, map, 1)
        if ok and ok2 and type(layers) == "table" and layers[1] and type(list) == "table" and #list > 0 then
            local l = layers[1]
            lw, lh, tw, th = l.layerWidth or lw, l.layerHeight or lh, l.tileWidth or tw, l.tileHeight or th
            tiles = list
        end
    end
    for _, t in ipairs(holder.tiles) do t:Hide() end
    if not tiles then holder.empty:Show(); return end
    holder.empty:Hide()
    local cols = math.ceil(lw / tw)
    local scale = MAP_W / lw
    local sz = tw * scale
    local szh = th * scale
    for i, id in ipairs(tiles) do
        local t = holder.tiles[i]
        if not t then t = holder:CreateTexture(nil, "BACKGROUND", nil, 2); holder.tiles[i] = t end
        local c, r = (i - 1) % cols, floor((i - 1) / cols)
        t:ClearAllPoints()
        t:SetTexture(id)
        t:SetSize(sz + 0.5, szh + 0.5)
        t:SetPoint("TOPLEFT", holder, "TOPLEFT", c * sz, -r * szh)
        t:Show()
    end
end

function UI:RefreshMap()
    local mp = self.mapPanel
    if not (mp and mp:IsShown() and self.zone and self.mapGroups) then return end
    local zone, groups, s = self.zone, self.mapGroups, self.selStats
    mp.title:SetText("Map: " .. Z:ZoneName(zone))
    styleFS(mp.title, 14)
    self:PaintMapArt(zone)
    local byKey, order = {}, {}
    local root = Z.index and Z.index.root
    local function add(list, kind)
        for _, e in ipairs(list) do
            local loc = e.loc
            if loc and loc.x and loc.npc and (not loc.area or not root or root(loc.area) == zone) then
                local key = loc.npc .. ":" .. tostring(loc.area or 0)
                local h = byKey[key]
                if not h then
                    h = { name = loc.npc, x = loc.x, y = loc.y, loc = loc, pick = 0, turn = 0, names = {} }
                    byKey[key] = h; order[#order + 1] = h
                end
                h[kind] = h[kind] + 1
                local col = kind == "turn" and { 0.5, 0.95, 0.55 } or { 1, 0.9, 0.4 }
                h.names[#h.names + 1] = { text = string.format("%s [%d] %s", kind == "turn" and "?" or "!", e.rec.lvl, e.rec.name), r = col[1], g = col[2], b = col[3] }
            end
        end
    end
    add(groups.log, "turn"); add(groups.available, "pick")
    -- number the stops from where you stand: 1 is the nearest one. Away from this zone, busiest first.
    local mpm, ppx, ppy = nil, nil, nil
    local hereZone = Z:CurrentZone()
    if hereZone and hereZone == zone then mpm, ppx, ppy = Z:PlayerPos() end
    local nearest = ppx and true or false
    if nearest then
        for _, h in ipairs(order) do h.dist = math.abs(h.x - ppx) + math.abs(h.y - ppy) end
    end
    table.sort(order, function(a, b)
        if nearest and math.abs(a.dist - b.dist) > 0.5 then return a.dist < b.dist end
        local ca, cb = a.pick + a.turn, b.pick + b.turn
        if ca ~= cb then return ca > cb end
        return a.name < b.name
    end)
    local holder = self.mapHolder
    for i, d in ipairs(holder.dots) do
        local h = order[i]
        if h then
            local mark = h.turn > 0 and "turnin" or "quest"     -- ? to hand in, ! to pick up
            Art.SetIcon(d.fill, mark)
            Art.SetIcon(d.shadow, mark)
            d.shadow:SetVertexColor(0, 0, 0, 0.65)
            local size = math.min(30, 20 + (h.pick + h.turn) * 2)
            d:SetSize(size, size)
            d:ClearAllPoints()
            d:SetPoint("CENTER", holder, "TOPLEFT", h.x / 100 * MAP_W, -h.y / 100 * self.mapH)
            d.num:SetText(i <= 9 and tostring(i) or "")
            if i <= 9 then d.tag:Show() else d.tag:Hide() end
            d.hub = h
            d:Show()
        else d.hub = nil; d:Hide() end
    end
    for i, b in ipairs(mp.rows) do
        local h = order[i]
        if h then
            local r, g, bb = dotColor(h)
            b.text:SetText(string.format("%s |cffe8d9a8%d|r  %s  |cff9a9a9a%d|r", Art.icon(h.turn > 0 and "turnin" or "quest", 14), i, h.name, h.pick + h.turn))
            b.hub = h; b:Show()
        else b.hub = nil; b:Hide() end
    end
    if #order == 0 then mp.listTitle:SetText("No stops on the map yet") else mp.listTitle:SetText(nearest and "Stops, nearest first" or "Stops, busiest first") end
    -- you are here
    local me = self.mapMe
    me:Hide()
    local here = Z:CurrentZone()
    if here and here == zone then
        local _, px, py = Z:PlayerPos()
        if px then me:ClearAllPoints(); me:SetPoint("CENTER", holder, "TOPLEFT", px / 100 * MAP_W, -py / 100 * self.mapH); me:Show() end
    end
end

---------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------
-- the same native window the hub uses, so Zone Guide looks like the rest of Evertally
local function makeShell()
    for _, tmpl in ipairs({ "PortraitFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, f = pcall(CreateFrame, "Frame", "EvertallyZones", UIParent, tmpl)
        if ok and f then return f, tmpl end
    end
    local f = CreateFrame("Frame", "EvertallyZones", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    Art.Panel(f, { divider = 27 })
    return f, "own"
end

local function shellTitle(f, text)
    if f.SetTitle then pcall(f.SetTitle, f, text); return end
    if f.TitleText then f.TitleText:SetText(text); return end
    if f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text); return end
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOP", f, "TOP", 0, -8); t:SetText(text)
end

local SHELL_TOP = 24
function UI:UpdateSmart()
    local b = self.smartBtn
    if not b then return end
    local on = ns.NextUp and ns.NextUp.IsActive and ns.NextUp:IsActive()
    if b.SetLabel then b:SetLabel(on and "Quest Compass: on" or "Quest Compass: off") end
    if b.SetActive then b:SetActive(on and true or false) end
end

function UI:Create()
    local shell, kind = makeShell()
    self.frame, self.shell = shell, shell
    shell:SetSize(FRAME_W + 24, FRAME_H + SHELL_TOP + 12)
    shell:SetPoint("CENTER", UIParent, "CENTER", 40, 0)
    shell:SetFrameStrata("DIALOG")
    shell:SetMovable(true)
    shell:EnableMouse(true)
    shell:SetClampedToScreen(true)
    shell:RegisterForDrag("LeftButton")
    shell:SetScript("OnDragStart", shell.StartMoving)
    shell:SetScript("OnDragStop", shell.StopMovingOrSizing)
    shellTitle(shell, "Evertally  |cff9a9aa5Zone Guide|r")
    local portrait = Art.Game and Art.Game("compass")
    if portrait and shell.SetPortraitToAsset then pcall(shell.SetPortraitToAsset, shell, portrait) end
    local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 768
    shell:SetScale(math.min(1, (sh - 30) / (FRAME_H + SHELL_TOP + 12)))

    local f = CreateFrame("Frame", nil, shell)
    f:SetPoint("TOPLEFT", shell, "TOPLEFT", 12, -SHELL_TOP)
    f:SetSize(FRAME_W, FRAME_H)
    self.content = f
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0, 0, 0, 0.25)

    self.trophy = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.trophy:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -50)
    self.trophy:SetJustifyH("RIGHT")
    local th = CreateFrame("Frame", nil, f)
    th:SetPoint("TOPLEFT", self.trophy, "TOPLEFT", -4, 4)
    th:SetPoint("BOTTOMRIGHT", self.trophy, "BOTTOMRIGHT", 4, -4)
    th:EnableMouse(true)
    W.Tip(th, "Your trophies", function()
        local T = Z:Trophies()
        local lines = { "Every zone earns a medal as you finish its quests:" }
        for i = 4, 1, -1 do
            local tier = Z.TIERS[i]
            lines[#lines + 1] = string.format("%s%s|r at %d%% - %d zone%s", hex(tier[3]), tier[2], floor(tier[1] * 100),
                T and T.tiers[i] or 0, (T and T.tiers[i] == 1) and "" or "s")
        end
        lines[#lines + 1] = "The percentage at the end is all quests you have done out of all you can do."
        return lines
    end, "ANCHOR_BOTTOM")
    self.trophyHit = th

    -- tabs
    self.tabs = {}
    local x = LEFT
    for _, t in ipairs(TABS) do
        local key = t[1]
        local w = 28 + #t[2] * 6
        local b = W.Button(f, t[2], w, function()
            Z.db.listFilter = key
            UI.zone = nil
            UI:Refresh()
        end)
        b:SetTip(t[2], TAB_HELP[key])
        b:SetHeight(26)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -44)
        x = x + w + 6
        self.tabs[key] = b
    end
    self.tabHelp = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.tabHelp:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT + 2, -(TOP - 6))
    self.tabHelp:SetTextColor(0.6, 0.6, 0.65)
    self.tabHelp:SetJustifyH("LEFT")

    -- left: zones
    self.zoneList = W.List(f, ZONE_W + 8, FRAME_H - TOP - 30 - FOOT, {
        rowHeight = 46,
        render = renderZone,
        onClick = function(item)
            UI.zone = item.s.zone
            UI:Refresh()
        end,
        onEnter = function(item, row) W.ShowTip(row, function(tt) return zoneTipFill(item, tt) end) end,
        onLeave = W.HideTip,
    })
    self.zoneList:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT, -(TOP + 30))

    -- column headers (the same for every row below, so the numbers explain themselves)
    local hf = CreateFrame("Frame", nil, f)
    hf:SetSize(ZONE_W + 8, 20)
    hf:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT, -(TOP + 10))
    hf.bg = hf:CreateTexture(nil, "BACKGROUND")
    hf.bg:SetAllPoints(hf); hf.bg:SetColorTexture(0.16, 0.115, 0.06, 0.95)
    hf.line = hf:CreateTexture(nil, "ARTWORK")
    hf.line:SetColorTexture(0.7, 0.54, 0.25, 0.9); hf.line:SetHeight(1)
    hf.line:SetPoint("BOTTOMLEFT", hf, "BOTTOMLEFT", 0, 0); hf.line:SetPoint("BOTTOMRIGHT", hf, "BOTTOMRIGHT", 0, 0)
    local function hlabel(text, point, x)
        local fs = hf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint(point, hf, point, x, 0); fs:SetText(text); fs:SetTextColor(0.95, 0.78, 0.35)
        return fs
    end
    hf.lvl = hlabel("Level", "LEFT", 8)
    hf.zone = hlabel("Zone", "LEFT", 60)
    hf.what = hf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hf.what:SetPoint("LEFT", hf.zone, "RIGHT", 6, 0); hf.what:SetTextColor(0.6, 0.6, 0.62)
    hf.right = hlabel("", "RIGHT", -6)
    self.zoneHead = hf
    hf:EnableMouse(true)
    hf:SetScript("OnEnter", function(self) W.ShowTip(self, function(tt)
        tt:AddLine("Reading the zone list", 1, 0.82, 0)
        tt:AddLine("Level: the quest levels in the zone. Gold fits your level, red is still too high, grey you have outgrown.", 0.85, 0.85, 0.85, true)
        tt:AddLine("Under the name: quests you can do now, and how many are already in your log.", 0.85, 0.85, 0.85, true)
        tt:AddLine("Bar and %: how much of the zone is done. Its colour is the medal you hold (bronze, silver, gold, platinum).", 0.85, 0.85, 0.85, true)
        tt:AddLine("Right side: " .. (Z.db.listFilter == "fit" and "travel time from where you stand." or Z.db.listFilter == "almost" and "quests left to finish." or "quests done out of the total."), 0.85, 0.85, 0.85, true)
    end) end)
    hf:SetScript("OnLeave", W.HideTip)
    frameAround(f, hf, self.zoneList, 3)

    -- right: header
    self.banner = Art.Banner(f, ACCENT[1], ACCENT[2], ACCENT[3], 0.55)
    self.banner:SetPoint("TOPLEFT", f, "TOPLEFT", RX - 6, -HEAD_Y)
    self.banner:SetSize(RW + 6, HEAD_H)
    self.zoneName = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.zoneName:SetPoint("LEFT", self.banner, "LEFT", 14, 0)
    self.zoneName:SetJustifyH("LEFT")
    self.sortBtn = W.Button(f, "", 100, function()
        Z.db.sort = nextValue(SORTS, Z.db.sort)
        UI:Refresh(true)
    end)
    self.sortBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -22, -(HEAD_Y + 12))
    self.futureBtn = W.Button(f, "", 130, function()
        Z.db.showFuture = not Z.db.showFuture
        UI:Refresh(true)
    end)
    self.futureBtn:SetPoint("RIGHT", self.sortBtn, "LEFT", -6, 0)
    self.sortBtn:SetTip("Sort quests", "Level: lowest level first. Nearest: closest to where you are standing first. Click to switch.")
    self.futureBtn:SetTip("Later quests", "Quests that only unlock well above your level are hidden so the list stays short. Click to show or hide them.")

    self.zoneInfo = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.zoneInfo:SetPoint("TOPLEFT", f, "TOPLEFT", RX + 2, -INFO_Y)
    self.zoneInfo:SetJustifyH("LEFT")
    self.zoneNext = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.zoneNext:SetPoint("TOPLEFT", f, "TOPLEFT", RX + 2, -NEXT_Y)
    self.zoneNext:SetJustifyH("LEFT")
    self.zoneNext:SetWidth(RW - 150)
    self.travelBtn = W.Button(f, "How to get there", 140, function() UI:ToggleTravel() end)
    self.travelBtn:SetHeight(22)
    self.travelBtn:SetTip("How to get there", "Plans a route from where you stand: flight paths you own, zeppelins, boats and walking, with a waypoint for each step. Open a flight map at any flight master so I learn your paths.")
    self.travelBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -22, -(NEXT_Y - 4))
    self.mapBtn = W.Button(f, "Zone map", 90, function() UI:SetMap(not (UI.mapPanel and UI.mapPanel:IsShown())) end)
    self.mapBtn:SetHeight(22)
    self.mapBtn:SetTip("Zone map", "Shows this zone's map with a dot for every quest giver and turn-in spot. Click a dot for a waypoint.")
    self.mapBtn:SetPoint("RIGHT", self.travelBtn, "LEFT", -6, 0)
    self.bigBar = makeBar(f, RW, 16)
    self.bigBar:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -BAR_Y)
    self.barBg = self.bigBar          -- Show/Hide are used by Refresh
    self.barFill = { Show = function() end, Hide = function() end, SetWidth = function() end, SetVertexColor = function() end }
    local bh = CreateFrame("Frame", nil, f)
    bh:SetPoint("TOPLEFT", self.bigBar, "TOPLEFT", 0, 6)
    bh:SetPoint("BOTTOMRIGHT", self.bigBar, "BOTTOMRIGHT", 0, -6)
    bh:EnableMouse(true)
    W.Tip(bh, function() local s = UI.selStats; return s and (s.name .. " progress") end, function()
        local s = UI.selStats
        if not s then return nil end
        local lines = { string.format("%d of %d quests done (%d%%)", s.done, s.total, floor(s.pct * 100 + 0.5)) }
        for i = 1, 4 do
            local tier = Z.TIERS[i]
            local need = math.ceil(tier[1] * s.total - 1e-9)
            local left = need - s.done
            local mark = (left <= 0) and "|cff7fe08a done|r" or string.format("|cffb0b0b0 %d more|r", left)
            lines[#lines + 1] = string.format("%s%s|r (%d%%, %d quests):%s", hex(tier[3]), tier[2], floor(tier[1] * 100), need, mark)
        end
        lines[#lines + 1] = "Skipped quests are not counted."
        return lines
    end, "ANCHOR_TOP")
    self.barHit = bh
    -- tier medals sit on the bar at 25 / 50 / 75 / 100 %: dim until you earn them
    self.ticks = {}
    self.gems = {}
    local gf = CreateFrame("Frame", nil, f)       -- sits above the bar frame, or the bar would cover the medals
    gf:SetAllPoints(f)
    gf:SetFrameLevel(self.bigBar:GetFrameLevel() + 3)
    for i = 1, 4 do
        local g = gf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        g:SetPoint("CENTER", f, "TOPLEFT", RX + floor(RW * i / 4) - (i == 4 and 12 or 0), -(BAR_Y + 8))
        g:SetText(Art.tier(i, 20))
        self.gems[i] = g
        local t = gf:CreateTexture(nil, "ARTWORK")
        t:SetSize(1, 14)
        t:SetPoint("TOP", f, "TOPLEFT", RX + floor(RW * i / 4), -(BAR_Y + 1))
        t:SetColorTexture(0, 0, 0, i == 4 and 0 or 0.6)
        self.ticks[i] = t
    end

    local why = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    why:SetSize(RW, WHY_H)
    why:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -WHY_Y)
    why.bg = why:CreateTexture(nil, "BACKGROUND")
    why.bg:SetAllPoints(why); why.bg:SetColorTexture(0.05, 0.04, 0.03, 0.9)
    why.strip = why:CreateTexture(nil, "BACKGROUND", nil, 1)
    why.strip:SetPoint("TOPLEFT", why, "TOPLEFT", 0, 0); why.strip:SetPoint("TOPRIGHT", why, "TOPRIGHT", 0, 0)
    why.strip:SetHeight(21); why.strip:SetColorTexture(0.16, 0.115, 0.06, 0.95)
    why.rule = why:CreateTexture(nil, "ARTWORK")
    why.rule:SetPoint("TOPLEFT", why, "TOPLEFT", 0, -21); why.rule:SetPoint("TOPRIGHT", why, "TOPRIGHT", 0, -21)
    why.rule:SetHeight(1); why.rule:SetColorTexture(0.7, 0.54, 0.25, 0.9)
    frameAround(f, why, why, 3)
    self.why = why
    why.title = why:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    why.title:SetPoint("TOPLEFT", why, "TOPLEFT", 10, -5)
    why.title:SetText("Why this zone?")
    why.title:SetTextColor(0.95, 0.78, 0.35)
    why.pros = why:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    why.pros:SetPoint("TOPLEFT", why, "TOPLEFT", 10, -29)
    why.pros:SetWidth(floor((RW - 28) / 2))
    why.pros:SetJustifyH("LEFT"); why.pros:SetJustifyV("TOP")
    why.cons = why:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    why.cons:SetPoint("TOPLEFT", why, "TOPLEFT", 14 + floor((RW - 28) / 2), -29)
    why.cons:SetWidth(floor((RW - 28) / 2))
    why.cons:SetJustifyH("LEFT"); why.cons:SetJustifyV("TOP")
    why.verdict = why:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    why.verdict:SetPoint("BOTTOMLEFT", why, "BOTTOMLEFT", 10, 7)
    why.verdict:SetWidth(RW - 20)
    why.verdict:SetJustifyH("LEFT")
    why.verdict:SetTextColor(1, 0.9, 0.6)
    why:EnableMouse(true)
    why:SetScript("OnEnter", function(self) W.ShowTip(self, function(tt)
        tt:AddLine("How zones are ranked", 1, 0.82, 0)
        tt:AddLine("Score = estimated XP per hour", 0.8, 0.8, 0.8)
        tt:AddLine("Counts quests at a good level for you (a little above counts less; 4+ above is left out).", 0.5, 0.9, 0.55)
        tt:AddLine("Quests already in your log count. Quests from the same giver go faster. Cities never rank.", 0.5, 0.9, 0.55)
        tt:AddLine("Trip time from where you stand is subtracted from the hour.", 1, 0.5, 0.45)
        tt:AddLine("Travel uses the flight paths, boats and zeppelins you know.", 0.7, 0.7, 0.7)
    end) end)
    why:SetScript("OnLeave", W.HideTip)

    self.questList = W.List(f, RW, FRAME_H - LIST_Y - FOOT, {
        rowHeight = 24,
        render = renderQuest,
        onClick = function(item, button)
            if item.kind == "header" then
                UI.collapsed[item.key] = not UI.collapsed[item.key]
                UI:RefreshQuests(true)
            elseif item.kind == "hub" then
                Z:Waypoint(item.loc, true)
            elseif item.kind == "quest" then
                local e = item.e
                if button == "RightButton" then
                    if e.state ~= "done" then
                        Z:SetSkipped(e.rec.id, e.state ~= "skipped")
                        UI:Refresh(true)
                    end
                elseif e.state == "log" then
                    Z:Waypoint(e.loc, false)            -- keep the waypoint, but show the quest itself
                    if not Z:OpenQuest(e.rec.id) then Z:Waypoint(e.loc, true) end
                else
                    Z:Waypoint(e.loc, true)
                end
            end
        end,
        onEnter = function(item, row) W.ShowTip(row, function(tt) return tooltipFill(item, tt) end) end,
        onLeave = W.HideTip,
    })
    self.questList:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -LIST_Y)
    frameAround(f, self.questList, self.questList, 3)

    -- travel panel (covers the top of the quest list while open)
    local tp = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    tp:SetSize(RW, 380)
    tp:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -LIST_Y)
    tp:SetFrameLevel(f:GetFrameLevel() + 20)
    tp:EnableMouse(true)
    Art.Panel(tp, { corner = 20, color = { 0.35, 0.78, 0.40 } })
    tp.title = tp:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tp.title:SetPoint("TOPLEFT", tp, "TOPLEFT", 10, -10)
    tp.text = tp:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tp.text:SetPoint("TOPLEFT", tp, "TOPLEFT", 10, -34)
    tp.text:SetWidth(RW - 24)
    tp.text:SetJustifyH("LEFT")
    tp.text:SetJustifyV("TOP")
    tp.buttons = {}
    for i = 1, 4 do
        local b = W.Button(tp, "", 250, function() end)
        b:SetHeight(22)
        b:SetPoint("BOTTOMLEFT", tp, "BOTTOMLEFT", 10, 10 + (i - 1) * 26)
        b:Hide()
        tp.buttons[i] = b
    end
    local tclose = W.Button(tp, "Close", 70, function() tp:Hide() end)
    tclose:SetPoint("TOPRIGHT", tp, "TOPRIGHT", -8, -8)
    tp:Hide()
    self.travel = tp
    self:BuildMap(f)

    self.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LEFT + 2, 16)
    self.status:SetJustifyH("LEFT")
    self.status:SetTextColor(0.55, 0.55, 0.6)

    -- smart questing (Quest Compass) is off until you ask for it; this is where it is advertised
    self.smartBtn = W.Button(f, "Quest Compass: off", 160, function()
        if ns.NextUp then ns.NextUp:SetActive(not ns.NextUp:IsActive()); UI:UpdateSmart() end
    end)
    self.smartBtn:SetHeight(22)
    self.smartBtn:SetTip("Smart questing (Quest Compass)", "A small on-screen list that tells you the best thing to do next: hand-ins, quest objectives and pick-ups, ranked by XP per minute with travel time counted. A slider picks relaxed or speedrun. Turning it on hides the game's own quest tracker; turning it off brings the tracker straight back. You can also switch it from the minimap button's right-click menu.")
    self.smartBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -22, 12)
    self:UpdateSmart()

    self.message = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.message:SetPoint("CENTER", f, "CENTER", 0, 0)
    self.message:SetWidth(520)
    self.message:Hide()

    ns.EscClose("EvertallyZones")
    shell:Hide()

    Z.OnDirty = function()
        if UI.frame and UI.frame:IsShown() and not UI.pending then
            UI.pending = true
            C_Timer.After(2.2, function()
                UI.pending = false
                if UI.frame:IsShown() then UI:Refresh(true) end
            end)
        end
    end
end

function UI:Open(zone)
    if not Z.enabled then
        ns:Print("The Zone Guide module is turned off (Settings > Modules).")
        return
    end
    if not self.frame then self:Create() end
    if zone then self.zone = zone end
    if not self.openedOnce then
        -- every session starts on the recommendation tab
        Z.db.listFilter = "fit"
        if not zone then self.zone = nil end
    end
    self.frame:Show()
    self:Refresh()
end

function UI:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

function UI:ToggleTravel()
    local tp = self.travel
    if tp:IsShown() then tp:Hide() return end
    if not self.zone then return end
    if self.mapPanel and self.mapPanel:IsShown() then self.mapPanel:Hide(); if self.mapBtn then self.mapBtn:SetActive(false) end end
    local T = Z.Travel
    local route, why = T:Route(self.zone, self.hub)
    tp.title:SetText("Getting to " .. Z:ZoneName(self.zone))
    styleFS(tp.text, 12)
    local lines, buttons = {}, {}
    if route then
        local KIND = { fly = "flight", walk = "walk", zeppelin = "zeppelin", boat = "boat" }
        for i, st in ipairs(route.steps) do
            lines[#lines + 1] = string.format("%s |cffe8b24f%d.|r %s", Art.icon(KIND[st.kind] or "arrow", 18), i, st.text)
        end
        for _, note in ipairs(#route.steps > 1 and route.notes or {}) do lines[#lines + 1] = "|cffffd27fYour note: " .. note .. "|r" end
        lines[#lines + 1] = string.format("|cff9a9a9aTotal: about %d min (rough estimate). Add your own directions with /et note.|r", math.max(1, floor(route.total + 0.5)))
        buttons[#buttons + 1] = { "Start navigation (waypoints for each step)", function() T:StartNavigation(route); tp:Hide() end }
        for _, st in ipairs(route.steps) do
            if st.target then
                buttons[#buttons + 1] = { "Waypoint: " .. st.target.npc, function() Z:Waypoint(st.target) end }
                break
            end
        end
    else
        local plan = T:Plan(self.zone, self.hub)
        lines[#lines + 1] = "|cffffaa55I couldn't build a full route (" .. tostring(why) .. ").|r"
        lines[#lines + 1] = "Open your flight map at a flight master once so I learn your paths, then try again. Meanwhile:"
        for _, l in ipairs(plan.lines) do lines[#lines + 1] = l end
        for _, w in ipairs(plan.waypoints) do
            buttons[#buttons + 1] = { w[1], function() Z:Waypoint(w[2]) end }
        end
    end
    if T.nav then buttons[#buttons + 1] = { "Stop navigation", function() T:StopNavigation() tp:Hide() end } end
    tp.text:SetText(table.concat(lines, "\n\n"))
    for i, b in ipairs(tp.buttons) do
        local w = buttons[i]
        if w then
            b:SetLabel(w[1])
            b:SetWidth(math.max(250, 7 * #w[1]))
            b:SetScript("OnClick", w[2])
            b:Show()
        else b:Hide() end
    end
    tp:Show()
end

function UI:ShowMessage(text)
    self.message:SetText(text)
    self.message:Show()
    self.zoneList:Hide()
    self.questList:Hide()
    self.zoneName:SetText("")
    self.zoneInfo:SetText("")
    self.zoneNext:SetText("")
    self.barBg:Hide()
    self.barFill:Hide()
    for _, t in ipairs(self.ticks) do t:Hide() end
    for _, g in ipairs(self.gems or {}) do g:Hide() end
    self.banner:Hide()
end

function UI:Refresh(keepOffset)
    self:UpdateSmart()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    styleFS(self.zoneName, 18)
    styleFS(self.zoneInfo, 12)
    styleFS(self.zoneNext, 13)
    for key, b in pairs(self.tabs) do b:SetActive(key == Z.db.listFilter) end
    self.tabHelp:SetText(TAB_HELP[Z.db.listFilter] or "")
    if self.zoneHead then
        local flt = Z.db.listFilter
        self.zoneHead.right:SetText((flt == "fit" or flt == "route") and "Trip" or (flt == "almost" and "Left" or "Done"))
        self.zoneHead.what:SetText(flt == "route" and "|cff8a8a8a(in route order)|r" or "|cff8a8a8a(ready - in log)|r")
    end
    self.sortBtn:SetLabel(labelFor(SORTS, Z.db.sort))
    self.futureBtn:SetLabel(Z.db.showFuture and "Showing later quests" or "Hiding later quests")

    local ix = Z:BuildIndex()
    if not ix then
        self:ShowMessage(Z.indexError or "No quest data available.")
        self.status:SetText("")
        return
    end
    self.message:Hide()
    self.zoneList:Show()
    self.questList:Show()
    self.barBg:Show()
    self.banner:Show()
    for _, t in ipairs(self.ticks) do t:Show() end
    for _, g in ipairs(self.gems or {}) do g:Show() end

    local zones = Z:ZoneList(Z.db.listFilter)
    self.hereZone = Z:CurrentZone()
    self.openedOnce = true
    local found = false
    for _, s in ipairs(zones) do if s.zone == self.zone then found = true end end
    if not found then self.zone = zones[1] and zones[1].zone or nil end

    local items = {}
    for _, s in ipairs(zones) do
        items[#items + 1] = { s = s, selected = (s.zone == self.zone), clickable = true }
    end
    self.zoneList:SetItems(items, keepOffset)
    if #items == 0 then
        self.zoneName:SetText("Nothing here")
        self.zoneInfo:SetText("No zones match this tab yet. Try \"All zones\".")
        self.zoneNext:SetText("")
        self.barFill:Hide()
        self.questList:SetItems({})
    else
        self:RefreshQuests(keepOffset)
    end

    local T = Z:Trophies()
    if T and T.zones > 0 then
        local function tc(i) return hex(Z.TIERS[i][3]) end
        self.trophy:SetText(string.format("%s %s%d|r  %s %s%d|r  %s %s%d|r  %s %s%d|r   |cff9a9a9a%d%% overall|r",
            Art.tier(4, 16), tc(4), T.tiers[4], Art.tier(3, 16), tc(3), T.tiers[3], Art.tier(2, 16), tc(2), T.tiers[2], Art.tier(1, 16), tc(1), T.tiers[1],
            floor(100 * T.done / math.max(1, T.total) + 0.5)))
    else self.trophy:SetText("") end
    self.status:SetText("Click a quest or hub for a map waypoint. Right-click a quest to skip one you can't finish. Data: QuestieDB.")
end

-- Quest hubs: NPCs where several of your open quests start (or finish), best first.
local function buildHubs(groups)
    local hubs, byKey = {}, {}
    local function add(list, kind)
        for _, e in ipairs(list) do
            local loc = e.loc
            if loc and loc.npc then
                local key = loc.npc .. ":" .. tostring(loc.area or 0)
                local h = byKey[key]
                if not h then
                    h = { kind = "hub", name = loc.npc, x = loc.x, y = loc.y, loc = loc, pick = 0, turn = 0,
                          near = loc.near or 1e9, clickable = true }
                    byKey[key] = h
                    hubs[#hubs + 1] = h
                end
                h[kind] = h[kind] + 1
            end
        end
    end
    add(groups.available, "pick")
    add(groups.log, "turn")
    table.sort(hubs, function(a, b)
        local ca, cb = a.pick + a.turn, b.pick + b.turn
        if ca ~= cb then return ca > cb end
        if a.near ~= b.near then return a.near < b.near end
        return a.name < b.name
    end)
    return hubs
end

function UI:RefreshQuests(keepOffset)
    if not self.zone then return end
    local groups, s = Z:ZoneQuests(self.zone)
    if not groups then return end
    self.selStats = s
    self.zoneName:SetText(((s.tier and s.tier > 0) and (Art.tier(s.tier, 22) .. " ") or "") .. s.name)
    local left = s.total - s.done
    local goal
    if s.tier == 4 then goal = "|cff8ce6ffPLATINUM - zone complete!|r"
    else
        local nxt = Z.TIERS[(s.tier or 0) + 1]
        local need = (s.total >= 3) and (math.ceil(nxt[1] * s.total - 1e-9) - s.done) or nil
        goal = string.format("%d to go", left)
        if need and need > 0 and nxt[2] ~= "Platinum" then
            goal = goal .. string.format("  |  %d more for %s%s|r", need, hex(nxt[3]), nxt[2])
        end
    end
    self.zoneInfo:SetText(string.format("%d of %d done (%d%%)  |  %s", s.done, s.total, floor(s.pct * 100 + 0.5), goal))
    local tc = (s.tier and s.tier > 0 and Z.TIERS[s.tier][3]) or { 0.30, 0.75, 0.35 }
    self.bigBar:Set(s.pct, tc)
    for i = 1, 4 do
        if self.gems and self.gems[i] then self.gems[i]:SetAlpha((s.tier or 0) >= i and 1 or 0.4) end
    end
    self.banner:SetVertexColor(tc[1], tc[2], tc[3], s.tier == 4 and 0.75 or 0.45)

    local hubs = buildHubs(groups)
    if self.why then
        if not s.pros then Z:Advice(s) end
        local function lines(list, mark, col)
            local out = {}
            for i = 1, math.min(3, #list) do out[#out + 1] = string.format("%s%s|r %s", col, mark, list[i]) end
            return table.concat(out, "\n")
        end
        if #s.pros == 0 then
            self.why.pros:SetText(lines(s.cons, "-", "|cffff7a70"))
            self.why.cons:SetText("")
        else
            self.why.pros:SetText(lines(s.pros, "+", "|cff7fe08a"))
            self.why.cons:SetText(lines(s.cons, "-", "|cffff7a70"))
        end
        self.why.verdict:SetText(s.verdictText or Z:Verdict(s))
    end
    self.mapGroups = groups
    if self.travel and self.travelZone ~= self.zone then self.travel:Hide() end
    -- the map is the default view: clicking a zone shows where its quests are
    if self.mapPanel then
        local want = Z.db.mapOpen ~= false
        if want and not (self.travel and self.travel:IsShown()) then
            if not self.mapPanel:IsShown() then self.mapPanel:Show() end
            self.mapBtn:SetActive(true)
        elseif not want then self.mapPanel:Hide(); self.mapBtn:SetActive(false) end
        self:RefreshMap()
    end
    self.travelZone = self.zone
    self.hub = hubs[1] and hubs[1].loc or nil
    -- the one-line answer to "where do I go?"
    local nextText
    if hubs[1] then
        local h = hubs[1]
        nextText = string.format("Start at %s%s|r%s - %d quest%s",
            "|cff7fe08a", h.name, h.x and string.format(" (%.0f, %.0f)", h.x, h.y) or "",
            h.pick + h.turn, (h.pick + h.turn) == 1 and "" or "s")
    elseif s.tier == 4 then nextText = "Nothing left here - pick another zone."
    elseif groups.laterLevel then
        nextText = string.format("Nothing to do right now - come back around level %d.", groups.laterLevel)
    else nextText = "Nothing available right now." end
    self.zoneNext:SetText(nextText)

    local items = {}
    local function section(key, title, list)
        if #list == 0 then return end
        local open = not self.collapsed[key]
        items[#items + 1] = { kind = "header", key = key, clickable = true,
            text = string.format("%s %s (%d)", open and "-" or "+", title, #list) }
        if open then
            for _, e in ipairs(list) do items[#items + 1] = { kind = "quest", e = e, clickable = true } end
        end
    end
    if #hubs > 0 then
        local open = not self.collapsed.hubs
        items[#items + 1] = { kind = "header", key = "hubs", clickable = true,
            text = string.format("%s Start here - quest hubs", open and "-" or "+") }
        if open then
            for i = 1, math.min(5, #hubs) do items[#items + 1] = hubs[i] end
        end
    end
    section("log", "In your log", groups.log)
    section("available", "Available now", groups.available)
    section("locked", "Coming up soon", groups.locked)
    if groups.later > 0 then
        items[#items + 1] = { kind = "note", text = string.format(
            "%d more quests here unlock at higher levels (hidden). Use the button above to show them.", groups.later) }
    end
    section("done", "Done", groups.done)
    section("skipped", "Skipped (not counted)", groups.skipped)
    self.questList:SetItems(items, keepOffset)
end

---------------------------------------------------------------------
-- Celebration toast when a zone reaches a new completion tier
---------------------------------------------------------------------
function UI.Toast(title, text, color, tier)
    local t = UI.toast
    if not t then
        t = CreateFrame("Frame", "EvertallyToast", UIParent)
        t:SetSize(380, 78)
        t:SetPoint("TOP", UIParent, "TOP", 0, -150)
        t:SetFrameStrata("FULLSCREEN_DIALOG")
        Art.Panel(t, { corner = 22 })
        t.glow = Art.Banner(t, 1, 1, 1, 0.8)
        t.glow:SetPoint("TOPLEFT", t, "TOPLEFT", 6, -6)
        t.glow:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -6, 6)
        t.medal = t:CreateTexture(nil, "OVERLAY")
        t.medal:SetSize(52, 52)
        t.medal:SetPoint("LEFT", t, "LEFT", 16, 0)
        t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        t.title:SetPoint("TOPLEFT", t, "TOPLEFT", 80, -16)
        t.title:SetJustifyH("LEFT")
        t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t.text:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -6)
        t.text:SetWidth(290)
        t.text:SetJustifyH("LEFT")
        -- gentle pulse on the glow, and a quick fade-in (animation API differences are swallowed)
        pcall(function()
            local ag = t.glow:CreateAnimationGroup()
            local a1 = ag:CreateAnimation("Alpha")
            a1:SetFromAlpha(1); a1:SetToAlpha(0.35); a1:SetDuration(0.9); a1:SetOrder(1)
            local a2 = ag:CreateAnimation("Alpha")
            a2:SetFromAlpha(0.35); a2:SetToAlpha(1); a2:SetDuration(0.9); a2:SetOrder(2)
            ag:SetLooping("REPEAT")
            t.pulse = ag
            local fg = t:CreateAnimationGroup()
            local fa = fg:CreateAnimation("Alpha")
            fa:SetFromAlpha(0); fa:SetToAlpha(1); fa:SetDuration(0.35)
            t.fade = fg
        end)
        t:Hide()
        UI.toast = t
    end
    local c = color or ACCENT
    t.glow:SetVertexColor(c[1], c[2], c[3], 0.55)
    if tier then Art.SetIcon(t.medal, ({ "bronze", "silver", "gold", "platinum" })[tier] or "star") else Art.SetIcon(t.medal, "star") end
    if t.pulse then pcall(t.pulse.Play, t.pulse) end
    if t.fade then pcall(t.fade.Play, t.fade) end
    t.title:SetText(title)
    t.title:SetTextColor(c[1], c[2], c[3])
    t.text:SetText(text)
    t.token = (t.token or 0) + 1
    local token = t.token
    t:Show()
    if C_Timer and C_Timer.After then
        C_Timer.After(5, function() if t.token == token then t:Hide() end end)
    end
end

function Z:OnMilestone(s, tier)
    local T = Z.TIERS[tier]
    local title = (tier == 4) and "PLATINUM!" or (T[2] .. " reached")
    local text
    if tier == 4 then text = s.name .. " is 100% complete."
    else text = string.format("%s: %d of %d quests (%d%%)", s.name, s.done, s.total, floor(s.pct * 100 + 0.5)) end
    UI.Toast(title, text, T[3], tier)
    ns:Print(string.format("%s - %s", title, text))
    if PlaySound then
        pcall(PlaySound, (SOUNDKIT and (tier == 4 and SOUNDKIT.UI_70_ARTIFACT_FORGE_TRAIT_RANKUP or SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01)) or 888)
    end
end
