-- Evertally settings window (0.13): left menu (Overview, General, one page per module, Tracker windows,
-- Look & feel, Data & help) with a search box. Module pages are generated from each module's option
-- schema, so a new module shows up here by itself. A launcher is also registered under Esc > Options > AddOns.
local ADDON, ns = ...
local W, Art = ns.Widgets, ns.Art
local Config = {}
ns.Config = Config

local FW, FH = 800, 600
local SIDE_W = 172
local CW, CH = 584, 486                 -- content area (pages are CW x CH)
local ACCENT = (Art and Art.GOLD) or { 0.91, 0.70, 0.31 }
local PER_MENU = 14                     -- dropdown entries per page

---------------------------------------------------------------------
-- Text for module pages (kept here so the module files stay small)
---------------------------------------------------------------------
local ICON = { pace = "rail:pace", purse = "rail:purse", zones = "rail:zones", talk = "quest", nextup = "turnin", handy = "pin", auction = "rail:ledger", fishing = "prof:Fishing", crafts = "prof:First Aid", gather = "prof:Mining" }

local ABOUT = {
    pace = "Experience per hour and per level, time spent on this level, time to level and kills to level. Hover the window for time to level at each pace, updating every second.",
    gather = "What Mining, Herbalism and Skinning give you: the last items, the most found and the zone each came from most. Read from the loot window after you gather.",
    crafts = "Skill ranks and skill-ups this session for every profession you have, such as First Aid, Cooking and Fishing. It only reads your skill list; it does not craft or gather for you.",
    purse = "Gold per hour, with income and spending broken down: vendor sales, repairs, mail and the auction house.",
    zones = "Where to quest next for your level, with routes and flight paths. Open it with /et quest.",
    nextup = "Your quest tracker, ranked: what to hand in, work on or pick up first from where you stand. A pace slider runs from Relaxed to Speedrun, and an XP runway check makes sure you still have the XP to reach 60.",
    talk = "A dialogue box for quest and NPC text. Press Space to continue, accept and turn in.",
    auction = "Your own auction ledger: prices, history, your sales and what is worth crafting. Scans only when you click, and never buys or sells for you.",
    share = "Swaps your auction prices and mining/herb spots with Battle.net friends who also run Evertally on your realm and faction, so whoever scanned last updates you both. Hidden addon messages, only what changed, paused in combat and instances. Nothing personal is sent.",
    fishing = "A fishing journal (every catch, what it is worth, your best places, medals) and a one-click swap into your fishing gear and back. Open it with /et fish.",
    handy = "Your own map notes plus a finder for trainers, vendors and flight masters. Alt+click the world map to add a note.",
}

local ACTIONS = {
    zones = { { "Open", "quest", "Zone Guide window", "Opens the Zone Guide: quests by zone, with routes." } },
    talk = { { "Preview", "talk demo", "Dialogue box preview", "Shows the dialogue box with sample text." } },
    nextup = { { "Report", "next debug", "Quest Compass report", "Text you can copy and send when something looks wrong." } },
    handy = { { "Notes", "pin", "Map notes", "Your shared and per-character notes." }, { "Find", "pin find", "Finder", "Trainers, vendors and flight masters, nearest first." } },
    auction = { { "Prices", "prices", "Price list", "What Ledger has learned so far." }, { "Check", "ah", "Auction house check", "Checks Ledger can see the auction house." } },
}

local DESC = {
    pace = {
        resetOnLogin = "Start a fresh session at each login. A /reload keeps your numbers.",
        afkPause = "Stops the timer while you are AFK so rates stay honest.",
        hideAtMax = "Hides the XP rows once you reach the level cap.",
        restedAware = "Counts your rested bonus when estimating kills to level.",
        warmup = "Rates show -- until the timer has run this long.",
        killWindow = "How many recent kills are averaged for kills to level.",
        rollingMinutes = "Length of the rolling XP per hour window.",
        etaBasis = "Which pace time to level uses: the whole session, the rolling window, or your average pace on this level.",
    },
    fishing = {
        macroSwap = "The one fishing button starts by putting on your fishing pole (the one you pick on the Fishing page). Your other fishing gear and putting normal gear back stay on the page buttons.",
        macroCast = "Once the pole is on, the next press casts Fishing. Each press does one thing; the game runs it, Evertally never presses for you.",
        tracker = "The macro also opens the Fishing Hole tracker so you can see which spots you have fished.",
        trackerCombat = "Closes the tracker when combat starts so it is out of your way. The game does not allow gear changes in combat.",
        closeOnUnequip = "Closes the Fishing Hole tracker as soon as your pole comes off. If the pole never goes on, it closes after 30 seconds.",
        backOnClose = "When you close the Fishing Hole tracker, your normal weapons and gear go back on (out of combat). Turn this off if you want to keep your fishing gear on after closing it.",
        promptRange = "How close you must be to a hole you have fished before for the equip card to appear, and how far you can walk before it goes away again (it hides about 10 yards past this).",
        backAfterCombat = "After combat ends, your normal gear goes back on by itself if your fishing gear was still on.",
        equipAtSpot = "At a hole you have fished before, your fishing gear goes on by itself. Off by default: the card below only asks.",
        spaceKey = "While the Fishing Hole tracker is open and your pole is on, Space works like the fishing button: it casts, and once your line is out it tries to hook the fish. Space goes back to jumping when you close the tracker, take the pole off or enter combat, and Shift+Space jumps while you fish. You can pick a different fishing key below.",
        fishKey = "Which key casts and hooks while the tracker is open and your pole is on. With Space, Shift+Space still jumps. A mouse button or a letter key leaves Space free for jumping.",
        softHook = "Experimental. Turns on the game's soft-target interact (the controller-style interact that targets what is in front of you, like a bobber) only while you are fishing with the tracker open, then puts your setting back. Try it if Space does not hook the fish.",
        hookWith = "Which game action Space uses to hook the fish: Interact with target (the bobber, as on a controller) or Interact with mouseover (keep the cursor on the bobber). Try the other one if the first does nothing.",
        prompt = "When you stand still at a place you have fished before, a small card asks if you want to equip your fishing gear. It only asks; you press the button.",
        promptBack = "After combat, if your fishing gear is still on, a small card asks if you want your normal weapons back.",
        cheer = "A line in chat for a valuable or rare catch, and when you earn a medal.",
    },
    auction = {
        tooltip = "Adds a line with the lowest auction price (from your last scan) to item tooltips.",
        tipAuction = "The lowest auction price from your last scan. Always, only while you hold Ctrl, or never.",
        tipHold = "How many you have and where: bags, bank, mail, worn, and which other characters hold some. Bank and mail are counted once you have opened them on that character.",
        tipVendorPrice = "What a vendor pays for the item, and whether the auction or the vendor pays more after the cut.",
        tipCraft = "On an item you can craft, what the materials cost now and the rough profit. Only recipes your character has learned.",
        tipDE = "On green armor and weapons, what disenchanting could give, priced from your last scan. Lists the estimated value and each material with its chance. Only shown on characters with Enchanting.",
        tipSelling = "A short note on how fast the item has been selling, from the last two scans.",
        tipVendors = "Which vendors sell the item. Long on common trade goods, so it is off by default.",
        tooltipTrend = "Adds the price change compared with about a week ago, once you have scanned on more than one day.",
        scanRemind = "When you open the auction house and your last scan is older than this many hours, a small card offers to scan. It only reminds you; a scan always starts from your own click. 0 turns it off.",
        historyDays = "How long Evertally keeps old prices for the curves. Longer keeps more data in your saved variables.",
    },
    gather = {
        announce = "Prints a chat line each time you gather: the profession, the item, how many and the zone.",
    },
    crafts = {
        resetOnLogin = "Start a fresh session at each login. A /reload keeps your numbers.",
        hideMaxed = "Hides a profession's row once it reaches its highest rank for your level.",
        announce = "Prints a line in chat each time a profession skill goes up.",
        ahMats = "Prices each material at its auction price from your last scan. Materials that are not sold at the auction house use the vendor price you have seen.",
        trackCrafts = "Keeps a list of what you craft, with how many, for the Professions page.",
    },
    purse = {
        resetOnLogin = "Start a fresh session at each login. A /reload keeps your numbers.",
        afkPause = "Stops the timer while you are AFK so rates stay honest.",
        countVendor = "Counts gold from vendor sales as farmed gold.",
        countAuction = "Counts auction house profit (what sales paid minus what you spent buying) in your gold per hour.",
        warmup = "Rates show -- until the timer has run this long.",
    },
    nextup = {
        show = "Shows the Quest Compass list on the right of the screen. Drag its title to move it.",
        mapAreas = "Draws bright numbered circles on the world map over where each quest in your list has its kills, items and objects. A small legend on the map lets you click a quest to hide or show its circles. Blizzard's own quest highlight is separate (turn it off in the map's filter menu under Quest Objectives).",
        hideBlizzard = "Hides Blizzard's own quest tracker while Quest Compass is on. Switch this off to get it back.",
        groupMode = "What to do with quests meant for a group or dungeon. Show, with a tag: they stay in the list marked as group, and a line at the bottom counts them and warns when they are close to turning grey. Only when about to fade: they appear only in the last two levels before they stop paying XP. Hide: never shown.",
        mountGoal = "Gold you are saving for your mount. The Quest Compass footer shows how far along you are. 0 turns it off.",
        showHidden = "Brings back the quests you dismissed with right-click, Do not remind me about this again.",
        pace = "0 is Relaxed (finish the zone, keep side quests), 100 is Speedrun (favour XP per minute, weigh travel, hide low-value detours).",
        rows = "How many entries the list shows before '+N more'.",
        scale = "Size of the Quest Compass list. You can also drag the small grip in its bottom-left corner.",
        locked = "Stops the window from being dragged by accident.",
        runwayGuard = "When the quests left in your level range would not cover the XP you need, keep worthwhile quests listed even on Speedrun.",
    },
    zones = {
        listFilter = "Which zones the left-hand list shows.",
        sort = "How quests inside a zone are ordered.",
        showFuture = "Shows locked quests even when they are far above your level.",
        hideTrivial = "Hides grey (trivial) quests from the Available list.",
        openMap = "Opens the world map when you pick a quest to go to.",
    },
    talk = {
        spaceKey = "Press Space to continue text, accept quests and turn them in.",
        typewriter = "Text appears gradually, like someone speaking.",
        speed = "How fast the text appears.",
        fontSize = "Size of the dialogue text.",
        autoAdvance = "Moves to the next page on its own at reading speed. It never accepts a quest or hands one in for you.",
        autoWpm = "Reading speed for auto-continue, in words per minute.",
        npcSheet = "A small sheet beside the dialogue box: the NPC's level, health, services and quests.",
        npcSheetVendors = "Shows that sheet beside vendor windows too, with notable stock.",
        acceptDelay = "A short pause on the last page so you can read the rewards before Space accepts.",
        portrait = "Shows the NPC's 3D model beside the text.",
        hideDefault = "Hides Blizzard's own quest and gossip windows while the box is open.",
        combatOk = "Allows the dialogue box while you are in combat.",
    },
    handy = {
        showMap = "Draws your notes as icons on the world map.",
        showMinimap = "Draws nearby notes on the minimap.",
        pinSize = "Size of the note icons.",
        ownFaction = "In Find, hides NPCs that only the other faction can use.",
    },
}

