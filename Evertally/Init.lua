-- Evertally startup and slash commands.
local ADDON, ns = ...

local starter = CreateFrame("Frame")
starter:RegisterEvent("ADDON_LOADED")
starter:RegisterEvent("PLAYER_LOGIN")
starter:RegisterEvent("PLAYER_REGEN_DISABLED")
starter:RegisterEvent("PLAYER_REGEN_ENABLED")
starter:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then ns:InitDB() end
    elseif event == "PLAYER_LOGIN" then
        ns:Start()
    elseif ns.db then
        ns.inCombat = (event == "PLAYER_REGEN_DISABLED")
        ns:UpdateVisibility()
    end
end)

-- Gamepad action bar scale (/et padscale). The bar is Blizzard's GamepadMainActionBarFrame. Only its scale is touched, and only out of
-- combat (the bar is a protected frame); a change asked for in combat waits until combat ends. Behind the "padscale" safe switch.
local PADBAR = "GamepadMainActionBarFrame"
-- apply the Wayfarer interface scale when it is set
function ns:ApplyPadScale()
    local g = ns.db and ns.db.general
    local want = g and g.padScale
    if not want or ns.Off("padscale") then return end
    local f = _G[PADBAR]
    if not f then return end
    if InCombatLockdown and InCombatLockdown() then ns.padScalePending = true return end
    ns.padScalePending = nil
    if not g.padScaleOrig then g.padScaleOrig = f:GetScale() or 1 end
    pcall(f.SetScale, f, want)
end

local padWatch = CreateFrame("Frame")
padWatch:RegisterEvent("ADDON_LOADED")
padWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
padWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
padWatch:RegisterEvent("UI_SCALE_CHANGED")
padWatch:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 ~= "Blizzard_GamepadActionBars" then return end
    if not (ns.db and ns.db.general and ns.db.general.padScale) then return end
    if event == "PLAYER_REGEN_ENABLED" and not ns.padScalePending then return end
    ns:ApplyPadScale()
    if C_Timer and C_Timer.After and event ~= "PLAYER_REGEN_ENABLED" then C_Timer.After(2, function() ns:ApplyPadScale() end) end
end)

-- start the addon once the player is in the world: modules, windows, hooks and timers
function ns:Start()
    if not ns.db then ns:InitDB() end
    ns.inCombat = InCombatLockdown and InCombatLockdown() or false
    -- 0.29.1: the hooks on the game's item tooltips are switched off once while we check whether they cause the
    -- "UnitPlayerControlled ... secret values" tooltip error. /et safe tooltip turns them back on.
    if not ns.db.tipHooksOff then
        ns.db.tipHooksOff = true
        local g = ns.db.general
        if g then g.off = g.off or {}; g.off.tooltip = true end
    end
    ns:InitModules()
    ns:SyncKnownRows()
    for _, id in ipairs(ns.moduleOrder) do
        if ns.modules[id].db.enabled then ns:EnableModule(id, true) end
    end
    -- 0.8.1: the Desolace note seeded by 0.8.0 was never verified; remove it once.
    if not ns.db.notesCleaned then
        ns.db.notesCleaned = true
        local list = ns.db.travelNotes or {}
        for i = #list, 1, -1 do
            if list[i].text and list[i].text:find("south-west to the cave entrance", 1, true) then table.remove(list, i) end
        end
    end
    ns:BuildWindows()
    if ns.Minimap then ns.Minimap:Update() end
    ns.Config:RegisterBlizzardCategory()
    ns:Print("v" .. ns.version .. " loaded. Type /et for settings.")
end

---------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------
local HELP = {
    "/et                 open settings",
    "/et show | hide | toggle    windows on/off",
    "/et lock | unlock   lock window dragging",
    "/et reset [xp|gold|all]   reset session data (undo with /et undo)",
    "/et undo            undo the last reset",
    "/et new             add a window",
    "/et quest           Zone Guide: where to quest next + completion (also /et zones, /et compass)",
    "/et pin [name]      Waymarks: add a note where you stand (/et pin with nothing opens your notes, /et pin find searches trainers & vendors)",
    "/et next            Quest Compass: the quest tracker that ranks what to do first (/et next pace 0-100, /et next blizzard, /et next debug)",
    "/et talk            Talk: NPC dialogue box (Space continues / accepts / turns in). Reports what this client supports; /et talk demo previews it",
    "/et fish            Fishing journal (/et fish gear swaps fishing gear on and off, /et fish save saves what you wear as your fishing gear)",
    "/et prices          Ledger: item price history window (works anywhere; needs a saved scan)",
    "/et ah              Ledger: reports what this client's auction house offers (best run with the auction house open)",
    "/et art             show every texture (check that the art loaded)",
    "/et note A > B : text   add your own walking directions between two zones; /et notes lists them",
    "/et why <quest>     show why a quest is offered to you (or not): class, skill, spell and other gates",
    "/et taxi            open a copyable debug window (flight map, API checks, remembered paths)",
    "/et dump            print every row's current value (debug aid)",
    "/et debug           open the debug panel (buttons run the checks, Ctrl+C copies the result); /et debug chat toggles extra chat messages",
}

