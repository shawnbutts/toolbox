# Changelog

All notable changes to Toolbox are recorded here. Versions follow [semantic versioning](https://semver.org)
from 1.0.3 on: a major version for changes that break what players rely on, a minor version for new features,
a patch version for fixes. Every store submission needs a higher version than any submitted before (rejected
ones included).

## [Unreleased]

## [2.2.0] - 2026-12-24

### Added

- Find dry plants (the Farm window; `/toolbox farm dry`): your compass points at the nearest of your plants here that
  needs water, and moves to the next as you water each one, so a plant a bulk watering missed is easy to find. The
  Farm HUD shows how many are left, how far, and an arrow pointing the way, flashing green once you're within 3
  meters of the plant. It stops when everything there is
  watered, when you leave, or when you click Stop.
- Find ripe plants (the Farm window; `/toolbox farm ripe`): the same for your plants ready to harvest, moving on as
  you harvest each one.
- The Farm HUD's title line has an icon for each, a water drop and an ear of wheat: click one to start or stop it
  (lit while it runs). One runs at a time. The Farm window's buttons are shorter to fit: Add planters, Find dry,
  Find ripe, Yields.
- Harvest yields: after a harvest, chat says what it gave ("Farm: harvested 40 Red Rose Bush: 160 Red Rose, 2 Red
  Rose Bush Seed", with its value when prices are on). The Farm window's new Yields view (`/toolbox farm yields`)
  lists what each plant gives the character you play, on average by kind, the free seeds and decorative plants
  too, totaled over every harvest across sessions; Reset starts a kind's count again (say after a skill gain).

### Changed

- The buff bar groups buffs lasting longer than the game's own "stack buffs lasting longer than" option, and
  follows it when you change it in the game (Settings, Buffs, Group buffs lasting longer than: the new Same as the
  game). If you kept Toolbox's old default of 15 minutes you get the game's setting now, 15 minutes unless you changed
  it there; any other time you picked stays.

### Fixed

- The Farm window and Farm HUD showed one row for a kind growing at two speeds in one place (wheat in a greenhouse
  and outdoors), with the faster plants' watering time. Each speed now has its own row, marked "(x2)" for twice as
  fast.

## [2.1.0] - 2026-12-11

### Changed

- The farm tracker handles large farms: plants of one kind in one place that were planted and watered within a minute
  of each other (bulk planting and watering) are kept together, so thousands of plants across your lots and towns
  take little room. It follows up to 3,000 planters (60 before), and the 150-plant limit is gone. Bulk planting says
  "Farm: planted 400 Royal Elderberry" once. Your plants from 2.0.0 are carried over.

### Fixed

- The farm tracker past 150 plants: plants were dropped and noted again every few seconds, so their reminders could be
  missed.

## [2.0.0] - 2026-12-10

### Added

- The farm tracker: Toolbox keeps track of your crops, from the game's own list of the crops near you (in any client
  language). It follows a planter once you plant in it or water one of its plants, or every planter close to you
  with the Farm window's Add planters near me. The Farm window (the menu's new sprout button, or Settings, Crafting)
  lists your plants by place, the most urgent first, with when each needs water or will be ready, a Compass button
  for each place and Forget for plants that aren't yours. A Farm notification says when plants need water (when it's
  due or up to 30 minutes before: Settings, Crafting, Remind me), when one is ready to harvest, and as you log in
  what came due while you were away. The Farm HUD (Settings, Crafting) is a small strip that shows only while
  something needs water, is ready or comes due: the next five jobs across all your places, the most urgent first.
  Your crops are shared by every character on this computer. `/toolbox farm`.
- Notifications can show on the game's center-screen banner, over every window: Settings, Notifications, the dropdown
  beside each, Banner (or `/toolbox notify via banner`).
- Estimated values: an item still in your bags takes the price its item card shows (what players paid in the last
  month), in any language, before SotANET is asked; the rest are looked up on SotANET as before.
- `/toolbox options [part]`: the game's own settings, read only, to find the one Toolbox can follow next (the game's
  "stack buffs lasting longer than", for the buff bar's grouping).
