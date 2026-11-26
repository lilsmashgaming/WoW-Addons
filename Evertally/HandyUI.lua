-- Waymarks window (My notes / Find), the add-edit dialog, and copy-paste export / import.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local M = ns.Handy
local Z = ns.Zones
local floor, min, max = math.floor, math.min, math.max

local UI = {}
M.UI = UI

local FRAME_W, FRAME_H = 820, 600
local GOLD = Art.GOLD or { 0.91, 0.70, 0.31 }

local function layerLabel(l) return l == "char" and "This character" or "Shared" end

---------------------------------------------------------------------
-- Export / import  ("ET1:" + records; fields ~ separated, records ^ separated, % escapes)
---------------------------------------------------------------------
local function esc(s)
    return (tostring(s or ""):gsub("[%%~%^|\n\r]", function(c) return ("%%%02X"):format(c:byte()) end))
end
local function unesc(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function M:Export()
    local parts = {}
    self:Each(function(n, layer)
        parts[#parts + 1] = table.concat({
            layer == "char" and "c" or "s", tostring(n.map), ("%.4f"):format(n.x), ("%.4f"):format(n.y),
            n.cat or "other", esc(n.title), esc(n.text), n.icon or "",
        }, "~")
    end)
    return "ET1:" .. table.concat(parts, "^")
end

-- Returns added, skipped (duplicates), bad (unreadable records) or nil, message
function M:Import(str)
    str = (str or ""):gsub("[\r\n]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if str:sub(1, 4) ~= "ET1:" then return nil, "That doesn't look like an Evertally notes string (it should start with ET1:)." end
    if #str > 200000 then return nil, "That string is too long to be a notes list." end
    local added, skipped, bad = 0, 0, 0
    local count = 0
    -- imported text is plain text: no colour, texture or link escapes, and bounded lengths
    local function plain(s, n) return (tostring(s or ""):gsub("|", "/"):sub(1, n)) end
    for rec in str:sub(5):gmatch("[^%^]+") do
        count = count + 1
        if count > 1000 then bad = bad + 1; break end
        local f = {}
        for part in (rec .. "~"):gmatch("(.-)~") do f[#f + 1] = part end
        local map, x, y = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
        if map and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            local layer = (f[1] == "c") and "char" or "shared"
            local title, text = plain(unesc(f[6] or ""), 80), plain(unesc(f[7] or ""), 500)
            local dup
            for _, n in ipairs(self:List(layer)) do
                if n.map == map and math.abs(n.x - x) < 0.0002 and math.abs(n.y - y) < 0.0002 and n.title == title then dup = true; break end
            end
            if dup then skipped = skipped + 1
            else
                self:Add(layer, { map = map, x = x, y = y, cat = plain(f[5], 24), title = title, text = text, icon = (f[8] and f[8] ~= "" and plain(f[8], 40)) or nil })
                added = added + 1
            end
        else
            bad = bad + 1
        end
    end
    return added, skipped, bad
end

---------------------------------------------------------------------
-- Add / edit dialog
---------------------------------------------------------------------
function UI:CreateEdit()
    local f = CreateFrame("Frame", "EvertallyHandyEdit", UIParent)
    self.edit = f
    f:SetSize(440, 300)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    Art.Panel(f, { divider = 27 })
    ns.EscClose("EvertallyHandyEdit")
    f.head = W.Header(f, "")
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)

    local function label(text, y)
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y)
        l:SetText(text)
    end
    label("Name", -46)
    f.title = W.EditBox(f, 396, function() return "" end, function() end)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -62)
    f.title:SetMaxLetters(60)
    label("Details (optional)", -92)
    f.text = W.EditBox(f, 396, function() return "" end, function() end)
    f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -108)
    f.text:SetMaxLetters(200)
    label("Type and map icon", -140)
    f.presetBtn = W.Button(f, "", 230, function(self)
        local items = { { text = "Premade types", header = true } }
        for _, c in ipairs(M.CATS) do
            items[#items + 1] = { text = Art.icon(c.icon, 16) .. "  " .. c.label, onClick = function()
                local prev = M.CATBYKEY[f.cat]
                if f.title:GetText() == "" or (prev and f.title:GetText() == prev.label) then f.title:SetText(c.label) end
                f.cat, f.icon = c.key, c.icon
                UI:PaintEdit()
            end }
        end
        ns.Menu:Open(self, items)
    end)
    f.presetBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -158)
    f.presetBtn:SetTip("Premade types", "Pick Farming spot, Rare, Flight path and so on. It fills in the name and a matching icon; you can still change the icon.")
    f.iconBtn = W.Button(f, "", 160, function(self) UI:IconPicker(self) end)
    f.iconBtn:SetPoint("LEFT", f.presetBtn, "RIGHT", 6, 0)
    f.iconBtn:SetTip("Map icon", "Choose the icon drawn on the map and minimap for this note.")
    f.presetBtn:SetHeight(24); f.iconBtn:SetHeight(24)
    label("Show it on", -196)
    f.layerBtns = {}
    f.layerBtns.shared = W.Button(f, "Shared (all my characters)", 196, function() f.layer = "shared"; UI:PaintEdit() end)
    f.layerBtns.shared:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -214)
    f.layerBtns.char = W.Button(f, "This character only", 196, function() f.layer = "char"; UI:PaintEdit() end)
    f.layerBtns.char:SetPoint("LEFT", f.layerBtns.shared, "RIGHT", 6, 0)
    for _, b in pairs(f.layerBtns) do b:SetHeight(24) end
    f.where = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.where:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -248)
    f.where:SetTextColor(0.6, 0.6, 0.66)

    f.save = W.Button(f, "Save", 90, function() UI:SaveEdit() end)
    f.save:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 14)
    f.save:SetHeight(24)
    f.cancel = W.Button(f, "Cancel", 80, function() f:Hide() end)
    f.cancel:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
    f.cancel:SetHeight(24)
    f.del = W.Button(f, "Delete", 80, function()
        if f.note then M:Remove(f.layerOrig, f.note) end
        f:Hide()
    end)
    f.del:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 14)
    f.del:SetHeight(24)
    return f