-- print every row with its current value (for /et rows)
local function dump()
    for _, id in ipairs(ns.rowOrder) do
        local def = ns.rows[id]
        if def.module.enabled then
            local v
            if def.kind == "bar" then
                local cur, mx, rested = ns.Safe("bar " .. id, def.bar)
                v = string.format("%s / %s (rested %s)", tostring(cur), tostring(mx), tostring(rested))
            else
                v = ns.Safe("row " .. id, def.get)
            end
            print(string.format("  %s: %s", def.label, tostring(v)))
        end
    end
end

SLASH_EVERTALLY1 = "/et"
SLASH_EVERTALLY2 = "/evertally"
SlashCmdList["EVERTALLY"] = function(msg)
    local raw = msg or ""
    msg = (msg or ""):lower()
    local cmd, arg = msg:match("^(%S*)%s*(%S*)")
    local g = ns.db and ns.db.general
    if not g then return end

    if cmd == "" or cmd == "hub" then
        if ns.Hub then ns.Hub:Toggle() else ns.Config:Toggle() end
    elseif cmd == "config" or cmd == "options" or cmd == "settings" then
        ns.Config:Toggle()
    elseif cmd == "show" or cmd == "hide" or cmd == "toggle" then
        if cmd == "toggle" then g.shown = not g.shown else g.shown = (cmd == "show") end
        ns:UpdateVisibility()
    elseif cmd == "lock" or cmd == "unlock" then
        g.locked = (cmd == "lock")
        ns:Print("Windows " .. (g.locked and "locked." or "unlocked."))
    elseif cmd == "reset" then
        local n
        if arg == "" or arg == "all" then
            n = ns:ResetAll()
        else
            local m = ns:FindModule(arg)
            if not m then ns:Print("Unknown module: " .. arg); return end
            n = ns:ResetModules({ m.id })
        end
        ns:Print(n > 0 and "Reset. /et undo brings it back." or "Nothing to reset.")
    elseif cmd == "undo" then
        ns:Print(ns:Undo() and "Restored the last reset." or "Nothing to undo.")
    elseif cmd == "route" or cmd == "level" or cmd == "where" then
        ns.Zones.db.listFilter = "route"
        if ns.Zones.UI then ns.Zones.UI.zone = nil; if ns.Zones.UI.frame and ns.Zones.UI.frame:IsShown() then ns.Zones.UI:Refresh() else ns.Zones.UI:Toggle() end end
    elseif cmd == "zones" or cmd == "zone" or cmd == "quests" or cmd == "quest" or cmd == "compass" then
        ns.Zones.UI:Toggle()
    elseif cmd == "pin" or cmd == "pins" or cmd == "handy" or cmd == "waymarks" or cmd == "waymark" then
        ns.Handy:Command(arg, raw:match("^%s*%S+%s+(.+)$") or "")
    elseif cmd == "prices" or cmd == "price" or cmd == "history" then
        if ns.Auction and ns.Auction.OpenWindow then ns.Auction:ToggleWindow() end
    elseif cmd == "ah" or cmd == "auction" or cmd == "auctions" then
        ns.Auction:Command(raw:match("^%s*%S+%s*(.*)$") or "")
    elseif cmd == "fish" or cmd == "fishing" then
        local F = ns.Fishing
        if arg:match("^gear") or arg:match("^swap") or arg:match("^equip") then F:Swap()
        elseif arg:match("^save") then local _, msg = F:SaveSet(); F.Say(msg)
        elseif ns.Hub then ns.Hub:Open("fishing") end
    elseif cmd == "pad" or cmd == "gamepad" or cmd == "ipad" or cmd == "road" or cmd == "wayfarer" then
        -- /et pad (or /et road) flips Wayfarer mode (controller mode, UI scale, gamepad bar size) on or off. /et pad probe lists the controller settings this client has.
        if arg == "probe" then ns.Pad.Probe() return end
        if arg == "find" then ns.Pad.Find() return end
        if arg == "layouts" then ns.Pad.PrintLayouts() return end
        if arg == "big" or arg == "menu" then ns.Pad:ShowBig() return end
        if arg == "panels" then ns.Nav.ControlScreen() return end
        if arg == "test" then ns.navTest = not ns.navTest; ns:Print(ns.navTest and "Button test on. Open an Evertally window in Wayfarer mode and press buttons; each one is listed here. /et pad test again to stop." or "Button test off.") return end
        ns.Pad:Toggle()
    elseif cmd == "padscale" then
        -- /et padscale 1.3 sets the size of the gamepad action bar; /et padscale reset puts it back; /et padscale shows the current one.
        local gg = ns.db.general
        local f = _G[PADBAR]
        if not f then ns:Print("The gamepad action bar is not loaded right now. Turn gamepad mode on (/et pad), then try again.") return end
        if arg == "" then
            ns:Print(("Gamepad bar scale is %.2f (saved: %s). Use /et padscale 1.3, or /et padscale reset."):format(f:GetScale() or 1, gg.padScale and ("%.2f"):format(gg.padScale) or "not set"))
            return
        end
        if arg == "reset" or arg == "default" then
            local orig = gg.padScaleOrig or 1
            gg.padScale = nil
            if InCombatLockdown and InCombatLockdown() then ns:Print("Reset will not take effect until you leave combat; /reload after combat.") return end
            pcall(f.SetScale, f, orig)
            ns:Print(("Gamepad bar scale back to %.2f."):format(orig))
            return
        end
        local n = tonumber(arg)
        if not n then ns:Print("Type a number, like /et padscale 1.3 (0.5 to 2.5), or /et padscale reset.") return end
        n = math.max(0.5, math.min(2.5, n))
        gg.padScale = n
        if ns.Off("padscale") then ns:Print("Saved, but the padscale safe switch is OFF. Use /et safe padscale, then /reload.") return end
        if InCombatLockdown and InCombatLockdown() then ns.padScalePending = true ns:Print(("Scale %.2f saved. It applies when combat ends."):format(n)) return end
        ns:ApplyPadScale()
        ns:Print(("Gamepad bar scale set to %.2f."):format(n))
    elseif cmd == "safe" then
        g.off = g.off or {}
        local what = arg ~= "" and arg or nil
        local valid = {}
        for _, k in ipairs(ns.SAFE) do valid[k] = true end
        if what == "all" then for _, k in ipairs(ns.SAFE) do g.off[k] = true end
        elseif what == "none" or what == "off" then g.off = {}
        elseif what and valid[what] then g.off[what] = not g.off[what] or nil
        elseif what then ns:Print("Unknown switch. Use: " .. table.concat(ns.SAFE, ", ") .. ", all, none"); return end
        local on = {}
        for _, k in ipairs(ns.SAFE) do on[#on + 1] = k .. ": " .. (g.off[k] and "|cffff6060OFF|r" or "on") end
        ns:Print("Safe mode, " .. table.concat(on, ", "))
        if what then ns:Print("Type /reload to apply. /et safe <name> flips one, /et safe all turns every one off, /et safe none puts them back.") end
    elseif cmd == "party" or cmd == "sync" then
        if ns.PartySync then ns.PartySync:Toggle() end
    elseif cmd == "drop" or cmd == "cleanup" or cmd == "log" then
        if ns.Hub then ns.Hub:Open("cleanup") end
    elseif cmd == "roll" or cmd == "dice" then
        if ns.Roll then ns.Roll.Slash(msg:match("^%S+%s+(.+)$") or "") end
    elseif cmd == "recap" then
        local a = (msg:match("^%S+%s+(%S+)") or ""):lower()
        if a == "off" then ns.db.recapOff = true; ns:Print("The recap card at login is off. /et recap on brings it back.")
        elseif a == "on" then ns.db.recapOff = nil; ns:Print("The recap card shows at login again.")
        elseif a == "last" and ns.Recap then local d = ns.db.recap and ns.db.recap[(UnitName("player") or "?") .. "-" .. (GetRealmName() or "")]; if d and d.last then ns.Recap:Show(d.last) else ns:Print("No earlier session on this character yet.") end
        elseif ns.Recap then ns.Recap:ShowNow() end
    elseif cmd == "share" or cmd == "sync" then
        local S = ns.Share
        if S and S.enabled then S:Hello(); ns:Print("Saying hello to friends who run Evertally on this realm; prices and spots follow in the background. " .. (S:StatusLine() or ""))
        else ns:Print("Sharing is off. Turn it on in Settings > Sharing.") end
    elseif cmd == "mail" then
        if ns.Mail then ns.Mail.Slash(msg:match("^%S+%s+(.+)$") or "") end
    elseif cmd == "volume" or cmd == "mixer" or cmd == "sound" then
        if ns.Mixer then ns.Mixer.Toggle() end
    elseif cmd == "scansound" then
        if ns.Auction and ns.Auction.ScanSound then ns.Auction:ScanSound() end
    elseif cmd == "tweaks" or cmd == "cvar" then
        if ns.Hub then ns.Hub:Open("tweaks") end
    elseif cmd == "meter" or cmd == "dmg" or cmd == "damage" then
        if ns.Meter then ns.Meter:Toggle() end
    elseif cmd == "talk" then
        ns.Talk:Command(arg)
    elseif cmd == "next" or cmd == "nextup" or cmd == "tracker" or cmd == "up" then
        ns.NextUp:Command(raw:match("^%s*%S+%s*(.*)$") or "")
    elseif cmd == "art" then
        ns.Art:Preview()
    elseif cmd == "notes" then
        ns.Zones.Travel:ListNotes()
    elseif cmd == "note" then
        local rest = msg:match("^%S+%s+(.+)$") or ""
        local del = rest:match("^del%s+(%d+)$")
        if del then
            ns:Print(ns.Zones.Travel:DeleteNote(tonumber(del)) and "Note deleted." or "No such note.")
        else
            local from, to, text = rest:match("^(.-)%s*>%s*(.-)%s*:%s*(.+)$")
            if from and from ~= "" and to ~= "" then
                local n = ns.Zones.Travel:AddNote(from, to, text)
                ns:Print(("Saved note %d: %s > %s. It shows up in routes between those zones."):format(n, from, to))
            else
                ns:Print("Usage: /et note <from zone> > <to zone> : <text>   (e.g. /et note Thunder Bluff > Desolace : south-west cave into Desolace, then west)")
            end
        end
    elseif cmd == "why" then
        ns.Zones:Why(msg:match("^%S+%s+(.+)$") or "")
    elseif cmd == "taxi" then
        ns.Zones.Travel:Dump()
    elseif cmd == "new" then
        local d = ns:AddWindow()
        ns:Print("Added " .. d.name .. ". Open settings > Windows to choose its rows.")
    elseif cmd == "dump" then
        dump()
    elseif cmd == "savediag" or cmd == "claude" then
        if ns.Debug then ns.Debug:SaveForClaude() end
    elseif cmd == "debug" or cmd == "diag" then
        if arg == "chat" then
            g.debug = not g.debug
            ns:Print("Chat debug messages " .. (g.debug and "on." or "off."))
        else
            ns.Debug:Show(arg == "" and "all" or nil)
        end
    else
        for _, line in ipairs(HELP) do print(line) end
    end
end

-- Companion addons: some Evertally features read their data from other addons (nothing of theirs is copied in).
-- On login, say once which are missing and what that turns off, so an empty feature never looks broken.
do
    local NEED = {
        { "AtlasLootClassic", "leveling hints on materials (Keep / Send to bank) and dungeon drops in Ledger" },
        { "QuestieDB", "the Zone Guide, the Quest Compass and quest item notes" },
    }
    local function present(name)
        local A = _G.C_AddOns
        local get = (A and A.GetAddOnInfo) or _G.GetAddOnInfo
        if not get then return true end
        local ok, nm, _, _, loadable, reason = pcall(get, name)
        if not ok or not nm then return false end
        return reason ~= "MISSING"
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function()
        if ns.db then ns.db.tallies = nil end          -- Tallies were removed: drop their saved scores
        C_Timer.After(6, function()
            local miss = {}
            for _, n in ipairs(NEED) do if not present(n[1]) then miss[#miss + 1] = n end end
            ns.missingCompanions = miss
            if #miss == 0 then return end
            local g = ns.db and ns.db.general
            local key = ""
            for _, n in ipairs(miss) do key = key .. n[1] .. ";" end
            if g and g.companionNote == key then return end        -- told once for this set; again only if it changes
            if g then g.companionNote = key end
            for _, n in ipairs(miss) do
                ns:Print(("|cffffd24a%s is not installed.|r Without it Evertally has no %s. Install it (CurseForge or wherever you get addons) to turn that on."):format(n[1], n[2]))
            end
        end)
    end)
end
