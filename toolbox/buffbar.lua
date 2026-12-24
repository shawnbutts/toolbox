-- Toolbox: buffbar.lua
-- A buff bar (/toolbox buffs): your buffs and debuffs as their real skill icons on a HUD
-- strip, with a clock-style sweep over each icon instead of a time readout, soonest to run out on
-- the left (permanent effects, then the long-lasting group, at the right end). Plus two
-- alerts that work whether or not the bar is shown:
--   * a buff is about to run out: fires once when a buff's remaining time crosses the
--     player's threshold (a buff that starts below it never fires);
--   * a debuff landed: fires when a debuff you didn't have appears (the API doesn't say
--     who applied it).
--
-- "Only during combat" (opt-in) shows the bar only in combat mode (and BB.COMBAT_LINGER seconds
-- after), or while the settings window is open so it can be placed; alerts run either way.
--
-- From API 16 two opt-in settings: "Replace the game's buff bar" hides the game's own bar
-- (ShroudSetBuffBarVisible; never saved by the game and released on reload, so it's asserted
-- again every tick while wanted), but only while this bar is actually showing; and "Click to
-- dismiss" makes a click on an icon dismiss that buff (ShroudDismissBuff, which needs the
-- player's click: never from a timer). Both are feature-detected.
--
-- Long-lasting buffs (Obsidian potions last days, and several can run at once) are grouped
-- into one slot at the end of the buff row: a count over the first one's icon, with each
-- buff and its time left in the tooltip. A buff goes there when it has more than
-- "group after" left (default 15 minutes; it moves back onto the bar once it drops below), or
-- when its name matches the player's list (a power-user extra, empty by default).
--
-- Data: ShroudGetPlayerBuff() (grouped by rune: IsDebuff, IconId) is read when
-- ShroudOnBuffsChanged fires; the flat per-effect list (names, time remaining, tooltips)
-- every BB.TICK seconds. Icons are a fixed pool of slots built once: changes only update
-- textures, frames, tooltips and visibility (element creation is rate-limited).

local T = Toolbox
local BB = {}
Toolbox.BuffBar = BB

local UI = T.UI
local FRAME_ID = "toolbox_buffs"
local PERIODIC = "toolbox_buffbar"

BB.TICK = 0.5                 -- seconds between updates (sweep + alerts)
BB.GROUP_TIP_EVERY = 3        -- seconds between remakes of a group slot's tooltip (unless its count changes)
-- The sweep on buff, consumable and target icons is the game's own cooldown wedge, run by the game
-- (SetSweepTimer, API 25): set once per cast and again only when the start moves by more than
-- BB.TIMER_SLACK seconds, the length changes or it turns red. BB.WARN_COLOR is the red of the expiry alert.
BB.TIMER_SLACK = 0.5
BB.WARN_COLOR = "#7a0a05cc"
BB.BUFF_SLOTS, BB.DEBUFF_SLOTS = 20, 10
BB.refusedTold = {}                 -- saved effect-sound paths UseFile refused, told in chat once a session
BB.SIZE_MIN, BB.SIZE_MAX, BB.SIZE_DEFAULT = 20, 64, 32   -- 64: overlays pull back -s, margins clamp at -64
BB.ALERT_MIN, BB.ALERT_MAX, BB.ALERT_DEFAULT = 1, 60, 10
BB.GAP = 3
BB.GROUP_DEFAULT = {}               -- name parts grouped by default: none (the time rule does it)
-- Earlier defaults, cleared when found saved as they were: the Obsidian potions' rune names.
BB.GROUP_OLD_DEFAULTS = {
  { "Obsidian" },
  { "BlessingOfCapacity", "BlessingOfConservation", "BlessingOfExpedience", "BlessingOfPrecision",
    "BlessingOfPrevention", "BlessingOfReclamation", "BlessingOfStamina" },
}
-- "Group buffs lasting longer than": the choices (seconds; 0 = off; "game" = the game's own option) and the default.
-- The game's buff bar has the same option, "stack buffs lasting longer than": UIOptions.LongBuffGroupMinutes, in
-- minutes (API 64; the id found by the owner with /toolbox options, 2026-12-24: 30 there, default 15). "game" is the
-- default (owner, same day), and a save holding 900, the old default, is moved to it once (`groupAfterV`).
BB.GROUP_AFTER_CHOICES = {
  { "game", "Same as the game" }, { 0, "Off" },
  { 300, "5 minutes" }, { 600, "10 minutes" }, { 900, "15 minutes" }, { 1800, "30 minutes" },
  { 3600, "1 hour" }, { 7200, "2 hours" }, { 14400, "4 hours" }, { 43200, "12 hours" }, { 86400, "1 day" },
}
BB.GROUP_AFTER_DEFAULT = "game"
BB.GROUP_AFTER_FALLBACK = 900     -- seconds, while the game's option can't be read
BB.GAME_GROUP_OPTION = "UIOptions.LongBuffGroupMinutes"
BB.GAME_GROUP_RETRY = 10          -- seconds between reads of it while it can't be read
-- "Don't repeat a sound for the same effect within" (owner, 2026-10-07): an effect whose expiry or debuff alert came
-- less than this long after its previous one stays quiet; each alert starts the time again, so a combat staple
-- sounds once a fight. The two alerts are counted apart. Seconds; 0 = off (the default).
BB.REPEAT_CHOICES = {
  { 0, "Off" }, { 30, "30 seconds" }, { 60, "1 minute" }, { 120, "2 minutes" }, { 300, "5 minutes" },
  { 600, "10 minutes" },
}
BB.GROUP_MAX = 20                  -- name parts kept
BB.GROUP_LEN = 40                  -- characters per name part
BB.HOME = { 40, 220 }         -- where the bar starts, and where Reset puts it
BB.NUDGE = 10                 -- pixels per nudge button press
BB.DEBUFF_SUPPRESS = 3        -- seconds after start / a scene change with no debuff alerts
-- Seconds after start, a scene change or a character change during which newly seen buffs count
-- as already running, not cast. At login the buff list fills in well after the add-on starts:
-- buffs taken for casts then had their time left learned as their full duration, and the sweep
-- lagged the game's for the rest of the run (found in game 2026-09-28).
BB.SETTLE = 15
BB.COMBAT_LINGER = 5          -- seconds the bar stays after combat ends ("only during combat")
BB.DEBUFF_COOLDOWN = 1        -- at most one debuff sound a second

-- The clock sprite sheet (art/clock.py), for the equipment bar's wear (a still picture): FRAMES frames
-- in a COLS x ROWS grid, once per SET stacked top to bottom: set 0 is the normal (dark) one, set 1 the
-- warning (red) one. 120 frames: 3 degrees each.
BB.CLOCK = { path = "toolbox/clock.png", FRAMES = 120, COLS = 20, ROWS = 6, SETS = 2 }

-- ---------------------------------------------------------------------------
-- Model (no API calls)
-- ---------------------------------------------------------------------------

-- A buff's full duration in seconds from its ShroudGetPlayerBuff() Effects, or nil.
-- CONFIRMED in game 2026-09-28 (`/toolbox buffs raw`): TotalDuration is the full length in seconds
-- and CurrentDuration the seconds left. A rune can apply several effects of different lengths, and
-- `remaining` is the rune's (its longest-running effect's), so the total comes from the effect whose
-- time left matches it. (This used to also accept milliseconds and "CurrentDuration = time elapsed",
-- guesses from before the fields could be read, and took the LONGEST total that fitted any of them:
-- another effect of the same rune could then set the sweep's length, putting it out of step with the
-- game's bar.)
function BB.TotalFromEffects(remaining, effects)
  if type(remaining) ~= "number" or remaining <= 0 or type(effects) ~= "table" then return nil end
  local best, bestGap = nil, nil
  for _, e in ipairs(effects) do
    local tot, cur = nil, nil
    if type(e) == "table" then tot, cur = e.TotalDuration, e.CurrentDuration end
    if type(tot) == "number" and type(cur) == "number" and tot > 0 and tot >= remaining - 0.5 then
      local gap = math.abs(cur - remaining)
      if gap <= 1.5 and (bestGap == nil or gap < bestGap or (gap == bestGap and tot > best)) then
        best, bestGap = tot, gap
      end
    end
  end
  return best
end

-- Tracks one buff's timer and returns st, fraction remaining (0..1) or nil when there is no
-- timer or its full duration isn't known, true when the expiry alert should fire now, and the
-- remaining seconds used.
--
-- Time left counts down from each run's end time (st.endAt, on the T.Now() clock), which
-- follows the game's value whenever it changes; a value that jumps up is a recast.
--
-- The sweep needs the full duration, which the game doesn't give (in game, TotalDuration /
-- CurrentDuration are nil). A run's total is trusted (st.trusted) only when:
--   * `fresh`: the buff appeared while the add-on was running, so its first time left IS
--     its full duration (also every recast);
--   * `known`: a duration from TotalFromEffects, a timer remembered across a reload, or one
--     learned from an earlier cast.
-- Otherwise (a buff already running when the add-on started, never seen cast) there is no
-- sweep rather than a wrong one. The expiry alert only needs time left, so it always works.
-- st.warned stays true for the rest of a run once the alert has fired (the sweep turns red).
-- A new run for BB.Track (a plain function, not a closure made on every call: Track runs for every
-- buff twice a second).
local function newRun(now, api, threshold, known, seenFromStart)
  local run = { endAt = now + api, api = api, armed = api > threshold, warned = false }
  if seenFromStart then
    run.total, run.trusted, run.learn = api, true, true
  elseif known then
    run.total, run.trusted = known, true
  else
    run.total, run.trusted = api, false
  end
  return run
end

-- A recast puts back most of a buff's time: the time left must jump by more than this share of its length
-- (and BB.RECAST_MIN seconds). The game corrects the time left of long buffs now and then by a few seconds;
-- taken for a recast, each correction re-armed the expiry alert, and near the end the sound looped while
-- the sweep jumped back and forth (reported on 0.8.0, 2026-10-01).
BB.RECAST_SHARE, BB.RECAST_MIN = 0.25, 1.5

function BB.Track(st, api, threshold, known, now, fresh)
  if type(api) ~= "number" or api <= 0 then return st, nil, false, nil end
  now = now or T.Now()
  if type(known) ~= "number" or known < api - 0.5 then known = nil end
  if not st then
    st = newRun(now, api, threshold, known, fresh)
  elseif api ~= st.api then
    local jump = api - math.max(0, st.endAt - now)
    if jump > math.max(BB.RECAST_MIN, BB.RECAST_SHARE * st.total) then
      st = newRun(now, api, threshold, known, true)   -- time went up a lot: a recast, seen from its start
    else
      st.endAt, st.api = now + api, api  -- follow the game's value (a correction: same run)
    end
  end
  local remaining = st.endAt - now
  if remaining < 0 then remaining = 0 end
  -- A known duration wins, except on the tick a run was seen starting (its own first time left
  -- is exact; a learned or remembered one may be out of date).
  if known and not st.learn then st.total, st.trusted = known, true end
  if remaining > st.total then st.total = remaining end
  st.last = remaining
  -- armed once per run (newRun): a correction lifting the time left back over the threshold doesn't
  -- re-arm it, so the alert sounds once
  local fire = false
  if st.armed and remaining <= threshold then
    st.armed, st.warned, fire = false, true, true
  end
  local fraction = (st.trusted and st.total > 0) and remaining / st.total or nil
  return st, fraction, fire, remaining
end

-- Consumables by rune name (the API has no item categories). FOUND in game 2026-09-28 (`/toolbox buffs
-- raw`): food is RuneFood_<dish> (e.g. RuneFood_Stew_Dragon, 8 h), the Obsidian potions BlessingOf<x>
-- (7 days). NOT potions: POT_Blessing_* and Rune_Reward_Blessing_Shrine_* are shrine blessings (owner).
-- Weapon poisons: not seen yet (unknown whether they show as a buff on the player at all).
BB.CONSUMABLE_PREFIXES = { { "RuneFood_", "food" }, { "BlessingOf", "potion" } }