end

function UI:PaintEdit()
    local f = self.edit
    local c = M.CATBYKEY[f.cat] or M.CATBYKEY.other
    f.presetBtn:SetLabel(Art.icon(c.icon, 16) .. " " .. c.label .. "  v")
    f.iconBtn:SetLabel(Art.icon(f.icon or c.icon, 18) .. " " .. (M.ICON_LABELS[f.icon or c.icon] or "Icon") .. "  v")
    for k, b in pairs(f.layerBtns) do b:SetActive(f.layer == k) end
end

-- small grid of every icon; click one to use it for the note being edited
function UI:IconPicker(anchor)
    local f = self.edit
    local g = self.picker
    if not g then
        g = CreateFrame("Frame", nil, f)
        g:SetFrameStrata("FULLSCREEN_DIALOG")
        g:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
        g:EnableMouse(true)
        g.bg = g:CreateTexture(nil, "BACKGROUND")
        g.bg:SetAllPoints(g)
        g.bg:SetColorTexture(0.06, 0.06, 0.08, 0.98)
        g.edge = g:CreateTexture(nil, "BORDER")
        g.edge:SetPoint("TOPLEFT", g, "TOPLEFT", -1, 1)
        g.edge:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", 1, -1)
        g.edge:SetColorTexture(0.9, 0.65, 0.3, 0.9)
        g.edge:SetDrawLayer("BACKGROUND", -1)
        local names, cols, cell = Art.ICON_NAMES or {}, 6, 40
        g:SetSize(cols * cell + 12, math.ceil(#names / cols) * cell + 12)
        g.btns = {}
        for i, name in ipairs(names) do
            local b = W.Button(g, Art.icon(name, 26), cell - 4, function()
                f.icon = name
                g:Hide()
                UI:PaintEdit()
            end)
            b:SetHeight(cell - 4)
            b:SetPoint("TOPLEFT", g, "TOPLEFT", 8 + ((i - 1) % cols) * cell, -8 - floor((i - 1) / cols) * cell)
            b:SetTip(M.ICON_LABELS[name] or name, nil)
            b.iconName = name
            g.btns[i] = b
        end
        g:Hide()
        self.picker = g
        f:HookScript("OnHide", function() g:Hide() end)
    end
    if g:IsShown() then g:Hide() return end
    local cur = f.icon or (M.CATBYKEY[f.cat] or M.CATBYKEY.other).icon
    for _, b in ipairs(g.btns) do b:SetActive(b.iconName == cur) end
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    g:Show()
end

-- note/layer: existing note to edit. spot: { map, x, y, title } for a new one.
function UI:Edit(note, layer, spot)
    local f = self.edit or self:CreateEdit()
    f.note, f.layerOrig = note, layer
    f.spot = note and { map = note.map, x = note.x, y = note.y } or spot
    if not f.spot then return end
    f.head:SetText(note and "Edit note" or "New note")
    f.title:SetText(note and note.title or (spot and spot.title) or "")
    f.text:SetText(note and note.text or "")
    f.cat = note and note.cat or "other"
    f.icon = note and note.icon or nil
    f.layer = layer or M.db.lastLayer or "shared"
    f.del:SetShown(note and true or false)
    f.where:SetText(("%s  %.1f, %.1f"):format(M:MapName(f.spot.map), f.spot.x * 100, f.spot.y * 100))
    self:PaintEdit()
    f:Show()
    f.title:SetFocus()
end

function UI:SaveEdit()
    local f = self.edit
    local title, text = f.title:GetText() or "", f.text:GetText() or ""
    if title == "" then title = (M.CATBYKEY[f.cat] or M.CATBYKEY.other).label end
    M.db.lastLayer = f.layer
    if f.note then
        f.note.title, f.note.text, f.note.cat, f.note.icon = title, text, f.cat, f.icon
        if f.layer ~= f.layerOrig then M:Transfer(f.note, f.layerOrig, f.layer) else M:Changed() end
    else
        local s = f.spot
        M:Add(f.layer, { map = s.map, x = s.x, y = s.y, title = title, text = text, cat = f.cat, icon = f.icon })
        ns:Print(("Note saved: %s"):format(title))
    end
    f:Hide()
end

function UI:AddHere(title)
    local map, x, y = M:PlayerSpot()
    if not map then
        ns:Print("I can't read your map position right now (indoors or a map without coordinates). Open the world map and use \"Add note by clicking the map\".")
        return
    end
    self:Edit(nil, nil, { map = map, x = x, y = y, title = title })
end

---------------------------------------------------------------------
-- Import / export box
---------------------------------------------------------------------
function UI:ShareBox()
    local f = self.share
    if not f then
        f = CreateFrame("Frame", "EvertallyHandyShare", UIParent)
        self.share = f
        f:SetSize(560, 190)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:Hide()
        Art.Panel(f, { divider = 27 })
        ns.EscClose("EvertallyHandyShare")
        local h = W.Header(f, "Copy / paste notes")
        h:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)
        local help = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        help:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -42)
        help:SetWidth(516)
        help:SetJustifyH("LEFT")
        help:SetText("Export fills the box with all your notes: select it (Ctrl+A), copy (Ctrl+C) and send it to a friend. To import, paste a string into the box and press Import. Duplicates are skipped.")
        f.box = W.EditBox(f, 516, function() return "" end, function() end)
        f.box:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -96)
        f.box:SetMaxLetters(0)
        f.msg = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.msg:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -126)
        f.msg:SetWidth(516)
        f.msg:SetJustifyH("LEFT")
        local ex = W.Button(f, "Export all", 110, function()
            f.box:SetText(M:Export())
            f.box:SetFocus()
            f.box:HighlightText()
            f.msg:SetText(("%d notes in the box."):format(M:Count()))
        end)
        ex:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 14)
        ex:SetHeight(24)
        local im = W.Button(f, "Import", 110, function()
            local a, b, c = M:Import(f.box:GetText())
            if not a then f.msg:SetText("|cffff6060" .. b .. "|r"); return end
            f.msg:SetText(("Imported %d, skipped %d duplicates%s."):format(a, b, c > 0 and (", " .. c .. " unreadable") or ""))
        end)
        im:SetPoint("LEFT", ex, "RIGHT", 8, 0)
        im:SetHeight(24)
        local close = W.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 14)
        close:SetHeight(24)
    end
    f.box:SetText("")
    f.msg:SetText("")
    f:Show()
