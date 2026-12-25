-- Tweaks: the game's hidden settings (console variables) in one page, with a plain description each.
-- Only settings that exist on this client are shown. The first time you change one, its original value is kept so
-- "Put back my originals" can undo everything. Nothing here touches the game's own frames.
local ADDON, ns = ...
local W = ns.Widgets
local T = {}
ns.Tweaks = T

local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function getCV(cv)
    local ok, v = pcall(GetCVar, cv)
    if ok then return v end
end
-- set a game setting (not in combat)
local function setCV(cv, v)
    if inCombat() then return false end
    -- with the controller bar up, changing the soft-target settings from here makes the game block that bar (taint)
    if cv:find("^SoftTarget") and ns.PadBarActive and ns.PadBarActive() then
        ns:Print("Change " .. cv .. " in the game's own options while the controller interface is on (changing it from an addon makes the game block the controller bar).")
        return false
    end
    local ok = pcall(SetCVar, cv, tostring(v))
    return ok
end
local function defCV(cv)
    local ok, v = pcall(GetCVarDefault, cv)
    if ok then return v end
end

function T.D()
    if not ns.db then return { orig = {}, mine = {} } end
    ns.db.tweaks = ns.db.tweaks or {}
    local d = ns.db.tweaks
    d.orig = d.orig or {}
    d.mine = d.mine or {}
    return d
end

-- kind "bool": onV / offV are the CVar values for on and off.  kind "num": slider lo..hi.
local LIST = {
    { grp = "SEE FARTHER" },
    { cv = "farclip", kind = "num", lo = 400, hi = 1500, step = 50, label = "View distance",
      tip = "How far the world is drawn. The classic menu has no slider for this. Higher looks better and costs frame rate." },
    { cv = "horizonStart", kind = "num", lo = 400, hi = 6000, step = 100, label = "Horizon start",
      tip = "Where the distant fog-and-horizon layer begins. Raise it with View distance so far hills stop fading to haze." },
    { cv = "cameraDistanceMaxZoomFactor", kind = "num", lo = 1, hi = 4, step = 0.1, label = "Camera zoom out",
      tip = "How far you can scroll the camera out. 1 is the normal limit; the game cuts it off at about 50 yards." },
    { cv = "cameraZoomSpeed", kind = "num", lo = 5, hi = 50, step = 1, label = "Zoom speed",
      tip = "How fast the mouse wheel moves the camera." },
    { cv = "cameraYawMoveSpeed", kind = "num", lo = 90, hi = 540, step = 10, label = "Turn speed",
      tip = "How fast the camera turns when you hold a turn key." },
    { cv = "cameraIndirectVisibility", kind = "bool", onV = "1", offV = "0", label = "See through walls",
      tip = "Lets the camera pass through small objects instead of pulling in close to you." },
    { grp = "LESS CLUTTER" },
    { cv = "weatherDensity", kind = "num", lo = 0, hi = 3, step = 1, label = "Weather amount",
      tip = "Rain and snow thickness. 0 turns it off, which helps both frame rate and seeing." },
    { cv = "groundEffectDensity", kind = "num", lo = 16, hi = 256, step = 16, label = "Grass and ground clutter",
      tip = "How many small plants and stones are drawn on the ground. Lower is cleaner and faster." },
    { cv = "groundEffectDist", kind = "num", lo = 40, hi = 500, step = 10, label = "Ground clutter range",
      tip = "How far from you the ground clutter is drawn." },
    { cv = "particleDensity", kind = "num", lo = 10, hi = 100, step = 5, label = "Spell effects",
      tip = "Density of spell sparkles and smoke. Lower makes busy fights easier to read." },
    { grp = "NAMEPLATES" },
    { cv = "nameplateMaxDistance", kind = "num", lo = 10, hi = 60, step = 1, label = "Nameplate distance",
      tip = "How far away you still see name bars over enemies and friends." },
    { cv = "nameplateShowAll", kind = "bool", onV = "1", offV = "0", label = "Always show nameplates",
      tip = "Show them for everyone nearby, not only enemies you are fighting." },
    { cv = "nameplateShowEnemies", kind = "bool", onV = "1", offV = "0", label = "Enemy nameplates",
      tip = "Name bars over hostile creatures and players." },
    { cv = "nameplateShowFriends", kind = "bool", onV = "1", offV = "0", label = "Friendly nameplates",
      tip = "Name bars over friendly players and creatures." },
    { cv = "nameplateMotion", kind = "bool", onV = "1", offV = "0", label = "Stack nameplates",
      tip = "Keeps crowded nameplates from piling on top of each other." },
    { cv = "nameplateSelectedScale", kind = "num", lo = 1, hi = 2, step = 0.1, label = "Target plate size",
      tip = "Makes the nameplate of your target bigger so it stands out." },
    { grp = "TARGETING AND HANDS" },
    { cv = "SoftTargetEnemy", kind = "bool", onV = "3", offV = "0", label = "Action targeting: enemies",
      tip = "Retail-style soft target: the game highlights the enemy in front of you so abilities can hit it without clicking." },
    { cv = "SoftTargetInteract", kind = "bool", onV = "3", offV = "0", label = "Interact with the target in front",
      tip = "Retail-style prompt for the NPC or object you face; the interact key uses it." },
    { cv = "SoftTargetFriend", kind = "bool", onV = "3", offV = "0", label = "Action targeting: friends",
      tip = "The same highlight for friendly players and creatures." },
    { cv = "ActionButtonUseKeyDown", kind = "bool", onV = "1", offV = "0", label = "Cast on key press",
      tip = "Abilities fire when you press the key, not when you let go. Feels faster." },
    { cv = "autoSelfCast", kind = "bool", onV = "1", offV = "0", label = "Self-cast when no target",
      tip = "A beneficial spell lands on you if you have no friendly target." },
    { cv = "autoLootDefault", kind = "bool", onV = "1", offV = "0", label = "Auto loot",
      tip = "Corpses are looted the moment you click them, with no window." },
    { cv = "lootUnderMouse", kind = "bool", onV = "1", offV = "0", label = "Loot window at the mouse",
      tip = "The loot window opens under the cursor, so you move less." },
    { cv = "alwaysCompareItems", kind = "bool", onV = "1", offV = "0", label = "Always compare gear",
      tip = "Item tooltips show what you are wearing in that slot without holding Shift." },
    { grp = "QUESTS, MAP AND CHAT" },
    { cv = "autoQuestWatch", kind = "bool", onV = "1", offV = "0", label = "Track quests automatically",
      tip = "A quest joins your tracker when you accept it." },
    { cv = "autoQuestProgress", kind = "bool", onV = "1", offV = "0", label = "Track quest progress",
      tip = "A quest joins your tracker when you make progress on it." },
    { cv = "rotateMinimap", kind = "bool", onV = "1", offV = "0", label = "Rotate the minimap",
      tip = "The minimap turns with you so up is always where you are facing." },
    { cv = "minimapTrackingShowAll", kind = "bool", onV = "1", offV = "0", label = "Show all tracking",
      tip = "Every tracking type is available on the minimap, not only those you learned." },
    { cv = "colorChatNamesByClass", kind = "bool", onV = "1", offV = "0", label = "Class-coloured chat names",
      tip = "Player names in chat are coloured by class." },
    { cv = "Sound_EnableErrorSpeech", kind = "bool", onV = "1", offV = "0", label = "Spoken error messages",
      tip = "Turn this off to stop the voice saying 'Not enough mana' and similar." },
    { grp = "PICTURE" },
    { cv = "ResampleAlwaysSharpen", kind = "bool", onV = "1", offV = "0", label = "Always sharpen",
      tip = "A sharpening filter that makes the picture crisper." },
    { cv = "maxFPS", kind = "num", lo = 0, hi = 240, step = 10, label = "Frame rate limit",
      tip = "The highest frame rate the game will draw. 0 means no limit." },
    { cv = "screenshotQuality", kind = "num", lo = 1, hi = 10, step = 1, label = "Screenshot quality",
      tip = "Higher is a sharper picture and a bigger file." },
}
T.LIST = LIST