-- "food", "potion" or "extra" (a name part the player added) for a rune name / displayed label, or nil.
function BB.ConsumableKind(name, label, extra)
  if type(name) ~= "string" then return nil end
  for _, p in ipairs(BB.CONSUMABLE_PREFIXES) do
    if name:sub(1, #p[1]) == p[1] then return p[2] end
  end
  local lname, llabel = name:lower(), type(label) == "string" and label:lower() or ""
  for _, part in ipairs(extra or {}) do
    local l = part:lower()
    if l ~= "" and (lname:find(l, 1, true) or llabel:find(l, 1, true)) then return "extra" end
  end
  return nil
end

-- The game's buff categories (API 23), in its order; ShroudBuffCategories replaces this where it exists.
-- A key the add-on doesn't know (a later client) counts as "Other".
BB.CATEGORIES = { "Other", "Food", "Potion", "Blessing", "Poison", "Skill", "Song", "Pet", "Consumable",
                  "Equipment", "Event", "Environment", "Creature" }

local function knownCategory(key)
  for _, k in ipairs(BB.CATEGORIES) do
    if k == key then return true end
  end
  return false
end

local function containsAny(name, label, parts)
  local lname, llabel = name:lower(), type(label) == "string" and label:lower() or ""
  for _, part in ipairs(parts or {}) do
    local l = part:lower()
    if l ~= "" and (lname:find(l, 1, true) or llabel:find(l, 1, true)) then return true end
  end
  return false
end

-- Whether a buff goes on the consumables bar (pure). `category`: the game's (API 23) or nil on an older
-- client (then the name rules, BB.ConsumableKind, stand for Food and Potion). `cats`: category -> true for
-- the ticked ones. `exclude`: name parts left out ("scroll": the Consumable category mixes combat items
-- like caltrops with scrolls, torches and bait; owner, 2026-09-29). `extra`: name parts always taken.
-- Debuffs never (a poison on you is Poison + IsDebuff).
function BB.TakesConsumable(name, label, category, debuff, cats, exclude, extra)
  if debuff or type(name) ~= "string" then return false end
  if containsAny(name, label, exclude) then return false end
  if containsAny(name, label, extra) then return true end
  local cat = category
  if cat == nil then
    local kind = BB.ConsumableKind(name, label, nil)
    if kind == "food" then cat = "Food" elseif kind == "potion" then cat = "Potion" end
  elseif not knownCategory(cat) then
    cat = "Other"
  end
  return cat ~= nil and cats[cat] == true
end

-- Clock frame for a fraction remaining: 0 = full time left (no shading). The NEAREST frame: rounding
-- down kept the shading behind the true position by up to a frame (1/120 of the buff; 7.5 s of a
-- 15-minute one), and the game's own bar sweeps smoothly (reported 2026-09-28: "ours lags behind").
function BB.Frame(fraction)
  local n = BB.CLOCK.FRAMES
  local k = math.floor((1 - fraction) * n + 0.5)
  if k < 0 then k = 0 end
  if k > n - 1 then k = n - 1 end
  return k
end

-- UV rectangle (x, y, w, h as fractions, top-left origin) of a clock frame, from the
-- warning (red) set when `warn` is true.
function BB.FrameUV(k, warn)
  local c = BB.CLOCK
  local rows = c.ROWS * c.SETS
  local row = math.floor(k / c.COLS) + (warn and c.ROWS or 0)
  return (k % c.COLS) / c.COLS, row / rows, 1 / c.COLS, 1 / rows
end

-- Names in `now` that aren't in `before` (both sets name -> true).
function BB.NewNames(before, now)
  local out = {}
  for name in pairs(now) do
    if not before[name] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- Whether a buff with `remaining` seconds left goes in the group by time: more than `after`
-- left (after > 0). Permanent effects (0 or less) don't: they have no time to go by.
function BB.GroupedByTime(remaining, after)
  return type(after) == "number" and after > 0 and type(remaining) == "number" and remaining > after
end

-- The label for a "group after" value in seconds ("15 minutes"), or nil when it isn't a choice.
function BB.GroupAfterLabel(seconds)
  for _, c in ipairs(BB.GROUP_AFTER_CHOICES) do
    if c[1] == seconds then return c[2] end
  end
  return nil
end

-- The label for a "don't repeat" value in seconds ("2 minutes"), or nil when it isn't a choice.
function BB.RepeatLabel(seconds)
  for _, c in ipairs(BB.REPEAT_CHOICES) do
    if c[1] == seconds then return c[2] end
  end
  return nil
end

-- Whether an alert for `name` at `now` repeats one under `gap` seconds before it. `seen` = { [name] = time of its
-- last alert }, updated: every alert starts the quiet time again, sounded or not.
function BB.Repeats(seen, name, now, gap)
  local last = seen[name]
  seen[name] = now
  return gap > 0 and last ~= nil and now - last < gap
end

-- True when the rune name or the displayed name contains one of the name parts (any case).
function BB.Grouped(name, label, parts)
  local a, b = (name or ""):lower(), (label or ""):lower()
  for _, part in ipairs(parts or {}) do
    local p = part:lower()
    if p ~= "" and (a:find(p, 1, true) or b:find(p, 1, true)) then return true end
  end
  return false
end

-- Time left in the two biggest units: 612000 -> "7d 2h", 7260 -> "2h 1m", 245 -> "4m 5s", 9 -> "9s".
-- Nothing known (nil, negative, 0 for a permanent effect) -> "".
function BB.ShortTime(s)
  if type(s) ~= "number" or s <= 0 then return "" end
  s = math.floor(s)
  local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
  if d > 0 then return string.format("%dd %dh", d, h) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  if m > 0 then return string.format("%dm %ds", m, s % 60) end
  return string.format("%ds", s)
end

-- Sorts { name, remaining } entries in place: soonest to run out first, buffs that never run
-- out (0 or less: permanent, or no time given) last; ties by name, so the order stays put.
local function byExpiry(x, y)
  local a = (type(x.remaining) == "number" and x.remaining > 0) and x.remaining or math.huge
  local b = (type(y.remaining) == "number" and y.remaining > 0) and y.remaining or math.huge
  if a ~= b then return a < b end
  return x.name < y.name
end

function BB.SortByExpiry(list)
  table.sort(list, byExpiry)             -- one comparison function, not a new one per call
  return list
end

-- The group slot's tooltip: a heading line, then "name: time left" per buff, longest first.
-- `list` is { { label, remaining } }.
function BB.GroupTooltip(list)
  local sorted = {}
  for i, g in ipairs(list) do sorted[i] = g end
  table.sort(sorted, function(x, y)
    local a, b = x[2] or 0, y[2] or 0
    if a ~= b then return a > b end
    return x[1] < y[1]
  end)
  local lines = { "Long-lasting buffs (" .. #sorted .. ")" }
  for _, g in ipairs(sorted) do
    local left = BB.ShortTime(g[2])
    lines[#lines + 1] = g[1] .. (left ~= "" and (": " .. left) or "")
  end
  return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------------
-- Live state
-- ---------------------------------------------------------------------------

local prefs = {}
local runes = {}          -- rune name -> { debuff, icon, total } from ShroudGetPlayerBuff
local remembered = {}     -- rune name -> { total, remaining, at } saved before a reload
local learned = {}        -- rune name -> full duration (s), seen from a cast (saved: buff_durations)
local preexisting = {}    -- names already present when the add-on started (not seen cast)
local sceneQuietUntil = 0 -- buffs first seen before this (start, scene load) aren't "fresh"
local lastPlayer = nil    -- the character seen last tick (a change settles like a scene load)
local lastSeen = {}       -- names in the effect list last tick
local inCombat = false    -- the game's combat mode
local combatUntil = 0     -- "only during combat": still shown until this T.Now() after combat
local lastShown = nil     -- BB.IsShown() at the last tick, to refresh the HUD when it changes
BB.GRACE = 10             -- seconds a vanished buff keeps its timer (scene loads)
local lastTimerSave = -math.huge
BB.TIMER_SAVE = 30        -- seconds between saves of the running timers (for a reload; 5 before the owner's timed
                          -- /toolbox perf, 2026-10-14: up to 23 ms each in game)
local debuffs = {}        -- debuff names seen at the last change (set)
local timers = {}         -- rune name -> BB.Track state
local quietUntil = 0      -- no debuff alerts before this T.Now()
local quiet = {}          -- muted effect names -> true (BB.ReadQuiet, from prefs.quiet)
local loudNames, expiringNames, gainedNames, playedPaths = {}, {}, {}, {}   -- reused by the alerts
local wasDebuff = {}      -- names seen as debuffs this session (BB.UsualWhen)
BB.recent = {}            -- names that alerted this session, newest first (BB.NoteAlert)
local alertedAt = { debuff = {}, expire = {}, gain = {} }   -- per alert, name -> T.Now() of its last alert (BB.Repeats)
function BB.IsRepeat(kind, name) return BB.Repeats(alertedAt[kind], name, T.Now(), prefs.repeatQuiet or 0) end
local lastDebuffSound = -math.huge
local content = nil       -- the icon rows (in a strip owned by Toolbox.Hud)
local contentW, contentH = 0, 0
local slots = { buffs = {}, debuffs = {}, consumables = {} }
local clockTex = -1
-- Toolbox.Consumables (the bottom of this file): declared here so the buff bar's tick can hand it
-- food and potions.
local K = {}
Toolbox.Consumables = K
-- The buff block (end of the file): its own strip, every effect, no grouping (filled from BB.Tick).
local MB = {}
Toolbox.BuffBlock = MB
local kContent = nil      -- the consumables bar's row (its own strip, or a row of the buff bar when glued)
local kCount = 0          -- consumables showing on it
local group = nil         -- the long-lasting buffs' slot { row, icon, count, ... }
local groupedCache = {}   -- rune name -> grouped? (a rune's displayed name doesn't change)
local stockHidden = false -- we asked the game to hide its own buff bar

local function defaults()
  local parts = {}
  for i, p in ipairs(BB.GROUP_DEFAULT) do parts[i] = p end
  return { show = false, size = BB.SIZE_DEFAULT, expire = true, expireSeconds = BB.ALERT_DEFAULT, debuff = true,
           group = parts, groupAfter = BB.GROUP_AFTER_DEFAULT, groupAfterV = 1, replaceStock = false,
           clickDismiss = false,
           combatOnly = false, flash = true, repeatQuiet = 0, effectSounds = {} }
end

local function savePrefs()
  T.Save("buffbar", prefs)
end

local readEffects = nil
local labelFor = nil

-- A buff's displayed name without the game's colour markup ([c][27E833]...[-][/c]).
-- Only its first line, at most BB.LABEL_MAX characters: some descriptions run to several long
-- lines (one cut the debug line short and, with a pattern, stopped the add-on; 2026-09-28).
BB.LABEL_MAX = 60
function BB.PlainLabel(label, fallback)
  if type(label) ~= "string" or label == "Invalid" then return fallback end
  label = label:gsub("%[%x%x%x%x%x%x%x?%x?%]", ""):gsub("%[%-%]", ""):gsub("%[/?%a%]", "")
  label = T.Trim(label)
  local eol = label:find("[\r\n]")
  if eol then label = T.Trim(label:sub(1, eol - 1)) end
  if #label > BB.LABEL_MAX then label = T.Trim(label:sub(1, BB.LABEL_MAX - 3)) .. "..." end
  return label ~= "" and label or fallback
end

-- The name to show: the tooltip's first line, the buff's own name ("Blessing of Atos"); else the game's
-- description, which for a rune with several effects is its first effect's benefit ("+5 Health"; 2026-10-08),
-- and the same for other buffs giving it; else `fallback`.
local function plainLabel(index, fallback)
  local title = BB.PlainLabel(ShroudGetBuffTooltip(index), nil)
  if title and not BB.IsTimeLine(title) then return title end
  return BB.PlainLabel(ShroudGetBuffDescription(index), fallback)
end

-- What the player's name parts (grouping, the consumables' rules) are matched against: the name shown and the
-- description, so a part chosen from either still matches.
local function matchLabel(index, fallback)
  local title = plainLabel(index, fallback)
  local desc = BB.PlainLabel(ShroudGetBuffDescription(index), nil)
  return (desc and desc ~= title) and (title .. "\n" .. desc) or title
end

-- The game's "stack buffs lasting longer than", in seconds (0 = off), or nil when it can't be read. Kept, read
-- again on ShroudOnOptionChanged (BB.OnOptionChanged) and, while unreadable, every BB.GAME_GROUP_RETRY s.
local gameAfter, gameAfterTry = nil, -math.huge
function BB.ReadGameGroupAfter()
  gameAfterTry = T.Now()
  local ok, v = pcall(ShroudGetOption, BB.GAME_GROUP_OPTION)
  if ok and type(v) == "number" and v == v and v >= 0 and v < 1000000 then
    gameAfter = math.floor(v * 60 + 0.5)
  else
    gameAfter = nil
  end
  return gameAfter
end

function BB.GameGroupAfter()
  if gameAfter == nil and T.Now() - gameAfterTry >= BB.GAME_GROUP_RETRY then BB.ReadGameGroupAfter() end
  return gameAfter
end

-- The "group after" limit in use, in seconds (0 = off): the player's choice, or the game's option.
function BB.GroupAfter()
  local v = prefs.groupAfter or BB.GROUP_AFTER_DEFAULT
  if v == "game" then return BB.GameGroupAfter() or BB.GROUP_AFTER_FALLBACK end
  return v
end

-- The limit as words: "30 minutes", "(off)", "the game's setting (30 minutes)".
function BB.GroupAfterText()
  local v = prefs.groupAfter or BB.GROUP_AFTER_DEFAULT
  local secs = BB.GroupAfter()
  local words = secs <= 0 and "off" or (BB.GroupAfterLabel(secs) or T.FormatDuration(secs))
  if v ~= "game" then return secs <= 0 and "(off)" or words end
  return "the game's setting (" .. (BB.GameGroupAfter() and words or ("unreadable, so " .. words)) .. ")"
end

-- The game's option changed (core's ShroudOnOptionChanged).
function BB.OnOptionChanged(id)
  if id ~= BB.GAME_GROUP_OPTION then return end
  BB.ReadGameGroupAfter()
  if (prefs.groupAfter or BB.GROUP_AFTER_DEFAULT) == "game" and content and prefs.show then BB.Tick() end
end

-- A buff's display name, remembered by rune name (it doesn't change; read once, not twice a second).
local labels, matchLabels = {}, {}
function labelFor(e)
  local l = labels[e.name]
  if not l then
    l = plainLabel(e.index, e.name)
    labels[e.name] = l
  end
  return l
end

-- matchLabel, remembered the same way.
local function matchFor(e)
  local l = matchLabels[e.name]
  if not l then
    l = matchLabel(e.index, e.name)
    matchLabels[e.name] = l
  end
  return l
end

-- Whether a buff goes in the long-lasting group (debuffs never do): by time left, or by name.
local function isGrouped(e)
  if BB.GroupedByTime(e.remaining, BB.GroupAfter()) then return true end
  -- a category the player always groups (API 23), permanent effects included
  local rune = runes[e.name]
  if rune and rune.category and prefs.groupCats and prefs.groupCats[rune.category] then return true end
  local g = groupedCache[e.name]
  if g == nil then
    g = BB.Grouped(e.name, matchFor(e), prefs.group)
    groupedCache[e.name] = g
  end
  return g
end

-- ---------------------------------------------------------------------------
-- The game's grouped buff list, as plain data
-- ---------------------------------------------------------------------------
-- The docs describe ShroudGetPlayerBuff() entries as tables; in game (2026-09-28) they are game
-- objects (userdata "LuaManager+RuneEffects"), which `pairs` can't walk and which every
-- `type(x) == "table"` check here skipped: no debuff flag, icon or Effects was ever read (so no
-- debuff sound, and no full durations). BB.ReadRunes copies the documented fields into tables.

-- Field `k` of a table or game object, or nil when it can't be read (one shared reader: no closure per call).
local function readField(obj, k) return obj[k] end
local function field(obj, k)
  local ty = type(obj)
  if ty ~= "table" and ty ~= "userdata" then return nil end
  local ok, v = pcall(readField, obj, k)
  if ok then return v end
  return nil
end