---------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------
local function simpleOptions(list)
    local o = {}
    for i, e in ipairs(list) do o[i] = { value = e[1], text = e[2] } end
    return o
end

-- an ON/OFF toggle button bound to a getter and setter
local function mkSwitch(parent, get, set)
    local b = W.Button(parent, "", 56, function(self)
        set(not get())
        self:Refresh()
    end)
    b:SetHeight(20)
    function b:Refresh()
        local on = get() and true or false
        self:SetLabel(on and "ON" or "OFF")
        self:SetActive(on)
    end
    b:Refresh()
    return b
end

-- a labelled slider with its value shown beside it (a large grab area for touch and controller)
local function mkSlider(parent, w, minV, maxV, step, get, set, fmt)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, 20)
    local s = CreateFrame("Slider", nil, f)
    s:SetSize(w - 58, 18)
    s:SetHitRectInsets(-6, -6, -10, -10)   -- a bigger area to grab with a finger
    s:SetPoint("LEFT", f, "LEFT", 0, 0)
    s:SetOrientation("HORIZONTAL")
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetHeight(6)
    track:SetColorTexture(0.22, 0.22, 0.28, 1)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(14, 22)
    thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    s:SetThumbTexture(thumb)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    f.val = W.Label(f, "", "GameFontNormalSmall")
    f.val:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    f.val:SetWidth(50)
    f.val:SetJustifyH("RIGHT")
    local function show(v)
        if type(fmt) == "function" then return fmt(v) end
        if fmt then return string.format(fmt, v) end
        if step >= 1 then return string.format("%d", floor(v + 0.5)) end
        return string.format("%.2f", v)
    end
    s:SetScript("OnValueChanged", function(_, v)
        if f.updating then return end
        v = floor(v / step + 0.5) * step
        v = tonumber(string.format("%.3f", v))
        set(v)
        f.val:SetText(show(v))
    end)
    function f:Refresh()
        self.updating = true
        local v = get() or minV
        s:SetValue(v)
        self.val:SetText(show(v))
        self.updating = false
    end
    f:Refresh()
    return f
end

-- Click to open a list (long lists are paged). options: { {value=,text=} } or a function returning one.
local function mkDrop(parent, w, options, get, set, colored)
    local function opts() return type(options) == "function" and options() or options end
    local b
    -- open the choice menu, a page at a time when there are more choices than fit
    local function open(pageNo)
        local list = opts()
        local n = #list
        local pages = math.max(1, math.ceil(n / PER_MENU))
        pageNo = math.max(1, math.min(pageNo or 1, pages))
        local items = {}
        if pages > 1 then items[#items + 1] = { text = ("Choices  (page %d of %d)"):format(pageNo, pages), header = true } end
        for i = (pageNo - 1) * PER_MENU + 1, math.min(n, pageNo * PER_MENU) do
            local e = list[i]
            local cur = (e.value == get())
            local col = cur and ACCENT or nil
            if colored and ns.Media then
                local r, g, bl = ns.Media:Color(e.value)
                col = { r, g, bl }
            end
            items[#items + 1] = { text = (cur and "> " or "    ") .. e.text, color = col, onClick = function()
                set(e.value)
                b:Refresh()
            end }
        end
        if pageNo < pages then items[#items + 1] = { text = "More choices...", onClick = function()
            C_Timer.After(0, function() open(pageNo + 1) end)
        end } end
        if pageNo > 1 then items[#items + 1] = { text = "Previous choices...", onClick = function()
            C_Timer.After(0, function() open(pageNo - 1) end)
        end } end
        ns.Menu:Open(b, items)
    end
    b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 22)
    b.edge = b:CreateTexture(nil, "BACKGROUND"); b.edge:SetAllPoints(b); b.edge:SetColorTexture(0.42, 0.33, 0.16, 0.9)
    b.bg = b:CreateTexture(nil, "BORDER")
    b.bg:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.bg:SetColorTexture(0.09, 0.085, 0.08, 1)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.hl:SetColorTexture(1, 0.85, 0.5, 0.10)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b, "LEFT", 8, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", -22, 0)
    b.text:SetJustifyH("LEFT")
    -- a divider and a small gold chevron on the right
    b.sep = b:CreateTexture(nil, "ARTWORK"); b.sep:SetSize(1, 14); b.sep:SetPoint("RIGHT", b, "RIGHT", -18, 0)
    b.sep:SetColorTexture(0.42, 0.33, 0.16, 0.8)
    b.arrow = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.arrow:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.arrow:SetText("v")
    b.arrow:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    b:SetScript("OnClick", function() open(1) end)
    function b:SetLabel(t) self.text:SetText(t) end
    function b:SetTip(title, tx) W.Tip(self, title, tx) end
    function b:Refresh()
        local cur = get()
        for _, e in ipairs(opts()) do
            if e.value == cur then self:SetLabel(e.text); return end
        end
        self:SetLabel(tostring(cur))
    end
    b:Refresh()
    return b
end

