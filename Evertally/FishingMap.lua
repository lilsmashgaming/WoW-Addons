-- Fishing holes on the world map: a small fish mark for every hole you have caught something at, on the map you are looking at.
-- Hover a mark for what that hole gave you. Plain frames on the map's canvas (no Blizzard map templates), hidden with the map.
local ADDON, ns = ...
local M = ns.Fishing
if not M then return end
local GameTooltip = ns.OwnTooltip()
local floor, max = math.floor, math.max
local function money(c) return (ns.Format and ns.Format.Money and ns.Format.Money(c)) or tostring(c) end

local pins, holder = {}, nil
local last = {}

local function canvasOf()
    local W = _G.WorldMapFrame
    if not W then return nil end
    return (W.GetCanvas and W:GetCanvas()) or (W.ScrollContainer and W.ScrollContainer.Child)
end

-- one fishing-hole mark on the world map (made once, reused)
local function pin(i, canvas)
    local p = pins[i]
    if p then return p end
    p = CreateFrame("Frame", nil, holder)
    p.ring = p:CreateTexture(nil, "ARTWORK")
    p.ring:SetAllPoints(p)
    p.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    p.ring:SetVertexColor(0.05, 0.12, 0.22, 0.9)
    p.icon = p:CreateTexture(nil, "OVERLAY")
    p.icon:SetPoint("TOPLEFT", p, "TOPLEFT", 2, -2); p.icon:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -2, 2)
    p.icon:SetTexture("Interface\\Icons\\INV_Misc_Fish_02")
    p.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    p:EnableMouse(true)
    p:SetScript("OnEnter", function(self)
        local sp = self.sp
        if not (sp and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(M:HoleName(sp), 0.42, 0.72, 1)
        GameTooltip:AddLine(("%d fish from %d casts, %s"):format(sp.n or 0, sp.casts or 0, money(sp.copper or 0)), 0.9, 0.9, 0.9)
        local f = M:Data()
        local list = {}
        for id, c in pairs(sp.items or {}) do list[#list + 1] = { id, c } end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for i = 1, math.min(5, #list) do
            local rec = f.items[list[i][1]]
            GameTooltip:AddLine("  " .. ((rec and rec.name) or ("item " .. list[i][1])) .. "  x" .. list[i][2], 0.8, 0.8, 0.85)
        end
        if sp.best then GameTooltip:AddLine("Best: " .. (sp.best.name or "?") .. "  " .. money(sp.best.v or 0), 1, 0.82, 0.3) end
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pins[i] = p
    return p
end

function M:RefreshPins()
    local W = _G.WorldMapFrame
    local canvas = canvasOf()
    if holder then holder:Hide() end
    if not (W and W:IsShown() and canvas and self.db and self.db.mapPins and self.enabled ~= false) then return end
    local f = self:Data()
    if not f then return end
    local map = W.GetMapID and W:GetMapID()
    if not map then return end
    if not holder then holder = CreateFrame("Frame", nil, canvas) end
    holder:SetParent(canvas); holder:SetAllPoints(canvas)
    holder:SetFrameStrata("HIGH"); holder:SetFrameLevel((canvas:GetFrameLevel() or 1) + 30)
    holder:Show()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    -- keep marks the same size on screen however far the map is zoomed
    local scale = (canvas.GetEffectiveScale and W.GetEffectiveScale) and (canvas:GetEffectiveScale() / max(0.01, W:GetEffectiveScale())) or 1
    local size = 12 / max(0.2, scale)
    local n = 0
    for _, sp in pairs(f.spots) do
        if sp.map == map and (sp.n or 0) > 0 and sp.x and sp.y then
            n = n + 1
            local p = pin(n, canvas)
            p.sp = sp
            p:SetSize(size, size)
            p:ClearAllPoints()
            p:SetPoint("CENTER", canvas, "TOPLEFT", sp.x * w, -sp.y * h)
            p:Show()
        end
    end
    for i = n + 1, #pins do pins[i]:Hide() end
    last.map, last.scale, last.n = map, scale, n
end

-- open the world map on a hole's map (out of combat; the game does not allow it in combat)
function M:OpenMapAt(map)
    if InCombatLockdown and InCombatLockdown() then return end
    if not ns.MayOpenGameUI("Open the map to see your fishing holes.") then return end
    local W = _G.WorldMapFrame
    if not W then return end
    if not W:IsShown() then
        if _G.OpenWorldMap then pcall(OpenWorldMap, map) elseif _G.ToggleWorldMap then pcall(ToggleWorldMap) end
    end
    if W.SetMapID then pcall(W.SetMapID, W, map) end
    if not self.db.mapPins then self.db.mapPins = true end
    self:RefreshPins()
end

-- follow the map: a quiet check while it is open (map changes, zoom), nothing while it is closed
local watch = CreateFrame("Frame")
watch:Hide()
watch:SetScript("OnUpdate", function(self, dt)
    self.t = (self.t or 0) + (dt or 0)
    if self.t < 0.25 then return end
    self.t = 0
    local W = _G.WorldMapFrame
    if not (W and W:IsShown()) then self:Hide(); if holder then holder:Hide() end return end
    local canvas = canvasOf()
    local map = W.GetMapID and W:GetMapID()
    local scale = canvas and canvas.GetEffectiveScale and (canvas:GetEffectiveScale() / max(0.01, W:GetEffectiveScale())) or 1
    if map ~= last.map or math.abs((scale or 1) - (last.scale or 1)) > 0.02 or (M.db and M.db.mapPins and true or false) ~= (holder and holder:IsShown() or false) then
        pcall(M.RefreshPins, M)
    end
end)

-- the world map can load late (on demand): hook it whenever it exists
local hooked = false
local function hook()
    local W = _G.WorldMapFrame
    if hooked or not (W and W.HookScript) then return end
    hooked = true
    W:HookScript("OnShow", function() last.map = nil; watch:Show() end)
    W:HookScript("OnHide", function() watch:Hide(); if holder then holder:Hide() end end)
    if W:IsShown() then watch:Show() end
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function() hook() end)