-- which entries exist on this client
local function present(e)
    return e.cv and getCV(e.cv) ~= nil
end

local function remember(cv)
    local d = T.D()
    if d.orig[cv] == nil then d.orig[cv] = getCV(cv) end
end

function T.Set(cv, v)
    if inCombat() then ns:Print("Tweaks wait until you are out of combat.") return false end
    remember(cv)
    if setCV(cv, v) then
        T.D().mine[cv] = tostring(v)
        return true
    end
end

function T.RestoreOriginals()
    if inCombat() then ns:Print("Not in combat.") return end
    local d = T.D()
    local n = 0
    for cv, v in pairs(d.orig) do if setCV(cv, v) then n = n + 1 end end
    d.orig, d.mine = {}, {}
    ns:Print(("Put back %d setting(s) to what they were before you used Tweaks."):format(n))
end

-- put every tweak back to the game's default
function T.GameDefaults()
    if inCombat() then ns:Print("Not in combat.") return end
    local n = 0
    for _, e in ipairs(LIST) do
        if present(e) then
            local dv = defCV(e.cv)
            if dv ~= nil then remember(e.cv); if setCV(e.cv, dv) then T.D().mine[e.cv] = nil; n = n + 1 end end
        end
    end
    ns:Print(("%d setting(s) set to the game's defaults."):format(n))
end