---------------------------------------------------------------------
-- Pages and rows
---------------------------------------------------------------------
Config.pages, Config.pageOrder, Config.index = {}, {}, {}

-- a settings page: a scroll frame with its own scroll bar, so long pages scroll with the wheel
local function newPage(self, key, title, sub)
    -- every page scrolls: the page frame is the scroll child, so rows can be anchored to it as before
    local sf = CreateFrame("ScrollFrame", nil, self.content)
    sf:SetAllPoints(self.content)
    sf:Hide()
    local p = CreateFrame("Frame", nil, sf)
    p:SetSize(CW, CH)
    sf:SetScrollChild(p)
    sf:EnableMouseWheel(true)
    -- a visible scroll bar: a slim track beside the page with a thumb you can drag; hidden when everything fits
    local track = CreateFrame("Frame", nil, sf)
    track:SetSize(6, CH - 4)
    track:SetPoint("TOPLEFT", sf, "TOPRIGHT", 5, -2)
    local tbg = track:CreateTexture(nil, "BACKGROUND"); tbg:SetAllPoints(track); tbg:SetColorTexture(1, 1, 1, 0.07)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(6)
    local tt = thumb:CreateTexture(nil, "ARTWORK"); tt:SetAllPoints(thumb); tt:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.75)
    track:Hide()
    local function maxScroll() return math.max(0, (p:GetHeight() or CH) - CH) end
    local function setScroll(v)
        sf:SetVerticalScroll(math.max(0, math.min(maxScroll(), v)))
    end
    -- size and place the scroll bar thumb to match how far the page is scrolled
    function p:UpdateBar()
        local mx = maxScroll()
        if mx <= 0 then track:Hide(); return end
        track:Show()
        local th = track:GetHeight() or (CH - 4)
        local total = (p:GetHeight() or CH)
        local len = math.max(28, th * CH / total)
        thumb:SetHeight(len)
        local frac = (sf:GetVerticalScroll() or 0) / mx
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPLEFT", track, "TOPLEFT", 0, -(th - len) * frac)
    end
    sf:SetScript("OnMouseWheel", function(f, d)
        setScroll((f:GetVerticalScroll() or 0) - d * 48)
        p:UpdateBar()
    end)
    thumb:SetScript("OnMouseDown", function(self)
        local _, cy = GetCursorPosition()
        self.dragY, self.dragS = cy, sf:GetVerticalScroll() or 0
        self:SetScript("OnUpdate", function(b)
            local _, y2 = GetCursorPosition()
            local scale = (b.GetEffectiveScale and b:GetEffectiveScale()) or 1
            local th = track:GetHeight() or (CH - 4)
            local len = b:GetHeight() or 28
            local room = math.max(1, th - len)
            setScroll(b.dragS + ((b.dragY - y2) / scale) * maxScroll() / room)
            p:UpdateBar()
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    p.bar = track
    p.sf = sf
    p.key, p.title, p.sub = key, title, sub
    p.widgets = {}
    p.cols = { { x = 0, w = CW, y = 0 } }
    self.pages[key] = p
    self.pageOrder[#self.pageOrder + 1] = key
    return p
end

local function track(page, w)
    page.widgets[#page.widgets + 1] = w
    return w
end

local function refreshPage(page)
    for _, w in ipairs(page.widgets) do
        if w.Refresh then w:Refresh() end
    end
    if page.OnRefresh then page:OnRefresh() end
end

local function header(page, text, col)
    local c = page.cols[col or 1]
    local fs = W.Header(page, text)
    fs:SetPoint("TOPLEFT", page, "TOPLEFT", c.x, -c.y)
    c.y = c.y + 26
    return fs
end

local function gap(page, h, col) local c = page.cols[col or 1]; c.y = c.y + (h or 10) end

-- One setting: label (+ small description) on the left, control on the right.
-- make(parent, controlWidth) returns the control.  opts.col picks a column; opts.compact drops the description
-- under the label (it becomes a tooltip) so two columns fit side by side.
local function addRow(self, page, label, desc, make, opts)
    opts = opts or {}
    local c = page.cols[opts.col or 1]
    local compact = opts.compact
    local labelW0 = compact and 108 or (c.w - 236)
    -- a description wraps under its label: give the row the height of its lines so rows never overlap
    local h = 26
    if not compact then
        if desc and desc ~= "" then
            local lines = math.ceil(#desc / math.max(12, labelW0 / 5.4))
            h = math.max(44, 28 + lines * 12 + 6)
        else h = 30 end
    end
    local r = CreateFrame("Frame", nil, page)
    r:SetSize(c.w, h - 2)
    r:SetPoint("TOPLEFT", page, "TOPLEFT", c.x, -c.y)
    r.hi = r:CreateTexture(nil, "BACKGROUND")
    r.hi:SetAllPoints(r)
    r.hi:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0)
    local labelW = compact and 108 or (c.w - 236)
    r.label = W.Label(r, label, "GameFontHighlight")
    r.label:SetPoint("TOPLEFT", r, "TOPLEFT", 4, compact and -4 or -4)
    r.label:SetWidth(labelW)
    r.label:SetWordWrap(false)
    if desc and desc ~= "" and not compact then
        r.desc = W.Label(r, desc, "GameFontHighlightSmall")
        r.desc:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -2)
        r.desc:SetWidth(labelW)
        r.desc:SetTextColor(0.6, 0.6, 0.66)
    end
    local cw = compact and (c.w - labelW - 10) or 220
    local ctl = make(r, cw)
    ctl:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.ctl = ctl
    function r:Refresh() if ctl.Refresh then ctl:Refresh() end end
    if compact and desc and desc ~= "" then
        r:EnableMouse(true)
        W.Tip(r, label, desc)
    end
    function r:Flash()
        r.hi:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.28)
        C_Timer.After(1.4, function() r.hi:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0) end)
    end
    c.y = c.y + h
    track(page, r)
    self.index[#self.index + 1] = { page = page.key, title = page.title, label = label, desc = desc or "", row = r }
    return r
end

local function rowCheck(self, page, label, desc, get, set, opts)
    return addRow(self, page, label, desc, function(parent) return mkSwitch(parent, get, set) end, opts)
end
local function rowSlider(self, page, label, desc, minV, maxV, step, get, set, opts, fmt)
    return addRow(self, page, label, desc, function(parent, w) return mkSlider(parent, math.min(w, 220), minV, maxV, step, get, set, fmt) end, opts)
end
local function rowDrop(self, page, label, desc, options, get, set, opts, colored)
    return addRow(self, page, label, desc, function(parent, w) return mkDrop(parent, math.min(w, 220), options, get, set, colored) end, opts)
end
-- a settings row with a single action button on the right
local function rowButton(self, page, label, desc, btnText, fn, opts)
    local btn
    local r = addRow(self, page, label, desc, function(parent, w)
        btn = W.Button(parent, btnText, math.min(w, 170), fn)
        btn:SetHeight(22)
        return btn
    end, opts)
    r.button = btn
    return r
end

---------------------------------------------------------------------
-- Overview
---------------------------------------------------------------------
function Config:BuildOverview(page)
    header(page, "Your modules")
    local y = page.cols[1].y
    page.cards = {}
    for _, id in ipairs(ns.moduleOrder) do
        local m = ns.modules[id]
        local card = CreateFrame("Frame", nil, page)
        local aboutText = ABOUT[id] or ""
        local lines = math.ceil(#aboutText / 70)
        local CARD_H = 14 + 18 + 6 + lines * 13 + 10 + 22 + 12      -- top pad, title, gap, text, gap, buttons, bottom pad
        card:SetSize(CW, CARD_H)
        card:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
        local bg = card:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(card)
        bg:SetColorTexture(1, 1, 1, 0.045)
        local ic = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        ic:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -14)
        ic:SetText(Art.icon(ICON[id] or "dot", 34))
        local t = W.Header(card, m.title)
        t:SetPoint("TOPLEFT", card, "TOPLEFT", 62, -14)
        local about = W.Label(card, aboutText, "GameFontHighlightSmall")
        about:SetPoint("TOPLEFT", card, "TOPLEFT", 62, -38)
        about:SetWidth(CW - 62 - 20)
        about:SetJustifyH("LEFT")
        about:SetTextColor(0.65, 0.65, 0.7)
        local sw = mkSwitch(card, function() return m.db.enabled end, function(v)
            if v then ns:EnableModule(id) else ns:DisableModule(id) end
            Config:RefreshOpen()
        end)
        sw:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -12)
        local x = -14
        local btns = {}
        btns[#btns + 1] = { "Settings", function() Config:ShowPage("mod:" .. id) end }
        for _, a in ipairs(ACTIONS[id] or {}) do
            btns[#btns + 1] = { a[1], function() SlashCmdList.EVERTALLY(a[2]) end }
        end
        for i = #btns, 1, -1 do
            local b = W.Button(card, btns[i][1], 74, btns[i][2])
            b:SetHeight(22)
            b:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", x, 12)
            x = x - 80
        end
        card.Refresh = function() sw:Refresh() end
        track(page, card)
        self.index[#self.index + 1] = { page = "mod:" .. id, title = "Modules", label = m.title .. " (module)", desc = ABOUT[id] or "", row = nil }
        y = y + CARD_H + 8
    end
    page.cols[1].y = y + 6
    local tip = W.Label(page, "Tips: right-click any Evertally window for its settings. /et debug opens the diagnostics panel.", "GameFontHighlightSmall")
    tip:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -page.cols[1].y)
    tip:SetWidth(CW)
    tip:SetTextColor(0.6, 0.6, 0.66)
end

---------------------------------------------------------------------
-- General
---------------------------------------------------------------------
function Config:BuildGeneral(page)
    local g = ns.db.general
    header(page, "Display")
    rowDrop(self, page, "Tracker display", "Compact line: a thin bar with a speed gauge for XP/hr and gold/hr. Full windows: the detailed tracker windows. Minimap only: nothing on screen; hover the minimap button for the numbers.",
        simpleOptions({ { "compact", "Compact line" }, { "full", "Full windows" }, { "minimap", "Minimap only" } }),
        function() return g.display end, function(v) g.display = v; ns:UpdateVisibility() end)
    rowDrop(self, page, "Compact style", "Speed gauge fills as you go faster; the faint tick marks your best this session. History graph shows the last 10 minutes as bars.",
        simpleOptions({ { "gauge", "Speed gauge" }, { "graph", "History graph" } }),
        function() return ns.db.pulse.style end, function(v) ns.db.pulse.style = v; if ns.Pulse then ns.Pulse:Refresh() end end)
    rowDrop(self, page, "Icon style", "WoW icons use the game's own icons (professions, coins, quest marks), which fit the rest of the game. Evertally art uses the icons drawn for this addon. Nothing is copied; the game loads its own files.",
        simpleOptions({ { "game", "WoW icons" }, { "evertally", "Evertally art" } }),
        function() return g.iconStyle or "game" end, function(v) g.iconStyle = v; if ns.RefreshAll then ns:RefreshAll(true) end end)
    rowCheck(self, page, "Expand details on hover", "Hover the compact bar and a details panel slides out with every number, and the session reset buttons.",
        function() return ns.db.pulse.expand ~= false end, function(v) ns.db.pulse.expand = v end)
    rowCheck(self, page, "Show windows", "Shows or hides all tracker windows.", function() return g.shown end,
        function(v) g.shown = v; ns:UpdateVisibility() end)
    rowCheck(self, page, "Lock windows", "Stops windows from being dragged by accident.", function() return g.locked end,
        function(v) g.locked = v; ns:RefreshAll(true) end)
    rowCheck(self, page, "Minimap button", "Shows the Evertally button on your minimap.", function() return ns.db.minimap.show end,
        function(v) ns.db.minimap.show = v; if ns.Minimap then ns.Minimap:Update() end end)
    rowCheck(self, page, "Hide windows in combat", "Tucks the tracker away while you fight.", function() return g.hideInCombat end,
        function(v) g.hideInCombat = v; ns:UpdateVisibility() end)
    gap(page, 6)
    header(page, "Numbers and tooltips")
    rowDrop(self, page, "Number format", "How big numbers are written.", simpleOptions({ { "full", "1,234,567" }, { "short", "1.2M" } }),
        function() return g.numberFormat end, function(v) g.numberFormat = v; ns:RefreshAll(false) end)
    rowDrop(self, page, "Tooltip detail", "How much a hover tooltip on a tracker row tells you.", simpleOptions({ { "off", "Off" }, { "basic", "Basic" }, { "full", "Full" } }),
        function() return g.tooltip end, function(v) g.tooltip = v end)
    rowSlider(self, page, "Tooltip delay", "Seconds to wait before a tooltip appears.", 0, 1.5, 0.05,
        function() return g.tipDelay end, function(v) g.tipDelay = v end, nil, "%.2fs")
end

---------------------------------------------------------------------
-- One page per module (from its option schema)
---------------------------------------------------------------------
function Config:BuildModule(page, id)
    local m = ns.modules[id]
    local about = W.Label(page, ABOUT[id] or "", "GameFontHighlightSmall")
    about:SetPoint("TOPLEFT", page, "TOPLEFT", 4, 0)
    about:SetWidth(CW - 8)
    about:SetTextColor(0.65, 0.65, 0.7)
    page.cols[1].y = 34
    rowCheck(self, page, "Enabled", "Turns this module on or off.", function() return m.db.enabled end, function(v)
        if v then ns:EnableModule(id) else ns:DisableModule(id) end
        Config:RefreshOpen()
    end)
    gap(page, 6)
    local d = DESC[id] or {}
    for _, o in ipairs(m.optionSchema) do
        if o.type == "check" then
            rowCheck(self, page, o.label, d[o.key], function() return m.db[o.key] end, function(v)
                m.db[o.key] = v
                ns:RefreshAll(true)
            end)
        elseif o.type == "slider" then
            rowSlider(self, page, o.label, d[o.key], o.min, o.max, o.step, function() return m.db[o.key] end, function(v)
                m.db[o.key] = v
            end)
        elseif o.type == "cycle" then
            local choices = {}
            if o.choices then
                for i, c in ipairs(o.choices) do choices[i] = { value = c[1], text = c[2] } end
            else
                for i, v in ipairs(o.values) do choices[i] = { value = v, text = tostring(v) } end
            end
            rowDrop(self, page, o.label, d[o.key], choices, function() return m.db[o.key] end, function(v)
                m.db[o.key] = v
            end)
        end
    end
    for _, a in ipairs(ACTIONS[id] or {}) do
        gap(page, 4)
        rowButton(self, page, a[3] or a[1], a[4], a[1], function() SlashCmdList.EVERTALLY(a[2]) end)
    end
    if not m.noSession then
        gap(page, 8)
        rowButton(self, page, "Reset data", "Clears this module's numbers. Undo with /et undo or from Data and help.", "Reset", function()
            ns:ResetModules({ id })
        end)
    end
end

---------------------------------------------------------------------
-- Tracker windows
---------------------------------------------------------------------
function Config:BuildWindows(page)
    local cfg = self
    page.cols = { { x = 0, w = 285, y = 36 } }
    local function cur()
        cfg:EnsureSelected()
        return ns:GetWindowData(cfg.selected)
    end
    local function live() return ns.windows[cfg.selected] end
    local function apply()
        local w = live()
        if w then w:ApplyStyle(); w:Rebuild() end
    end

    -- window chips along the top
    page.chips = {}
    for i = 1, 6 do
        local b = W.Button(page, "", 84, function() cfg.selected = ns.db.windows[i] and ns.db.windows[i].id or cfg.selected; refreshPage(page) end)
        b:SetHeight(24)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * 88, 0)
        page.chips[i] = b
    end
    page.newBtn = W.Button(page, "+ New", 70, function()
        local d = ns:AddWindow()
        cfg.selected = d.id
        refreshPage(page)
    end)
    page.newBtn:SetHeight(24)
    page.newBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
    page.newBtn:SetTip("New window", "Adds an empty tracker window. Choose its rows on the right.")

    local function field(name) return function() return cur()[name] end end
    local function setField(name) return function(v) cur()[name] = v; apply() end end
    local C = { compact = true }

    addRow(self, page, "Name", "The window's title.", function(parent, w)
        local eb = W.EditBox(parent, w, function() return cur().name end, function(t)
            if t ~= "" then
                cur().name = t
                local lw = live()
                if lw then lw:Rebuild() end
                refreshPage(page)
            end
        end)
        return eb
    end, C)
    rowSlider(self, page, "Width", "Window width.", 160, 420, 10, field("width"), setField("width"), C)
    rowSlider(self, page, "Scale", "Overall size of the window.", 0.6, 1.6, 0.05, field("scale"), setField("scale"), C)
    rowSlider(self, page, "Font size", "Text size inside the window.", 9, 20, 1, field("fontSize"), setField("fontSize"), C)
    rowSlider(self, page, "Background", "How see-through the window is.", 0, 1, 0.05, field("bgAlpha"), setField("bgAlpha"), C)
    gap(page, 6)
    rowCheck(self, page, "Title bar", "Shows the window's title bar.", field("showTitle"), setField("showTitle"), C)
    rowCheck(self, page, "Reset / Pause", "Shows the Reset and Pause buttons at the bottom.", field("showButtons"), setField("showButtons"), C)
    rowCheck(self, page, "Group headers", "Shows XP / Gold section headers.", field("showHeaders"), setField("showHeaders"), C)
    rowCheck(self, page, "Fade away", "Fades the window when the mouse is not over it.", field("fadeOut"), setField("fadeOut"), C)
    gap(page, 8)
    local del = rowButton(self, page, "Delete window", "Removes this window. You always keep at least one.", "Delete", function()
        if ns:RemoveWindow(cfg.selected) then
            cfg.selected = ns.db.windows[1].id
            refreshPage(page)
        else
            ns:Print("Can't delete the last window.")
        end
    end, C)

    -- right: which rows this window shows (scrolls)
    local head = W.Header(page, "Rows in this window")
    head:SetPoint("TOPLEFT", page, "TOPLEFT", 305, -36)
    local hint = W.Label(page, "Tick to show. ^ v reorders. Wheel scrolls.", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", page, "TOPLEFT", 305, -54)
    hint:SetTextColor(0.6, 0.6, 0.66)
    local scroll = CreateFrame("ScrollFrame", nil, page)
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 305, -74)
    scroll:SetSize(279, CH - 80)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(279, 22 * #ns.rowOrder + 4)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local c = self:GetVerticalScroll()
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.min(max, math.max(0, c - delta * 44)))
    end)
    page.scroll = scroll

    -- show or hide one row in the tracker window being edited, then rebuild it
    local function setRow(id, on)
        local rows = cur().rows
        for i = #rows, 1, -1 do
            if rows[i] == id then table.remove(rows, i) end
        end
        if on then table.insert(rows, id) end
        local w = live()
        if w then w:Rebuild() end
        page:LayoutRows()
    end
    -- move one row up (dir -1) or down (dir 1) in the tracker window being edited
    local function moveRow(id, dir)
        local rows = cur().rows
        for i, r in ipairs(rows) do
            if r == id then
                local j = i + dir
                if j >= 1 and j <= #rows then rows[i], rows[j] = rows[j], rows[i] end
                break
            end
        end
        local w = live()
        if w then w:Rebuild() end
        page:LayoutRows()
    end

    page.rowWidgets = {}
    for _, id in ipairs(ns.rowOrder) do
        local def = ns.rows[id]
        local rw = {}
        rw.chk = W.Checkbox(child, def.label .. "  |cff777777" .. tostring(def.group) .. "|r",
            function()
                for _, r in ipairs(cur().rows) do
                    if r == id then return true end
                end
                return false
            end,
            function(v) setRow(id, v) end)
        rw.chk:SetSize(220, 20)
        rw.up = W.Button(child, "^", 20, function() moveRow(id, -1) end)
        rw.dn = W.Button(child, "v", 20, function() moveRow(id, 1) end)
        page.rowWidgets[id] = rw
    end
    -- list the rows of the window being edited: the ones shown first in their order, then the rest
    function page:LayoutRows()
        local data = cur()
        local order, inWin = {}, {}
        for _, id in ipairs(data.rows) do
            if ns.rows[id] and not inWin[id] then
                inWin[id] = true
                order[#order + 1] = id
            end
        end
        for _, id in ipairs(ns.rowOrder) do
            if not inWin[id] then order[#order + 1] = id end
        end
        for i, id in ipairs(order) do
            local rw = self.rowWidgets[id]
            local yy = -((i - 1) * 22)
            rw.chk:ClearAllPoints()
            rw.chk:SetPoint("TOPLEFT", child, "TOPLEFT", 2, yy)
            rw.up:ClearAllPoints()
            rw.up:SetPoint("TOPLEFT", child, "TOPLEFT", 230, yy)
            rw.dn:ClearAllPoints()
            rw.dn:SetPoint("TOPLEFT", child, "TOPLEFT", 252, yy)
            rw.up:SetShown(inWin[id] and true or false)
            rw.dn:SetShown(inWin[id] and true or false)
            rw.chk:Refresh()
        end
    end
    page.OnRefresh = function(p)
        local wins = ns.db.windows
        for i, b in ipairs(p.chips) do
            local d = wins[i]
            if d then
                b:Show()
                b:SetLabel(d.name)
                b:SetActive(d.id == cfg.selected)
            else
                b:Hide()
            end
        end
        p:LayoutRows()
    end
    self.index[#self.index + 1] = { page = "windows", title = "Tracker windows", label = "Rows in this window", desc = "choose which rows each window shows and their order", row = page }
end

---------------------------------------------------------------------
-- Look and feel
---------------------------------------------------------------------
function Config:BuildLook(page)
    local a = ns.db.appearance
    page.cols = { { x = 0, w = 285, y = 0 }, { x = 299, w = 285, y = 0 } }
    local function style(field) return function(v) a[field] = v; ns:StyleAll(); if page.UpdatePreview then page:UpdatePreview() end end end
    local C1, C2 = { compact = true, col = 1 }, { compact = true, col = 2 }
    local note = W.Label(page, "Changes apply to your tracker windows straight away.", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", page, "TOPLEFT", 4, 0)
    note:SetTextColor(0.6, 0.6, 0.66)
    page.cols[1].y, page.cols[2].y = 22, 22

    header(page, "Text", 1)
    rowDrop(self, page, "Font", "Typeface used in tracker windows.", function() return ns.Media:FontOptions() end, function() return a.font end, style("font"), C1)
    rowDrop(self, page, "Outline", "Outline around text.", ns.Media:OutlineOptions(), function() return a.outline end, style("outline"), C1)
    rowCheck(self, page, "Text shadow", "Adds a soft shadow behind text.", function() return a.shadow end, style("shadow"), C1)
    rowDrop(self, page, "Label color", "Color of row names.", function() return ns.Media:TextColorOptions() end, function() return a.labelColor end, style("labelColor"), C1, true)
    rowDrop(self, page, "Value color", "Color of the numbers.", function() return ns.Media:TextColorOptions() end, function() return a.valueColor end, style("valueColor"), C1, true)
    rowDrop(self, page, "Accent color", "Color of headers and highlights.", function() return ns.Media:TextColorOptions() end, function() return a.accentColor end, style("accentColor"), C1, true)
    gap(page, 8, 1)
    header(page, "Frame", 1)
    rowDrop(self, page, "Border", "Style of the window border.", simpleOptions({ { "ornate", "Ornate" }, { "none", "None" }, { "thin", "Thin" }, { "tooltip", "Tooltip" } }),
        function() return a.border end, style("border"), C1)
    rowCheck(self, page, "Row icons", "Small icon in front of each row.", function() return a.rowIcons end, style("rowIcons"), C1)
    rowDrop(self, page, "Value position", "Numbers sit beside the names or at the right edge.", simpleOptions({ { "column", "Beside labels" }, { "right", "Right edge" } }),
        function() return a.valueAlign end, style("valueAlign"), C1)

    header(page, "XP bar", 2)
    rowDrop(self, page, "Texture", "Look of the bar fill.", function() return ns.Media:TextureOptions() end, function() return a.barTexture end, style("barTexture"), C2)
    rowDrop(self, page, "Color", "Bar color.", function() return ns.Media:BarColorOptions() end, function() return a.barColor end, style("barColor"), C2, true)
    rowSlider(self, page, "Height", "Bar thickness.", 8, 28, 1, function() return a.barHeight end, style("barHeight"), C2)
    rowDrop(self, page, "Bar text", "What the bar says.", simpleOptions({ { "percent", "Percent" }, { "curmax", "Current / max" }, { "remaining", "Remaining" }, { "none", "None" } }),
        function() return a.barText end, style("barText"), C2)

    -- live preview: a small sample window drawn with the same fonts, colors and bar settings
    gap(page, 14, 2)
    header(page, "Preview", 2)
    local py = page.cols[2].y
    local pv = CreateFrame("Frame", nil, page)
    pv:SetSize(285, 150)
    pv:SetPoint("TOPLEFT", page, "TOPLEFT", 299, -py)
    pv.plain = pv:CreateTexture(nil, "BACKGROUND", nil, -6)
    pv.plain:SetAllPoints(pv)
    pv.plain:SetColorTexture(0.04, 0.04, 0.06, 0.92)
    Art.Panel(pv, {})
    pv.edge = {}
    for i = 1, 4 do
        local t = pv:CreateTexture(nil, "BORDER")
        pv.edge[i] = t
    end
    pv.edge[1]:SetPoint("TOPLEFT", pv, "TOPLEFT", 0, 0); pv.edge[1]:SetPoint("TOPRIGHT", pv, "TOPRIGHT", 0, 0); pv.edge[1]:SetHeight(1)
    pv.edge[2]:SetPoint("BOTTOMLEFT", pv, "BOTTOMLEFT", 0, 0); pv.edge[2]:SetPoint("BOTTOMRIGHT", pv, "BOTTOMRIGHT", 0, 0); pv.edge[2]:SetHeight(1)
    pv.edge[3]:SetPoint("TOPLEFT", pv, "TOPLEFT", 0, 0); pv.edge[3]:SetPoint("BOTTOMLEFT", pv, "BOTTOMLEFT", 0, 0); pv.edge[3]:SetWidth(1)
    pv.edge[4]:SetPoint("TOPRIGHT", pv, "TOPRIGHT", 0, 0); pv.edge[4]:SetPoint("BOTTOMRIGHT", pv, "BOTTOMRIGHT", 0, 0); pv.edge[4]:SetWidth(1)
    pv.title = pv:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pv.title:SetPoint("TOPLEFT", pv, "TOPLEFT", 10, -8)
    pv.rows = {}
    local SAMPLE = {
        { "star", "XP / hr", "12,480" },
        { "clock", "Time to level", "1h 24m" },
        { "coin", "Gold / hr", "14g 20s" },
    }
    for i, r in ipairs(SAMPLE) do
        local row = { icon = r[1], text = r[2], value = r[3] }
        row.stripe = pv:CreateTexture(nil, "BACKGROUND", nil, -4)
        row.stripe:SetColorTexture(1, 1, 1, 0.045)
        row.label = pv:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.label:SetJustifyH("LEFT")
        row.valueFs = pv:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.valueFs:SetJustifyH("RIGHT")
        pv.rows[i] = row
    end
    pv.bar = CreateFrame("StatusBar", nil, pv)
    pv.bar:SetMinMaxValues(0, 1)
    pv.bar:SetValue(0.62)
    pv.barBg = pv.bar:CreateTexture(nil, "BACKGROUND")
    pv.barBg:SetAllPoints(pv.bar)
    pv.barText = pv.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pv.barText:SetPoint("CENTER", pv.bar, "CENTER", 0, 0)
    page.preview = pv

    local function styleFS(fs, size)
        local flags = ns.Media:OutlineFlags(a.outline)
        local ok = fs:SetFont(ns.Media:FontPath(a.font), size, flags)
        if ok == false then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
        if a.shadow then fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1) else fs:SetShadowOffset(0, 0) end
    end
    -- redraw the small appearance preview with the current font, colours and border
    function page:UpdatePreview()
        local M = ns.Media
        local d = ns.db.windows[1]
        local fs = math.min(14, math.max(10, (d and d.fontSize) or 11))
        local lineH = fs + 4
        local ornate = (a.border == "ornate")
        Art.PanelShown(pv, ornate, 0.95)
        pv.plain:SetShown(not ornate)
        local er, eg, eb = M:Color(a.accentColor)
        for i, t in ipairs(pv.edge) do
            if a.border == "thin" then t:SetColorTexture(er, eg, eb, 0.8); t:Show()
            elseif a.border == "tooltip" then t:SetColorTexture(0.7, 0.7, 0.7, 1); t:Show()
            else t:Hide() end
        end
        styleFS(pv.title, fs + 1)
        pv.title:SetTextColor(er, eg, eb)
        pv.title:SetText(Art.icon("compass", fs + 6) .. " Main")
        local lr, lg, lb = M:Color(a.labelColor)
        local vr, vg, vb = M:Color(a.valueColor)
        local y = 10 + lineH + 8
        for i, row in ipairs(pv.rows) do
            styleFS(row.label, fs)
            styleFS(row.valueFs, fs)
            row.label:SetTextColor(lr, lg, lb)
            row.valueFs:SetTextColor(vr, vg, vb)
            row.label:SetText((a.rowIcons and (Art.icon(row.icon, fs + 4) .. " ") or "") .. row.text)
            row.valueFs:SetText(row.value)
            row.label:ClearAllPoints(); row.valueFs:ClearAllPoints(); row.stripe:ClearAllPoints()
            row.label:SetPoint("TOPLEFT", pv, "TOPLEFT", 10, -y)
            if a.valueAlign == "right" then
                row.valueFs:SetPoint("TOPRIGHT", pv, "TOPRIGHT", -10, -y)
            else
                row.valueFs:SetPoint("TOPLEFT", pv, "TOPLEFT", 10 + 120, -y)
            end
            row.stripe:SetPoint("TOPLEFT", pv, "TOPLEFT", 6, -(y - 2))
            row.stripe:SetPoint("TOPRIGHT", pv, "TOPRIGHT", -6, -(y - 2))
            row.stripe:SetHeight(lineH)
            row.stripe:SetShown(i % 2 == 1)
            y = y + lineH
        end
        local cr, cg, cb = M:Color(a.barColor)
        pv.bar:ClearAllPoints()
        pv.bar:SetPoint("TOPLEFT", pv, "TOPLEFT", 10, -(y + 6))
        pv.bar:SetPoint("TOPRIGHT", pv, "TOPRIGHT", -10, -(y + 6))
        pv.bar:SetHeight(a.barHeight)
        pv.bar:SetStatusBarTexture(M:TexturePath(a.barTexture))
        pv.bar:SetStatusBarColor(cr, cg, cb, 1)
        if a.barTexture == "Evertally" then
            pv.barBg:SetTexture(Art.tex("barbg"))
        else
            pv.barBg:SetColorTexture(0, 0, 0, 0.5)
        end
        styleFS(pv.barText, math.max(9, fs - 1))
        pv.barText:SetTextColor(1, 1, 1)
        local txt = ({ percent = "62%", curmax = "1,240 / 2,000", remaining = "760 to go", none = "" })[a.barText] or ""
        pv.barText:SetText(txt)
        pv:SetHeight(y + 6 + a.barHeight + 12)
    end
    page.OnRefresh = function(p) p:UpdatePreview() end
end

---------------------------------------------------------------------
-- Data and help
---------------------------------------------------------------------
function Config:BuildData(page)
    local g = ns.db.general
    header(page, "Your data")
    local resetRow
    resetRow = rowButton(self, page, "Reset all data", "Clears XP and gold sessions. Waymarks notes are not touched.", "Reset", function()
        local b = resetRow.button
        if b.armed then
            b.armed = false
            b:SetLabel("Reset")
            ns:ResetAll()
        else
            b.armed = true
            b:SetLabel("Click to confirm")
            C_Timer.After(3, function() b.armed = false; b:SetLabel("Reset") end)
        end
    end)
    rowButton(self, page, "Undo last reset", "Brings back what the last reset cleared.", "Undo", function()
        if ns:Undo() then ns:Print("Restored the last reset.") else ns:Print("Nothing to undo.") end
    end)
    rowButton(self, page, "Window positions", "Moves every tracker window back to its default spot.", "Reset", function() ns:ResetPositions() end)
    gap(page, 8)
    header(page, "Troubleshooting")
    rowButton(self, page, "Debug panel", "Buttons that run checks and give you text to copy into a bug report.", "Open", function() ns.Debug:Show() end)
    rowCheck(self, page, "Debug messages in chat", "Prints extra [Evertally debug] lines while you play. Normally off.", function() return g.debug end,
        function(v) g.debug = v end)
    gap(page, 8)
    header(page, "Commands")
    local list = W.Label(page, "/et   settings           /et quest   Zone Guide\n/et pin   Waymarks (notes)   /et pin find   trainers and vendors\n/et talk   Talk check   /et debug   debug panel\n/et reset   /et undo   /et show | hide | lock | unlock", "GameFontHighlightSmall")
    list:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -page.cols[1].y)
    list:SetWidth(CW - 8)
    list:SetJustifyH("LEFT")
    list:SetTextColor(0.75, 0.75, 0.8)
end

---------------------------------------------------------------------
-- Search
---------------------------------------------------------------------
function Config:BuildSearch(page)
    page.head = W.Header(page, "")
    page.head:SetPoint("TOPLEFT", page, "TOPLEFT", 4, 0)
    page.none = W.Label(page, "Nothing matches. Try a shorter word, like \"gold\", \"font\" or \"space\".", "GameFontHighlight")
    page.none:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -32)
    page.none:Hide()
    page.results = {}
    for i = 1, 9 do
        local b = CreateFrame("Button", nil, page)
        b:SetSize(CW, 44)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -28 - (i - 1) * 48)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.bg:SetColorTexture(1, 1, 1, 0.045)
        b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -7)
        b.name:SetJustifyH("LEFT")
        b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -25)
        b.sub:SetWidth(CW - 20)
        b.sub:SetJustifyH("LEFT")
        b.sub:SetWordWrap(false)
        b.sub:SetTextColor(0.6, 0.6, 0.66)
        b:SetScript("OnEnter", function(self) self.bg:SetColorTexture(1, 1, 1, 0.1) end)
        b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 1, 1, 0.045) end)
        b:SetScript("OnClick", function(self)
            if self.entry then Config:GoTo(self.entry) end
        end)
        b:Hide()
        page.results[i] = b
    end
