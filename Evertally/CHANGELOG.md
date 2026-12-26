# Changelog

All notable changes to Evertally. Newest first.

## 0.42.1 - Sharing removed

- REMOVED price and gathering spot sharing with Battle.net friends for now: it sent too much at once and may have been causing disconnects. Your saved prices and spots are kept.

## 0.42.0 - Accurate crafting prices, Apple TV fixes, clean-up

- FIXED crafting costs and profits: the full scan sometimes read a whole stack's price as the price of one item, so about 50 common materials (Silk Cloth, Linen, Runecloth, Heavy Leather, Thorium...) were counted 5 to 20 times too high. Scans now always read listings as stack prices, and the wrong prices already saved repair themselves on load. Every cost and profit (tooltip Craft line, Ledger crafting, flips, leveling plan, Characters worth) now uses the cheapest listing: what materials cost to buy and what a result must compete with. "Typical" stays in the tooltip for reference.
- FIXED bag prices after a scan: each item in your bags is checked against the live auction list right after a scan, and wrong prices are corrected (a listing of Simple Wood at 25g no longer sets its price).
- FIXED Apple TV / controller play: Evertally no longer opens game windows, changes controller settings or takes over navigation while the game's controller bar is up, which made the game block actions ("Evertally has been blocked from an action"). The mail panel sits beside the mailbox, not inside it.
- NEW Ledger > Crafting: clicking a recipe opens it in your profession window, even when the window is closed. If the game will not open it (in combat, or with the controller bar up), Evertally jumps to the recipe as soon as you open that profession yourself.
- NEW Waymarks > Find: profession trainers show the skill range their rank teaches ("Expert 125-225 (level 20)"), and the list says where you stand and what to train next ("Tailoring 192/225 > Artisan at 200, level 35: 8 more skill"). The tooltip warns when a trainer's rank is too low for your next rank.
- NEW Mail Attach tab: your bag items in a list; press A (or click) to attach one, or one button for all Cloth, Herbs, Ore, Leather or Dust.
- CHANGED Zone Guide opens on the leveling route: the suggested zone follows your level and what you have finished, like a leveling guide ("14-22 The Barrens"), not only what is in your quest log.
- FIXED Space to cast and hook while fishing. Loot from boxes and trunks counts in the Fishing Hole tracker while it is open.
- FIXED Wayfarer: coming back to the desk puts your UI scale and controller setting back.
- REMOVED the grey "Cheapest now" line under the auction sell price; only the red and yellow warnings remain.
- REMOVED zone medal pop-ups (the Zone Guide still shows medals).
- SECURITY: Party Sync only listens to party members and answers a request at most every 10 seconds; Sharing checks every price, point and spot a friend sends (sane values only, no text codes in names, limits per item) and answers a full request at most every 2 minutes.
- FASTER: spell-cast events are received for your own casts only (not every player and nameplate nearby); events a switched-off module used are released; the fishing macro is checked when it changes instead of several times a second; bag repaint waits for the end of a burst.
- CLEAN-UP: removed an unused test file (MeterProbe.lua), 24 functions and 13 values nothing used, and commented every larger function.

## 0.41.0 - Gathering map, Tallies removed

- REMOVED Tallies: the page, the points, tiers, titles and share card, and the points line on Home. The game's own counts are still on the Statistics page. Home's top card now shows your gold on hand and where you are.
- NEW gathering map (like GatherMate): every mining node and herb you gather is kept with its spot, its name ("Copper Vein", "Peacebloom") and what it gave you, and shown as a small mark on the world map. Hover a mark for how often you gathered it, when, and the items. Spots a few steps apart merge into one. "Show on map / Hide on map" on the Gathering page (and in Settings) for mining and herbs separately; the page shows how many spots you know.
- NEW cheapest leveling plan (Professions page > "Leveling plan"): for each skill point from where you are to your cap, the recipe that costs the least per point at your auction prices and the vendor prices Ledger has seen, counting how often it still gives a point (orange always, yellow and green less often, grey never) and taking off what the result sells to a vendor for. Shows steps like "123-125 Bolt of Silk Cloth x17 crafts, 1g 33s", whether you know the recipe or need the trainer, the total, and a shopping list. Recipes that need a recipe item are only used if you know them. Needs AtlasLoot Classic for the recipe list.
- NEW Sharing with Battle.net friends who run Evertally on your realm and faction (the same auction house): your auction prices, their recent history and your mining/herb spots are swapped so whoever scanned last updates you both. The first swap takes about a minute in the background; after that only what changed. Hidden addon messages, paused in combat and instances. Nothing personal is sent (no bags, gold, mail or sales). The Ledger scan line says "Last scan 10 min ago by Sam" and "Prices shared with Sam, 2 min ago"; spots from a friend say "Found by ..." on the map. A chat line says what came in. /et share to swap now; Settings > Sharing to turn prices or spots off. Both of you need this version.
- NEW Characters page (Journal): every character of yours on one page, richest first. Gold on hand, what their bags, bank and mailbox are worth at your auction prices, their professions and skill, and when and where you last played them, with a total across all of them. Mail that runs out within 3 days shows in red. Gold and level fill in as you log into each character; bank and mail once you have opened them.
- The main window keeps working when one page hits an error: that page says so (and the error still shows), the rest stays usable.
- NEW session recap: when you log in, a small card shows how your last session on that character went: time played, gold (net, with made and spent), experience and levels, your best auction sale, fish caught and times gathered. It goes away after 25 seconds, on a click, or with Esc. /reload does not start a new session. /et recap shows this session so far, /et recap last the last one, /et recap off|on for the card at login.
- Not verified in game.

## 0.40.0 - Fishing upgrades

- Fishing skill-up guide: next to the skill bar, about how many casts a skill point takes you lately, points to the cap and casts to get there. A strip under the journal says what to do at the cap (at 150: the book "Expert Fishing - The Bass and You" from Old Man Heming in Booty Bay, lowest level near the inn; at 225: Nat Pagle in Dustwallow Marsh) and how many of your casts land a catch in this zone (green, yellow or red). Points come from catches, so water where fewer fish get away levels you faster.
- Money per place: "Best places" now ranks zones by gold per hour (time spent there; "~" means estimated from casts for zones fished before time was kept). Hover a zone for its gold per hour, totals, and its best catches with where each sells best (auction house after the cut or vendor, "or cook it" for raw fish if you have Cooking). The Holes view's By zone list does the same.
- Fishing holes on the world map: a fish mark for every hole you caught something at; hover for what it gave you. The map button on the Holes view turns them on or off, and clicking a hole in the list opens the map there. Also in Settings > Fishing.
- Catch rate tile now shows this session like the other tiles, with all time underneath.
- Login notice when a companion addon is missing: AtlasLoot Classic (leveling hints on materials, dungeon drops) and QuestieDB (Zone Guide, Quest Compass). Said once, again only if the missing set changes.
- Fishing page redesign: a clean dashboard. The top card shows your angler title, skill bar and skill-up pace, one big button ("Go fishing" / "Done fishing") and a "Set up" menu that spells out the pole, gear set, Fishing macro and tracker (the row of unlabeled icons is gone). Your pole shows by name with its icon. Three tabs: Overview (four numbers, latest catches, the 14-day chart, the skill-up guide), Places (holes and zones, "Show on map") and Records (most caught, best places by gold per hour, medals). Quieter cards: grey labels, white numbers, one blue accent.
- Mail panel: Battle.net friends show the name the game shows for them now (their real name for Real ID friends, or your note on them), not the garbled saved copy; right-click one of their characters > "Name this friend" to pick your own name. Only characters mail can reach are listed: your region and your realm or one connected to it (friends playing in America no longer show on EU). Your characters show with the account's last name (e.g. "Bank Ashvale"), learned from the game's own lines such as your /roll, or set with right-click > "Set the last name".
- Not verified in game.

## 0.39.5 - Sell tab price guard

- FIXED clicking an item on the Bags page could fill the Sell tab with a price many times too high (1g 2s for an item selling at 2s), replacing the game's price a moment after it appeared. The price now comes from the live listings the Sell tab shows, one copper under the cheapest (your own listings skipped), never from an old scan.
- NEW warning under the price box in the Sell tab, for anything you post: red when your price is far above the cheapest right now ("44x above the cheapest (2s 32c). It will likely not sell."), yellow when far below, otherwise the cheapest price in grey.
- Ledger scan: an item's price is read as "the price of one item" only on clear evidence (3+ stack sizes, each seen 3+ times). A wrong reading made the cheapest whole stack the item's price. The next scan corrects the stored prices.
- Fishing: each character remembers its own pole. A pole picked on one character is no longer pushed onto another that does not carry it (that made you pick the pole again); a character without a picked pole uses the pole in its bags.
- Not verified in game.

## 0.39.4 - Mail panel

