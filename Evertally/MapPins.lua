-- Shared world map pins: a module hands in a function that lists pins for a map, and this draws them on the map you are
-- looking at, the same size on screen at any zoom, hidden with the map. Plain frames on the map canvas.
--   ns.MapPins:Add(key, function(mapID) return { { x=, y=, icon=, tip=function(tooltip) ... end }, ... } end)
--   ns.MapPins:Refresh()   when your data or settings change
local ADDON, ns = ...
local P = { sources = {}, order = {} }
ns.MapPins = P
local max = math.max
local GameTooltip = ns.OwnTooltip and ns.OwnTooltip() or _G.GameTooltip

local pins, holder, last = {}, nil, {}

local function canvasOf()
    local W = _G.WorldMapFrame
    if not W then return nil end
    return (W.GetCanvas and W:GetCanvas()) or (W.ScrollContainer and W.ScrollContainer.Child)
end

function P:Add(key, fn)
    if not self.sources[key] then self.order[#self.order + 1] = key end
    self.sources[key] = fn
end

-- one map pin (made once, reused)
local function pin(i)
    local p = pins[i]
    if p then return p end
    p = CreateFrame("Frame", nil, holder)
    p.ring = p:CreateTexture(nil, "ARTWORK"); p.ring:SetAllPoints(p)
    p.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    p.ring:SetVertexColor(0.08, 0.08, 0.1, 0.85)
    p.icon = p:CreateTexture(nil, "OVERLAY")
    p.icon:SetPoint("TOPLEFT", p, "TOPLEFT", 1.5, -1.5); p.icon:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1.5, 1.5)
    p.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    p:EnableMouse(true)
    p:SetScript("OnEnter", function(self)
        if not (self.e and self.e.tip and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(self.e.tip, GameTooltip)
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pins[i] = p
    return p
end

function P:Refresh()
    local W = _G.WorldMapFrame
    local canvas = canvasOf()
    if holder then holder:Hide() end
    if not (W and W:IsShown() and canvas) then return end
    local map = W.GetMapID and W:GetMapID()
    if not map then return end
    if not holder then holder = CreateFrame("Frame", nil, canvas) end
    holder:SetParent(canvas); holder:SetAllPoints(canvas)
    holder:SetFrameStrata("HIGH"); holder:SetFrameLevel((canvas:GetFrameLevel() or 1) + 25)
    holder:Show()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local scale = (canvas.GetEffectiveScale and W.GetEffectiveScale) and (canvas:GetEffectiveScale() / max(0.01, W:GetEffectiveScale())) or 1
    local n = 0
    for _, key in ipairs(self.order) do
        local ok, list = pcall(self.sources[key], map)
        if ok and type(list) == "table" then
            for _, e in ipairs(list) do
                if e.x and e.y and n < 600 then
                    n = n + 1
                    local p = pin(n)
                    p.e = e
                    local size = (e.size or 11) / max(0.2, scale)
                    p:SetSize(size, size)
                    p.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                    p:SetAlpha(e.alpha or 1)
                    p:ClearAllPoints()
                    p:SetPoint("CENTER", canvas, "TOPLEFT", e.x * w, -e.y * h)
                    p:Show()
                end
            end
        end
    end
    for i = n + 1, #pins do pins[i]:Hide() end
    last.map, last.scale = map, scale
end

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
    if map ~= last.map or math.abs((scale or 1) - (last.scale or 1)) > 0.02 then pcall(P.Refresh, P) end
end)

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
