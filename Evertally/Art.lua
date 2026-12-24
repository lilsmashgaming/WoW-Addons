-- Evertally art: original textures drawn by tools/gen_art.py (nothing here is copied from the game or the web),
-- plus optional use of the game's own icons by file name (see Art.GAME).
-- Everything degrades to flat colours if a texture is missing, so the addon never depends on art to work.
local ADDON, ns = ...
local Art = {}
ns.Art = Art

local PATH = "Interface\\AddOns\\" .. tostring(ADDON or "Evertally") .. "\\Art\\"
Art.PATH = PATH

local ICONS = { "bronze", "silver", "gold", "platinum", "quest", "turnin", "log", "flight",
    "boat", "zeppelin", "walk", "crown", "skull", "check", "lock", "star", "compass", "pin", "arrow", "dot", "coin", "clock" }
local INDEX = {}
for i, n in ipairs(ICONS) do INDEX[n] = i - 1 end
Art.ICON_NAMES = ICONS

local CELL, SHEET = 32, 256

function Art.tex(name) return PATH .. name end

-- texcoords of an icon in the sheet (0-1)
function Art.coords(name)
    local i = INDEX[name] or INDEX.dot
    local col, row = i % 8, math.floor(i / 8)
    return col * CELL / SHEET, (col + 1) * CELL / SHEET, row * CELL / SHEET, (row + 1) * CELL / SHEET
end

-- Game icons: Evertally can show the game's OWN icons by file name (Interface\\Icons\\...). Nothing is copied or shipped;
-- the client loads them from its own files, as most addons do. `sure` = a long-standing name used by Blizzard's own UI.
-- When the client can tell whether a file exists (C_Texture.GetFileIDFromPath) every name is checked; when it cannot,
-- only the `sure` ones are used and the rest fall back to Evertally's own art.
local GAME = {
    gold = { "Interface\\MoneyFrame\\UI-GoldIcon", sure = true }, silver = { "Interface\\MoneyFrame\\UI-SilverIcon", sure = true },
    bronze = { "Interface\\MoneyFrame\\UI-CopperIcon", sure = true }, coin = { "Interface\\Icons\\INV_Misc_Coin_01", sure = true },
    quest = { "Interface\\GossipFrame\\AvailableQuestIcon", sure = true }, turnin = { "Interface\\GossipFrame\\ActiveQuestIcon", sure = true },
    log = { "Interface\\Icons\\INV_Misc_Book_09", sure = true }, check = { "Interface\\Buttons\\UI-CheckBox-Check", sure = true },
    skull = { "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", sure = true }, clock = { "Interface\\Icons\\INV_Misc_PocketWatch_01", sure = true },
    flight = { "Interface\\Icons\\Ability_Mount_Wyvern_01" }, walk = { "Interface\\Icons\\Ability_Rogue_Sprint", sure = true },
    crown = { "Interface\\Icons\\INV_Crown_02" }, lock = { "Interface\\Icons\\INV_Misc_Key_03", sure = true },
    compass = { "Interface\\Icons\\INV_Misc_Spyglass_03", sure = true },
    -- hub rail: one distinct icon per page
    ["rail:zones"] = { "Interface\\Icons\\INV_Misc_Map02", sure = true }, ["rail:ledger"] = { "Interface\\Icons\\INV_Scroll_03", sure = true },
    ["rail:purse"] = { "Interface\\Icons\\INV_Misc_Bag_08", sure = true }, ["rail:pace"] = { "Interface\\Icons\\INV_Misc_PocketWatch_01", sure = true },
    ["rail:pvp"] = { "Interface\\Icons\\Ability_DualWield", sure = true },
    ["rail:tally"] = { "Interface\\Icons\\INV_Misc_Coin_01", sure = true },
    ["rail:stats"] = { "Interface\\Icons\\INV_Misc_Note_01", sure = true },
    ["rail:settings"] = { "Interface\\Icons\\INV_Misc_Gear_01", sure = true },
    -- conversation options (Talk) and menus
    chat = { "Interface\\GossipFrame\\GossipGossipIcon", sure = true }, repair = { "Interface\\Icons\\INV_Hammer_20", sure = true },
    bag = { "Interface\\Icons\\INV_Misc_Bag_08", sure = true }, gear = { "Interface\\Icons\\INV_Misc_Gear_01", sure = true },
    -- Ledger
    craft = { "Interface\\Icons\\INV_Hammer_20", sure = true }, flip = { "Interface\\Icons\\INV_Misc_Coin_02", sure = true },
    sellraw = { "Interface\\Icons\\INV_Misc_Bag_08", sure = true }, info = { "Interface\\Icons\\INV_Misc_Note_01", sure = true },
    -- Waymarks Find
    inn = { "Interface\\Icons\\INV_Misc_Rune_01", sure = true }, stable = { "Interface\\Icons\\Ability_Hunter_BeastTaming", sure = true },
    ["class:Warrior"] = { "Interface\\Icons\\ClassIcon_Warrior" },
    ["class:Paladin"] = { "Interface\\Icons\\ClassIcon_Paladin" },
    ["class:Hunter"] = { "Interface\\Icons\\ClassIcon_Hunter" },
    ["class:Rogue"] = { "Interface\\Icons\\ClassIcon_Rogue" },
    ["class:Priest"] = { "Interface\\Icons\\ClassIcon_Priest" },
    ["class:Shaman"] = { "Interface\\Icons\\ClassIcon_Shaman" },
    ["class:Mage"] = { "Interface\\Icons\\ClassIcon_Mage" },
    ["class:Warlock"] = { "Interface\\Icons\\ClassIcon_Warlock" },
    ["class:Druid"] = { "Interface\\Icons\\ClassIcon_Druid" },
    -- professions ("prof:<name>")
    ["prof:Mining"] = { "Interface\\Icons\\Trade_Mining", sure = true }, ["prof:Blacksmithing"] = { "Interface\\Icons\\Trade_BlackSmithing", sure = true },
    ["prof:Alchemy"] = { "Interface\\Icons\\Trade_Alchemy", sure = true }, ["prof:Enchanting"] = { "Interface\\Icons\\Trade_Engraving", sure = true },
    ["prof:Tailoring"] = { "Interface\\Icons\\Trade_Tailoring", sure = true }, ["prof:Leatherworking"] = { "Interface\\Icons\\Trade_LeatherWorking", sure = true },
    ["prof:Engineering"] = { "Interface\\Icons\\Trade_Engineering", sure = true }, ["prof:Herbalism"] = { "Interface\\Icons\\Trade_Herbalism", sure = true },
    ["prof:Skinning"] = { "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", sure = true }, ["prof:Cooking"] = { "Interface\\Icons\\INV_Misc_Food_15", sure = true },
    ["prof:Fishing"] = { "Interface\\Icons\\Trade_Fishing", sure = true }, ["prof:First Aid"] = { "Interface\\Icons\\Spell_Holy_SealOfSalvation", sure = true },
}
Art.GAME = GAME
local checked = {}

