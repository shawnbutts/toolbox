Toolbox beta: testing guide
===========================

Thanks for testing Toolbox! It's a Shroud of the Avatar add-on. Its headline is the Toolbelt: your
buffs and debuffs, health, focus and Vigor, food and potions, gear needing repair and your target in one
strip you can put anywhere. Around it: XP windows, today's loot, crafting and gathering, a combat stats HUD and
notifications. New in 2.2.0: Find dry plants and Find ripe plants (your compass and an arrow lead you to each one),
harvest yields (what each plant gives you), and buff grouping that follows the game's own setting. New in 2.1.0:
the farm tracker handles large farms (thousands of plants, bulk planting and
watering). New in 2.0.0: a farm tracker (your crops, reminders before they need water, and a Farm HUD of the next
jobs), bar styles for the health bars, notifications on the game's center-screen banner, item card prices and a
button to lock or unlock the HUD. This is a beta: please tell us what breaks.

2.0.0 and later need the current game client (Lua API 65; /tbx api prints yours): the add-on manager won't offer it to an
older one. Everything that used to say "needs a newer game client" is simply there.

To install it, follow INSTALL.txt (in the same zip): the "Installing by hand" part.


1. Getting started
------------------

  /tbx            open or close the settings window (tick what you want on screen)
  /tbx help       open the Docs window: a guide to every feature, option and command
  /tbx commands   list every command in chat
  /tbx version    the version and build you have (please include it in reports), plus what changed

/toolbox works everywhere /tbx does.

The settings window's "Settings" dropdown picks a part to set up. It opens on the first:
  * General: the text size and line spacing every window and strip uses.
  * Toolbelt: show it, and put the health bars, consumables bar and equipment bar Off, on their own
    strip, or In Toolbelt. The quickest way to get started.
  * XP & Loot: session time, pools, XP in the last hour; gold, kills and XP since midnight. Each
    can be hidden, a window or a HUD strip. Hover them for XP Detailed / Loot Tracker.
  * Crafting: the crafting planner and the Crafting Planner HUD.
  * Buffs, Consumables & gear, Health bars, Combat, Skill activity: the HUD strips.
  * Map & location: the location strip, map overlays, the auto map, loot runs and your last death.
  * Notifications: what's new since you last looked (guild message, mail, rewards, gear to repair...).
  * Sounds: alert volume and sound files.
  * HUD layout: every strip's position.
  * Menu, setups, backup & reset: the menu's options (below); copy another character's setup (Import),
    save yours under a name (Export); backups of your settings (Back up now, Restore); and Reset all
    settings.
The search box at the top finds any setting by a word in it.
Options that do nothing while their part is off are greyed out.