end

---------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------
local TABS = { { "notes", "My notes" }, { "find", "Find" } }
local ROW_H = 44
local DARK = { 0.03, 0.03, 0.05 }

local NOTE_SORTS = { { "near", "Sort: Nearest" }, { "map", "Sort: By map" }, { "name", "Sort: A to Z" } }
local FIND_SORTS = { { "near", "Sort: Nearest" }, { "rank", "Sort: Best rank" }, { "zone", "Sort: By zone" } }
local RANKS = { { nil, "All ranks" }, { 5, "Master" }, { 4, "Artisan" }, { 3, "Expert" }, { 2, "Journeyman" }, { 1, "Apprentice" } }
local TIER_ICON = { [1] = "bronze", [2] = "silver", [3] = "gold", [4] = "platinum", [5] = "crown", [6] = "crown" }
local TIER_COL = { [1] = "ffb87333", [2] = "ffc0c0c8", [3] = "ffffd24a", [4] = "ffa8e6ff", [5] = "ffff9a3c", [6] = "ffff9a3c" }

local function nextOf(list, cur)
    for i, e in ipairs(list) do
        if e[1] == cur then return list[(i % #list) + 1][1] end
    end
    return list[1][1]
end
local function labelOf(list, cur)
    for _, e in ipairs(list) do if e[1] == cur then return e[2] end end
    return list[1][2]
end

-- two-line row: icon | name / subtitle | distance / place.  Built once per list row.
local function richRow(row)
    if row.rich then return row end
    row.rich = true
    row.zebra = row:CreateTexture(nil, "BACKGROUND")
    row.zebra:SetAllPoints(row)
    row.ico = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.ico:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 48, -7)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 48, 7)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.dist = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.dist:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -7)
    row.dist:SetJustifyH("RIGHT")
    row.place = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.place:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -14, 7)
    row.place:SetJustifyH("RIGHT")
    row.place:SetWordWrap(false)
    local w = (row:GetWidth() or 500)
    row.name:SetWidth(w - 48 - 110)
    row.sub:SetWidth(w - 48 - 190)
    row.place:SetWidth(190)
    return row
