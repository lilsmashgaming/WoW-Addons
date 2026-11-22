-- Popup menu (no Blizzard dropdown templates). ns.Menu:Open(anchor, items)
-- item = { text=, hint=, icon=, onClick=, disabled=, header=true, separator=true, danger=true, checked=true|false, color={r,g,b} }
--   text   "Label  (hint)" is split automatically: the label is bright, the part in brackets is a dim hint.
--   icon   an Art icon name (see Art.lua); when left out one is chosen from the wording, so every menu gets icons.
--   checked  true/false shows an on/off tick on the left (nil = no tick column).
-- Hovering a row lights it with a gold bar; danger items are red and get a divider above them.
local ADDON, ns = ...
local W = ns.Widgets
local Menu = {}
ns.Menu = Menu

local ROW_H, HEAD_H, SEP_H, PAD, MIN_W = 26, 24, 9, 5, 200
local GOLD = { 0.9, 0.65, 0.3 }

-- wording -> icon, checked in order; first match wins
local AUTO = {
    { "abandon", "skull" }, { "delete", "skull" }, { "remove", "skull" }, { "cancel", "skull" }, { "clear", "skull" },
    { "settings", "rail:settings" }, { "options", "rail:settings" }, { "configure", "rail:settings" },
    { "waypoint", "pin" }, { "waymark", "pin" }, { "map", "pin" }, { "circle", "pin" }, { "highlight", "pin" },
    { "quest log", "log" }, { "details", "info" }, { "detail", "info" }, { "info", "info" },
    { "undo", "arrow" }, { "restore", "arrow" }, { "reset", "clock" }, { "refresh", "clock" }, { "scan", "clock" }, { "history", "clock" },
    { "ledger", "rail:ledger" }, { "price", "coin" }, { "gold", "coin" }, { "sell", "coin" }, { "list", "log" }, { "post", "coin" },
    { "zone guide", "rail:zones" }, { "zone", "rail:zones" }, { "pace", "rail:pace" }, { "xp", "rail:pace" },
    { "smart questing", "quest" }, { "compass", "compass" }, { "quest", "quest" }, { "pick up", "quest" }, { "turn in", "turnin" },
    { "trained", "check" }, { "remind", "check" }, { "done", "check" }, { "mark", "check" },
    { "open evertally", "crown" }, { "evertally", "crown" }, { "show", "compass" }, { "hide", "compass" }, { "open", "arrow" }, { "copy", "log" },
}
local function autoIcon(text)
    local low = (text or ""):lower()
    for _, e in ipairs(AUTO) do if low:find(e[1], 1, true) then return e[2] end end
    return nil
end

function Menu:Create()
    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN")
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", function() Menu:Close() end)
    catcher:Hide()

    local f = CreateFrame("Frame", "EvertallyMenu", UIParent)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(900)                      -- above any window the menu opens from
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f.shadow = f:CreateTexture(nil, "BACKGROUND", nil, -3)
    f.shadow:SetPoint("TOPLEFT", f, "TOPLEFT", -3, 3); f.shadow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 3, -4)
    f.shadow:SetColorTexture(0, 0, 0, 0.45)
    f.edge = f:CreateTexture(nil, "BACKGROUND", nil, -2)
    f.edge:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1); f.edge:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
    f.edge:SetColorTexture(0.34, 0.27, 0.15, 1)
    f.solid = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    f.solid:SetAllPoints(f)
    f.solid:SetColorTexture(0.075, 0.075, 0.095, 0.98)
    f.top = f:CreateTexture(nil, "BORDER")                  -- thin gold bar along the top
    f.top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); f.top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); f.top:SetHeight(2)
    f.top:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    f:Hide()
    self.frame, self.catcher, self.rows = f, catcher, {}
    ns.EscClose("EvertallyMenu")
end

function Menu:Close()
    if not self.frame then return end
    self.frame:Hide()
    self.catcher:Hide()
end

function Menu:IsOpen() return self.frame and self.frame:IsShown() end

local function newRow(f)
    local b = CreateFrame("Button", nil, f)
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); b.hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.hl:SetColorTexture(1, 1, 1, 0)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -2); b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 2); b.bar:SetWidth(2)
    b.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0)
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", b, "LEFT", 9, 0)
    b.tick = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.tick:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetJustifyH("LEFT")
    b.hint = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.hint:SetJustifyH("LEFT")
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetHeight(1)
    b.line:SetColorTexture(0.9, 0.65, 0.3, 0.35)
    b:SetScript("OnEnter", function(self)
        if self.live then self.hl:SetColorTexture(1, 1, 1, 0.08); self.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1) end
    end)
    b:SetScript("OnLeave", function(self) self.hl:SetColorTexture(1, 1, 1, 0); self.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0) end)
    b:SetScript("OnClick", function(self)
        local fn = self.onClick
        Menu:Close()
        if fn then ns.Safe("menu item", fn) end
    end)
    return b
end