local function exists(path)
    local C = _G.C_Texture
    if C and C.GetFileIDFromPath then
        local ok, id = pcall(C.GetFileIDFromPath, path)
        if ok then return id ~= nil and id ~= 0 end
    end
    return nil          -- cannot tell
end

function Art.Style() return not (ns.db and ns.db.general and ns.db.general.iconStyle == "evertally") end

-- the game icon path for a name, or nil when Evertally's own art should be used
function Art.Game(name)
    if not Art.Style() then return nil end
    local g = GAME[name]
    if not g then
        local prof = type(name) == "string" and name:match("^prof:(.+)$")
        return nil
    end
    local c = checked[name]
    if c == nil then
        local e = exists(g[1])
        if e == nil then c = g.sure and g[1] or false else c = e and g[1] or false end
        checked[name] = c
    end
    return c or nil
end
Art.Verified = function() local C = _G.C_Texture; return C and C.GetFileIDFromPath and true or false end

-- inline icon for any FontString: "|T...|t"
function Art.icon(name, size)
    size = size or 14
    local gp = Art.Game(name)
    if gp then
        local crop = gp:find("Icons") and ":0:0:64:64:4:60:4:60" or ""
        return string.format("|T%s:%d:%d:0:-1%s|t", gp, size, size, crop)
    end
    local i = INDEX[name]
    if not i then return "" end
    local col, row = i % 8, math.floor(i / 8)
    local l, t = col * CELL, row * CELL
    return string.format("|T%sicons:%d:%d:0:-1:%d:%d:%d:%d:%d:%d|t", PATH, size, size, SHEET, SHEET, l, l + CELL, t, t + CELL)