end

local function paintRich(row, idx, ico, name, sub, dist, place)
    richRow(row)
    row.zebra:SetColorTexture(1, 1, 1, (idx % 2 == 0) and 0.035 or 0)
    row.ico:SetText(ico or "")
    row.name:SetText(name or "")
    row.sub:SetText(sub or "")
    row.dist:SetText(dist or "")
    row.place:SetText(place or "")
end

local function distText(d)
    local t = M.FormatDist(d)
    if t then return "|cffffd24a" .. t .. "|r" end
    return "|cff6a6a74elsewhere|r"
end

local function serviceIcon(r)
    if r.tier and r.tier > 0 then return Art.icon(TIER_ICON[r.tier] or "gold", 30) end
    if r.class then return Art.icon("star", 30) end
    if r.flight then return Art.icon("flight", 30) end
    if r.bank or r.ah or r.vendor then return Art.icon("coin", 30) end
    if r.trainer then return Art.icon("crown", 30) end
    return Art.icon("pin", 30)
end

local function noteItems(self)
    local items = {}
    local curMap
    if self.onlyHere then curMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") end
    local pw = M:PlayerWorld()
    M:Each(function(n, layer)
        if (self.scope == "both" or self.scope == layer) and (not self.onlyHere or n.map == curMap) then
            items[#items + 1] = { note = n, layer = layer, clickable = true, dist = M:NoteDist(n, pw) }
        end
    end)
    local sort = self.noteSort or "near"
    table.sort(items, function(a, b)
        if sort == "near" then
            local da, db = a.dist or math.huge, b.dist or math.huge
            if da ~= db then return da < db end
        end
        if sort ~= "name" then
            local ma, mb = M:MapName(a.note.map), M:MapName(b.note.map)
            if ma ~= mb then return ma < mb end
        end
        return (a.note.title or "") < (b.note.title or "")
    end)
    for i, it in ipairs(items) do it.idx = i end
    return items
end

local function sectionLabel(parent, text, x, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

function UI:Create()
    local f = CreateFrame("Frame", "EvertallyHandy", UIParent)
    self.frame = f
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", -40, 0)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    Art.Panel(f, { divider = 27 })
    ns.EscClose("EvertallyHandy")
    local title = W.Header(f, Art.icon("pin", 22) .. " Evertally  |cff9a9aa5Waymarks|r")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)
    local close = W.Button(f, "X", 22, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    close:SetTip("Close", "Esc closes it too. Reopen with /et pin or from the Waymarks button on the world map.")

    self.scope, self.onlyHere = "both", false
    self.noteSort, self.findSort = self.noteSort or "near", self.findSort or "near"
    self.tabBtns = {}
    for i, t in ipairs(TABS) do
        local b = W.Button(f, t[2], 110, function() UI:SelectTab(t[1]) end)
        b:SetHeight(26)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 20 + (i - 1) * 116, -42)
        self.tabBtns[t[1]] = b
    end
    self.tabs = {}
    local LIST_W = FRAME_W - 40

    ------------------------------------------------ My notes
    local nt = CreateFrame("Frame", nil, f)
    nt:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    nt:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    self.tabs.notes = nt
    nt.scopeBtn = W.Button(nt, "", 170, function()
        UI.scope = (UI.scope == "both") and "shared" or ((UI.scope == "shared") and "char" or "both")
        UI:Refresh()
    end)
    nt.scopeBtn:SetPoint("TOPLEFT", nt, "TOPLEFT", 20, -80)
    nt.scopeBtn:SetTip("Layers", { "Shared notes show on every character.", "'This character' notes only show on this one.", "Both layers are shown on the map together." })
    nt.hereBtn = W.Button(nt, "", 110, function() UI.onlyHere = not UI.onlyHere; UI:Refresh() end)
    nt.hereBtn:SetPoint("LEFT", nt.scopeBtn, "RIGHT", 6, 0)
    nt.hereBtn:SetTip("Map filter", "Switch between every map and only the map you are standing in.")
    nt.sortBtn = W.Button(nt, "", 130, function() UI.noteSort = nextOf(NOTE_SORTS, UI.noteSort); UI:Refresh() end)
    nt.sortBtn:SetPoint("LEFT", nt.hereBtn, "RIGHT", 6, 0)
    nt.sortBtn:SetTip("Sort", "Click to cycle: nearest to you, grouped by map, or A to Z.")
    nt.addBtn = W.Button(nt, "Add note here", 110, function() UI:AddHere() end)
    nt.addBtn:SetPoint("TOPRIGHT", nt, "TOPRIGHT", -20, -80)
    nt.addBtn:SetTip("Add note here", { "Stand on the spot and click this.", "To drop a note somewhere else, hold Alt and click the world map." })
    nt.shareBtn = W.Button(nt, "Copy / paste", 100, function() UI:ShareBox() end)
    nt.shareBtn:SetPoint("RIGHT", nt.addBtn, "LEFT", -6, 0)
    nt.shareBtn:SetTip("Copy / paste", "Export your notes as text to share, or import a string someone sent you.")
    for _, b in ipairs({ nt.scopeBtn, nt.hereBtn, nt.sortBtn, nt.addBtn, nt.shareBtn }) do b:SetHeight(24) end
    nt.list = W.List(nt, LIST_W, 11 * ROW_H, {
        rowHeight = ROW_H,
        rightClick = true,
        render = function(row, item)
            local n = item.note
            local c = M.CATBYKEY[n.cat] or M.CATBYKEY.other
            local layerCol = item.layer == "char" and "|cff7fd4ff" or "|cffb8b8c0"
            paintRich(row, item.idx, Art.icon(M:IconOf(n), 30),
                (n.title ~= "" and n.title) or c.label,
                ("|cff9a9aa5%s|r  %s%s|r"):format(c.label, layerCol, layerLabel(item.layer)),
                distText(item.dist),
                "|cffb8b8c0" .. M:MapName(n.map) .. "|r")
        end,
        onClick = function(item, button, row)
            if button == "RightButton" then M:PinMenu(row, item.note, item.layer) else M:Waypoint(item.note) end
        end,
        onEnter = function(item, row)
            W.ShowTip(row, function(tt) M:FillTip(tt, item.note, item.layer); tt:AddLine("Left-click: waypoint   Right-click: more", 0.45, 0.45, 0.5) end)
        end,
        onLeave = W.HideTip,
    })
    nt.list:SetPoint("TOPLEFT", nt, "TOPLEFT", 20, -114)
    nt.empty = nt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    nt.empty:SetPoint("CENTER", nt.list, "CENTER", 0, 0)
    nt.empty:SetWidth(520)
    nt.empty:SetText("No notes yet.\n\nHold |cffffd24aAlt|r and click anywhere on the world map to drop one, or stand on a good spot and press |cffffd24aAdd note here|r.")

    ------------------------------------------------ Find
    local ft = CreateFrame("Frame", nil, f)
    ft:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    ft:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    self.tabs.find = ft
    self.findCat = self.findCat or "item"
    local CAT_W = 184
    ft.cats = W.List(ft, CAT_W, #M.FIND * 22, {
        rowHeight = 22,
        render = function(row, item)
            local sel = (item.key == UI.findCat)
            row.left:SetText(item.label)
            row.left:ClearAllPoints()
            row.left:SetPoint("LEFT", row, "LEFT", 12, 0)
            row.left:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.hl:SetColorTexture(1, 1, 1, sel and 0.10 or 0)
            row.bar:ClearAllPoints()
            row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
            row.bar:SetSize(3, 20)
            row.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
            row.bar:SetShown(sel)
            row.left:SetTextColor(sel and GOLD[1] or 0.85, sel and GOLD[2] or 0.85, sel and GOLD[3] or 0.88)
        end,
        onClick = function(item) UI.findCat = item.key; UI.findTier = nil; UI:RefreshFind() end,
    })
    ft.cats:SetPoint("TOPLEFT", ft, "TOPLEFT", 20, -80)
    ft.cats:SetItems((function() local t = {}; for i, c in ipairs(M.FIND) do t[i] = { key = c.key, label = c.label, clickable = true } end return t end)())

    local RX = 20 + CAT_W + 14
    local RW = FRAME_W - RX - 20
    ft.search = W.EditBox(ft, RW - 130 - 160 - 12, function() return "" end, function() end)
    ft.search:SetPoint("TOPLEFT", ft, "TOPLEFT", RX + 4, -80)
    ft.search:SetScript("OnTextChanged", function(_, user) if user then UI:RefreshFind() end end)
    ft.searchHint = ft:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ft.searchHint:SetPoint("LEFT", ft.search, "LEFT", 8, 0)
    ft.searchHint:SetText("|cff6a6a74Search name, rank or zone|r")
    ft.search:HookScript("OnTextChanged", function(self) ft.searchHint:SetShown(self:GetText() == "") end)
    ft.sortBtn = W.Button(ft, "", 130, function() UI.findSort = nextOf(FIND_SORTS, UI.findSort); UI:RefreshFind() end)
    ft.sortBtn:SetPoint("LEFT", ft.search, "RIGHT", 10, 0)
    ft.sortBtn:SetTip("Sort", { "Click to cycle:", "Nearest: closest to where you stand first.", "Best rank: Master before Apprentice.", "By zone: grouped alphabetically." })
    ft.facBtn = W.Button(ft, "", 150, function() M.db.ownFaction = not M.db.ownFaction; UI:RefreshFind() end)
    ft.facBtn:SetPoint("LEFT", ft.sortBtn, "RIGHT", 6, 0)
    ft.facBtn:SetTip("Faction filter", "Hides NPCs only the other faction can use. Turn off to see everything.")
    ft.sortBtn:SetHeight(24); ft.facBtn:SetHeight(24)

    -- rank chips (professions only)
    ft.chips = {}
    local cx = RX
    for i, rk in ipairs(RANKS) do
        local w = (i == 1) and 78 or 84
        local b = W.Button(ft, rk[2], w, function() UI.findTier = rk[1]; UI:RefreshFind() end)
        b:SetHeight(22)
        b:SetPoint("TOPLEFT", ft, "TOPLEFT", cx, -112)
        b.tier = rk[1]
        cx = cx + w + 6
        ft.chips[i] = b
    end
    ft.hint = ft:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ft.hint:SetPoint("TOPLEFT", ft, "TOPLEFT", RX + 4, -116)
    ft.hint:SetWidth(RW)
    ft.hint:SetJustifyH("LEFT")
    ft.hint:SetTextColor(0.6, 0.6, 0.66)

    ft.results = W.List(ft, RW, 9 * ROW_H, {
        rowHeight = ROW_H,
        rightClick = true,
        render = function(row, r)
            local nameCol = (r.tier and r.tier > 0) and ("|c" .. (TIER_COL[r.tier] or "ffffd24a")) or "|cffffffff"
            local zone = Z:ZoneName(r.zone) or "?"
            if r.itemName then
                paintRich(row, r.idx or 0, serviceIcon(r),
                    "|cff7fd0ff" .. r.itemName .. "|r",
                    r.name .. ((r.sub ~= "") and (" |cff9a9aa5(" .. r.sub .. ")|r") or "") .. (r.more and (" |cff9a9aa5+" .. r.more .. " more vendors|r") or ""),
                    distText(r.dist),
                    ("|cffb8b8c0%s  %.0f, %.0f|r"):format(zone, r.x, r.y))
                return
            end
            paintRich(row, r.idx or 0, serviceIcon(r),
                r.name,
                (r.sub ~= "") and (nameCol .. r.sub .. "|r") or "",
                distText(r.dist),
                ("|cffb8b8c0%s  %.0f, %.0f|r"):format(zone, r.x, r.y))
        end,
        onClick = function(r, button, row)
            if button == "RightButton" then
                local function save(layer)
                    local map = M:ServiceMap(r)
                    if not map then ns:Print("The client has no map for that spot; I can't save it as a note."); return end
                    M:Add(layer, { map = map, x = r.x / 100, y = r.y / 100, cat = r.itemName and "vendor" or "trainer",
                        title = r.itemName and (r.itemName .. " (" .. r.name .. ")") or r.name, text = r.itemName and ("Sold by " .. r.name) or (r.sub ~= "" and r.sub or "") })
                    ns:Print("Saved a note for " .. r.name .. ".")
                end
                ns.Menu:Open(row, {
                    { text = r.name, header = true },
                    { text = "Set waypoint / open map", onClick = function() Z:Waypoint(M:ServiceLoc(r)) end },
                    { text = "Save as note (Shared)", onClick = function() save("shared") end },
                    { text = "Save as note (This character)", onClick = function() save("char") end },
                })
            else
                Z:Waypoint(M:ServiceLoc(r))
            end
        end,
        onEnter = function(r, row)
            W.ShowTip(row, function(tt)
                if r.itemName then tt:AddLine(r.itemName, 0.5, 0.82, 1); tt:AddLine("Sold by " .. r.name, 1, 0.82, 0) else tt:AddLine(r.name, 1, 0.82, 0) end
                if r.sub ~= "" then tt:AddLine(r.sub, 0.9, 0.9, 0.9) end
                tt:AddLine((Z:ZoneName(r.zone) or "?") .. (r.area ~= r.zone and (", " .. (Z:ZoneName(r.area) or "")) or "") .. ("  %.1f, %.1f"):format(r.x, r.y), 0.7, 0.7, 0.75)
                local dt = M.FormatDist(r.dist)
                if dt then tt:AddLine(dt .. " away (straight line)", 1, 0.82, 0.29) end
                tt:AddLine("Left-click: waypoint and open the map", 0.45, 0.45, 0.5)
                tt:AddLine("Right-click: save as a note", 0.45, 0.45, 0.5)
            end)
        end,
        onLeave = W.HideTip,
    })
    ft.results:SetPoint("TOPLEFT", ft, "TOPLEFT", RX, -144)
    ft.empty = ft:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ft.empty:SetPoint("CENTER", ft.results, "CENTER", 0, 0)
    ft.empty:SetWidth(400)
    ft.empty:SetTextColor(0.6, 0.6, 0.66)

    self.foot = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 22, 14)
    self.foot:SetTextColor(0.6, 0.6, 0.66)
    f:SetScript("OnShow", function() UI:Refresh() end)
    self.tab = self.tab or "notes"
    return f