- Settings, HUD layout: Unlock the HUD / Lock the HUD, the game's Lock HUD Positions in one click (also `/toolbox lock
  on|off`).
- Bar styles: the health bars (yours, your target's and your pet's) can be flat, as before, or shaded in their own
  color inside a soft frame: Glossy, Glass, Soft, Satin, Raised or Sunken. Settings, Health bars or General: Bar
  style (or `/toolbox bars <style>`).
- The skill strip's training controls have a middle marker again, a gold square between the arrows: click it to set
  the skill to not training, so its level stays where it is (Maintain's place, which went in 1.11.0 when the game
  retired that mode). It has its own sound ("Skill set to not training" on the Sounds page).
- In a PvP area, where the game shows no add-on markers on the map, the location strip's map line says so ("Map: Fights
  (hidden: PvP)") and chat tells you once a scene; your places are kept and show again outside PvP.
- `/toolbox overlay debug` says what the map markers get: the scene, the shown overlay and its places, the last
  refusal, a sync done at once with the game's answer, and the markers the game lists for Toolbox there.

### Changed

- Toolbox now needs the current game client (Lua API 65; the game's add-on manager won't offer it to an older one).
  Everything that said "needs a newer game client" is simply there, and no setting is grayed out for the client.
- Toolbox no longer keeps its own recovery copy of each character's settings in the shared account file: the game's
  dated backups cover it (Back up now, and one made before a reset, an import or a new version; Settings, Menu, setups,
  backup & reset). The copies older versions left are removed once the game has backed up that file.
- The Docs window can stay open beside Map overlays or the crafting planner. Docs and the version notes still take
  turns, and so do Map overlays and the planner: opening one closes the other of its pair.

## [1.12.0] - 2026-12-01

### Added

- Combat Detailed shows your pet's damage as its own "Your pet" bar among your skills, with its share of your damage,
  and its skills when you hover it ("Bite 3,200 (40 hits)"). Your own skills no longer include the pet's hits. Your
  pet is counted while Settings, Combat: Count pet damage in DPS is on (the default).
- The pet strip: your pet on a strip of its own while it's out, with its name, a health bar and percent, and its
  effects as big skill icons (Icon size 20-64) with the game's wedge for the time left, debuffs outlined red and
  first. On a newer game client (Lua API 49), click one of your pet commands (Pet Speed, Pet Strength, Pet Taunting
  Training) to dismiss it, as the pet bar's right-click does. Only during combat, a background shade and a Position
  row too. Settings, Health bars, Pet (off at first); `/toolbox pet`.
- The location strip's facing line has an arrow that turns as you do, pointing the way you face on a map with north up.
  The game turns it, so it costs nothing while you play. Settings, Map & location: An arrow turning as you do (on at
  first). Needs a newer game client (Lua API 38).
- The skill activity strip can show the skills on the game's own skill column (Track Advancement on HUD), in its
  order, and keep them there: Settings, Skill activity, Show a skill on: The game's tracked skills. On the same page,
  type a skill's name and press Track to put it on the game's column, pinned, or Untrack to take it off (or
  `/toolbox skills track <name>`). Needs a newer game client (Lua API 27).
- The Loot Tracker's Looted view adds up what you looted by kind ("By kind: 30 materials, 22 reagents, 1 armor";
  hover it for every kind), from the game's item kinds, so it reads the same in every language; each run keeps it
  too (hover a run). Needs a newer game client (Lua API 52).
- A longer loot run history: every run is also kept in your runs file in Toolbox's data folder (up to 500), so the
  Loot Tracker's Runs view lists your last 20 instead of 10, under a line of totals for all of them: play time, gold,
  items and loot value per hour. The chart and the map flags stay the last 10. Needs the newest game client (Lua
  API 51); Save runs to a file now adds the runs from before.
- `/toolbox farm probe`, for a farming helper being planned: for two minutes, chat shows what the game says about
  whatever is under your mouse, and what leaves or reaches your bags. Plant a seed, water it, hover your crops, and
  tell us what it shows.

### Changed

- To leave room for what comes next (the game limits how many interface elements an add-on has): the Loot Tracker
  lists 20 items (the rest are summed in its last line), XP Detailed's last-hour chart has 20 three-minute columns a
  track (as wide as before), the buff block shows up to 24 effects (the buff bar still shows them all), and the skill
  activity strip's level number has a lighter outline.
- HUD strips keep the room for the game's drag grip only while the HUD is unlocked: it opens on a strip's left as
  you unlock and closes as you lock, and what's on the strip stays where it is (nothing slides, and a strip at the
  screen's right edge stays on screen). A strip against the screen's left edge sits flush against it while locked.
  Needs a newer game client (Lua API 58); older ones keep the room always. `/toolbox api` tells the HUD lock.
- Where to unlock the HUD to see a strip's grip now gives the game's current name for it: Lock HUD Positions, in
  Options, Interface, or on your portrait's menu.
- The guide (Docs) has a step-by-step topic, Your own buff sounds: recording your voice saying a buff's name and
  hearing it, instead of the usual chime, when that buff is about to run out.

## [1.11.0] - 2026-11-15

### Added

- Aggro: your target's aggro list (the game's /verbose aggro) as a Toolbelt part (Settings, Toolbelt: Aggro Off,
  Own strip or In Toolbelt). In the Toolbelt, one line under everything: "On you; next phil 82%" or "On phil; you
  2nd, 64%", with a bar for how close the next one is to taking it (or you are to pulling it) and the whole list
  when you hover it. On its own strip, the aggro meter: the creature, then a row a name with a bar, who it's on in
  red, one it can't reach dimmed. It shows only in a group fight (alone it is always you). Alerts when you pull
  aggro (on) or lose it (off; for tanks), on the notification HUD with a ping. Needs a newer game client (Lua API
  54). `/toolbox aggro`.
- The Party Toolbelt marks the member your target is attacking: "> " before their name, from its aggro list, with
  the Aggro part on or off (Settings, Party: Mark who your target is attacking, on by default; Lua API 54).
- XP Detailed shows what your skills spent from each pool this session, per hour, and how far the unspent pool
  moved and how fast: "Spent 70,000  42,000/h  (pool -20,000, -12,000/h)"; the line above it now says what it
  counts: "Earned +36,000  72,000/h" ("Net" with XP lost subtracted). A session already running when you update
  counts from then and says so ("Spent 800 since 14:05"). `/toolbox xp debug` prints the pools behind it.
- Share a map overlay: Export in the Map overlays window saves the shown overlay as a file in Toolbox's data folder
  (Lua/AddonData, beside SavedVariables; Folder opens it). Give it to a friend, who puts it in their own data folder,
  picks it in the list and presses Import: it goes to its own scene from wherever you are, under a free name. Needs a
  newer game client (Lua API 51). `/toolbox overlay export`, `import`, `folder`.
- Take a setup to another computer: Save to a file (Settings, Menu, setups, backup & reset) writes this character's
  settings and positions to a file in Toolbox's data folder; copied into that folder on another computer, it's listed
  under Setups there to import (and Delete removes the file). Needs a newer game client (Lua API 51).
  `/toolbox settings file <name>`, `folder`.
- Loot runs to a file: Save runs to a file in the Loot Tracker's Runs view adds your runs to a file in Toolbox's
  data folder, which keeps every run saved there (up to 500): a longer history than the last 10, and something a
  spreadsheet can read. Needs a newer game client (Lua API 51). `/toolbox loot export`.

### Changed

- Estimated values (Settings, XP & Loot) no longer look up quest items on SotANET: the Loot Tracker shows "quest"
  for them and leaves them out of the kinds priced. Needs a newer game client (Lua API 52); a quest item is
  remembered once looted.
- Estimated values keep each price for 3 days instead of 24 hours (they're 90-day averages, so they barely move):
  fewer lookups on SotANET.
- `/toolbox perf` tells a frame-rate limit from a slow game: with the game held at a steady low rate (a limit in its
  settings), the report says so and no longer suggests perf quiet, which can't raise it.
- The skill strip's training markers and Pause skills drop Maintain: the game retired it (it now works the same as
  not training). Each icon's right half has two markers, train and unlearn, and Pause skills always sets skills to
  Off. A pause made with Maintain still resumes.

## [1.10.0] - 2026-10-30

### Added
- **The Party Toolbelt** (newer game clients, Lua API 55): your party on a strip of its own, apart from your
  Toolbelt, so a healer keeps the Toolbelt for themselves. Each member has a row with their name, health and focus
  bars and health in percent (or dead, away, offline). The lowest health's name is red, a member in another scene is
  dimmed, and one beyond your reach (30 m by default) a little. After the bars come each member's debuffs and the
  buffs you watch (only the ones you cast, if you like), with the time left as a sweep. Choose party order or lowest
  health first, only during combat, and whether your own row shows (Settings, Party).
- **Party alerts** (Lua API 55): a ping and a line on the notification HUD when a party member drops below the
  health level you set (their health bar flashes meanwhile), or when a debuff you name lands on one (Settings,
  Party, Alerts).
- **The party in Combat Detailed** (Lua API 55): a Party section with each member's damage and healing done, for
  this fight or the session; hover one for the rates, the damage they took, their deaths and the last hits before
  their last death.
- **Party comings and goings** (Lua API 55), a notification (a chat line by default; Settings, Notifications): who
  joins or leaves your party, who leaves your scene (and for where) or comes back, and a friend or guild member
  going offline or back online.

- **Market prices in the crafting planner** (Settings, Crafting: Market prices; on when the Loot Tracker's estimated
  values are, until you set it): a line under the plan puts it in gold at SotANET's 90-day average sale prices, the
  Loot Tracker's: Estimated Buy (what the shopping list costs), the materials the crafts use up (what you have
  included), Estimated Sell (what the crafts make) and the profit, and the shopping list shows each item's price. A guide: crafted gear sells for more or less with its stats. It sends item names to
  shroudoftheavatar.net (Internet on for Toolbox in the add-on manager).

### Changed
- **The crafting planner without the recipe book** (newer game clients, Lua API 55): the game now tells add-ons which
  of your recipes make an item, so I'll craft knows every recipe at once. No recipe book is read, no
  window asks first, and the game no longer stutters for it. The recipe book's read went with it: its window, its
  progress bar, Settings, Crafting's Recipe book settings and `/toolbox plan book`. On an older game client I'll craft
  knows only the recipes named like the item.
- **I'll craft is always offered:** anything you're short of that one of your recipes makes gets its I'll craft tick
  in the crafting planner, without first switching From scratch on; the switch is gone (the planner and Settings,
  Crafting).
- **The target's name in its difficulty color** (Lua API 48; a player's request): with Show the target's name on, a
  hostile creature's name takes the color the game gives its difficulty (your Options and theme included), and the
  target's tooltip names the tier (easy, even, hard or deadly).
- **Only your effects on the target** (Lua API 47): Settings, Toolbelt, Target effects has "Only mine (what you
  cast)", so a healer or a damage dealer sees just their own effects on the target.
- **Fewer rows in two windows, to leave room for the Party Toolbelt:** the Loot Tracker lists the 30 kinds of item you
  have most of (60 before; the rest are summed up in one line), and Combat Detailed shows your top 6 skills and last 6
  fights (8 and 10), its last-minute chart in 3-second columns (2), and the buff block shows up to 30 effects (40;
  the soonest to run out first). The game limits how many screen elements an
  add-on has, and with every window open and a full party Toolbox came too close to it.
- **Notification sounds have their own settings page** (Settings, Notification sounds, after Sounds): which sound each
  notification plays moved off the Sounds page, which had grown too big with the party's notifications.
- `/toolbox api` lists the API 45 to 56 additions, and `/toolbox perf recipes` times the crafting planner's game calls
  for the plan set, to compare the old way with the new.

### Fixed
- **Elements left over when the game slowed a login's strips:** when the game said elements were being made too
  fast, a strip built part way (or one whose frame was refused) was tried again a moment later, but what had been
  made the first time stayed alive, up to about 140 elements, counting against the add-on's limit until a reload.
  Now it goes at once.
  The same for every window and view that couldn't be shown right now (a settings page, a Docs topic, the version
  notes, the crafting planner's rows, the Loot Tracker's rows, any window): trying again no longer leaves more behind.
  And the combat shout's word over the Toolbelt, if the game stopped it part way, now comes back with the Toolbelt a
  moment later, instead of staying away until a setting changed.
- **Dropdowns too narrow for their choices:** a dropdown was only as wide as the choice shown, so its open list cut
  longer ones short (the Loot Tracker's Show list, for one). Every dropdown, in every window and on every settings
  page, is now as wide as its longest choice, and follows a text size change.

## [1.9.1] - 2026-10-24

### Changed
- **Sounds start off for new characters:** every sound's own volume begins at 0%, so a new player hears nothing until
  they raise the sounds they want (Settings, Sounds; Test plays each). Characters that already used Toolbox keep their
  sounds as they were. A buff's or debuff's own sound file plays as before.
- The Docs guide and the readmes give the way to each feature through the menu and the settings instead of chat
  commands; the commands are still there, all of them in the Docs' Commands topic.
- `/toolbox perf` says when the game ran at under 30 frames a second on average: each frame is then long enough
  for Toolbox's timers to fall in most of them, so "Toolbox was working near" says little. It gives the time the
  timers' own work took and suggests comparing with `perf quiet`.
- **The recipe book is now read only when you ask by default** (a player's request): From scratch offers it in the
  planner (Read it now), and learning a recipe keeps the book you read until you read it again. "When the planner
  needs it" and "At login" are still in Settings, Crafting; a choice you made is kept.
- The crafting planner leans less on the game's slow recipe calls, which caused 1.9.0's hitching: the recipe book is
  read only while the planner is open (unless you chose "At login" in Settings, Crafting), waits during a fight (and
  a few seconds after it), and keeps only what each recipe makes instead of every whole recipe. Before every read, a
  window says why the game may stutter and asks: nothing is read unless you press OK (Cancel reads nothing). OK
  opens the planner, where the book is read. The Crafting Planner HUD isn't
  worked out again in a fight, and a plan with more recipes is worked out again less often after your bags change
  (your own changes still show at once).

### Fixed
- **"Could not save" at the login screen:** after logging out, Toolbox said in chat that it couldn't save things like
  'daily' or 'buff_timers'. Nothing was lost: with no character in the game there's nothing to save them to, and
  they were saved before the logout. It no longer says so, and reloading add-ons at the login screen no longer
  announces the menu as new.
- **Saving at logout** (game clients with Lua API 43): your session, today's stats, buff timers, window places and
  the auto map's new marks are saved just before you log out, with your character still in the game. After a lost
  connection, a kick or an idle logout they're now saved too; before, the last few minutes could be lost.
- **The crafting planner's Show list** was only as wide as the view picked, so with "Plan" the open list was too
  narrow and showed a stray "Vertical". It and the Crafts list are now as wide as their longest choice.
- **Warning windows:** the window Toolbox opens for a serious settings-file problem couldn't be made (a layout value
  the game refuses); only its chat line showed.
- **Sounds silent until a reload:** a sound whose file didn't load when Toolbox started (seen once on a fresh install)
  stayed silent for the whole session. It's now loaded again when it's wanted (its Test button, an alert), at most
  every 30 seconds.

## [1.9.0] - 2026-10-20

### Added
- **Crafting planner** (`/toolbox plan [recipe]`): find one of your recipes as you type, pick how many crafts, and
  see every ingredient you need, have and are short of. A slot that takes a choice of material (Metal Sheet, Metal Binding...;
  Lua API 37) lists them with how many you have, starting on the first you have enough of, and under it what the
  picked material adds to the item. A material you pick yourself is kept for that recipe; **Reset** starts the plan
  over. The result line adds your picks' stats to the item's base stats. **From scratch** offers an **I'll craft**
  tick for what you're short of and one of your recipes makes: its ingredients are planned under it, as deep as it
  goes (your recipe book is read in the background once a login, with a progress bar; the planner's
  controls wait until it's done). Views: a **Shopping list**
  (what to buy or gather, added up; the first), the plan and a **Build order** (the crafts by station, materials
  first, ticked off as you craft). It shares a window with the Docs and Map overlays; the menu has a button for it (and
  Settings, Crafting).
- **Crafting Planner HUD:** a button at the bottom of the crafting planner (or /toolbox plan hud) opens a small
  strip to follow the plan with the planner closed: the shopping list first (what you have of each item against what
  the plan needs, ticked off as you gather), then, once you have it all, the build order, ticked off as you craft.
  Its button skips to the build order (crafting from your lot's containers) and back; a step stays done once its
  crafts are (crafting the item uses up what you made for it), the item counts the ones made, and **Start over**
  goes back to the start for another batch. When every craft is done it
  plays a fanfare (**Crafting plan done** on the Sounds page) and closes after 30 seconds (or never). Settings,
  Crafting: what it opens on (the build order for crafting from the lot; /toolbox plan hud start), whether it moves on
  once everything is gathered (hud auto), the close delay (hud close), its background shade (hud shade) and its
  position. The planner now counts the crafts still to make, so the materials a made one used aren't asked for again.
- **Settings, Crafting:** a page of its own for the crafting planner (moved from XP & Loot, with From scratch), its
  recipe book and the Crafting Planner HUD. **When the recipe book is read** (it can stutter the game): when the
  planner needs it, at login in the background, or only when you ask, with **Read it now** (also the planner's own
  button, or /toolbox plan book read) and **Stop** (/toolbox plan book stop); read only on ask, a recipe you learn
  leaves the book you read in use until you read it again.
- **Settings, General:** the text size and line spacing every window and strip uses, moved from XP & Loot to a page
  of their own, the first page (settings open on it), so the settings for all of Toolbox are easy to find. The combat
  stats HUD now follows the text size and line spacing too: its Size (Combat page) is a share of the text size, 100% the
  same size (unchanged at the defaults).
- **The target's name on the target HUD:** Settings, Toolbelt, Target bars: Show the target's name (or /toolbox target
  name on) puts its name above the target's bars, so you can see which one you have targeted (a player's request).
  Mirrored, it runs right-aligned over the target's icons and bars, and in the Toolbelt your own bars and buffs move
  down a line so the target's bars stay level with yours. Off by default.
- **The overlay shown, on the location strip:** a line names the map overlay this scene shows ("Map: Iron Ore (4
  places)"), and its arrows step through them: yours, then Gathering and its kinds, then Fights and
  its creatures, then none. Click through as fast as you like: the map follows a moment after the last click.
  /toolbox overlay next and prev do the same; Settings, Map & location: The overlay shown on the map.
- **Auto map, fights:** a second switch beside Gathering in the Map overlays window (or /toolbox overlay auto fights
  on), per scene: each creature you or your pet kill there is marked where you stand, in an overlay of its name (Elf
  Fighter, Reaper...) and in Fights, which holds them all, so the map shows where the fights are as well as the
  nodes. One already marked within 20 m (the same camp) isn't marked again; fights have their own 10 automatic
  overlays a scene, and the ignore list covers them too.
- **Map overlays, lighter:** each scene's overlays are saved on their own, so a change saves only that scene instead
  of every scene you've mapped (which grew slow once many were), and the auto map's marks are saved together, 30
  seconds after the first and never during a fight. Your overlays are moved to the new form at the first start.
- **Backups** (Lua API 39): before a settings reset, a setup import and the first start of a new version, the game
  keeps a dated copy of the saved file beside it, and chat names it (or says why the game kept none). **Back up now**
  (Settings, Menu, setups, backup & reset) makes one whenever you like, and **Restore** (two clicks) puts this
  character's settings and positions back from a copy at once, keeping the file it replaced as a copy too. In chat:
  `/toolbox settings backup`, `backups` and `restore <number>`.
- **Background shade** for every HUD strip: a slider in its settings sets how dark the panel behind it is (0 for
  none), the text staying solid: the XP and Today strips, the notification HUD, the location strip and the health bars'
  and target's Dark number panels, beside the menu's and combat stats' own.
- **Map title** (Lua API 40): the full map's corner names what Toolbox shows in that scene, such as "Toolbox:
  Gathering, loot runs, last death", so you can tell Toolbox's markers from other add-ons'.
- **The menu's icon color:** Gold, Red, Green, Blue, White or Text (your UI skin's), under Settings, Menu, setups,
  backup & reset, or /toolbox menu color <name>.

### Changed
- **Auto map on by default in adventure areas:** gathering and fights are mapped in every adventure area without
  switching them on, and never in towns, player towns and basements (crafting there marked trunks and stations),
  unless you switch them there; a switch you flip in a scene stays for that scene. The Map overlays window's line
  over Gathering and Fights names the scene they're for ("Auto map (Crossroads):"); hover it, or type /toolbox overlay
  auto, for what the scene counts as. Settings, Map & location: Auto map adventure areas (off: wait to be switched on in each scene).
- On a game client with saved-file backups (Lua API 39), Toolbox no longer keeps its own recovery copy of each
  character's settings in the account file: the game's copies take its place, and a file it can't read is kept
  beside the new one. The old copies are deleted once the game has a backup holding them, which leaves the account
  file more room and makes saving lighter. Older clients keep the recovery copies.
- Every HUD strip's background starts at the same shade, 60%: the menu was 40%, combat stats 70%, the notification
  HUD 60%, and the XP, Today and location strips and the Dark number panels the UI theme's dark panel (which can't be
  made lighter).
- /toolbox api also reports Lua API 41-44 (more windows, the helmet calls, saving before logout, plain item names).
- Location strip: the water line names the kinds of water you can fish in this scene ("Fishable water: salt,
  fresh"), what to expect on your line, instead of the nearest water and how far. The nearest-water lookup was slow
  in the game, so it isn't asked any more.
- Sounds settings: a **Set** button beside each custom sound's path. On the current game client one press of Enter in
  an add-on's text box does nothing (a quick second press works), so nothing in Toolbox needs Enter any more.

### Fixed
- **Buff durations saved less often:** recasting a buff no longer saves its learned duration again each time
  (the game's length wobbles a little from cast to cast), a small stutter in a long fight.
- Logging out no longer saves your session, today's stats, buff timers and window places into a file for "no
  character" (`toolbox.nochar.character.json`): the game has already let the character go by then. They are saved as
  the scene unloads, with the character still in, and nothing is written for no character at the login screen.
- `/toolbox perf only <name>`: a timer that starts during the measurement (the planner's recipe book) is said to run,
  and named in the report, instead of "all of Toolbox's are paused".
- `/toolbox perf quiet` / `only`: a short-lived timer that stopped during the measurement (a recipe book read dropped
  by switching characters) is no longer started again by the report.

## [1.8.0] - 2026-10-14

### Added
- **Map overlays:** sets of places you mark in a scene, shown on its map one set at a time: one for loot, one for
  gathering, one for vendors. Each scene has its own overlays (a place is only good on its own map) and remembers
  which one it shows. Each place is a mark on the region map and minimap (Lua API 30), in a shape and color of its
  own; Compass points the game's compass at one (it's the game's beacon). Up to 10 overlays a scene, 39 places each, with room for thousands of
  places in all: the window shows how full it is, a mark that won't fit is refused by name, and /toolbox overlay
  scenes lists what each scene takes. Everything is in the small Map overlays window: the new pin beside the scene's
  name on the location strip opens it (or Settings, Map & location, or /toolbox overlay window). In chat, /toolbox
  mark <name> marks where you stand and /toolbox overlay <name> shows one. The Loot Tracker's run flags stay their
  own setting and show beside any overlay.
- **Auto map:** turn it on in a scene (Map overlays window, or /toolbox overlay auto on) and every resource node
  you gather there is marked where you stand: in an overlay of its kind (Iron Ore, Oak Tree...) and in Gathering,
  which shows every kind at once, each in its own look. A node already marked isn't marked again. Nodes don't move,
  so the first visit maps a scene. Up to 10 automatic overlays a scene, apart from your own. Kinds you don't want
  (corpses, say) go on an ignore list, for every scene: the window's Ignore kind button, or /toolbox overlay auto
  ignore <kind or word> (a word, such as Corpse, skips every kind with it).
- **Your last death on the map:** where you last died shows on the map and minimap in its scene (Lua API 30), a magenta
  diamond (a color no place can have) beside any overlay. /toolbox death compass, or Last death in the Map overlays
  window, points your compass back to it; the next death moves it, and it clears itself when you come back to the
  spot or once it's an hour old and you're in another scene. Settings, Map & location: Show your last death on the map.
- **What's new:** the first time Toolbox starts after an update, the version window opens with that version's
  changes (once per install; a new install gets the welcome instead). /toolbox version shows it any time.
- **/toolbox perf** measures hitches for a minute (or perf <seconds>): how many frames took over 50 ms and the
  longest, and how many of those Toolbox was working near: hitches with no Toolbox work near them point to the game
  or another add-on. /toolbox perf quiet measures with Toolbox's timers paused, to compare.

### Fixed
- **Going AFK or flagging for PvP** no longer looks like another character logging in. The game adds those tags
  to your name ("[AFK]", "[PVP]"), and Toolbox took the tagged name for a new character: your XP session started
  over and every strip was built again. Setup copies kept under a tagged name ("shawn[PVP]") are folded into the
  character's own, so each character is listed once.
- **Settings that stopped saving without a word.** The game keeps at most 256 KB in each of an add-on's saved files,
  and when a file grows past that it saves none of it. Toolbox now checks every file's whole size before it saves:
  a change that wouldn't fit isn't saved, and chat names it, so the rest of the file keeps saving. The estimated
  prices remembered drop from 2,000 items to 600, which were most of the shared account file.

### Changed
- **Lighter on the game:** Toolbox makes much less garbage for the game to clean up (the clean-ups can hitch).
  Saving the XP session was the most of it, and grew with the session (an hour into a fight, about 160 KB at each
  XP gain): it's now saved every 30 seconds. Game reads, the health bars and the buff bar's group tooltip make
  less too. Toolbox's half-second updates no longer all run in the same frame. Today's stats are saved every 30
  seconds, not each time they change (every couple of seconds while crafting, about 23 ms each in game), and the
  location strip asks for the nearest water every 15 seconds.
- **The Loot Tracker's Beacon button is now Compass,** like the map overlays' (it points your compass at where a run
  was played most; on the map, the run's own flag marks it).
- **World events** that start or end show at once on a game client with Lua API 38 (the game now says when),
  instead of up to half a minute later.
- **/toolbox recipe** shows what a game client with Lua API 37 adds to a recipe: the station and where it can be
  made, how many of each ingredient you carry in all your bags, the materials a slot like "Metal Sheet" takes and
  what each adds, and item keys; "from scratch" follows a slot like that through the material you picked for it in
  the crafting window (or the game's first choice) down to its raw materials. A first look for the crafting planner
  to come.
- **The guide's longer topics come in shorter parts:** Buff bar is now Buff bar, Buff alerts and sounds, and Buff
  block; Commands is in two parts; and a version's long notes in the version window are too. Toolbox keeps more room
  in the game's limit on add-on text, for everything else on screen.

## [1.7.0] - 2026-10-13

### Added
- **World events** (Lua API 35): a chat line 15 minutes before a Call to Arms or official event starts, from the
  game's calendar. /toolbox events: what's on now and next.
- **Pause skills** (a player's request): one click on the new tile at the start of the skill activity strip sets
  every skill to Off, unlearning ones too, so your pool keeps all you earn while you farm. Another click puts
  each skill back the way it was (training, maintaining or unlearning); one you changed yourself in the meantime stays
  as you set it. Under Settings, Skill activity, choose whether a pause sets skills to Off (nothing spent) or to
  Maintain (only what keeps their levels), or hide the tile (it still shows while paused). Also /toolbox skills
  pause and /toolbox skills resume. Needs a newer game client (Lua API 27), like the training markers.
- **The menu:** a column of gold buttons on a shaded panel at the top left that opens Toolbox's windows with one
  click: XP, XP Detailed, Today, Loot Tracker, Combat Detailed, Notifications (the news now, in the window),
  Location (the location strip), Docs and Settings. A button is bright while its window is open; click again to
  close it. On at first: move it by its grip. Under Settings, Menu, setups, backup & reset (the page was Setups,
  backup & reset): make it a row, change its icon size and the shade behind it, hide it during combat, pick its
  buttons, or switch it off to open windows the old way. Also /toolbox menu.
- **Location strip:** a small HUD strip showing where you are: the scene, your position (as /loc gives it, in
  whole numbers) and which way you face (compass direction and degrees). On Lua API 32 it also names the
  nearest fishable water ("Salt water, 12 m"). Hover it for the whole /loc line. Off by default: switch it on
  with the menu's Location button, under Settings, Map & location (a new page, with Show runs on the map), or
  with /toolbox location.
- Loot Tracker runs remember where you played most. Hover a run to see the spot, and press its **Beacon** button
  to mark it on your compass and map with the game's beacon (the one /beacon sets), to find a good farming spot
  again. It works while you're in that run's scene, and replaces any beacon you set. On Lua API 30 each run is
  also a flag on your map. Runs from before this version have no spot.
- **Your own sound for any buff or debuff,** when you get it and / or when it's about to run out: record yourself
  saying its name, say, and you'll know which one it is. Put the file in your Lua folder (Lua/toolbox_sounds is a
  good place; not the toolbox folder, which updates replace), then in Settings, Buffs, pick the effect, choose
  when, paste the file's path and press Set (the Sounds page has a button to get there; or /toolbox buffs sound
  get Blessing of Atos = toolbox_sounds/atos.ogg). Effects without one keep the usual sound.
- **A sound for mail:** new mail and mail about to expire ring a doorbell of their own when their sound is on, so
  you can tell mail from other notifications (the other sounds are still there to pick). Replace it with
  toolbox_mail.ogg in your Lua folder or any file on the Sounds page.

### Changed
- HUD strips left off screen by a smaller game window or bigger UI scale move back (Lua API 31).
- **Choose sound files from a list** (Lua API 33) on the Sounds page and for effect sounds, instead of typing a
  path. On Lua API 34 two effect files of the same name both work.
- Bigger icons: the Icon size sliders (buff bar, buff block and skill activity) now go up to 64 pixels (was 48).

### Fixed
- **Your settings are better protected.** Twice, a value Toolbox saved turned out to be one the game couldn't
  read back, and the game then started Toolbox with nothing and overwrote the file. Toolbox now saves only plain
  text and numbers the game is known to read (anything else is stored in a safe form and turned back when read),
  checks every value before saving it (one that fails isn't saved, chat says so, and nothing else is affected),
  and keeps a copy of each character's settings, positions and run history in the account file. If the game
  ever can't read a character's file, Toolbox puts them back from that copy and says so in chat.
- Estimated values on a game client in another language showed "--" for nearly every item with no reason
  given: SotANET lists items by their English names, and the game names them in your language. The Loot
  Tracker, its tooltips, the settings and Test connection now say so.

## [1.6.0] - 2026-10-08

### Changed
- Louder sounds: every sound Toolbox ships is now about twice as loud (some found 100% too quiet), so 50% sounds
  like the old 100% and there's room to go louder. Your volume setting was halved once to match, so nothing
  sounds different until you turn it up; with the default, sounds are twice as loud. Your own sound files
  can't be made louder, so they play at twice the setting and sound as they did.
- Effects go by their own name, the first line of their tooltip ("Blessing of Atos"), where Toolbox used the
  game's description, which for a buff with several effects is one benefit ("+5 Health"): in the muted effects,
  the list on a grouped icon, the short tooltips and the debug lines. Two effects with the same name show their
  internal name in brackets, and `/toolbox buffs quiet add` takes either. Names you group by still match the old
  ones too.

### Added
- A volume for each sound (settings, Sounds: under each one), a share of the alert volume; 0 silences just
  that sound.
- Don't repeat a sound for the same effect within 30 seconds to 10 minutes (settings, Buffs; off at first): a buff
  you keep recasting or a debuff that lands all fight sounds once, not every time. Each alert starts the time again,
  so it sounds again once the effect has stayed away that long. Its icon still flashes. Also /toolbox buffs repeat.
- Loot Tracker run history: every run is kept when it ends (Reset again, Show all of today, or midnight), and
  the new Runs view lists your last 10, newest first: when and where, how long, gold per hour and estimated loot
  value per hour, to compare farming spots. Hover a run for all its numbers (kills, items, nodes gathered).
  Runs shorter than a minute aren't kept; each character has its own history. Also /toolbox loot view runs.
  A bar chart above the list compares them at a glance: one bar per run, oldest on the left, as tall as its loot
  value per hour (or gold per hour with estimated values off), the best one green; hover a bar for its run.

### Fixed
- A buff with several effects showed only one of them in its icon's tooltip (Blessing of Atos: +5 Health, but
  not +5 Focus or the critical damage reduction). The tooltip now lists every benefit, an effect ending sooner
  with its own time in brackets; on the buff bar, the consumables and the target's effects.
- Replace the game's health bars with a Toolbelt shown only during combat: out of combat the Toolbelt hid and
  took your health bars with it, leaving no bars at all. The game's own bars now come back while it's hidden.
- Setups: an Import or Delete clicked once by one character could be finished by the next character's single
  click if Settings stayed open across the switch. Now the new character is asked again.
- Setups: "List this character's setup" said it was done even when the game refused to save the choice. It
  now says so and leaves things as they were (switched off, the setup stays listed until it can be taken off the
  list); at the setup limit it says to delete one first.
- Muting an effect typed by its internal name in other capitals now mutes it.

### Diagnostics
- /toolbox buffs tips [name] (chat only): each part of a buff with several effects as the game reports it, its
  tooltip line by line. Without a name, the buffs that have several parts.

## [1.5.1] - 2026-10-07

### Fixed
- A character could lose ALL its Toolbox settings: the game saves a "/" in text in a form its own loader then
  refuses, drops the whole file and starts over with defaults. A custom sound path with a folder in it
  ("my sounds/ding.ogg") was enough, and so could be an item or effect name with a slash. Toolbox now never
  saves a "/" (it writes "%2F" and turns it back when reading), so the file always loads. Already reported to
  the developers.
- The notification HUD (and potentially any HUD strip) could jump back to the top-left corner after restarting
  the game or switching accounts: Toolbox saved where a hidden strip was, and a hidden strip, or one at the
  login screen, can report the corner. Positions are now saved only while a strip is on screen and a character
  is in the world, and logging back in reads each character's saved places again.

### Diagnostics
- /toolbox recipe <name> (chat only): a recipe you know as the game reports it, and what it takes from raw
  materials through the other recipes you know. A probe for a future crafting planner; nothing else uses it.

## [1.5.0] - 2026-10-04

### Added
- Loot Tracker: a Reset button, for counting one hunt or run. It shows what came in since you pressed it (items,
  gold, kills, crafting and gathering, "Since 14:32" at the top). Nothing is lost: the Today window keeps the
  whole day, and Show all of today brings the day back to the Loot Tracker. In chat: /toolbox loot reset,
  /toolbox loot today. A run ends at midnight with the day.
- Loot Tracker run rates: during a run, gold, kills and the estimated value show their rate per hour of play,
  "Gold 1,240 (1,583/h)", and the top line says how long the run has lasted, "Since 14:32 (47m)". Play time
  counts only while you're logged in, so a break doesn't drag the rates down; they show after the first minute.
- Health bars: "Replace the game's health bars" hides the health, focus and Vigor bars on the game's own player
  frame while Toolbox's show (needs a game client with Lua API 28; or /toolbox vitals replace on).
- /toolbox api lists the API 27 skill-training and API 28 player-frame functions.
- Muted effects: no expiry or debuff sound for the effects you choose, for the combat staples that come so
  often their sound is just noise. Their icons still flash. Settings, Buffs: pick one from a dropdown (your
  recent alerts first, then what's on you, then every effect you've cast) and press Mute; Unmute brings it
  back. In chat: /toolbox buffs quiet, quiet add <name>, quiet remove <name>.

### Changed
- Today Detailed is now the Loot Tracker, which is what it has become: today's looted, crafted and gathered
  items with their estimated values. Open it with /toolbox loot (dd and dailydetailed still work). The settings
  page "XP & Today" is now "XP & Loot". Nothing else changes: your settings and today's items carry over.

## [1.4.1] - 2026-10-04

### Fixed
- Setups: if the game refused to store an import, the character's own settings were already gone and the import
  still said it worked. Now nothing changes and it says so. Exports, deletes and a shared copy the game refuses
  are reported too, and a shared copy is tried again later.
- Setups: after clicking Import or Delete once, picking another setup and clicking again acted on that one at
  once. The second click must now be on the same setup.
- Reset all settings switches off sharing a character's setup, but its copy stayed on the list. It's removed now.
- Switching characters: the Notifications window kept showing the last character's notices. It closes now.
- Switching characters: the XP and Today windows showed the last character's numbers until the next second, and
  an item picked up in that moment was lost. They follow the new character at once.

### Changed
- The guide and the Estimated values setting say where the prices come from: receipts players submit to
  shroudoftheavatar.net.

## [1.4.0] - 2026-10-04

### Fixed
- Estimated values (SotANET prices) never connected: the game refused Toolbox internet access because a few
  lines of its code looked, to the game's simple text scan, like code that loads other code. Those were
  rewritten; nothing else changes. Switch Internet on for Toolbox in the add-on manager to use the prices.
- Today Detailed's estimated values are rounded to the nearest whole gold ("14g", not "13.8g"; a price each keeps
  up to 2 decimals, "4.6g", since a stack's price shared out over its items can come to a fraction), and they and the
  "Estimated value ... SotANET" line above them use the normal text colour instead of the hard-to-read dim one.
- A small box showed in front of estimated values (and in XP Detailed's time to the next level): the game's font
  has no tilde, which Toolbox used for "about". The values show plainly now ("14g", "About 4.6g each").
- Today Detailed's estimated values line up in a column as wide as the longest value (never cut short), so
  priced and unpriced rows line up; an item with no sales on SotANET shows "--" instead of nothing, and "..."
  while its price is looked up.
- Switching characters without restarting the game kept the last character's settings and window places, and
  could save them into the new character's: each character now gets its own setup back as it logs in. A strip
  the new character never placed stays where it is instead of jumping to its corner.

### Added
- Setups: copy another character's settings and positions, yours or someone else's on the same computer
  (Settings, Setups, backup & reset: pick one, Import). A character's setup is listed for the others once its
  player ticks "List this character's setup for other characters" (off at first); Export saves yours under a
  name ("Raid layout"). An import is a copy: later changes stay each character's own. In chat: /toolbox
  settings setups, import <name>, export <name>, delete <name>, share on|off.
- Today Detailed: with Estimated values on, the count also shows the price each, "40 x 4.6g" ("Show the price
  each", on by default; or /toolbox dd values each off).

## [1.3.0] - 2026-10-04

### Changed
- The buff block shows up to 40 icons (it was 60), the soonest to run out first: it keeps Toolbox well inside the
  game's limit on how many UI elements an add-on can have with everything switched on.

### Added
- Skill activity: training controls on each icon (needs Lua API 27). The right half of a skill's icon has three
  markers, top to bottom: train (green arrow up), maintain (yellow square) and unlearn (red arrow down); the
  one in use is lit, the others faded. Click one to set it, with its own sound (overridable like the other
  alerts); a mode the game wouldn't take stays faded, and chat says when the game picks another (a mastery skill
  maintains instead of training, for example). The left half still opens the Skills window. "Training controls
  on the icons" switches them off. With them on, the level on the icon is a little smaller and to the left, clear
  of the markers.
- Skill activity: a skill that gains a level flashes for 4 seconds (its frame gold, the icon pulsing).

### Fixed
- Notification HUD: switching to a character (or account) that had never moved it sent it back to the top-left
  corner. It now stays where it is, and that becomes the new character's place.
- With the settings window open while switching characters, the notification settings kept showing the previous
  character's choices (and changing one could save it for the new character). They now show the new character's.
- Block, parry & dodge: when one moment held more than one kind (a block and a parry together), only the last
  kind's sound played. Each now plays its own sound; the last one's word shows.

## [1.2.0] - 2026-10-03

### Added
- Block, parry & dodge (settings, Combat; /toolbox combat shout on): when you block, parry or dodge an attack,
  "Block!", "Parry!" or "Dodge!" pops up over the middle of the Toolbelt for a moment, outlined so it reads over
  the icons, with a sound for each (a shield thud, a blade clash, a whoosh). Choose the text size and each word's
  colour, and switch each word and sound on or off; Test shows one. Your own sounds work like the other alerts
  (the Sounds page, or toolbox_block.ogg / toolbox_parry.ogg / toolbox_dodge.ogg). Off by default.
- Settings search: a box at the top of the settings window finds settings on every page as you type (by their
  name, section, tooltip or choices, with a few synonyms: "toolbar" finds the Toolbelt). Pick a result
  ("Buffs > Buff block > Icons per row") to open its page with that setting's section at the top (the settings
  above it hidden until you press Show the whole page) and the setting blinking a few times;
  Enter goes to the first.
- The buff block (settings, Buffs, Buff block; /toolbox buffs block): every buff and debuff on a strip of its
  own, soonest to run out first, row after row, nothing grouped into a count. You choose how many icons a row
  (up to 60 icons in all), the icon size and only during combat; move it like the other strips. Not part of
  the Toolbelt. The buff bar's sweeps, flash, countdown, Replace the game's buff bar and Click to dismiss apply
  to it; its tooltips are short (name and time left to the minute). Off by default.
- Skill activity strip (/toolbox skills; settings, Skill activity): like the game's own skill bar, your skills'
  icons pop up on a strip of their own as they level (or change mode, or, if you choose, gain any experience),
  with the level over the icon (gold when new; it can be hidden), a progress bar to the next level (green while
  the skill rises, red while it falls) and the training mode as the frame's colour. Vertical or horizontal,
  how long they stay (or Always), how many show and the icon size are settings; click an icon to open the
  game's Skills window (add-ons can't change a skill's mode). Off by default.
- Skill activity sounds: a short celebration when a skill gains a level and a sad one when it loses a level,
  each with its own switch (on by default with the strip), at most one every few seconds. Like the other
  alerts, your own file works: pick one on the Sounds page, or put toolbox_skill_up.ogg /
  toolbox_skill_down.ogg in your Lua folder. Any notification can use them too (Notification sounds:
  Celebration, Sad notes); "Skill level changes" plays the Celebration by default (the Sad notes when the
  levels were all lost).
- Notifications: "Skill level changes", a skill's level gained or lost ("Fireball up to 42, Archery down to
  9."), on the notification HUD only (never a window to close). Off by default.

### Fixed
- Notification HUD: after switching to another character without a /lua reload, the previous character's
  notices stayed on the HUD and were saved into the new character's history, and the HUD kept the previous
  character's position and settings. It now loads each character's own.

## [1.1.0] - 2026-10-02

### Added
- The target HUD has the health bars' look options, its own (settings, Toolbelt, Target bars; or /toolbox target
  text|bars on|off, bg, flash): show bars, show numbers ("750 / 1000", large ones shortened to "12.5k"), the
  number background and flash when low. Untick both bars and numbers for just the target's effect icons (on its
  own strip it then hides while the target has none). By default it looks as before: bars only, no flash. Its
  size still follows your health bars' Size and Bar length.
- Target HUD: "Leave out your pet" (settings, Toolbelt, Target bars; or /toolbox target pet off). Once a fight is
  over the game targets your pet; with this on, the target HUD stays empty instead. Your pet is recognised by its
  name and maximum health (the game gives add-ons no pet id). On by default.
- Target HUD: a Test flash button (and /toolbox target flash test), like the health bars'.
- Notification HUD: a Line spacing slider (settings, Notifications), next to its Text size. Until you move it,
  it keeps the XP windows' spacing.

## [1.0.3] - 2026-10-01

### Added
- Text size sliders for the Notifications window and the notification HUD (settings, Notifications). Until you
  move it, the HUD keeps using the XP windows' text size, and the window the theme's.

## [1.0.2] - 2026-10-01

### Fixed
- The version window (/toolbox version) opened on an empty "Unreleased" entry ("No changes listed") right after
  a release; it now opens on the installed version.

## [1.0.1] - 2026-10-01

### Fixed
- A long-lasting buff could repeat its "about to run out" sound over and over near the end, with its sweep jumping
  back and forth: the game corrects a long buff's time left now and then, and a correction that lifted it back
  over the alert time re-armed the alert (or was taken for a recast). The alert now sounds once per cast, and
  small corrections no longer move a long buff's sweep.

## [1.0.0] - 2026-10-01

### Changed
- More HUD strips: the game now lets an add-on show up to 25 (it was 8), and Toolbox follows. On a client that
  still allows fewer, Toolbox learns the limit when the game refuses a strip and says so in chat once.
- The notification HUD shows new notices bright and older ones dimmed, so what just arrived stands out from
  the ones you've seen (it still keeps the latest 20 to look back on).
- The Toolbelt page says the buff bar is the Toolbelt's base, with the parts set to In Toolbelt joining it.

### Fixed
- A settings page could fail to open ("this add-on already has 2000 elements") with many windows open and a
  busy day in Today Detailed: every settings page stayed built once opened. Only the page shown is built now.
- Switching the Notifications window to compact (or back) raised an error while it showed notices.

## [0.8.0] - 2026-09-30 (beta 10)

### Fixed
- Toolbox was switched off by the game a few seconds after start when an Obsidian potion (7 days) or any
  effect longer than a day was up: the game's sweep timer takes a day at most. Such effects now get a
  still sweep, moved on every half hour or so, and a sweep the game refuses no longer raises an error.
- Sweeps hung over the edges of buff, consumable and target icons: the game draws its wedge as a circle wide
  enough to reach the corners. It now fits inside the icon.
- Reset all settings said "Reset waiting" even when the game refused to store the request; it now says so,
  and a reset the game couldn't write to disk warns that the old settings may come back.

### Changed
- The Notifications page says where each notification's sound is picked (the Sounds page).

## [0.7.0] - 2026-09-30 (beta 9)

### Added
- Backup & reset (settings window, or `/toolbox settings`): where your settings files are, with Save now to
  write them before you copy them, and how to copy them back (quit the game first) to restore a setup or
  move to another computer. Reset all settings (a second click, then `/lua reload`) puts every setting and
  position back to its default; stats, the XP session and learned buff lengths are kept.
- A sound per notification source (Sounds page: Notification sounds): Chime, Ping, Tap (two new sounds),
  Bell or Low notes. Several arriving together play each sound once. `/toolbox notify <name> sound <sound>`.
- Target HUD options (settings, Toolbelt): Target effects (All, Debuffs only, None: just the bars) and Most
  target icons (1-8; 8 by default, 5 mirrored). `/toolbox target effects all|debuffs|none`,
  `/toolbox target icons <n>`.
- The Notifications window can be compact too (Notifications settings, or `/toolbox notify compact on`).
- XP and Today can be compact windows (settings: Compact window, or `/toolbox xp compact` and
  `/toolbox daily compact`): the title bar shows only while the pointer is on it, laid over the text, so
  it looks like a strip but resizes and fades like a window. It doesn't use one of the 8 HUD strips.
- Choose the combat HUD's character stats in settings (Combat: Character stats on the HUD): search by part
  of a name, pick from the matches (each shows your value now; a few suggestions when the search is
  empty), Add, and Remove from a list of the shown ones. The chat commands still work.

### Changed
- Equipment bar: durability counts against what a repair brings the item back to (the game's repair ceiling),
  not against new, so "needs repair" matches what a repair fixes. When that ceiling has worn below 95% of
  new, the tooltip says the item needs a crafting station repair (e.g. 90.8 / 100). Durability shows one decimal.
- Buff, consumable and target sweeps are now the game's own cooldown wedge, run by the game (API 25): smooth,
  level with the game's buff bar, and turning red when the expiry alert fires. Toolbox sets it once per
  cast instead of redrawing a picture several times a second (no UI work at all while buffs just run).
- Health and focus bars read the game's own health, focus and maximums (`ShroudGetPlayerVitals`, API 25)
  instead of working them out from character stats. `/toolbox vitals debug` shows what it gave.
- Target HUD: the target's name is the one the game's target frame shows (API 25 fixed the "Entity with no
  name (...)" text some creatures had), so Toolbox no longer tidies it; a target with no name reads "Unnamed".
- Toolbox now needs Lua API 25 (the game update of 2026-09-30); older clients skip it with a chat line.

### Removed
- `/toolbox buffs uvtest`: the game now redraws a picture when its frame changes, so the test has done its job.
- `/toolbox buffs frame`: it tested the old clock pictures, which buffs no longer use.

### Fixed
- "Shroud.UI: this Label was destroyed" (hud.lua) after switching XP or Today from a HUD strip to a
  window or compact window: the strip's labels were restyled after the strip was gone.

## [0.6.1] - 2026-09-29 (beta 8)

### Added
- Target HUD on its own strip can be mirrored too: bars filling from the right, up to 5 icons to the left,
  at a fixed width so the bars don't move.

### Changed
- Target HUD on its own strip: no name or percent any more (they're in the tooltip, with the exact
  numbers), and its bars are the size of your health bars, health and focus alike, as in the Toolbelt.
- Target HUD: one Mirrored checkbox (Toolbelt page, or `/toolbox target mirror on|off`) instead of a Target
  row choice: in the Toolbelt it puts the target left of your health bars, on its own strip it mirrors
  the strip. Target row is back to Above the buffs / Under everything. A saved "Left of your bars" becomes
  Mirrored on.

### Fixed
- The target's mirrored place went back to "Above the buffs" after a reload.

## [0.6.0] - 2026-09-29 (beta 7)

### Added
- Notifications for friends coming online (on, as a chat line) and guild members coming online (off by
  default), from the game's friend and guild events (Lua API 18). `/toolbox notify friends|guild on|off`.
- Skill levels gained and deaths: two new lines in the Today window (since midnight) and one in XP Detailed
  (this session). A level counts when a skill's trained level passes the highest it has been, so a scene's
  skill cap, or unlearning and relearning, doesn't count.
- Target HUD (`/toolbox target on`, or settings: Toolbelt, Target; off by default): your target's health
  and focus as bars and its effects as icons with the time left as a sweep, debuffs first, as the game's
  target frame shows it ("health hidden" for creatures that hide it). In the Toolbelt it has no text (the
  name and numbers are in the tooltip) and its bars are the same size as yours (the health bars' Size and
  Bar length). Where it goes (settings, Toolbelt, Target row, or `/toolbox target place top|bottom|left`):
  above the buffs (the default), under everything, or mirrored to the left of your health bars (its bars
  fill from the right, level with yours; up to 5 icons outward). With your health bars in the Toolbelt,
  above and under run across the whole Toolbelt: its bars start where yours do and its icons line up with
  your buffs. Above and on the left its space is kept with no target, so your bars and buffs don't jump
  when you pick one up; on the left that is a transparent blank area between the grip and your bars,
  labelled "Target" while settings are open. Creatures the
  game gives no display name ("Entity with no name (Stag_04_Large(Clone))") show a readable one ("Stag
  Large").
- Toolbox can show at most 8 HUD strips at once (a game limit); a strip past that now says so in chat
  instead of failing.
- Notifications can also go to chat, and each can play a sound (a new rising chime, `notify.ogg`, replaceable
  like the alerts): the dropdown next to each in settings offers Window, HUD or Chat, each with or without
  "+ sound". `/toolbox notify [<name>] via chat` and `/toolbox notify [<name>] sound on|off`.
- The guild message of the day notification uses the game's own guild message getter and change event
  (Lua API 18) when the client has them: a new message shows at once. Older clients keep reading it from
  the social summary.
- If the game refuses to write Toolbox's saved settings to disk, Toolbox says so in chat (at most every
  5 minutes) instead of failing silently.
- The Docs' Buff bar topic lists the cues that don't rely on colour (the debuff row, the blinking border,
  the alert sound, the seconds countdown, the sweep's size).

## [0.5.0] - 2026-09-29 (beta 6)

### Changed
- Needs a game client with Lua API 23 or newer (the live client's version); older clients skip Toolbox.
- The Toolbelt page in settings sets the whole thing up: Show the Toolbelt, and for the health bars,
  consumables bar and equipment bar one choice each: Off, Own strip or In Toolbelt (picking In Toolbelt
  switches the bar on, and the Toolbelt too). It's now the first page the settings window opens on.
- Health, focus and Vigor bars are thinner (half the text line, was 70%), so they read as separate bars
  with the strip no taller than before. `/toolbox vitals debug` also shows the size asked for next to the size laid out.
- Listed as "Toolbox: Toolbelt, HUDs, Trackers and more.", with a Support link to the project's page
  (github.com/shawnbutts/toolbox).
- The settings window's category dropdown is called Settings (was Show), and Getting started in the Docs
  mentions the Toolbelt. The Consumables & gear page points to the Toolbelt page for adding its bars.
- The price site is called SotANET (or by its address, shroudoftheavatar.net) everywhere; the short
  name used before is a different domain.
- The settings shortcut is suggested as Ctrl+; (the game doesn't use Shift as a modifier, so the old
  Ctrl+Shift+; suggestion couldn't work; a Ctrl+Shift+; set in the add-on manager is recorded as Ctrl+;).

### Fixed
- "Shroud.UI: this Row was destroyed" after switching the consumables bar off (glued or not), and
  the same risk for every HUD strip after a rebuild (gluing, or a strip rebuilt after the game's
  element limit): a strip that is rebuilt or removed now lets go of its old elements at once.

### Added
- Crafted counts what was made exactly on a game client with Lua API 24: each craft's result says what it
  made and how many (a craft of Crimson Pine Binding makes 4), counted as the craft finishes, not when
  you take it off the table. Leftovers such as an empty vial are listed apart, not as made. Older clients
  keep matching items taken off a station by name.
- Crafted and Gathered say when the game had more results than it could list ("+3 results the game didn't
  list"), so a total that's short is never shown as exact.
- A "Test connection" button under Estimated values (SotANET) in settings: looks up one item now, even
  with values off, and shows what happened under the button (and in chat), as `/toolbox dd values test` does.
- The name lists can be edited in settings: the buff bar's "Always group by name" (Buffs) and the
  consumables bar's "Always on it" and "Left out" names (Consumables & gear) each get a text box with
  Add and Remove, instead of only the chat commands.
- An empty buff bar (or Toolbelt) and consumables bar show their name while the settings window is
  open, so they can be found and placed before anything is on them.
- "Show seconds left near the end" (Buffs settings, or `/toolbox buffs countdown on|off|<seconds>`):
  whole seconds over the icon of a buff, debuff or consumable in its last 30 seconds (5-120). Off by
  default.
- Buff bar: "Always group these kinds" (Buffs settings, or `/toolbox buffs group cat <Category> on|off`)
  puts every buff of a category into the group slot, whatever its time left, e.g. Blessings.
- The Toolbelt: the buff bar with your health, focus and Vigor bars, consumables bar and equipment bar
  joined to it, one strip moved as one, now its own feature with its own settings category (which bars
  join it, only during combat, a summary of what's in it) and `/toolbox toolbelt` (`vitals|consumables|gear
  on|off`, `combat on|off`, `move x y`). The glue options moved there from HUD layout.
- Consumables bar, like the buff bar: long-lasting ones (the buff bar's "Group buffs lasting longer
  than") share one slot with a count, so seven Obsidian potions take one icon; "Most icons" caps the
  icons (the rest join that slot); and "Only during combat" on its own strip. `/toolbox consumables max
  <n>` and `combat on|off`.
- The consumables bar uses the game's buff categories (API 23): food, potions, weapon poisons and
  combat consumables (caltrops, bombs) by default, one checkbox per category in settings (or
  `/toolbox consumables cat <Category> on|off`). Names containing Scroll, Torch or Bait stay off it
  (`/toolbox consumables exclude add|remove <name>`). Older clients keep the name rules for food and
  potions. `/toolbox buffs raw` shows each buff's category; `/toolbox api` lists the new functions.
- Crafted and Gathered in Today Detailed: a Show dropdown switches between Looted, Crafted (items
  you took off crafting stations today, your crafts per recipe with exceptional and failed, and
  crafting XP; `/toolbox crafted`) and Gathered (what the nodes you harvested held, nodes, failed
  harvests and gathering XP; `/toolbox gathered`). Looted now leaves crafted and gathered items out;
  "Include crafted and gathered items" in settings (or `/toolbox dd include on`) puts them back.
  Crafted also lists the materials your crafts used (each recipe's ingredients times the crafts
  attempted; tools and optional ones left out), and, apart from what you made, anything else you took
  off a station (materials back, salvage returns). Needs a game client with Lua API 18.
- `/toolbox api` now also reports whether the game's craft and gather result events have fired (a
  line in chat the first time each does), with the fields of the first and last result and whether
  a crafted item's name matches the loot event's, to check them before the planned Crafted Today and
  Gathered Today windows are built on them. It also lists Vigor, and the docs' API 22.

## [0.4.0] - 2026-09-29 (beta 5)

Fifth beta. Buff sweeps that keep pace with the game's own bar, a consumables bar for food and
potions, an equipment bar with repair alerts, a Vigor bar, a reorganised settings window, lighter
Docs and version windows, and performance fixes found by new stress tests.

### Added
- Gear repair: an equipment bar (a HUD strip) shows worn items below a repair threshold (20% by
  default), each with a red sweep for the durability it has lost, lowest first; hover one for its
  durability. It hides when nothing needs repair, and shows every worn item while settings are open.
  Its icons follow the buff bar's icon size, and it can be glued to the buff bar as a third row under
  the debuffs (`/toolbox gear glue on`, or settings).
- A "Gear needs repair" notification when an item drops below the threshold, and again when it
  breaks. Settings has an Equipment bar section; `/toolbox gear` lists worn items' durability.
- Consumables bar: food and Obsidian potions in effect on their own bar, with the buff bar's sweep,
  soonest to run out first, and off the buff bar. Flashes red with the buff alert when one is about
  to run out, then it goes. Can be glued to the buff bar as a row under the debuffs;
  `/toolbox consumables add <name>` tracks other buffs (e.g. a weapon poison, if it shows as a buff).
- The XP and Today HUD strips are only built while their HUD form is chosen (Toolbox may have at
  most 8 HUD strips).
- A gold Vigor bar under health and focus, with its percentage; hover it for what Vigor adds to
  health regen, focus regen and critical chance. It shows once you are past the level where Vigor
  applies (needs a game client with Lua API 20). `/toolbox vitals vigor off` or settings hides it.

### Changed
- Settings window reorganised: a Show dropdown picks one category (XP & Today, Buffs, Consumables &
  gear, Health bars, Combat, Notifications, Sounds, HUD layout), built the first time it's picked, so
  opening settings creates far fewer elements (37 instead of about 240). It's wider (360 px).
  XP and Today each have one "Hidden / Window / HUD strip" choice instead of two checkboxes. Options
  that do nothing while their feature is off are greyed out. A new HUD layout category holds the glue
  options, every strip's position, and a summary of what shares a strip (and what falls back to its own
  when the buff bar is off). Alert sounds and volume have their own Sounds category.
- The Docs window (/toolbox help) shows one topic at a time, picked from a dropdown (each guide
  section, then Commands), each built the first time it's picked: it opens with 10 elements instead
  of about 70.
- The version window (/toolbox version) shows one version's changes at a time, picked from a
  dropdown (newest first), each built the first time it's picked: it opens with about 25 elements
  instead of the whole changelog's about 150.
- The store description and the project README list every current feature (they still described the
  add-on as it was two betas ago).
- Health & focus bars: the bar length can now go down to 20 (was 100), for a compact strip.

### Fixed
- Performance: once the settings window had been opened (the first-run welcome opens it), it kept
  updating its hidden labels every second (about 9 UI calls a second). It now only does that while shown,
  and refreshes them as it opens. Also: the XP totals are read once a second instead of twice, the
  health & focus bars allocate nothing on a quiet tick, and HUD strips are only shown or hidden
  when that changes.
- Performance with a lot going on (found by new stress tests): the "Gear needs repair" notification
  re-read all your equipment on every notification check (every second for the first minute after
  login); it now uses the equipment bar's reading, and still notifies as soon as an item changes.
  Today Detailed redrew its whole list every second; now only when something on it changes (with a
  full day's 250 items it made about 8x less garbage). The buff bar makes less garbage per buff.
- Buff bar: a buff whose skill applies several effects could get its sweep's length from the wrong
  one, so the sweep sat out of step with the game's bar. The full length now comes from the effect
  whose time left matches, read the way the game reports it.
- Buff bar: the sweep no longer lags behind the game's. The game only draws a sweep picture's
  position when the picture is created, so our sweeps stayed where they first appeared (they lined up
  after a /lua reload, then fell behind; under half covered at the expiry alert). Each step now puts
  a new picture in place: at most 8 a second for all sweeps together, the one furthest behind first
  (turning red at the expiry alert goes straight away). The same for the equipment bar. It also
  shows the nearest step for the middle of the half second it stays up.
- "Couldn't build the notify HUD: elements are being created too fast" at login. A HUD strip that
  runs into the game's limit on how fast add-ons may create elements is now built again a moment
  later, without an error in chat (only the strips that failed are built again); and one part failing
  at start-up no longer stops the others.

## [0.3.1] - 2026-09-28 (beta 4)

Fourth beta. Combat Detailed (damage by skill, the last minute as a chart, healing, targets, damage
types and recent fights), an XP-over-the-last-hour chart in XP Detailed, a performance pass that
leaves more room for other add-ons, and fixes for start-up errors.

### Changed
- Performance: Toolbox asks much less of the game each second, leaving more room for other
  add-ons. With every window open, idle, it now makes about 4 UI updates a second instead of about 100
  and a sixth of the garbage; in combat about a quarter of the UI updates and half the garbage.
  Windows only update what changed, Combat Detailed refreshes once a second, and the buff bar, combat
  HUD and XP chart reuse their data instead of rebuilding it.

### Added
- XP Detailed: the last hour as a column chart under each track (2-minute columns of XP gained,
  gold for adventurer, green for producer), with the best rate per hour. It follows the "Subtract
  XP lost" setting.
- Combat Detailed: a window that pops up when you hover the combat HUD (or /toolbox combat detail).
  Damage by skill as bars, longest first, with hits, crits and over-time ticks on hover; the last
  minute as a column chart, damage done up and damage taken down; and healing with the share wasted
  as overheal. For this fight or the whole session. Uses the per-skill combat details of Lua API 17.
  Also: Targets (damage to each creature, same-named ones kept apart, and how long each took to
  kill) and Damage types (bars split by element for damage done and taken), and Recent fights: the
  last 10 fights as DPS bars, newest first, with damage, taken, healing, kills and top skill on hover.
- /toolbox combat events prints the next combat events' fields, to check what the game sends.

### Fixed
- The XP HUD strip failed to load and its refresh then errored every second until the game turned
  Toolbox off. A strip that fails to build is now left empty instead of half-built, XP Detailed is
  built when first shown instead of at start-up (less to build at once), and the Docs and version
  windows share one window so Toolbox stays within the game's 8 windows per add-on.
- "Elements are being created too fast" errors at start-up with Combat Detailed pinned open: the
  charts use half as many elements, a pinned Combat Detailed opens a few seconds after start-up, and
  the first-run settings window opens a moment after the welcome.
- Combat events are now read whether the game hands them over as tables or as game objects (the
  buff list turned out to be game objects), so the combat HUD and the kill count can't silently
  miss them.

## [0.3.0] - 2026-09-28 (beta 3)

Third beta. Notifications (guild message, mail, rewards, ...) in a window or on a HUD strip;
the buff bar can replace the game's, groups long buffs, sorts by time left, flashes before a buff
runs out, can show only in combat, and finally reads the game's full buff durations and debuffs;
optional estimated item values from SotANET; alert sounds ship with the add-on (needs Lua API
15); XP keeps counting after XP is lost; and fixes for errors that could stop Toolbox.

### Added
- Buff bar: a buff about to run out flashes a red border for its last seconds (the alert time,
  sound or not). "Flash icons about to run out" in settings, /toolbox buffs flash on|off.
- XP: "Subtract XP lost (net change)" in settings. Off (the default), XP figures count gains only;
  on, XP lost (for example on death) is subtracted from last hour, XP/hour, session and today's XP,
  which can then go negative.
- Notifications: a window tells you what's new since you last saw it: your guild's message of the
  day, new mail, mail about to expire, ransoms, new rewards and guild applications. It opens at
  login, after a reload, or as soon as something changes, with everything new together; nothing
  already seen shows again. Each can be switched on or off in settings (Notifications) or with
  /toolbox notify <name> on|off; /toolbox notify show shows everything current, /toolbox motd the
  guild message.
- Notification HUD: any notification can go to a HUD strip instead of the window (settings, or
  /toolbox notify <name> via hud). It lists the latest 20, newest on top, one line each; hover a
  line for the whole notice. It shows when something arrives and hides after 10 seconds (or a
  time you choose, or never), and stays while the pointer is on it. While the settings window is
  open it shows so you can place it, with a short note when it has nothing to list yet.
- Buff bar: buffs with more than 15 minutes left (Obsidian potions, for example) share one slot at
  the end of the row with a count; hover it to see each one and its time left. A buff moves back
  onto the bar once it has less than that left. The time is a setting ("Group buffs lasting longer
  than", or /toolbox buffs group after <minutes>|off). To always group a buff by name:
  /toolbox buffs group add <name>, remove <name>, reset.
- Buff bar: "Replace the game's buff bar" hides the game's own bar while Toolbox's is showing, and
  "Click a buff to dismiss it" works like the game's right-click Dismiss. Both off by default, and
  only on game clients with Lua API 16 (/toolbox buffs replace on|off, dismiss on|off).
- Buff bar: buffs and debuffs are sorted by time left, the one that runs out soonest on the left.
  Buffs that never run out come next, and the long-lasting group stays at the right end.
- Buff bar: "Only during combat" shows the bar only while you're in combat (and 5 seconds after),
  so it can sit in your line of sight without being in the way. It also shows while the settings
  window is open, so you can place it. /toolbox buffs combat on|off. Alerts work either way.
  When the health & focus bars are glued to the buff bar, they hide and show with it.
- Today Detailed: optional estimated values. Each item shows its count times its 90-day average
  sale price from SotANET's public price list (player-uploaded receipts), and the header a total
  for the day; hover a value for the price each. Items with no recent sales stay blank. Off by
  default: switch on "Estimated values (SotANET)" in settings (or /toolbox dd values on) and
  Internet for Toolbox in the add-on manager. Only item names are sent; each price is kept for 24
  hours, across reloads and restarts (/toolbox dd values refresh looks them up again).
  /toolbox dd values test [item] checks the connection with one lookup and prints the answer.
- /toolbox api lists which newer game functions this client has (buff bar, crafting, friends and
  guild), to check the client against the docs.

### Changed
- Buff bar: the long-lasting slot's count has a dark outline, so it reads on light icons too.
- New debuff sound: a little longer (0.8 s), starting high and falling, so it carries in a fight.
- The alert sounds now come with the add-on (game clients at Lua API 15 or newer allow sounds in
  add-on packages), so there's nothing to copy by hand. Toolbox now needs Lua API 15. Your own
  sounds in the Lua folder (toolbox_buff_expiring.ogg, toolbox_debuff_landed.ogg) still win.
- /toolbox sounds debug is simpler; /toolbox sounds try is gone (sounds work in current clients).

### Fixed
- Buff bar: after a buff ran out while flashing red, the next buff to take its place kept the red
  shading. A slot is now cleared whenever a different buff moves into it.
- XP: after losing XP (for example on death), "last hour", XP/hour and today's XP stopped counting,
  on both adventurer and producer, until the total climbed back past its old high. A drop that
  holds for a few seconds is now accepted (and counted as no gain), and the two tracks are counted
  separately. /toolbox xp debug shows the numbers.
- Buff bar: debuffs weren't recognised (no debuff sound, no red row), and buff icons and full
  durations from the game's buff list were never read. The game hands add-ons its buff list as game
  objects rather than the documented plain tables, which Toolbox skipped; it now reads them.
- The debuff sound didn't play in game. The alert no longer depends only on the game's buff-change
  callback: the buff bar's own check notices a new debuff too. /toolbox buffs debug shows how many
  changes each one saw.
- Buff bar: a buff with two effects running (e.g. refreshed) shows the tooltip of the one that lasts
  longer. Buff names in the long-lasting list and in /toolbox buffs debug use only the first line
  of a long description, so a debug line is no longer cut short.
- Toolbox stopped with "pattern too complex" errors (and was disabled) when a buff had a very long
  description; the game's Lua gives up on a text pattern that standard Lua handles. The same could
  have happened with a long guild message. All such text is now trimmed without patterns.
- Buff bar: the sweep no longer lags the game's own buff bar. Buffs that load in after you log in
  (or zone) were taken for fresh casts, so their time left at that moment was remembered as their
  full length. Buffs that appear in the first 15 seconds after logging in, zoning or switching
  characters, or several at once, now count as already running. Lengths learned the old way are
  forgotten once; cast a buff again to teach it.
- Combat stats HUD: no more lines between the rows of the Dark background. It is now one flat
  black panel at the chosen opacity instead of the theme's panel look, whose shaded edges showed at
  every row.

## [0.2.1] - 2026-09-27 (beta 2)

Second beta: the XP and Today windows can be HUD strips, /tbx version opens a changelog window,
and fixes for the combat stats padding and the Docs command colours. Only the .ogg alert sounds
ship now.

### Added
- `/tbx version` also opens a version window: the same version line as in chat, then this
  changelog (newest first). `tools/build.py` bakes CHANGELOG.md into `toolbox/changelog.lua`,
  since the add-on can't read files; `--check` fails when it is out of date.
- The XP and Today windows can show as HUD strips instead (`/tbx xp hud`, `/tbx daily hud`, or
  "As a HUD strip" in settings): no title bar or frame, on the theme's dark panel, moved by the grip
  or `/tbx xp move <x> <y>`; the hover pop-ups work as over the windows. `window` switches back.

### Changed
- Only the `.ogg` alert sounds are shipped (beta zip, `tools/install.py`); the add-on no longer looks
  for a default `.wav`. A player's replacement (`Lua/toolbox_<name>.wav`) or custom path still can be one.

### Fixed
- Docs: the command list is in the same text colour as the rest (it was dimmer than its first line).
- Combat stats HUD: the values now have the same padding on the right as the names on the left.

## [0.2.0] - 2026-09-27 (beta 1)

First beta for hand-installing testers (`make beta`; see BETA.md). Highlights since 0.1.0: the XP
and XP Detailed windows with a hover pop-up, Today and Today Detailed (items gained), a buff bar
with clock sweeps and expiry / debuff alerts, health & focus bars (with glue to the buff bar), a
combat stats HUD, a settings window with Docs, a first-run welcome, and a settings shortcut key.
Full detail below.

### Added
- A shortcut key for the settings window (`Shroud.Keybind`), suggested as Ctrl+; (Shift can't be a
  modifier, so the requested Ctrl+Shift+; isn't possible). Players change it in the add-on manager
  under Keys. The settings window and `/toolbox key` show the current key and whether the game or
  another binding has it; if the game refuses the suggested key, the binding is added without one.
- Docs window (`/toolbox docs`, or the Docs button that replaces "Chat commands" in settings):
  getting started, a short guide to each feature and its options, tips (moving HUD strips, the
  Lock Status Movement setting, adding combat stats on the fly, sounds), and every command, listed
  from the command registry so it stays current. The first-run welcome points to it.
- `/toolbox version`: version, build (the git commit, stamped into `dist/` by `tools/build.py`,
  with `+` for uncommitted changes), API version, and how many copies of Toolbox are loaded (a
  second copy left in the Lua folder would share and tangle the global `Toolbox` table).
- Documentation for adding combat HUD stats on the fly: `/toolbox combat help` (every combat
  option, with the find / add / remove steps and examples), a clearer `/toolbox combat stats`, a
  visible hint in settings, and a step-by-step section in the store readme.
- Combat stats background: a Dark (theme `inset`) or Light (theme `@text`) panel behind the whole
  strip, or None, with its own opacity (default Dark at 70%) that doesn't fade the text
  (`/toolbox combat bg`, settings). Row names use normal text instead of dim, values bright.
- Combat stats HUD (`/toolbox combat`): fight timer, DPS (last 5 s and fight average, pet
  optional), damage taken and healing per second, crit % and avoided % from your combat chat
  lines, plus character stats you choose (`MagicResistance` by default; `/toolbox combat stat
  add <Name>`). Own Size and position; reset from chat or settings.
- Glue the health & focus bars to the buff bar (`/toolbox vitals glue on` or the settings
  checkbox): one HUD strip with health & focus on the left and buffs on the right, one grip and
  one remembered position, sized to what's showing. Unglued positions are kept for switching back.
- Health & focus bars flash when low: below a threshold (default 20%, `/toolbox vitals flash <n>`
  or the settings slider; can be turned off) the bar and its number swap to the theme's bright
  text colour every 0.4 s. A Test flash button (and `/toolbox vitals flash test`) flashes both
  bars for 5 s to preview it.
- Health & focus bars: show or hide the bars and the numbers separately (not both), and a
  None / Dark / Light background behind the numbers from the UI theme (`inset` / `card`
  classes). Settings has checkboxes and a dropdown; `/toolbox vitals text|bars on|off` and
  `/toolbox vitals bg none|dark|light`.
- Health & focus bars: a Size setting (75-250%, `/toolbox vitals size <n>` and a slider) that
  scales the text, bars, gap and strip together. The numbers now sit just after the bars
  (left-aligned, small gap) in a fixed-width box so both bars line up. The strip has its own size
  and no longer follows the global text size.
- Health & focus bars (`/toolbox vitals`): a movable HUD strip with health (red) and focus (blue)
  bars and "current / max", with width and position settings. Maximums come from the `Health` /
  `Focus` stats found with `/toolbox stats`; vigor isn't exposed to add-ons.
- `/toolbox stats [word]`: lists character stats matching a word (index, internal and displayed
  name, value) and how many matching ones are hidden from add-ons. For finding the stats behind
  own health / focus / vigor bars, which the docs don't name.
- Buff bar position controls: 10 px nudge buttons, Reset and a position readout in settings, and
  `/toolbox buffs move <x> <y>`. (Its drag grip is hidden while the game's HUD is locked.) The
  position is also remembered by the add-on, in case the game's own memory doesn't survive a reload.
- Buff bar (`/toolbox buffs`): buffs and debuffs as their skill icons on a HUD strip, debuffs
  outlined in red, with a clock-style sweep over each icon (`toolbox/clock.png`) instead of a
  countdown. Built from a fixed pool of slots.
- Alerts: a sound when a buff is about to run out (`/toolbox buffalert <1-60>`, default 10 s,
  fires once as the threshold is crossed) and when a new debuff lands (`/toolbox debuffalert`).
  Sounds are found at a custom path, then `Lua/toolbox_<name>.ogg`, then the package; missing
  files are silent. `/toolbox sounds` reports them and sets the volume. All in settings, with
  Test buttons.
- `tools/install.py` copies the alert sounds to `Lua/toolbox_<name>.ogg` (and `.wav` copies, when
  generated, to try as a custom path).
- The sweep now shows a buff's real progress when it was already running as the add-on started or
  reloaded (it used to treat every such buff as brand new). The full duration comes from the
  game's `TotalDuration`/`CurrentDuration` when they agree with the time remaining, otherwise from
  the add-on's own record kept across `/lua reload`. `/toolbox buffs debug` lists the timing data.
- Buff sweeps were wrong for buffs already running when the add-on started (a Light spell half
  used showed 13%): the game's `TotalDuration`/`CurrentDuration` are empty, so the first time
  left seen was taken as the full duration. Durations are now learned from casts seen while the
  add-on runs (saved per character as `buff_durations`); a buff with no known duration shows no
  sweep until it is cast again. Old saved reload timers (which could hold such wrong totals) are
  ignored, and a buff that briefly vanishes during a scene load keeps its timer.
- Buff timers count down on the add-on's own clock and follow the game's time remaining only
  when that value actually changes (a value jumping up is a recast). In game the sweep stalled
  and then jumped, which is what a value refreshed only now and then produces; the expiry alert
  was late for the same reason. `/toolbox buffs trace [name]` logs the game's raw values for 10 s, for the buffs whose rune or
  displayed name contains `name` (up to 8 without one); `debug` and `trace` show both names.
- The sweep has 120 steps (3 degrees each) instead of 24: with 24, a long buff such as a
  20-minute Light spell moved only every 50 s and looked frozen. `clock.png` is now 960 x 576
  (48 px frames, 88 KiB).
- The sweep turns red the moment a buff's expiry alert fires (a second, red set of frames in
  `clock.png`); a recast turns it back. The normal sweep is darker (82% instead of 62%).
- Sound Test buttons and `/toolbox sounds test` report the clip, channel and volume, then check
  whether the game is actually playing it, which tells a file that didn't decode apart from a
  volume problem.
- Alert sounds, generated by `art/alerts.py`: "buff about to run out" (`art/buff_expiring.ogg`,
  two soft falling chimes) and "enemy debuff landed" (`art/debuff_landed.ogg`, two quick hollow
  notes drooping down a minor triad over a low thump). Not in the package yet: the published
  packaging rules don't allow audio files, so they move into `toolbox/` once they do.
- Store icon: a carpenter's tool tote on a leather tile with a bronze frame (`toolbox/icon.png`,
  source in `art/icon.svg`).
- Today Detailed window (`/toolbox dailydetailed`, alias `dd`; pops up when hovering Today): the
  day's gold and kills plus every item gained today with its count. Settings has checkboxes to
  show it and to turn its hover pop-up off.
- Daily stats window (`/toolbox daily`, also in settings): gold picked up, kills by you or your
  pet, and adventurer / producer XP gained today. Resets at local midnight (midnight UTC if the
  local clock is unavailable); kept per character across reloads and relogs.
- Line spacing setting (`/toolbox spacing <0-12>` and a slider in settings). Text lines now have
  a fixed height that follows the text size, so smaller text makes the windows shorter.
- Hovering the compact XP window pops up the Session XP window after a short delay; it stays
  while the pointer is over either window. Can be turned off in settings.
- Compact XP window (`/toolbox compact`, also in settings): session time, current adventurer
  and producer pools, and XP earned on each in the last hour.
- `/toolbox config` opens a Toolbox Settings window: a text-size slider for the Session XP
  window and a checkbox to show or hide it.
- `/toolbox font <9-32>` sets the Session XP window's text size (saved per character).

### Fixed
- The settings shortcut suggested Ctrl+; ("Ctrl+Semicolon"), which showed as bound but never reached
  the add-on (0 presses), while a player-set Ctrl+Shift+; works despite the docs saying Shift is never
  a modifier. The suggestion is now Ctrl+Shift+; as first asked, then Ctrl+;, then none.
- In game no alert sound loaded from any path (all timed out). The sound docs say paths are relative
  to "the addon's Lua folder", which for a package may be `Lua/toolbox/`: each alert now also tries
  `.ogg` and `.wav` inside the package folder, `tools/install.py` copies them there for local testing
  (not part of the store package), the per-path wait is 2 s, and `/toolbox sounds debug` lists each
  path tried with what `ShroudLoadSound` answered.
- Alert sounds claimed "ready" while the game's sound list was empty, with a table (the same one
  for both) as their clip. A bare `local found` in the load loop apparently kept an old value in
  the game's Lua (MoonSharp), where standard Lua resets it to nil. Every local now starts with an
  explicit `= nil` (`tools/build.py` refuses bare declarations), and only a real clip name counts.
- The empty list also means the .ogg files never decoded in game. Each alert now tries
  `Lua/toolbox_<name>.wav` right after the .ogg; `tools/install.py` copies the .wav versions.
- Alert sounds never played in game: `ShroudListSound()` entries came back as tables, not the
  documented name strings, so the add-on recorded a table as the clip (the same one for both
  sounds) and could never find it again. Clip names are now read from strings, from a table's
  name field, or from a list wrapped in one more table; `/toolbox sounds debug` shows what the
  game returns, one level deep.
- Sound Test reported "the game's sound list was cleared" in game: the clip recorded at load time
  wasn't found by its exact name at play time. Playing now also matches any clip whose name contains
  the file's base name (as loading does). `/toolbox sounds debug` prints the game's raw sound list
  and what each alert recorded.
- The combat stats strip failed to build in game ("style color takes a number or a string"): a
  label style's colour could be nil, and the game's Lua (MoonSharp) passes a nil table entry on
  to the UI, unlike standard Lua. Labels now always get a theme colour. The same kind of nil was
  removed from buff icon textures, window positions and a Today row's tooltip, and the build now
  refuses table entries that end in "or nil".
- A HUD strip that fails to build no longer stops the others from building and showing; the error
  is reported in chat. `/toolbox combat debug` describes the combat strip (shown setting, build
  error, strip visibility, size, position). The combat rows no longer repeat an element id.
- The combat stats strip disappeared once it got a background: its rows were laid over the panel
  with a margin of minus the strip's width, but the game clamps margins to -64..256, so the rows
  were pushed out of the strip. The panel is now per-row slabs one line tall, with each row pulled
  up by its line height (well inside the limit). The test harness now clamps margins and paddings
  like the game.
- The buff bar couldn't be dragged past about two-thirds of the screen: its strip was always 20
  icon slots wide (invisible when empty), and the game keeps HUD frames on screen. The strip is
  now sized to the icons showing (one row without debuffs) and re-fits as buffs come and go.
- The Light number background showed nothing in game (the theme's `card` class draws no panel
  behind a label). Light is now a panel in the theme colour `@text` with dark numbers, on a
  wrapper so switching back to Dark still shows the `inset` panel.
- The drag grip at a HUD strip's top-left corner covered the first number (health & focus bars)
  or icon (buff bar): both strips now keep about 14 px free for it (`Toolbox.Window.GRIP`).
- Health & focus bars showed "--" and stayed empty in game: when the per-frame current value
  isn't a number they now read the `CurrentHealth` / `CurrentFocus` stats. `/toolbox vitals debug`
  shows each source.
- README: the "Development" heading had been dropped when the Buff bar section was added.
- Line spacing had no visible effect: label heights are now pinned with `minHeight`/`maxHeight`
  as well as `height`, so a theme class's minimum height can't override them. `/toolbox spacing`
  with no number now measures the laid-out line height.
- The "Show daily stats window" checkbox in settings now follows `/toolbox daily` and the
  window's close button (it only worked in one direction).

### Changed
- The first run also opens the settings window, after the welcome line (`/toolbox welcome` does both).
- `/toolbox help` opens the Docs window; the chat list of commands moved to `/toolbox commands`.
- `/toolbox` (or `/tbx`) with no argument opens the settings window instead of printing help;
  a one-time welcome line on first run says so, and the settings window opens with a short intro
  and a "Chat commands" button.
- Alert sounds: the defaults live in the add-on's folder (`Lua/toolbox/<name>.ogg`/`.wav`); a
  replacement in the Lua folder beside it (`Lua/toolbox_<name>`) wins. The package-relative guesses
  are gone (paths are Lua-root relative), and `tools/install.py` no longer writes to the Lua folder.
- HUD strips are owned by `hud.lua` (`Toolbox.Hud`): the buff bar and the health & focus bars build
  only their content, and the HUD puts it in one strip each or a shared glued strip, sizes it and
  remembers its position.
- HUD position controls (settings rows and the `move` command) are shared by the buff bar and the
  health & focus bars (`Toolbox.Window.HudMover`, `Toolbox.Config.PositionRows`, `Toolbox.MoveCommand`).
- The hover pop-up logic is shared (`hover.lua`) between XP / XP Detailed and Today / Today Detailed.
- Window names and commands: the compact window is now **XP** (`/toolbox xp`), and the old
  Session XP window is **XP Detailed** (`/toolbox xpdetailed`, alias `xpd`). `/toolbox compact`
  is gone. Window positions and settings carry over.
- The build allows `os.date` / `os.time` (for the daily reset); other `os` and all `io` use is
  still refused.
- Lower minimum window heights (Session XP 60, compact 50) now that lines can be tighter.
- "Next level" and "Last hour" lines use the normal text colour instead of the dimmed one.
- Sample history now covers the last hour (was 10 minutes); the session is stored in saved
  vars once per tick instead of on every XP event.
- More compact Session XP window: level and % share the track heading, gains and rates share
  one line, and elapsed time sits beside Reset. Smaller default text (12), a smaller default
  size, and a lower minimum size (160x100). Content scrolls when the window is made smaller.
- The "Next level" line always shows the XP still needed, and says why there is no time
  estimate ("no XP gained yet", "max level") instead of a bare `--`.
- 10px left/right gutter in the Session XP window so the progress bars no longer touch the edge.

## [0.1.0] - 2026-09-27

### Added
- `/toolbox` and `/tbx` slash commands with `help`, `xp` and `reset`.
- Session XP tracking for adventurer and producer XP from the total XP values:
  elapsed time, XP gained, XP/hour for the session and the last 10 minutes,
  level, % through the level and estimated time to the next level.
- "Session XP" window (Shroud.UI) with a Reset button; remembers whether it is
  open and where it is.
- Sessions survive `/lua reload`; a new login starts a new session.