-- A list from the game as a Lua list: a table (1-based), or a game-side list (userdata) with
-- Count, indexed from 0 (C#) or else from 1.
local function items(list)
  local out = {}
  if type(list) == "table" then
    for i, v in ipairs(list) do out[i] = v end
    return out
  end
  if type(list) ~= "userdata" then return out end
  local n = field(list, "Count")
  if type(n) ~= "number" then
    local ok, len = pcall(function() return #list end)
    n = (ok and type(len) == "number") and len or 0
  end
  local base = (n > 0 and field(list, 0) == nil) and 1 or 0
  for i = base, base + n - 1 do
    local v = field(list, i)
    if v ~= nil then out[#out + 1] = v end
  end
  return out
end

BB.RUNE_FIELDS = { "RuneName", "RuneId", "IsDebuff", "IconId", "StackCount", "Category" }   -- Category: API 23
BB.EFFECT_FIELDS = { "Description", "Value", "CurrentDuration", "TotalDuration", "TotalTick" }

-- ShroudGetPlayerBuff()'s answer as { { RuneName, RuneId, IsDebuff, IconId, StackCount,
-- Effects = { { Description, Value, CurrentDuration, TotalDuration, TotalTick } } } }.
function BB.ReadRunes(list)
  local out = {}
  for _, r in ipairs(items(list)) do
    local rune = { Effects = {} }
    for _, f in ipairs(BB.RUNE_FIELDS) do rune[f] = field(r, f) end
    for _, e in ipairs(items(field(r, "Effects"))) do
      local fx = {}
      for _, f in ipairs(BB.EFFECT_FIELDS) do fx[f] = field(e, f) end
      rune.Effects[#rune.Effects + 1] = fx
    end
    if type(rune.RuneName) == "string" then out[#out + 1] = rune end
  end
  return out
end

local function playerRunes()
  local ok, list = pcall(ShroudGetPlayerBuff)
  return BB.ReadRunes(ok and list or nil)
end

-- Re-reads the grouped list (debuff flags, icons, full durations) and raises the debuff alert.
-- `from` = "event" (ShroudOnBuffsChanged), "tick" (the bar saw the list change) or "start";
-- the first two are counted for debug.
BB.changes = { event = 0, tick = 0 }
function BB.OnBuffsChanged(from)
  if BB.changes[from] then BB.changes[from] = BB.changes[from] + 1 end
  local list = playerRunes()
  local remainingByName = {}
  for _, e in ipairs(readEffects()) do
    remainingByName[e.name] = e.remaining
    labelFor(e)                                      -- every effect's shown name known (BB.ShownName)
  end
  runes = {}
  local now = {}
  for _, rune in ipairs(list) do
    runes[rune.RuneName] = { debuff = rune.IsDebuff == true, icon = rune.IconId,
      total = BB.TotalFromEffects(remainingByName[rune.RuneName], rune.Effects) }
    if type(rune.Category) == "string" and rune.Category ~= "" then runes[rune.RuneName].category = rune.Category end
    if rune.IsDebuff == true then
      now[rune.RuneName] = true
      wasDebuff[rune.RuneName] = true
    end
  end
  K.Forget()                           -- categories may have arrived: decide consumables again
  local new = BB.NewNames(debuffs, now)
  debuffs = now
  if #new == 0 then return end
  -- What became of the last new debuff, for /toolbox buffs debug (a missing sound, 2026-09-28).
  local result = nil
  local loud, repeated, own = loudNames, false, false
  for k = #loud, 1, -1 do loud[k] = nil end
  if T.Now() >= quietUntil then
    for _, n in ipairs(new) do
      local mine = BB.EffectSound(n, "get") ~= nil       -- its own sound plays with the debuff alert off too
      if prefs.debuff or mine then
        own = own or mine
        BB.NoteAlert(n)
        local again = BB.IsRepeat("debuff", n)
        if not quiet[n] then           -- (a muted one: neither)
          if again then repeated = true else loud[#loud + 1] = n end
        end
      end
    end
  end
  if not prefs.debuff and not own then
    result = "not played: the debuff alert is off"
  elseif T.Now() < quietUntil then
    result = "not played: quiet just after start or a scene change"
  elseif #loud == 0 and repeated then
    result = "not played: it sounded under " .. BB.RepeatLabel(prefs.repeatQuiet) .. " ago (settings, Buffs: Don't"
      .. " repeat)"
  elseif #loud == 0 then
    result = "not played: muted (settings, Buffs: Muted effects)"
  elseif T.Now() - lastDebuffSound < BB.DEBUFF_COOLDOWN then
    result = "not played: another debuff sounded under " .. BB.DEBUFF_COOLDOWN .. " s ago"
  else
    lastDebuffSound = T.Now()
    local ok, info = BB.PlayAlert("get", loud, prefs.debuff and "debuff_landed" or nil)
    result = ok and ("played on channel " .. tostring(info.channel))
      or ("not played: " .. tostring(info.reason) .. " (see /toolbox sounds)")
  end
  BB.lastDebuff = { name = table.concat(new, ", "), at = T.Now(), result = result }
end

-- A scene change rebuilds the buff list: treat what's there as already known.
function BB.Quiet()
  quietUntil = T.Now() + BB.DEBUFF_SUPPRESS
end

function BB.SceneChange()
  BB.Quiet()
  sceneQuietUntil = T.Now() + BB.SETTLE
end

-- One entry per rune in the game's order: { name, remaining, index (its longest effect's flat index), indices
-- (every flat index of the rune, in list order: BB.EffectTooltip) }.
-- The list and its entries are reused call to call (it runs twice a second): callers must not
-- keep them past the tick.
local effOut, effByName, effPool = {}, {}, {}
function readEffects()
  local out, byName = effOut, effByName
  for k = #out, 1, -1 do out[k] = nil end
  for k in pairs(byName) do byName[k] = nil end
  local n = ShroudGetBuffCount() or 0
  for i = 0, n - 1 do
    local name = ShroudGetBuffName(i)
    if type(name) == "string" and name ~= "Invalid" then
      local remaining = ShroudGetBuffTimeRemaining(i)
      local e = byName[name]
      if not e then
        e = effPool[name]
        if not e then
          e = {}
          effPool[name] = e
        end
        local indices = e.indices or {}
        for k = #indices, 1, -1 do indices[k] = nil end
        indices[1] = i
        e.name, e.remaining, e.index, e.indices = name, remaining, i, indices
        byName[name] = e
        out[#out + 1] = e
      else
        e.indices[#e.indices + 1] = i
        if type(remaining) == "number" and remaining > (e.remaining or -1) then
          e.remaining, e.index = remaining, i   -- a rune lasts until its last effect ends; its tooltip
        end
      end
    end
  end
  return out
end

-- One icon's tooltip for a rune with several effects. The game gives each effect (flat index) its own
-- tooltip, naming only its own benefit (confirmed 2026-10-08, Blessing of Atos: "Blessing of Atos / You /
-- +5 Health / 71:58:42", then "+5 Focus", then "+12.5% Melee and Ranged Critical Hit Damage Reduction" with
-- 23:58:42). So: the longest effect's tooltip (the one the icon and its sweep follow), with every other
-- effect's lines after its own benefit (the lines both start with left out once), each followed by its own
-- time in brackets when it ends at another time; the time line last. At most BB.TIP_MAX characters,
-- cut at a whole line (the game cuts a tooltip at 512). `e`: a readEffects / TG.Collect entry; `getter`:
-- ShroudGetBuffTooltip or ShroudGetTargetBuffTooltip. One effect: the game's text as it is.
BB.TIP_MAX = 500
local tipBase, tipMore, tipOut, tipSeen = {}, {}, {}, {}

local function splitLines(text, into)
  for k = #into, 1, -1 do into[k] = nil end
  for line in (text .. "\n"):gmatch("([^\r\n]*)[\r\n]") do
    if line ~= "" then into[#into + 1] = line end
  end
  return into
end

-- "71:58:42", "10m", "1h 5m", "30s": a tooltip's last line when it is the time left.
function BB.IsTimeLine(line)
  return type(line) == "string" and line:find("%d") ~= nil and line:find("^[%d%s:%.,dhms]+$") ~= nil
end

function BB.EffectTooltip(e, getter)
  local raw = getter(e.index)
  if type(raw) ~= "string" then raw = "" end
  if not e.indices or #e.indices < 2 then return raw end
  local base = splitLines(raw, tipBase)
  local baseTime = BB.IsTimeLine(base[#base]) and base[#base] or nil
  local out, seen = tipOut, tipSeen
  for k = #out, 1, -1 do out[k] = nil end
  for k in pairs(seen) do seen[k] = nil end
  for k = 1, #base - (baseTime and 1 or 0) do
    out[#out + 1] = base[k]
    seen[base[k]] = true
  end
  for _, index in ipairs(e.indices) do
    local text = index ~= e.index and getter(index) or nil
    if type(text) == "string" then
      local more = splitLines(text, tipMore)
      local time = BB.IsTimeLine(more[#more]) and more[#more] or nil
      local first = 1
      while first <= #more and more[first] == base[first] do first = first + 1 end
      local note = (time and time ~= baseTime) and (" (" .. time .. ")") or ""
      for k = first, #more - (time and 1 or 0) do
        local line = more[k] .. note
        if not seen[line] then
          seen[line] = true
          out[#out + 1] = line
        end
      end
    end
  end
  if baseTime then out[#out + 1] = baseTime end
  local text = table.concat(out, "\n")
  if #text <= BB.TIP_MAX then return text end
  local keep = #out
  while keep > 1 and #table.concat(out, "\n", 1, keep) + 4 > BB.TIP_MAX do keep = keep - 1 end
  text = table.concat(out, "\n", 1, keep)
  if #text + 4 > BB.TIP_MAX then text = text:sub(1, BB.TIP_MAX - 4) end
  return text .. "\n..."
end

-- ---------------------------------------------------------------------------
-- The game's buff bar and dismissing (API 16)
-- ---------------------------------------------------------------------------

-- Hides the game's bar while "replace" is on and ours (or the buff block) is showing; shows it otherwise, so the
-- player is never left without one. Runs every tick: the game forgets a hide on reload.
local function applyStock()
  local want = prefs.replaceStock == true and ((BB.IsShown() and content ~= nil) or MB.Collecting())
  if want then
    if not stockHidden or ShroudIsBuffBarVisible() == true then
      ShroudSetBuffBarVisible(false)
      stockHidden = true
    end
  elseif stockHidden then
    ShroudSetBuffBarVisible(true)
    stockHidden = false
  end
end

local DISMISS_REASONS = {
  notDismissable = "that buff can't be dismissed",
  notNow = "not right now (loading, talking, crafting, looting or in a menu)",
  needsGesture = "it needs a click",
  gestureSpent = "too many actions from one click",
  tooOften = "too many dismissals in a short time; wait a few seconds",
  badIndex = "the buff is gone",
}

-- The flat index of the buff called `name` now (indices shift as buffs come and go), or nil.
local function indexOf(name)
  local n = ShroudGetBuffCount() or 0
  for i = 0, n - 1 do
    if ShroudGetBuffName(i) == name then return i end
  end
  return nil
end

-- A click on an icon: dismiss that buff if "click to dismiss" is on. The slot's name is from the
-- last tick, so its index is looked up again now.
local function clickSlot(slot)
  if not prefs.clickDismiss or not slot.name then return end
  local i = indexOf(slot.name)
  if not i then return end
  if not ShroudCanDismissBuff(i) then
    T.Print("Can't dismiss " .. (slot.label or slot.name) .. ": that buff can't be dismissed.")
    return
  end
  local ok, reason = ShroudDismissBuff(i)
  if not ok then
    T.Print("Can't dismiss " .. (slot.label or slot.name) .. ": "
      .. (DISMISS_REASONS[reason] or tostring(reason)) .. ".")
  end
end

-- ---------------------------------------------------------------------------
-- HUD frame
-- ---------------------------------------------------------------------------

local function size() return prefs.size or BB.SIZE_DEFAULT end

-- The content's size for `used` icons across (the busier row) and `rows` rows. The strip is
-- sized to what is showing, not to the whole slot pool: the game keeps HUD frames on screen,
-- so a strip as wide as 20 empty slots couldn't be dragged near the right edge (reported).
local function contentSize(used, rows, extra)
  local cell = size() + BB.GAP
  used = math.max(1, math.min(BB.BUFF_SLOTS + 1, used or 1))
  return used * cell, (rows or 1) * cell + (extra or 0)
end

local sizedFor = nil          -- "used,rows,size" the content was last sized for

-- Re-fits the strip to the icons showing (only when that changes). buffsShown counts the
-- group slot.
local placeholder = nil        -- the buff bar's empty-strip label (see makePlaceholder)
local placeholderShown = false

local function fitFrame(buffsShown, debuffsShown)
  local gear = T.Gear.GluedCount()     -- the equipment bar's row under the debuffs, when glued
  local cons = K.GluedCount()          -- the consumables row (above the equipment), when glued
  local target = T.Target.GluedCount() -- the target row (the last), when in the Toolbelt
  local aggro = T.Aggro.GluedCount()   -- the aggro line (under everything), when in the Toolbelt
  local used = math.max(buffsShown, debuffsShown, gear, cons, target, aggro)
  -- nothing on it while the settings window is open: its name, to place it by
  local empty = used == 0 and T.Config.IsShown()
  if placeholder and empty ~= placeholderShown then
    placeholderShown = empty
    placeholder:SetVisible(empty)
    if empty then
      local belt = T.Hud.IsGlued() or K.Glued() or T.Gear.Glued() or T.Target.Glued() or T.Aggro.Glued()
      placeholder:SetText(belt and "Toolbelt" or "Buff bar")
    end
  end
  if empty then used = BB.PLACEHOLDER_CELLS end
  local rows = 1 + (debuffsShown > 0 and 1 or 0) + (gear > 0 and 1 or 0) + (cons > 0 and 1 or 0)
    + (target > 0 and 1 or 0) + (aggro > 0 and 1 or 0)
  local extra = T.Target.ExtraHeight()   -- the target row taller than an icon (its numbers at a large Size)
  local key = used .. "," .. rows .. "," .. size() .. "," .. extra
  if key == sizedFor or not content then return end
  sizedFor = key
  contentW, contentH = contentSize(used, rows, extra)
  T.Hud.Refresh()
end

-- The count text's size for an icon of s pixels.
local function countFont(s) return math.max(9, math.min(32, math.floor(s * 0.5))) end

-- The long-lasting buffs' slot: the first one's icon with the count over it (the same overlap
-- by negative margin as the clock). Both take the pointer so the tooltip shows anywhere on it.
-- The count has a dark outline so it reads on any icon: Shroud.UI has no text outline or shadow,
-- so it is drawn four times in black, nudged a pixel each way, under the bright one (owner,
-- 2026-09-28: "blends in on some icons"). Black because the theme has no dark text colour.
BB.COUNT_OUTLINE = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }   -- (dx, dy) px of the dark copies
BB.OUTLINE_COLOR = "#000000"

-- A count label's style for icon size s, font f, nudged dx, dy pixels (padding on one side moves
-- centred text half as far, so it is doubled).
local function countStyle(s, f, dx, dy)
  local top = math.max(1, math.floor((s - f * 1.2) / 2))
  return { width = s, height = s, minHeight = s, maxHeight = s, marginLeft = -s, marginRight = 0,
           marginTop = 0, marginBottom = 0, paddingTop = math.max(0, top + dy),
           paddingLeft = dx > 0 and 2 * dx or 0, paddingRight = dx < 0 and -2 * dx or 0,
           fontSize = f, fontStyle = "bold", textAlign = "center" }
end
-- Shared with the skill activity strip (a skill's level over its icon, the same way).
BB.CountStyle, BB.CountFont = countStyle, countFont

-- A dim name shown in an empty strip while the settings window is open, so there is something to
-- place (owner, 2026-09-29): BB.PLACEHOLDER_CELLS icon cells wide.
BB.PLACEHOLDER_CELLS = 3
local function placeholderStyle(s)
  local f = math.max(9, math.floor(s * 0.4))
  local top = math.max(0, math.floor((s - f * 1.2) / 2))
  return { width = BB.PLACEHOLDER_CELLS * (s + BB.GAP) - BB.GAP, height = s, minHeight = s, maxHeight = s,
           marginLeft = 0, marginRight = BB.GAP, marginTop = 0, marginBottom = 0, paddingTop = top,
           fontSize = f, textAlign = "center" }
end
local function makePlaceholder(id, text)
  return UI.Label{ id = id, text = text, class = "dim", visible = false, style = placeholderStyle(size()) }
end

-- The game draws its wedge (API 25) as a circle wide enough to reach its picture's corners, so on the icon
-- itself it hangs over the square's edges, and nothing can clip it (owner, 2026-09-30: "cut off the edges that
-- hang over"). So the wedge goes on an invisible picture BB.WEDGE_SHARE (1/sqrt 2) of the icon's size, centred
-- over it by negative margins: its circle is then as wide as the icon. BB.WedgeStyle(s) sizes and places it
-- (after the icon in its Row; the cursor ends back at the icon's right edge).
BB.WEDGE_SHARE = 0.7071
function BB.WedgeStyle(s)
  local o = math.floor(s * BB.WEDGE_SHARE + 0.5)
  local edge = math.floor((s - o) / 2)
  -- alignSelf "start": the slot Rows centre their children, so a centred wedge plus its top margin sat `edge`
  -- too low (found in game 2026-09-30: over the bottom edge, short of the top one)
  return o, { tint = "#ffffff00", alignSelf = "start", marginLeft = -(s - edge), marginRight = s - edge - o,
              marginTop = edge, marginBottom = 0 }
end
function BB.WedgeCarrier(s)
  local o, style = BB.WedgeStyle(s)
  local spec = { width = o, height = o, style = style }
  if BB.ClockReady() then spec.texture = clockTex end         -- any picture: it is never seen
  return UI.Image(spec)
end
function BB.SizeWedge(slot, s)
  local o, style = BB.WedgeStyle(s)
  slot.wedge:SetSize(o, o)
  slot.wedge:SetStyle(style)
end

local function makeSlot(debuff, iconSize)
  local s = iconSize or size()                   -- the buff block has its own size
  -- The clock texture is a placeholder until a buff's icon is set. It's left out, not set to
  -- nil, when it didn't load: the game's Lua passes a nil entry on to the UI.
  local slotRef = {}
  local iconSpec = { width = s, height = s,  -- an Image only takes the pointer (tooltip) with a click handler
    onClick = function() clickSlot(slotRef) end }
  if clockTex >= 0 then iconSpec.texture = clockTex end
  local icon = UI.Image(iconSpec)
  local wedge = BB.WedgeCarrier(s)
  -- seconds left near the end (BB.GetCountdown), over the icon like the group slot's count
  local countdown = UI.Label{ text = "", class = "bright", visible = false, style = countStyle(s, countFont(s), 0, 0) }
  local slot = UI.Row{ visible = false, children = { icon, wedge, countdown },
    style = { width = s, height = s, marginRight = BB.GAP, backgroundColor = "#00000066",
              borderWidth = debuff and 2 or 0, borderColor = "@red" } }
  slotRef.row, slotRef.icon, slotRef.wedge, slotRef.countdown, slotRef.used = slot, icon, wedge, countdown, false
  return slotRef
end

local function makeGroupSlot()
  local s = size()
  local f = countFont(s)
  local iconSpec = { width = s, height = s, onClick = function() end }
  if clockTex >= 0 then iconSpec.texture = clockTex end
  local icon = UI.Image(iconSpec)
  local children, counts = { icon }, {}
  for _, d in ipairs(BB.COUNT_OUTLINE) do
    local style = countStyle(s, f, d[1], d[2])
    style.color = BB.OUTLINE_COLOR
    counts[#counts + 1] = UI.Label{ text = "", style = style }
    children[#children + 1] = counts[#counts]
  end
  local count = UI.Label{ text = "", class = "bright", style = countStyle(s, f, 0, 0) }   -- on top
  counts[#counts + 1] = count
  children[#children + 1] = count
  local row = UI.Row{ visible = false, children = children,
    style = { width = s, height = s, marginRight = BB.GAP, backgroundColor = "#00000066" } }
  return { row = row, icon = icon, count = count, counts = counts, used = false }
end

-- Builds the icon rows (a fixed slot pool) and returns them; Toolbox.Hud puts them in a strip.
function BB.BuildContent()
  clockTex = ShroudLoadTexture(BB.CLOCK.path)
  local buffRow, debuffRow = { makePlaceholder("buffs_placeholder", "Buff bar") }, {}
  -- the consumables pool belongs to its own strip unless glued (then it is built here, below)
  slots = { buffs = {}, debuffs = {}, consumables = K.Glued() and {} or slots.consumables }
  placeholder, placeholderShown = buffRow[1], false
  for i = 1, BB.BUFF_SLOTS do
    slots.buffs[i] = makeSlot(false)
    buffRow[#buffRow + 1] = slots.buffs[i].row
  end
  group = makeGroupSlot()
  buffRow[#buffRow + 1] = group.row
  for i = 1, BB.DEBUFF_SLOTS do
    slots.debuffs[i] = makeSlot(true)
    debuffRow[i] = slots.debuffs[i].row
  end
  sizedFor = nil
  contentW, contentH = contentSize(1, 1)
  local extraRows = K.Glued() or T.Gear.Glued() or T.Target.InBuffColumn()
  local rows = {
    UI.Row{ id = "buffs", style = { marginBottom = BB.GAP }, children = buffRow },
    UI.Row{ id = "debuffs", style = { marginBottom = extraRows and BB.GAP or 0 }, children = debuffRow },
  }
  -- which rows live in this strip (BB.Unbuilt drops them with it, whatever the settings are by then)
  K.inBuffBar, T.Gear.inBuffBar, T.Target.inBuffBar = K.Glued(), T.Gear.Glued(), T.Target.InBuffColumn()
  if K.Glued() then                     -- the consumables bar as the next row
    rows[#rows + 1] = K.BuildRow(T.Gear.Glued() or T.Target.InBuffColumn())
  end
  if T.Gear.Glued() then                -- the equipment bar as the next row
    rows[#rows + 1] = T.Gear.BuildRow()
  end
  if T.Target.InBuffColumn() then              -- the target HUD: the first row (top) or the last
    local row = T.Target.BuildRow()
    if T.Target.Place() == "bottom" then
      if T.Gear.Glued() then row:SetStyle{ marginTop = BB.GAP } end
      rows[#rows + 1] = row
    else
      row:SetStyle{ marginBottom = BB.GAP }
      table.insert(rows, 1, row)
    end
  end
  T.Aggro.inBuffBar = T.Aggro.Glued()
  if T.Aggro.inBuffBar then rows[#rows + 1] = T.Aggro.BuildRow() end   -- the aggro line: always the last row
  content = UI.Column{ id = "buffbar", children = rows }
  return content
end

function BB.ContentSize() return contentW, contentH end
function BB.GetSavedPosition() return prefs.x, prefs.y end
function BB.SavePosition(x, y)
  if x ~= prefs.x or y ~= prefs.y then
    prefs.x, prefs.y = x, y
    savePrefs()
  end
end

-- Puts entry e (or nothing) into a slot, touching only what changed. `warn` shows the
-- red sweep (the buff's expiry alert has fired); `flash` also blinks a red border, on and off
-- with each tick (owner, 2026-09-28: "flash red when it's about to run out").
-- Clears a slot's sweep and flash for its next buff. Slots are reused (never created per buff),
-- and a red sweep stayed on the next buff in the slot after one ran out (reported 2026-09-28): so
-- a new occupant starts from a clean slot, not from what the last one left.
local function resetSlot(slot)
  BB.SetTimer(slot, nil)
  if slot.countdown and slot.cd ~= nil and slot.cd ~= "" then slot.countdown:SetVisible(false) end
  slot.cd = nil
  if slot.blink ~= false then slot.row:SetStyle{ borderWidth = 0 } end
  slot.blink, slot.tip = false, nil
end

-- The game's cooldown wedge on `slot.wedge` (API 25; see BB.WedgeCarrier) for a run of `total` seconds with
-- `remaining` left, red when `warn`; none when either is missing or nothing is left. slot.timer is what was set.
-- A run up to BB.TIMER_MAX: SetSweepTimer, which the game draws every frame and clears at the end, so it is
-- set again only when the run moves (a recast, a refresh, a new total) or turns red.
-- A longer run (Obsidian potions: 7 days): the client refuses such a timer ("duration is seconds, above 0 and
-- at most 86400", found in game 2026-09-30; a refusal every tick got Toolbox disabled), so a still wedge
-- (SetSweep) is moved on by BB.STILL_STEP of the run at a time; it can't turn red (SetSweep has no colour).
-- Any refused call falls back to the still wedge (slot.timer.still) rather than raising.
BB.TIMER_MAX = 86400
BB.STILL_STEP = 1 / 360       -- a still wedge moves on by at least this (half an hour of 7 days)

local function clearSweep(slot)
  local t = slot.timer
  if not t then return end
  local w = slot.wedge
  if t.still then pcall(w.SetSweep, w, nil) else pcall(w.SetSweepTimer, w, nil) end
  slot.timer = nil
end

function BB.SetTimer(slot, remaining, total, warn)
  local t = slot.timer
  if type(total) ~= "number" or total <= 0 or type(remaining) ~= "number" or remaining <= 0 then
    clearSweep(slot)
    return
  end
  if remaining > total then remaining = total end
  warn = warn == true
  local now = T.Now()
  local start = now - (total - remaining)
  if total <= BB.TIMER_MAX and not (t and t.still and t.refused) then
    -- slack: BB.TIMER_SLACK, or half a degree of the wedge on a long run (the game's corrections of a few
  -- seconds would otherwise jump the wedge back and forth: reported on 0.8.0)
  local slack = math.max(BB.TIMER_SLACK, total / 720)
  if t and not t.still and t.total == total and t.warn == warn and math.abs(start - t.start) <= slack then
      return
    end
    local ok = nil
    if warn then
      ok = pcall(slot.wedge.SetSweepTimer, slot.wedge, start, total,
        { warnBelow = total + 1, warnColor = BB.WARN_COLOR })
    else
      ok = pcall(slot.wedge.SetSweepTimer, slot.wedge, start, total)
    end
    if ok then
      if not t or t.still then
        t = {}
        slot.timer = t
      end
      t.start, t.total, t.warn = start, total, warn
      return
    end
    t = { still = true, refused = true, f = -1, start = start, total = total, warn = false }
    slot.timer = t
  end
  local f = 1 - remaining / total
  if t and t.still and t.total == total and math.abs(f - t.f) < BB.STILL_STEP then return end
  if t and not t.still then clearSweep(slot) end
  pcall(slot.wedge.SetSweep, slot.wedge, f)
  t = slot.timer
  if not (t and t.still) then
    t = { still = true }
    slot.timer = t
  end
  t.f, t.start, t.total, t.warn = f, start, total, false
end

-- What a slot's wedge shows now, for /toolbox buffs trace: "sweep 30% of 40 s", ", red", ", still", or "no sweep".
function BB.TimerText(slot)
  local t = slot.timer
  if not t then return "no sweep" end
  local done = math.max(0, math.min(1, (T.Now() - t.start) / t.total))
  return string.format("sweep %d%% of %s s%s", math.floor(done * 100 + 0.5), string.format("%.1f", t.total),
    t.still and ", still" or (t.warn and ", red" or ""))
end

-- The equipment bar's wear: a still clock picture over the icon (a holder Row, by negative margin,
-- with one Image stepped with SetUV). Loads the clock sheet if it isn't yet. The holder is hidden
-- until a frame is shown; with no clock picture it stays empty.
function BB.ClockReady()
  if clockTex < 0 then clockTex = ShroudLoadTexture(BB.CLOCK.path) end
  return clockTex >= 0
end

function BB.SweepHolder(s)
  local children = {}
  if BB.ClockReady() then
    local x, y, w, h = BB.FrameUV(0, false)
    children[1] = UI.Image{ texture = clockTex, width = s, height = s, uv = { x, y, w, h } }
  end
  local holder = UI.Row{ visible = false, style = { width = s, height = s, marginLeft = -s }, children = children }
  return holder, children[1]
end

-- Shows clock frame k (> 0) of the normal or red set on `slot.clock` (in `slot.overlay`).
function BB.ShowFrame(slot, k, warn)
  if not slot.clock then return end
  local x, y, w, h = BB.FrameUV(k, warn)
  slot.clock:SetUV(x, y, w, h)
  if slot.sweepShown ~= true then
    slot.overlay:SetVisible(true)
    slot.sweepShown = true
  end
end

function BB.HideFrame(slot)
  if slot.sweepShown ~= false then
    slot.overlay:SetVisible(false)
    slot.sweepShown = false
  end
end

-- For Toolbox.Hud: the strip holding the buff rows was destroyed (a rebuild): drop the slots, the
-- group slot; BB.Tick skips the rows until BuildContent runs again. Glued rows of
-- the consumables and equipment bars went with it.
function BB.Unbuilt()
  content, group, sizedFor, placeholder, placeholderShown = nil, nil, nil, nil, false
  slots.buffs, slots.debuffs = {}, {}
  if K.inBuffBar then K.Unbuilt() end
  if T.Gear.inBuffBar then T.Gear.Unbuilt() end
  if T.Target.inBuffBar then T.Target.Unbuilt() end
  if T.Aggro.inBuffBar then T.Aggro.LineUnbuilt() end
end

local NO_RUNE = {}             -- runes[] has no entry yet (shared, not a new table per slot per tick)
-- Time left for a short tooltip, to the minute ("12 min left"), so the text changes at most once a minute
-- (the sweep and the countdown show the seconds). "" when it doesn't run out. Pure.
function BB.CoarseLeft(r)
  if type(r) ~= "number" or r <= 0 then return "" end
  if r < 60 then return "Under a minute left" end
  if r < 3600 then return math.ceil(r / 60) .. " min left" end
  local m = math.ceil(r / 60)
  if r < 86400 then return string.format("%dh %dm left", math.floor(m / 60), m % 60) end
  return string.format("%dd %dh left", math.floor(r / 86400), math.floor(r % 86400 / 3600))
end

-- `left` / `total`: the model's seconds left and the run's full length (nil when not known: no sweep).
-- `outline`: a red border while shown (the buff block's debuffs; the buff bar's debuff row has it built in).
-- `short`: a short tooltip (name, debuff, time left to the minute) instead of the game's full one: the buff
-- block's, to stay inside the game's text budget with up to MB.SLOTS icons (owner, 2026-10-03).
local function fill(slot, e, left, total, warn, flash, outline, short)
  if not e then
    if slot.used then
      slot.row:SetVisible(false)
      resetSlot(slot)
    end
    slot.used, slot.name, slot.label = false, nil, nil
    return
  end
  if not slot.used then slot.row:SetVisible(true) end
  slot.used = true
  if slot.name ~= e.name then
    resetSlot(slot)
    slot.name, slot.label = e.name, plainLabel(e.index, e.name)
  end
  local blink = flash == true and math.floor(T.Now() * 2) % 2 == 0
  local border = blink or outline == true
  if blink ~= (slot.blink == true) or border ~= (slot.border == true) then
    slot.blink, slot.border = blink, border
    slot.row:SetStyle{ borderWidth = border and 2 or 0 }
  end
  local rune = runes[e.name] or NO_RUNE
  local tex = (type(rune.icon) == "number" and rune.icon >= 0) and rune.icon or ShroudGetBuffIcon(e.index)
  if tex ~= slot.tex then
    slot.tex = tex
    if type(tex) == "number" and tex >= 0 then
      slot.icon:SetTexture(tex)
      slot.icon:SetVisible(true)
    else
      slot.icon:SetVisible(false)
    end
  end
  -- the tooltip is only rebuilt when the game's text (or the dismiss hint) changes
  local raw = nil
  if short then
    local left2 = BB.CoarseLeft(e.remaining)
    raw = slot.label .. (outline and "\nDebuff" or "") .. (left2 ~= "" and ("\n" .. left2) or "")
  else
    raw = BB.EffectTooltip(e, ShroudGetBuffTooltip)
  end
  local dismiss = (prefs.clickDismiss and ShroudCanDismissBuff(e.index)) == true
  if raw ~= slot.tip or dismiss ~= slot.tipDismiss then
    slot.tip, slot.tipDismiss = raw, dismiss
    local tip = (raw ~= "" and raw) or e.name
    if dismiss then tip = tip .. "\nClick to dismiss" end
    slot.icon:SetTooltip(tip)
  end
  -- seconds left, in the last BB.GetCountdownSeconds() (whole seconds; only redrawn when the number changes)
  if slot.countdown then
    local cd = ""
    local r = e.remaining
    if prefs.countdown and type(r) == "number" and r > 0 and r <= BB.GetCountdownSeconds() then
      cd = tostring(math.ceil(r))
    end
    if cd ~= slot.cd then
      if (cd ~= "") ~= (slot.cd ~= nil and slot.cd ~= "") then slot.countdown:SetVisible(cd ~= "") end
      if cd ~= "" then slot.countdown:SetText(cd) end
      slot.cd = cd
    end
  end
  BB.SetTimer(slot, left, total, warn)
end

-- Shows the long-lasting buffs' slot for `list` ({ { label, remaining, icon } }), or hides it.
-- Shows a group slot (the buff bar's or the consumables bar's) for `list` ({ { label, remaining, icon } }),
-- or hides it when the list is empty.
local function fillGroup(slot, list)
  if not slot then return end
  if #list == 0 then
    if slot.used then slot.row:SetVisible(false) end
    slot.used, slot.n, slot.tip, slot.tex = false, nil, nil, nil
    return
  end
  if not slot.used then slot.row:SetVisible(true) end
  slot.used = true
  local tex = list[1][3]
  if tex ~= slot.tex then
    slot.tex = tex
    if type(tex) == "number" and tex >= 0 then slot.icon:SetTexture(tex) end
  end
  local changed = #list ~= slot.n
  if changed then
    slot.n = #list
    for _, c in ipairs(slot.counts) do c:SetText(tostring(#list)) end
  end
  -- Its tooltip (each buff's time left to the second) is remade when the count changes, else at most every
  -- BB.GROUP_TIP_EVERY s: it sorted and rebuilt every line twice a second (the 1.8.0 performance pass).
  local now = T.Now()
  if not changed and slot.tip and now - (slot.tipAt or -math.huge) < BB.GROUP_TIP_EVERY then return end
  slot.tipAt = now
  local tip = BB.GroupTooltip(list)
  if tip ~= slot.tip then
    slot.tip = tip
    slot.icon:SetTooltip(tip)
    for _, c in ipairs(slot.counts) do c:SetTooltip(tip) end
  end
end

-- A group slot resized to n px (BB.SetSize).
local function resizeGroup(slot, n)
  if not slot then return end
  local f = countFont(n)
  slot.row:SetStyle{ width = n, height = n }
  slot.icon:SetSize(n, n)
  for i, c in ipairs(slot.counts) do
    local d = BB.COUNT_OUTLINE[i] or { 0, 0 }              -- the last is the bright one
    c:SetStyle(countStyle(n, f, d[1], d[2]))
  end
end

-- ---------------------------------------------------------------------------
-- Tick: timers, alerts, and the bar
-- ---------------------------------------------------------------------------

-- Reused by BB.Tick: two "seen" sets taking turns (the last one is kept as lastSeen), and the
-- display lists with their entry tables.
local seenA, seenB = {}, {}
local groupedList, buffList, debuffList, consList = {}, {}, {}, {}
local groupedPool, buffPool, debuffPool, consPool = {}, {}, {}, {}
local blockList, blockPool = {}, {}    -- the buff block: every effect
local NOTHING = {}

local function clear(t)
  for k in pairs(t) do t[k] = nil end
  return t
end

local function pooled(pool, i)
  local x = pool[i]
  if not x then
    x = {}
    pool[i] = x
  end
  return x
end

function BB.Tick()
  local effects = readEffects()
  local seen = clear(lastSeen == seenA and seenB or seenA)
  local grouped, shownBuffs, shownDebuffs = clear(groupedList), clear(buffList), clear(debuffList)
  local shownCons = clear(consList)
  local block = MB.Collecting()        -- the buff block is built and showing: it takes every effect
  local inBlock = clear(blockList)
  local threshold = prefs.expireSeconds or BB.ALERT_DEFAULT
  local expiring, gained = clear(expiringNames), clear(gainedNames)
  local shown = BB.IsShown()
  if shown ~= lastShown then          -- combat started or ended, the settings window opened or closed
    lastShown = shown
    T.Hud.Refresh()
  end
  local who = T.PlayerName()
  if who ~= lastPlayer then
    lastPlayer = who
    sceneQuietUntil = math.max(sceneQuietUntil, T.Now() + BB.SETTLE)   -- logged in, or another character
  end
  -- Two or more buffs appearing in the same tick came in with a login or a zone change, not from
  -- casts: nobody casts two buffs within half a second.
  local newNow = 0
  for _, e in ipairs(effects) do
    seen[e.name] = true
    if not lastSeen[e.name] then newNow = newNow + 1 end
  end
  -- The list changed (a name came or went): re-read debuff flags and run the debuff alert here
  -- too, not only from ShroudOnBuffsChanged, so the alert doesn't depend on that callback
  -- (reported 2026-09-28: no debuff sound). A second run for the same change finds nothing new.
  local changed = newNow > 0
  for name in pairs(lastSeen) do
    if not seen[name] then changed = true end
  end
  if changed then BB.OnBuffsChanged("tick") end
  local settling = T.Now() < sceneQuietUntil or newNow >= 2
  for _, e in ipairs(effects) do
    local rune = runes[e.name] or NOTHING
    local known = rune.total
    if not known and not timers[e.name] then known = BB.Recall(e.name, e.remaining) end
    if not known then known = learned[e.name] end
    local fresh = not preexisting[e.name] and not settling
    if not timers[e.name] and not settling and not rune.debuff and BB.EffectSound(e.name, "get") then
      BB.NoteAlert(e.name)                               -- a buff cast: its own "get" sound (debuffs: OnBuffsChanged)
      if not quiet[e.name] and not BB.IsRepeat("gain", e.name) then gained[#gained + 1] = e.name end
    end
    local st, fraction, fire, left = BB.Track(timers[e.name], e.remaining, threshold, known, nil, fresh)
    local total = fraction and st.total or nil          -- a sweep only for a trusted full length
    if st and st.learn then
      st.learn = nil
      BB.Learn(e.name, st.total)
    end
    if st then st.missingSince = nil end
    timers[e.name] = st
    if fire and ((prefs.expire and not rune.debuff) or BB.EffectSound(e.name, "end")) then
      BB.NoteAlert(e.name)
      local again = BB.IsRepeat("expire", e.name)
      if not quiet[e.name] and not again then expiring[#expiring + 1] = e.name end   -- a quiet one still flashes
                                                                                     -- and turns red
    end
    if block then
      local x = pooled(blockPool, #inBlock + 1)
      x.e, x.left, x.total, x.name, x.remaining = e, left, total, e.name, e.remaining
      x.debuff = rune.debuff == true
      x.warn = not x.debuff and st ~= nil and st.warned == true
      inBlock[#inBlock + 1] = x
    end
    local consumable = not rune.debuff and K.Takes(e)
    if consumable then                   -- on the consumables bar, not the buff bar
      local x = pooled(consPool, #shownCons + 1)
      x.e, x.left, x.total, x.warn, x.name, x.remaining = e, left, total, st ~= nil and st.warned == true, e.name,
        e.remaining
      shownCons[#shownCons + 1] = x
    elseif content and shown then
      if rune.debuff then
        local x = pooled(debuffPool, #shownDebuffs + 1)
        x.e, x.left, x.total, x.warn, x.name, x.remaining = e, left, total, false, e.name, e.remaining
        shownDebuffs[#shownDebuffs + 1] = x
      elseif isGrouped(e) then
        local tex = (type(rune.icon) == "number" and rune.icon >= 0) and rune.icon or ShroudGetBuffIcon(e.index)
        local x = pooled(groupedPool, #grouped + 1)
        x[1], x[2], x[3] = labelFor(e), e.remaining, tex
        grouped[#grouped + 1] = x
      else
        local x = pooled(buffPool, #shownBuffs + 1)
        x.e, x.left, x.total, x.warn, x.name, x.remaining = e, left, total, st ~= nil and st.warned == true,
          e.name, e.remaining
        shownBuffs[#shownBuffs + 1] = x
      end
    end
  end
  lastSeen = seen
  -- A vanished buff keeps its timer for BB.GRACE seconds (a scene load empties the list).
  for name, st in pairs(timers) do
    if not seen[name] then
      st.missingSince = st.missingSince or T.Now()
      if T.Now() - st.missingSince >= BB.GRACE then
        timers[name] = nil
        preexisting[name] = nil        -- next time it appears, it was cast
      end
    end
  end
  if content and shown then
    BB.SortByExpiry(shownBuffs)
    BB.SortByExpiry(shownDebuffs)
    for i = 1, BB.BUFF_SLOTS do
      local s = shownBuffs[i]
      if s then
        fill(slots.buffs[i], s.e, s.left, s.total, s.warn, s.warn and prefs.flash)
      else
        fill(slots.buffs[i], nil)
      end
    end
    for i = 1, BB.DEBUFF_SLOTS do
      local s = shownDebuffs[i]
      if s then fill(slots.debuffs[i], s.e, s.left, s.total) else fill(slots.debuffs[i], nil) end
    end
    fillGroup(group, grouped)          -- always last: the longest-lasting buffs
  end
  K.Fill(shownCons)                    -- before the fit: a glued consumables row counts in it
  if block then MB.Fill(BB.SortByExpiry(inBlock)) else MB.Tick() end
  if content and shown then
    fitFrame(math.min(#shownBuffs, BB.BUFF_SLOTS) + (#grouped > 0 and 1 or 0),
      math.min(#shownDebuffs, BB.DEBUFF_SLOTS))
  end
  if #expiring > 0 then BB.PlayAlert("end", expiring, prefs.expire and "buff_expiring" or nil) end
  if #gained > 0 then BB.PlayAlert("get", gained, nil) end
  if T.Now() - lastTimerSave >= BB.TIMER_SAVE then BB.SaveTimers() end
  applyStock()
end

-- One chat line per current effect, for checking durations in game:
-- "Light: 9.5 s left; TotalDuration 40, CurrentDuration 30.5; full duration 40 s (from the game)".
-- %g: the same text on every Lua (5.3+ would print 39.0 where MoonSharp prints 39).
local function num(x) return type(x) == "number" and string.format("%g", x) or tostring(x) end

-- /toolbox buffs raw: ShroudGetPlayerBuff() as the game returns it: each entry's type and its
-- documented fields as read (BB.ReadRunes), its first effect's fields, and how many RuneNames
-- match the flat list's names.
BB.RAW_MAX = 25
function BB.RawLines()
  local ok, list = pcall(ShroudGetPlayerBuff)
  if not ok then return { "ShroudGetPlayerBuff() raised: " .. tostring(list) } end
  local flat, flatCount = {}, 0
  for _, e in ipairs(readEffects()) do
    flat[e.name] = true
    flatCount = flatCount + 1
  end
  local raw = items(list)
  local runesRead = BB.ReadRunes(list)
  local lines, matched = {}, 0
  for i, rune in ipairs(runesRead) do
    if flat[rune.RuneName] then matched = matched + 1 end
    if i <= BB.RAW_MAX then
      local parts = {}
      for _, f in ipairs(BB.RUNE_FIELDS) do parts[#parts + 1] = f .. "=" .. tostring(rune[f]) end
      local fx = rune.Effects[1]
      local inner = {}
      if fx then
        for _, f in ipairs(BB.EFFECT_FIELDS) do inner[#inner + 1] = f .. "=" .. tostring(fx[f]) end
      end
      lines[#lines + 1] = "  [" .. i .. "] " .. type(raw[i]) .. ": " .. table.concat(parts, "; ") .. "; Effects="
        .. #rune.Effects .. (fx and (" [1] {" .. table.concat(inner, ", ") .. "}") or "")
    end
  end
  table.insert(lines, 1, string.format("ShroudGetPlayerBuff(): %s, %d entries (%d read); %d RuneNames match the"
    .. " %d names from ShroudGetBuffName", type(list), #raw, #runesRead, matched, flatCount))
  return lines
end

-- /toolbox buffs tips [name]: what the game gives for an effect that takes several places in the flat list
-- (a rune applying several effects): each place's ShroudGetBuffTooltip, line by line, and the rune's Effects
-- from ShroudGetPlayerBuff (each place names only its own benefit: BB.EffectTooltip). The name matches the
-- rune's, the bar's label or the tooltip's first line. No name: the effects that take several places.
BB.TIPS_MAX, BB.TIPS_LINES = 3, 20
function BB.TipLines(filter)
  filter = (filter or ""):lower()
  local places, order = {}, {}
  local n = ShroudGetBuffCount() or 0
  for i = 0, n - 1 do
    local name = ShroudGetBuffName(i)
    if type(name) == "string" and name ~= "Invalid" then
      if not places[name] then
        places[name] = {}
        order[#order + 1] = name
      end
      local list = places[name]
      list[#list + 1] = i
    end
  end
  local lines = {}
  if filter == "" then
    for _, name in ipairs(order) do
      if #places[name] > 1 then
        lines[#lines + 1] = "  " .. plainLabel(places[name][1], name) .. " [" .. name .. "]: " .. #places[name]
          .. " places"
      end
    end
    table.insert(lines, 1, #lines == 0 and "No effect takes several places in the buff list."
      or "Effects taking several places in the buff list (/toolbox buffs tips <name> for each one's tooltips):")
    return lines
  end
  local byName = {}
  for _, rune in ipairs(playerRunes()) do byName[rune.RuneName] = rune end
  local shown = 0
  for _, name in ipairs(order) do
    local first = places[name][1]
    local label = plainLabel(first, name)
    local title = ShroudGetBuffTooltip(first)            -- its first line: "Blessing of Atos" for "+5 Health"
    title = type(title) == "string" and (title:match("^[^\r\n]*") or ""):lower() or ""
    if (name:lower():find(filter, 1, true) or label:lower():find(filter, 1, true) or title:find(filter, 1, true))
        and shown < BB.TIPS_MAX then
      shown = shown + 1
      local effects = byName[name] and byName[name].Effects or {}
      lines[#lines + 1] = label .. " [" .. name .. "]: " .. #places[name] .. " place(s) in the list, "
        .. #effects .. " effect(s) in ShroudGetPlayerBuff"
      for _, i in ipairs(places[name]) do
        local tip = ShroudGetBuffTooltip(i)
        local tipLines = {}
        if type(tip) == "string" then
          for line in (tip .. "\n"):gmatch("([^\n]*)\n") do tipLines[#tipLines + 1] = line end
        end
        lines[#lines + 1] = "  place " .. i .. ", " .. num(ShroudGetBuffTimeRemaining(i)) .. " s left, tooltip "
          .. (type(tip) == "string" and (#tip .. " characters, " .. #tipLines .. " line(s):") or tostring(tip))
        for k, line in ipairs(tipLines) do
          if k > BB.TIPS_LINES then
            lines[#lines + 1] = "    | ... " .. (#tipLines - BB.TIPS_LINES) .. " more"
            break
          end
          lines[#lines + 1] = "    | " .. line
        end
      end
      for k, fx in ipairs(effects) do
        lines[#lines + 1] = "  effect " .. k .. ": Description=" .. tostring(fx.Description) .. "; Value="
          .. num(fx.Value) .. "; " .. num(fx.CurrentDuration) .. "/" .. num(fx.TotalDuration)
      end
    end
  end
  if shown == 0 then lines[1] = "No effect named like \"" .. filter .. "\" is on you." end
  return lines
end

function BB.DebugLines()
  local lines = {}
  local byName = {}
  for _, rune in ipairs(playerRunes()) do byName[rune.RuneName] = rune end
  for _, e in ipairs(readEffects()) do
    local rune = byName[e.name] or {}
    local fx = rune.Effects and rune.Effects[1] or {}
    local fromGame = BB.TotalFromEffects(e.remaining, rune.Effects)
    local st = timers[e.name]
    local source = fromGame and "from the game" or learned[e.name] and "learned from a cast"
      or (st and st.trusted) and "seen cast or remembered" or "unknown: cast it once"
    local label = plainLabel(e.index, e.name)
    local named = label ~= e.name and (label .. " [" .. e.name .. "]") or e.name
    lines[#lines + 1] = string.format("%s%s: %s s left; TotalDuration %s, CurrentDuration %s; full duration %s (%s)",
      named, rune.IsDebuff and " (debuff)" or "", num(e.remaining), num(fx.TotalDuration),
      num(fx.CurrentDuration), st and (num(st.total) .. " s") or "?", source)
  end
  if #lines == 0 then lines[1] = "No buffs or debuffs right now." end
  lines[#lines + 1] = "Buff list changes seen: " .. BB.changes.event .. " from ShroudOnBuffsChanged, "
    .. BB.changes.tick .. " by the bar's own check. Debuff alert: " .. (prefs.debuff and "on" or "off") .. "."
  local ld = BB.lastDebuff
  lines[#lines + 1] = ld and string.format("Last new debuff: %s, %d s ago: %s.", ld.name,
    math.floor(T.Now() - ld.at), ld.result) or "Last new debuff: none seen since the add-on started."
  lines[#lines + 1] = "Game's buff bar: " .. (ShroudIsBuffBarVisible() and "showing" or "hidden")
    .. " (Toolbox is " .. (stockHidden and "hiding it" or "not hiding it") .. ")."
  return lines
end

-- /toolbox buffs trace [name]: once a second for BB.TRACE_SECONDS, log buffs' raw game values
-- next to what the bar uses, to see how the game reports buff time. With a name, only buffs
-- whose rune name or displayed name contains it (any case); without, the first BB.TRACE_MAX.
BB.TRACE_SECONDS = 10
BB.TRACE_MAX = 8
BB.TRACE_EFFECTS = 6            -- effects listed per buff in a trace line
function BB.Trace(filter)
  filter = (filter or ""):lower()
  local n = 0
  T.RegisterPeriodic("toolbox_bufftrace", function()
    n = n + 1
    local byName = {}
    for _, rune in ipairs(playerRunes()) do byName[rune.RuneName] = rune end
    local shown = 0
    for _, e in ipairs(readEffects()) do
      local label = plainLabel(e.index, e.name)
      local match = filter == "" or e.name:lower():find(filter, 1, true) or label:lower():find(filter, 1, true)
      if match and shown < BB.TRACE_MAX then
        shown = shown + 1
        local st = timers[e.name]
        local named = label == e.name and e.name or (label .. " [" .. e.name .. "]")
        local effects = byName[e.name] and byName[e.name].Effects
        -- every effect of the rune as "left/total" (a rune can apply several of different lengths)
        local parts = {}
        if type(effects) == "table" then
          for k, fx in ipairs(effects) do
            if k <= BB.TRACE_EFFECTS then
              parts[#parts + 1] = num(fx.CurrentDuration) .. "/" .. num(fx.TotalDuration)
            end
          end
          if #effects > BB.TRACE_EFFECTS then parts[#parts + 1] = "..." end
        end
        -- the wedge the slot's icon is running now (what should be on screen)
        local sweep = "not on the bar"
        for _, pool in ipairs({ slots.buffs, slots.debuffs }) do
          for _, slot in ipairs(pool) do
            if slot.used and slot.name == e.name then sweep = BB.TimerText(slot) end
          end
        end
        T.Print(string.format("+%ds %s: game %s left (effects left/total: %s) | bar %s of %s | %s",
          n, named, num(e.remaining), #parts > 0 and table.concat(parts, ", ") or "none",
          st and string.format("%.1f", st.last or -1) or "?",
          st and (string.format("%.1f", st.total) .. (st.trusted and "" or " (unknown)")) or "?", sweep))
      end
    end
    if shown == 0 then
      T.Print("+" .. n .. "s: no buffs" .. (filter ~= "" and (" matching '" .. filter .. "'") or ""))
    end
    if n >= BB.TRACE_SECONDS then T.RemovePeriodic("toolbox_bufftrace") end
  end, 1, true)
  local what = filter ~= "" and ("buffs matching '" .. filter .. "'") or ("up to " .. BB.TRACE_MAX .. " buffs")
  T.Print("Tracing " .. what .. " for " .. BB.TRACE_SECONDS .. " s...")
end

-- Records a buff's full duration, seen from a cast, for next time it is already running.
-- Saved as { v = 2, durations = { [name] = seconds } }: unversioned saves were learned before the
-- login settling (BB.SETTLE) and may hold time left at login instead of a full duration.
-- A total within BB.LEARN_SLACK of the one kept isn't saved again: the game's totals wobble a little
-- from cast to cast, and each save is a walk of the whole table (11 a minute in the owner's perf run).
BB.LEARN_SLACK = 0.5
function BB.Learn(name, total)
  if type(total) ~= "number" or total <= 0 then return end
  local rounded = math.floor(total * 10 + 0.5) / 10
  local had = learned[name]
  if had and math.abs(had - rounded) < BB.LEARN_SLACK then return end
  learned[name] = rounded
  T.Save("buff_durations", { v = 2, durations = learned })
end

-- Remembers the running timers so a /lua reload can pick them up (ShroudTime keeps running
-- through a reload, so "remaining then minus time since" is where each should be now).
function BB.SaveTimers()
  lastTimerSave = T.Now()
  local out = {}
  for name, st in pairs(timers) do
    if st and st.trusted and st.last and st.last > 0 then
      out[name] = { total = st.total, remaining = st.last, at = T.Now() }
    end
  end
  -- v3: only trusted totals, learned with the login settling. v1/v2 saves could hold a wrong total.
  T.Save("buff_timers", { v = 3, timers = out })
end

-- A remembered full duration for a buff seen for the first time since start, when its
-- remaining time is where the remembered one would be now (within 2 s); otherwise nil.
function BB.Recall(name, remaining)
  local r = remembered[name]
  remembered[name] = nil
  if type(r) ~= "table" or type(r.total) ~= "number" or type(r.remaining) ~= "number" or type(r.at) ~= "number" then
    return nil
  end
  local now = T.Now()
  if r.at > now or type(remaining) ~= "number" then return nil end
  if math.abs((r.remaining - (now - r.at)) - remaining) > 2 then return nil end
  return r.total
end

function BB.Init()
  local saved = T.ReadSaved("buffbar")
  prefs = defaults()
  gameAfter, gameAfterTry = nil, -math.huge
  alertedAt.debuff, alertedAt.expire, alertedAt.gain = {}, {}, {}
  if type(saved) == "table" then
    prefs.show = saved.show == true
    if type(saved.size) == "number" and saved.size >= BB.SIZE_MIN and saved.size <= BB.SIZE_MAX then
      prefs.size = math.floor(saved.size)
    end
    prefs.expire = saved.expire ~= false
    if type(saved.expireSeconds) == "number" and saved.expireSeconds >= BB.ALERT_MIN
        and saved.expireSeconds <= BB.ALERT_MAX then
      prefs.expireSeconds = math.floor(saved.expireSeconds)
    end
    prefs.debuff = saved.debuff ~= false
    if BB.GroupAfterLabel(saved.groupAfter) then prefs.groupAfter = saved.groupAfter end
    if saved.groupAfterV == nil and saved.groupAfter == BB.GROUP_AFTER_FALLBACK then prefs.groupAfter = "game" end
    if BB.RepeatLabel(saved.repeatQuiet) then prefs.repeatQuiet = saved.repeatQuiet end
    prefs.replaceStock = saved.replaceStock == true
    prefs.clickDismiss = saved.clickDismiss == true
    prefs.combatOnly = saved.combatOnly == true
    prefs.flash = saved.flash ~= false
    prefs.countdown = saved.countdown == true
    local cds = saved.countdownSecs
    if type(cds) == "number" and cds == math.floor(cds) and cds >= BB.COUNTDOWN_MIN and cds <= BB.COUNTDOWN_MAX then
      prefs.countdownSecs = cds
    end
    if type(saved.groupCats) == "table" then
      prefs.groupCats = {}
      for k, v in pairs(saved.groupCats) do
        if type(k) == "string" and v == true then prefs.groupCats[k] = true end
      end
    end
    -- A list saved exactly as an earlier default is taken as unset (the time rule replaced it).
    local old = false
    if type(saved.group) == "table" then
      for _, d in ipairs(BB.GROUP_OLD_DEFAULTS) do
        local same = #saved.group == #d
        for i = 1, #d do if saved.group[i] ~= d[i] then same = false end end
        if same then old = true end
      end
    end
    if type(saved.group) == "table" and not old then
      prefs.group = {}
      for _, p in ipairs(saved.group) do
        if type(p) == "string" and p ~= "" and #prefs.group < BB.GROUP_MAX then
          prefs.group[#prefs.group + 1] = p:sub(1, BB.GROUP_LEN)
        end
      end
    end
    if type(saved.quiet) == "table" then
      prefs.quiet = {}
      for _, n in ipairs(saved.quiet) do
        if type(n) == "string" and n ~= "" and #prefs.quiet < BB.QUIET_MAX then prefs.quiet[#prefs.quiet + 1] = n end
      end
    end
    prefs.quietNames = {}
    if type(saved.quietNames) == "table" then
      for _, n in ipairs(prefs.quiet or {}) do
        local shown = saved.quietNames[n]
        if type(shown) == "string" and shown ~= "" then prefs.quietNames[n] = shown:sub(1, BB.LABEL_MAX) end
      end
    end
    prefs.effectSounds = {}
    if type(saved.effectSounds) == "table" then
      local n = 0
      for name, e in pairs(saved.effectSounds) do
        local get = type(e) == "table" and T.Sounds.CleanPath(e.get) or nil
        local ends = type(e) == "table" and T.Sounds.CleanPath(e["end"]) or nil
        if type(name) == "string" and name ~= "" and (get or ends) and n < BB.SOUNDS_MAX then
          n = n + 1
          prefs.effectSounds[name] = { get = get, ["end"] = ends,
            shown = (type(e.shown) == "string" and e.shown ~= "") and e.shown:sub(1, BB.LABEL_MAX) or name }
        end
      end
    end
    if type(saved.x) == "number" and type(saved.y) == "number" then prefs.x, prefs.y = saved.x, saved.y end
  end
  for name, e in pairs(prefs.effectSounds or {}) do
    for _, path in ipairs({ e.get or false, e["end"] or false }) do
      local ok, why = nil, nil
      if path then ok, why = T.Sounds.UseFile(path, e.shown or name) end
      if path and not ok and not BB.refusedTold[path] then   -- saved before the name check, or another character's
        BB.refusedTold[path] = true                          -- file has the name: the usual sound plays (review 26)
        T.Print("Your sound for '" .. (e.shown or name) .. "' (" .. path .. ") isn't used: " .. tostring(why))
      end
    end
  end
  BB.ReadQuiet()
  BB.recent = {}
  timers, debuffs, runes, groupedCache, stockHidden = {}, {}, {}, {}, false
  inCombat, combatUntil, lastShown = ShroudGetPlayerCombatMode() == true, 0, nil
  T.Hud.Register("buffs", BB)
  local savedTimers = T.ReadSaved("buff_timers")
  remembered = (type(savedTimers) == "table" and savedTimers.v == 3 and type(savedTimers.timers) == "table")
    and savedTimers.timers or {}
  learned = {}
  local savedDurations = T.ReadSaved("buff_durations")
  local durations = type(savedDurations) == "table" and savedDurations.v == 2
    and type(savedDurations.durations) == "table" and savedDurations.durations or {}
  for name, v in pairs(durations) do
    if type(name) == "string" and type(v) == "number" and v > 0 then learned[name] = v end
  end
  preexisting, sceneQuietUntil, lastPlayer = {}, T.Now() + BB.SETTLE, T.PlayerName()
  for _, e in ipairs(readEffects()) do preexisting[e.name] = true end
  lastSeen = {}
  for name in pairs(preexisting) do lastSeen[name] = true end
  BB.Quiet()
  BB.OnBuffsChanged("start")           -- the change callback only fires on changes
  MB.Init()                            -- the buff block, filled by the same tick
  T.RegisterPeriodic(PERIODIC, BB.Tick, BB.TICK, true)
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

-- The "Show buff bar" setting.
function BB.IsEnabled() return prefs.show == true end

-- Whether the bar is on screen now (what Toolbox.Hud asks): enabled, and with "only during
-- combat", in combat (or just after), or while the settings window is open to place it.
function BB.IsShown()
  if prefs.show ~= true then return false end
  if not prefs.combatOnly then return true end
  return BB.InCombatWindow() or T.Config.IsShown()
end

-- In combat, or within BB.COMBAT_LINGER seconds after it (also used by the consumables bar).
function BB.InCombatWindow()
  return inCombat or T.Now() < combatUntil
end

-- For Toolbox.Hud: out of combat with "only during combat", a glued strip (health & focus bars
-- and buffs) hides as a whole, not just its buffs part.
function BB.HidesGlued()
  return prefs.show == true and prefs.combatOnly == true and not BB.IsShown()
end

-- ShroudOnCombatModeChanged (from core.lua).
function BB.OnCombatMode(on)
  inCombat = on == true
  if not inCombat then combatUntil = T.Now() + BB.COMBAT_LINGER end
  BB.Tick()                            -- shows or hides the bar now, not at the next tick
end

function BB.GetCombatOnly() return prefs.combatOnly == true end

function BB.SetCombatOnly(on)
  prefs.combatOnly = on == true
  savePrefs()
  BB.Tick()
  T.Config.Sync()
end

function BB.SetShown(on)
  prefs.show = on == true
  savePrefs()
  if T.Gear.GetGlue() or (T.Aggro.GetShow() and T.Aggro.GetGlue()) then
    T.Hud.Build()                      -- the glued equipment bar or aggro line moves to its own strip, or back
  else
    T.Hud.Refresh()
  end
  if prefs.show then BB.Tick() end
  applyStock()                       -- off: the game's bar comes back at once
  T.Config.Sync()
end

function BB.Toggle() BB.SetShown(not prefs.show) end

local function inRange(n, lo, hi) return type(n) == "number" and n == math.floor(n) and n >= lo and n <= hi end

function BB.SetSize(n)
  if not inRange(n, BB.SIZE_MIN, BB.SIZE_MAX) then return false end
  prefs.size = n
  savePrefs()
  if content then
    for _, pool in pairs(slots) do
      for _, slot in ipairs(pool) do
        slot.row:SetStyle{ width = n, height = n }
        slot.icon:SetSize(n, n)
        if slot.wedge then BB.SizeWedge(slot, n) end
        if slot.countdown then slot.countdown:SetStyle(countStyle(n, countFont(n), 0, 0)) end
      end
    end
    resizeGroup(group, n)
    resizeGroup(K.GroupSlot(), n)
    if placeholder then placeholder:SetStyle(placeholderStyle(n)) end
    K.ResizePlaceholder(n)
    BB.Tick()                                  -- re-fits the strip for the new icon size
  end
  T.Gear.ApplySize(n)                          -- the equipment bar uses the same icon size
  T.Target.ApplySize()                         -- and the target HUD
  T.Aggro.ApplySize()                          -- and the aggro line
  T.Config.Sync()
  return true
end

function BB.GetSize() return size() end

function BB.SetExpireSeconds(n)
  if not inRange(n, BB.ALERT_MIN, BB.ALERT_MAX) then return false end
  prefs.expireSeconds = n
  savePrefs()
  T.Config.Sync()
  return true
end

function BB.GetExpireSeconds() return prefs.expireSeconds end

function BB.SetExpireAlert(on)
  prefs.expire = on == true
  savePrefs()
  T.Config.Sync()
end

function BB.GetExpireAlert() return prefs.expire end

function BB.SetDebuffAlert(on)
  prefs.debuff = on == true
  savePrefs()
  T.Config.Sync()
end

function BB.GetDebuffAlert() return prefs.debuff end

-- A red border blinks on a buff once its expiry alert time is reached (with or without the sound).
function BB.GetFlash() return prefs.flash ~= false end

function BB.SetFlash(on)
  prefs.flash = on == true
  savePrefs()
  if content and BB.IsShown() then BB.Tick() end
  T.Config.Sync()
end

function BB.GetReplace() return prefs.replaceStock == true end

function BB.SetReplace(on)
  prefs.replaceStock = on == true
  savePrefs()
  applyStock()
  T.Config.Sync()
  return true
end

function BB.GetClickDismiss() return prefs.clickDismiss == true end

function BB.SetClickDismiss(on)
  prefs.clickDismiss = on == true
  savePrefs()
  for _, pool in pairs(slots) do
    for _, slot in ipairs(pool) do slot.tip = nil end   -- redo tooltips (the "Click to dismiss" line)
  end
  if content and prefs.show then BB.Tick() end
  T.Config.Sync()
  return true
end

-- The name parts of the grouped (long-lasting) buffs.
function BB.GroupParts()
  local out = {}
  for i, p in ipairs(prefs.group or {}) do out[i] = p end
  return out
end

local function setGroup(parts)
  prefs.group = parts
  groupedCache = {}
  savePrefs()
  if content and prefs.show then BB.Tick() end
  T.Config.Sync()
end

-- Returns ok, message (for chat).
function BB.AddGroupPart(part)
  part = T.Trim(part)
  if part == "" then return false, "Give part of a buff's name, e.g. BlessingOfStamina." end
  if #part > BB.GROUP_LEN then return false, "Keep it under " .. BB.GROUP_LEN .. " characters." end
  local parts = BB.GroupParts()
  for _, p in ipairs(parts) do
    if p:lower() == part:lower() then return false, "'" .. p .. "' is already grouped." end
  end
  if #parts >= BB.GROUP_MAX then return false, "At most " .. BB.GROUP_MAX .. " names; remove one first." end
  parts[#parts + 1] = part
  setGroup(parts)
  return true, "Buffs with '" .. part .. "' in their name are now grouped."
end

function BB.RemoveGroupPart(part)
  part = T.Trim(part):lower()
  local parts, kept, found = BB.GroupParts(), {}, nil
  for _, p in ipairs(parts) do
    if p:lower() == part then found = p else kept[#kept + 1] = p end
  end
  if not found then return false, "'" .. part .. "' isn't in the list." end
  setGroup(kept)
  return true, "Buffs with '" .. found .. "' in their name show on the bar again."
end

-- ---------------------------------------------------------------------------
-- Muted effects: no expiry or debuff sound for these (owner, 2026-10-04: in combat some effects come so
-- often they're "standard"). Exact names as the game's buff list gives them; the icon still flashes and turns
-- red. Picked from dropdowns (BB.QuietChoices), not typed: recent alerts, what's on you, and every effect this
-- character has been seen to cast (the learned durations).
-- ---------------------------------------------------------------------------
BB.QUIET_MAX = 50
BB.RECENT_MAX = 15
BB.CHOICES_MAX = 150                 -- the dropdown's text counts against the game's on-screen budget

-- The muted names as a set, rebuilt only when the list changes (read every tick).
function BB.ReadQuiet()
  quiet = {}
  for _, n in ipairs(prefs.quiet or {}) do quiet[n] = true end
end

function BB.IsMuted(name) return quiet[name] == true end

-- The name a player knows an effect by: its shown name (the tooltip's first line, BB.plainLabel) when seen
-- this session or remembered for a muted one, else the rune name.
function BB.ShownName(name)
  return labels[name] or (prefs.quietNames and prefs.quietNames[name]) or name
end

-- { { label, name } } for a dropdown of rune names: the shown name, with the rune name in brackets when two
-- share a shown name (there may be other "+5 Health" effects). `notes[i]`: added in brackets after it.
local function namedChoices(names, notes)
  local count, out = {}, {}
  for _, n in ipairs(names) do
    local shown = BB.ShownName(n)
    count[shown] = (count[shown] or 0) + 1
  end
  for i, n in ipairs(names) do
    local shown = BB.ShownName(n)
    if count[shown] > 1 and shown ~= n then shown = shown .. " [" .. n .. "]" end
    out[i] = { label = shown .. ((notes and notes[i]) and (" (" .. notes[i] .. ")") or ""), name = n }
  end
  return out
end

-- An effect typed by name (any case), for Mute (`muted` false) or Unmute (true): a rune name, or the shown
-- name of one seen this session (to mute) or muted (to unmute). Returns the rune name, or nil and why when
-- the shown name is several effects'. A name matching nothing comes back as typed.
function BB.ResolveEffect(text, muted)
  if type(text) ~= "string" then return nil, "Pick an effect first." end
  text = T.Trim(text)
  local want, found = text:lower(), {}
  for n in pairs(quiet) do if n:lower() == want then return n end end
  if not muted then                                  -- the rune name as the game spells it (alerts look it up)
    for n in pairs(runes or {}) do if n:lower() == want then return n end end
    for n in pairs(learned or {}) do if n:lower() == want then return n end end
  end
  if muted then
    for n in pairs(quiet) do if BB.ShownName(n):lower() == want then found[#found + 1] = n end end
  else
    for n, l in pairs(labels) do if l:lower() == want and not quiet[n] then found[#found + 1] = n end end
  end
  if #found > 1 then
    table.sort(found)
    return nil, "'" .. text .. "' is the name of several effects; use the name in brackets: "
      .. table.concat(found, ", ") .. "."
  end
  return found[1] or text
end

-- The muted ones for a dropdown, A-Z by what is shown: { { label, name } }.
function BB.MutedChoices()
  local names = BB.MutedList()
  table.sort(names, function(a, b) return BB.ShownName(a):lower() < BB.ShownName(b):lower() end)
  return namedChoices(names)
end

-- The muted names, A-Z (a copy).
function BB.MutedList()
  local out = {}
  for _, n in ipairs(prefs.quiet or {}) do out[#out + 1] = n end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

-- An effect that alerted (sound on): kept at the top of the recent list for this session.
function BB.NoteAlert(name)
  local r = BB.recent
  if r[1] == name then return end
  for i = #r, 1, -1 do
    if r[i] == name then table.remove(r, i) end
  end
  table.insert(r, 1, name)
  if #r > BB.RECENT_MAX then r[#r] = nil end
end

-- What the "Mute an effect" dropdown offers, muted ones left out: { { label, name } }, recent alerts first
-- ("(alerted)"), then what's on you now ("(on you)"), then the rest A-Z.
function BB.QuietChoices()
  local names, notes, taken = {}, {}, {}
  local function add(name, note)
    if type(name) ~= "string" or name == "" or taken[name] or quiet[name] or #names >= BB.CHOICES_MAX then return end
    taken[name] = true
    names[#names + 1], notes[#names + 1] = name, note
  end
  for _, n in ipairs(BB.recent or {}) do add(n, "alerted") end
  local now = {}
  for n in pairs(runes or {}) do now[#now + 1] = n end
  table.sort(now, function(a, b) return a:lower() < b:lower() end)
  for _, n in ipairs(now) do add(n, "on you") end
  local seen = {}
  for n in pairs(learned or {}) do seen[#seen + 1] = n end
  table.sort(seen, function(a, b) return a:lower() < b:lower() end)
  for _, n in ipairs(seen) do add(n, nil) end
  return namedChoices(names, notes)
end

-- Mutes / unmutes an exact name. Returns true and a message, or false and why.
function BB.Mute(name)
  if type(name) ~= "string" or T.Trim(name) == "" then return false, "Pick an effect first." end
  local why = nil
  name, why = BB.ResolveEffect(name, false)
  if not name then return false, why end
  local shown = BB.ShownName(name)
  if quiet[name] then return false, "'" .. shown .. "' is already muted." end
  prefs.quiet = prefs.quiet or {}
  if #prefs.quiet >= BB.QUIET_MAX then return false, "At most " .. BB.QUIET_MAX .. " muted; unmute one first." end
  prefs.quiet[#prefs.quiet + 1] = name
  prefs.quietNames = prefs.quietNames or {}
  if shown ~= name then prefs.quietNames[name] = shown end
  BB.ReadQuiet()
  savePrefs()
  T.Config.Sync()
  return true, "'" .. shown .. "' is muted: no expiry or debuff sound for it (its icon still flashes)."
end

function BB.Unmute(name)
  local kept, found, why = {}, nil, nil
  name, why = BB.ResolveEffect(name, true)
  if not name then return false, why end
  for _, n in ipairs(prefs.quiet or {}) do
    if type(name) == "string" and n:lower() == name:lower() then found = n else kept[#kept + 1] = n end
  end
  if not found then return false, "'" .. tostring(name) .. "' isn't muted." end
  local shown = BB.ShownName(found)
  prefs.quiet = kept
  if prefs.quietNames then prefs.quietNames[found] = nil end
  BB.ReadQuiet()
  savePrefs()
  T.Config.Sync()
  return true, "'" .. shown .. "' sounds again."
end

-- ---------------------------------------------------------------------------
-- Effect sounds (owner, 2026-10-08): a player's own file for one effect ("so they know exactly which it is": its
-- name said aloud), for when it lands on you ("get") and / or when it's about to run out ("end"), buffs and debuffs
-- alike. prefs.effectSounds = { [rune name] = { shown, get = path, ["end"] = path } } (paths inside the Lua folder,
-- T.Sounds.CleanPath). "get" replaces the debuff sound (a buff has none); "end" the expiry sound (a debuff has none).
-- An own sound plays whatever the general alerts are set to; muting and Don't repeat still apply. A file not loaded
-- plays the usual sound, if the effect has one. Picked in Muted effects' dropdown.
-- ---------------------------------------------------------------------------
BB.SOUNDS_MAX = 40
BB.SOUND_WHEN = { { "get", "When you get it" }, { "end", "When it's about to run out" } }

function BB.EffectSound(name, when)
  local e = prefs.effectSounds and prefs.effectSounds[name]
  return e and e[when] or nil
end

function BB.WhenLabel(when)
  for _, w in ipairs(BB.SOUND_WHEN) do if w[1] == when then return w[2] end end
end

-- Plays the alert `when` ("get" / "end") for `names`: each one's own file once, and `usual` (a sound key, or nil:
-- none) once for those without one or whose file isn't loaded. Returns whether something played, and S.Play's info.
local levelOf = { get = "debuff_landed", ["end"] = "buff_expiring" }
function BB.PlayAlert(when, names, usual)
  local needUsual, ok, info = false, false, nil
  clear(playedPaths)
  for _, n in ipairs(names) do
    local path = BB.EffectSound(n, when)
    if not path then
      needUsual = true
    elseif not playedPaths[path] then
      playedPaths[path] = true
      local played, why = T.Sounds.PlayFile(path, levelOf[when])
      if played then ok, info = true, why else needUsual = true end
    end
  end
  if needUsual and usual then
    local played, why = T.Sounds.Play(usual)
    if played or not ok then ok, info = played, why end
  end
  if not info then info = { reason = "notLoaded" } end
  return ok, info
end

function BB.SoundShownName(name)
  local e = prefs.effectSounds and prefs.effectSounds[name]
  return labels[name] or (e and e.shown) or BB.ShownName(name)
end

-- Every own sound, A-Z by effect, "get" first: { { label = "Shown, when you get it: path", name, when, path } }.
function BB.EffectSoundChoices()
  local names = {}
  for n in pairs(prefs.effectSounds or {}) do names[#names + 1] = n end
  table.sort(names, function(a, b) return BB.SoundShownName(a):lower() < BB.SoundShownName(b):lower() end)
  local out = {}
  for _, n in ipairs(names) do
    for _, w in ipairs(BB.SOUND_WHEN) do
      local path = prefs.effectSounds[n][w[1]]
      if path then
        out[#out + 1] = { label = BB.SoundShownName(n) .. ", " .. w[2]:lower() .. ": " .. path, name = n,
          when = w[1], path = path }
      end
    end
  end
  return out
end

-- An effect with an own sound, typed by either name (any case): its rune name, or nil and why.
local function soundEffectNamed(text)
  local want, found = T.Trim(text or ""):lower(), {}
  for n in pairs(prefs.effectSounds or {}) do
    if n:lower() == want then return n end
    if BB.SoundShownName(n):lower() == want then found[#found + 1] = n end
  end
  if #found == 1 then return found[1] end
  if #found > 1 then
    table.sort(found)
    return nil, "'" .. text .. "' is the name of several effects; use the name in brackets: "
      .. table.concat(found, ", ") .. "."
  end
  return nil, "'" .. T.Trim(text or "") .. "' has no sound of its own."
end

-- The usual moment for an effect: when a debuff lands, when a buff is about to run out.
function BB.UsualWhen(name)
  return (wasDebuff[name] or (runes[name] and runes[name].debuff)) and "get" or "end"
end

-- Gives effect `text` (either name) the file at `pathText` for `when` ("get" / "end"; nil: its usual moment).
-- Returns true and a message, or false and why.
function BB.SetEffectSound(text, pathText, when)
  if type(text) ~= "string" or T.Trim(text) == "" then return false, "Pick an effect first." end
  if when ~= nil and not BB.WhenLabel(when) then return false, "When: get or end." end
  local path, bad = T.Sounds.CleanPath(pathText)
  if not path then return false, bad end
  local name, why = soundEffectNamed(text)
  if not name then
    name, why = BB.ResolveEffect(text, false)
    if not name then return false, why end
  end
  when = when or BB.UsualWhen(name)
  prefs.effectSounds = prefs.effectSounds or {}
  if not prefs.effectSounds[name] then
    local n = 0
    for _ in pairs(prefs.effectSounds) do n = n + 1 end
    if n >= BB.SOUNDS_MAX then
      return false, "At most " .. BB.SOUNDS_MAX .. " effects with sounds; remove one first."
    end
  end
  local shown = BB.SoundShownName(name)
  local usable, refused = T.Sounds.UseFile(path, shown, true)
  if not usable then return false, refused end
  local e = prefs.effectSounds[name] or {}
  e.shown, e[when] = shown, path
  prefs.effectSounds[name] = e
  savePrefs()
  T.Config.Sync()
  local muted = quiet[name] and " It's muted, though: unmute it to hear it." or ""
  return true, "'" .. shown .. "' plays " .. path .. " " .. BB.WhenLabel(when):lower() .. "." .. muted
end

-- Takes effect `text`'s own sound for `when` away (nil: both). Returns true and a message, or false and why.
function BB.RemoveEffectSound(text, when)
  local name, why = soundEffectNamed(text)
  if not name then return false, why end
  local e = prefs.effectSounds[name]
  if when and not e[when] then
    return false, "'" .. BB.SoundShownName(name) .. "' has no sound of its own " .. BB.WhenLabel(when):lower() .. "."
  end
  local shown = BB.SoundShownName(name)
  if when then e[when] = nil else e.get, e["end"] = nil, nil end
  if not (e.get or e["end"]) then prefs.effectSounds[name] = nil end
  savePrefs()
  T.Config.Sync()
  return true, "'" .. shown .. "' plays the usual sound again" .. (when and (" " .. BB.WhenLabel(when):lower()) or "")
    .. "."
end

-- Plays effect `text`'s own sound for `when` (nil: the first it has) now. Returns whether it played, and a message.
function BB.TestEffectSound(text, when)
  local name, why = soundEffectNamed(text)
  if not name then return false, why end
  local e = prefs.effectSounds[name]
  when = when or (e.get and "get") or "end"
  local path = e[when]
  if not path then
    return false, "'" .. BB.SoundShownName(name) .. "' has no sound of its own " .. BB.WhenLabel(when):lower() .. "."
  end
  local status = T.Sounds.FileStatus(path)
  if status == "loading" then return false, path .. " is still loading: try again in a moment." end
  if status ~= "ready" then return false, "Couldn't open " .. path .. ": check it's inside your Lua folder." end
  local ok, info = T.Sounds.PlayFile(path, levelOf[when])
  if not ok then return false, BB.SoundShownName(name) .. ": " .. T.Sounds.WhyNot(info) .. "." end
  return true, "Playing " .. path .. " (" .. BB.SoundShownName(name) .. ", " .. BB.WhenLabel(when):lower() .. ")."
end

-- The player's choice: seconds (0 = off) or "game".
function BB.GetGroupAfter() return prefs.groupAfter or BB.GROUP_AFTER_DEFAULT end

-- Seconds left shown on an icon in its last BB.GetCountdownSeconds() (off by default; owner, 2026-09-29).
BB.COUNTDOWN_MIN, BB.COUNTDOWN_MAX, BB.COUNTDOWN_DEFAULT = 5, 120, 30

function BB.GetCountdown() return prefs.countdown == true end
function BB.GetCountdownSeconds() return prefs.countdownSecs or BB.COUNTDOWN_DEFAULT end

function BB.SetCountdown(on)
  prefs.countdown = on == true
  savePrefs()
  if content then BB.Tick() end
  T.Config.Sync()
end

function BB.SetCountdownSeconds(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < BB.COUNTDOWN_MIN or n > BB.COUNTDOWN_MAX then return false end
  prefs.countdownSecs = n
  savePrefs()
  if content then BB.Tick() end
  T.Config.Sync()
  return true
end

-- Categories always grouped (API 23 buff categories; none by default), whatever their time left.
function BB.GetGroupCategory(key) return prefs.groupCats ~= nil and prefs.groupCats[key] == true end

function BB.SetGroupCategory(key, on)
  local known = false
  for _, k in ipairs(T.Consumables.Categories()) do
    if k == key then known = true end
  end
  if not known then return false end
  prefs.groupCats = prefs.groupCats or {}
  if on then prefs.groupCats[key] = true else prefs.groupCats[key] = nil end
  savePrefs()
  if content and prefs.show then BB.Tick() end
  T.Config.Sync()
  return true
end

function BB.GetRepeat() return prefs.repeatQuiet or 0 end

-- Seconds, one of BB.REPEAT_CHOICES (0 = off). Returns false for anything else.
function BB.SetRepeat(seconds)
  if not BB.RepeatLabel(seconds) then return false end
  prefs.repeatQuiet = seconds
  savePrefs()
  T.Config.Sync()
  return true
end

-- Seconds, one of BB.GROUP_AFTER_CHOICES (0 = off), or "game". Returns false for anything else.
function BB.SetGroupAfter(seconds)
  if not BB.GroupAfterLabel(seconds) then return false end
  prefs.groupAfter = seconds
  savePrefs()
  if content and prefs.show then BB.Tick() end
  T.Config.Sync()
  return true
end

function BB.ResetGroup()
  local parts = {}
  for i, p in ipairs(BB.GROUP_DEFAULT) do parts[i] = p end
  setGroup(parts)
end

-- ---------------------------------------------------------------------------
-- Position. A HUD frame can also be dragged by the grip at its top-left corner, but the
-- grip is hidden while the player has the HUD locked; these move it from settings or chat.
-- The game remembers a HUD frame's position itself (SetPosition "remembers the new spot as
-- the player's"; its Reset Positions button puts it back).
-- ---------------------------------------------------------------------------

BB.FRAME_ID = FRAME_ID
local mover = T.Hud.MoverFor("buffs", BB.HOME)
BB.GetPosition, BB.MoveTo, BB.Nudge, BB.ResetPosition = mover.Get, mover.MoveTo, mover.Nudge, mover.Reset

-- ===========================================================================
-- Equipment bar and repair alerts (Toolbox.Gear)
-- ===========================================================================
-- Worn items below the repair threshold as icons on a HUD strip, with the buff bar's clock sweep
-- showing durability used up (red below the threshold, full red when broken); all worn items
-- while settings are open, to place it. The "Gear needs repair" notification source (docs.lua)
-- uses the same reading. The game fires no event when gear wears (ShroudOnInventoryChanged skips
-- durability), so the equipment list is read every G.POLL seconds. Items are keyed by name, with
-- "#2", "#3"... for same-named ones (two rings). Only items with a maximum durability count.
-- Icons are the buff bar's size. Glued (`glue`, while the buff bar is on), the slots are a third
-- row of the buff bar's strip, under the debuffs, and the gear strip isn't built (`Wanted`).
-- Saved var "gear" (character scope): { show = bool, threshold = percent, glue = bool, x, y }.

local G = {}
Toolbox.Gear = G
G.FRAME_ID = "toolbox_gear"
G.HOME = { 40, 300 }
G.SLOTS = 12                                 -- a worn set has about 12 items with durability
G.POLL = 10                                  -- seconds between readings of the equipment
G.THRESHOLDS = { 5, 10, 15, 20, 25, 30, 50 }
G.THRESHOLD_DEFAULT = 20
-- The repair ceiling (primaryDurability) below this share of new (maxDurability) gets a tooltip note:
-- only a crafting station repair raises it again.
G.STATION_BELOW = 0.95

-- The worn items with durability, as { key, name, dur, max, primary, pct (0-1), station, icon }.
-- `pct` is durability against the repair ceiling, `primaryDurability` (the docs, API 25: an item needs
-- repair when durability < primary; owner, 2026-09-30), or against new when the ceiling isn't given.
-- `station`: the ceiling has worn below G.STATION_BELOW of new.
-- `list` is ShroudGetEquipmentItems()'s answer (tables or game objects).
function G.Read(list)
  local out, count = {}, {}
  for _, it in ipairs(T.List(list)) do
    local name, dur, max = T.Field(it, "name"), T.Field(it, "durability"), T.Field(it, "maxDurability")
    if type(name) == "string" and type(dur) == "number" and type(max) == "number" and max > 0 then
      count[name] = (count[name] or 0) + 1
      local icon, primary = T.Field(it, "icon"), T.Field(it, "primaryDurability")
      if type(primary) ~= "number" or primary <= 0 or primary > max then primary = max end
      out[#out + 1] = { key = count[name] > 1 and (name .. "#" .. count[name]) or name, name = name,
        dur = math.max(0, dur), max = max, primary = primary, pct = math.max(0, math.min(1, dur / primary)),
        station = primary < max * G.STATION_BELOW, icon = type(icon) == "number" and icon or -1 }
    end
  end
  return out
end

-- A durability for display (pure): one decimal where it shows (90.8), none where it would be ".0"
-- (65.97 reads 66, not 66.0).
function G.Num(n)
  if n == math.floor(n) then return T.FormatNumber(n) end
  local text = string.format("%.1f", n)
  if text:sub(-2) == ".0" then text = text:sub(1, -3) end
  return text
end

-- The tooltip's note for an item whose repair ceiling has worn down (pure): "" when it hasn't.
function G.StationNote(it)
  if not it.station then return "" end
  return "\nNeeds a crafting station repair: " .. G.Num(it.primary) .. " / " .. G.Num(it.max)
end

-- "broken" at 0, "low" below `threshold` percent, nil otherwise.
function G.Stage(item, threshold)
  if item.dur <= 0 then return "broken" end
  if item.pct * 100 < threshold then return "low" end
  return nil
end

local function sameStages(a, b)
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

-- For the notification source: a notice for items that got worse since `seen` ({ [key] = stage }):
-- fine -> low, or anything -> broken. Repairs and unequipped items are remembered quietly (the
-- second value), so an item warns again the next time it wears down.
function G.Notice(worn, seen, threshold)
  seen = type(seen) == "table" and seen or {}
  local now, worse = {}, {}
  for _, it in ipairs(worn) do
    local st = G.Stage(it, threshold)
    if st then now[it.key] = st end
    if st and st ~= seen[it.key] and (st == "broken" or seen[it.key] == nil) then worse[#worse + 1] = it end
  end
  if #worse == 0 then
    if not sameStages(now, seen) then return nil, now end
    return nil
  end
  local parts = {}
  for _, it in ipairs(worse) do
    if it.dur <= 0 then
      parts[#parts + 1] = it.name .. " is broken"
    else
      parts[#parts + 1] = it.name .. " is at " .. math.floor(it.pct * 100) .. "% durability"
    end
  end
  return { text = table.concat(parts, ". ") .. ". Repair it before it breaks.", seen = now }
end

-- The equipment now (a fresh reading), for the notification source and /toolbox gear.
function G.Items()
  local ok, list = pcall(ShroudGetEquipmentItems)
  if not ok then return {} end
  return G.Read(list)
end

-- ---------------------------------------------------------------------------
-- The strip
-- ---------------------------------------------------------------------------

local gprefs = { show = true, threshold = G.THRESHOLD_DEFAULT }
local gContent = nil
local gSlots = {}
local gItems = {}                     -- the last reading, lowest first
local gStages = {}                    -- item key -> stage at the last reading ("ok", "low", "broken")
local gShownList = {}                 -- what the strip shows now
local lastPoll, lastSettingsOpen = -math.huge, nil
local gShown = nil

local function gSave() T.Save("gear", gprefs) end

function G.Threshold() return gprefs.threshold end

-- The last reading (G.POLL seconds old at most), for the "Gear needs repair" notification: it used to
-- read the equipment again on every notification check (every second for the first minute), each
-- read a table per worn item (stress test, 2026-09-29).
function G.Latest() return gItems end

local function byDurability(a, b)
  if a.pct ~= b.pct then return a.pct < b.pct end
  return a.key < b.key
end

-- What the strip lists: items below the threshold, or every worn item while settings are open.
local function shownList()
  local out, all = {}, T.Config.IsShown()
  if gprefs.show ~= true then return out end
  for _, it in ipairs(gItems) do
    if all or G.Stage(it, gprefs.threshold) then out[#out + 1] = it end
  end
  return out
end

function G.IsShown()
  return gprefs.show == true and #gShownList > 0 and not G.Glued()
end

-- Glued to the buff bar right now (the setting, and the buff bar switched on).
function G.Glued() return gprefs.glue == true and BB.IsEnabled() end

-- For Toolbox.Hud: the gear strip is built only when not glued.
function G.Wanted() return not G.Glued() end

-- Slots showing in the buff bar's third row (0 when not glued).
function G.GluedCount()
  if not G.Glued() then return 0 end
  return math.min(G.SLOTS, #gShownList)
end

-- The row of slots: the gear strip's content, or the buff bar's third row when glued.
function G.BuildRow()
  if clockTex < 0 then clockTex = ShroudLoadTexture(BB.CLOCK.path) end
  local s = size()
  local row = {}
  gSlots = {}
  for i = 1, G.SLOTS do
    local iconSpec = { width = s, height = s, onClick = function() end }   -- a click handler: tooltips show
    if clockTex >= 0 then iconSpec.texture = clockTex end
    local icon = UI.Image(iconSpec)
    local overlay, clock = BB.SweepHolder(s)
    local slot = UI.Row{ visible = false, children = { icon, overlay },     -- as the buff slots' style
      style = { width = s, height = s, marginRight = BB.GAP, backgroundColor = "#00000066", borderWidth = 0 } }
    gSlots[i] = { row = slot, icon = icon, overlay = overlay, clock = clock }
    row[i] = slot
  end
  gContent = UI.Row{ id = "gear", children = row }
  lastPoll = -math.huge                 -- new slots: fill them on the next tick
  return gContent
end
function G.BuildContent()
  G.inBuffBar = false
  return G.BuildRow()
end

-- For Toolbox.Hud (and BB.Unbuilt when glued): the row was destroyed; fillGear skips it until rebuilt.
function G.Unbuilt()
  gContent, gShown, G.inBuffBar = nil, nil, false
  gSlots = {}
end

-- The buff bar's icon size changed (BB.SetSize).
function G.ApplySize(n)
  for _, slot in ipairs(gSlots) do
    slot.row:SetStyle{ width = n, height = n }
    slot.icon:SetSize(n, n)
    slot.overlay:SetStyle{ width = n, height = n, marginLeft = -n }
    if slot.clock then slot.clock:SetSize(n, n) end
  end
  lastPoll = -math.huge                         -- ... on the next tick
  if G.Glued() then BB.Tick() else T.Hud.Refresh() end    -- re-fit the strip
end

function G.ContentSize()
  local cell = size() + BB.GAP
  return math.max(1, math.min(G.SLOTS, #gShownList)) * cell, cell
end

function G.GetSavedPosition() return gprefs.x, gprefs.y end
function G.SavePosition(x, y)
  if x ~= gprefs.x or y ~= gprefs.y then
    gprefs.x, gprefs.y = x, y
    gSave()
  end
end

local gearMover = T.Hud.MoverFor("gear", G.HOME)
G.GetPosition, G.MoveTo, G.Nudge, G.ResetPosition = gearMover.Get, gearMover.MoveTo, gearMover.Nudge,
  gearMover.Reset

-- Puts gShownList into the slots (only what changed) and refits the strip when that changes.
local function fillGear()
  if not gContent then return end
  for i, slot in ipairs(gSlots) do
    local it = gShownList[i]
    if it then
      if slot.tex ~= it.icon then
        slot.tex = it.icon
        if it.icon >= 0 then slot.icon:SetTexture(it.icon) end
      end
      local stage = G.Stage(it, gprefs.threshold)
      local k = it.dur <= 0 and (BB.CLOCK.FRAMES - 1) or BB.Frame(it.pct)
      local warn = stage ~= nil
      if k ~= slot.k or warn ~= slot.warn then
        if k > 0 then BB.ShowFrame(slot, k, warn) else BB.HideFrame(slot) end
        slot.k, slot.warn = k, warn
      end
      T.SetTooltip(slot.icon, string.format("%s\nDurability %s / %s (%d%%)%s%s", it.name, G.Num(it.dur),
        G.Num(it.primary), math.floor(it.pct * 100), stage == "broken" and "\nBroken: repair it"
        or (stage == "low" and "\nNeeds repair" or ""), G.StationNote(it)))
    end
    T.SetVisible(slot.row, it ~= nil)
  end
end

-- Reads the equipment (every G.POLL seconds, or `force`), and shows or hides the strip.
function G.Poll(force)
  local now = T.Now()
  local settings = T.Config.IsShown()
  if not force and settings == lastSettingsOpen and now - lastPoll < G.POLL then return end
  lastPoll, lastSettingsOpen = now, settings
  gItems = G.Items()
  table.sort(gItems, byDurability)
  -- An item changed stage (fell below the threshold, broke, was repaired): notify now, not at the
  -- next notification check (which reads this reading, G.Latest).
  local changed = false
  for _, it in ipairs(gItems) do
    local st = G.Stage(it, gprefs.threshold) or "ok"
    if gStages[it.key] ~= st then
      gStages[it.key], changed = st, true
    end
  end
  if changed and not force then T.Notify.Check() end
  gShownList = shownList()
  fillGear()
  local shown = (G.IsShown() or G.Glued()) and #gShownList or 0
  if shown ~= gShown then
    gShown = shown
    if G.Glued() then BB.Tick() else T.Hud.Refresh() end   -- glued: the buff strip re-fits
  end
end

-- From Toolbox.Tick (1 s).
function G.Tick()
  G.Poll(false)
end

function G.Init()
  local saved = T.ReadSaved("gear")
  gprefs = { show = true, threshold = G.THRESHOLD_DEFAULT }
  if type(saved) == "table" then
    gprefs.show = saved.show ~= false
    gprefs.glue = saved.glue == true
    for _, v in ipairs(G.THRESHOLDS) do if saved.threshold == v then gprefs.threshold = v end end
    if type(saved.x) == "number" and type(saved.y) == "number" then gprefs.x, gprefs.y = saved.x, saved.y end
  end
  gItems, gShownList, gShown, lastPoll, lastSettingsOpen = {}, {}, nil, -math.huge, nil
  T.Hud.Register("gear", G)
end

function G.GetShow() return gprefs.show == true end
function G.GetGlue() return gprefs.glue == true end

-- Glue the equipment bar under the buff bar's debuffs, or give it its own strip.
function G.SetGlue(on)
  gprefs.glue = on == true
  gSave()
  gShown = nil
  T.Hud.Build()
  G.Poll(true)
  BB.Tick()                            -- the rebuilt buff strip fits its rows now, not next tick
  T.Config.Sync()
end

function G.SetShow(on)
  gprefs.show = on == true
  gSave()
  gShown = nil
  G.Poll(true)
  if G.Glued() then BB.Tick() else T.Hud.Refresh() end
  T.Config.Sync()
end

-- Percent, one of G.THRESHOLDS. Returns false for anything else.
function G.SetThreshold(pct)
  local ok = false
  for _, v in ipairs(G.THRESHOLDS) do if v == pct then ok = true end end
  if not ok then return false end
  gprefs.threshold = pct
  gSave()
  for _, slot in ipairs(gSlots) do slot.k = nil end    -- redraw the sweeps' colours
  G.Poll(true)
  T.Config.Sync()
  return true
end

-- /toolbox gear: every worn item with durability, lowest first, and the raw fields.
function G.Lines()
  local worn = G.Items()
  table.sort(worn, byDurability)
  if #worn == 0 then return { "No worn items with durability (or the equipment isn't loaded yet)." } end
  local lines = { "Worn gear (repair below " .. gprefs.threshold .. "%):" }
  for _, it in ipairs(worn) do
    local stage = G.Stage(it, gprefs.threshold)
    lines[#lines + 1] = string.format("  %s: %d%% (%s / %s, new %s)%s%s", it.name,
      math.floor(it.pct * 100), G.Num(it.dur), G.Num(it.primary), G.Num(it.max),
      stage == "broken" and " BROKEN" or (stage == "low" and " needs repair" or ""),
      it.station and " crafting station repair" or "")
  end
  return lines
end

-- /toolbox gear debug: the laid-out sizes of a buff slot and a gear slot (and their rows), to
-- compare them in game (reported 2026-09-28: gear icons look larger and start further left).
function G.DebugLines()
  local function sz(e)
    if not e then return "none" end
    local ok, w, h = pcall(e.GetSize, e)
    if not ok then return "?" end
    return tostring(w) .. "x" .. tostring(h)
  end
  local function firstShown(pool)
    for _, slot in ipairs(pool or {}) do
      if slot.row:IsVisible() then return slot end
    end
    return nil
  end
  local b, g = firstShown(slots and slots.buffs), firstShown(gSlots)
  local lines = {
    string.format("icon size %d; glued %s (setting %s, buff bar %s); gear showing %d of %d worn; settings open %s",
      size(), tostring(G.Glued()), tostring(gprefs.glue == true), tostring(BB.IsEnabled()), #gShownList, #gItems,
      tostring(T.Config.IsShown())),
    "buff slot " .. sz(b and b.row) .. ", its icon " .. sz(b and b.icon),
    "gear slot " .. sz(g and g.row) .. ", its icon " .. sz(g and g.icon) .. ", sweep " .. sz(g and g.overlay),
    "rows: buffs " .. sz(content and content:Find("buffs")) .. ", debuffs " .. sz(content and content:Find("debuffs"))
      .. ", gear " .. sz(gContent),
  }
  if not b or not g then
    lines[#lines + 1] = "(a slot shows \"none\" when nothing is up in it: open settings for gear)"
  end
  return lines
end

-- ===========================================================================
-- Consumables bar (Toolbox.Consumables)
-- ===========================================================================
-- Food and potions in effect, as icons with the buff bar's sweep, on their own HUD strip or glued to
-- the buff bar as a row under the debuffs (above the equipment bar). Recognised by rune name
-- (BB.ConsumableKind), plus name parts the player adds. While the bar is on, they leave the buff bar
-- (owner, 2026-09-28); the buff bar's expiry alert, sound and red flash apply to them as to any buff,
-- and one that has run out simply goes. With the bar off they stay on the buff bar.
-- Saved var "consumables" (character scope): { show = bool, glue = bool, extra = { name parts }, x, y }.

K.FRAME_ID = "toolbox_consumables"
K.HOME = { 40, 340 }
K.SLOTS = 10
K.EXTRA_MAX = 20

K.DEFAULT_CATS = { Food = true, Potion = true, Poison = true, Consumable = true }   -- combat focused (owner)
K.DEFAULT_EXCLUDE = { "Scroll", "Torch", "Bait" }

local function defaultCats()
  local out = {}
  for k in pairs(K.DEFAULT_CATS) do out[k] = true end
  return out
end

local function defaultExclude()
  local out = {}
  for i, p in ipairs(K.DEFAULT_EXCLUDE) do out[i] = p end
  return out
end

K.MAX_DEFAULT = K.SLOTS          -- icons shown before the rest go into the group slot (a setting)

local kprefs = { show = true, glue = false, extra = {}, cats = defaultCats(), exclude = defaultExclude() }
local kGroup = nil             -- the consumables bar's group slot (long-lasting ones, and past the cap)
local kPlaceholder, kPlaceholderShown = nil, false   -- its name while empty and settings are open
local kGrouped, kGroupPool = {}, {}
local kCache = {}              -- rune name -> kind or false (a rune's name and label don't change)
local kShown = nil             -- K.IsShown() last time, to refresh the HUD when it changes

local function kSave() T.Save("consumables", kprefs) end

-- Glued to the buff bar right now (the setting, and the buff bar switched on).
function K.Glued() return kprefs.glue == true and kprefs.show == true and BB.IsEnabled() end

-- For Toolbox.Hud: its own strip only while it is on and not glued.
function K.Wanted() return kprefs.show == true and not K.Glued() end

function K.GluedCount()
  if not K.Glued() then return 0 end
  return math.min(K.SLOTS + 1, kCount)
end

-- Whether effect e goes on the consumables bar (it is on, and e is food, a potion or an added name).
function K.Takes(e)
  if kprefs.show ~= true then return false end
  local take = kCache[e.name]
  if take == nil then
    local rune = runes[e.name] or NOTHING
    take = BB.TakesConsumable(e.name, matchFor(e), rune.category, rune.debuff == true, kprefs.cats,
      kprefs.exclude, kprefs.extra)
    kCache[e.name] = take
  end
  return take
end

-- Forgets the decisions (the buff list's categories or the settings changed).
function K.Forget() kCache = {} end

-- The category keys, in the game's order.
function K.Categories()
  if type(ShroudBuffCategories) == "table" and #ShroudBuffCategories > 0 then
    local out = {}
    for i, k in ipairs(ShroudBuffCategories) do out[i] = k end
    return out
  end
  return BB.CATEGORIES
end

function K.GetCategory(key) return kprefs.cats[key] == true end

function K.SetCategory(key, on)
  local known = false
  for _, k in ipairs(K.Categories()) do
    if k == key then known = true end
  end
  if not known then return false end
  if on then kprefs.cats[key] = true else kprefs.cats[key] = nil end
  kSave()
  kCache = {}
  BB.Tick()
  T.Config.Sync()
  return true
end

function K.Exclude() return kprefs.exclude end

function K.IsShown()
  if kprefs.show ~= true or K.Glued() then return false end
  if T.Config.IsShown() then return true end     -- (empty or not) shown while settings are open, to place it
  if kprefs.combatOnly and not BB.InCombatWindow() then return false end
  return kCount > 0
end

function K.GroupSlot() return kGroup end

function K.ResizePlaceholder(n)
  if kPlaceholder then kPlaceholder:SetStyle(placeholderStyle(n)) end
end

-- The most icons before the rest go into the group slot, 1..K.SLOTS.
function K.GetMax() return kprefs.max or K.MAX_DEFAULT end

function K.SetMax(n)
  if type(n) ~= "number" or n ~= math.floor(n) or n < 1 or n > K.SLOTS then return false end
  kprefs.max = n
  kSave()
  BB.Tick()
  T.Config.Sync()
  return true
end

-- Its own "only during combat" (on its own strip; in the Toolbelt it follows the Toolbelt).
function K.GetCombatOnly() return kprefs.combatOnly == true end

function K.SetCombatOnly(on)
  kprefs.combatOnly = on == true
  kSave()
  BB.Tick()
  T.Config.Sync()
end

-- The row of slots: its strip's content, or a row of the buff bar when glued (`gapBelow`: another row
-- follows it).
function K.BuildRow(gapBelow)
  if clockTex < 0 then clockTex = ShroudLoadTexture(BB.CLOCK.path) end
  local row = { makePlaceholder("consumables_placeholder", "Consumables") }
  kPlaceholder, kPlaceholderShown = row[1], false
  slots.consumables = {}
  for i = 1, K.SLOTS do
    slots.consumables[i] = makeSlot(false)
    row[#row + 1] = slots.consumables[i].row
  end
  kGroup = makeGroupSlot()
  row[#row + 1] = kGroup.row
  kContent = UI.Row{ id = "consumables", style = { marginBottom = gapBelow and BB.GAP or 0 }, children = row }
  kShown = nil
  return kContent
end
function K.BuildContent()
  K.inBuffBar = false
  return K.BuildRow(false)
end

-- For Toolbox.Hud (and BB.Unbuilt when glued): the row was destroyed; K.Fill skips it until rebuilt.
function K.Unbuilt()
  kContent, kShown, K.inBuffBar, kGroup, kPlaceholder, kPlaceholderShown = nil, nil, false, nil, nil, false
  slots.consumables = {}
end

function K.ContentSize()
  local cell = size() + BB.GAP
  if kPlaceholderShown then return BB.PLACEHOLDER_CELLS * cell, cell end
  return math.max(1, math.min(K.SLOTS + 1, kCount)) * cell, cell   -- + the group slot
end

function K.GetSavedPosition() return kprefs.x, kprefs.y end
function K.SavePosition(x, y)
  if x ~= kprefs.x or y ~= kprefs.y then
    kprefs.x, kprefs.y = x, y
    kSave()
  end
end

local consMover = T.Hud.MoverFor("consumables", K.HOME)
K.GetPosition, K.MoveTo, K.Nudge, K.ResetPosition = consMover.Get, consMover.MoveTo, consMover.Nudge,
  consMover.Reset

-- From BB.Tick: the consumables in effect ({ e, left, total, warn } each), soonest to run out first.
-- Long-lasting consumables (more than BB.GroupAfter() left, as on the buff bar) and any past the icon
-- cap (K.GetMax) share the group slot, like the buff bar's (owner, 2026-09-29).
function K.Fill(list)
  BB.SortByExpiry(list)
  local after, cap = BB.GroupAfter(), K.GetMax()
  local shownN = 0
  local grouped = clear(kGrouped)
  for _, x in ipairs(list) do
    if shownN >= cap or BB.GroupedByTime(x.remaining, after) then
      local rune = runes[x.name] or NOTHING
      local tex = (type(rune.icon) == "number" and rune.icon >= 0) and rune.icon or ShroudGetBuffIcon(x.e.index)
      local g = pooled(kGroupPool, #grouped + 1)
      g[1], g[2], g[3] = labelFor(x.e), x.remaining, tex
      grouped[#grouped + 1] = g
      x.grouped = true
    else
      shownN = shownN + 1
      x.grouped = false
    end
  end
  local count = shownN + (#grouped > 0 and 1 or 0)
  local pool = slots.consumables
  if kContent and (not K.Glued() or BB.IsShown()) then
    local slot = 0
    for _, x in ipairs(list) do
      if not x.grouped then
        slot = slot + 1
        if pool[slot] then fill(pool[slot], x.e, x.left, x.total, x.warn, x.warn and prefs.flash) end
      end
    end
    for i = slot + 1, K.SLOTS do
      if pool[i] then fill(pool[i], nil) end
    end
    fillGroup(kGroup, grouped)
  end
  -- empty on its own strip while settings are open: its name, to place it by
  local empty = count == 0 and not K.Glued() and T.Config.IsShown()
  if kPlaceholder and empty ~= kPlaceholderShown then
    kPlaceholderShown = empty
    kPlaceholder:SetVisible(empty)
    count = -1                         -- force the refit below
  end
  local changed = count ~= kCount
  if count < 0 then count = 0 end
  kCount = count
  local shownNow = K.IsShown()
  if (changed or shownNow ~= kShown) and not K.Glued() then T.Hud.Refresh() end
  kShown = shownNow
end

-- The consumables in effect now, for /toolbox consumables: { label, name, category }.
function K.Current()
  local out = {}
  for _, e in ipairs(readEffects()) do
    local rune = runes[e.name] or NOTHING
    if BB.TakesConsumable(e.name, matchFor(e), rune.category, rune.debuff == true, kprefs.cats, kprefs.exclude,
        kprefs.extra) then
      out[#out + 1] = { label = labelFor(e), name = e.name, category = rune.category or "by name",
                        remaining = e.remaining }
    end
  end
  return out
end

-- A saved list of name parts, keeping strings only, at most K.EXTRA_MAX.
local function nameParts(list)
  local out = {}
  for _, part in ipairs(type(list) == "table" and list or {}) do
    if type(part) == "string" and part ~= "" and #out < K.EXTRA_MAX then out[#out + 1] = part end
  end
  return out
end

function K.Init()
  local saved = T.ReadSaved("consumables")
  kprefs = { show = true, glue = false, extra = {}, cats = defaultCats(), exclude = defaultExclude() }
  if type(saved) == "table" then
    kprefs.show = saved.show ~= false
    kprefs.glue = saved.glue == true
    kprefs.extra = nameParts(saved.extra)
    -- categories arrived later (API 23): a save without them keeps the defaults
    if type(saved.cats) == "table" then
      kprefs.cats = {}
      for k, v in pairs(saved.cats) do
        if type(k) == "string" and v == true then kprefs.cats[k] = true end
      end
    end
    if type(saved.exclude) == "table" then kprefs.exclude = nameParts(saved.exclude) end
    local max = saved.max
    if type(max) == "number" and max == math.floor(max) and max >= 1 and max <= K.SLOTS then kprefs.max = max end
    kprefs.combatOnly = saved.combatOnly == true
    if type(saved.x) == "number" and type(saved.y) == "number" then kprefs.x, kprefs.y = saved.x, saved.y end
  end
  kCache, kCount, kShown, kContent = {}, 0, nil, nil
  T.Hud.Register("consumables", K)
end

function K.GetShow() return kprefs.show == true end
function K.GetGlue() return kprefs.glue == true end
function K.Extra() return kprefs.extra end

-- The bar on or off, glued or not: both change which strips exist, so the HUD is rebuilt.
local function rebuild()
  kSave()
  kCache, kCount = {}, 0
  T.Hud.Build()
  BB.Tick()
  T.Config.Sync()
end

function K.SetShow(on)
  kprefs.show = on == true
  rebuild()
end

function K.SetGlue(on)
  kprefs.glue = on == true
  rebuild()
end

-- Adds / removes a name part (any case; matched in the rune name or the displayed name). Returns ok, message.
local function changedLists()
  kSave()
  kCache = {}
  BB.Tick()
  T.Config.Sync()
end

-- Adds a name part to a list ("extra": always on the bar; "exclude": never). Returns ok, message.
local function addPart(list, part, done, example)
  part = T.Trim(part or "")
  if part == "" then return false, "Give a name, or part of one: " .. example end
  for _, p in ipairs(list) do
    if p:lower() == part:lower() then return false, "Already in the list: " .. p .. "." end
  end
  if #list >= K.EXTRA_MAX then return false, "At most " .. K.EXTRA_MAX .. " names." end
  list[#list + 1] = part
  changedLists()
  return true, string.format(done, part)
end

local function removePart(list, part, done)
  part = T.Trim(part or ""):lower()
  for i, p in ipairs(list) do
    if p:lower() == part then
      table.remove(list, i)
      changedLists()
      return true, string.format(done, p)
    end
  end
  return false, "Not in the list: " .. part .. "."
end

function K.AddExtra(part)
  return addPart(kprefs.extra, part, "Buffs matching '%s' now go on the consumables bar.",
    "/" .. T.commands[1] .. " consumables add Poison")
end

function K.RemoveExtra(part)
  return removePart(kprefs.extra, part, "No longer always on the bar: %s.")
end

function K.AddExclude(part)
  return addPart(kprefs.exclude, part, "Buffs matching '%s' stay off the consumables bar.",
    "/" .. T.commands[1] .. " consumables exclude add Scroll")
end

function K.RemoveExclude(part)
  return removePart(kprefs.exclude, part, "No longer left out: %s.")
end

-- ===========================================================================
-- Toolbox.BuffBlock (MB): the buff block (/toolbox buffs block)
-- ===========================================================================
-- Every buff and debuff in one block, soonest to run out first, row after row: no group slot, nothing
-- folded into a count (owner, 2026-10-03). Its own strip, never in the Toolbelt; MB.WIDTH icons a row (the
-- player's choice), its own icon size, its own "only during combat". The buff bar's sweeps, flash, countdown,
-- click to dismiss and "replace the game's buff bar" apply to it too; the alerts run whatever shows.
-- Debuffs are outlined in red. Up to MB.SLOTS icons, each with a SHORT tooltip (name, debuff, time left to
-- the minute): the game's full tooltips on that many icons, beside the buff bar's, would run the add-on out
-- of its 65,536 characters of text.
--
-- Filled from BB.Tick (MB.Collecting / MB.Fill); a fixed pool of MB.SLOTS slots built when shown, in rows of
-- the width (a width change rebuilds it: rare), resized in place.
-- Saved var "buffblock": { show = bool (default false), width = 1..MB.WIDTH_MAX, size = BB.SIZE_MIN..MAX,
-- combatOnly = bool, x, y }.

MB.FRAME_ID = "toolbox_buffblock"
MB.HOME = { 40, 520 }
MB.SLOTS = 24            -- (60 in 1.2.0, 40 to 1.9.1, 30 to 1.11.0: lowered for the element budget; owner 2026-10-03,
                         -- review 66, 2026-12-01)
MB.WIDTH_MIN, MB.WIDTH_MAX, MB.WIDTH_DEFAULT = 1, 30, 10
MB.PLACEHOLDER = "Buff block"

local mprefs = { show = false }
local mbContent, mbPlaceholder, mbPlaceholderShown = nil, nil, false
local mbSlots, mbRows = {}, {}
local mbCount = 0              -- effects showing now
local mbShown = nil            -- MB.IsShown() at the last fill, to refresh the HUD when it changes

local function mSave() T.Save("buffblock", mprefs) end
local function mSize() return mprefs.size or BB.SIZE_DEFAULT end
local function mWidth() return mprefs.width or MB.WIDTH_DEFAULT end

-- For Toolbox.Hud: a strip only while it is on.
function MB.Wanted() return mprefs.show == true end

function MB.IsShown()
  if mprefs.show ~= true then return false end
  if T.Config.IsShown() then return true end      -- (empty or not) to place it
  if mprefs.combatOnly and not BB.InCombatWindow() then return false end
  return mbCount > 0
end

-- Built and showing (with an effect, or settings open): BB.Tick fills it.
function MB.Collecting()
  return mbContent ~= nil and mprefs.show == true and (T.Config.IsShown()
    or not mprefs.combatOnly or BB.InCombatWindow())
end

function MB.BuildContent()
  if clockTex < 0 then clockTex = ShroudLoadTexture(BB.CLOCK.path) end
  local s, width = mSize(), mWidth()
  mbPlaceholder = UI.Label{ id = "buffblock_placeholder", text = MB.PLACEHOLDER, class = "dim", visible = false,
    style = placeholderStyle(s) }
  mbPlaceholderShown = false
  mbSlots, mbRows = {}, {}
  local rows = { mbPlaceholder }
  for r = 1, math.ceil(MB.SLOTS / width) do
    local kids = {}
    for c = 1, width do
      local i = (r - 1) * width + c
      if i <= MB.SLOTS then
        mbSlots[i] = makeSlot(false, s)
        kids[#kids + 1] = mbSlots[i].row
      end
    end
    mbRows[r] = UI.Row{ visible = false, style = { marginBottom = BB.GAP }, children = kids }
    rows[#rows + 1] = mbRows[r]
  end
  mbContent = UI.Column{ id = "buffblock", children = rows }
  mbShown = nil
  return mbContent
end

function MB.Unbuilt()
  mbContent, mbPlaceholder, mbPlaceholderShown, mbShown = nil, nil, false, nil
  mbSlots, mbRows = {}, {}
end

function MB.ContentSize()
  local cell = mSize() + BB.GAP
  if mbPlaceholderShown then return BB.PLACEHOLDER_CELLS * cell, cell end
  local n = math.max(1, math.min(mbCount, MB.SLOTS))
  return math.min(n, mWidth()) * cell, math.ceil(n / mWidth()) * cell
end

-- From BB.Tick: every effect ({ e, left, total, warn, debuff } each), soonest to run out first.
function MB.Fill(list)
  if not mbContent then return end
  local n = math.min(#list, MB.SLOTS)
  for i, slot in ipairs(mbSlots) do
    local x = list[i]
    if x then
      fill(slot, x.e, x.left, x.total, x.warn, x.warn and prefs.flash, x.debuff, true)
    else
      fill(slot, nil)
    end
  end
  local width = mWidth()
  for r, row in ipairs(mbRows) do T.SetVisible(row, (r - 1) * width < n) end
  local empty = n == 0 and T.Config.IsShown()
  if empty ~= mbPlaceholderShown then
    mbPlaceholderShown = empty
    mbPlaceholder:SetVisible(empty)
  end
  mbCount = n
  local shown = MB.IsShown()
  if shown ~= mbShown or n ~= MB.sizedFor then          -- shown or hidden, or a re-fit
    mbShown, MB.sizedFor = shown, n
    T.Hud.Refresh()
  end
end

-- When nothing fills it (the block hidden: off-combat with "only during combat"), it still needs to hide.
function MB.Tick()
  if not mbContent then return end
  local shown = MB.IsShown()
  if shown ~= mbShown then
    mbShown = shown
    if not MB.Collecting() then mbCount = 0 end
    T.Hud.Refresh()
  end
end

function MB.GetSavedPosition() return mprefs.x, mprefs.y end
function MB.SavePosition(x, y)
  if x ~= mprefs.x or y ~= mprefs.y then
    mprefs.x, mprefs.y = x, y
    mSave()
  end
end

local blockMover = T.Hud.MoverFor("buffblock", MB.HOME)
MB.GetPosition, MB.MoveTo, MB.Nudge, MB.ResetPosition = blockMover.Get, blockMover.MoveTo, blockMover.Nudge,
  blockMover.Reset

function MB.GetShow() return mprefs.show == true end
function MB.SetShow(on)
  mprefs.show = on == true
  mSave()
  if not mprefs.show then mbCount = 0 end
  T.Hud.Build(true)                    -- its frame exists only while it is on (HUD frames are limited)
  BB.Tick()
  T.Hud.Refresh()
  T.Config.Sync()
end

function MB.GetWidth() return mWidth() end
function MB.SetWidth(n)
  if not inRange(n, MB.WIDTH_MIN, MB.WIDTH_MAX) then return false end
  if n == mWidth() then return true end
  mprefs.width = n
  mSave()
  if mprefs.show then
    T.Hud.Rebuild("buffblock")         -- other rows: its strip rebuilt (rare)
    BB.Tick()
  end
  T.Config.Sync()
  return true
end

function MB.GetSize() return mSize() end
function MB.SetSize(n)
  if not inRange(n, BB.SIZE_MIN, BB.SIZE_MAX) then return false end
  mprefs.size = n
  mSave()
  for _, slot in ipairs(mbSlots) do                 -- in place: a slider fires many changes
    slot.row:SetStyle{ width = n, height = n }
    slot.icon:SetSize(n, n)
    BB.SizeWedge(slot, n)
    slot.countdown:SetStyle(countStyle(n, countFont(n), 0, 0))
  end
  if mbPlaceholder then mbPlaceholder:SetStyle(placeholderStyle(n)) end
  MB.sizedFor = nil
  BB.Tick()
  T.Config.Sync()
  return true
end

function MB.GetCombatOnly() return mprefs.combatOnly == true end
function MB.SetCombatOnly(on)
  mprefs.combatOnly = on == true
  mSave()
  BB.Tick()
  MB.Tick()
  T.Config.Sync()
end

-- From BB.Init (before Toolbox.Hud builds the strips).
function MB.Init()
  local saved = T.ReadSaved("buffblock")
  mprefs = { show = false }
  if type(saved) == "table" then
    mprefs.show = saved.show == true
    if inRange(saved.width, MB.WIDTH_MIN, MB.WIDTH_MAX) then mprefs.width = saved.width end
    if inRange(saved.size, BB.SIZE_MIN, BB.SIZE_MAX) then mprefs.size = saved.size end
    mprefs.combatOnly = saved.combatOnly == true
    if type(saved.x) == "number" and type(saved.y) == "number" then mprefs.x, mprefs.y = saved.x, saved.y end
  end
  mbCount, mbShown = 0, nil
  T.Hud.Register("buffblock", MB)
end

-- the strip: built before the target (which goes last); its settings cleared by Backup & reset
table.insert(T.Hud.ORDER, #T.Hud.ORDER, "buffblock")
T.Backup.KEYS[#T.Backup.KEYS + 1] = "buffblock"