end

function UI:SelectTab(key)
    self.tab = key
    self:Refresh()
end

function UI:RefreshFind()
    local ft = self.tabs.find
    local list, why, cat, note, total = M:Search(self.findCat, ft.search:GetText(), { sort = self.findSort, tier = self.findTier })
    local isItem = self.findCat == "item"
    ft.searchHint:SetText(isItem and "|cff6a6a74Search an item or pattern, e.g. Red Linen Bag|r" or "|cff6a6a74Search name, rank or zone|r")
    ft.facBtn:SetLabel(M.db.ownFaction and "My faction only" or "Both factions")
    ft.sortBtn:SetLabel(labelOf(FIND_SORTS, self.findSort))
    ft.cats:Redraw()
    local isProf = cat and cat.prof
    for _, b in ipairs(ft.chips) do b:SetShown(isProf and true or false); b:SetActive(b.tier == self.findTier) end
    ft.hint:SetShown(not isProf)
    if not list then
        ft.results:SetItems({})
        ft.empty:SetText("|cffff8855" .. tostring(why) .. "|r")
        ft.empty:Show()
        return
    end
    for i, r in ipairs(list) do r.idx = i end
    ft.results:SetItems(list)
    ft.empty:SetShown(#list == 0)
    ft.empty:SetText(isItem and (note or "No vendor sells an item with that name. Patterns dropped by monsters or taught by trainers are not sold, so they will not appear here.") or "Nothing matches. Try another rank, clear the search, or switch the faction filter.")
    if isItem and #list > 0 and note then ft.hint:SetShown(true) end
    local known = M:PlayerWorld() and true or false
    ft.hint:SetText(isItem and (note or ("%d vendor spots for the best matches.  Click one for a waypoint and the map."):format(#list)) or ("%d found.  %s"):format(#list, known and "Distances are straight-line from where you stand." or "Distances appear once your position is known."))
    if self.foot then self.foot:SetText(("%d found. Click a result for a waypoint and the map. Right-click to save it as a note."):format(#list)) end
end

function UI:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    for k, b in pairs(self.tabBtns) do b:SetActive(k == self.tab) end
    for k, t in pairs(self.tabs) do t:SetShown(k == self.tab) end
    if self.tab == "notes" then
        local nt = self.tabs.notes
        local SC = { both = "Showing: both layers", shared = "Showing: Shared", char = "Showing: This character" }
        nt.scopeBtn:SetLabel(SC[self.scope])
        nt.hereBtn:SetLabel(self.onlyHere and "Only this map" or "All maps")
        nt.sortBtn:SetLabel(labelOf(NOTE_SORTS, self.noteSort))
        local items = noteItems(self)
        nt.list:SetItems(items, true)
        nt.empty:SetShown(#items == 0)
        self.foot:SetText(("%d shared, %d on this character. Left-click a note for a waypoint, right-click to edit or move it. Alt+click the map to add one."):format(#M:List("shared"), #M:List("char")))
    else
        self:RefreshFind()
    end
end

function UI:Open(tab)
    if not M.enabled then ns:Print("Waymarks is switched off (settings > Modules).") return end
    if not self.frame then self:Create() end
    if tab then self.tab = tab end
    self.frame:Show()
    self:Refresh()
end

function UI:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end