end

-- settings search: find every option whose label, description or page matches all typed words
function Config:Search(text)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local page = self.pages.search
    if text == "" then
        if self.current == "search" then self:ShowPage(self.last or "overview") end
        return
    end
    local tokens = {}
    for t in text:gmatch("%S+") do tokens[#tokens + 1] = t end
    local found = {}
    for i, e in ipairs(self.index) do
        e.order = i
        local hay = (e.title .. " " .. e.label .. " " .. e.desc):lower()
        local ok = true
        for _, t in ipairs(tokens) do
            if not hay:find(t, 1, true) then ok = false; break end
        end
        if ok then
            local lab = e.label:lower()
            local score = 1
            for _, t in ipairs(tokens) do if lab:find(t, 1, true) then score = 0 end end
            e.score = score
            found[#found + 1] = e
        end
    end
    table.sort(found, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.order < b.order
    end)
    if self.current ~= "search" then self.last = self.current end
    self:ShowPage("search")
    page.head:SetText(("%d result%s"):format(#found, #found == 1 and "" or "s"))
    page.none:SetShown(#found == 0)
    for i, b in ipairs(page.results) do
        local e = found[i]
        b.entry = e
        if e then
            b.name:SetText(e.label)
            b.sub:SetText("|cffe6a64d" .. e.title .. "|r  " .. (e.desc ~= "" and ("-  " .. e.desc) or ""))
            b:Show()
        else
            b:Hide()
        end
    end
end

function Config:GoTo(entry)
    self.suppress = true
    self.searchBox:SetText("")
    self.suppress = false
    if self.searchHint then self.searchHint:Show() end
    self:ShowPage(entry.page)
    if entry.row and entry.row.Flash then entry.row:Flash() end
end

---------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------
local function brandTitle(id) return ns.modules[id].title end

function Config:Host(parent)
    if not self.frame then self.hostParent = parent; self:Create() end
    local f = self.frame
    if f:GetParent() ~= parent then f:SetParent(parent) end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 36)
    f:SetFrameLevel(parent:GetFrameLevel() + 2)
end

function Config:Create()
    local host = self.hostParent
    local f = CreateFrame("Frame", (not host) and "EvertallyConfig" or nil, host or UIParent)
    self.frame = f
    f:SetSize(FW, FH)
    if host then
        f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 36)
    else
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:SetClampedToScreen(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
    end
    f:Hide()
    if not host then
        Art.Panel(f, { divider = 27 })
        local title = W.Header(f, Art.icon("compass", 22) .. " Evertally  |cff9a9aa5v" .. ns.version .. "|r")
        title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -12)
        local close = W.Button(f, "X", 22, function() f:Hide() end)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    end

    -- search
    self.searchBox = W.EditBox(f, SIDE_W - 6, function() return "" end, function() end)
    self.searchBox:SetHeight(24)
    self.searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -44)
    do   -- a gold-edged field with a magnifier, like the rest of the hub
        local sb = self.searchBox
        sb.bg:SetColorTexture(0.07, 0.065, 0.06, 1)
        sb.bg:ClearAllPoints(); sb.bg:SetPoint("TOPLEFT", sb, "TOPLEFT", 1, -1); sb.bg:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", -1, 1)
        sb.rim = sb:CreateTexture(nil, "BACKGROUND", nil, -2); sb.rim:SetAllPoints(sb); sb.rim:SetColorTexture(0.42, 0.33, 0.16, 0.9)
        sb:SetTextInsets(24, 20, 0, 0)
        sb.mag = sb:CreateTexture(nil, "OVERLAY"); sb.mag:SetSize(12, 12); sb.mag:SetPoint("LEFT", sb, "LEFT", 7, 0)
        sb.mag:SetTexture("Interface\\Common\\UI-Searchbox-Icon"); sb.mag:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3])
        sb:SetScript("OnEditFocusGained", function() sb.rim:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
        sb:SetScript("OnEditFocusLost", function() sb.rim:SetColorTexture(0.42, 0.33, 0.16, 0.9) end)
        sb.clear = CreateFrame("Button", nil, sb)
        sb.clear:SetSize(16, 16); sb.clear:SetPoint("RIGHT", sb, "RIGHT", -3, 0)
        sb.clear.t = sb.clear:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); sb.clear.t:SetPoint("CENTER"); sb.clear.t:SetText("x"); sb.clear.t:SetTextColor(0.6, 0.6, 0.65)
        sb.clear:SetScript("OnClick", function() sb:SetText(""); sb:ClearFocus() end)
        sb.clear:Hide()
    end
    self.searchHint = self.searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")   -- on the box itself so it draws above its background
    self.searchHint:SetPoint("LEFT", self.searchBox, "LEFT", 24, 0)
    self.searchHint:SetText("|cff6a6a74Search settings...|r")
    self.searchBox:HookScript("OnTextChanged", function(box)
        self.searchHint:SetShown((box:GetText() or "") == "")
        if box.clear then box.clear:SetShown((box:GetText() or "") ~= "") end
        if not self.suppress then self:Search(box:GetText()) end
    end)

    -- content area
    self.content = CreateFrame("Frame", nil, f)
    self.content:SetSize(CW + 14, CH)
    self.content:SetPoint("TOPLEFT", f, "TOPLEFT", 200, -84)
    self.pageTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    self.pageTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 204, -44)
    self.pageSub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.pageSub:SetPoint("TOPLEFT", f, "TOPLEFT", 204, -64)
    self.pageSub:SetTextColor(0.6, 0.6, 0.66)

    self:EnsureSelected()
    local entries = {}   -- sidebar: { header } or { key, title }
    local function addPage(key, title, sub, build)
        local p = newPage(self, key, title, sub)
        build(self, p)
        return p
    end
    local GROUPS = {
        { "Guides", { "zones", "nextup", "handy", "talk" } },
        { "Tools", { "pace", "purse", "auction" } },
        { "Journal", { "fishing" } },
    }
    entries[#entries + 1] = { header = "Basics" }
    addPage("overview", "Overview", "Turn modules on or off and jump to their settings.", function(s, p) s:BuildOverview(p) end)
    entries[#entries + 1] = { "overview", "Overview", "rail:settings" }
    addPage("general", "General", "Windows, numbers and tooltips.", function(s, p) s:BuildGeneral(p) end)
    entries[#entries + 1] = { "general", "General", "dot" }
    local placed = {}
    local function addMod(id)
        if placed[id] or not ns.modules[id] then return end
        placed[id] = true
        local key = "mod:" .. id
        addPage(key, brandTitle(id), "", function(s, p) s:BuildModule(p, id) end)
        entries[#entries + 1] = { key, brandTitle(id), ICON[id] or "dot", id }
    end
    for _, g in ipairs(GROUPS) do
        local any
        for _, id in ipairs(g[2]) do if ns.modules[id] then any = true end end
        if any then
            entries[#entries + 1] = { header = g[1] }
            for _, id in ipairs(g[2]) do addMod(id) end
        end
    end
    for _, id in ipairs(ns.moduleOrder) do addMod(id) end     -- anything new still shows up
    entries[#entries + 1] = { header = "Display" }
    addPage("windows", "Tracker windows", "What each window shows and how it is laid out.", function(s, p) s:BuildWindows(p) end)
    entries[#entries + 1] = { "windows", "Tracker windows", "rail:pace" }
    addPage("look", "Look and feel", "Fonts, colors and the XP bar.", function(s, p) s:BuildLook(p) end)
    entries[#entries + 1] = { "look", "Look and feel", "star" }
    entries[#entries + 1] = { header = "Help" }
    addPage("data", "Data and help", "Resets, diagnostics and commands.", function(s, p) s:BuildData(p) end)
    entries[#entries + 1] = { "data", "Data and help", "log" }
    local sp = newPage(self, "search", "Search", "Click a result to jump to it.")
    self:BuildSearch(sp)

    -- sidebar: a flat list (icon and name; modules that are off are greyed and say "off")
    self.sideBtns = {}
    local y = -76
    for _, e in ipairs(entries) do
        if e.header then
            y = y - 6
            local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            h:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y)
            h:SetText(e.header:upper())
            h:SetTextColor(0.65, 0.55, 0.35)
            y = y - 15
        else
            local key, modId = e[1], e[4]
            local b = CreateFrame("Button", nil, f)
            b:SetSize(SIDE_W - 6, 22)
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 20, y)
            b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(b); b.hl:SetColorTexture(1, 0.85, 0.5, 0.10)
            b.sel = b:CreateTexture(nil, "BACKGROUND"); b.sel:SetAllPoints(b); b.sel:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25); b.sel:Hide()
            b.mark = b:CreateTexture(nil, "ARTWORK"); b.mark:SetPoint("TOPLEFT", b, "TOPLEFT"); b.mark:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT"); b.mark:SetWidth(3)
            b.mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1); b.mark:Hide()
            b.ico = b:CreateTexture(nil, "ARTWORK"); b.ico:SetSize(16, 16); b.ico:SetPoint("LEFT", b, "LEFT", 8, 0)
            if Art and e[3] then pcall(Art.SetIcon, b.ico, e[3]) end
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetPoint("LEFT", b.ico, "RIGHT", 6, 0)
            b.text:SetText(e[2])
            if modId then
                b.dot = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); b.dot:SetPoint("RIGHT", b, "RIGHT", -8, 0)
            end
            -- highlight this menu entry when its page is open; grey it out when its module is switched off
            function b:SetActive(on)
                self.sel:SetShown(on); self.mark:SetShown(on)
                self.text:SetTextColor(on and 1 or 0.85, on and 0.9 or 0.8, on and 0.6 or 0.6)
                local m = modId and ns.modules[modId]
                local off = m and m.db and not m.db.enabled
                if off then self.text:SetTextColor(0.5, 0.5, 0.5) end
                if self.ico.SetDesaturated then self.ico:SetDesaturated(off and true or false) end
                if self.dot then
                    self.dot:SetText(off and "off" or "")
                    self.dot:SetTextColor(0.5, 0.5, 0.5)
                end
            end
            b:SetScript("OnClick", function() self.suppress = true; self.searchBox:SetText(""); self.suppress = false; self:ShowPage(key) end)
            if modId then W.Tip(b, e[2], "Opens this module's settings.") end
            self.sideBtns[key] = b
            b:SetActive(false)
            y = y - 23
        end
    end
    -- thin divider between menu and content
    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", f, "TOPLEFT", 196, -44)
    div:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 196, 16)
    div:SetWidth(1)
    div:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)

    if not host then ns.EscClose("EvertallyConfig") end
end

function Config:EnsureSelected()
    if not ns:GetWindowData(self.selected) then self.selected = ns.db.windows[1].id end
    if not ns.modules[self.moduleId] then self.moduleId = ns.moduleOrder[1] end
end

function Config:ShowPage(key)
    if not self.pages[key] then key = "overview" end
    self.current = key
    if key ~= "search" then self.last = key end
    for k, pg in pairs(self.pages) do (pg.sf or pg):SetShown(k == key) end
    local p = self.pages[key]
    do   -- size the scroll child to its content, and start at the top
        local h = CH
        for _, c in ipairs(p.cols) do if (c.y or 0) + 90 > h then h = (c.y or 0) + 90 end end
        p:SetHeight(h)
        if p.sf and p.sf.SetVerticalScroll then p.sf:SetVerticalScroll(0) end
        if p.UpdateBar then p:UpdateBar() end
    end
    self.pageTitle:SetText(p.title or "")
    self.pageSub:SetText(p.sub or "")
    for k, b in pairs(self.sideBtns) do b:SetActive(k == key) end
    if key:sub(1, 4) == "mod:" then self.moduleId = key:sub(5) end
    if key ~= "search" then refreshPage(p) end
end

-- older callers pass the previous tab names
local TAB_ALIAS = { appearance = "look" }
function Config:ShowTab(key)
    if key == "modules" then key = "mod:" .. (self.moduleId or ns.moduleOrder[1]) end
    self:ShowPage(TAB_ALIAS[key] or key)
end

function Config:Open(tab, windowId)
    if windowId and ns:GetWindowData(windowId) then self.selected = windowId end
    if ns.Hub and ns.Hub.Open then
        self.pendingTab = tab
        ns.Hub:Open("settings")
        return
    end
    if not self.frame then self:Create() end
    self:EnsureSelected()
    self.frame:Show()
    self:ShowTab(tab or self.last or "overview")
    pcall(function()
        if SettingsPanel and SettingsPanel:IsShown() and ns.MayOpenGameUI(nil) then HideUIPanel(SettingsPanel) end
    end)
end

function Config:RefreshOpen()
    for k, b in pairs(self.sideBtns or {}) do b:SetActive(k == self.current) end
    if self.frame and self.frame:IsShown() and self.current and self.pages[self.current] and self.current ~= "search" then
        refreshPage(self.pages[self.current])
    end
end

function Config:Toggle()
    if ns.Hub and ns.Hub.Toggle then ns.Hub:Toggle("settings"); return end
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

-- A small launcher page under Esc > Options > AddOns (wrapped: the API has changed before).
function Config:RegisterBlizzardCategory()
    if ns.Off and ns.Off("settings") then return end
    pcall(function()
        if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
        local panel = CreateFrame("Frame")
        panel.name = "Evertally"
        local btn = W.Button(panel, "Open", 100, function() Config:Open() end)
        btn:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
        local note = W.Label(panel, "Windows, appearance and module options live in Evertally's own settings window.\nYou can also type /et or right-click any Evertally window.")
        note:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -12)
        local category = Settings.RegisterCanvasLayoutCategory(panel, "Evertally")
        Settings.RegisterAddOnCategory(category)
        ns.settingsCategory = category
    end)
end

Config.ABOUT, Config.ICON, Config.ACTIONS, Config.DESC = ABOUT, ICON, ACTIONS, DESC
