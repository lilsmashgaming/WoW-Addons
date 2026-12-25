-- Minimap button: left-click opens the Zone Guide, right-click opens a small menu, drag to move it around the minimap.
local ADDON, ns = ...
local GameTooltip = ns.OwnTooltip()          -- our own tooltip, not the game's shared one (see Util.lua)
local M = {}
ns.Minimap = M
local rad, deg, cos, sin, atan2 = math.rad, math.deg, math.cos, math.sin, math.atan2 or function(y, x) return math.atan(y, x) end

local RADIUS_PAD = 5

-- place the minimap button on the edge of the minimap at an angle (round or square minimaps)
local function place(btn, angle)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local r = (Minimap:GetWidth() / 2) + RADIUS_PAD
    local x, y = cos(rad(angle)), sin(rad(angle))
    if shape ~= "ROUND" then
        -- square-ish minimaps: clamp the point to the edge
        local k = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * k, y * k
        r = (Minimap:GetWidth() / 2)
    end
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

-- the minimap button's tooltip
local function tooltip(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Evertally", 1, 0.82, 0.3)
    local function row(label, value) GameTooltip:AddDoubleLine(label, value, 0.75, 0.75, 0.8, 1, 1, 1) end
    local Z = ns.Zones
    if Z and Z.enabled and Z.BuildIndex and Z:BuildIndex() then
        local list = Z:ZoneList("fit")
        if list and list[1] then
            local s = list[1]
            row("Quest next", string.format("%s |cff9a9aa5(%d ready)|r", s.name, s.avail))
        end
    end
    if ns.NextUp and ns.NextUp.IsActive then
        row("Smart questing", ns.NextUp:IsActive() and "|cff73d98con|r" or "|cff9a9aa5off|r")
    end
    -- the compact bar already shows the numbers, so the button only adds them in "Minimap only" mode, and then briefly
    if ns.Pulse and ns.Pulse.AddBrief and ns.db.general.display == "minimap" then
        ns.Pulse:AddBrief(GameTooltip)
    end
    GameTooltip:AddLine(" ")
    if ns.Mixer and ns.Mixer.Get("Sound_MasterVolume") then
        row("Volume", ("%d%%"):format(math.floor(ns.Mixer.Get("Sound_MasterVolume") * 100 + 0.5)))
    end
    GameTooltip:AddLine("Click: open    Right-click: menu    Drag: move", 0.6, 0.6, 0.65)
    GameTooltip:AddLine("Middle-click: volume mixer    Wheel: master volume", 0.6, 0.6, 0.65)
    GameTooltip:Show()
end

function M:Create()
    if self.button or not Minimap then return end
    local b = CreateFrame("Button", "EvertallyMinimapButton", Minimap)
    self.button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    b.evRight = true
    b:RegisterForDrag("LeftButton")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(21, 21)
    icon:SetPoint("CENTER", b, "CENTER", 0, 0)
    if ns.Art then ns.Art.SetIcon(icon, "compass") else icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01") end
    b.icon = icon
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    hl:SetBlendMode("ADD")

    b:SetScript("OnEnter", tooltip)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(self, delta)
        local v = ns.Mixer and ns.Mixer.Nudge(delta)
        if v and GameTooltip and GameTooltip:IsOwned(self) then tooltip(self) end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", function(self, button)
        if IsShiftKeyDown and IsShiftKeyDown() and button == "LeftButton" then ns.Zones.UI:Toggle(); return end
        if button == "MiddleButton" and ns.Mixer then ns.Mixer.Toggle(self); return end
        if button == "LeftButton" and ns.Hub then ns.Hub:Toggle(); return end
        M:OpenMenu(self)
    end)
    local function onDrag()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        cx, cy = cx / scale, cy / scale
        ns.db.minimap.angle = deg(atan2(cy - my, cx - mx)) % 360
        place(b, ns.db.minimap.angle)
    end
    b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDrag) end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
end

function M:OpenMenu(anchor)
    local g = ns.db.general
    local compact = (g.display == "compact")
    ns.Menu:Open(anchor, {
        { text = "Evertally", header = true },
        { text = "Open Evertally  (all modules and settings)", onClick = function() if ns.Hub then ns.Hub:Open() end end },
        { text = "Volume mixer  (master, music, effects...)", onClick = function() if ns.Mixer then ns.Mixer.Toggle(anchor) end end },
        { text = "Roll dice button", checked = not (ns.db and ns.db.roll and ns.db.roll.shown == false), onClick = function()
            if not ns.Roll then return end
            local d = ns.db.roll or {}; ns.db.roll = d
            d.shown = (d.shown == false)
            local b = ns.Roll.Button(); b:SetShown(d.shown)
        end },
        { text = "Zone Guide  (where to quest next)", onClick = function() if ns.Hub then ns.Hub:Open("zones") else ns.Zones.UI:Toggle() end end },
        { text = "Waymarks  (map notes, find trainers and vendors)", onClick = function() if ns.Hub then ns.Hub:Open("handy") else ns.Handy:Command("", "") end end },
        { text = "Ledger  (auction prices and history)", onClick = function() if ns.Hub then ns.Hub:Open("auction") elseif ns.Auction and ns.Auction.OpenWindow then ns.Auction:ToggleWindow() end end },
        { text = (ns.NextUp and ns.NextUp:IsActive()) and "Smart questing: ON  (click to go back to the normal quest tracker)" or "Smart questing: OFF  (click to turn Quest Compass on)",
          onClick = function() if ns.NextUp then ns.NextUp:SetActive(not ns.NextUp:IsActive()) end end },
        { text = compact and "Hide the pace bar" or "Show the pace bar  (XP and gold per hour)",
          onClick = function() if ns.Pulse then ns.Pulse:SetDisplay(compact and "minimap" or "compact") end end },
        { text = "Reset XP session", onClick = function() if ns.Pulse then ns.Pulse:Reset("xp") end end },
        { text = "Reset gold session", onClick = function() if ns.Pulse then ns.Pulse:Reset("gold") end end },
        { text = "Reset both  (undo: /et undo or the Undo item below)", onClick = function() if ns.Pulse then ns.Pulse:Reset("both") end end },
        { text = "Undo last reset", onClick = function() ns:Print(ns:Undo() and "Restored the last reset." or "Nothing to undo.") end },
        { text = (ns.Pad and ns.Pad.IsOn() and "Wayfarer mode: ON  (big buttons)" or "Wayfarer mode: off  (big buttons)"),
          onClick = function() if ns.Pad then ns.Pad:ShowBig() end end },
        { text = "Wayfarer settings...", onClick = function() if ns.Hub then ns.Hub:Open("pad") end end },
        { text = "Settings...", onClick = function() ns.Config:Toggle() end },
        { text = "Hide this button", onClick = function()
            ns.db.minimap.show = false; M:Update()
            ns:Print("Minimap button hidden. Bring it back in Settings > General.")
        end },
    })
end

function M:Update()
    if not Minimap or not ns.db then return end
    self:Create()
    local b = self.button
    if not b then return end
    place(b, ns.db.minimap.angle or 200)
    if ns.db.minimap.show then b:Show() else b:Hide() end
end