-- one-click: see far
function T.WideView()
    local set = { farclip = 1500, horizonStart = 3000, cameraDistanceMaxZoomFactor = 4, nameplateMaxDistance = 60 }
    local n = 0
    for _, e in ipairs(LIST) do
        local v = e.cv and set[e.cv]
        if v and present(e) then
            if v > e.hi then v = e.hi end
            if T.Set(e.cv, v) then n = n + 1 end
        end
    end
    ns:Print(("Wide view: %d setting(s) raised. Some of them look far, so turn them down if the frame rate drops."):format(n))
end

-- the game forgets a few of these on login (camera zoom for one); put back what you chose
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function()
    C_Timer.After(3, function()
        if inCombat() or not ns.db or not ns.db.tweaks then return end
        for cv, v in pairs(ns.db.tweaks.mine or {}) do
            if getCV(cv) ~= v then setCV(cv, v) end
        end
    end)
end)

---------------------------------------------------------------------
-- hub page
---------------------------------------------------------------------
function T.Page()
    return {
        id = "tweaks", title = "Tweaks", icon = "dot",
        sub = "The game's hidden settings, in plain words. Only those that exist on this client are shown.",
        help = "Each line changes one of the game's console variables, the same as typing /console. The first time you change one, its old value is kept, so 'Put back my originals' undoes everything. Settings you choose are put back on login, since the game forgets a few (camera zoom). Changes wait until you are out of combat.",
        build = function(body)
            local sf = CreateFrame("ScrollFrame", nil, body)
            sf:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -34)
            sf:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -4, 0)
            local child = CreateFrame("Frame", nil, sf)
            child:SetSize(770, 100)
            sf:SetScrollChild(child)
            sf:EnableMouseWheel(true)
            sf:SetScript("OnMouseWheel", function(self, delta)
                local max = math.max(0, child:GetHeight() - self:GetHeight())
                local cur = self:GetVerticalScroll() - delta * 50
                if cur < 0 then cur = 0 elseif cur > max then cur = max end
                self:SetVerticalScroll(cur)
            end)

            local top1 = W.Button(body, "Wide view", 100, function() T.WideView(); body.refreshAll() end)
            top1:SetPoint("TOPLEFT", body, "TOPLEFT", 6, -4)
            top1:SetTip("Wide view", "One click: the farthest view distance, horizon and camera zoom this client allows.")
            local top2 = W.Button(body, "Game defaults", 110, function() T.GameDefaults(); body.refreshAll() end)
            top2:SetPoint("LEFT", top1, "RIGHT", 8, 0)
            top2:SetTip("Game defaults", "Sets every setting on this page to what the game ships with.")
            local top3 = W.Button(body, "Put back my originals", 150, function() T.RestoreOriginals(); body.refreshAll() end)
            top3:SetPoint("LEFT", top2, "RIGHT", 8, 0)
            top3:SetTip("Put back my originals", "Undoes everything you changed here, back to how it was before you first used this page.")
            local hint = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            hint:SetPoint("LEFT", top3, "RIGHT", 12, 0)
            hint:SetTextColor(0.6, 0.6, 0.65)
            hint:SetText("Scroll for more.")

            local widgets = {}
            local y = -4
            local pendingHeader
            for _, e in ipairs(LIST) do
                if e.grp then
                    pendingHeader = e.grp
                elseif present(e) then
                    if pendingHeader then
                        y = y - 8
                        local h = W.Header(child, pendingHeader)
                        h:SetPoint("TOPLEFT", child, "TOPLEFT", 8, y)
                        y = y - 24
                        pendingHeader = nil
                    end
                    local w
                    if e.kind == "bool" then
                        w = W.Checkbox(child, e.label,
                            function() return getCV(e.cv) == e.onV end,
                            function(v) T.Set(e.cv, v and e.onV or e.offV) end)
                    else
                        w = W.Slider(child, e.label, e.lo, e.hi, e.step,
                            function() local n = tonumber(getCV(e.cv)) or e.lo; if n < e.lo then n = e.lo elseif n > e.hi then n = e.hi end; return n end,
                            function(v) T.Set(e.cv, v) end)
                    end
                    w:SetPoint("TOPLEFT", child, "TOPLEFT", 10, y)
                    local d = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    d:SetPoint("TOPLEFT", child, "TOPLEFT", 335, y - 1)
                    d:SetWidth(420); d:SetJustifyH("LEFT"); d:SetTextColor(0.65, 0.65, 0.7)
                    d:SetText(e.tip)
                    widgets[#widgets + 1] = w
                    y = y - 34
                end
            end
            if #widgets == 0 then
                local n = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                n:SetPoint("TOPLEFT", child, "TOPLEFT", 10, -10)
                n:SetText("This client reports none of these settings.")
            end
            child:SetHeight(-y + 20)
            body.refreshAll = function() for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end end
        end,
        refresh = function(body) if body.refreshAll then body.refreshAll() end end,
    }
end