end

-- put an icon into a Texture object
function Art.SetIcon(texture, name)
    local gp = Art.Game(name)
    if gp then
        texture:SetTexture(gp)
        if gp:find("Icons") then texture:SetTexCoord(0.07, 0.93, 0.07, 0.93) else texture:SetTexCoord(0, 1, 0, 1) end
        return
    end
    if not INDEX[name] then texture:SetTexture(nil); return end
    texture:SetTexture(PATH .. "icons")
    texture:SetTexCoord(Art.coords(name))
end

local TIER_ICON = { "bronze", "silver", "gold", "platinum" }
function Art.tier(i, size) return Art.icon(TIER_ICON[i] or "dot", size) end

local GOLD = { 0.91, 0.70, 0.31 }
Art.GOLD = GOLD

-- Dressed-up window: textured background, thin gold trim, corner ornaments, optional divider under the header.
-- Returns the frame (for chaining). Safe to call once per frame.
function Art.Panel(f, opts)
    opts = opts or {}
    local parts = {}
    f.artParts = parts
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints(f)
    bg:SetTexture(PATH .. "panel")
    parts[#parts + 1] = bg
    f.artBg = bg
    local inset = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -6)
    inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    inset:SetColorTexture(0, 0, 0, 0.18)
    parts[#parts + 1] = inset
    f.artInset = inset

    local function line(p1, x1, y1, p2, x2, y2, r, g, b, a, layer)
        local t = f:CreateTexture(nil, "BORDER", nil, layer or 0)
        t:SetPoint(p1, f, p1, x1, y1)
        t:SetPoint(p2, f, p2, x2, y2)
        t:SetColorTexture(r, g, b, a)
        parts[#parts + 1] = t
        return t
    end
    local g = opts.color or GOLD
    -- outer dark edge + gold trim + faint inner line
    line("TOPLEFT", 0, 0, "BOTTOMLEFT", 1, 0, 0, 0, 0, 1)
    line("TOPRIGHT", -1, 0, "BOTTOMRIGHT", 0, 0, 0, 0, 0, 1)
    line("TOPLEFT", 0, 0, "TOPRIGHT", 0, -1, 0, 0, 0, 1)
    line("BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 1, 0, 0, 0, 1)
    line("TOPLEFT", 1, -1, "BOTTOMLEFT", 2, 1, g[1], g[2], g[3], 0.85)
    line("TOPRIGHT", -2, -1, "BOTTOMRIGHT", -1, 1, g[1], g[2], g[3], 0.85)
    line("TOPLEFT", 1, -1, "TOPRIGHT", -1, -2, g[1], g[2], g[3], 0.85)
    line("BOTTOMLEFT", 1, 1, "BOTTOMRIGHT", -1, 2, g[1], g[2], g[3], 0.85)
    line("TOPLEFT", 4, -4, "BOTTOMLEFT", 5, 4, g[1], g[2], g[3], 0.16)
    line("TOPRIGHT", -5, -4, "BOTTOMRIGHT", -4, 4, g[1], g[2], g[3], 0.16)
    line("TOPLEFT", 4, -4, "TOPRIGHT", -4, -5, g[1], g[2], g[3], 0.16)
    line("BOTTOMLEFT", 4, 4, "BOTTOMRIGHT", -4, 5, g[1], g[2], g[3], 0.16)

    local size = opts.corner or 30
    local function corner(point, l, r, t, b, dx, dy)
        local c = f:CreateTexture(nil, "ARTWORK", nil, 2)
        c:SetSize(size, size)
        c:SetPoint(point, f, point, dx, dy)
        c:SetTexture(PATH .. "corner")
        c:SetTexCoord(l, r, t, b)
        parts[#parts + 1] = c
        return c
    end
    corner("TOPLEFT", 0, 1, 0, 1, 1, -1)
    corner("TOPRIGHT", 1, 0, 0, 1, -1, -1)
    corner("BOTTOMLEFT", 0, 1, 1, 0, 1, 1)
    corner("BOTTOMRIGHT", 1, 0, 1, 0, -1, 1)

    if opts.divider then
        local d = f:CreateTexture(nil, "ARTWORK", nil, 1)
        d:SetHeight(14)
        d:SetPoint("TOPLEFT", f, "TOPLEFT", 40, -(opts.divider))
        d:SetPoint("TOPRIGHT", f, "TOPRIGHT", -40, -(opts.divider))
        d:SetTexture(PATH .. "divider")
        f.divider = d
        parts[#parts + 1] = d
    end
    return f
end

-- Soft coloured glow strip (used behind headings). Tint with r,g,b.
function Art.Banner(f, r, g, b, a)
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -5)
    t:SetTexture(PATH .. "banner")
    t:SetVertexColor(r or GOLD[1], g or GOLD[2], b or GOLD[3], a or 0.9)
    return t
end

-- /et art: shows every texture so a missing or garbled one is obvious (take a screenshot if something looks wrong).
function Art:Preview()
    local f = self.preview
    if not f then
        f = CreateFrame("Frame", "EvertallyArtPreview", UIParent)
        self.preview = f
        f:SetSize(520, 330)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        Art.Panel(f, { divider = 30 })
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -12)
        title:SetText("Evertally art check  |cff9a9aa5(drag to move, Esc to close)|r")
        local x, y = 24, -52
        for i, name in ipairs(ICONS) do
            local t = f:CreateTexture(nil, "ARTWORK")
            t:SetSize(32, 32)
            t:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
            Art.SetIcon(t, name)
            local l = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            l:SetPoint("TOP", t, "BOTTOM", 0, -1)
            l:SetText(name)
            l:SetTextColor(0.7, 0.7, 0.75)
            x = x + 50
            if i % 10 == 0 then x, y = 24, y - 62 end
        end
        local bg = f:CreateTexture(nil, "ARTWORK")
        bg:SetSize(220, 14); bg:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -190)
        bg:SetTexture(PATH .. "barbg")
        local fill = f:CreateTexture(nil, "OVERLAY")
        fill:SetSize(120, 12); fill:SetPoint("TOPLEFT", f, "TOPLEFT", 25, -191)
        fill:SetTexture(PATH .. "bar"); fill:SetVertexColor(1, 0.82, 0, 1)
        local chip = f:CreateTexture(nil, "ARTWORK")
        chip:SetSize(50, 17); chip:SetPoint("TOPLEFT", f, "TOPLEFT", 270, -189)
        chip:SetTexture(PATH .. "badge"); chip:SetVertexColor(0.95, 0.74, 0.30, 1)
        local chip2 = f:CreateTexture(nil, "ARTWORK")
        chip2:SetSize(50, 17); chip2:SetPoint("TOPLEFT", f, "TOPLEFT", 330, -189)
        chip2:SetTexture(PATH .. "badge"); chip2:SetVertexColor(0.78, 0.30, 0.28, 1)
        local chip3 = f:CreateTexture(nil, "ARTWORK")
        chip3:SetSize(50, 17); chip3:SetPoint("TOPLEFT", f, "TOPLEFT", 390, -189)
        chip3:SetTexture(PATH .. "badge"); chip3:SetVertexColor(0.42, 0.42, 0.48, 1)
        local ban = Art.Banner(f, 0.55, 0.9, 1, 0.8)
        ban:SetSize(470, 40); ban:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -222)
        local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        note:SetPoint("TOPLEFT", f, "TOPLEFT", 30, -232)
        note:SetText(Art.tier(4, 20) .. " Platinum banner sample   " .. Art.icon("flight", 16) .. " " .. Art.icon("walk", 16) .. " " .. Art.icon("boat", 16))
        local help = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        help:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 24, 18)
        help:SetWidth(470)
        help:SetJustifyH("LEFT")
        help:SetTextColor(0.65, 0.65, 0.7)
        help:SetText("If anything above is a solid colour square or missing, the Art folder did not load. Check that Interface\\AddOns\\Evertally\\Art holds the .tga files.")
        ns.EscClose("EvertallyArtPreview")
        f:Hide()
    end
    if f:IsShown() then f:Hide() else f:Show() end
end

-- Show/hide a panel's dressing and make its background follow an opacity (0-1).
function Art.PanelShown(f, shown, alpha)
    if not f.artParts then return end
    for _, t in ipairs(f.artParts) do t:SetShown(shown) end
    if shown and alpha then
        f.artBg:SetAlpha(alpha)
        f.artInset:SetAlpha(alpha)
    end
end