- NEW mail panel beside the mailbox, with three tabs. **Send to**: everyone you might mail in one list (favourites, your characters, Battle.net friends' characters, friends, recent recipients, guild), with a search box; click a name to fill "To:", right-click to star it. Battle.net friends' characters are remembered once Evertally has seen them online, so they stay on the list after they log off. **Collect**: take everything, gold only or items only, one mail at a time; cash-on-delivery mail is never touched, mail from other players is left alone unless you tick the box, and it stops when your bags are full. **Mailboxes**: what waits on each of your characters (mails, gold, items) and a red warning when the oldest mail runs out within 3 days. `/et mail` shows or hides it, `/et mail off` stops it opening with the mailbox. Not verified in game.

## 0.39.3 - Busy or slow, per item

- Cash in "Gold a day" is the last 24 hours, colored against that item's own usual day (earlier 2 weeks): green 25% above, red 25% below, white about normal, grey not enough scans yet. Not verified in game.

## 0.39.2 - Gold a day in Cash in

- The column is now "Gold a day": the gold value of that item sold on the auction house per day (estimate). Not verified in game.

## 0.39.1 - Sold a day in Cash in

- Cash in shows "Sold a day" for each of your items; how many you have sits next to the name. "?" means not enough scans yet. Not verified in game.

## 0.39.0 - Best sellers shows your stuff; "Cash in"

- Best sellers lists only what you have (any price). The "Only mine" button switches to everything.
- The "Bank alt" tab is now "Cash in". Not verified in game.

## 0.38.1 - Keep or send, on the tooltip

- Hovering a material now says "Keep: <profession>", "Needed later: <profession>" or "Send to bank". Not verified in game.

## 0.38.0 - Journal: best selling days

- New Deals tab "Journal": a bar for each weekday, best one in gold, and the items behind it.
- Switch between gold sold, price, and your own sales. Click an item for its week; click again to go to it.
- Built from your scan history and kept from now on. "Sold" is what left the auction house with the price holding, so it is an estimate. Your own sales are dated by when the mail was read.
- Not verified in game.

## 0.37.0 - Bank alt: keep or sell

- "Sell my stuff" is now "Bank alt".
- Materials your characters can still use to raise a profession say "Keep" (next 25 points) or "Keep for later", and sit at the bottom. Recipes read from AtlasLoot, including ones not learned yet.
- Log in once on each character with professions so its skill levels are known.
- Forever's new recipes have no grey level in AtlasLoot, so 30 points past learning is assumed. Not verified in game.


## 0.36.0 - Farm list ranked for you

- Farm dungeons is ordered by gold, how easy the fight is at your level, and trip time from where you stand using your flight paths.
- "Best for me" hides dungeons above your level; "All dungeons" shows them. Clicking a row shows the dungeon on the map.
- Fight is judged from level gap only; trip times are estimates. Not verified in game.


## 0.35.0 - Deals in plain words

- Four tabs named by what you do: Sell my stuff, Buy for profit, Farm dungeons, Best sellers.
- Sell my stuff puts what is being bought up first ("Now!"), and clicking a bag item opens the Sell tab with it loaded. You press Post.
- Buy for profit says how safe each is: Safe (vendor pays more), Maybe (cheap today), Risky (other items being bought up).
- Not verified in game.


## 0.34.1

- "Hot now" and its chat lines show only items you have (bags, bank, mail, other characters).


## 0.34.0 - Hot now

- Deals opens on "Hot now": items whose supply was bought up since the scan before, with the price holding or rising.
- After a scan, chat names up to three, the ones you hold first.
- Scans 15 minutes apart are now each kept (before, two within half an hour overwrote each other), and a sold-out item is remembered as none left.
- Expired or cancelled auctions look the same as bought ones. Not verified in game.


## 0.33.2 - Old vendor prices

- Vendor prices saved before Blizzard's 7 December change (Golem Heart 2g 50s, now 50s) are thrown away and read again.
- Before an item is called a vendor deal, the price is asked from the game again.
- Not verified in game.


## 0.33.1 - Buy faster, fewer words

- Clicking an item in Deals while the auction house is open goes to its buy page. You still press Buy yourself.
- Deals hover box and column text cut down to short labels and numbers. The big percentage is now "Price now" and "Week ago".
- Not verified in game.

## 0.33.0 - Controller and keyboard everywhere in Wayfarer mode

- In Wayfarer mode every Evertally window can be used with a controller or keyboard: D-pad or arrows move a gold frame, A or Enter selects, B or Escape closes, X or Backspace is right-click, Y or M moves and resizes a panel, LB/RB change page, triggers scroll. A bar at the bottom shows the buttons.
- While a window is open it uses the arrows, Enter, Space, Tab, M and Escape; walking keys still work. Close it to get Space (jump) back.
- On-screen keyboard for search boxes and notes.
- Picking a place (Waymarks, Zone Guide) now opens the world map there; before, it only marked it. If the game then says an action was blocked, /reload clears it.
- Picking an item in Deals searches the auction house while it is open; otherwise it shows the dungeon on the map (dungeon drops) or the price history. Right-click or X lists every place to go: auction search, price history, dungeon, who sells it, recipe. The price list has the same menu.
- On-screen panels (Compass, XP and gold bar, tracker windows, Meter, toasts) are reached from the big Wayfarer screen, /et pad panels or a key binding, so they never take buttons while you play.
- /et pad test lists the controller buttons the addon receives.
- Not verified in game.

## 0.32.0 - Wayfarer big buttons

- New big Wayfarer screen for touch and controller: D-pad or left stick moves, left and right change a value, A accepts, B closes. "Take to the road" is selected when it opens.
- Open it from the minimap right-click menu, the "Big buttons" button on the Wayfarer page, the Wayfarer key binding (which used to switch at once) or /et pad big.
- When the screen size changes (a stream to a tablet or TV), it asks whether to take to the road or return to camp. Nothing changes until you press A or tap. It can be switched off on the big screen.
- Not verified in game, including whether this client passes controller buttons to addon windows.

## 0.31.0 - Deals, rebuilt around money

- Moving (opens first): items leaving the auction house, ranked by gold per day, whether or not the price changed. Shows what you have or can make.
- Your gold: what your characters hold and what you can craft from it, by what it would bring after the cut.
- Buy low: vendor flips and listings far below usual, in one list (was "Vendor beats AH" and "Deals to buy").
- "Selling high" and "Moved" are folded into these; the price change shows when you hover a row.
- Item icons, larger rows, Up and Down buttons, and a value filter.
- Not verified in game yet.

## 0.30.2 - Disenchant ranges

- Each material now shows what it would be worth, low to high, in a right-hand column.
- The single averaged estimate is replaced by the range across every possible result.
- Coin amounts are rounded to whole silver.
- Not verified in game yet.

## 0.30.1 - Simpler disenchant tooltip

- Shows only the estimated value and what the item could disenchant into, with chances and amounts.
- Removed the "vs selling" comparison, the price of each material and the footnote.
- The material list no longer needs Shift.
- Not verified in game yet.

## 0.30.0 - Waymarks Find, rebuilt

- Categories are a tree: Professions, Class trainers (yours first), Travel and Services open and close, with counts.
- New: "In this zone" (the default) and "Dungeons & raids" (entrances from QuestieDB, level ranges from AtlasLoot), plus one entry per class.
- Results sit under headers that open and close. Grouping by zone puts your zone on top; professions can also group by rank, dungeons by level.
- Dungeon names are coloured by your level: green in range, grey below you, orange above.
- Up, Down and Open all buttons; larger rows.
- My notes now sorts by map by default, with your current map first.
- Fixed: the category list ran past the bottom of the window.
- Not verified in game yet.

## 0.29.2
- NEW Ledger > Deals > Dungeon farm: dungeon boss drops that are in your auction scan, with the price after the auction cut, drop chance where AtlasLoot has one, and the boss. "Below my level" limits it to dungeons you have outgrown. Needs the AtlasLoot addon.

## 0.29.1
- FIXED expired auctions were counted with the wrong number: the item's icon id (132799) was read as the count, so one expired stack of 6 Blackmouth Oil showed as 132,799. The count now comes from the mail subject ("Auction expired: Blackmouth Oil (6)"), and the 62 wrong records already saved are repaired on load.
- Selling grade rebuilt (Good / Moderate / Bad / Unknown). Your own results come first when you have them (last 30 days): items sold against items that expired at a fair price. An expiry while someone listed cheaper is now noted as undercut and does not count against the item (Ledger remembers what you listed each auction for and compares it with the market when the expiry mail arrives). Older expiries whose reason is unknown count half. With few sales of your own, the grade comes from how much of the market's supply leaves the auction house per day, shown plainly as a whole-server estimate. The hover shows the evidence: what you sold, what expired and why, the fair-price sell rate, the market estimate, the usual price, and a hint when most expiries were undercuts.
- Ledger selling speed is one word with a colour everywhere: Good (green), Moderate (yellow), Bad (red), Unknown (grey). Item tooltips show just that word. On the Crafting page, hover a recipe for its crafting cost, profit and the selling details (sales a day, usual price, your own sold/expired).
- Wayfarer: device profiles. The "On the road" Edit Mode layout is now a profile: each layout keeps its own Wayfarer settings (game UI scale, gamepad bar size, Compass size and rows, Evertally window size, the switches). Make one Edit Mode layout per device, pick it, set the sliders once.
- Wayfarer turns the Talk module off on the road and back on at camp (switch on the Wayfarer page).
- Ledger prices follow the auction window: whenever the auction house shows its list (any search), its lowest price and quantity per item are taken as the current price, so tooltips and crafting costs match what you see.
- Crafting suggestions now read plainly: the item, Crafting cost, and Profit (+ in green, - in red) per craft. The Crafting table's Materials column is now Crafting cost. Disenchant shows +/- vs selling instead of "beats".
- Ledger scan: whether a listing's buyout is the price of one item or the whole stack is now decided per item from its own listings, not by one vote over the whole scan. A wrong scan-wide vote could make prices several times too high (Oily Blackmouth showing 15s instead of 3s).
- Fishing: the session count (Fish caught, Worth, Gold per hour) no longer resets to 0 on /reload. It carries over and only starts a new session after 30 minutes without fishing.
- Dice roll: fixed "no answer" on this client, where roll lines carry a surname ("Name Surname rolls 86 (1-100)"); your own roll is now recognised and lands on the real number.
- NEW dice button: a movable dice on screen does /roll with a slot-machine reveal. Numbers spin and tick, slow down, then land on your real roll with a pop and a burst, coloured by how good it is (grey, green, blue, purple, orange, gold), with a sound to match (level-up for a max roll, a groan for a 1). Rolls by others show too, and a board under it ranks everyone's rolls from the last minute, highest first. Right-click the dice for the range (100, 20, 6, 1000); `/et roll`, `/et roll 20`, `/et roll 5-10`, `/et roll hide|show`; also in the minimap menu.
- The disenchanting value in item tooltips now shows only on characters that know Disenchant (have Enchanting).
- Ledger scan reminder: its Scan button now opens the Evertally tab in the auction window and starts the scan there, so you see the progress bar instead of it running in the background.
- NEW volume mixer: middle-click the minimap button (or Volume mixer in its right-click menu, or `/et volume`) for sliders and on/off boxes for Master, Music, Effects, Ambience and Dialog. The mouse wheel over the minimap button turns the master volume up or down 5%; the button's tooltip shows the volume. Uses the game's own sound settings.
- Quest item tooltips no longer call valuable items junk. An item another quest still needs (say a Green Hills of Stranglethorn page) says Keep, and which quest; an item no quest needs but that sells says what it is worth (auction or vendor) and to keep or sell it. Only a quest item with no quest left and no value says Safe to delete, and only those are listed on the Quest log page.
- Quest Compass follows the Level route like the Zone Guide does: its list now covers the route's current stop (pick-ups there included) as well as the zone you stand in, and the zone name at the top shows the route stop in gold when you are elsewhere. Everything else is summed up under In other zones.
- Ledger scan, clearer: a real Scan button at the bottom left (it says Scanning... while it runs, or Wait m:ss when the game will not allow another scan yet), and a bigger progress bar next to it with what is happening and a percent. When the scan runs and the Ledger is not open (say you started it from the reminder), a small bar shows at the top of the screen. The old magnifier and its text at the top right are gone. When the scan finishes you hear the auction house coin sound (the ching ching when the auction window closes) (`/et scansound` plays it; off switch in Settings).
- Quest log page judges quests by the whole Level route, not just the next three stops: quests in a route zone that still give good XP are kept ("worth finishing: Desolace"), quests for a later route stop are kept ("on your route: Arathi Highlands, levels 38-39"). Only clear cases are ticked (off the route, well above you, grey, dungeon far above you); borderline ones (dungeon quests at your level) go under "Your call" unticked. Horde and Alliance routes gained a second Arathi Highlands visit at 38-40.
- Quest Compass in flight also shows how many quests each route stop has in your log, and your quest log count with a /et drop reminder when it is nearly full.
- Quest Compass on a flight path: shows only "In flight. Suggested areas:" with the Level route's next stops, and goes back to the normal list when you land. Fixed the "Nothing to do here" text overlapping the other-zones block, and the "+0 more" line.
- Quest Compass is simpler: the pace slider, XP bar and "Next: go to..." lines are gone; the list shows only this zone's tasks, grouped by quest giver or spot; dungeon runs move to the group line; other zones are summed up in one short block ("Undercity: 1 to hand in"). The old full view is one setting away (Quest Compass: Simple list).
- Zone Guide > Level route now follows the classic levelling route that online guides use (Horde and Alliance, by level: for Horde, Barrens, Stonetalon, Ashenvale, Thousand Needles, Hillsbrad, Arathi, Desolace, Stranglethorn, Dustwallow, Badlands, Swamp of Sorrows, Tanaris, Feralas, Hinterlands, Un'Goro, Felwood, Burning Steppes, Winterspring, the Plaguelands, Silithus). The crowned stop says GO HERE NOW; stops whose quests you have done are greyed and skipped. Rows show what you can pick up and what is already in your log, plus a short note (where to base, second visit).
- Quest Compass: the list keeps its order. It only reorders when you accept or hand in a quest, level up or change zone, never because you walked around. "Where next" follows the Level route ("Route says: go to Desolace for levels 33-35"). Both can be switched off in Settings. The panel is wider and stop names are bigger, so less text is cut off. The Zone Guide button now says Quest Compass instead of Smart questing.
- NEW quest item tooltips: hover an item in your bags and Evertally says which quest in your log it is for, shows that quest's note (what to do with it) and any hidden steps. Quest items no quest in your log needs say "Not needed ... safe to delete". The Quest log page also lists those items under "Quest items you can delete".
- Talk: a quest you hold but cannot hand in yet now shows the game's grey question mark (it showed a book); a quest ready to hand in keeps the yellow one.
- NEW Quest log page (under GAME in the window; `/et drop` opens it): when your quest log is full, it lists the quests to drop first and why (zone not on your next Level route stops, well above your level, dungeon quest, grey), then the ones to keep. Every row has a tick box (the suggested ones come ticked; click a row or its box to change it) and Show (opens it in the game's quest log); one Drop button at the bottom abandons every ticked quest after a second click. Tick suggested and Untick all help. Class and profession quests and anything you can hand in are always kept.
- The `/etprobe` test tool is no longer loaded (it had done its job; it listened to combat events the game restricts for addons and may have caused a "blocked from an action" popup).
- NEW Zone Guide > Level route (opens first): a levelling plan like an online guide. It looks ahead from your level and lists the zones in order with the levels to spend there (for example Arathi Highlands, levels 36 to 38, about 30 quests, about 3 hours), the trip between stops, and the next stop. It is built from the quests you can still do (quests in your log count), picks the zone with the best XP per minute, plays it out until it dries up, then picks the next. XP and time are estimates.
- FIXED Ledger > Bags did not list what is in your reagent bag. It now reads the reagent bag slot too (and bank bag numbers start after it).
- Ledger price scan: a progress bar along the bottom of the Ledger panel while it runs (it fills to full and says Scan finished for a moment), and a tone when the scan has saved. The tone can be turned off in Settings (Ledger: Play a sound when a price scan finishes).
- NEW Tweaks page (`/et tweaks`, under GAME in the window): the game's hidden settings in plain words. View distance and horizon, camera zoom past the normal limit, zoom and turn speed, weather, ground clutter and spell effects, nameplate distance and options, retail-style action targeting and interact targeting, cast on key press, auto loot and loot at the mouse, quest tracking, minimap rotation, always sharpen, frame limit. Only settings this client has are shown. One-click Wide view, Game defaults, and Put back my originals (the first value of each setting is kept). Your choices are put back on login because the game forgets a few.
- Meter is easier to read: darker bars so white names stay clear, bars no longer draw over the text, header buttons fit, and the window is only as tall as its rows.
- NEW Meter (`/et meter`): a damage and healing meter built on the game's own damage meter data (this client blocks addons from the combat log). Pick damage, DPS, healing, HPS, damage taken, avoidable damage, absorbs, interrupts, dispels or deaths, and the current fight, the whole session or an earlier fight. Click a name to see that player's spells (total, share, per second, casts) and click a spell for its detail. Hit size, crit and min/max are not given to addons on this client, so they are not shown. Casts are counted by Evertally for your own spells. `/etprobe` is the test tool that found this out.
- FIXED the combat and dungeon-group Lua errors (ActionButton SetCooldown, GameTooltip_UnitColor, secret values). Cause, found in the game's taint log: pressing Shift or Ctrl while the mouse was over any game frame made the Ledger tooltip code run that frame's OnEnter handler, which is protected game code, and running it from an addon tainted the action bars and unit frames. It now only refreshes the game's item tooltips (never in combat) and runs OnEnter only for Evertally's own frames.
- Party Sync: if the party channel gets no answer in 3 seconds it now whispers each missing player directly (addon whispers are invisible), the other side answers the same way, and the window shows a link check line (what the game said to each send and how many answers arrived) so a failed sync says why. Both of you need this version.
- Talk: quests you can hand in now show the turn-in question mark in the quest list even when the quest window does not say they are complete (it asks your quest log, by id or title), instead of the plain log book icon.
- Ledger > Listings now totals your auctions: the possible gold if everything sells (and about what is left after the auction cut), and what has already sold and is waiting in your mail.
- Fishing macro no longer sits greyed out without a pole: its icon is Fishing (the spell) while a pole is on and your pole's own icon while it is off. An existing Fishing macro keeps itself in step with your pole (out of combat).
- Ledger now tells sold, expired and cancelled auctions apart from your mail: cancelled mail is counted on its own and no longer counts as "unsold" (so it cannot make an item look "slow for you"). Two stacks of one item expiring together are both counted now.
- Debug is now a Diagnostics page in the hub (rail > ADDON > Diagnostics; /et debug opens it). Capture card: Save for Claude, Taint log and Chat debug checkboxes. Safe mode card: one tickbox per feature with a description on hover, Turn all off, Restore all, and a Reload now button that appears when a change needs it. Reports card: one button per check, result in a selectable box below. The old window is gone.
- Debug: new "Save for Claude (reloads)" button (also /et savediag). It runs every report, stores the result in the saved data and reloads the UI so it reaches disk, where it can be read without copy and paste. The Errors report now also lists every Lua error from any addon this session, counted, not only ones that name Evertally.
- Debug: new "Taint scan" report names which addon wrote into the game's own tables or globals (issecurevariable), and it runs by itself the moment the game's "secret values ... untainted execution" error fires, adding the result to the Errors report. Error list now keeps 200 lines.
- Talk: reading a quest no longer closes a reward's tooltip (and Shift gear comparison) when the text moves to the next page. Reward icons stay up between pages, and auto-advance waits while your mouse is on a reward.
- Ledger: new Deals tab with four views: Vendor beats AH (buy from the auction house and sell to a vendor, or vendor what you hold when a vendor pays more than listing would net), Deals to buy (listed far below the item's OWN usual price), Selling high (priced well above its own usual price, with what you hold), and Moved (biggest changes since the scan before).
- Ledger learns from every scan: each item keeps a usual price and a usual swing, updated on every scan and damped against one-off spikes, so cheap and expensive mean cheap or expensive for that item. Existing price history seeds the first stats, nothing already scanned is wasted. The Learned page and the Deals footer say how the last scan compared with the one before (dearer, cheaper, new, no longer listed).
- Vendor sell prices are learned once per item (the game is asked a few at a time while the Deals page is open) and kept.
- Find (Waymarks): new "Items and patterns" search. Type the name of a pattern, recipe or any item and see which vendors sell it, nearest first, with zone and coordinates; click a result for a waypoint and the map, right-click to save it as a note. The item list is read in slices the first time, so the game never stalls.
- Talk: quest reward icons now glow by rarity (rim and halo in grey/white/green/blue/purple/orange), so you can tell the good gear at a glance.
- Quest Compass: a hand-in more than a few minutes away is no longer sent first when other quests you are still doing are handed in at the same place; it waits so you make one trip instead of two (hand-ins close by still come first). /et debug lists each hand-in with how many other quests hand in near it.
- Fishing: Shift+Space jumps while Space is the fishing key, and the fishing key can be changed (Space, middle mouse, mouse side buttons, F, G or X) in the Fishing settings.
- New: a key / controller binding for Wayfarer mode (Esc > Options > Keybindings > AddOns > Evertally), so it can be switched with a button on a TV or tablet without the mouse. /et pad in a macro still works too.
- Touch: the Wayfarer page uses larger rows, buttons, checkboxes and arrows, and a "Evertally windows" slider makes the whole Evertally window bigger (it comes on with Wayfarer mode and goes back when you return to camp). Sliders everywhere in Evertally (Settings too) have a thicker handle and a larger area to grab with a finger.
- Hub: the window is a little taller so the left rail fits every page (Settings had run off the bottom since the Wayfarer page was added).
- New: Wayfarer page in the hub (left rail, ON THE ROAD) and a "Wayfarer mode" item in the minimap button's right-click menu. Formerly "iPad mode": the switch is now Take to the road / Return to camp, and /et road or /et wayfarer work as well as /et pad. The page is laid out in cards (The game, On-screen trackers, Edit Mode layouts, Tools). Checkboxes everywhere in Evertally are now a framed box with a tick that shows only when the option is on. One switch turns the game's "Enable Gamepad UI (Beta)" option on, sets the game's UI scale and enlarges the gamepad action bar; switching it off puts back what it changed. /et pad now flips this whole mode (it used to flip only controller mode); /et pad probe lists every gamepad setting the game has, with its value; /et pad find names the setting behind whatever Options checkbox you hover. Out of combat only, behind /et safe padscale. While on it also shrinks the Quest Compass (so it takes less room) and hides the XP / Gold bar; both are options on the page, with sliders for the Compass size and rows (they apply as you move them) and a Reset sliders button. You can also pick an Edit Mode layout for iPad mode on the page; your previous layout comes back when it is turned off and another one to return to when it is turned off (/et pad layouts lists them). Switching the game's gamepad option reloads the interface, so the rest (UI scale, bar, Compass, tracker bar, Edit Mode layout) is applied right after that reload. Turning the mode off switches controller mode off (if it was on before you started, it still goes off) and puts back UI scale, bar size, Compass size and rows, and the tracker display.
- New: /et padscale 1.3 changes the size of the gamepad action bar (0.5 to 2.5); /et padscale reset puts it back; /et padscale alone shows it. Only the bar's scale is touched, only out of combat, saved and reapplied at login. Safe switch: /et safe padscale.
- New: /et pad flips the game's gamepad mode on or off (put it in a macro for a button); /et pad probe lists the gamepad settings your client has.
- Audit: the Zone Guide no longer opens the world map on its own by default (it can leave the game's map tainted; turn it back on in the Zone Guide settings). New safe switch /et safe tracker covers hiding Blizzard's quest tracker. Evertally no longer writes marker fields onto Blizzard frames (it keeps its own record instead).
- Taint: Quest Compass waypoints no longer open the world map. Opening the map from addon code can leave the game's map and pin-sharing tainted ("Evertally has been blocked from an action only available to the Blizzard UI" when you pin and share a map point). The Zone Guide's own "open the map" now also honours /et safe map.
- Tooltips: holding Shift on an item in Evertally's own tooltips (quest rewards in Talk, the Ledger, fishing gear) shows the comparison with what you are wearing again.
- Taint: the hooks on the game's item tooltips (price lines, Shift stack value) start switched off, once, to confirm they cause the player/NPC tooltip error. Turn them back on with /et safe tooltip, then /reload.
- Taint: the hooks Evertally puts on the game's own tooltip (item price lines, Shift stack value) are now all behind the "tooltip" safe switch (/et safe tooltip), so they can be turned off together to check whether they cause the "UnitPlayerControlled ... secret values" tooltip error.
- Taint: every Evertally tooltip now uses its own tooltip frame instead of the game's shared one. Touching the shared tooltip left it tainted, which made the game's player/NPC tooltips fail with "UnitPlayerControlled ... secret values" errors. Item price lines on the game's own item tooltips are unchanged.
- Taint: the AFK check (Pace, Purse) and the movement-speed checks (Fishing prompt, Travel) no longer compare values the game hides; they were being blocked about once a second.
- Debug window: fixed a Lua error ("attempt to index local 's' (a secret string value)") when opening a report while the game had hidden one of the names in it; those lines now show "(hidden by the game)".
- Quest Compass: setting a waypoint from a row (left-click on a pick-up, or right-click > Set map waypoint) now also opens the world map on that spot, like the Zone Guide does. It still skips this in combat or if you turned off opening the map.
- Zone Guide: zones are now ranked by estimated XP per hour. Only quests at a good level for you count (up to 4 below to 1 above in full, 2-3 above at 60%; 4+ above is left out as too hard), quests already in your log count, quests from the same giver go faster, and the trip from where you stand is subtracted. Capital cities never rank. The advice lines now say how many quests fit, what is too hard, how far it is, and roughly how much XP/hr.
- Quest Compass: the "go to ..." suggestion now follows the Zone Guide's pick instead of its own count, and only moves you when the other zone is clearly richer. The Quest Compass report lists the top three Zone Guide zones with their numbers.
- Quest Compass: quests whose targets are well above you rank much lower and are hidden sooner (targets 3 levels above cost 40% of the value, 4 levels 70%, 5 levels 85%; anything under 30% of its value is hidden as too hard). Being right next to the quest no longer makes up for fighting level 38 mobs at level 34.
- Quest Compass: where to go for more quests is now a clear line in the normal-size font ("For more quests, go to Undercity (24 ready, 5 min)", or "Out of quests here. Go to ..." when the zone is dry) instead of a small "Try ..." footnote.
- Quest Compass: row tooltips are short by default (name, level and XP, who, how far) and show the detail (what it needs, how to do it, rank, the numbers) while you hold Shift. The quest item button lights up on hover and shows the item's own tooltip.
- Quest Compass: the quest item button now sits above the rows, so clicking it uses the item instead of opening the quest log, and it fires once per click.
- Pace: the time-to-level number now uses this level's pace by default instead of the whole-session average, which idle time and travel dragged far too low (20 hours when it was a few). Existing installs switch over once; you can still pick another in the Pace settings.
- Quest Compass: items the quest database lists under a different number than the game uses (like the Fresh Carcass) are now found in your bags by name, so "you have 0" no longer shows when you carry it, the quest is not ranked down for a missing item, and its use button appears.
- Quest Compass: item buttons now also work for quest items you picked up or looted (not only ones the quest handed you), by matching the usable items in your bags to the quest's required items in the quest database. The Quest Compass report lists usable quest items in your bags.
- Quest Compass: a dungeon run now names the actual dungeon (found from where the quests' targets spawn, not the open-world zone the quests are filed under), and its tooltip says where the entrance is and how far, or says plainly when the quest database has no door location.
- Quest Compass route: stops are now grouped by zone (finish everything in one zone before moving to the next) instead of hopping between continents, group dungeon runs go last and show the dungeon name instead of "From your bags / anywhere", stops outside your current zone name their zone, and a quest on another continent now costs about 20 minutes of travel instead of a flat 12.
- New "/et safe" switches (settings, tooltip, itembtn, map, bindings, party, all, none) turn off, after /reload, the features that reach into the game's own systems, so the cause of the action-bar taint can be found by elimination.
- Taint log fixes: the NPC sheet no longer does arithmetic on text height the game marked secret; the world map overlays (Quest Compass areas, Waymarks pins) now do nothing in combat and redraw as combat ends, so the game can build its own map pins undisturbed.
- New: Party Sync (the "Party" button on the Quest Compass, or /et party). Party members who also run Evertally swap quest lists over the hidden addon channel, and a window shows the quests they have that you do not, and the quests you have that they do not. Only quest numbers are sent.
- Quest Compass: when party members are on the same quest, its row shows "party 2/3" and the tooltip names who is on it and who is not (quests in your own log only).
- Quest Compass: a quest that has a usable item (a "Use:" item the quest gave you) now gets a button next to its row. Click it to use the item, like the game's own tracker. The panel cannot be dragged or resized in combat, because the item buttons are protected.
- Fishing: a gear swap now stops the moment combat starts (before, it kept equipping and the game logged action-bar taint from Evertally). Equips are also refused in combat.
- Debug: new "Taint trail" report lists the moments Evertally changed gear, macros, keys or settings, with times that match Logs\taint.log.
- Debug: new "Taint log" button. It turns on the game's taint log (the same as /console taintLog 2), stays on at every login until you switch it off, and shows ON or off.
- Quest compass: quests that need a found item (such as the Undercity library books) are no longer suggested until you hold that item, and the pickup tooltip says how many are hidden. Quests whose items creatures drop or vendors sell are unchanged.
- Debug "Group Finder" report now also dumps categories and activities, your quest log against the game's quest groups, every field of the listings the game holds, your own listing and applicants, and Group Finder event counts. Read-only.
- Debug: new "Group Finder" report. It lists which Group Finder functions this client gives addons and shows a sample listing, so we can see what a finder add-on can build on. Read-only.
- Quest rewards: the reward you pick now has a bright gold frame and a soft glow, and the other choices fade a little, so the choice is easy to see.
- NPC card stays off other open windows: it sits to the right of the vendor or talk window, or on the left, below or above when the right side is covered (for example by the profession window).
- NPC sheet no longer compares text the game marked secret (the game logged that as taint from Evertally).
- Realm names are no longer used or shown anywhere. Price books, ledger data, recipes and saved characters are kept per faction; older saves under a realm name are folded in automatically on first load.
- Item tooltip: other characters on a realm of the same kind (PvP, PvE, RP) are listed by name only; the realm name shows only for a different kind.
- Scan accuracy (found from the Debug log): the game's list held 364,966 rows but the scan began reading at about 36,000 because the list was still filling in (7,000+ update events). The scan now waits until the list stops growing for 3 seconds, and keeps reading if it grows during the read. The live check also compares quantity and logs mismatches from older scans. A scan that still ended while the list grew is flagged "may be incomplete".
- Price books: a character whose game returns an empty realm name (seen on the Bank character) filed scans under "-Horde", splitting the history. The realm now skips empty names, remembers the last real one, and any stray book is merged into the real realm book (newer scan leads, history joined, scan counts added). t80.
- Ledger Learned page names the price book (realm and faction) it is showing.
- Taint fix: windows no longer go into the game's UISpecialFrames list (the taint log named EvertallyTalkFrame there, which tainted the game's close-windows code). Escape now closes them through ns.EscClose, which listens only while the window is shown.
- Gold per hour now includes auction house profit (sales paid out minus what you bought; sale money from the mailbox is recognised by its invoice). Option "Count auction house profit" in Purse settings; new "Auction profit" row. Minimap tooltip tidied into label/value rows.
- Scan button shows "Receiving 120,000" while the game fills its list (was "Waiting..."), and reading uses a per-frame time budget (about 8 ms) so it runs faster on a fast PC. Same rows, same results (t77).
- Accuracy check restarts with every scan and allows 2 copper on very cheap items. Verified from a real log: the fixed scan read 361,985 rows (6,781 items) instead of about 36,000.
- Ledger bottom line and Bags subtitle shortened to fit (last scan only).
- Tooltip is now plain "Label: value" rows: Auction, Vendor, Last scan, For sale (and You have). Hold Shift for Listings, Typical, Trend, 7 days, Source, Stack of N and Pays more. Sections set to "Hold Ctrl" also show with Shift.
- Item tooltip redesign for trust: the Auction line shows the price with a colour-coded freshness (green under 1 h, yellow under 12 h, orange under 2 days, red older) and "live" when you read it in the game's own auction tab; under it how many are for sale in how many listings, the typical price when the cheapest is well below it, and a warning when there is only one listing or the cheapest is far below the rest. Hold Ctrl for the 7-day range, where the price came from, and the accuracy check.
- Accuracy check: whenever you open an item in the game's Buy or Sell tab within 20 minutes of a scan, Evertally compares the live price with what the scan saved and keeps the score ("Checked against live listings: 11 of 12 matched the scan (within 5%)"), shown on the Ledger status line, the tooltip (Ctrl) and the Debug Ledger report, with any mismatches listed.
- Ledger prices are now honest about their age. A price the newest scan did not list shows "last seen 47 h ago" with "not listed in the scan from 13 min ago", instead of looking current; the Bags page marks such rows "old".
- Live prices: when you open an item in the game's own Buy or Sell tab, Evertally keeps what the game shows as that item's fresh price (or "none for sale, checked just now"). It only reads what the game sends and never sends a search of its own.
- The Scan button counts down to the next allowed scan (one per 15 minutes for the whole account, whichever character scanned), and the Ledger says which character made the last scan.
- Quest Compass no longer says "Learn the flight path" for a path you already have: the flight map names zones in short form ("Hammerfall, Arathi"), which the check did not match to "Arathi Highlands".
- World map: the game already draws where to kill things, so Evertally's circles now only mark what the game's map leaves out (quest givers "!", things to use or open, objects to find such as carcasses, vendors). A small switch at the bottom right of the map brings the kill and farm areas back.
- World map circles are one calm blue; the quest name in their tooltip uses the game's difficulty colour (grey, green, yellow, orange, red); mouse over a circle or a quest on the Compass list and that quest glows brighter with its name while the rest fade back. No more rainbow colours or numbers.
- World map: only the circles of the best 3 quests you are working on are drawn now (the "!" marks of quests you have not taken always show). Hovering a quest on the Compass list shows just that one; a small switch at the bottom left of the map shows every quest again.
- Quest Compass no longer offers a chain quest (e.g. Drum Fel's Call to Arms) before the quest ahead of it is handed in, even when the data has no prerequisite recorded: the order is now also worked out from the "next in chain" links.
- Talk: the pause before Accept / Complete is now a very short 0.15 s by default (it was 1.5 s), mashing Space only pushes it back a fraction of a second, and the text reveals twice as fast; a vendor who also repairs shows the repair hammer on its shop option.
- Talk: the reward line now has a "Rewards:" header, and XP is the amount in the game text style (no violet pill).
- Quest Compass ranking overhaul: quests are scored by whether you can actually finish them. A new difficulty rating combines the level gap (steep: +4 levels is less than half as attractive, +6 nearly hopeless) with the NPCs you must kill or loot (elite targets, or targets well above you, count heavily). Time now scales with the number of kills left and adds a cost for deaths. Quests that are too hard for you right now are left out of the list ("N too hard for now") and come back as you level. Tooltips explain why a quest is harder than it looks.
- Map circles are tighter: a single named target (like the one NPC that drops a quest item) is a small circle labelled with its name instead of a big merged area, and it is no longer merged with other spots.
- Crafting tooltip: an item whose result is not sold at the auction house (enchanting rods, for example) now shows what its materials cost instead of "materials cost unknown"; the profit part says there is no auction price to compare.
- Map circles: a quest you have not taken yet now shows only where to pick it up (the game's own yellow "!" at the quest giver, hoverable, no circle) instead of its kill and farm spots; the spots appear once you accept it.
- Quest Compass map circles: filled disc plus outline, a click-to-hide legend, hover a Compass row to show only that quest, hover a circle for the quest's details, click to open it in the quest log.
- All pop-up menus rebuilt: icons on every row, gold hover bar, dim hints, dividers before dangerous actions. Right-clicking a map circle opens a small menu (open in quest log, details, waypoint, hide). The legend box on the map is gone.
- Talk: conversation options now show a picture instead of a white dot: the game's own conversation icons (vendor bag, inn binder, trainer, flight, bank, speech bubble), taken from the option itself.
- Map circles follow the quest's progress: item sources (shops, drop spots) vanish once you hold the item, and a quest that is ready to hand in shows only a green TURN IN circle at the quest giver. The player arrow is raised above the circles.
- Ledger scan: the full-list request now waits up to 2.5 minutes (button shows the wait) and also checks the list directly, before falling back to page-by-page. The scan works out from the data itself whether the game's buyout is per item or per stack, and "typical price" is now the middle of the cheapest 15% instead of an average. The Debug report says how the list arrived and whether another addon asked for it first.
- Map circles restyled to look like Blizzard's quest areas: soft translucent fill with a crisp edge, touching circles of one quest merged into a single area, and the player arrow stays visible on top.
- Fixed circles on the left side of the map being hidden behind the map's own art; the Flame-type "use it here" spot is now a brighter circle labelled USE HERE, and repeated Farm labels are shown once.
- Quest Compass: a quest that needs an item you do not carry (such as a lure) is charged the time to get it, ranked lower, and says so in its tooltip. New right-click item "Highlight area on map" opens the world map with soft gold circles over where the quest's kills, items and objects are (from the quest database; read-only).
- Quest Compass: the row tooltip and Quest details now have a "How to do it" section: the item you must bring or use, where it drops or is sold, and hidden steps such as using it at a named spot (from the quest database). The unexplained "Heat" bar is replaced by "Your list: #N of M (X% as fast as #1)".
- Ledger: new Listings page shows your own auctions, whether anyone undercut you at your last scan, and time left. Read-only; refreshing asks the game for your list once per click.
- Selling speed is now judged from the evidence: supply falling while the price rises counts as buying, one big drop is a one-time burst, and a price far above its usual level is flagged as a spike. Profit for a craft is figured at the usual price when the current price is an unsupported spike. Your own sold and expired auctions count first.
- Listings: select a listing and press Cancel selected to cancel that one auction after a confirmation pop-up (one click, one cancel; never automatic, never in bulk).
- Ledger tabs now carry icons with a gold underline on the open one, and the scan button is an icon at the top right (progress text appears beside it while it runs).
- Item tooltips lead with the Auction and Vendor prices, then how it sells. The "Hold Shift" and "Hold Ctrl for more" hint lines are gone; Shift and Ctrl still reveal the same extra detail.
- Scan reminder: opening the auction house shows a small card when your last scan is older than a setting (3 hours by default, 0 turns it off). It only reminds; scans still start from your click.
- Quest Compass: stops on the same map are now ordered nearest-next, so it no longer sends you to a far hand-in and then back to a spot beside where you started.
- Quest Compass: quests above your level are now ranked lower the further above you they are (a level 37 quest at level 32 no longer looks like free XP), and the tooltip says so.
- Fixed the Professions page failing to open (wrong argument order in a text helper).

## 0.29.0
- New Gathering page (Journal): a card each for Mining, Herbalism and Skinning with the last items you gathered (amount and place) and what you have found most of, with the zone it came from most.
- New Professions page (Journal): per profession, the recipes that pay best after materials and the auction cut, using prices from your own scans; a list of what you craft with quantities; and this week's crafted count, estimated profit and recorded sales. A Professions module adds skill rows (First Aid, Cooking and the rest) for the tracker windows.
- Quest Compass is now a route. The tracker leads with a "Next:" line, then numbered stops; hand-ins, pick-ups and objectives at the same place are grouped. Work rows name the actual task ("Kill 6 Boulderfist Ogre (2/8)").
- Saved data is checked on load: a damaged or hand-edited saved-variables file is repaired instead of breaking the addon.
- Wording and documentation cleanup for public release (README, LICENSE, packaging file).

## 0.28.0
- Pace: XP this session, XP this level, time on this level, and a live estimate to level on hover (session, rolling or level pace).
- Purse: vendor sales earned, repairs, mail income and auction income, tracked separately.
- Compact bar redesigned (resizable, hover panel with detail rows, quick session resets for XP, gold or both, plus Undo). The minimap tooltip is shorter and its menu carries the same resets.
- Fishing: the Fishing Hole tracker is a tackle box, closes when you take your pole off, and puts your normal gear back (setting). The "Fishing time?" prompt has a distance setting in yards and goes away when you walk off.
- Settings: visible scrollbar; module cards no longer overlap their text.

## 0.24.0 - 0.27.0
- Fishing module (pole swap, catch tracker), session tallies and a statistics page, Ledger bag and auction views, and Quest Compass ranking improvements.

## 0.3.1
Zone browser: new "Class & professions" filter. Lists your own class quests plus profession quests (Cooking, First Aid, Fishing, etc.) with the same Available / Coming up / Done sections. Profession entries show as locked until the quest data says you meet the skill requirement.

## 0.4.0 - Completionist rewards
- Zone tiers: Bronze 25%, Silver 50%, Gold 75%, Platinum 100% (zone needs 3+ quests). Zone rows tint by tier; Platinum zones get [P].
- Turning in a quest that crosses a tier shows a banner, plays a sound and prints to chat. Existing progress at first load is recorded silently, so no spam.
- Zone header shows "N to go" and how many more quests reach the next tier. Trophy line (top right) totals tiers and overall % across regular zones.
- New filter "Closest to 100%": zones 50%+ done, fewest quests remaining first.
- Right-click a quest to skip it (bugged, unobtainable, wrong-faction leftovers). Skipped quests leave the total so 100% is reachable; right-click again to restore.

## 0.5.0 - Where to quest
- Zone browser rebuilt: tabs (Best for me, Nearly done, In progress, All zones, Dungeons, Class & Prof.) replace the filter button. Opens on "Best for me" with the top zone selected; a "<- you are here" tag marks your current zone.
- Detail pane answers "where do I go": a one-line "Start at <NPC> (x, y) - N quests", plus a "Start here - quest hubs" list of the NPCs with the most of your open quests. Click a hub for a map waypoint.
- Quests far above your level (needs level 4+ higher, or quest 7+ levels above you) are hidden and summarised as "N more unlock at higher levels". Toggle with the button above the list, or in Settings > Modules > Zones. "Coming up soon" starts collapsed.
- Best list is capped at 10 and drops zones far behind the top pick.
- Minimap button: click for the zone browser, right-click for a menu, drag to move. Tooltip names your current best zone. Hide/show in Settings > General.

## 0.6.0 - Getting there
- "How to get there" button on every zone in the browser: directions from where you are to the zone's first quest hub.
- Flight paths are learned from the flight map: open it at any flight master and Evertally records which paths you have and which are directly reachable from that master. Directions use only that (no invented routes or times).
- Flight master locations come from QuestieDB (one per zone chosen nearest the first hub). Flight nodes are matched to zones by the zone name in the node's label.
- Walking estimates use straight-line distance, the zone's world size from the client (rough default if unavailable), and your current run speed (7 yd/s default).
- `/et taxi` prints what the client's flight map API returns and what Evertally has remembered. Run it once while talking to a flight master and include the output in a bug report if directions look wrong.

## 0.6.1 - Stricter "is this quest mine?"
- Quests are now checked against more of QuestieDB's gates when the data has them: class and race, profession skill (hidden if you don't have the profession, locked with "needs Alchemy 200 (you have 150)" if your skill is too low), required spell, profession specialization, max level, quests that expire when another is done, parent quests, reputation min/max, and event-only quests (hidden).
- Skills are read from the client's profession list. The Class & Prof. tab only lists professions you have.
- Tooltips list each quest's requirements. `/et why <part of quest name>` prints the verdict and every gate found for matching quests; use it when a quest shows up that shouldn't.
- Learning a spell, gaining a skill or changing reputation refreshes the lists.

## 0.7.0 - Full route from wherever you are
- "How to get there" now plans from your current position: walking, the flight paths Evertally has learned from your flight maps, the Horde zeppelins (Orgrimmar - Undercity - Grom'gol) and the Ratchet - Booty Bay boat (verified against Method's Forever travel routes page, Oct 2026). It picks the lowest estimated time and lists numbered steps with a total.
- "Start navigation" sets a waypoint for each walking leg and moves on automatically when you arrive (flights and zeppelins advance when you land in the right zone). "Stop navigation" ends it.
- Flight routes only use paths you have opened a flight map for. Open the map at one master on each continent so Evertally learns which of your paths are connected.
- Overland distance between zones uses the client's world-position API when it exists (`/et taxi` prints whether it does). Without it, only same-zone walking and city <-> outside-zone hops can be planned, and you get the older flight-master directions instead.
- Alliance boats and the Deeprun Tram are not modelled yet.

## 0.7.1 - Easy debug button
- A button "Evertally: copy debug info" appears above the flight map whenever it is open (it hides when the map closes). Click it, then press Ctrl+C: a window opens with all the diagnostic text already selected.
- `/et taxi` opens the same window. It reports client build, which map/flight/skill APIs exist, a world-position test at your feet, the flight nodes on screen with types and positions, and everything Evertally has remembered.

## 0.7.2 - Fixes from the first real debug report
- Your position inside cities (e.g. Undercity, map 1458) was not recognised, which stopped route planning. Maps missing from QuestieDB's lookup are now derived from its area -> map table.
- Flight node labels abbreviate zones ("Tirisfal", "Stranglethorn", "Arathi"); they are now matched loosely to the full zone names.
- Only CURRENT and REACHABLE flight nodes count as yours. DISTANT nodes (and the dummy "Generic, World target") are ignored, because they can simply be paths you have not found. Paths remembered by 0.7.1 are rebuilt from the recorded connections.
- Reputation checks also try C_Reputation.GetFactionDataByID (GetFactionInfoByID doesn't exist in this client). The debug report lists which exists.

## 0.7.3 - Thunder Bluff and other maps QuestieDB doesn't list
- Zone detection falls back to the map's own name and its parent maps when QuestieDB's tables don't have a map (Thunder Bluff was one), and learns the answer. Waypoints and walking distances use the same lookup.
- Confirmed from the Kalimdor debug report: nodes listed as DISTANT are paths you have not discovered (e.g. Shadowprey Village); only CURRENT and REACHABLE count as yours.

## 0.8.0 - Real walking directions
- Walking legs now read like directions: "Head south-west from your position in Thunder Bluff to Gurda Wildmane in Desolace: about 2,000 yards, 6 min", plus "Route crosses: Mulgore > Desolace" computed from the client's own map data (when `C_Map.GetMapPosFromWorldPos` works; `/et taxi` checks it).
- Your own travel notes: `/et note Thunder Bluff > Desolace : go south-west to the cave entrance...`. Notes show under any walking leg or route between those zones. `/et notes` lists them, `/et note del 2` removes one. A first note for Thunder Bluff > Desolace is added from the directions you described.
- Landmarks like cave entrances are not in any data source was found, which is why notes exist: you (or anyone you share the text with) supply them once and Evertally shows them whenever the route passes through.

## 0.8.1 - Flight master fix
- Fixed: flight masters were read from the wrong QuestieDB flag (8192 is the *stable* master in Era/Forever data; flight master is 8). Routes could send you to a stable master such as Bulrug instead of the real flight master (Tal). The list is now 61 real flight masters instead of 47 stable masters.
- Routes pick the flight master nearest to you (or to your destination in other zones), and skip the walking step when you are already standing at one.
- The unverified "Thunder Bluff > Desolace" note seeded in 0.8.0 is removed. Your own `/et note` entries are kept.

## 0.8.2
- Debug report builds the zone index first, so the Position line no longer shows zone=nil.
- Flight-map entries marked "zz" (retired nodes such as zzOLDPowderfuse Port) are never stored as paths.

## 0.8.3
- Clicking a waypoint button (quest, hub, route step) now opens the world map on that spot. The quest browser hides while the map is open and returns when you close it. Navigation only opens the map for the first step. Turn it off in Settings > Zones ("Open the world map when I set a waypoint").

## 0.8.4
- Clicking a quest that is in your log opens the game's quest log on that quest (the waypoint is still set). If the quest log can't be opened, it falls back to the map waypoint. The browser steps aside and returns when the log or map closes.

## 0.9.0 - Visual overhaul
- New original art in `Art/` (drawn by `tools/gen_art.py`; nothing copied from the game or the web): textured dark panel with gold trim and corner ornaments, divider, banner glow, glossy progress bar with 25/50/75% ticks, level badges, and an icon sheet (Bronze/Silver/Gold/Platinum medals, quest "!", log scroll, flight wing, boat, zeppelin, boots, crown, skull, check, lock, star, compass, pin).
- Zone list: level chip per zone (gold = fits your level, red = too high, grey = outgrown), crown on the top pick, medal next to zones that reached a tier, pin where you are.
- Zone header: tier-coloured banner and medal; the bar fills in the tier colour.
- Quest rows get state icons; route steps get flight/walk/zeppelin/boat icons; the trophy line shows the four medals.
- Celebration toast now has a big medal, a tinted glow that pulses, and a fade-in.
- Minimap button uses the compass icon. Buttons got a gloss line and a gold underline when active/hovered.
- `/et art` opens a check window with every texture. If something shows as a plain square, the Art folder did not load.

## 0.9.1 - Tracker window styling, icon polish
- The tracker windows get the same look: ornate gold frame with corner pieces (follows each window's opacity), title with compass icon and a divider, group headers with a rule, alternating row stripes, a glossy rounded XP bar, and a dotted resize grip.
- Row icons (XP and level rows = star, time rows = clock, kill rows = skull, gold rows = coin). Turn off under Settings > Appearance > Row icons.
- Appearance > Border has a new "Ornate" choice (the new default); "Evertally" is a new bar texture (also the new default). Both are applied once on upgrade; switch back to Thin / Flat any time.
- Redrew the skull (angular, less bubbly) and zeppelin (long hull, fins, gondola); added coin, clock and grip art.

## 0.9.2 - Quest Compass
- The zone browser is now the **Quest Compass** (`/et quest`, `/et compass` or `/et zones`, minimap button, window menu).
- More breathing room: the zone header sits inside a taller banner with the buttons centred on it, the "x of y done" and "Start at" lines have gaps, the progress bar and quest list start lower, wider outer padding, taller zone rows and tabs. The window is a little larger (920x700).
- Tracker row and title icons are bigger (text size + 4).

## 0.9.3 - Tooltips everywhere
- Hover tooltips with a short delay (default 0.35 s; Settings > General > Tooltip delay, 0 = instant, or turn them off with Tooltip detail = Off).
- Quest Compass: progress bar (quests done plus what each medal needs), medal counts, tabs, Sort / Later quests / How to get there / Close buttons, zone rows (levels, progress, ready count, tier), hub rows, section headers, quest rows (existing details, now delayed).
- Tracker: Collapse, Window menu, Reset, Pause, the resize grip, and the whole-window summary tooltip all use the same delay.

## 0.10.0 - Talk (dialogue box)

A new module that replaces Blizzard's quest and gossip windows with a dialogue box at the bottom of the screen,
in the spirit of Immersion (own implementation, own art):

* The NPC's name and 3D portrait on the left, the text a few words at a time, one short page per click.
* **Space** (or click) continues, accepts a quest, continues a hand-in, completes the quest. **Esc** says goodbye / declines.
  **Backspace** or right-click goes back a page.
* Gossip and quest lists are numbered: press **1-9** to choose. Space picks a quest you can hand in, otherwise the first new quest.
  It never picks an ordinary gossip option (vendors, flight masters, inns) for you.
* Quests with several rewards are never completed for you: click the reward you want, then press Space.
* In combat the default Blizzard window is left alone (option to change).
* Settings: Modules > Talk (Space on/off, reveal speed, text size, portrait, hide Blizzard windows, combat).
* `/et talk` reports which quest/gossip calls this client really has and which events have fired. `/et talk demo` previews the box.

Not verified in the Forever client yet (only simulated): hiding QuestFrame/GossipFrame, the 3D portrait, keyboard capture.
`/et talk` shows what is missing if anything does not work.

## 0.11.0 - Waymarks (your own map pins + Find)

* **Notes on the world map and minimap.** Stand on a spot and press *Add note here* (or `/et pin silk cloth`), or open the world map, use its **Waymarks** button and click the spot. Each note has a name, optional details and a type (farming spot, good XP, rare, gathering, trainer/vendor, other).
* **Two layers, shown together:** *Shared* (every character) and *This character*. Move or copy a note between them from its right-click menu.
* **Find:** trainers (every profession with its rank, e.g. "Artisan Enchanter", highest rank first), class trainers (yours first), flight masters, innkeepers, bankers, auctioneers, stable masters, repair vendors and all vendors, with a search box. Left-click for a waypoint and the map; right-click to save the spot as a note. Built from QuestieDB at runtime, nothing bundled.
* **Copy / paste:** export your notes as one line of text to share, or import one.
* `/et pin` opens your notes, `/et pin find` opens Find, `/et pin probe` reports what this client supports (map canvas, your position, map size for the minimap, NPC counts).

Simulated only so far: drawing on Forever's world map and minimap. Run `/et pin probe` in game if pins do not show.

## 0.11.1 - Waymarks: nicer Find, nearest first, Alt+click

* **Alt+click the world map** to add a note right where the cursor is (a plain click or a drag still just moves the map).
* **Nearest first.** Find and My notes now sort by straight-line distance from you, with the distance shown on every row. A Sort button cycles Nearest / Best rank / By zone (notes: Nearest / By map / A to Z). Spots on another continent sort last.
* **Redesigned windows:** larger two-line rows with a rank icon (bronze to platinum), rank colored by tier, the zone and coordinates on the right, rank chips for professions (All / Master / Artisan / Expert / Journeyman / Apprentice), a proper category list that fits without scrolling, and a search box with a hint.

## 0.11.2 - Waymarks: premade types and your own map icon

* **Premade types** in the note dialog (Farming spot, Good XP, Rare, Herbs/ore, Quest hub, Dungeon, Danger, Trainer, Vendor, Flight path, Boat/zeppelin, Inn, Other). Picking one fills in the name and a matching icon.
* **Pick any map icon** from a grid (all 22 Evertally icons) for each note; it is what shows on the world map, minimap and lists. Icons travel with Copy / paste (older strings still import).

## 0.12.0 - Debug panel

* `/et debug` opens a debug panel: buttons for Environment, Waymarks, Talk, Quest Compass and Errors, plus **Everything**. The result is shown pre-selected, so Ctrl+C copies it. No more typing probe commands one by one. `/et debug chat` toggles the extra chat messages (also a button in the panel).
* The Errors button lists any Lua errors that mentioned Evertally since login.
* The older `/et pin probe`, `/et talk` and `/et taxi` commands still work.

## 0.12.1

* Dropdown menus (premade types, right-click menus) are now solid and drawn on top of the window they open from, with larger text, so the words are easy to read.

## 0.12.2

* Menus size themselves to their longest line, so long entries (like the Waymarks map menu) no longer spill out of the box.

## 0.13.0 - New settings window

* `/et` now opens a larger window with a left menu: **Overview** (every module on a card with an On/Off switch and quick buttons), **General**, one page per module (Pace, Purse, Quest Compass, Talk, Waymarks), **Tracker windows**, **Look and feel**, **Data and help**.
* **Search box** at the top of the menu: type a word like "gold", "font" or "space" and click a result to jump straight to that setting.
* Every setting has a plain description. Choices are dropdowns (colors shown in their own color) instead of `< >` arrows.
* Module pages are generated from each module's options, so future modules appear on their own.
* Tracker windows: window tabs along the top, name, size and look settings on the left, the row list (scrolls) on the right.

## 0.13.1

* Settings search box shows its "Search settings..." hint; a hint on the Tracker windows page no longer runs off the edge.

## 0.13.2

* Look and feel has a live preview: a sample tracker window that changes as you change fonts, colors, border, row icons and the XP bar.

## 0.14.0 - Auctions module (first step)
- New module **Auctions** (settings > Auctions, `/et ah`). Evertally's own auction-house prices, written from scratch; it does not use TSM or any other addon's data or code.
- This first version only finds out what the Forever auction house offers (which calls exist, which events fire) and shows it in the debug panel's new **Auctions** button. Nothing is scanned or saved yet.
- Best run with the auction house window open.

## 0.15.0 - Auctions: scan and save prices
- A **Scan prices** button appears on the auction house window. One click reads the whole auction list once (the game allows one full scan every 15 minutes) and saves, per item, the cheapest buyout, a typical price (average of the cheapest 15% for sale) and how many are for sale, with the time of the scan.
- Read-only: it never buys, bids, posts or cancels, and never scans by itself.
- `/et ah price <item>` (shift-click an item into the chat line) shows what is saved. The debug panel's Auctions button shows how the last scan went, including sample stacks so the price math can be checked against the auction house.
- Prices are saved per realm and faction on this PC only.

## 0.15.1 - Auctions: progress and a fallback
- The Scan prices button shows its progress ("Reading 40%", or "Reading 2,400 items").
- If the game does not answer the full-list request within 10 seconds (it can be used up by another addon), Evertally reads the list page by page instead, like an empty search. This saves the lowest price and quantity per item; your current auction search results change while it runs.
- The button tooltip explains this.

## 0.23.1 - hub polish
- Ledger fills the hub page (taller list and charts). Pace and Purse pages show live numbers. Clearer on/off button, shorter Ledger description in Settings.

## 0.23.0 - the Evertally hub
- One window for everything, in the game's own window style: a left rail with Home, Quest Compass, Waymarks, Ledger, Talk, Pace, Purse and Settings.
- Home is a live dashboard (XP and gold per hour, top Ledger suggestion, notes, data health). Module pages explain what the module does, show whether it is on, and open its tools. Ledger and Settings live inside the hub. Every page has a "?" button.
- Minimap: left-click opens the hub, right-click is the quick menu, Shift-click is still Quest Compass. `/et` opens the hub (`/et settings` goes to Settings, `/et prices` to Ledger).

## 0.22.2 - smarter vendor tooltip
- Items sold by many vendors now say what kind (e.g. "Trade Goods, sold by 4 vendors, in 2 zones") instead of naming one NPC. A vendor is named only when it is in the zone you are standing in or when only one or two sell it.

## 0.22.1 - UI pieces report
- Debug panel has a "UI pieces" button listing which native frame templates and textures this client has (groundwork for the new hub window).

## 0.22.0 - click-through suggestions, craft cost in tooltips, WoW icons
- Click a suggestion card in Ledger > Overview to jump to that recipe on the Crafting page (highlighted); click a recipe row to ask the game to open it in your profession window. Vendor-flip cards open the item in Market.
- Item tooltips show the crafting cost and rough profit for items your character can craft (option: Ledger > Show crafting cost in tooltips).
- Evertally now uses the game's own icons by file name (professions, coins, quest marks and more) where they exist; nothing is copied or shipped. Settings > General > Icon style switches back to Evertally's own art.

## 0.21.0 - Ledger learns from you
- Scan counter is real now: every scan counts, and history keeps a point every half hour for 2 days, every 6 h for 2 weeks, daily after that.
- Ledger reads auction sale mail (learns the real auction cut), notes what you sell and buy at vendors, learns vendor prices, and reads the recipes your character has learned when you open a profession window. Read-only; nothing is taken, sold or sent.
- New pages beside Market: Overview (suggestions with confidence), Crafting (profit per craft, range, selling speed), Sales, Learned.
- Everything is shown as an estimate with a confidence word. Only professions you have are shown. Disenchant value is not in yet (needs a verified odds table).

## 0.20.0 - Ledger, new minimap menu, vendors
- The auction module is now called **Ledger** (it tracks auction prices and history, and will grow to cover profit and sales).
- **Minimap button**: click opens a menu with the module names (Quest Compass, Waymarks, Ledger), the pace bar toggle, Settings and Hide. Shift-click still opens Quest Compass directly.
- **Vendors**: the Ledger detail view has a **Sold by (N)** button listing the vendors that sell the item (from QuestieDB, your faction only); click one to set a map waypoint. Item tooltips get a **Vendor** line with the first vendor and zone.
- Item names for search now come from QuestieDB first (instant), so searches like "copper ore" work without waiting for the game to load names.
- The Ledger check report (Debug panel) now lists the profession, merchant and vendor-price calls this client has, which decides how crafting profit and vendor prices can be built.

## 0.19.2 - Search finds items the game has not seen yet
- The game only knows the name of items it has already seen, so searches such as "copper" missed most items. Evertally now asks the game's item cache for the missing names in the background (about 20 per second while the price tab or window is open) and saves them, so each name is only fetched once. The list caption shows how many are left and results grow as names load.
- The Auctions check report has an "item name loading" line.

## 0.19.1 - Item icons and names
- Price tab and window: list rows and the detail header show the item icon and the item name in its quality color. The "Selected item" heading is now "Price details".
- The item number moved into a hover tooltip on the item name (with the normal item tooltip, which also shows the Evertally Auction line).
- The Auctions check report prints an "item icons" line so we can verify icons on this client.

## 0.19.0 - Price history window, smoother search
- **Item price history window**: open it anywhere with `/et prices`, from the minimap button's right-click menu (Item price history...), or from Settings > Auctions (Prices). It is the same screen as the auction-house tab, so you can look up any scanned item's price history, trend and supply without opening the auction house. Paste an item link into the search to find that item.
- Search is smooth now: item names are read in the background a few hundred per frame, and the list updates a moment after you stop typing. The caption shows progress while names are still loading.

## 0.18.1 - Compact bar from the minimap
- Right-click the minimap button to **Show compact bar** or **Hide compact bar**.

## 0.18.0 - Compact tracker (Pulse)
- New default: a thin **compact line** with a speed gauge for XP/hr and gold/hr (time to level shown beside XP). The bar fills as you go faster, with a faint tick at your best this session. A **History graph** style shows the last 10 minutes as bars.
- Hover the line (or the minimap button) for the full numbers: XP/hr, rolling rate, time and kills to level, gold farmed/spent/net.
- Settings > General > **Tracker display**: Compact line, Full windows or Minimap only; right-click the line for the same choices. Drag it to move it (unless windows are locked).
- The minimap button stays a clean icon; its tooltip shows the stats when the full windows are hidden.

## 0.17.1 - Evertally tab polish
- The tab now covers the whole auction window, with sections, number cards (cheapest, typical, for sale), titled charts and a search placeholder.
- One Scan prices button, inside the tab (the title-bar button is gone).
- With only one scan saved, the list shows the highest priced items instead of staying empty.

## 0.17.0 - Auctions: the Evertally tab
- A new **Evertally** tab sits next to the auction window's own tabs. It holds a Scan prices button with progress, a search box (item name or number), a list of items with their saved price, and a detail view.
- The detail view shows the cheapest and typical price, number for sale, the 7-day trend, a price history chart with a supply chart under it, and an estimate of how much supply dropped between scans (labelled as an estimate: it includes expired and cancelled auctions, because addons cannot see who buys).
- With no search text, items that already have history are listed first.
- Read-only, like the rest of the Auctions module. Picking one of the window's own tabs closes the Evertally tab.

## 0.16.0 - Auctions: tooltips and price history
- Item tooltips get an **Auction** line with the lowest price from your last scan, the quantity for sale, how old the scan is and (once you have scanned on more than one day) the price change compared with about a week ago. Both parts can be switched off in settings > Auctions.
- Every scan now adds a point to each item's **price history** (kept per realm and faction, one point at most every 6 hours, 60 days by default; the number of days is a setting).
- The debug panel's Auctions button now also reports how the auction window's tabs are built, so the Evertally tab can be added safely.
