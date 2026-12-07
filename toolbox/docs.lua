-- Toolbox: docs.lua
-- The Docs window (/toolbox docs, or the Docs button in settings): getting started, each
-- feature and its main options, tips, and every chat command (listed from the same table the
-- commands are registered from, so it can't go out of date). Built on first open.
--
-- Also the version window (/toolbox version): the version line and the changelog, which
-- tools/build.py bakes into changelog.lua (Toolbox.CHANGELOG) from CHANGELOG.md.
--
-- And notifications (Toolbox.Notify, at the end): the guild message of the day, new mail and
-- other game notices, in one window when there's something new.

local T = Toolbox
local D = {}
Toolbox.Docs = D

local UI = T.UI
local WINDOW_ID = "toolbox_docs"
local GUTTER = 10
local win = nil
local vwin = nil         -- the version window (below)

-- The Docs and version windows share one of the add-on's 8 windows with the Marks window (T.TakeSharedWindow):
-- opening one removes the other.
local wwin = nil         -- the warning window (D.Warn)
local function drop(which)
  local w = nil
  if which == "docs" then w = win elseif which == "warning" then w = wwin else w = vwin end
  if not w then return end
  pcall(function() w:Destroy() end)
  if which == "docs" then win = nil elseif which == "warning" then wwin = nil else vwin = nil end
end
local function take(which) T.TakeSharedWindow(which, function() drop(which) end) end

-- { heading, paragraph, paragraph, ... }. Plain text: markup is never interpreted.
D.SECTIONS = {
  { "Getting started",
    "The menu, the column of gold buttons at the top left, opens any Toolbox window with one click (see "
      .. "Menu). Its Settings button (or Ctrl+;) opens the settings window: tick what you want on screen. Its "
      .. "Settings dropdown picks a category: General (first: the text size and line spacing of every window "
      .. "and strip, and the Bar style of the health bars), Toolbelt (the quickest start: your buffs, health "
      .. "bars, consumables and gear in one strip), XP & Loot, Crafting, Buffs, Consumables & gear, Health "
      .. "bars, Party, Combat, Skill activity, Map & location, Notifications, Sounds, Notification sounds, HUD"
      .. " layout (the strips' positions; the location strip's is on Map & location) and Menu, setups, backup "
      .. "& reset.",
    "Can't find a setting? Type in the Search box under it (sound, size, target...) and pick a result: "
      .. "its page opens with that part at the top (Show the whole page brings back the rest) and the setting "
      .. "blinks. Options that do nothing while their feature is off are greyed out. Everything is saved per "
      .. "character.",
    "The shortcut, Ctrl+; (if the game isn't using it), can be changed in the add-on manager on Toolbox's "
      .. "row under Keys. With the menu switched off, /toolbox (or /tbx) in chat opens the settings. "
      .. "Everything here has a chat command too, for those who'd rather type: the Commands topic lists them "
      .. "all." },
  { "XP",
    "XP (the menu's XP button): session time, your adventurer and producer pools, and the XP you earned "
      .. "in the last hour. Rest the pointer on it and XP Detailed pops up.",
    "XP Detailed (its own menu button): skill levels gained and deaths this session, then per track, XP "
      .. "gained, XP per hour (session and last 10 minutes), what your skills spent from the pool (and its rate, "
      .. "with how far the pool moved), level, progress, XP needed and time to the next level, and a Reset "
      .. "button. A session starts when you log in or press Reset, and survives /lua reload.",
    "Smaller: Settings, XP & Loot, XP window: HUD strip shows it as a HUD strip, with no title bar or "
      .. "frame. Move it by its grip or under HUD layout; hovering still pops up XP Detailed.",
    "Or Compact window there: a window whose title bar only shows while the pointer is on it, over the "
      .. "top of the text, so it looks like a strip but can be resized and faded like any window (right-click "
      .. "it for opacity). Unlike a HUD strip it doesn't use up one of the game's HUD strips." },
  { "XP over the last hour",
    "XP Detailed shows the last hour under each track as columns: XP gained in each 3-minute slice, "
      .. "tallest for your best stretch, with that best rate per hour beneath." },
  { "Today and the Loot Tracker",
    "Today (the menu's Today button): gold picked up, kills by you or your pet, adventurer and producer "
      .. "XP, skill levels gained and deaths since midnight. A skill level counts when a skill's trained level "
      .. "passes the highest it has been (so unlearning and relearning doesn't count twice). Rest the pointer "
      .. "on it for the Loot Tracker (or the menu's Loot Tracker button): every item that arrived in your bags "
      .. "today, with counts. Its Reset button counts from now instead, for one run (gold, kills, items, "
      .. "crafts and gathering); the Today window keeps the whole day, and Show all of today brings it back. A "
      .. "run ends at midnight. During a run, gold, kills and the estimated value show their rate per hour of "
      .. "play (the time you were logged in since the reset, after its first minute), and the top line says "
      .. "how long it has been: Since 14:32 (47m). Each run is kept when it ends: see Loot runs.",
    "Loot Tracker's Show dropdown: Looted (what you picked up; what you crafted or gathered is left out "
      .. "unless you tick Include crafted and gathered items in settings), Crafted (the items you took off "
      .. "crafting stations, your crafts per recipe with exceptional and failed, and crafting XP) and Gathered "
      .. "(what the nodes you harvested held, the nodes, failed harvests and gathering XP). What you make is "
      .. "counted as it reaches your bags from a station and is named like a recipe you crafted; other things "
      .. "you take off a station (materials back, salvage returns) are listed apart. Crafted also lists the "
      .. "materials your crafts used (from each recipe's ingredients; tools and optional ones left out). On a "
      .. "newer game client Looted also says what kinds you looted (By kind: 30 materials, 22 reagents, 1 "
      .. "armor; hover it for every kind), and a run keeps that too.",
    "Estimated values (optional): switch on Estimated values (SotANET) under Settings, XP & Loot, and "
      .. "switch Internet on for Toolbox in the add-on manager. The Loot Tracker then shows each item's count "
      .. "times its 90-day average sale price from shroudoftheavatar.net (player-uploaded receipts) and a "
      .. "total; hover a value for the price each (or switch on Show the price each: \"40 x 5g\"). Items with no "
      .. "recent sales show --, and ... while their price is looked up; quest items show quest and aren't "
      .. "looked up (with a newer game client, Lua API 52). Only item names are sent, and each "
      .. "price is kept for 3 days. Test connection, beside it, checks the connection. SotANET lists items "
      .. "by their English names: with the game in another language most items show --, and Toolbox says so. "
      .. "On a game client with Lua API 63 or later, an item still in your bags takes the price its item card "
      .. "shows (what players paid in the last month), in any language, and isn't sent to SotANET.",
    "SotANET's price estimates come from receipt data retrieved from shroudoftheavatar.net. Submit your "
      .. "receipts today.",
    "Like XP, it can be a compact window or a HUD strip: Settings, XP & Loot, Today window." },
  { "Loot runs",
    "Each run is kept when it ends (Reset again, Show all of today, or midnight): the Loot Tracker's Show, "
      .. "Runs lists your last 10 with where, how long, and gold and loot value per hour, to compare farming "
      .. "spots, under a bar chart of them (the best bar green); hover a run or a bar for its numbers.",
    "A run also keeps where you played most in it: its Compass button points your compass at that spot (it's "
      .. "the game's beacon, so it replaces yours) when you're in that run's scene. On a newer game client each "
      .. "run also shows as a gold flag on your map and minimap in its scene (hover it for what the run brought "
      .. "in); switch that off with Show runs on the map (Settings, Map & location).",
    "On the newest game client every run is also kept in a file in Toolbox's data folder (up to 500; it opens "
      .. "in a spreadsheet too): Runs then lists your last 20, with a line of totals for all of them (play time, "
      .. "gold, items, loot value per hour); the chart and flags stay the last 10. Save runs to a file (under the "
      .. "runs) adds the runs from before to it." },
  { "Farm",
    "Toolbox keeps track of your crops and tells you when they need water. There's nothing to set up: plant a "
      .. "seed at a planter and Toolbox notes it (chat says \"Farm: planted Red Rose Bush\"). After you water a "
      .. "plant, rest the pointer on it: its tooltip says when it next needs water (Next watering in: 7h 59m), "
      .. "and Toolbox reads that and reminds you then (the game doesn't tell add-ons you watered). Plants you "
      .. "planted before also count once you hover them. On a game client with Lua API 59 or later the game "
      .. "lists your crops itself, so there's no hovering: Toolbox follows a planter once you plant in it or "
      .. "water one of its plants, or click Add planters near me in the Farm window while standing by yours.",
    "The Farm window (the menu's sprout button, or the button under Settings, Crafting) lists your plants by "
      .. "place, the most urgent first: need water, ready, or water in 2h 10m. Compass points your compass at a "
      .. "place's plants (in that scene); Forget (click twice) drops plants you dug up or don't tend. A plant "
      .. "you harvest goes when its spot reads Unused soil.",
    "The Farm notification (Notifications page; on the notification HUD with a ping at first) says when "
      .. "plants need water (Settings, Crafting, Remind me: when it's due, or 5, 15 or 30 minutes before), when "
      .. "one is ready to harvest, and as you log in what came due while you were away. Your crops are shared "
      .. "by every character on this computer. Before Lua API 59 Toolbox only knows what you've hovered: a plant "
      .. "someone else watered still reads as due until you hover it, and it reads the game's English words. It "
      .. "needs the computer's clock (every current client gives it)." },
  { "Crafting planner",
    "Plan a craft from the recipes you know: the menu's hammer button (Crafting planner) opens the "
      .. "planner, or the button under Settings, Crafting. Type part of a recipe's name: the Recipe list fills "
      .. "as you type (Find plans the first). Pick one there, and how many Crafts. Each ingredient gets a "
      .. "line: how many you need, how many you have and how many you're short.",
    "A slot that takes a choice of material (Metal Sheet, Metal Binding, a strap...; a newer game client) "
      .. "gets a list of them, each with how many you have, starting on the first you have enough of. Under "
      .. "each slot, a line shows what the picked material adds to the item (a slot that doesn't pass its "
      .. "bonus on: only its weight), so you can pick for your build. Pick a material yourself and that slot "
      .. "keeps it, for this recipe, until you pick another. The Result line adds what your picks give to the "
      .. "item's base stats (an exceptional craft adds more). Reset starts over: no recipe, 1 craft, nothing "
      .. "ticked, and this recipe's materials back to the first you have enough of.",
    "I'll craft: anything you're short of that one of your recipes makes gets an I'll craft tick (in the "
      .. "Plan). Tick it to plan crafting the shortfall yourself: its own ingredients are planned "
      .. "under it, as deep as it goes, instead of it going on the shopping list. Toolbox never crafts "
      .. "anything. When two recipes make it (Iron Ingot, Iron Ingot from Metal Scraps), the one named like "
      .. "the item is used, and made by changes it. The game tells Toolbox which of your recipes make each "
      .. "item (Lua API 55), and a recipe you learn counts at once. An older game client knows only the "
      .. "recipes named like the item.",
    "Show switches between the Shopping list (everything to buy or gather, added up; shown first), the "
      .. "Plan and the Build order: the crafts grouped by station, the ones that make materials first. Each is "
      .. "ticked off as you craft (what's on the crafting table counts), with how many you made. The planner "
      .. "follows your bags as they change, every few seconds. It shares a window with the Docs and Map "
      .. "overlays: opening one closes the other. Your plan and picks are this character's own.",
    "Market prices (Settings, Crafting: Market prices; on when the Loot Tracker's estimated values are, until "
      .. "you set it): a line under the plan puts it in gold at SotANET's 90-day average sale prices, the ones "
      .. "the Loot Tracker uses: Estimated Buy (what the shopping list costs), the materials the crafts use up "
      .. "(what you have counts too: you could sell it), Estimated Sell (what the crafts make), and the profit "
      .. "once every item has a price. The shopping list shows each item's price. "
      .. "It's a guide: crafted gear sells for more or less with its stats, and an item nobody sold lately has "
      .. "no price. It sends item names to shroudoftheavatar.net; switch Internet on for Toolbox in the add-on "
      .. "manager." },
  { "Crafting Planner HUD",
    "The planner's button at the bottom opens the Crafting Planner HUD, a small strip to follow the plan "
      .. "with the planner closed: the shopping list first, what you have of each item against what's needed, "
      .. "ticked off as you gather; once you have it all, the build order, ticked off as you craft. Its button "
      .. "skips to the build order (crafting from your lot's containers) and back. A step stays done once its "
      .. "crafts are, though crafting the item uses it up; Start over goes back to the start for another "
      .. "batch. When every craft is done it plays a fanfare (Crafting plan done, on the Sounds page) and "
      .. "closes after 30 seconds (or never).",
    "Settings, Crafting: show it, open it on the build order instead (Start over goes back there too), "
      .. "keep the shopping list until you switch, the close delay, its background shade and its position." },
  { "Toolbelt",
    "The Toolbelt is your buff bar with your health, focus and Vigor bars beside it and your consumables, "
      .. "gear repair and target under it: one strip with everything you watch in a fight, moved as one. Build "
      .. "it on the settings window's Toolbelt page: Show the Toolbelt, then put each bar Off, on its Own "
      .. "strip or In Toolbelt.",
    "Only during combat (on the same page) shows the whole Toolbelt only in combat and a few seconds "
      .. "after, and while the settings window is open so you can place it. Move it by its grip, or with HUD "
      .. "layout's Buff bar buttons. The buff bar is its base: with the buff bar off, the other bars use their "
      .. "own strips. The Toolbelt page's summary says what's in it." },
  { "Target",
    "Settings, Toolbelt, Target: In Toolbelt (or Own strip) shows your target: its health (a thin red "
      .. "bar, and a blue one for focus when it has some), then its effects as icons with the time left as a "
      .. "sweep, debuffs (outlined) first. A creature hiding its health shows a full bar, as in the game's "
      .. "target frame. Every effect on it is listed (the game doesn't say who applied one). Hover for "
      .. "details.",
    "Its bars are the size of yours (Health bars: Size, Bar length). Settings, Toolbelt, Target bars give "
      .. "it the health bars' options: bars, numbers, background, flash when low; Target effects picks all, "
      .. "debuffs only, only the ones you cast (a newer game client) or none; Show the target's name puts "
      .. "its name above the bars (mirrored: right-aligned over its icons and bars, your bars moving down a "
      .. "line to stay level), on a newer game client in the color the game gives a hostile creature's "
      .. "difficulty (the tier in the tooltip); Leave out your pet hides it when the game targets it. With "
      .. "your health bars in "
      .. "the Toolbelt too, it runs across the whole Toolbelt: its bars start where yours do and its icons "
      .. "line up with your buffs. It goes above the buffs (the default; its space is kept, see below) or "
      .. "under everything (hidden with no target): Target row, on the same page.",
    "Mirrored (on the same page): its bars fill from the right and up to 5 icons run to the left, most "
      .. "urgent nearest, at a fixed width. In the Toolbelt, with your health bars there too, it goes to the "
      .. "LEFT of your bars, each target bar level with yours (without them in the Toolbelt, the checkbox is "
      .. "greyed out). On its own strip, the whole strip is mirrored.",
    "Target effects (same page): All, Debuffs only, or None (just the bars); Most target icons sets how "
      .. "many show at once (8 by default, 5 mirrored).",
    "The blank area: above the buffs and on the left, the target's space is always kept, even with no "
      .. "target, so your bars and buffs never jump when you pick one up (the Toolbelt is anchored at its "
      .. "grip, top left). On the left that leaves an empty area between the grip and your bars, as wide as 5 "
      .. "icons plus a bar. It's transparent and clicks pass through it; while the settings window is open it "
      .. "says \"Target\" so you can see it when placing the Toolbelt. Drag by the grip as usual: your bars sit "
      .. "that far to the right of it.",
    "On its own strip, with no target it hides, except while the settings window is open, so you can "
      .. "place it (or use HUD layout). /toolbox target debug (chat only) shows what the game reports." },
  { "Aggro",
    "Your target's aggro list, the one the game's /verbose aggro shows over a creature: who it's attacking and "
      .. "the (up to six) it holds threat against, highest first. Settings, Toolbelt, What goes where: Aggro, "
      .. "In Toolbelt or Own strip (a newer game client, Lua API 54).",
    "In the Toolbelt it's one line under everything: \"On you; next phil 82%\" (its bar: how close the next "
      .. "one is to taking it from you) or \"On phil; you 2nd, 64%\" (its bar, in red: how close you are to "
      .. "pulling it). Hover it for the whole list. On its own strip it's the aggro meter: the creature, then a "
      .. "row a name with a bar and a percent; who it's on in red, you named \"(you)\", one it can't reach "
      .. "dimmed. Move the strip on HUD layout (Aggro meter), or by its grip.",
    "It shows only when the list says something: in a group fight, or with your pet. Alone it would always "
      .. "read 100% you, so it stays hidden. For most creatures the game needs a moment to fetch the list, so "
      .. "it comes a second after you pick a target.",
    "Alerts (Settings, Toolbelt, Aggro): Alert when you pull aggro (on) and Alert when you lose aggro (off; "
      .. "for tanks) give an Aggro alert, on the notification HUD with a ping by default (Settings, "
      .. "Notifications). /toolbox aggro debug (chat only) shows what the game reports." },
  { "Pet strip",
    "Settings, Health bars, Pet: Show the pet strip puts your pet on a strip of its own while it's out: its "
      .. "name, a health bar with the percent, and its effects as their skill icons at their own size (Icon "
      .. "size), debuffs outlined red and first, then the soonest to end, each with the game's wedge for the "
      .. "time left. Hover an icon for its name and time left.",
    "On newer game clients (Lua API 49) a click on one of your pet commands (Pet Speed, Pet Strength, Pet "
      .. "Taunting Training) dismisses it, as the pet bar's right-click does; its tooltip says \"Click to "
      .. "dismiss\". Other effects can't be dismissed. Only during combat hides it out of a fight. Move it on "
      .. "HUD layout (Pet strip), or by its grip. /toolbox pet debug (chat only) shows what the game reports." },
  { "Buff bar",
    "Settings, Buffs, Show buff bar: your buffs and debuffs (outlined red) as their skill icons, the one "
      .. "that runs out soonest on the left. A darkening sweep shows the time left; it turns red when a buff "
      .. "is about to run out. Hover an icon for its tooltip; a buff with several effects lists them all, one "
      .. "ending sooner with its time. Change the icon size on the same page. Its sounds are in Buff alerts "
      .. "and sounds.",
    "Without relying on color: debuffs have their own row (the second); a buff about to run out blinks "
      .. "its border (Flash, on by default) and sounds its alert; Show seconds left near the end adds the "
      .. "number; and a sweep's size shows the time left whatever its color. The same goes for the consumables "
      .. "and equipment bars (a broken item's sweep covers the whole icon).",
    "Buffs with more than 15 minutes left (Obsidian potions, for example) share one slot at the end of "
      .. "the row, showing how many there are; hover it for each one and its time left. A buff moves back onto "
      .. "the bar once it has less than that left. Change the time with Group buffs lasting longer than (Off "
      .. "turns it off). To always group a buff, add part of its name under Always group by name; Always group "
      .. "these kinds groups whole kinds, such as every Blessing.",
    "Show seconds left near the end puts the whole seconds over an icon in its last 30 seconds (or what "
      .. "you choose), on the buff, debuff and consumable icons.",
    "Only during combat shows the bar only while you're in combat and for a few seconds after, so it can "
      .. "sit in your line of sight without being in the way. It also shows while the settings window is open, "
      .. "so you can place it. It's the Toolbelt's base, so the whole Toolbelt hides and shows with it.",
    "Two settings on newer game clients: Replace the game's buff bar hides the game's own bar while this "
      .. "one is showing (it comes back whenever this one is off), and Click a buff to dismiss it works like "
      .. "the game's right-click Dismiss. /toolbox buffs debug (chat only) shows the buffs' names and where "
      .. "each duration came from." },
  { "Buff alerts and sounds",
    "On the Buffs page: a sound before a buff runs out (Sound when a buff is about to run out, and how "
      .. "many seconds before); a sound when a debuff lands. Effects that come so often their sound is noise "
      .. "can be muted: Muted effects (pick one from your recent alerts, what's on you or anything you've "
      .. "cast, then Mute). A muted effect's icon still flashes. Or let Toolbox quiet them: Don't repeat a "
      .. "sound for the same effect within (off at first; try 2 minutes) keeps an effect quiet while it keeps "
      .. "coming: each alert starts the time again, so a debuff that lands all fight sounds once (the expiry "
      .. "and debuff sounds are counted apart).",
    "A buff or debuff can also have a sound of its own, such as your voice saying its name: see the next "
      .. "topic, Your own buff sounds." },
  { "Your own buff sounds",
    "Hear which buff is running out: give it a sound of your own, such as a recording of you saying \"Atos "
      .. "is running out\". It plays instead of the usual chime, for that effect only. Debuffs can have one "
      .. "too, and either can have one for when you get it.",
    "1. Record a short clip (a second or two) and save it as .ogg, .wav or .mp3, one file for each effect, "
      .. "each with a name of its own (atos.ogg, strength.ogg).",
    "2. Put it in the game's Lua folder, the one holding the toolbox folder: a folder beside it such as "
      .. "Lua/toolbox_sounds is a good place. Not inside the toolbox folder: every update replaces it.",
    "3. Have the effect on you (cast it), or let it alert once: the list offers what's on you, recent "
      .. "alerts and anything you've cast.",
    "4. Open Settings, Buffs, and scroll down to Muted effects (or the Sounds page's Go to effect sounds). "
      .. "Pick the effect in the first list there. Don't press Mute.",
    "5. In the list below it, pick When it's about to run out (or When you get it).",
    "6. Press Choose a file... and pick your file (a newer game client), or type its path in the box, "
      .. "such as toolbox_sounds/atos.ogg, and press Set. A full path is fine: Toolbox keeps the part after "
      .. "Lua. A line below says what was set.",
    "7. Pick it in the list under the path and press Test to hear it. Remove goes back to the usual sound.",
    "Good to know: Seconds before it runs out (higher on the Buffs page) sets how early it warns. Your "
      .. "sound plays even with Sound when a buff is about to run out off, so you can hear only the ones you "
      .. "recorded. Muting the effect or Don't repeat a sound quiets it too. It plays at the expiry (or "
      .. "debuff) sound's level on the Sounds page once you set one. Up to 40 effects. A file that can't be "
      .. "opened plays the usual sound and chat says so: check it's in the Lua folder, not inside toolbox, "
      .. "and is .ogg, .wav or .mp3." },
  { "Buff block",
    "The buff block (Settings, Buffs, Show the buff block): every buff and debuff on a strip of its own, "
      .. "soonest to run out first, row after row, nothing grouped. Not part of the Toolbelt. Choose how many "
      .. "icons a row, its icon size and only during combat; move it by its grip or under HUD layout. Its "
      .. "tooltips are short (name and time left): the buff bar has the game's full ones. The sweeps, flash, "
      .. "countdown, Replace and Click to dismiss apply to it too." },
  { "Health, focus & Vigor bars",
    "Settings, Health bars, Show health & focus bars: your health and focus with \"current / max\", and a "
      .. "gold Vigor bar with its percentage (hover it for what Vigor adds to health regen, focus regen and "
      .. "critical chance). The Vigor bar shows once you are past the level where Vigor applies; Show Vigor "
      .. "hides it.",
    "Options: size (75-250%), bar length, show bars and/or numbers, a dark or light panel behind the "
      .. "numbers, and a flash when a value drops below a percentage (Test flash shows it). They can join the "
      .. "Toolbelt, beside the buffs (the Toolbelt page). Replace the game's health bars (newer game clients) "
      .. "hides the health, focus and Vigor bars on the game's own player frame while these show." },
  { "Party Toolbelt",
    "Settings, Party, Show the Party Toolbelt (newer game clients, Lua API 55): your party on a strip of its own, "
      .. "apart from your Toolbelt, while you're in a party. Each member has a row: the name, a red health bar, a "
      .. "blue focus bar and their health in percent (dead, away or offline otherwise). The lowest health's name is "
      .. "red. A member in another scene is dimmed (the game only knows the health of members in your scene), and one "
      .. "farther than your reach a little (Dim members farther than: 30 m, or off). Hover a row for the numbers, or "
      .. "where the member is. The member your target is attacking has \"> \" before their name (Mark who your "
      .. "target is attacking, on by default; a newer game client, Lua API 54: its aggro list).",
    "Effects: after the bars, each member's debuffs (outlined red) and the buffs you watch, with the time left as "
      .. "a sweep, the soonest to end first. Settings, Party, Watched buffs: add a buff's name (or part of one), say "
      .. "a heal over time you keep up; Only the watched buffs you cast leaves out another healer's copy. Choose how "
      .. "many show (0: none) and their size. Settings, Notifications has Party comings and goings (joins, "
      .. "leaves, scene changes), with or without the strip.",
    "Alerts (Settings, Party, Alerts): a Party alert when a member drops below the health level you set (their "
      .. "health bar flashes while under it; told again once they're back above it), or when a debuff you name "
      .. "lands on one. They show on the notification HUD with a ping by default (Settings, Notifications, Party "
      .. "alerts) and need the Party Toolbelt on.",
    "Options: party order (as the game's party frame) or the lowest health first, only during combat, include "
      .. "yourself (off: your Toolbelt has your bars), the percent, the bar length and the background shade. The "
      .. "names follow the General text size. It shows while Settings is open, to place it; move it there or by "
      .. "its grip." },
  { "Combat stats",
    "Settings, Combat, Show combat stats: fight timer, DPS (last 5 seconds and fight average), damage "
      .. "taken and healing per second, crit % and avoided %, plus character stats you choose.",
    "Choose the stats on the same page (Character stats on the HUD): type part of a name (resist, dodge, "
      .. "crit, regen...) and Search, pick one from the list (it shows your value now) and Add; pick a shown "
      .. "one and Remove. With an empty search it suggests a few. Up to 8, changed at any time, mid-fight too.",
    "Combat Detailed (hover the combat HUD, or the menu's Combat Detailed button): your damage by skill "
      .. "as bars, longest first (hover one for hits, crits and over-time ticks), your pet's as one \"Your pet\" "
      .. "bar (hover it for its skills); the last minute as a chart, "
      .. "damage done up and damage taken down; and healing with how much was wasted as overheal; your targets "
      .. "(damage to each creature and how long each took to kill); and damage types, a bar split by element "
      .. "for damage done and one for damage taken. Switch between this fight and the whole session with the "
      .. "dropdown. Reset fight (Combat page) clears both. In a party (newer game clients, Lua API 55) a Party "
      .. "section lists each member's damage and healing done; hover one for the rates, the damage they took, "
      .. "their deaths and the last hits before their last death.",
    "Block, parry & dodge (Settings, Combat, Shout blocks, parries and dodges): when you block, parry or "
      .. "dodge an attack, the word pops up over the middle of the Toolbelt for a moment, with its own sound. "
      .. "Choose the text size, each word's color, and each word and sound on or off; Test shows one now. Your "
      .. "own sounds: the Sounds page, or toolbox_block.ogg / toolbox_parry.ogg / toolbox_dodge.ogg in your "
      .. "Lua folder. The words need the Toolbelt showing; the sounds play either way." },
  { "Consumables bar",
    "Food, potions (Obsidian ones included), weapon poisons and combat consumables like caltrops get "
      .. "their own bar, by the kind the game gives each buff. Pick the kinds under Settings, Consumables & "
      .. "gear (one checkbox each); names containing Scroll, Torch or Bait are left out (Left out by name).",
    "They show as icons with the sweep, soonest to run out first, and leave the buff bar. When one is "
      .. "about to run out it flashes red and the buff alert sounds (the buff bar's alert settings), and once "
      .. "it has run out it goes. Long-lasting ones (the buff bar's Group buffs lasting longer than) and any "
      .. "past Most icons share one slot with a count; hover it for the list. On its own strip it can show "
      .. "only during combat. It can join the Toolbelt as a row under the debuffs (the Toolbelt page).",
    "Other buffs can go on it too: add a name or part of one under Always on it by name. Switch the bar "
      .. "off there to put food and potions back on the buff bar. On a game client without buff categories "
      .. "only food and potions are recognized (by name)." },
  { "Gear repair",
    "The equipment bar shows worn items that need repair: each item's icon with a red sweep for the "
      .. "durability it has lost, lowest first; hover one for its durability. Durability counts against what a "
      .. "repair brings the item back to, so 100% means an ordinary repair has nothing to fix; when that has "
      .. "worn well below new, the tooltip says it needs a crafting station repair. It shows only items below "
      .. "the repair threshold (20% unless you change it), and hides when nothing needs repair. While the "
      .. "settings window is open it shows every worn item, so you can place it and see them all. Its icons "
      .. "are the buff bar's size. It can join the Toolbelt as its last row (the Toolbelt page); it then moves "
      .. "and hides with it.",
    "The Gear needs repair notification says when an item drops below the threshold, and again when it "
      .. "breaks; a repaired item warns again next time. Settings, Consumables & gear (Equipment bar) sets the "
      .. "threshold and switches the bar off; the notification has its own switch under Notifications." },
  { "Menu",
    "A column of buttons (gold at first), at the top left at first, that opens Toolbox's windows with one "
      .. "click: XP, XP Detailed, Today, Loot Tracker, Crafting planner, Combat Detailed, Notifications (the "
      .. "news now, whatever each usually shows in), Location (shows or hides the location strip), Farm, Docs and "
      .. "Settings. A button is bright while its window is open; click it again to close it. Hover one for its "
      .. "name. Move it by its grip, or with the Position buttons under HUD layout.",
    "Settings, Menu, setups, backup & reset: Show the menu (off: open the windows from the settings, as "
      .. "before), Vertical (off: a row), Hide during combat (it comes back a few seconds after a fight, and "
      .. "shows while the settings are open so you can place it), Icon size, Icon color (Gold, Red, Green, "
      .. "Blue, White or Text, from your UI skin), Background shade (how dark the panel behind the buttons is; "
      .. "0 for none), and which buttons it has (at least one). Every HUD strip has a Background shade slider "
      .. "in its own settings (XP, Today, notifications, location, the health bars' and target's Dark numbers, "
      .. "combat stats), all 60% at first." },
  { "Location strip",
    "A small strip showing where you are: the scene, your position (x, height, z, in whole numbers, as "
      .. "/loc gives them) and which way you face (the compass direction and degrees, 0 north, 90 east; on a "
      .. "newer game client an arrow before it turns as you do, pointing your way on a map with north up; "
      .. "it can be hidden). It "
      .. "follows you as you move. Hover it for the whole /loc line. On a newer game client it also names the "
      .. "kinds of water you can fish in this scene (Fishable water: salt, fresh), so you know what to expect "
      .. "on your line. It's off by default: switch it on with the menu's Location button or under Settings, "
      .. "Map & location (Show where you are), where you can also hide the facing and water lines and place "
      .. "it.",
    "The pin beside the scene's name opens the Map overlays window. A line names the map overlay shown in "
      .. "this scene (Map: Iron Ore, 4 places), and its arrows step through them: yours, then Gathering and "
      .. "its kinds, then Fights and its creatures, then none (The overlay shown on the map, in settings). In a "
      .. "PvP area the game shows no add-on markers on the map, so the line says \"hidden: PvP\" in place of "
      .. "the count: your places are kept and show again once you're out of PvP." },
  { "Map overlays",
    "Sets of places you mark in a scene, shown on its map one set at a time: one for loot, one for "
      .. "gathering, one for vendors... Each scene has its own overlays (a place is only good on its own map), "
      .. "and remembers which one it shows: a Loot overlay in every scene you farm, say. Each place is a mark "
      .. "on the region map and minimap (a newer game client), in the shape and color you picked for it, named "
      .. "as you named it. Up to 10 overlays a scene, 39 places each. They're this character's own. The Loot "
      .. "Tracker's run flags stay their own setting and show beside any overlay. On the newest game client "
      .. "the full map's corner names what Toolbox shows there (Toolbox: Gathering, loot runs, last death).",
    "The Map overlays window (the pin on the location strip, or the button under Settings, Map & "
      .. "location) holds it all. Pick the overlay shown (or None); type a name and press New (shown at once), "
      .. "or Rename or Delete (click twice) the shown one. Pick a shape and color under New marks, then stand "
      .. "where you want a place, name it and press Mark here (no name: Place 1, Place 2...; a name used: Wolf "
      .. "2); marks made before keep their look. The list holds the shown overlay's places: Compass points the "
      .. "game's compass at one (it's the game's beacon, so it replaces any you set), Set look gives it the "
      .. "shape and color above, Remove takes it out.",
    "Share one (a newer game client, Lua API 51): Export saves the shown overlay as a file in Toolbox's data "
      .. "folder (Lua/AddonData, beside SavedVariables; Folder opens it). Give the file to a friend, who puts it in "
      .. "their own Toolbox data folder, picks it in the list beside Export and presses Import. It goes to its "
      .. "own scene from wherever you are, under a free name.",
    "Room: the game keeps at most 256 KB in each of an add-on's saved files, so the overlays of all your "
      .. "scenes share a part of this character's file (thousands of places). The window shows how full it is. "
      .. "A mark that won't fit is refused and named, and nothing is saved. To make room, delete overlays you "
      .. "no longer use; in chat only, /toolbox overlay scenes lists what each scene takes, and /toolbox "
      .. "overlay forget <scene> (typed twice) deletes a scene's overlays." },
  { "Last death",
    "When you die, Toolbox keeps where you stood, and on a newer game client your last death shows on the "
      .. "map and minimap in its scene: a magenta diamond named Last death (hover it for when), beside any "
      .. "overlay. Only the last one: the next death moves it. It clears itself when you come back to the spot "
      .. "(once you've been 30 m away), or once it's an hour old and you're in another scene. Last death in "
      .. "the Map overlays window points your compass back to it (the game's beacon, so it replaces yours). "
      .. "Switch it off under Settings, Map & location: Show your last death on the map. In chat, /toolbox "
      .. "death clear takes it off." },
  { "Auto map",
    "Resource nodes don't move, though not all are up at once. In an adventure area the auto map is on by "
      .. "default (Auto map: Gathering in the Map overlays window), and each node you gather there is marked "
      .. "where you stand: in an overlay of its kind (Iron Ore, made the first time, each kind in a look of "
      .. "its own) and in Gathering, which holds every kind so the map shows them all. A node already marked "
      .. "within 6 m (the same node, gathered from another side) isn't marked again. One chat line says what "
      .. "was marked.",
    "In towns, player towns and basements it's off (their trunks and crafting stations would be marked), "
      .. "unless you turn it on there; a switch you flip in a scene stays for that scene only. The window's "
      .. "line over the switches names the scene (Auto map (Crossroads):); hover it for what the scene counts "
      .. "as. Settings, Map & location: Auto map adventure areas off, and it waits to be turned on in each "
      .. "scene. Up to 10 automatic overlays a scene (Gathering and 9 kinds), apart from your own 10; past "
      .. "that, a new kind is marked in Gathering only, and chat says so once. They're ordinary overlays: "
      .. "show, rename, restyle or delete them like your own.",
    "Too many kinds? Ignore the ones you don't want, in every scene: show a kind's overlay (or pick one "
      .. "of its places in Gathering) and click Ignore kind twice. Its overlay and its places in this scene "
      .. "go, and it isn't marked again. In chat, /toolbox overlay auto ignore <word> skips every kind with "
      .. "that word (Corpse: Wolf Corpse, Bear Corpse...), lists them without a word, and auto unignore <name> "
      .. "takes one off.",
    "Fights too, on their own switch with the same defaults (Auto map: Fights): each creature you or your "
      .. "pet kill in that scene is marked where you stand (the game doesn't say where the creature was, so a "
      .. "ranged kill marks you): in an overlay of its name (Elf Fighter, Reaper...) and in Fights, which "
      .. "holds them all. One already marked within 20 m (the same camp) isn't marked again. Fights have their "
      .. "own 10 automatic overlays a scene, and the same ignore list." },
  { "Moving the HUD strips",
    "The buff bar, health & focus bars, combat stats, the consumables bar and the equipment bar are HUD "
      .. "strips. Drag the grip at a strip's top-left corner (untick Lock HUD Positions, in Options > Interface "
      .. "or your portrait's menu, to see it), or use the Position buttons in settings (HUD layout). On "
      .. "newer game clients (Lua API 58) a strip keeps room for the grip only while the HUD is unlocked, on "
      .. "its left: locking or unlocking doesn't move what's on it, and a strip against the screen's left edge "
      .. "sits flush against it while locked. From Lua API 61 the HUD layout page has a button that locks or "
      .. "unlocks the HUD for you." },
  { "Notifications",
    "A Notifications window tells you what's new since you last saw it: your guild's message of the day, "
      .. "new mail, mail about to expire, ransoms, new rewards, guild applications and gear needing repair. It "
      .. "opens at login, after /lua reload, or when something changes, showing everything new at once (or the "
      .. "menu's Notifications button shows the news now). Nothing already seen shows again.",
    "Switch each one on or off under Settings, Notifications. Friends and guild members coming online "
      .. "arrive as chat lines by default (guild: off).",
    "Party comings and goings (newer game clients, Lua API 55), a chat line by default: who joins or leaves your "
      .. "party, who leaves your scene (and for where) or comes into it, and a friend or guild member going offline "
      .. "or back online. Members' scene changes aren't told for a few seconds after you change scenes yourself.",
    "World events (a newer game client): from the game's calendar, a chat line 15 minutes before a Call "
      .. "to Arms or an official event starts, or when one is on as you log in, and for featured community "
      .. "events; each date once. In chat, /toolbox events says what's on now and next and whether the "
      .. "Cabalist Stronghold is open; the game's /calendar has every date and your reminders.",
    "Each can show in the Notifications window, on the notification HUD or as a chat line, with or "
      .. "without a sound (the dropdown next to it in settings, e.g. HUD + sound). On a game client with Lua "
      .. "API 60 or later there's also Banner: the game's center-screen message, over every window, one line "
      .. "(the game shows one every 10 seconds at most, so a busy moment waits a little). The sound is a rising chime "
      .. "by default, and a doorbell for mail; each source can have its own (the Notification sounds page: "
      .. "Chime, Ping, Tap, Doorbell, Bell or Low notes). Several together play each sound once. The window "
      .. "can be compact (Compact Notifications window): its title bar shows only on hover. Both have a text "
      .. "size slider in settings. The HUD lists the latest 20, newest on top, new ones bright and older ones "
      .. "dimmed (hover a line for all of it). It shows when something arrives and hides after 10 seconds, or "
      .. "never (HUD: hide after); it stays while hovered. Move it like the other HUD strips (HUD layout)." },
  { "Sounds",
    "The alert sounds live in the add-on's folder. To use your own, put toolbox_buff_expiring.ogg, "
      .. "toolbox_debuff_landed.ogg, toolbox_notify.ogg, toolbox_ping.ogg, toolbox_tap.ogg or toolbox_mail.ogg "
      .. "(or .wav) in your Lua folder, beside the toolbox folder, or pick any file on the Sounds page "
      .. "(Choose..., or type its path and press Set). Each sound's line there says which file it uses, and "
      .. "Test plays it. A single buff or debuff can have its own sound too (a recording of its name, say): "
      .. "see Buff alerts and sounds.",
    "Volume (Settings, Sounds): one alert volume for all, and under each sound its own volume, a share of "
      .. "the alert volume (0 silences just that one). A new character starts with every sound at 0%, off: "
      .. "raise the ones you want, and Test plays it. The add-on's sounds are loud enough that 50% is about "
      .. "what 100% used to be; your own files play at twice the setting, so they keep their old loudness." },
  { "Setups, backup & reset",
    "Each character has its own settings and positions. To copy another character's, yours or someone "
      .. "else's on this computer, pick it under Setups (Settings, Menu, setups, backup & reset) and press "
      .. "Import twice. A character's setup is listed once its player ticks List this character's setup (off "
      .. "at first); Export saves yours under a name (Raid layout). An import is a copy: later changes stay "
      .. "each character's own. To take a setup to another computer (a newer game client, Lua API 51): type a "
      .. "name and press Save to a file, then copy the file from Toolbox's data folder (Open folder) to that "
      .. "folder on the other computer: it's listed there under Setups, to import.",
    "Your settings are in the game's files in Lua/SavedVariables: toolbox.<character>.character.json for "
      .. "each character, and toolbox.account.json (the setups). To back up, press Save now and copy them. To "
      .. "restore or move computers, quit the game and copy them back.",
    "On the newest game client (Lua API 39), the game keeps dated copies too: press Back up now, and "
      .. "Toolbox has one made before a reset, an import and the first start of a new version (chat names it). "
      .. "To go back, pick a copy under Back up now and press Restore twice: this character's settings and "
      .. "positions come back at once, and the file as it was is kept as a copy too. Today's counts and the XP "
      .. "session carry on. The game keeps the last five copies of each file.",
    "On an older client, Toolbox keeps its own copy of each character's settings, positions and run "
      .. "history in toolbox.account.json instead. If the game ever can't read a character's file (it then "
      .. "starts Toolbox with nothing), Toolbox puts them back from that copy at once and says so in chat.",
    "Reset all settings applies at the next /lua reload; stats are kept." },
}

local function heading(text)
  return UI.Label{ text = text, class = "heading", style = { marginTop = 8 } }
end

local function para(text)
  return UI.Label{ text = text, class = "text", style = { whiteSpace = "wrap", marginTop = 2 } }
end

-- "/toolbox name (or alias) - help" for every registered command.
function D.CommandLines()
  local lines = {}
  local c = "/" .. T.commands[1] .. " "
  for _, cmd in ipairs(T.CommandList()) do
    local also = cmd.aliases and (" (or " .. table.concat(cmd.aliases, ", ") .. ")") or ""
    lines[#lines + 1] = c .. cmd.name .. also .. " - " .. cmd.help
  end
  return lines
end

-- The Docs window shows one topic at a time, picked from a dropdown: each guide section, then
-- Commands. Each is built the first time it's picked (the whole guide was built at once; owner,
-- 2026-09-29, review item 11).
D.COMMANDS_TOPIC = "Commands"

-- The most text one topic shows (tests/test_commands.lua holds the hand-written ones to it): the topic shown is on
-- screen with everything else, and the longest one set the add-on's peak (2026-10-13: Commands, 4,790 characters,
-- 47,712 in all of test_stress's 48,000). The commands, and a long version's notes, are split into parts this size.
D.TOPIC_MAX = 3500

-- The commands' lines in parts of at most D.TOPIC_MAX characters, as even as the lines allow, the first led by the
-- /toolbox = /tbx line. Pure.
function D.CommandPages()
  local lines = { "/" .. T.commands[1] .. " and /" .. T.commands[2] .. " do the same thing." }
  local total = 0
  for _, line in ipairs(D.CommandLines()) do lines[#lines + 1] = line end
  for _, line in ipairs(lines) do total = total + #line end
  local room = D.TOPIC_MAX - 40                                   -- (the heading)
  local each = total / math.ceil(total / room)
  local pages, size = { {} }, 0
  for _, line in ipairs(lines) do
    local page = pages[#pages]
    if #page > 0 and (size + #line > room or size + #line / 2 > each) then
      page, size = {}, 0
      pages[#pages + 1] = page
    end
    page[#page + 1] = line
    size = size + #line
  end
  return pages
end

-- The Commands topics' titles: "Commands", or "Commands (1 of 2)"... when it takes parts.
local function commandTitles()
  local pages = D.CommandPages()
  local titles = {}
  for i = 1, #pages do
    titles[i] = #pages == 1 and D.COMMANDS_TOPIC or (D.COMMANDS_TOPIC .. " (" .. i .. " of " .. #pages .. ")")
  end
  return titles, pages
end

-- The topic titles, in dropdown order. Pure.
function D.Topics()
  local out = {}
  for i, section in ipairs(D.SECTIONS) do out[i] = section[1] end
  for _, title in ipairs((commandTitles())) do out[#out + 1] = title end
  return out
end

-- The labels for one topic.
local function topicLabels(title)
  local out = { heading(title) }
  local titles, pages = commandTitles()
  for i, t in ipairs(titles) do
    if t == title then
      for _, line in ipairs(pages[i]) do
        out[#out + 1] = para(line)    -- same colour as the rest (dim was hard to read)
      end
      return out
    end
  end
  for _, section in ipairs(D.SECTIONS) do
    if section[1] == title then
      for k = 2, #section do out[#out + 1] = para(section[k]) end
    end
  end
  return out
end

local dbody = nil             -- the column the topic is added to
local dshown, dcol = nil, nil -- the topic built (its title and column): only the one shown

-- Shows one topic (by title). Only that one is built: switching destroys the previous one first, as the
-- settings window does with its pages, so the guide costs one topic of the add-on's 65,536 characters of
-- text, not all of them (owner, 2026-10-02). Returns true when shown.
local function addTopic(title) return dbody:Add(UI.Column{ children = topicLabels(title) }) end
function D.ShowTopic(title)
  if not win then return false end
  local known = false
  for _, t in ipairs(D.Topics()) do
    if t == title then known = true end
  end
  if not known then return false end
  if dshown ~= title then
    if dcol then pcall(function() dcol:Destroy() end) end
    dcol, dshown = nil, nil
    local ok, col = pcall(T.BuildOrDrop, addTopic, title)   -- (a refused build's elements go, review 74)
    if not ok then
      T.Print("That part of the guide can't be shown right now; pick it again in a moment.")
      return false
    end
    dcol, dshown = col, title
  end
  local pick = win:Find("docs_pick")
  if pick then pick:SetValue(title) end
  return true
end

local makeWindow = nil           -- (below)
-- The Docs window, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function build()
  local ok, err = pcall(T.BuildOrDrop, makeWindow)
  if not ok then
    win = nil
    error(err, 0)
  end
end
makeWindow = function()
  local topics = D.Topics()
  dbody = UI.Column{ id = "docs_body", style = { paddingLeft = GUTTER, paddingRight = GUTTER } }
  dshown, dcol = nil, nil
  win = UI.Window{
    id = WINDOW_ID, title = "Toolbox Docs",
    width = 460, height = 520, minWidth = 300, minHeight = 200,
    x = T.Window.DEFAULT_X, y = T.Window.DEFAULT_Y,
    escCloses = true,
    style = { paddingTop = 6, paddingBottom = 6 },
    children = {
      UI.Row{ style = { alignItems = "center", paddingLeft = GUTTER, paddingRight = GUTTER, marginBottom = 4 },
        children = {
          UI.Label{ text = "Topic", class = "text", style = { flexGrow = 1 } },
          T.Window.Dropdown(UI, { id = "docs_pick", choices = topics, value = topics[1],
            tooltip = "Which part of the guide to show; Commands lists every command",
            onChange = function(_, title) D.ShowTopic(title) end }),
        } },
      UI.Scroll{ style = { flexGrow = 1 }, children = { dbody } },
    },
  }
  D.ShowTopic(topics[1])
end

function D.IsShown()
  return win ~= nil and win:IsShown()
end

function D.Toggle()
  if not win then
    take("docs")
    build()
  end
  if win:IsShown() then
    win:Hide()
  elseif not win:Show() then
    T.Print("The Docs window can't reopen right now; try again in a few seconds.")
  end
end

function D.Open()
  if not win then
    take("docs")
    build()
  end
  if not win:IsShown() and not win:Show() then
    T.Print("The Docs window can't reopen right now; try again in a few seconds.")
  end
end

-- ---------------------------------------------------------------------------
-- Version window
-- ---------------------------------------------------------------------------

local VERSION_ID = "toolbox_version"

-- One version's notes in parts of at most D.TOPIC_MAX characters, as even as its rows allow: 1.7.0's 4,800 were the
-- add-on's on-screen text peak but for one guide topic (2026-10-13). A part starting inside a section repeats the
-- section's name, "(continued)". Each part { title "x (1 of 2)", entries, unreleased }; a short version as it is.
local function splitVersion(v, out)
  local total = 0
  for _, entry in ipairs(v.entries) do total = total + #entry[2] end
  local n = math.ceil(total / D.TOPIC_MAX)
  if n <= 1 then
    out[#out + 1] = v
    return
  end
  local each = total / n
  local parts, size, section = { {} }, 0, nil
  for _, entry in ipairs(v.entries) do
    local part = parts[#parts]
    if entry[1] ~= "section" and #part > 0
        and (size + #entry[2] / 2 > each or size + #entry[2] > D.TOPIC_MAX - 200) then   -- (a continued heading)
      part, size = {}, 0
      parts[#parts + 1] = part
      if section then part[1] = { "section", section .. " (continued)" } end
    end
    if entry[1] == "section" then section = entry[2] end
    part[#part + 1] = entry
    size = size + #entry[2]
  end
  for i, part in ipairs(parts) do
    out[#out + 1] = { title = v.title .. " (" .. i .. " of " .. #parts .. ")", entries = part,
                      unreleased = v.unreleased }
  end
end

-- The changelog ({ kind, text } rows; see changelog.lua) split per version, newest first:
-- { { title, entries = { rows under it } } }, a long version in parts (splitVersion). An empty Unreleased (just after
-- a release) is left out, so the window opens on the installed version, not on "No changes listed" (owner,
-- 2026-10-01). Pure.
function D.ChangelogVersions(rows)
  local out = {}
  for _, entry in ipairs(rows or {}) do
    if entry[1] == "version" then
      local title = entry[2]
      if title == "Unreleased" then title = "Unreleased (newer than " .. T.version .. ")" end
      out[#out + 1] = { title = title, entries = {}, unreleased = entry[2] == "Unreleased" }
    elseif out[#out] then
      local list = out[#out].entries
      list[#list + 1] = entry
    end
  end
  if out[1] and out[1].unreleased and #out[1].entries == 0 then table.remove(out, 1) end
  local split = {}
  for _, v in ipairs(out) do splitVersion(v, split) end
  return split
end

-- The labels for one version's rows (sections, items, paragraphs).
local function versionLabels(entries)
  local out = {}
  for _, entry in ipairs(entries) do
    local kind, text = entry[1], entry[2]
    if kind == "section" then
      out[#out + 1] = UI.Label{ text = text, class = "bright", style = { marginTop = 6 } }
    elseif kind == "item" then
      out[#out + 1] = UI.Label{ text = "- " .. text, class = "text",
        style = { whiteSpace = "wrap", marginTop = 2, paddingLeft = 8 } }
    else
      out[#out + 1] = para(text)
    end
  end
  if #out == 0 then out[1] = para("No changes listed.") end
  return out
end

-- The version window shows one version's notes at a time, picked from a dropdown; each is built the
-- first time it's picked (the whole changelog was ~140 labels at once; owner, 2026-09-29).
local versions = nil          -- D.ChangelogVersions(T.CHANGELOG), when the window is built
local vbody = nil             -- the column the versions' notes are added to
local vbuilt = {}             -- title -> its column

-- Shows one version's notes (by title), building them the first time. Returns true when shown.
local function addVersion(found) return vbody:Add(UI.Column{ children = versionLabels(found.entries) }) end
function D.ShowChangelogVersion(title)
  if not vwin or not versions then return false end
  local found = nil
  for _, v in ipairs(versions) do
    if v.title == title then found = v end
  end
  if not found then return false end
  if not vbuilt[title] then
    local ok, col = pcall(T.BuildOrDrop, addVersion, found)   -- (a refused build's elements go, review 74)
    if not ok then
      T.Print("Those notes can't be shown right now; pick them again in a moment.")
      return false
    end
    vbuilt[title] = col
  end
  for t, col in pairs(vbuilt) do T.SetVisible(col, t == title) end
  local pick = vwin:Find("version_pick")
  if pick then pick:SetValue(title) end
  return true
end

local makeVersion = nil           -- (below)
-- The version window, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function buildVersion()
  local ok, err = pcall(T.BuildOrDrop, makeVersion)
  if not ok then
    vwin = nil
    error(err, 0)
  end
end
makeVersion = function()
  versions = D.ChangelogVersions(T.CHANGELOG)
  local titles = {}
  for i, v in ipairs(versions) do titles[i] = v.title end
  if #titles == 0 then titles[1] = "No changelog" end
  vbody = UI.Column{ id = "version_body", style = { paddingLeft = GUTTER, paddingRight = GUTTER } }
  vbuilt = {}
  vwin = UI.Window{
    id = VERSION_ID, title = "Toolbox " .. T.version,
    width = 460, height = 480, minWidth = 300, minHeight = 160,
    x = T.Window.DEFAULT_X, y = T.Window.DEFAULT_Y,
    escCloses = true,
    style = { paddingTop = 6, paddingBottom = 6 },
    children = {
      UI.Column{ style = { paddingLeft = GUTTER, paddingRight = GUTTER, marginBottom = 4 }, children = {
        UI.Label{ id = "version_line", text = T.VersionLine(), class = "text", style = { whiteSpace = "wrap" } },
        UI.Row{ style = { alignItems = "center", marginTop = 4 }, children = {
          UI.Label{ text = "Changes in", class = "text", style = { flexGrow = 1 } },
          T.Window.Dropdown(UI, { id = "version_pick", choices = titles, value = titles[1],
            tooltip = "Which version's changes to show",
            onChange = function(_, title) D.ShowChangelogVersion(title) end }),
        } },
      } },
      UI.Scroll{ style = { flexGrow = 1 }, children = { vbody } },
    },
  }
  if versions[1] then D.ShowChangelogVersion(versions[1].title) end
end

-- Opens the version window (leaves it open if it already is), with the version line current.
function D.OpenVersion()
  if not vwin then
    take("version")
    buildVersion()
  end
  vwin:Find("version_line"):SetText(T.VersionLine())
  if not vwin:IsShown() and not vwin:Show() then
    T.Print("The version window can't reopen right now; try again in a few seconds.")
  end
end

function D.IsVersionShown()
  return vwin ~= nil and vwin:IsShown()
end

-- A warning the player must see (owner, 2026-10-14: a window, not only a chat line): its text in chat too, in case
-- the window can't be made now (the shared window, T.TakeSharedWindow; built from a callback). Returns whether the
-- window showed.
local WARN_ID = "toolbox_warning"
function D.Warn(title, text)
  T.Print(text)
  drop("warning")
  take("warning")
  local ok = pcall(T.BuildOrDrop, function()   -- (what a refused build made goes, review 74)
    wwin = UI.Window{
      id = WARN_ID, title = title, width = 440, height = 240, minWidth = 300, minHeight = 160,
      x = T.Window.DEFAULT_X, y = T.Window.DEFAULT_Y,
      escCloses = true,
      style = { paddingTop = 6, paddingBottom = 6, paddingLeft = GUTTER, paddingRight = GUTTER },
      children = {
        UI.Scroll{ style = { flexGrow = 1 }, children = {
          UI.Label{ id = "warning_text", text = text, class = "text", style = { whiteSpace = "wrap" } },
        } },
        UI.Row{ style = { justifyContent = "end", marginTop = 6 }, children = {
          UI.Button{ id = "warning_ok", text = "OK", onClick = function() drop("warning") end },
        } },
      },
    }
  end)
  if not ok or not wwin then
    wwin = nil
    return false
  end
  return wwin:IsShown() or wwin:Show() == true
end

-- ---------------------------------------------------------------------------
-- Notifications (Toolbox.Notify)
-- ---------------------------------------------------------------------------
-- Tells the player about what's new since they last saw it: the guild message of the day, new
-- mail, mail about to expire, ransoms, new rewards, guild applications (all API 14). Three
-- parts, kept apart so each can grow on its own:
--   * N.SOURCES, one entry per kind: key (chat and saved-var name), label, tip, default, and
--     Check(seen, ctx) -> notice or nil, plus an optional second value to remember quietly
--     (a count going down: nothing to say). A notice is { title?, text, seen = what to remember
--     once it has been delivered }. ctx holds this check's game reads (social, notes).
--   * N.DELIVERY, how notices reach the player, by name: "window" (one Notifications window) and
--     "hud" (a HUD strip listing the latest, newest on top, hidden again after a while). Each
--     source has a `via` pref naming one (N.VIAS lists them for settings); a chat line, a sound or
--     another kind of window is a new entry here and in N.VIAS, with no change to the sources.
--   * N.Check (every tick, ShroudOnStart, and the game's social / notification callbacks): per
--     source, compare with what it last saw, gather new notices by delivery, deliver them, and
--     remember them as seen only once delivered (a window's Show can be refused: it is simply
--     tried again next tick). Sources switched off are tracked quietly, so switching one on
--     doesn't bring up old news. For N.SETTLE seconds after start or a character change, counts
--     going down are not remembered: at login they read 0 until the game has loaded them.
-- Saved var "notify" (character scope): { v = 1, sources = { [key] = { on = bool, seen = any,
-- via = "window"|"hud"|"chat", sound = bool } } }. The older "guild_motd" ({ show, seen }) is taken over once.
-- `sound`: the source's sound (`soundKey`, one of N.SOUNDS; default the "notify" chime) plays once per check
-- that delivered one of its notices; several sources arriving together play each distinct sound once.
-- The HUD's: "notify_hud" { hideAfter = seconds (0 = never), x, y } and "notify_history"
-- { v = 1, list = { { when = "HH:MM", title, text } } } (newest first, at most N.Hud.KEEP).

local N = {}
Toolbox.Notify = N

local nprefs = nil        -- this character's prefs (the saved-var scope follows the character)
-- Set when the notification prefs or the notification HUD follow another character: N.Check then syncs an
-- open settings window, whose controls still showed the previous character's values (review, 2026-10-03).
-- Not from where they reload: C.Sync reads those prefs, and could start a reload itself.
local ownerChanged = false

N.SETTLE = 30             -- seconds after start / a character change before counts can go down
N.WINDOW_ID = "toolbox_notify"

local function plural(n, one, many) return T.FormatNumber(n) .. " " .. (n == 1 and one or many) end

-- A Check for a count the game shows (unread mail, ransoms, ...): a notice when it goes up.
-- `say(total, new)` words it; new == total when nothing was seen before.
local function countCheck(field, say)
  return function(seen, ctx)
    local n = nil
    if type(ctx.notes) == "table" then n = ctx.notes[field] end
    if type(n) ~= "number" or n < 0 then return nil end
    local before = type(seen) == "number" and seen or 0
    if n < before then return nil, n end
    if n == before then return nil end
    return { text = say(n, n - before), seen = n }
  end
end

-- A Check for an on/off indicator (mail expiring, new rewards): a notice when it comes on.
local function flagCheck(field, text)
  return function(seen, ctx)
    local v = nil                            -- not `a and b or nil`: b is often false here
    if type(ctx.notes) == "table" then v = ctx.notes[field] end
    if type(v) ~= "boolean" then return nil end
    if not v then
      if seen == true then return nil, false end
      return nil
    end
    if seen == true then return nil end
    return { text = text, seen = true }
  end
end

-- The guild message to show, or nil: in a guild, not empty, and not the one already seen.
-- Leading and trailing spaces don't count as a change.
function N.NewMotd(summary, seen)
  if type(summary) ~= "table" or summary.inGuild ~= true then return nil end
  if type(summary.guildMotd) ~= "string" then return nil end
  local text = T.Trim(summary.guildMotd)
  if text == "" or text == seen then return nil end
  return text
end

-- A saved table `seen` (the gear source's { [item] = stage }), keeping string keys and values only.
local function plainStrings(t)
  local out = {}
  for k, v in pairs(t) do
    if type(k) == "string" and type(v) == "string" then out[k] = v end
  end
  return out
end

-- Friends and guild members coming online (API 18 events, not a state to compare): each event is queued
-- with a running number, and the source's "seen" is the last number delivered. The numbers restart with
-- the add-on, so these sources' `seen` isn't taken from the save (`transient`).
N.ONLINE_KEEP = 20            -- queued names per source
local online = { friends = { n = 0, list = {}, dropped = 0 }, guild = { n = 0, list = {}, dropped = 0 } }

-- From ShroudOnFriendStatusChanged / ShroudOnGuildMemberStatusChanged (core.lua): queues who came online.
function N.OnStatus(which, changes, dropped)
  local q = online[which]
  if not q then return end
  for _, c in ipairs(T.List(changes)) do
    local name = T.Field(c, "name")
    if T.Field(c, "online") == true and type(name) == "string" and name ~= "" then
      q.n = q.n + 1
      q.list[#q.list + 1] = { id = q.n, name = name }
      if #q.list > N.ONLINE_KEEP then table.remove(q.list, 1) end
    end
  end
  if type(dropped) == "number" and dropped > 0 then q.dropped = q.dropped + dropped end
  N.Check()
end

local function onlineCheck(which, title)
  return function(seen)
    local q = online[which]
    local last = type(seen) == "number" and seen or 0
    if q.n <= last then return nil end
    local names = {}
    for _, e in ipairs(q.list) do
      if e.id > last then names[#names + 1] = e.name end
    end
    local text = table.concat(names, ", ") .. " came online."
    if q.dropped > 0 then text = text .. " (And others the game didn't list.)" end
    q.dropped = 0
    return { title = title, text = text, seen = q.n }
  end
end

-- World events (API 35, the game's calendar, read only): Calls to Arms and the game masters' official events starting
-- within N.EVENT_LEAD minutes, or running when you log in, and featured community events; one notice for each date
-- (its `occurrence`) once. Read at most every N.EVENT_READ s, or when ShroudOnCalendarChanged (or, from API 38,
-- ShroudOnCalendarNowChanged: a date started or ended) says it changed (the
-- game fetches what isn't loaded: we only ask). Times are UTC seconds; T.Clock (os.time) gives now; without a clock
-- only what's running now is told. The source's `seen` = { [occurrence] = its start as text } for dates still
-- within the last N.EVENT_KEEP s (plain strings: the notification prefs keep only those).
N.EVENT_LEAD = 15
N.EVENT_READ = 30
N.EVENT_KEEP = 86400
local events = { rows = nil, now = nil, at = -math.huge, dirty = true }

function N.HasCalendar()
  return type(ShroudGetCalendarEvents) == "function" and type(ShroudGetCalendarSummary) == "function"
end

-- From ShroudOnCalendarChanged (core.lua): read again at the next check.
function N.CalendarChanged()
  events.dirty = true
  N.Check()
end

-- Whether a date is one to tell: a Call to Arms or official event, or a featured community one; not over or off.
function N.EventWanted(r)
  local source, state = T.Field(r, "source"), T.Field(r, "state")
  if state ~= "scheduled" and state ~= "running" then return false end
  if T.Field(r, "callState") == "cancelled" then return false end
  return source == "cta" or source == "official" or (source == "community" and T.Field(r, "featured") == true)
end

-- One line for a date: "Call to Arms: Defend the Keep, Today 20:00, in Ardoris" ("On now: ..." while running).
function N.EventLine(r)
  local title = T.Field(r, "title")
  if type(title) ~= "string" or title == "" then title = "An event" end
  if T.Field(r, "source") == "cta" then title = "Call to Arms: " .. title end
  local when = T.Field(r, "startsText")
  local running = T.Field(r, "state") == "running" or T.Field(r, "callState") == "active"
  local line = running and ("On now: " .. title) or title
  if not running and type(when) == "string" and when ~= "" then line = line .. ", " .. when end
  local place = T.Field(r, "location")
  if type(place) == "string" and place ~= "" then line = line .. ", in " .. place end
  return line
end

-- The dates to look at now: those starting within the lead (with a clock) and those running.
local function eventRows()
  local now = T.Clock()
  if events.rows and not events.dirty and T.Now() - events.at < N.EVENT_READ then return events.rows, events.now end
  events.dirty, events.at, events.now = false, T.Now(), now
  local rows = {}
  local okS, summary = pcall(ShroudGetCalendarSummary)
  for _, r in ipairs(T.List(okS and T.Field(summary, "happeningNow") or nil)) do rows[#rows + 1] = r end
  if now then
    local ok, list = pcall(ShroudGetCalendarEvents, now, now + N.EVENT_LEAD * 60)
    for _, r in ipairs(ok and T.List(list) or {}) do rows[#rows + 1] = r end
  end
  events.rows = rows
  return rows, now
end

function N.EventsCheck(seen)
  if not N.HasCalendar() then return nil end
  local rows, now = eventRows()
  local before = type(seen) == "table" and seen or {}
  local keep, lines, fresh, listed = {}, {}, false, {}
  for _, r in ipairs(rows) do
    local occ = T.Field(r, "occurrence")
    if type(occ) == "string" then listed[occ] = true end
  end
  for occ, start in pairs(before) do               -- dates told lately or still listed, kept so they're told once
    local n = tonumber(start)
    if listed[occ] or now == nil or (n and now - n < N.EVENT_KEEP) then keep[occ] = start end
  end
  for _, r in ipairs(rows) do
    local occ, start = T.Field(r, "occurrence"), T.Field(r, "startsUnix")
    if type(occ) == "string" and occ ~= "" and type(start) == "number" and not keep[occ] and N.EventWanted(r) then
      keep[occ] = tostring(math.floor(start))
      lines[#lines + 1] = N.EventLine(r)
      fresh = true
    end
  end
  if not fresh then
    for occ in pairs(before) do
      if not keep[occ] then return nil, keep end    -- only pruned: remembered quietly
    end
    return nil
  end
  return { title = "World events", text = table.concat(lines, "\n"), seen = keep }
end

-- /toolbox events: what's on now and next, from the calendar as loaded.
function N.EventsLines()
  if not N.HasCalendar() then return { "The world calendar needs a newer game client (Lua API 35)." } end
  local ok, summary = pcall(ShroudGetCalendarSummary)
  if not ok then return { "The calendar can't be read right now." } end
  local status = T.Field(summary, "status")
  if status == "unavailable" then return { "The calendar isn't available right now (offline, or loading in)." } end
  local lines = {}
  for _, r in ipairs(T.List(T.Field(summary, "happeningNow"))) do
    if T.Field(r, "state") ~= "cancelled" then lines[#lines + 1] = N.EventLine(r) end
  end
  local nextRow = T.Field(summary, "next")
  if nextRow ~= nil then lines[#lines + 1] = "Next: " .. N.EventLine(nextRow) end
  local fort = T.Field(summary, "stronghold")
  if fort ~= nil then
    local open = T.Field(fort, "open") == true
    lines[#lines + 1] = "Cabalist Stronghold: " .. (open and "open now." or "closed.")
  end
  if #lines == 0 then
    lines[1] = status == "loading" and "The calendar is still loading; try again in a moment." or "Nothing on now."
  end
  lines[#lines + 1] = "The game's /calendar has every date and sets reminders."
  return lines
end

N.SOURCES = {
  { key = "motd", label = "Guild message of the day", default = true,
    tip = "Your guild's message of the day, when it has changed since you last saw it",
    Check = function(seen, ctx)
      local text = N.NewMotd(ctx.social, seen)
      if not text then return nil end
      local guild = type(ctx.social.guildName) == "string" and ctx.social.guildName or ""
      return { title = guild ~= "" and (guild .. ": message of the day") or "Guild message of the day",
               text = text, seen = text }
    end },
  { key = "mail", label = "New mail", default = true, soundKey = "mail",
    tip = "When new letters arrive in your mailbox",
    Check = countCheck("unreadMail", function(total, new)
      if new == total then return "You have " .. plural(total, "unread letter", "unread letters") .. "." end
      return plural(new, "new letter", "new letters") .. " (" .. T.FormatNumber(total) .. " unread in all)."
    end) },
  { key = "expiring", label = "Mail about to expire", default = true, soundKey = "mail",
    tip = "When some of your mail is about to expire (expired mail is lost)",
    Check = flagCheck("mailExpiring", "Some of your mail is about to expire. Collect it before it's gone.") },
  { key = "ransoms", label = "Ransoms", default = true,
    tip = "When a thief holds something of yours for ransom",
    Check = countCheck("ransoms", function(total, new)
      if new == total then return "You have " .. plural(total, "ransom notice", "ransom notices") .. "." end
      return plural(new, "new ransom notice", "new ransom notices") .. " (" .. T.FormatNumber(total) .. " in all)."
    end) },
  { key = "rewards", label = "New rewards", default = true,
    tip = "When the game's new-reward indicator lights up",
    Check = flagCheck("newRewards", "You have new rewards waiting.") },
  { key = "applications", label = "Guild applications", default = true,
    tip = "When players apply to your guild (only if you may manage recruitment)",
    Check = countCheck("guildApplications", function(total, new)
      if new == total then return plural(total, "guild application is", "guild applications are") .. " waiting." end
      return plural(new, "new guild application", "new guild applications") .. " (" .. T.FormatNumber(total)
        .. " waiting)."
    end) },
  { key = "durability", label = "Gear needs repair", default = true,
    tip = "When a worn item drops below the repair threshold (Equipment bar settings), and again when it breaks",
    Check = function(seen)
      local items = T.Gear.Latest()          -- the equipment bar's reading, not a new one
      if #items == 0 then return nil end     -- not loaded (or a scene change): keep what was seen
      local notice, quiet = T.Gear.Notice(items, seen, T.Gear.Threshold())
      if notice then notice.title = "Gear needs repair" end
      return notice, quiet
    end },
  { key = "friends", label = "Friends coming online", default = true, via = "chat", transient = true,
    tip = "When a friend logs in (a chat line by default)",
    Check = onlineCheck("friends", "Friends online") },
  { key = "guild", label = "Guild members coming online", default = false, via = "chat", transient = true,
    tip = "When a member of your guild logs in (off by default: a big guild is busy)",
    Check = onlineCheck("guild", "Guild members online") },
  { key = "party", label = "Party comings and goings", default = true, via = "chat", transient = true,
    tip = "Members joining or leaving your party, or leaving and coming back to your scene; a friend or guild member"
      .. " going offline (newer game clients, Lua API 55)",
    Check = function(seen) return T.Party.EventsCheck(seen) end },
  { key = "party_alerts", label = "Party alerts", default = true, via = "hud", sound = true, soundKey = "ping",
    transient = true,
    tip = "A party member dropping below the health level you set, or a debuff you name landing on one (Settings,"
      .. " Party; the Party Toolbelt on; newer game clients, Lua API 55)",
    Active = function() return T.Party.AlertsSet() end,
    Check = function(seen) return T.Party.AlertsCheck(seen) end },
  { key = "aggro", label = "Aggro alerts", default = true, via = "hud", sound = true, soundKey = "ping",
    transient = true,
    tip = "Your target turning to you, or away from you (Settings, Toolbelt: Aggro on; newer game clients, Lua API"
      .. " 54)",
    Active = function() return T.Aggro.AlertsSet() end,
    Check = function(seen) return T.Aggro.AlertsCheck(seen) end },
  { key = "farm", label = "Farm", default = true, via = "hud", sound = true, soundKey = "ping", transient = true,
    tip = "Your crops: water due (a few minutes early: Settings, Crafting, Farm), ready to harvest, and what came due"
      .. " while you were away (the farm tracker on)",
    Active = function() return T.Farm.GetOn() and #T.Farm.Plants() > 0 end,
    Check = function(seen) return T.Farm.NotesCheck(seen) end },
  { key = "events", label = "World events starting", default = true, via = "chat",
    tip = "Calls to Arms and official events from the game's calendar, " .. N.EVENT_LEAD .. " minutes ahead",
    Check = function(seen) return N.EventsCheck(seen) end },
}

-- /toolbox events
T.AddCommand("events", "what's on in the world now and next (the game's calendar, Lua API 35)", function()
  for _, line in ipairs(N.EventsLines()) do T.Print(line) end
end)

local function sourceFor(key)
  for _, src in ipairs(N.SOURCES) do if src.key == key then return src end end
  return nil
end

-- ---------------------------------------------------------------------------
-- Delivery
-- ---------------------------------------------------------------------------

N.DELIVERY = {}
N.DELIVERY_DEFAULT = "window"
local nwin = nil

local function clearWindow()
  if not nwin then return end
  for _, src in ipairs(N.SOURCES) do nwin:Find("n_" .. src.key):SetVisible(false) end
end

-- The window's text size: the theme's until the player picks one (notify.font); headings 2 px larger.
local function titleStyle()
  local f = N.CustomFont()
  if f then return { fontSize = math.min(f + 2, T.Window.FONT_MAX) } end
  return {}
end
local function bodyStyle()
  local style = { whiteSpace = "wrap", marginTop = 2 }
  local f = N.CustomFont()
  if f then style.fontSize = f end
  return style
end

local makeNotices = nil           -- (below)
-- The Notifications window, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function buildWindow()
  local ok, err = pcall(T.BuildOrDrop, makeNotices)
  if not ok then
    nwin = nil
    error(err, 0)
  end
end
makeNotices = function()
  local sections = {}
  for _, src in ipairs(N.SOURCES) do       -- one fixed section per source, shown when it has news
    sections[#sections + 1] = UI.Column{ id = "n_" .. src.key, visible = false, style = { marginBottom = 8 },
      children = {
        UI.Label{ id = "n_" .. src.key .. "_title", text = src.label, class = "heading", style = titleStyle() },
        UI.Label{ id = "n_" .. src.key .. "_text", text = "", class = "text", style = bodyStyle() },
      } }
  end
  local compact = N.GetCompact()
  nwin = UI.Window{
    id = N.WINDOW_ID, title = "Notifications",
    compact = compact,          -- API 19: the title bar only on hover, over the content (setting: N.SetCompact)
    width = 380, height = 240, minWidth = 220, minHeight = 120,
    x = T.Window.DEFAULT_X, y = T.Window.DEFAULT_Y,
    escCloses = not compact,    -- a compact window's close button only shows on hover
    onClose = function() clearWindow() end,
    style = { paddingTop = 6, paddingBottom = 6 },
    children = {
      UI.Scroll{ style = { flexGrow = 1 }, children = {
        UI.Column{ style = { paddingLeft = GUTTER, paddingRight = GUTTER }, children = sections },
      } },
      UI.Row{ style = { justifyContent = "end", paddingRight = GUTTER, marginTop = 4 }, children = {
        UI.Button{ id = "n_ok", text = "OK", onClick = function()
          nwin:Hide()
          clearWindow()
        end },
      } },
    },
  }
end

-- "window": every notice gets its source's section in the one Notifications window (added to
-- what it already shows). True when the window is on screen.
N.DELIVERY.window = function(list)
  if not nwin then buildWindow() end
  for _, item in ipairs(list) do
    local id = "n_" .. item.source.key
    nwin:Find(id .. "_title"):SetText(item.notice.title or item.source.label)
    nwin:Find(id .. "_text"):SetText(item.notice.text)
    nwin:Find(id):SetVisible(true)
  end
  if nwin:IsShown() then return true end
  return nwin:Show() == true
end

function N.IsShown() return nwin ~= nil and nwin:IsShown() end

-- Closes and drops the window (another character, an imported setup): the notices it shows are the last
-- character's, and its compact form and text size are fixed when built (review, 2026-10-04). The next notice
-- builds it again with this character's settings.
function N.DropWindow()
  if not nwin then return end
  pcall(function() nwin:Destroy() end)
  nwin = nil
end

-- ---------------------------------------------------------------------------
-- The notification HUD (delivery "hud"): a Toolbox.Hud module
-- ---------------------------------------------------------------------------
-- A fixed pool of KEEP one-line labels in a Scroll LINES lines high, filled from `history`
-- (newest first) on every change: rows are never created per notice (element-creation cap;
-- no reorder API). A label that runs out of width ends in "..." by itself; its tooltip has the
-- whole notice. Shown when something arrives, hidden `hideAfter` seconds later (0 = never),
-- kept while the pointer is over it, and shown while settings are open so it can be placed.
-- The list stays (up to KEEP, across reloads: the owner looks back over the session), and new notices stand
-- out (owner, 2026-09-30): those that arrived since the HUD last hid are "bright", the rest "dim". With
-- hideAfter 0 (never hidden) a notice is new for NH.HIDE_DEFAULT seconds. `fresh` / `at` are kept in memory
-- only (a reload makes every notice old).

local NH = {}
N.Hud = NH
NH.FRAME_ID = "toolbox_notify_hud"
NH.HOME = { 40, 120 }
NH.KEEP = 20              -- notices kept (and rows built)
NH.LINES = 5              -- lines shown; the rest scroll
NH.WIDTH = 320            -- pixels
NH.PAD = 4
-- Room left for the Scroll's vertical scrollbar: lines as wide as the Scroll overflowed sideways
-- and showed a horizontal scrollbar (reported 2026-09-28). The bar's width isn't documented.
NH.SCROLLBAR = 16
NH.EMPTY_TEXT = "Notifications will show here, newest on top."
NH.HIDE_CHOICES = { { 0, "Never" }, { 5, "5 seconds" }, { 10, "10 seconds" }, { 20, "20 seconds" },
                    { 30, "30 seconds" }, { 60, "1 minute" } }
NH.HIDE_DEFAULT = 10

local hprefs = { hideAfter = NH.HIDE_DEFAULT }
local history = {}        -- newest first: { when, title, text }
local hudRows = {}
local rowClass = {}       -- row -> the class it has now ("text" as built, then "bright" or "dim")
local hudScroll = nil
local hudPanel = nil                  -- the shaded panel (hprefs.shade)
local hudEmpty = nil
local visibleUntil = 0
local hovered = {}
local hudShown = nil      -- NH.IsShown() at the last check, to refresh the HUD when it changes

-- Text size and line spacing: hprefs.font (T.Window.FONT_MIN..FONT_MAX) and hprefs.spacing
-- (T.Window.SPACING_MIN..SPACING_MAX), each the XP windows' when unset (as before it had its own).
function NH.GetFont() return hprefs.font or T.Window.GetFont() end
function NH.GetSpacing() return hprefs.spacing or T.Window.GetSpacing() end
local function lineHeight() return T.Window.LineHeight(NH.GetFont(), NH.GetSpacing()) end
local function rowStyle()
  return T.Window.TextStyle({ width = NH.WIDTH - NH.SCROLLBAR, whiteSpace = "nowrap", marginLeft = 0,
                              marginRight = 0 }, NH.GetFont(), NH.GetSpacing())
end
local function emptyStyle()
  return T.Window.TextStyle({ width = NH.WIDTH, whiteSpace = "nowrap", marginLeft = 0, marginRight = 0 },
                            NH.GetFont(), NH.GetSpacing())
end

local function clockText()
  local osTable = os
  local date = type(osTable) == "table" and osTable.date
  if type(date) ~= "function" then return "" end
  local ok, s = pcall(date, "%H:%M")
  return (ok and type(s) == "string") and s or ""
end

-- One notice's line and its tooltip.
function NH.Line(e)
  local when = e.when ~= "" and (e.when .. "  ") or ""
  return when .. e.title .. ": " .. e.text
end

function NH.Tooltip(e)
  return e.title .. (e.when ~= "" and (" (" .. e.when .. ")") or "") .. "\n" .. e.text
end

-- The list without the in-memory `fresh` / `at` (a reload makes every notice old).
local function saveHistory()
  local list = {}
  for i, e in ipairs(history) do list[i] = { when = e.when, title = e.title, text = e.text } end
  T.Save("notify_history", { v = 1, list = list })
end
local function saveHud() T.Save("notify_hud", hprefs) end

-- True when any source is delivered here (otherwise the HUD never shows, even in settings). A source with `Active`
-- counts only while that says it can send anything (the party alerts: set, and the Party Toolbelt on).
local function inUse()
  local p = nprefs
  if not p then return false end
  for key, sp in pairs(p.sources) do
    if sp.on and sp.via == "hud" then
      local src = sourceFor(key)
      if not (src and src.Active) or src.Active() then return true end
    end
  end
  return false
end

function NH.IsShown()
  if not inUse() and #history == 0 then return false end
  if T.Config.IsShown() then return true end           -- to place it
  if #history == 0 then return false end
  if next(hovered) then return true end
  return hprefs.hideAfter == 0 or T.Now() < visibleUntil
end

-- Puts `history` into the rows (and the scroll's height to the lines used).
-- Lines the strip shows: the list (at most NH.LINES), or the one empty-state line.
local function shownLines() return math.max(1, math.min(#history, NH.LINES)) end

function NH.Fill()
  if not hudScroll then return end
  for i = 1, NH.KEEP do
    local e = history[i]
    local row = hudRows[i]
    if e then
      row:SetText(NH.Line(e))
      row:SetTooltip(NH.Tooltip(e))
      local want = e.fresh and "bright" or "dim"
      if rowClass[i] ~= want then                -- only on a change: AddClass/RemoveClass are UI calls
        row:RemoveClass(rowClass[i] or "text")
        row:AddClass(want)
        rowClass[i] = want
      end
    end
    row:SetVisible(e ~= nil)
  end
  local empty = #history == 0             -- only seen in settings, to place the strip
  hudEmpty:SetVisible(empty)
  hudScroll:SetVisible(not empty)
  hudScroll:SetStyle{ height = shownLines() * lineHeight() }
end

local function hover(k, over)
  if over then
    hovered[k] = true
  else
    hovered[k] = nil
    if not next(hovered) then visibleUntil = T.Now() + hprefs.hideAfter end   -- a fresh wait after
  end
end

-- For Toolbox.Hud: the strip was destroyed; the HUD's refresh skips it until BuildContent runs again.
function NH.Unbuilt()
  hudScroll, hudEmpty, hudPanel = nil, nil, nil
  hudRows = {}
end

function NH.BuildContent()
  hudRows, rowClass = {}, {}
  local rows = {}
  for i = 1, NH.KEEP do
    hudRows[i] = UI.Label{ id = "nh_" .. i, text = "", class = "text", visible = false,
      style = rowStyle(),
      onHover = function(_, over) hover("row" .. i, over) end }
    rows[i] = hudRows[i]
  end
  hudScroll = UI.Scroll{ id = "nh_scroll", style = { width = NH.WIDTH, height = lineHeight() },
    children = { UI.Column{ children = rows } } }
  hudEmpty = UI.Label{ id = "nh_empty", text = NH.EMPTY_TEXT, class = "dim", visible = false,
    style = emptyStyle() }
  hudPanel = UI.Column{ id = "nh_panel", style = { padding = NH.PAD, borderRadius = 3,
      backgroundColor = T.ShadeColor(NH.GetShade()) },
    onHover = function(_, over) hover("panel", over) end, children = { hudEmpty, hudScroll } }
  NH.Fill()
  return hudPanel
end

function NH.ContentSize()
  return NH.WIDTH + 2 * NH.PAD, shownLines() * lineHeight() + 2 * NH.PAD
end

function NH.GetSavedPosition() return hprefs.x, hprefs.y end
function NH.SavePosition(x, y)
  if x ~= hprefs.x or y ~= hprefs.y then
    hprefs.x, hprefs.y = x, y
    saveHud()
  end
end

local hudMover = T.Hud.MoverFor("notify", NH.HOME)
NH.GetPosition, NH.MoveTo, NH.Nudge, NH.ResetPosition = hudMover.Get, hudMover.MoveTo, hudMover.Nudge, hudMover.Reset

-- Shows or hides the strip when that should change (from N.Check, every tick).
function NH.Tick()
  NH.FollowCharacter()
  local shown = NH.IsShown()
  -- new notices turn old when the HUD hides (or, never hidden, after NH.HIDE_DEFAULT seconds)
  local aged = false
  for _, e in ipairs(history) do
    if e.fresh and ((hprefs.hideAfter ~= 0 and hudShown == true and not shown)
        or (hprefs.hideAfter == 0 and T.Now() - (e.at or 0) >= NH.HIDE_DEFAULT)) then
      e.fresh, aged = false, true
    end
  end
  if aged then NH.Fill() end
  if shown ~= hudShown then
    hudShown = shown
    T.Hud.Refresh()
  end
end

-- "hud": each notice goes on top of the list; the HUD shows for hideAfter seconds.
-- "chat": each notice as a chat line, "Title: text". Always delivered.
N.DELIVERY.chat = function(list)
  for _, item in ipairs(list) do
    T.Print((item.notice.title or item.source.label) .. ": " .. item.notice.text)
  end
  return true
end

-- "banner" (API 60, ShroudShowNotice; owner, 2026-12-07): the game's center-screen banner, over every window, as
-- "Toolbox: Title: text" (several notices of one check in one line, "; " between; the game cuts it at 200). The game
-- takes one an add-on every 10 s and none while another add-on's is up: a refusal is tried again next check (not
-- seen yet); with add-on windows hidden (/lua hideui) the line goes to chat. Offered only where it exists.
N.BANNER_MAX = 200
N.BANNER_SECONDS = 8
function N.HasBanner() return type(ShroudShowNotice) == "function" end
N.DELIVERY.banner = function(list)
  if not N.HasBanner() then return false end
  local parts = {}
  for _, item in ipairs(list) do
    parts[#parts + 1] = (item.notice.title or item.source.label) .. ": " .. item.notice.text
  end
  local line = table.concat(parts, "; ")
  local ok, shown, why = pcall(ShroudShowNotice, line, N.BANNER_SECONDS)
  if ok and shown then return true end
  if ok and (why == "hidden" or why == "empty") then        -- the player hid add-on windows: chat says it
    if why == "hidden" then N.DELIVERY.chat(list) end
    return true
  end
  return false                                             -- busy, tooSoon, unavailable: next check
end

N.DELIVERY.hud = function(list)
  NH.FollowCharacter()                 -- into this character's list
  for _, item in ipairs(list) do
    table.insert(history, 1, { when = clockText(), title = item.notice.title or item.source.label,
                               text = item.notice.text, fresh = true, at = T.Now() })
  end
  for i = #history, NH.KEEP + 1, -1 do history[i] = nil end
  saveHistory()
  visibleUntil = T.Now() + hprefs.hideAfter
  NH.Fill()
  hudShown = nil                         -- refit and show now
  NH.Tick()
  return true
end

-- Loads the HUD's settings and history for the character playing now (character-scope saved vars).
local hudFor = nil        -- the character they were loaded for
local function loadHud()
  hudFor = T.PlayerName()
  local saved = T.ReadSaved("notify_hud")
  hprefs = { hideAfter = NH.HIDE_DEFAULT }
  if type(saved) == "table" then
    for _, c in ipairs(NH.HIDE_CHOICES) do if saved.hideAfter == c[1] then hprefs.hideAfter = c[1] end end
    if type(saved.x) == "number" and type(saved.y) == "number" then hprefs.x, hprefs.y = saved.x, saved.y end
    if type(saved.shade) == "number" then hprefs.shade = T.ShadeOf(saved.shade) end
    local f = saved.font
    if type(f) == "number" and f >= T.Window.FONT_MIN and f <= T.Window.FONT_MAX then hprefs.font = math.floor(f) end
    local sp = saved.spacing
    if type(sp) == "number" and sp >= T.Window.SPACING_MIN and sp <= T.Window.SPACING_MAX then
      hprefs.spacing = math.floor(sp)
    end
  end
  history = {}
  local h = T.ReadSaved("notify_history")
  if type(h) == "table" and h.v == 1 and type(h.list) == "table" then
    for _, e in ipairs(h.list) do
      if type(e) == "table" and type(e.title) == "string" and type(e.text) == "string" and #history < NH.KEEP then
        history[#history + 1] = { when = type(e.when) == "string" and e.when or "", title = e.title, text = e.text }
      end
    end
  end
  visibleUntil, hovered, hudShown = 0, {}, nil
end

function NH.Init()
  loadHud()
  T.Hud.Register("notify", NH)
end

-- Another character now (logged in without a reload): its own list and settings, as the notification
-- preferences do (review, 2026-10-03: the previous character's rows showed and were saved into the new one's
-- history). Applied in place: the rows refilled, the text restyled, the strip moved to its saved place.
function NH.FollowCharacter()
  local who = T.PlayerName()
  if who == hudFor or type(who) ~= "string" or who == "" or who == "none" or who == "INVALID" then return end
  loadHud()
  ownerChanged = true
  NH.ApplyText()                       -- also refills the rows and re-fits the strip
  if hudPanel then T.SetStyle(hudPanel, { backgroundColor = T.ShadeColor(NH.GetShade()) }) end
  -- Its own place if it has one; else it stays where it is (owner, 2026-10-03: sent back to the top-left corner
  -- on switching account), and Toolbox.Hud's tick saves that place as this character's.
  if hprefs.x and hprefs.y then NH.MoveTo(hprefs.x, hprefs.y) end
end

function NH.GetHideAfter() return hprefs.hideAfter end

-- The background shade (0..T.SHADE_MAX %; owner, 2026-10-15: 60 before, now every strip's default), set in place.
function NH.GetShade() return T.ShadeOf(hprefs.shade) end
function NH.SetShade(n)
  if type(n) ~= "number" or T.ShadeOf(n) ~= n then return false end
  hprefs.shade = n
  saveHud()
  if hudPanel then T.SetStyle(hudPanel, { backgroundColor = T.ShadeColor(n) }) end
  T.Config.Sync()
  return true
end

-- Re-applies the text size and line height in place (a slider fires many changes: never rebuilt).
function NH.ApplyText()
  if not hudScroll then return end
  local row = rowStyle()
  for i = 1, NH.KEEP do hudRows[i]:SetStyle(row) end
  hudEmpty:SetStyle(emptyStyle())
  NH.Fill()
  T.Hud.Refresh()                     -- re-fit the strip
end

-- The line spacing (T.Window.SPACING_MIN..SPACING_MAX). Returns false when out of range.
function NH.SetSpacing(n)
  local W = T.Window
  if type(n) ~= "number" or n ~= math.floor(n) or n < W.SPACING_MIN or n > W.SPACING_MAX then return false end
  if n == hprefs.spacing then return true end
  hprefs.spacing = n
  saveHud()
  NH.ApplyText()
  T.Config.Sync()
  return true
end

-- The text size (T.Window.FONT_MIN..FONT_MAX). Returns false when out of range.
function NH.SetFont(n)
  local W = T.Window
  if type(n) ~= "number" or n ~= math.floor(n) or n < W.FONT_MIN or n > W.FONT_MAX then return false end
  if n == hprefs.font then return true end
  hprefs.font = n
  saveHud()
  NH.ApplyText()
  T.Config.Sync()
  return true
end

-- Seconds, one of NH.HIDE_CHOICES (0 = never). Returns false for anything else.
function NH.SetHideAfter(seconds)
  local ok = false
  for _, c in ipairs(NH.HIDE_CHOICES) do if c[1] == seconds then ok = true end end
  if not ok then return false end
  hprefs.hideAfter = seconds
  saveHud()
  NH.Tick()
  T.Config.Sync()
  return true
end

function NH.HideLabel(seconds)
  for _, c in ipairs(NH.HIDE_CHOICES) do if c[1] == seconds then return c[2] end end
  return nil
end

function NH.Clear()
  history = {}
  saveHistory()
  NH.Fill()
  hudShown = nil
  NH.Tick()
end

function NH.Count() return #history end

-- ---------------------------------------------------------------------------
-- Prefs and the check loop
-- ---------------------------------------------------------------------------

local nprefsFor = nil     -- the player name they were loaded for

-- Read again at the next use (an imported setup replaced them on disk).
function N.ForgetPrefs()
  nprefs, nprefsFor = nil, nil
end

local settleUntil = 0

local function save()
  T.Save("notify", nprefs)
  T.unflushed = true      -- written to disk with the session's periodic flush
end

local function prefsNow()
  local name = T.PlayerName()
  if nprefs ~= nil and nprefsFor == name then return nprefs end
  if nprefs ~= nil then ownerChanged = true end   -- another character (not the first load)
  nprefsFor = name
  settleUntil = T.Now() + N.SETTLE
  local saved = T.ReadSaved("notify")
  local stored = type(saved) == "table" and saved.v == 1 and type(saved.sources) == "table" and saved.sources or {}
  if type(saved) ~= "table" then
    local old = T.ReadSaved("guild_motd")       -- before notifications, the guild message had its own
    if type(old) == "table" then
      stored = { motd = { on = old.show ~= false, seen = type(old.seen) == "string" and old.seen or "" } }
    end
  end
  nprefs = { v = 1, sources = {}, compact = type(saved) == "table" and saved.compact == true }
  local f = type(saved) == "table" and saved.font
  if type(f) == "number" and f >= T.Window.FONT_MIN and f <= T.Window.FONT_MAX then nprefs.font = math.floor(f) end
  for _, src in ipairs(N.SOURCES) do
    local s = type(stored[src.key]) == "table" and stored[src.key] or {}
    -- a source may pick its own default sound (skill level changes: skills.lua's celebration), and have it on
    -- (`sound`: the party alerts)
    local sp = { on = src.default, via = src.via or N.DELIVERY_DEFAULT, sound = src.sound == true,
                 soundKey = src.soundKey or "notify" }
    if type(s.on) == "boolean" then sp.on = s.on end
    if type(s.sound) == "boolean" then sp.sound = s.sound end
    -- a saved choice, unless it's the chime with the sound off: the default before the source had its own (mail,
    -- 2026-10-08), never heard, so it gets the new one
    if N.SoundLabel(s.soundKey) and not (s.soundKey == "notify" and s.sound ~= true and src.soundKey) then
      sp.soundKey = s.soundKey
    end
    if type(s.via) == "string" and N.DELIVERY[s.via] and (not src.vias or N.Allows(src.key, s.via)) then
      sp.via = s.via
    end
    if src.transient then
      sp.seen = nil                          -- event numbers restart with the add-on
    elseif type(s.seen) == "table" then
      sp.seen = plainStrings(s.seen)
    elseif s.seen ~= nil then
      sp.seen = s.seen
    end
    nprefs.sources[src.key] = sp
  end
  return nprefs
end

-- What the sources read this check, once. The guild message comes from its own getter when the client
-- has it (API 18: "" outside a guild), else from the social summary; `guildSocial` is reused (every tick).
-- The readings are kept (owner's /toolbox perf, 2026-10-14: the tick's 5-second notification poll was near 12
-- hitches a minute): read again when `fresh` (the game's change callbacks, start, the first minute's polling) or
-- after N.CONTEXT_EVERY s; the time-based sources (expiring buffs, events) still check every poll.
N.CONTEXT_EVERY = 60
local guildSocial = {}
local ctxKept, ctxAt = nil, -math.huge
local function context(fresh)
  if ctxKept and not fresh and T.Now() - ctxAt < N.CONTEXT_EVERY then return ctxKept end
  local ctx = {}
  ctxKept, ctxAt = ctx, T.Now()
  local ok, social = pcall(ShroudGetSocialSummary)
  if ok and type(social) == "table" then ctx.social = social end
  if type(ShroudGetGuildMotd) == "function" then
    local okMotd, motd = pcall(ShroudGetGuildMotd)
    if okMotd and type(motd) == "string" then
      guildSocial.guildMotd = motd
      guildSocial.inGuild = (ctx.social ~= nil and ctx.social.inGuild == true) or motd ~= ""
      guildSocial.guildName = ctx.social ~= nil and ctx.social.guildName or ""
      ctx.social = guildSocial
    end
  end
  local ok2, notes = pcall(ShroudGetNotifications)
  if ok2 and type(notes) == "table" then ctx.notes = notes end
  return ctx
end

-- Hands each delivery its notices; remembers them as seen once delivered. Returns true if any.
-- `withSound`: play the notification sound once if a delivered source asks for it.
local playList = {}              -- reused: the distinct sounds this check plays
local function deliver(byVia, withSound)
  local p, any = nprefs, false
  for i = #playList, 1, -1 do playList[i] = nil end
  for via, list in pairs(byVia) do
    local ok, done = pcall(N.DELIVERY[via], list)
    if ok and done then
      for _, item in ipairs(list) do
        local sp = p.sources[item.source.key]
        sp.seen = item.notice.seen
        if sp.sound then
          local key, dup = item.notice.soundKey or sp.soundKey or "notify", false   -- a notice may pick its own
          for _, k in ipairs(playList) do if k == key then dup = true end end
          if not dup then playList[#playList + 1] = key end
        end
      end
      any = true
    end
  end
  if withSound then
    for _, key in ipairs(playList) do T.Sounds.Play(key) end
  end
  return any
end

-- `fresh`: read the game's social summary, guild message and notification counts again now (a change callback).
function N.Check(fresh)
  local p = prefsNow()
  local ctx = context(fresh or ownerChanged)
  local settling = T.Now() < settleUntil
  local byVia, changed = {}, false
  for _, src in ipairs(N.SOURCES) do
    local sp = p.sources[src.key]
    local ok, notice, quiet = pcall(src.Check, sp.seen, ctx)
    if ok and notice and sp.on then
      local via = N.Allows(src.key, sp.via) and sp.via or (src.via or N.DELIVERY_DEFAULT)
      byVia[via] = byVia[via] or {}
      local list = byVia[via]
      list[#list + 1] = { source = src, notice = notice }
    elseif ok and notice then                  -- switched off: keep up quietly
      sp.seen, changed = notice.seen, true
    elseif ok and quiet ~= nil and not settling then
      sp.seen, changed = quiet, true
    end
  end
  if deliver(byVia, true) then changed = true end
  if changed then save() end
  NH.Tick()
  if ownerChanged then
    ownerChanged = false
    T.Config.Sync()                      -- an open settings window shows this character's values
  end
end

-- Shows a source's current state (or every enabled one's), new or not. Returns how many showed.
function N.ShowCurrent(key)
  local p = prefsNow()
  local ctx = context()
  local byVia, n = {}, 0
  for _, src in ipairs(N.SOURCES) do
    if (key and src.key == key) or (not key and p.sources[src.key].on) then
      local ok, notice = pcall(src.Check, nil, ctx)
      if ok and notice then
        local via = p.sources[src.key].via
        byVia[via] = byVia[via] or {}
        local list = byVia[via]
        list[#list + 1] = { source = src, notice = notice }
        n = n + 1
      end
    end
  end
  if n > 0 then
    if deliver(byVia) then
      save()
    else
      T.Print("The notifications window can't open right now; try again in a few seconds.")
    end
  end
  return n
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

-- The launcher's Notifications button (owner, 2026-10-10): closes the window, or shows every switched-on source's
-- news in it, wherever that source usually goes. False when there was nothing to show or it couldn't open.
function N.ToggleWindow()
  if N.IsShown() then
    nwin:Hide()
    clearWindow()
    return true
  end
  local p, ctx, list = prefsNow(), context(), {}
  for _, src in ipairs(N.SOURCES) do
    if p.sources[src.key].on then
      local ok, notice = pcall(src.Check, nil, ctx)
      if ok and notice then list[#list + 1] = { source = src, notice = notice } end
    end
  end
  if #list == 0 then
    T.Print("No notifications right now.")
    return false
  end
  if not N.DELIVERY.window(list) then
    T.Print("The notifications window can't open right now; try again in a few seconds.")
    return false
  end
  return true
end

function N.Sources() return N.SOURCES end

function N.Label(key)
  local src = sourceFor(key)
  return src and src.label or nil
end

function N.IsOn(key)
  local sp = prefsNow().sources[key]
  return sp ~= nil and sp.on == true
end

-- Returns false for an unknown key.
function N.SetOn(key, on)
  local sp = prefsNow().sources[key]
  if not sp then return false end
  sp.on = on == true
  save()
  T.Config.Sync()
  return true
end

-- The Notifications window as a compact window (API 19: its title bar shows only on hover) or a normal
-- one. A window's fields are fixed when it's made, so it is rebuilt, keeping what it shows.
function N.GetCompact() return prefsNow().compact == true end

function N.SetCompact(on)
  local p = prefsNow()
  on = on == true
  if on == (p.compact == true) then return end
  p.compact = on
  save()
  if nwin then
    local open = nwin:IsShown()
    local kept = {}
    for _, src in ipairs(N.SOURCES) do
      local sec = nwin:Find("n_" .. src.key)
      if sec and sec:IsVisible() then
        -- GetText: in game an element is a game object, its fields unreadable (found 2026-09-30)
        kept[#kept + 1] = { key = src.key, title = nwin:Find("n_" .. src.key .. "_title"):GetText(),
                            text = nwin:Find("n_" .. src.key .. "_text"):GetText() }
      end
    end
    pcall(function() nwin:Destroy() end)
    nwin = nil
    buildWindow()
    for _, k in ipairs(kept) do
      nwin:Find("n_" .. k.key .. "_title"):SetText(k.title)
      nwin:Find("n_" .. k.key .. "_text"):SetText(k.text)
      nwin:Find("n_" .. k.key):SetVisible(true)
    end
    if open then nwin:Show() end
  end
  T.Config.Sync()
end

-- The Notifications window's text size: the one picked, or nil (the theme's).
function N.CustomFont() return prefsNow().font end

-- For the slider: the size picked, else T.Window.FONT_DEFAULT.
function N.GetFont() return N.CustomFont() or T.Window.FONT_DEFAULT end

-- Sets it (T.Window.FONT_MIN..FONT_MAX) in place. Returns false when out of range.
function N.SetFont(n)
  local W = T.Window
  if type(n) ~= "number" or n ~= math.floor(n) or n < W.FONT_MIN or n > W.FONT_MAX then return false end
  local p = prefsNow()
  if n == p.font then return true end
  p.font = n
  save()
  if nwin then
    local title, body = titleStyle(), bodyStyle()
    for _, src in ipairs(N.SOURCES) do
      nwin:Find("n_" .. src.key .. "_title"):SetStyle(title)
      nwin:Find("n_" .. src.key .. "_text"):SetStyle(body)
    end
  end
  T.Config.Sync()
  return true
end

-- The deliveries, in the order settings offer them: { name, label }.
N.VIAS = { { "window", "Window" }, { "hud", "HUD" }, { "chat", "Chat" }, { "banner", "Banner" } }
N.SOUND_SUFFIX = " + sound"

-- The settings dropdown's choices: each delivery, and each with the sound ("Window + sound").
-- Whether source `key` may be delivered `via` (a source's `vias` limits it: the skill level changes go to the
-- HUD only, never a window to close; owner, 2026-10-02).
function N.Allows(key, via)
  if not N.DELIVERY[via] then return false end
  if via == "banner" and not N.HasBanner() then return false end   -- API 60
  local src = sourceFor(key)
  if not src or not src.vias then return src ~= nil end
  for _, v in ipairs(src.vias) do if v == via then return true end end
  return false
end

-- "the notification HUD" / "in the HUD or in chat": where source `key` can go, for chat.
function N.AllowedText(key)
  local out = {}
  for _, v in ipairs(N.VIAS) do
    if N.Allows(key, v[1]) then out[#out + 1] = "via " .. v[1] end
  end
  return table.concat(out, " or ")
end

-- The settings dropdown's choices: each delivery (the ones source `key` allows, when given), and each with the
-- sound ("Window + sound").
function N.Choices(key)
  local out = {}
  for _, v in ipairs(N.VIAS) do
    if key == nil or N.Allows(key, v[1]) then
      out[#out + 1] = v[2]
      out[#out + 1] = v[2] .. N.SOUND_SUFFIX
    end
  end
  return out
end

function N.ChoiceLabel(key)
  local label = N.ViaLabel(N.GetVia(key)) or N.VIAS[1][2]
  if N.GetSound(key) then label = label .. N.SOUND_SUFFIX end
  return label
end

-- A choice back to (via, sound), or nil for an unknown label.
function N.ParseChoice(label)
  if type(label) ~= "string" then return nil end
  local sound = label:sub(-#N.SOUND_SUFFIX) == N.SOUND_SUFFIX
  local base = sound and label:sub(1, #label - #N.SOUND_SUFFIX) or label
  for _, v in ipairs(N.VIAS) do
    if v[2] == base then return v[1], sound end
  end
  return nil
end

-- The sounds a notification can play, in the order settings offer them: { sound key, label }.
N.SOUNDS = { { "notify", "Chime" }, { "ping", "Ping" }, { "tap", "Tap" }, { "mail", "Doorbell" },
             { "buff_expiring", "Bell" }, { "debuff_landed", "Low notes" } }

function N.SoundLabel(soundKey)
  for _, s in ipairs(N.SOUNDS) do if s[1] == soundKey then return s[2] end end
  return nil
end

function N.SoundLabels()
  local out = {}
  for i, s in ipairs(N.SOUNDS) do out[i] = s[2] end
  return out
end

function N.GetSoundKey(key)
  local sp = prefsNow().sources[key]
  return sp and sp.soundKey or "notify"
end

-- Which sound a source plays (by N.SOUNDS key or label, any case). Returns false for an unknown one.
function N.SetSoundKey(key, which)
  local sp = prefsNow().sources[key]
  if not sp or type(which) ~= "string" then return false end
  local found = nil
  for _, s in ipairs(N.SOUNDS) do
    if s[1] == which or s[2]:lower() == which:lower() then found = s[1] end
  end
  if not found then return false end
  sp.soundKey = found
  save()
  T.Config.Sync()
  return true
end

function N.GetSound(key)
  local sp = prefsNow().sources[key]
  return sp ~= nil and sp.sound == true
end

-- Plays the notification sound with a source's notices, or not. Returns false for an unknown key.
function N.SetSound(key, on)
  local sp = prefsNow().sources[key]
  if not sp then return false end
  sp.sound = on == true
  save()
  T.Config.Sync()
  return true
end

function N.ViaLabel(via)
  for _, v in ipairs(N.VIAS) do if v[1] == via then return v[2] end end
  return nil
end

-- The delivery a source uses ("window" or "hud").
-- A saved "banner" on a client without it reads as the source's default (kept for a client with it).
function N.GetVia(key)
  local sp = prefsNow().sources[key]
  if sp and N.Allows(key, sp.via) then return sp.via end
  local src = sourceFor(key)
  return src and src.via or N.DELIVERY_DEFAULT
end

-- Sends a source's notices another way (a key from N.DELIVERY). Returns false if unknown.
function N.SetVia(key, via)
  local sp = prefsNow().sources[key]
  if not sp or not N.Allows(key, via) then return false end
  sp.via = via
  save()
  NH.Tick()
  T.Config.Sync()
  return true
end