function Menu:Open(anchor, items)
    if not self.frame then self:Create() end
    local f = self.frame
    for _, b in ipairs(self.rows) do b:Hide() end
    items = Menu.Tidy(items)

    -- an icon column is only reserved when at least one item has an icon
    local anyIcon, anyTick = false, false
    local prepared = {}
    for i, it in ipairs(items) do
        local p = { it = it }
        local label, hint = it.text or "", it.hint
        if not hint then
            local a, b2 = label:match("^(.-)%s%s+%((.*)%)%s*$")
            if a then label, hint = a, b2 end
        end
        p.label, p.hint = label, hint
        if not (it.header or it.separator) then
            p.icon = it.icon or autoIcon(label)
            if it.danger and not it.icon then p.icon = "skull" end
            if p.icon then anyIcon = true end
            if it.checked ~= nil then anyTick = true end
        end
        prepared[i] = p
    end

    local y, width = PAD + 2, MIN_W
    local lead = (anyIcon and 32 or 12) + (anyTick and 14 or 0)
    for i, p in ipairs(prepared) do
        local it = p.it
        local b = self.rows[i]
        if not b then b = newRow(f); self.rows[i] = b end
        b:ClearAllPoints()
        b.line:Hide(); b.icon:Hide(); b.tick:SetText(""); b.hint:SetText("")
        b.hl:SetColorTexture(1, 1, 1, 0); b.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0)
        if it.separator then
            b:SetHeight(SEP_H); b.live = false; b.onClick = nil; b:EnableMouse(false)
            b.text:SetText("")
            b.line:ClearAllPoints(); b.line:SetPoint("LEFT", b, "LEFT", 8, 0); b.line:SetPoint("RIGHT", b, "RIGHT", -8, 0); b.line:SetColorTexture(1, 1, 1, 0.10); b.line:Show()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
            p.h = SEP_H
        elseif it.header then
            b:SetHeight(HEAD_H); b.live = false; b.onClick = nil; b:EnableMouse(false)
            b.text:SetFontObject(GameFontNormalSmall)
            b.text:ClearAllPoints(); b.text:SetPoint("LEFT", b, "LEFT", 10, 1)
            b.text:SetText(p.label); b.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            b.line:ClearAllPoints(); b.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 0); b.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -8, 0); b.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.35); b.line:Show()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
            width = max(width, (b.text:GetStringWidth() or 0) + 24)
            p.h = HEAD_H
        else
            b:SetHeight(ROW_H)
            b.live = not it.disabled
            b.onClick = (not it.disabled) and it.onClick or nil
            b:EnableMouse(not it.disabled)
            b.text:SetFontObject(GameFontHighlight)
            b.text:ClearAllPoints(); b.text:SetPoint("LEFT", b, "LEFT", lead, 0)
            b.text:SetText(p.label)
            local c = it.color or (it.danger and { 1, 0.5, 0.45 }) or { 0.95, 0.95, 0.95 }
            if it.disabled then c = { 0.5, 0.5, 0.5 } end
            b.text:SetTextColor(c[1], c[2], c[3])
            if p.icon then
                if ns.Art and ns.Art.SetIcon then ns.Art.SetIcon(b.icon, p.icon) end
                b.icon:SetVertexColor(1, 1, 1); b.icon:SetAlpha(it.disabled and 0.35 or 1)
                b.icon:ClearAllPoints(); b.icon:SetPoint("LEFT", b, "LEFT", 9 + (anyTick and 14 or 0), 0)
                b.icon:Show()
            end
            if it.checked ~= nil then b.tick:SetText(it.checked and "|cff74e07f+|r" or "|cff777777-|r") end
            local tw = b.text:GetStringWidth() or 0
            local hw = 0
            if p.hint then
                b.hint:ClearAllPoints(); b.hint:SetPoint("LEFT", b.text, "RIGHT", 8, 0)
                b.hint:SetText(p.hint); hw = (b.hint:GetStringWidth() or 0) + 8
            end
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
            width = max(width, lead + tw + hw + 18)
            p.h = ROW_H
        end
        y = y + p.h
        b:Show()
    end
    for i = 1, #prepared do
        local b = self.rows[i]
        b:ClearAllPoints()
        local yy = PAD + 2
        for k = 1, i - 1 do yy = yy + prepared[k].h end
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -yy); b:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -yy)
    end
    f:SetSize(width, y + PAD)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    self.catcher:Show()
    f:Show()
end

-- convenience: add a divider before the first danger item and return the list (used by menus that want it automatic)
function Menu.Tidy(items)
    local out, seenDanger = {}, false
    for _, it in ipairs(items) do
        if not it.header and not it.separator and not it.icon and autoIcon(it.text) == "skull" then it.danger = true end
        if it.danger and not seenDanger and #out > 0 and not out[#out].separator then out[#out + 1] = { separator = true } end
        if it.danger then seenDanger = true end
        out[#out + 1] = it
    end
    return out
end
