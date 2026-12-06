-- Volume mixer: a small window with the game's sound channels (master, music, effects, ambience, dialog), each with a
-- slider and a mute box. Opens from the minimap button (middle-click, or the right-click menu); the mouse wheel over the
-- minimap button changes the master volume. Uses the game's own sound settings (CVars), so the game's Sound menu agrees.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local X = {}
ns.Mixer = X

X.CH = {
    { "Master",   "Sound_MasterVolume",   "Sound_EnableAllSound" },
    { "Music",    "Sound_MusicVolume",    "Sound_EnableMusic" },
    { "Effects",  "Sound_SFXVolume",      "Sound_EnableSFX" },
    { "Ambience", "Sound_AmbienceVolume", "Sound_EnableAmbience" },
    { "Dialog",   "Sound_DialogVolume",   "Sound_EnableDialog" },
}

local function getN(cv) local ok, v = pcall(GetCVar, cv); return tonumber(ok and v) end
local function set(cv, v) pcall(SetCVar, cv, tostring(v)) end

function X.Get(cv) return getN(cv) end

-- mouse wheel on the minimap button: master volume up or down 5%
function X.Nudge(delta)
    local v = getN("Sound_MasterVolume")
    if not v then return end
    v = math.max(0, math.min(1, math.floor((v + delta * 0.05) * 20 + 0.5) / 20))
    set("Sound_MasterVolume", v)
    if getN("Sound_EnableAllSound") == 0 and v > 0 then set("Sound_EnableAllSound", 1) end
    if X.frame and X.frame:IsShown() then X.Refresh() end
    return v
end

function X.Refresh()
    if not X.frame then return end
    for _, r in ipairs(X.rows) do
        if r.slider.Refresh then r.slider:Refresh() end
        if r.mute.Refresh then r.mute:Refresh() end
    end
end

function X.Create()
    if X.frame then return X.frame end
    local f = CreateFrame("Frame", "EvertallyMixer", UIParent)
    f:SetSize(360, 66 + #X.CH * 30)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if Art and Art.Panel then Art.Panel(f, { divider = 30 }) else
        local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(f); bg:SetColorTexture(0.05, 0.05, 0.07, 0.95)
    end
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -9)
    t:SetText("Volume")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    local mute = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mute:SetPoint("TOPRIGHT", f, "TOPRIGHT", -34, -14)
    mute:SetTextColor(0.6, 0.6, 0.65)
    mute:SetText("on")
    X.rows = {}
    for i, ch in ipairs(X.CH) do
        local name, vol, en = ch[1], ch[2], ch[3]
        if getN(vol) then
            local y = -40 - (#X.rows) * 30
            local s = W.Slider(f, name, 0, 100, 5,
                function() return math.floor((getN(vol) or 0) * 100 + 0.5) end,
                function(v) set(vol, v / 100) end, "%d%%")
            s:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
            local m = W.Checkbox(f, "",
                function() return getN(en) ~= 0 end,
                function(v) set(en, v and 1 or 0) end)
            m:SetSize(24, 22)
            m:SetPoint("TOPRIGHT", f, "TOPRIGHT", -30, y + 1)
            if W.Tip then W.Tip(m, name .. " on/off", "Untick to mute " .. name:lower() .. " without losing the slider setting.") end
            X.rows[#X.rows + 1] = { slider = s, mute = m }
        end
    end
    f:SetHeight(52 + #X.rows * 30)
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 8)
    hint:SetTextColor(0.55, 0.55, 0.6)
    hint:SetText("Tip: the mouse wheel over the minimap button changes Master.")
    f:SetHeight(f:GetHeight() + 14)
    f:Hide()
    X.frame = f
    if ns.EscClose then ns.EscClose("EvertallyMixer") end
    return f
end

function X.Toggle(anchor)
    local f = X.Create()
    if f:IsShown() then f:Hide() return end
    f:ClearAllPoints()
    if anchor then f:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 0, 0) else f:SetPoint("CENTER") end
    X.Refresh()
    f:Show()
end