Moving the HUD strips: drag the small grip at a strip's top-left corner. If you can't see the grip,
untick "Lock HUD Positions" (Options > Interface, or your portrait's menu). Or use the
Position buttons in settings (HUD layout), or e.g.  /tbx buffs move 600 40

Shortcut: Ctrl+; opens the settings. You can change it in the add-on manager, on Toolbox's
row under "Keys".

The menu: the column of gold buttons at the top left opens any Toolbox window with one click (XP,
XP Detailed, Today, Loot Tracker, Crafting planner, Combat Detailed, Notifications, Location, Farm, Docs,
Settings); a button is bright
while its window is open. Change it or switch it off under Menu, setups, backup & reset, or /tbx menu.


2. What to try
--------------

Anything you like, but especially what's new in this version (/tbx version lists it all):
In 2.2.0:
  * Find dry plants: in a field with a few plants needing water, click Find dry in the Farm window (or the
    drop icon on the Farm HUD's title line). Does the compass point at the nearest, the Farm HUD's arrow point
    the way and flash green within 3 meters, and does it move on as you water each one?
  * Find ripe plants: the same with Find ripe (or the wheat icon) for plants ready to harvest.
  * Harvest yields: harvest a few plants. Does chat say what the harvest gave, and does the Farm window's
    Yields view list the average per plant, by kind? Reset (click twice) clears a kind.
  * A crop growing at two speeds in one place (a greenhouse and outdoors): one row each, "(x2)" on the faster.
  * Buff grouping: Settings, Buffs, Group buffs lasting longer than is Same as the game. Change the game's
    own "stack buffs lasting longer than" option: does the buff bar follow it?
In 2.1.0:
  * A large farm: bulk plant a field. Does chat say "Farm: planted 400 ..." once, and does the Farm window
    list them all? Bulk water them: one reminder for the lot when they next need water. Plants from 2.0.0
    should still be listed after the update.
In 2.0.0:
  * The farm tracker (the menu's sprout button, or Settings, Crafting). Plant or water at your planter, or
    click Add planters near me in the Farm window: are your crops listed by place, with when each needs
    water or is ready? A neighbor's planters shouldn't be.
  * The Farm notification (Settings, Crafting, Remind me): a line before a crop needs water, when one is
    ready, and on login what came due while you were away.
  * The Farm HUD (Settings, Crafting, Show the Farm HUD while something is due): does it show only when
    a crop needs water, is ready or comes due, and go once everything is done?
  * Bar styles (Settings, Health bars or General: Bar style): your health bars, your target's and your
    pet's in Glossy, Glass, Soft, Satin, Raised or Sunken.
  * Notifications on the game's banner (Settings, Notifications: Banner in the dropdown beside one).
  * Loot values: items still in your bags take their item card's price, in any language.
  * Settings, HUD layout: Unlock the HUD / Lock the HUD.
  * The skill strip's gold square between the arrows: sets a skill to not training.
  * Docs open beside Map overlays or the crafting planner.
In 1.12.0:
  * The pet strip (Settings, Health bars, Pet). With a pet out: its name, health and effects as big icons.
    Click Pet Speed, Pet Strength or Pet Taunting Training: is it dismissed? Others should say they can't.
  * Combat Detailed: fight with a pet. Is "Your pet" one bar among your skills, its skills on hover?
  * The skill strip (Settings, Skill activity): Show a skill on, The game's tracked skills. Does it follow
    the game's skill column as you close a row or the game adds one? Track and Untrack a skill there.
  * The Loot Tracker's Looted view: loot a few things. Under Items looted, does "By kind" add them up?
  * Loot runs: end a few runs (Reset). The Runs view lists up to 20 with a totals line under them.
  * The location strip: an arrow before the facing line, turning as you do (it can be hidden on the
    Map & location page).
  * Lock and unlock the HUD (Lock HUD Positions): the strips' grip room opens and closes, and nothing
    on a strip slides.
  * /tbx farm probe over your crops, for a farming helper to come: tell us what it shows.
In 1.11.0 (Lua API 51 to 54):
  * Aggro (Settings, Toolbelt: Aggro, In Toolbelt or Own strip). In a group fight: does the line say who
    the target is on and who is next ("On you; next phil 82%")? Hover it for the whole list. Pull aggro
    off someone: a ping and a line on the notification HUD. In a party, the Party Toolbelt puts "> "
    before the name of the member your target is attacking.
  * XP Detailed: train a skill a while. Does the Spent line grow as your pool goes down? Pause and Resume
    skills, and die once: /tbx xp debug prints the numbers behind it.
  * Share a map overlay (the Map overlays window, Share row): Export, then give the file to a friend, or
    try it yourself on another character: put it in Toolbox's data folder (Folder opens it), pick it in
    the list and Import. It goes to its own scene from wherever you are.
  * Take a setup to another computer (Settings, Menu, setups, backup & reset: Save to a file). Copy the
    file into the data folder there: is it listed under Setups to import?
  * Loot runs to a file (the Loot Tracker's Runs view: Save runs to a file). Save twice: the second time
    should say no new runs were added.
  * Quest items in the Loot Tracker read "quest" and get no price from SotANET.
  * The skill strip has two markers now, train and unlearn (the game retired Maintain). A pause made with
    Maintain should still resume.
In 1.10.0 (Lua API 55):
  * The Party Toolbelt (Settings, Party: Show the Party Toolbelt). Join a party: a row per member with
    their health and focus bars and health in percent. Does the lowest's name turn red, a member in
    another scene dim, and one out of reach (30 m by default) fade a little? Try the Order list, "Only
    during combat" and "Include yourself", and a party member dying.
  * Their effects: every debuff on a member, and the buffs you add to Watched buffs (with "Only the
    watched buffs you cast", just yours). Do the sweeps count down with the game's?
  * Party alerts (Settings, Party, Alerts): a member below the health you set, or a debuff you name
    landing on one: a ping and a line on the notification HUD.
  * Comings and goings (Settings, Notifications): who joins or leaves the party, leaves your scene or
    comes back; a friend or guild member going offline or back online.
  * Combat Detailed's Party section: each member's damage and healing, for the fight or the session;
    hover one for the damage they took and the last hits before their last death.
  * The crafting planner (the menu's Plan button): find a recipe you're short of materials for. Anything
    one of your recipes makes has an I'll craft tick; tick it and the shopping list and build order
    should go down to raw materials. No recipe book is read any more: does the game stay smooth?
  * Market prices in the planner (Settings, Crafting: Market prices; Internet on for Toolbox in the add-on
    manager; on already if the Loot Tracker's estimated values are): a line under the plan with Estimated
    Buy, the materials used, Estimated Sell and the profit, and a price on each shopping list item. Do the numbers look sensible next to SotANET's?
  * The target (Settings, Toolbelt): with Show the target's name on, is a hostile creature's name in the
    color the game gives its difficulty? And Target effects' "Only mine (what you cast)".
  * Dropdowns (the Loot Tracker's Show list, any settings page): wide enough for their longest choice?
Earlier:
In 1.9.1:
  * Log out (Exit to Menu) and back in: nothing in chat at the login screen about "Could not save", and
    your XP session, Today's stats, buff timers and the auto map's newest marks are all still there.
    Type /lua reload at the login screen too: no "Could not save" lines and no "New: the menu" line.
  * Switch to another character without quitting: each keeps its own settings and places.
  * The crafting planner: open its Show and Crafts lists. Are they wide enough, with no stray "Vertical"?
  * Sounds: a new character starts with every sound at 0% (Settings, Sounds). Raise one and Test it; on a
    fresh install, does it play without a /lua reload? Your existing characters should sound as before.
  * /tbx perf at a busy spot: below 30 frames a second it adds a line saying what the numbers mean.
In 1.9.0:
  * The crafting planner (/tbx plan, or the menu's Plan button): find a recipe, pick how many crafts,
    and check the shopping list against your bags. Try a recipe with a material choice (Metal Sheet...)
    and its "I'll craft" ticks.
  * The Crafting Planner HUD (the planner's bottom button, or /tbx plan hud): gather what's listed, then
    craft through the build order. Does every line tick off, and does it play the fanfare at the end?
  * The location strip's overlay line (Map: ...): step through the overlays with its arrows.
  * Auto map, fights: kill a few creatures in an adventure area. Do they show on the map by name and in
    Fights? Towns shouldn't mark anything unless you switch it on there.
  * Back up now and Restore (Settings, Menu, setups, backup & reset), on a game client with backups.
  * Background shade: every HUD strip has its own slider now.
  * The target's name (Settings, Toolbelt: Show the target's name), mirrored too: do the target's bars
    stay level with yours?
Earlier betas:
  * Beta 9 could be switched off by the game a few seconds after start when an effect longer than a day
    was up (Obsidian potions: 7 days). With one up now: no errors in chat, and a still sweep about the
    right size for the time left?
  * Sweeps now sit inside the icons, centred, instead of hanging over their edges. Look at buff,
    consumable and target icons, at a couple of icon sizes (settings, Buffs: Icon size).
  * The Notifications page says where each notification's sound is picked (the Sounds page).
From beta 9:
  * Sweeps on buffs, consumables and target effects are now the game's own cooldown wedge, run by the
    game: smooth and level with the game's buff bar. Compare them for a minute, including buffs cast
    before you logged in. Does a buff's wedge turn red when its expiry alert sounds, and back after a
    recast?
  * Health and focus bars read the game's own values and maximums: do they match the game's bars while
    you take damage?
  * Equipment bar: durability now counts against what a repair brings the item back to (as the game's
    tooltip shows it), and the tooltip says when an item needs a crafting station repair. /tbx gear
    lists everything: do the numbers match the game's tooltips?
  * Target names: creatures like stags should show their plain name now.
  * Backup & reset (settings): Save now, then copy toolbox.<character>.character.json and
    toolbox.account.json from Lua/SavedVariables (the page shows where). To restore, quit the game and
    copy them back. Try Reset all settings once (a second click, then /lua reload): everything back to
    the defaults, your stats kept?
  * XP, Today and Notifications can be compact windows (settings: Compact window): the title bar shows
    only while the pointer is on it.
  * Combat HUD stats: pick them in settings (Combat: Character stats on the HUD): search, pick, Add.
  * Target HUD options (Toolbelt page): which effects to show (All, Debuffs only, None) and how many icons.
  * A sound per notification (settings, Notifications): Chime, Ping, Tap, Bell or Low notes.
From beta 8:
  * Target HUD fixes: one "Mirrored" checkbox now (settings, Toolbelt page) instead of a third
    "Target row" choice. In the Toolbelt it puts the target left of your health bars; on its own strip it
    mirrors the strip. Mirrored now survives /lua reload (in beta 7 it went back to the top). The target's
    own strip has no name or percent any more (hover for them) and its bars are the size of yours.
From beta 7:
  * Target HUD (settings, Toolbelt: Target "In Toolbelt", or /tbx target on): your target's health,
    focus and effects. Try both "Target row" places, Above the buffs (the default) and Under everything,
    and the "Mirrored" checkbox. Do its bars line up with yours? Mirrored, do its bars fill from the
    right? Mirrored and above keep their space with no target (so nothing jumps); mirrored that is a
    blank area between the grip and your bars, labelled "Target" while settings are open.
    /tbx target debug shows what the game reports (odd creature names especially).
  * Skill levels gained and deaths: two new lines in Today, one in XP Detailed. Train a skill, die once:
    do they count?
  * Notifications: friends coming online (a chat line), guild members (off by default), and a chat or
    "+ sound" choice for every notification (settings, Notifications). /tbx sounds test plays the new
    chime. A new guild message of the day should show at once.
From beta 6:
  * The Toolbelt page (the first page of settings): turn on the Toolbelt and put each bar In Toolbelt.
    Does it come together as one strip you can move by its grip? Try "Only during combat".
  * Crafting and gathering: Loot Tracker's "Show" dropdown switches between Looted, Crafted and
    Gathered (/tbx crafted, /tbx gathered). Craft something, take it off the table, harvest a node:
    do the counts look right? Materials you take back off a station should NOT show as made.
  * Consumables bar: long-lasting ones share one icon with a count, and "Most icons" caps the icons.
    Pick which kinds go on it (settings, Consumables & gear). Food, potions and combat items like
    caltrops by default; scrolls, torches and bait stay off.
  * Name lists in settings: "Always group by name" (Buffs) and the consumables' "Always on it" and
    "Left out" names now have a text box with Add and Remove.
  * "Show seconds left near the end" (Buffs): whole seconds over icons about to run out.
  * "Always group these kinds" (Buffs): e.g. every Blessing in the group slot.
  * Health, focus and Vigor bars are thinner, with more space between them.
  * Estimated values: the new "Test connection" button in settings (XP & Loot).
From beta 5:
  * Buff sweeps: they should now keep pace with the game's own buff bar all the way down (before,
    they froze at the step they first showed). Compare a buff's sweep on both bars for a minute.
  * Consumables bar: food and Obsidian potions get their own bar (and leave the buff bar). It flashes
    red with the buff alert when one is about to run out. If you use weapon poisons: do they show as a
    buff at all? (/tbx buffs raw)
  * Equipment bar: worn items below 20% durability show with a sweep for what they've lost, and a
    "Gear needs repair" notification comes when one drops below it and again when it breaks.
    /tbx gear lists your gear. Do the percentages match the game's tooltips?
  * Vigor: a gold third bar under health and focus (past the level where Vigor applies). Hover it
    for the regen and crit bonuses. Does the percentage match the game's Vigor bar?
  * The settings window: one part at a time from the "Settings" dropdown, a Hidden / Window / HUD strip
    choice for XP and Today, greyed-out options, and a HUD layout part. Is anything hard to find?
  * The Docs (/tbx help) and version (/tbx version) windows: pick a topic or version from the dropdown.
From beta 4:
  * Combat Detailed: rest the pointer on the combat stats HUD (or /tbx combat detail). Damage by
    skill, the last minute as a chart, healing, targets with kill times, damage types, last fights.
  * XP Detailed: the last hour as small columns under each track.
From beta 3:
  * Notifications: a window with what's new since you last looked: your guild's message of the
    day, new mail, mail about to expire, ransoms, rewards, guild applications. Each can go to the
    window or to a notification HUD strip (dropdown in settings, or /tbx notify via hud). Does
    anything show twice, or not at all? /tbx notify show shows everything current.
  * The buff bar:
      - Does each sweep match the game's own buff bar, including buffs cast before you logged in?
      - Buffs with more than 15 minutes left share one slot at the end with a count (hover it).
        Change the time in settings ("Group buffs lasting longer than").
      - Icons are sorted by time left, soonest on the left.
      - A buff about to run out flashes a red border (and plays a sound).
      - Getting a debuff plays a sound and shows it in the red second row.
      - Settings: "Replace the game's buff bar", "Click a buff to dismiss it", "Only during combat".
  * Estimated values: switch on "Estimated values (SotANET)" in settings and Internet for Toolbox in
    the add-on manager. Loot Tracker then shows each item's value from SotANET's price list.
    Test connection in settings (or /tbx dd values test) checks the connection.
  * Sounds: /tbx sounds test plays both alerts; the "Alert volume" slider sets how loud.
  * XP after you die: "last hour" and XP/hour should keep counting. "Subtract XP lost" in settings
    shows the net change instead.
  * The settings window and the Docs window: is anything unclear or missing?
  * XP and XP Detailed while you fight or craft: do the numbers look right?
  * Today: kills, gold and items. Does it reset at your local midnight?
  * Health & focus bars while you take damage: do "current / max" match the game?
  * Combat stats in a fight: do DPS and damage taken look believable? Try adding a stat:
      /tbx stats resist      (finds stat names; any word works: absorb, dodge, crit, regen)
      /tbx combat stat add CombatHealthRegen
  * Moving and resizing the HUD strips, then /lua reload: does everything come back where you left it?


3. Known issues
---------------

  * If /tbx sounds test is silent, check for old toolbox_buff_expiring.ogg or toolbox_debuff_landed.ogg
    loose in your Lua folder: earlier betas put them there, and they override the sounds that now come with the add-on. Delete them.
  * The settings window is wider now; if the game remembered its old width, drag it wider once.
  * The farm tracker sees every planter near you, your neighbors' too, so it follows only the ones you
    plant in or water (or add with Add planters near me). Forget, in the Farm window, drops one that
    isn't yours.
  * The Party Toolbelt can't target a member when you click a row: the game doesn't let add-ons set
    your target.
  * The game limits how many HUD strips an add-on can show (25 since the October 2026 update, 8 before).
    A strip past the limit says so in chat: put some bars in the Toolbelt.
  * Weapon poisons: unknown whether the game shows them to add-ons. If one shows as a buff,
    /tbx consumables add <part of its name> puts it on the consumables bar.
  * The Ctrl+; shortcut may not take on some setups. If it does nothing, set a key for
    Toolbox in the add-on manager under "Keys".
  * Buffs with no fixed length (like the moon indicator) have no sweep until Toolbox sees them
    start.
  * Sweeps are circles inside the icons, leaving the corners uncovered: the game draws its wedge as a
    circle, and add-ons can't clip it to the square (asked of the game's developers).
  * Effects longer than a day (Obsidian potions) have a still sweep that moves on about every half hour,
    and it doesn't turn red at the end (the red flashing border and the sound still do).
  * Reset all settings and restoring copied files both need a restart of Toolbox (/lua reload, or for
    copied files, quit the game first): the game writes the settings files as it closes.
  * Toolbox's data folder (Lua/AddonData, beside SavedVariables) keeps its files when you uninstall
    Toolbox: delete them there yourself if you want them gone.
  * "Gold picked up" counts every gold increase, including vendor sales and trades.
  * Kills come from your combat chat lines; if Kills stays at 0 while you're clearly killing
    things, please report it.


4. Reporting a problem
----------------------

Please include:
  1. The line  /tbx version  prints.
  2. What you did, what you expected, and what happened.
  3. Any chat lines starting with "[Add-on: Toolbox]", especially errors.
  4. For a specific part, its debug command's output:
       /tbx buffs debug     /tbx vitals debug     /tbx combat debug     /tbx sounds debug
       /tbx xp debug        /tbx notify show      /tbx dd values test   /tbx combat events 5
       /tbx gear            /tbx consumables      /tbx buffs trace <name>
       /tbx party debug     /tbx plan trace
  5. A screenshot if it's about how something looks.
