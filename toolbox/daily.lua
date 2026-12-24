-- Toolbox: daily.lua
-- Daily stats (/toolbox daily): gold picked up, kills, and adventurer / producer XP
-- gained today. Resets at local midnight (see Toolbox.Today). Kept per character in
-- the saved var "daily", so it survives reloads and relogs on the same day.
--
-- day = {
--   v     = 1,
--   key   = "local:2026-09-27",   -- Toolbox.Today() key the counts belong to
--   gold  = n, kills = n, a = n, p = n,   -- today's counts
--   items = { [name] = n },  -- items gained today, by name (at most D.MAX_KINDS names)
--   dropped = n,             -- item kinds the game didn't itemise (past 20 in one call)
--   last  = { gold = n|nil, a = n|nil, p = n|nil },  -- last readings, to diff against
--   -- crafting and gathering (API 18 result events; added 2026-09-29, filled in for older days):
--   crafted  = { [name] = n },   -- products taken off a station: gained while a crafting window was open,
--                                -- and named like a recipe crafted today (D.IsProduct)
--   station  = { [name] = n },   -- other items gained at a station (materials taken back, salvage returns)
--   used     = { [name] = n },   -- materials the crafts used (ShroudGetRecipe's ingredients x attempts)
--   products = { [name] = true }, -- products named by craft results (`item`, API 24)
--   pending  = { [name] = n },   -- API 24: counted from a craft result (made, or left over) but not yet taken
--                                -- off the station; what is taken there uses this up instead of counting again
--   early    = { [name] = n },   -- taken off a station and counted by name before a craft result named it;
--                                -- a later API 24 result uses this up instead of counting again
--   gathered = { [name] = n },   -- what harvested nodes' loot windows held
--   recipes  = { [recipe] = { n = crafts, exc = n, fail = n } },   -- "Recipe: " removed from the name
--   craft    = { n = crafts, exc = n, fail = n, salvaged = n, xp = n, dropped = results not delivered },
--   gather   = { nodes = n, failed = n, xp = n, dropped = results not delivered },
--   types    = { [name] = kind }, -- API 52: each item's itemType as gained ("reagent", "armor"...; the same in every
--                                -- language), for the Loot Tracker's "By kind" line (owner, 2026-12-01)
--   skills   = n,              -- skill levels gained today (D.SkillGains)
--   deaths   = n,              -- times you died today (ShroudOnDeathChanged)
--   since    = nil or a copy of the counts above when the player pressed the Loot Tracker's Reset, plus
--              at = "HH:MM" (D.StartRun) and played = seconds of play since (D.Tick: only while logged in
--              with Toolbox running): the Loot Tracker shows the day minus it (D.RunOf) and rates per hour of
--              that play; gone at midnight
-- }
-- The loot list (Loot Tracker, "Looted") is `items` minus `crafted`, `station` and `gathered` (plus
-- `pending`, which isn't in `items` yet), per name, unless the player includes them.
-- What was made: from API 24 a craft result says it (`item` x `made`, and `items` = everything it put
-- out), counted at once. Before that (2026-09-29 in game: `item` = the recipe's name, no `made`) it is
-- counted as it reaches the bags at a station, by name (D.IsProduct).

local T = Toolbox
local D = {}
Toolbox.Daily = D

local UI = T.UI
local WINDOW_ID = "toolbox_daily"
local GUTTER = 8
D.FORMAT = 1
D.MAX_KINDS = 250                 -- distinct item names kept per day (saved-var size)
D.OTHER = "(other items)"         -- where kinds past D.MAX_KINDS are counted

-- ---------------------------------------------------------------------------
-- Model (plain data, no API calls)
-- ---------------------------------------------------------------------------

D.MAX_RECIPES = 100               -- recipes kept per day

function D.New(key)
  return D.Upgrade({ v = D.FORMAT, key = key, gold = 0, kills = 0, a = 0, p = 0, items = {}, dropped = 0,
                     last = {} })
end

local function isCount(x) return type(x) == "number" and x == x and x >= 0 end

function D.IsValid(d)
  if type(d) ~= "table" or d.v ~= D.FORMAT or type(d.key) ~= "string" or type(d.last) ~= "table" then
    return false
  end
  for _, k in ipairs({ "gold", "kills", "a", "p" }) do
    if not isCount(d[k]) then return false end
  end
  -- items / dropped arrived after v1 shipped: absent is fine (D.Upgrade fills them in).
  if d.items ~= nil then
    if type(d.items) ~= "table" then return false end
    for name, n in pairs(d.items) do
      if type(name) ~= "string" or not isCount(n) then return false end
    end
  end
  if d.dropped ~= nil and not isCount(d.dropped) then return false end
  return true
end

-- A name -> count table from a save, keeping only valid entries (crafting fields: a bad entry is
-- dropped, not the whole day).
local function counts(t)
  local out = {}
  if type(t) ~= "table" then return out end
  for name, n in pairs(t) do
    if type(name) == "string" and isCount(n) then out[name] = n end
  end
  return out
end

local function totals(t, keys)
  local out = {}
  for _, k in ipairs(keys) do
    local v = type(t) == "table" and t[k] or nil
    out[k] = isCount(v) and v or 0
  end
  return out
end

-- Fills in fields added after the first v1 saves (and cleans the crafting ones).
function D.Upgrade(d)
  d.items = d.items or {}
  d.dropped = d.dropped or 0
  d.crafted, d.gathered = counts(d.crafted), counts(d.gathered)
  d.station, d.used, d.pending = counts(d.station), counts(d.used), counts(d.pending)
  d.early = counts(d.early)
  local products = {}
  if type(d.products) == "table" then
    for name, v in pairs(d.products) do
      if type(name) == "string" and v == true then products[name] = true end
    end
  end
  d.products = products
  local recipes = {}
  if type(d.recipes) == "table" then
    for name, r in pairs(d.recipes) do
      if type(name) == "string" and type(r) == "table" then recipes[name] = totals(r, { "n", "exc", "fail" }) end
    end
  end
  d.recipes = recipes
  local types = {}
  if type(d.types) == "table" then
    for name, kind in pairs(d.types) do
      if type(name) == "string" and type(kind) == "string" and kind ~= "" then types[name] = kind end
    end
  end
  d.types = types
  d.skills = isCount(d.skills) and d.skills or 0
  d.deaths = isCount(d.deaths) and d.deaths or 0
  d.craft = totals(d.craft, { "n", "exc", "fail", "salvaged", "xp", "dropped" })
  d.gather = totals(d.gather, { "nodes", "failed", "xp", "dropped" })
  return d
end

-- Adds `qty` of `name` to a name -> count table, capped at D.MAX_KINDS names (the rest go to D.OTHER).
local function addCount(t, name, qty)
  if t[name] == nil then
    local kinds = 0
    for _ in pairs(t) do kinds = kinds + 1 end
    if kinds >= D.MAX_KINDS then name = D.OTHER end
  end
  t[name] = (t[name] or 0) + qty
end

-- A recipe's name as a row shows it: "Recipe: Crimson Pine Board" -> "Crimson Pine Board". Nothing
-- more is guessed (item names can have brackets too: "Hopper (Bait)").
function D.RecipeName(name)
  if type(name) ~= "string" then return nil end
  if name:sub(1, 8) == "Recipe: " then name = name:sub(9) end
  return name ~= "" and name or nil
end

local function num(r, k)
  local v = T.Field(r, k)
  return isCount(v) and v or 0
end

-- Whether `name` is the product of a recipe crafted today: the recipe's name, or the recipe's name with
-- a station in brackets ("Crimson Pine Binding" for "Crimson Pine Binding (Milling)"). In game
-- (2026-09-29) both products seen were named that way. A material returned to the bags isn't.
function D.IsProduct(d, name)
  if type(name) ~= "string" or name == "" then return false end
  if d.recipes[name] or d.products[name] then return true end
  local prefix = name .. " ("
  for recipe in pairs(d.recipes) do
    if recipe:sub(1, #prefix) == prefix then return true end
  end
  return false
end

-- Moves items counted as made that aren't named like a crafted recipe to `station` (days recorded
-- before that rule counted materials taken back off a station as made; owner, 2026-09-29).
function D.Reclassify(d)
  for name, n in pairs(d.crafted) do
    if not D.IsProduct(d, name) then
      d.station[name] = (d.station[name] or 0) + n
      d.crafted[name] = nil
    end
  end
end

-- Adds the materials one result used: each ingredient that isn't a tool or optional, times the crafts
-- attempted. `getRecipe(id)` is ShroudGetRecipe (or nil without it).
local function addUsed(d, r, getRecipe)
  local id = T.Field(r, "recipeId")
  if type(getRecipe) ~= "function" or type(id) ~= "number" then return end
  local ok, recipe = pcall(getRecipe, id)
  if not ok or recipe == nil then return end
  local attempts = num(r, "quantity")
  if attempts == 0 then attempts = num(r, "crafted") + num(r, "failed") end
  for _, ing in ipairs(T.List(T.Field(recipe, "ingredients"))) do
    local name, per = T.Field(ing, "name"), T.Field(ing, "quantity")
    if type(name) == "string" and isCount(per) and per > 0 and T.Field(ing, "tool") ~= true
        and T.Field(ing, "optional") ~= true then
      addCount(d.used, name, per * attempts)
    end
  end
end

-- API 24: what one craft result put out, counted at once. `item` x `made` is what was made; the rest of
-- `items` (leftovers such as an empty vial) goes to `station`, and so do other names in `items` unless the
-- recipe's fixed yield (`ShroudGetRecipe(id).results`) names them as products. All of it is also `pending`
-- until taken off the station (D.AddItems).
local function markProduct(d, name)
  if d.products[name] then return end
  local n = 0
  for _ in pairs(d.products) do n = n + 1 end
  if n < D.MAX_RECIPES then d.products[name] = true end
end

-- Counts `qty` of `name` from a craft result as made (`product`) or not, unless it was already taken off
-- the station and counted by name (`early`): then only moves it to made if the name rule had it apart.
local function place(d, name, qty, product)
  local seen = math.min(qty, d.early[name] or 0)
  if seen > 0 then
    d.early[name] = d.early[name] > seen and d.early[name] - seen or nil
    local wrong = product and math.min(seen, d.station[name] or 0) or 0
    if wrong > 0 then
      d.station[name] = d.station[name] > wrong and d.station[name] - wrong or nil
      addCount(d.crafted, name, wrong)
    end
  end
  local rest = qty - seen
  if rest > 0 then
    addCount(product and d.crafted or d.station, name, rest)
    addCount(d.pending, name, rest)
  end
  if product then markProduct(d, name) end
end

local function addMade(d, r, getRecipe, made)
  local item = T.Field(r, "item")
  local products = {}
  if type(item) == "string" and item ~= "" then products[item] = true end
  local id = T.Field(r, "recipeId")
  if type(getRecipe) == "function" and type(id) == "number" then
    local ok, recipe = pcall(getRecipe, id)
    if ok and recipe ~= nil then
      for _, res in ipairs(T.List(T.Field(recipe, "results"))) do
        local name = T.Field(res, "name")
        if type(name) == "string" and name ~= "" then products[name] = true end
      end
    end
  end
  local left = made                    -- product items still to place (made, from `items` or else `item`)
  local listed = false
  for _, it in ipairs(T.List(T.Field(r, "items"))) do
    local name, qty = T.Field(it, "name"), T.Field(it, "quantity")
    if type(name) == "string" and name ~= "" and isCount(qty) and qty > 0 then
      listed = true
      if products[name] then
        place(d, name, qty, true)               -- a product (even past `made`: trust the list)
        left = math.max(0, left - qty)
      else
        place(d, name, qty, false)
      end
    end
  end
  if not listed and left > 0 and type(item) == "string" and item ~= "" then place(d, item, left, true) end
end

-- Adds one ShroudOnCraftResults batch (results may be game objects). `getRecipe`: ShroudGetRecipe, for
-- the materials used and (API 24) the fixed yield. `dropped`: results past the 20 one call carries.
-- Returns true when counted.
function D.AddCraftResults(d, results, getRecipe, dropped)
  local changed = false
  if isCount(dropped) and dropped > 0 then
    d.craft.dropped = d.craft.dropped + dropped
    changed = true
  end
  for _, r in ipairs(T.List(results)) do
    local kind = T.Field(r, "kind")
    if kind == "salvage" then
      d.craft.salvaged = d.craft.salvaged + math.max(1, num(r, "quantity"))   -- returns counted as they arrive
      d.craft.xp = d.craft.xp + num(r, "experience")
      changed = true
    elseif kind == "craft" or kind == "refine" then
      local made, exc, fail = num(r, "crafted"), num(r, "exceptional"), num(r, "failed")
      d.craft.n, d.craft.exc, d.craft.fail = d.craft.n + made, d.craft.exc + exc, d.craft.fail + fail
      d.craft.xp = d.craft.xp + num(r, "experience")
      local name = D.RecipeName(T.Field(r, "recipeName")) or D.RecipeName(T.Field(r, "item"))
      if name then
        local rec = d.recipes[name]
        if not rec then
          local n = 0
          for _ in pairs(d.recipes) do n = n + 1 end
          if n < D.MAX_RECIPES then
            rec = { n = 0, exc = 0, fail = 0 }
            d.recipes[name] = rec
          end
        end
        if rec then rec.n, rec.exc, rec.fail = rec.n + made, rec.exc + exc, rec.fail + fail end
      end
      addUsed(d, r, getRecipe)
      local itemsMade = T.Field(r, "made")
      if isCount(itemsMade) then addMade(d, r, getRecipe, itemsMade) end
      -- `item` names what was made from API 24 (before, the recipe's name: "Recipe: ..."). It marks that
      -- item as a product for items taken off a station beyond what the results counted.
      local item = T.Field(r, "item")
      if type(item) == "string" and item ~= "" and item:sub(1, 8) ~= "Recipe: " and item ~= T.Field(r, "recipeName")
          and not d.products[item] then
        local n = 0
        for _ in pairs(d.products) do n = n + 1 end
        if n < D.MAX_RECIPES then d.products[item] = true end
      end
      changed = true
    end
  end
  return changed
end

-- Adds one ShroudOnGatherResults batch. `dropped`: results past the 20 one call carries. Returns true
-- when counted.
function D.AddGatherResults(d, results, dropped)
  local changed = false
  if isCount(dropped) and dropped > 0 then
    d.gather.dropped = d.gather.dropped + dropped
    changed = true
  end
  for _, r in ipairs(T.List(results)) do
    d.gather.nodes = d.gather.nodes + 1
    if T.Field(r, "failed") == true then d.gather.failed = d.gather.failed + 1 end
    d.gather.xp = d.gather.xp + num(r, "experience")
    for _, it in ipairs(T.List(T.Field(r, "items"))) do
      local name, qty = T.Field(it, "name"), T.Field(it, "quantity")
      if type(name) == "string" and name ~= "" and isCount(qty) and qty > 0 then addCount(d.gathered, name, qty) end
    end
    changed = true
  end
  return changed
end

-- The looted count of `name`: gained, less what was made, came off a station or was gathered (never
-- below 0). What a craft result counted but is still on the table (`pending`) isn't in `items` yet.
function D.Looted(d, name)
  local n = (d.items[name] or 0) - (d.crafted[name] or 0) - (d.station[name] or 0) - (d.gathered[name] or 0)
    + (d.pending[name] or 0)
  return n > 0 and n or 0
end

-- Adds one ShroudOnItemsGained batch. `atStation`: a crafting window is open, so the items came off a
-- station: counted as made when named like a recipe crafted today, otherwise as other station items
-- (materials taken back, salvage returns). Returns true when anything was counted.
function D.AddItems(d, items, dropped, atStation)
  local changed = false
  for _, item in ipairs(type(items) == "table" and items or {}) do
    local name, qty = type(item) == "table" and item.name, type(item) == "table" and item.quantity
    if type(name) == "string" and name ~= "" and isCount(qty) and qty > 0 then
      addCount(d.items, name, qty)
      local kind = item.itemType
      if type(kind) == "string" and kind ~= "" and d.items[name] then d.types[name] = kind end   -- (not D.OTHER)
      if atStation then
        -- first what a craft result already counted (API 24), then the name rule for the rest
        local ahead = d.pending[name] or 0
        local rest = qty - math.min(qty, ahead)
        if ahead > 0 then d.pending[name] = ahead > qty and ahead - qty or nil end
        if rest > 0 then
          if D.IsProduct(d, name) then addCount(d.crafted, name, rest) else addCount(d.station, name, rest) end
          addCount(d.early, name, rest)
        end
      end
      changed = true
    end
  end
  if isCount(dropped) and dropped > 0 then
    d.dropped = d.dropped + dropped
    changed = true
  end
  return changed
end

-- Items by kind (API 52's itemType; owner, 2026-12-01): { { kind, n }, ... } most first, from a name -> count table
-- and the day's `types` (names without one left out). Pure.
D.KIND_WORDS = { weapon = "weapons", armor = "armor", jewelry = "jewelry", tool = "tools", component = "components",
                 reagent = "reagents", material = "materials", food = "food", potion = "potions",
                 consumable = "consumables", decoration = "decorations", container = "containers", book = "books",
                 recipe = "recipes", currency = "currency", other = "other" }
D.KINDS_SHOWN = 4                 -- kinds on the line; the tooltip has every one
function D.ByKind(byName, types)
  local sums = {}
  for name, n in pairs(byName or {}) do
    local kind = types and types[name]
    if kind then sums[kind] = (sums[kind] or 0) + n end
  end
  local list = {}
  for kind, n in pairs(sums) do list[#list + 1] = { kind = kind, n = n } end
  table.sort(list, function(x, y)
    if x.n ~= y.n then return x.n > y.n end
    return x.kind < y.kind
  end)
  return list
end

-- "By kind: 40 reagents, 12 materials, 3 armor, +2 more" (at most `max` kinds; all without), or nil when none.
function D.KindsText(list, max)
  if #list == 0 then return nil end
  local parts = {}
  for i, k in ipairs(list) do
    if max and i > max then
      parts[#parts + 1] = "+" .. (#list - max) .. " more"
      break
    end
    local word = D.KIND_WORDS[k.kind] or k.kind
    if k.n == 1 and word:sub(-1) == "s" then word = word:sub(1, -2) end       -- "1 book", "2 books"
    parts[#parts + 1] = T.FormatNumber(k.n) .. " " .. word
  end
  return "By kind: " .. table.concat(parts, ", ")
end

-- Item names sorted by count (highest first), then name.
function D.SortedItems(d)
  local names = {}
  for name in pairs(d.items) do names[#names + 1] = name end
  table.sort(names, function(x, y)
    if d.items[x] ~= d.items[y] then return d.items[x] > d.items[y] end
    return x < y
  end)
  return names
end

-- Starts a new day when the key changed. Keeps the last readings so gains
-- that straddle midnight land on the new day. Returns true when it rolled over.
function D.Roll(d, key)
  if key == nil or d.key == key then return false end
  d.key, d.gold, d.kills, d.a, d.p = key, 0, 0, 0, 0
  d.items, d.dropped, d.la, d.lp = {}, 0, 0, 0
  d.crafted, d.gathered, d.recipes, d.craft, d.gather = {}, {}, {}, nil, nil
  d.station, d.used, d.products, d.pending, d.early = {}, {}, {}, {}, {}
  d.types = {}
  d.skills, d.deaths = 0, 0
  d.since = nil                      -- a run doesn't outlast its day
  D.Upgrade(d)                       -- zeroed craft and gather totals
  return true
end

-- ---------------------------------------------------------------------------
-- A run (owner, 2026-10-04: "some want to reset it every combat run"): the Loot Tracker's Reset counts from
-- now without losing the day. `since` is a copy of the counts at that moment; the tracker shows the day minus
-- it, so the Today window keeps the whole day and "Show all of today" undoes it.
-- ---------------------------------------------------------------------------
D.RUN_KEEP = { v = true, key = true, last = true, la = true, lp = true, since = true, products = true,
               types = true }

local function minus(cur, base)
  if type(cur) == "number" then
    local n = cur - (type(base) == "number" and base or 0)
    if n < 0 then n = 0 end
    return n
  end
  if type(cur) ~= "table" then return cur end
  local out = {}
  for k, v in pairs(cur) do
    local n = minus(v, type(base) == "table" and base[k] or nil)
    -- a name with nothing since the reset isn't listed (nor a recipe not crafted since)
    if n ~= 0 and not (type(n) == "table" and next(n) == nil) then out[k] = n end
  end
  return out
end

-- Starts a run on day `d` now; `at` labels it ("HH:MM").
function D.StartRun(d, at)
  local snap = {}
  for k, v in pairs(d) do
    if not D.RUN_KEEP[k] then snap[k] = T.Copy(v) end
  end
  snap.at, snap.played = at, 0
  d.since = snap
end

-- Starts a run on today's counts now (the Loot Tracker's Reset), or ends it (Show all of today).
function D.ResetRun()
  if not D.day then return false end
  D.FileRun(D.day)                     -- the run that ends here goes into the history
  D.StartRun(D.day, T.ClockText())
  D.itemsVersion = D.itemsVersion + 1  -- the Loot Tracker redraws
  D.Save()
  return true
end

function D.EndRun()
  if not (D.day and D.day.since) then return false end
  D.FileRun(D.day)
  D.day.since = nil
  D.itemsVersion = D.itemsVersion + 1
  D.Save()
  return true
end

-- Seconds played since the Loot Tracker's reset, or nil for the whole day.
function D.RunPlayed()
  local s = D.day and D.day.since
  if type(s) ~= "table" then return nil end
  return s.played or 0
end

-- "47m", "1h 12m" (whole minutes).
function D.Duration(seconds)
  local m = math.floor((seconds or 0) / 60)
  if m < 1 then return "<1m" end
  if m < 60 then return m .. "m" end
  return math.floor(m / 60) .. "h " .. (m % 60) .. "m"
end

-- `n` an hour over `seconds` of play, or nil under D.RATE_AFTER (a first drop would read as thousands an hour).
D.RATE_AFTER = 60
function D.PerHour(n, seconds)
  if type(n) ~= "number" or type(seconds) ~= "number" or seconds < D.RATE_AFTER then return nil end
  return n * 3600 / seconds
end

-- "14:32" when the Loot Tracker counts from a reset, "" when it was reset with no clock, nil for the whole day.
function D.RunStart()
  local s = D.day and D.day.since
  if type(s) ~= "table" then return nil end
  return type(s.at) == "string" and s.at or ""
end

-- ---------------------------------------------------------------------------
-- Run history (owner, 2026-10-07): a run ending (Reset again, Show all of today, midnight) is filed with its
-- numbers, the last D.RUNS_KEEP per character, newest first, for comparing farming spots. Saved var
-- "loot_runs" = { v = 1, list = { { at = "HH:MM", date = "YYYY-MM-DD", scene, played = s, gold, kills, items,
-- kinds, nodes, value = estimated gold or nil, spot = { scene, raw, x, y, z } or nil (where it was played most),
-- byKind = { [itemType] = n } or nil (API 52: the looted items by kind) } } }.
-- A run under D.RUN_MIN s of play isn't kept.
-- ---------------------------------------------------------------------------
D.RUNS_KEEP, D.RUN_MIN = 10, 60
D.runsVersion = 0
local runs, runsFor = nil, nil

local function isRun(r)
  return type(r) == "table" and isCount(r.played) and isCount(r.gold) and isCount(r.kills)
end
D.IsRun = isRun

-- This character's filed runs, newest first (read once per character).
function D.Runs()
  local who = T.PlayerName()
  if runs and runsFor == who then return runs end
  runs, runsFor = {}, who
  local saved = T.ReadSaved("loot_runs")
  if type(saved) == "table" and saved.v == 1 and type(saved.list) == "table" then
    for _, r in ipairs(saved.list) do
      if isRun(r) and #runs < D.RUNS_KEEP then runs[#runs + 1] = r end
    end
  end
  return runs
end

-- The scene a run spent most of its play in, or "".
local function mainScene(s)
  local best, most = "", -1
  for name, secs in pairs(type(s.scenes) == "table" and s.scenes or {}) do
    if type(name) == "string" and type(secs) == "number" and secs > most then best, most = name, secs end
  end
  return best
end

-- Files the run on day `d` (when it has lasted D.RUN_MIN s of play). Its estimated value comes from the Loot
-- Tracker's prices, when they're on (Toolbox.DailyDetail.RunValue).
function D.FileRun(d)
  local s = d and d.since
  if type(s) ~= "table" or not isCount(s.played) or s.played < D.RUN_MIN then return false end
  local run = D.RunOf(d)
  local items, kinds = 0, 0
  for _, n in pairs(run.items or {}) do
    items, kinds = items + n, kinds + 1
  end
  local value = nil
  local DD = T.DailyDetail
  if DD and DD.RunValue then value = DD.RunValue(run) end
  local date = tostring(d.key or ""):match("(%d+%-%d+%-%d+)") or ""
  local entry = { at = type(s.at) == "string" and s.at or "", date = date,
                  scene = mainScene(s), played = math.floor(s.played), gold = run.gold or 0, kills = run.kills or 0,
                  items = items, kinds = kinds, nodes = (run.gather and run.gather.nodes) or 0, value = value }
  entry.spot = D.MainSpot(s, entry.scene)
  local DDv = DD and DD.Counts and DD.Counts(run, "looted", DD.GetInclude and DD.GetInclude()) or run.items
  local byKind = nil
  for _, k in ipairs(D.ByKind(DDv, d.types)) do
    byKind = byKind or {}
    byKind[k.kind] = k.n
  end
  entry.byKind = byKind
  local list = D.Runs()
  table.insert(list, 1, entry)
  while #list > D.RUNS_KEEP do list[#list] = nil end
  T.Save("loot_runs", { v = 1, list = list })
  D.runsVersion = D.runsVersion + 1
  if DD and DD.SaveHistory then pcall(DD.SaveHistory) end   -- the longer history in a data file (API 51)
  return true
end

-- A new day: the run in progress is filed first (D.Roll drops it).
function D.RollDay(key)
  if D.day and D.day.since and key ~= nil and D.day.key ~= key then D.FileRun(D.day) end
  return D.Roll(D.day, key)
end

-- The day as the Loot Tracker shows it: since the run started, or the whole day.
function D.RunOf(d)
  if type(d) ~= "table" or type(d.since) ~= "table" then return d end
  local out = {}
  for k, v in pairs(d) do
    if k ~= "since" then
      if D.RUN_KEEP[k] then out[k] = v else out[k] = minus(v, d.since[k]) end
    end
  end
  for k, v in pairs(d) do              -- counts read as plain numbers stay numbers (0, not absent)
    if type(v) == "number" and out[k] == nil then out[k] = 0 end
  end
  D.Upgrade(out)                       -- every table the views read, even when empty
  return out
end

-- XP totals: only increases count. A lower reading is a bad read (a 0 while a scene loads)
-- until Toolbox.XP.ConfirmDrop believes it (it held for a few seconds: XP lost, e.g. on death);
-- then counting carries on from it. Before 2026-09-28 a real loss stopped the count until the
-- total climbed back.
local pending = {}     -- per track: since when a lower total has held (not saved)

local function observeTrack(d, key, v, now)
  local last = d.last[key]
  if last == nil or v > last then
    if last ~= nil then d[key] = d[key] + (v - last) end
    d.last[key], pending[key] = v, nil
    return true
  end
  if v == last then
    pending[key] = nil
    return false
  end
  if T.XP.ConfirmDrop(pending, key, v, now) then
    d["l" .. key] = (d["l" .. key] or 0) + (last - v)   -- a loss (shown only with the net option)
    d.last[key] = v                  -- count on from here, nothing subtracted
    return true
  end
  return false
end

-- Today's XP on a track as shown: gains, or with the net option (Toolbox.Window.GetNet) gains
-- minus losses (d.la / d.lp), which can be negative.
function D.XPToday(d, key)
  local gained = d[key] or 0
  if T.Window.GetNet() then return gained - (d["l" .. key] or 0) end
  return gained
end

function D.ObserveXP(d, adv, prod, now)
  now = now or T.Now()
  local a = observeTrack(d, "a", adv, now)
  local p = observeTrack(d, "p", prod, now)
  return a or p
end

-- Gold: every increase counts (the API has no "picked up" event, so vendor sales,
-- trades and mail count too). Spending lowers the baseline without counting. A read
-- of exactly 0 from a positive balance is ignored as a bad read.
function D.ObserveGold(d, gold)
  local last = d.last.gold
  if last == nil then
    d.last.gold = gold
    return true
  end
  if gold == last or (gold == 0 and last > 0) then return false end
  if gold > last then d.gold = d.gold + (gold - last) end
  d.last.gold = gold
  return true
end

-- Sets the baselines to the current readings, so changes while the add-on wasn't
-- running (gold from a player vendor while logged out) don't count.
function D.Rebase(d, adv, prod, gold)
  d.last.a, d.last.p = adv, prod
  pending = {}
  d.last.gold = (type(gold) == "number" and gold >= 0) and gold or nil
end

-- A kill is a combat "death" line dealt by you or your pet (and not about you or it).
function D.IsKill(e)
  return type(e) == "table" and e.kind == "death"
    and (e.fromYou == true or e.fromYourPet == true)
    and e.toYou ~= true and e.toYourPet ~= true
end

-- ---------------------------------------------------------------------------
-- Live state
-- ---------------------------------------------------------------------------

D.day = nil
D.unsaved = false
D.source = nil      -- "local" | "utc" | nil (from Toolbox.Today)
D.label = nil       -- date shown in the window

local function today()
  local key, label, source = T.Today()
  D.source, D.label = source, label
  return key
end

function D.ReadDay()
  D.dayFor = T.PlayerName()     -- whose day D.day is
  local saved = T.ReadSaved("daily")
  local key = today()
  if D.IsValid(saved) then
    D.day = D.Upgrade(saved)
    if type(D.day.since) ~= "table" then D.day.since = nil end
    if D.day.since and not isCount(D.day.since.played) then D.day.since.played = 0 end
    D.Reclassify(D.day)
  else
    D.day = D.New(key or "none")
  end
  if D.RollDay(key) then D.unsaved = true end
end

function D.Save()
  if not D.day then return end
  T.Save("daily", D.day)
  D.unsaved = false
  T.unflushed = true          -- written to disk with the session's periodic flush
end

-- Called with fresh totals by Toolbox.Sample (every tick and on XP gain).
function D.ObserveTotals(adv, prod)
  if not D.day then return end
  if D.ObserveXP(D.day, adv, prod) then D.unsaved = true end
end

-- A run's play time: the time between ticks while a character is in the world. A longer gap than D.PLAY_GAP
-- (a reload, a loading screen, the game closed) isn't counted. Saved every D.PLAY_SAVE s of play, not every
-- tick (the day is a big table to copy).
D.PLAY_GAP, D.PLAY_SAVE = 10, 30
local lastPlayAt = nil

D.SCENES_MAX = 20                    -- scenes a run keeps play time for (its place: the one played most)

-- Where a run was played (owner, 2026-10-08): play time per D.SPOT_CELL square of ground, keyed by the scene's
-- internal name and the square, with the time-weighted sum of the positions in it. A run's spot is the middle of
-- its most-played square (in its most-played scene). At most D.SPOTS_MAX squares: past that a new square takes
-- the place of the least-played one and starts from its time (the busiest squares stay; a route can't push out
-- the farming spot). since.spots = { ["<raw scene>|cx|cz"] = { s = scene name, r = raw scene, t = seconds,
-- w = seconds here, x, y, z = position x seconds } }.
D.SPOT_CELL, D.SPOTS_MAX = 40, 40

local function playerPos()
  local x, y, z = ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ
  if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
  if x ~= x or y ~= y or z ~= z or math.abs(x) > 100000 or math.abs(y) > 100000 or math.abs(z) > 100000 then
    return nil
  end
  return x, y, z
end

local function countSpot(s, scene, dt)
  local okRaw, raw = pcall(T.SceneRaw)
  local x, y, z = playerPos()
  if not (okRaw and type(raw) == "string" and raw ~= "" and x) then return end
  if type(s.spots) ~= "table" then s.spots = {} end
  local key = raw .. "|" .. math.floor(x / D.SPOT_CELL) .. "|" .. math.floor(z / D.SPOT_CELL)
  local cell = s.spots[key]
  if type(cell) == "table" and not (type(cell.t) == "number" and type(cell.w) == "number"
      and type(cell.x) == "number" and type(cell.y) == "number" and type(cell.z) == "number") then
    s.spots[key], cell = nil, nil      -- (a damaged save)
  end
  if cell == nil then
    local n, leastKey, least = 0, nil, nil
    for k, c in pairs(s.spots) do
      n = n + 1
      local ct = type(c) == "table" and type(c.t) == "number" and c.t or 0
      if least == nil or ct < least then leastKey, least = k, ct end
    end
    local start = 0
    if n >= D.SPOTS_MAX then
      s.spots[leastKey] = nil
      start = least
    end
    cell = { s = scene, r = raw, t = start, w = 0, x = 0, y = 0, z = 0 }
    s.spots[key] = cell
  end
  cell.t, cell.w = cell.t + dt, cell.w + dt
  cell.x, cell.y, cell.z = cell.x + x * dt, cell.y + y * dt, cell.z + z * dt
end

-- The run's spot: { scene, raw, x, y, z } in scene `main` (else anywhere), or nil.
local function mainSpot(s, main)
  local best, bestIn = nil, nil
  for _, c in pairs(type(s.spots) == "table" and s.spots or {}) do
    if type(c) == "table" and type(c.t) == "number" and type(c.w) == "number" and c.w > 0
        and type(c.x) == "number" and type(c.y) == "number" and type(c.z) == "number"
        and type(c.r) == "string" and c.r ~= "" then
      if not best or c.t > best.t then best = c end
      if c.s == main and (not bestIn or c.t > bestIn.t) then bestIn = c end
    end
  end
  local c = bestIn or best
  if not c then return nil end
  local function round(v) return math.floor(v / c.w * 100 + 0.5) / 100 end
  return { scene = type(c.s) == "string" and c.s or "", raw = c.r, x = round(c.x), y = round(c.y),
           z = round(c.z) }
end
D.MainSpot = mainSpot

local function countPlay(hasCharacter)
  local s = D.day.since
  local now = T.Now()
  if type(s) == "table" and hasCharacter and lastPlayAt then
    local dt = now - lastPlayAt
    if dt > 0 and dt <= D.PLAY_GAP then
      local before = math.floor((s.played or 0) / D.PLAY_SAVE)
      s.played = (s.played or 0) + dt
      if math.floor(s.played / D.PLAY_SAVE) ~= before then D.unsaved = true end
      local okScene, scene = pcall(T.SceneName)
      if okScene and type(scene) == "string" and scene ~= "" then
        if type(s.scenes) ~= "table" then s.scenes = {} end
        local n = 0
        for _ in pairs(s.scenes) do n = n + 1 end
        if s.scenes[scene] or n < D.SCENES_MAX then s.scenes[scene] = (s.scenes[scene] or 0) + dt end
        countSpot(s, scene, dt)
      end
    end
  end
  if hasCharacter then lastPlayAt = now else lastPlayAt = nil end
end

-- Once a tick, from Toolbox.Tick: day rollover, gold, a run's play time, and storing changes.
function D.Tick(hasCharacter)
  if not D.day then return end
  if D.RollDay(today()) then D.unsaved = true end
  countPlay(hasCharacter)
  if hasCharacter then
    local gold = ShroudPlayerGold
    if type(gold) == "number" and gold >= 0 and D.ObserveGold(D.day, gold) then D.unsaved = true end
  end
  -- A changed day is stored with the next flush (T.Tick: D.SaveIfChanged), not each tick: each store copied and
  -- checked the whole day, about 23 ms in game, every 2 s while crafting (the owner's timed /toolbox perf,
  -- 2026-10-14: 20 of the tick's 21 slow runs).
  if D.unsaved then T.unflushed = true end
end

-- Stores the day if it changed since it was last stored (before a flush).
function D.SaveIfChanged()
  if D.unsaved then D.Save() end
end

-- A new login or character (not a reload), with that character's current totals:
-- load its day and start counting from now.
function D.OnLogin(adv, prod)
  -- Already this character's (loaded at its scene, before its totals came): keep what it counted since.
  if D.day and D.dayFor == T.PlayerName() then
    if D.RollDay(today()) then D.unsaved = true end
  else
    D.ReadDay()
  end
  D.skillHigh = nil                    -- another character's skills, or read again: start from its save
  D.Rebase(D.day, adv, prod, ShroudPlayerGold)
  D.unsaved = true
end

-- Bumped whenever today's items change, so Loot Tracker redraws its list only then.
D.itemsVersion = 0

-- A crafting window is open (ShroudOnCraftingStateChanged; read at start where the client has it).
D.stationOpen = false

local function changed()
  D.unsaved = true
  D.itemsVersion = D.itemsVersion + 1
end

-- ---------------------------------------------------------------------------
-- Skill levels gained and deaths (shown in the Today window and XP Detailed)
-- ---------------------------------------------------------------------------
-- A skill level counts when a skill's trainedLevel (the level your experience bought; a scene's skill cap
-- doesn't change it) rises above the highest seen for it on this character (saved var "skill_levels":
-- { v = 1, high = { [skill key] = level } }). So unlearning and relearning doesn't count twice. A skill
-- seen for the first time only sets its starting point (the sheet may load in parts at login), and so does
-- the very first reading. Both the day (D.day.skills) and the XP session (T.session.skills) count them.

D.skillHigh = nil          -- skill key -> highest trainedLevel seen; nil until read

-- Pure: adds the rises in `skills` (entries { key, level }) over `high` to it, and returns how many
-- levels were gained. Unknown keys set their starting point only.
function D.SkillGains(high, skills)
  local gained = 0
  for _, sk in ipairs(skills) do
    local was = high[sk.key]
    if was == nil then
      high[sk.key] = sk.level
    elseif sk.level > was then
      gained = gained + (sk.level - was)
      high[sk.key] = sk.level
    end
  end
  return gained
end

-- ShroudGetSkills as { key, level } (game objects read by field).
local function readSkills()
  local ok, list = pcall(ShroudGetSkills)
  if not ok or list == nil then return nil end
  local out = {}
  for _, sk in ipairs(T.List(list)) do
    local key = T.Field(sk, "key")
    if type(key) ~= "string" or key == "" then key = tostring(T.Field(sk, "id")) end
    local level = T.Field(sk, "trainedLevel")
    if type(level) == "number" and level >= 0 and key ~= "nil" then out[#out + 1] = { key = key, level = level } end
  end
  return out
end

-- Reads the skills and counts levels gained. At start and on ShroudOnSkillsChanged(levelsChanged).
function D.OnSkills(levelsChanged)
  if levelsChanged == false then return end          -- experience only
  local skills = readSkills()
  if not skills or #skills == 0 then return end
  local first = D.skillHigh == nil
  if first then
    local saved = T.ReadSaved("skill_levels")
    D.skillHigh = {}
    if type(saved) == "table" and saved.v == 1 and type(saved.high) == "table" then
      for k, v in pairs(saved.high) do
        if type(k) == "string" and isCount(v) then D.skillHigh[k] = v end
      end
    end
  end
  local gained = D.SkillGains(D.skillHigh, skills)
  if gained > 0 then
    if D.day then
      D.day.skills = D.day.skills + gained
      changed()
    end
    if T.session then
      T.session.skills = (T.session.skills or 0) + gained
      T.SaveSession(false)             -- rare: stored now (else at the next flush)
    end
  end
  if gained > 0 or first then T.Save("skill_levels", { v = 1, high = D.skillHigh }) end
end

-- ShroudOnDeathChanged: one more death today and this session.
function D.OnDeath(isDead)
  if isDead ~= true then return end
  if D.day then
    D.day.deaths = D.day.deaths + 1
    changed()
  end
  if T.session then
    T.session.deaths = (T.session.deaths or 0) + 1
    T.SaveSession(false)             -- rare: stored now (else at the next flush)
  end
end

-- The latest item events as the game sent them, for /toolbox loot log (owner, 2026-10-08: 2 sharks counted as 4).
-- Memory only, at most D.ITEM_LOG_MAX, newest last: { at = "HH:MM (game seconds)", text, station }.
D.ITEM_LOG_MAX = 20
D.itemLog = {}

function D.NoteItems(items, dropped)
  local parts = {}
  for _, item in ipairs(T.List(items)) do
    local name, qty, kind = T.Field(item, "name"), T.Field(item, "quantity"), T.Field(item, "itemType")
    if type(name) == "string" then                   -- the kind as sent (API 52; "no kind" before)
      parts[#parts + 1] = name .. " x" .. tostring(qty) .. " [" .. (type(kind) == "string" and kind or "no kind") .. "]"
    end
  end
  if type(dropped) == "number" and dropped > 0 then parts[#parts + 1] = "(" .. dropped .. " more kinds)" end
  if #parts == 0 then parts[1] = "(empty)" end
  local log = D.itemLog
  local clock = T.ClockText()
  log[#log + 1] = { at = (clock ~= "" and (clock .. " ") or "") .. string.format("(%.1f s)", T.Now()),
    text = table.concat(parts, ", "), station = D.stationOpen == true }
  while #log > D.ITEM_LOG_MAX do table.remove(log, 1) end
end

function D.ItemLogLines()
  local lines = {}
  for _, e in ipairs(D.itemLog) do
    lines[#lines + 1] = e.at .. ": " .. e.text .. (e.station and " (a crafting window open)" or "")
  end
  return lines
end

-- ShroudOnItemsGained's list as plain rows { name, quantity, isQuest, itemType } (review 85: the list and its rows may
-- be game objects, read through T.List / T.Field once here for the log, the prices and the day's model).
D.ITEM_FIELDS = { "name", "quantity", "isQuest", "itemType", "itemClass", "isTool" }
function D.ReadItems(items)
  local rows = {}
  for _, it in ipairs(T.List(items)) do
    local row = {}
    for _, f in ipairs(D.ITEM_FIELDS) do row[f] = T.Field(it, f) end
    rows[#rows + 1] = row
  end
  return rows
end

function D.OnItems(items, dropped)
  local rows = D.ReadItems(items)
  pcall(D.NoteItems, rows, dropped)
  if T.Prices then pcall(T.Prices.NoteItems, rows) end
  if T.Farm then pcall(T.Farm.OnItems, rows) end
  if D.day and D.AddItems(D.day, rows, dropped, D.stationOpen) then changed() end
end

function D.OnCraftResults(results, dropped)
  if D.day and D.AddCraftResults(D.day, results, ShroudGetRecipe, dropped) then changed() end
end

function D.OnGatherResults(results, dropped)
  if D.day and D.AddGatherResults(D.day, results, dropped) then changed() end
end

function D.OnCraftingState(state)
  D.stationOpen = T.Field(state, "open") == true
  local station = T.Field(state, "station")
  D.stationName = (D.stationOpen and type(station) == "string") and station or nil
end

-- At start: whether a crafting window is already open (a /lua reload at a station).
function D.ReadCraftingState()
  local ok, state = pcall(ShroudGetCraftingState)
  if ok then D.OnCraftingState(state) end
end

function D.OnCombat(events)
  if not D.day or type(events) ~= "table" then return end
  for _, e in ipairs(events) do
    if D.IsKill(e) then
      D.day.kills = D.day.kills + 1
      D.unsaved = true
    end
  end
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------

local win = nil
local el = {}
local prefs = { open = false, hover = true, hud = false }
local strip = nil                     -- the HUD strip form (Toolbox.Hud.TextStrip; see compact.lua)
D.HOME = { 40, 200 }

-- Hover pop-up of the Loot Tracker window (Toolbox.DailyDetail).
local hover = T.Hover.New{
  name = "daily",
  enabled = function() return prefs.hover end,
  trigger = function() return D.IsShown() end,
  popup = {
    IsShown = function() return T.DailyDetail.IsShown() end,
    IsPopup = function() return T.DailyDetail.IsPopup() end,
    ShowPopup = function() return T.DailyDetail.ShowPopup() end,
    HidePopup = function() return T.DailyDetail.HidePopup() end,
  },
}

local LINES = {
  { id = "gold", label = "Gold picked up",
    tooltip = "Every increase in your gold today: loot, but also vendor sales, trades and mail" },
  { id = "kills", label = "Kills", tooltip = "Kills by you or your pet today, from combat chat" },
  { id = "adv", label = "Adventurer XP" },
  { id = "prod", label = "Producer XP" },
  { id = "skills", label = "Skill levels", tooltip = "Skill levels gained today (trained levels, not scene caps)" },
  { id = "deaths", label = "Deaths", tooltip = "Times you died today" },
}
local TEXT_IDS = { "date" }
for _, line in ipairs(LINES) do
  TEXT_IDS[#TEXT_IDS + 1] = line.id .. "_label"
  TEXT_IDS[#TEXT_IDS + 1] = line.id
end

local function row(spec)
  local W = T.Window
  return UI.Row{ style = { alignItems = "center" }, tooltip = spec.tooltip or spec.label, children = {
    UI.Label{ id = spec.id .. "_label", text = spec.label, class = "text", style = W.TextStyle{ flexGrow = 1 } },
    UI.Label{ id = spec.id, text = "0", class = "text", style = W.TextStyle{ textAlign = "right" } },
  } }
end

local makeWindow = nil           -- (below)
-- The Today window, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function build()
  local ok, err = pcall(T.BuildOrDrop, makeWindow)
  if not ok then
    win = nil
    error(err, 0)
  end
end
makeWindow = function()
  local rows = { UI.Label{ id = "date", text = "", class = "title", style = T.Window.TextStyle() } }
  for _, spec in ipairs(LINES) do rows[#rows + 1] = row(spec) end
  win = UI.Window{
    id = WINDOW_ID, title = "Today",
    compact = prefs.compact == true,  -- API 19: the title bar only on hover, over the content (no fields in it)
    width = 200, height = 170, minWidth = 150, minHeight = 50,
    x = prefs.x or T.Window.DEFAULT_X, y = prefs.y or T.Window.DEFAULT_Y,   -- never nil in a spec
    escCloses = prefs.compact ~= true,  -- a compact window's close button only shows on hover
    onClose = function()
      prefs.open = false
      D.SavePrefs()
      hover:Clear("t:")
      T.Config.Sync()
    end,
    onHover = function(_, over) hover:Report("t:window", over) end,
    style = { paddingTop = 4, paddingBottom = 4 },
    children = {
      UI.Scroll{ id = "body", style = { flexGrow = 1 },
        onHover = function(_, over) hover:Report("t:body", over) end, children = {
        UI.Column{ style = { paddingLeft = GUTTER, paddingRight = GUTTER }, children = rows },
      } },
    },
  }
  el = {}
  for _, id in ipairs(TEXT_IDS) do el[id] = win:Find(id) end
end

function D.SavePrefs()
  T.Save("daily_window", prefs)
end

function D.IsShown()
  if prefs.hud then return prefs.open == true and strip ~= nil end
  return win ~= nil and win:IsShown()
end

-- The labels of the form in use (window or HUD strip).
local function active()
  if prefs.hud then return strip and strip.el or {} end
  return el
end

-- Builds the window (after Toolbox.Window.Init, whose text settings it uses).
-- The data is loaded earlier, by D.ReadDay from ShroudOnStart.
function D.InitWindow()
  if win then pcall(function() win:Destroy() end) end   -- started again for another character
  win = nil
  local saved = T.ReadSaved("daily_window")
  prefs = { open = false, hover = true, hud = false }
  if type(saved) == "table" then
    prefs.open = saved.open == true
    prefs.hover = saved.hover ~= false
    prefs.hud = saved.hud == true
    prefs.compact = saved.compact == true
    if type(saved.x) == "number" and type(saved.y) == "number" then prefs.x, prefs.y = saved.x, saved.y end
    if type(saved.hx) == "number" and type(saved.hy) == "number" then prefs.hx, prefs.hy = saved.hx, saved.hy end
    if type(saved.shade) == "number" then prefs.shade = saved.shade end   -- the strip checks it (T.ShadeOf)
  end
  strip = T.Hud.TextStrip{ key = "daily", FRAME_ID = "toolbox_daily_hud", HOME = D.HOME, titleId = "date",
    lines = LINES, hover = hover, prefs = prefs, save = D.SavePrefs,
    isShown = function() return prefs.hud and prefs.open == true end }
  T.Hud.Register("daily", strip)       -- built by Toolbox.Hud.Init, after this
  build()
  if prefs.open and not prefs.hud and not win:Show() then
    T.Print("Daily stats window could not reopen yet; use /toolbox daily.")
  end
  D.Refresh()
end

function D.SetOpen(open)
  if not win then build() end
  local ok = true
  if not open then
    win:Hide()
    prefs.open = false
    hover:Clear("t:")
  elseif prefs.hud then
    prefs.open = true
  elseif win:IsShown() or win:Show() then
    prefs.open = true
  else
    T.Print("The daily stats window can't reopen right now; try again in a few seconds.")
    ok = false
  end
  D.SavePrefs()
  T.Hud.Refresh()
  D.Refresh()
  T.Config.Sync()
  return ok
end

function D.Toggle()
  return D.SetOpen(not D.IsShown())
end

-- Shows today's stats as a HUD strip (true) or a window (false); open or closed stays as it was.
-- Returns false when the window can't reopen yet.
function D.SetHud(on)
  on = on == true
  if on == prefs.hud then return true end
  local open = D.IsShown()
  hover:Clear("t:")
  prefs.hud = on
  local ok = true
  if on then
    if win then win:Hide() end
    prefs.open = open
  elseif open then
    if not win then build() end
    ok = win:IsShown() or win:Show()
    if not ok then T.Print("The daily stats window can't reopen right now; try again in a few seconds.") end
    prefs.open = ok
  end
  D.SavePrefs()
  T.Hud.Build(true)                   -- the HUD strip exists only in the HUD form (HUD frames per add-on are limited)
  T.Hud.Refresh()
  D.Refresh()
  T.Config.Sync()
  return ok
end

function D.GetHud()
  return prefs.hud
end

-- The HUD strip's background shade (0..T.SHADE_MAX %; owner, 2026-10-15).
function D.GetShade() return T.ShadeOf(prefs.shade) end
function D.SetShade(n)
  if not strip then return false end
  local ok = strip.SetShade(n)
  if ok then T.Config.Sync() end
  return ok
end

-- The window form as a compact window (API 19: its title bar shows only on hover, laid over the content)
-- or a normal one. A window's fields are fixed when it's made, so it is rebuilt; open stays open.
function D.SetCompact(on)
  on = on == true
  if on == (prefs.compact == true) then return true end
  local open = not prefs.hud and win ~= nil and win:IsShown()
  hover:Clear("t:")
  if win then pcall(function() win:Destroy() end) end
  win = nil
  prefs.compact = on
  build()
  local ok = true
  if open then
    ok = win:Show() ~= false
    if not ok then T.Print("The daily stats window can't reopen right now; try again in a few seconds.") end
    prefs.open = ok
  end
  D.SavePrefs()
  D.ApplyText()
  D.Refresh()
  T.Config.Sync()
  return ok
end

function D.GetCompact() return prefs.compact == true end

-- The strip's position (for /toolbox daily move); nil while it isn't laid out.
function D.GetPosition()
  if not strip then return nil end
  return strip.GetPosition()          -- both numbers ("strip and ..." would keep only x)
end
function D.MoveTo(x, y) return strip ~= nil and strip.MoveTo(x, y) end

function D.ApplyText()
  if strip then strip.ApplyText() end
  if not win then return end
  local style = T.Window.LineStyle()
  for _, id in ipairs(TEXT_IDS) do el[id]:SetStyle(style) end
end

function D.SampleLabel()
  return D.IsShown() and active().date or nil
end

function D.Track()
  if T.Window.TrackPosition(win, prefs) then D.SavePrefs() end
end

-- Hover reports from the Loot Tracker window (key without prefix).
function D.PopupHover(key, over)
  hover:Report("p:" .. key, over)
end

function D.PopupClosed()
  hover:Clear("p:")
end

function D.SetHover(on)
  prefs.hover = on == true
  D.SavePrefs()
  if not prefs.hover then hover:Cancel() end
  T.Config.Sync()
end

function D.GetHover()
  return prefs.hover
end

-- "Today 2026-09-27", and a tooltip saying which clock resets it.
function D.DateText()
  if D.source == "local" then return "Today " .. D.label, "Resets at local midnight" end
  if D.source == "utc" then return "Today " .. D.label, "Local clock unavailable: resets at midnight UTC" end
  return "Today (no clock)", "No usable clock: these counts will not reset by themselves"
end

function D.Refresh()
  local e = active()
  if not D.IsShown() or not D.day or not e.date then return end
  local date, tip = D.DateText()
  T.SetText(e.date, date)
  T.SetTooltip(e.date, tip)
  T.SetText(e.gold, T.FormatNumber(D.day.gold))
  T.SetText(e.kills, T.FormatNumber(D.day.kills))
  T.SetText(e.adv, T.FormatNumber(D.XPToday(D.day, "a")))
  T.SetText(e.prod, T.FormatNumber(D.XPToday(D.day, "p")))
  T.SetText(e.skills, T.FormatNumber(D.day.skills))
  T.SetText(e.deaths, T.FormatNumber(D.day.deaths))
end

-- ---------------------------------------------------------------------------
-- /toolbox recipe <name>: a probe for the crafting planner (owner, 2026-10-05). Prints a known recipe as
-- ShroudGetRecipe gives it, every field included (an undocumented one, such as a list of choices for an ingredient,
-- would show here), then expands it "from scratch" through the recipes you know: an ingredient some known recipe makes
-- (by its `results` name) is broken down into that recipe's ingredients, the rest are raw. Read-only. Which recipes
-- make an ingredient comes from the game (API 55, D.MakersOf). (Until 1.10.0 the whole recipe book was read a recipe a
-- step for it, about a minute and a half of stutter; owner, 2026-10-29: gone with API 55's lookup.)
-- ---------------------------------------------------------------------------

-- The known recipes, read once a session (the planner's search): { { id, name, lower, categoryKey } }. The game's list
-- is one call (4.5 ms for 1,764 in game); indexing it took 24 ms in one frame (owner's perf, 2026-10-15), so it's
-- indexed D.KNOWN_STEP recipes a D.KNOWN_PERIOD step from D.PrepareKnown (the planner opening), under a second; a
-- search before then finishes it at once (D.KnownRecipes(true)). Dropped when the recipes change (D.ForgetRecipes).
D.KNOWN_STEP, D.KNOWN_PERIOD = 150, 0.05
local KNOWN_TIMER = "toolbox_known_recipes"
local knownList = nil
local knownSrc, knownBuild = nil, nil  -- the game's list (once a session); the index being built
local knownWaiting = {}

-- /toolbox plan trace (owner, 2026-10-27: opening the planner after a login paused the game, then the QA client's
-- watchdog): while on, the planner's open says in chat how far it got (ms since the open began) and names each game
-- call over D.TRACE_SLOW. Chat lines go out as they're printed, so the last one before the watchdog's says where.
D.trace = false
D.TRACE_SLOW = 0.002
local traceAt = nil
local function traceClock()
  local clock = D.trace and T.PerfClock()
  if not clock then return nil end
  local ok, now = pcall(clock)
  return ok and type(now) == "number" and now or nil
end
function D.TraceStart() traceAt = traceClock() end
function D.TraceMark(what)
  local now = traceClock()
  if not now then return end
  traceAt = traceAt or now
  T.Print(string.format("[plan trace] %.1f ms: %s", (now - traceAt) * 1000, what))
end
function D.TraceT() return traceClock() end
function D.TraceCall(what, t0)
  local now = t0 and traceClock()
  if now and now - t0 >= D.TRACE_SLOW then D.TraceMark(string.format("%s took %.1f ms", what, (now - t0) * 1000)) end
end

-- The game's list of known recipes (one call a session).
function D.KnownSource()
  if knownSrc then return knownSrc end
  local t0, tt = T.PerfT(), D.TraceT()
  local ok, book = pcall(ShroudGetKnownRecipes)
  T.PerfAdd("known recipes:the game's list", t0)
  D.TraceCall("ShroudGetKnownRecipes", tt)
  knownSrc = ok and T.List(book) or {}
  return knownSrc
end

-- Indexes the next recipes (all that are left when `all`). The reference: a list of plain tables, so their fields
-- are read straight (5,000 pcalls through T.Field took most of 38 ms in game); anything else through T.Field.
local function knownSome(all)
  local b = knownBuild
  if not b then return end
  local t0, tt = T.PerfT(), D.TraceT()
  local stop = all and #b.src or math.min(#b.src, b.at + D.KNOWN_STEP - 1)
  for i = b.at, stop do
    local r = b.src[i]
    local name, id, cat = nil, nil, nil
    if type(r) == "table" then
      name, id, cat = r.name, r.id, r.categoryKey
    else
      name, id, cat = T.Field(r, "name"), T.Field(r, "id"), T.Field(r, "categoryKey")
    end
    if type(name) == "string" and type(id) == "number" then
      b.list[#b.list + 1] = { id = id, name = name, lower = name:lower(), categoryKey = cat }
    end
  end
  b.at = stop + 1
  T.PerfAdd("known recipes:indexing", t0)
  D.TraceCall("indexing the known recipes (" .. (all and "all at once" or "a step") .. ")", tt)
  if b.at > #b.src then
    T.RemovePeriodic(KNOWN_TIMER)
    knownList, knownBuild = b.list, nil
    local waiting = knownWaiting
    knownWaiting = {}
    for _, done in ipairs(waiting) do done() end
  end
end

-- Starts indexing the known recipes in the background; `done()` once they are (at once if they are).
function D.PrepareKnown(done)
  if knownList then
    if done then done() end
    return
  end
  if done then knownWaiting[#knownWaiting + 1] = done end
  if knownBuild then return end
  knownBuild = { src = D.KnownSource(), at = 1, list = {} }
  if #knownBuild.src == 0 then
    knownSome(true)
    return
  end
  T.RegisterPeriodic(KNOWN_TIMER, function() knownSome(false) end, D.KNOWN_PERIOD, true)
end

-- The index, or nil while it's being built; `now`: finish it first (a search can't wait).
function D.KnownRecipes(now)
  if not knownList and now then
    D.PrepareKnown()
    knownSome(true)
  end
  return knownList
end

-- API 50 (request 26): the game says which of your known recipes make an item, "a dictionary lookup, cheap enough
-- to call for every ingredient of a plan" (the reference). Each item's answer is kept for the session, dropped when the
-- recipes change (D.ForgetRecipes). Returns { { id, yield, name } }, or nil (no character: ask again later).
D.makers = {}
-- From API 55: on the QA client's first API 55 build the session's first call took 4,449 ms for 1,764 known recipes,
-- the game building its index on that call, and the watchdog stopped Toolbox (owner, 2026-10-27; `/toolbox plan
-- trace`; bug report 37). Fixed in a later API 55 build, the API version unchanged (owner, 2026-10-29: no pause).
function D.MakersOf(keyOrName)
  local cached = D.makers[keyOrName]
  if cached then return cached end
  local t0, tt = T.PerfT(), D.TraceT()
  local ok, list = pcall(ShroudGetRecipesMaking, keyOrName)
  T.PerfAdd("planner:makers (API 50)", t0)
  D.TraceCall("ShroudGetRecipesMaking " .. tostring(keyOrName), tt)
  if not ok or list == nil then return nil end
  local out = {}
  for _, m in ipairs(T.List(list)) do
    local id, q = T.Field(m, "id"), T.Field(m, "quantity")
    if type(id) == "number" then
      out[#out + 1] = { id = id, yield = type(q) == "number" and q or 0, name = tostring(T.Field(m, "name")) }
    end
  end
  D.makers[keyOrName] = out
  return out
end

-- The known recipes and the makers dropped (a recipe learned, another character).
function D.ForgetRecipes()
  knownList, knownSrc = nil, nil
  D.makers = {}
  if knownBuild then
    T.RemovePeriodic(KNOWN_TIMER)
    knownBuild = nil
  end
end
D.PROBE_DEPTH = 8
D.PROBE_LINES = 80
D.PROBE_MATCHES = 15
local INGREDIENT_FIELDS = { name = true, quantity = true, have = true, optional = true, tool = true,
                            -- API 37 (shown on their own lines below)
                            key = true, carried = true, stats = true, group = true, groupKey = true,
                            chosenKey = true, choosable = true, choices = true, choiceCount = true }
local RECIPE_FIELDS = { id = true, name = true, category = true, categoryKey = true, requiredLevel = true,
                        refine = true, ingredients = true, results = true, result = true,
                        station = true, stationKey = true, locations = true, favorite = true }   -- API 37
local RESULT_FIELDS = { name = true, quantity = true, key = true, carried = true, stats = true }
D.PROBE_CHOICES = 6                    -- a group slot's material choices shown (the game gives up to 30)

-- API 37 stats rows ({ key, value[, name] }) as "+0.6 Armor Damage Resistance, weight 2".
local function statsText(stats)
  local parts = {}
  for _, stat in ipairs(T.List(stats)) do
    local v = T.Field(stat, "value")
    local label = T.Field(stat, "name")
    if type(label) ~= "string" or label == "" then label = tostring(T.Field(stat, "key")) end
    parts[#parts + 1] = label .. " " .. (type(v) == "number" and string.format("%g", v) or tostring(v))
  end
  return table.concat(parts, ", ")
end

-- API 37 item fields: " carried N, key item:..., stats: ..." (each only when the game gave it).
local function itemText(t)
  local out = ""
  local carried, key, stats = T.Field(t, "carried"), T.Field(t, "key"), T.Field(t, "stats")
  if carried ~= nil then out = out .. " carried " .. tostring(carried) .. "," end
  if key ~= nil then out = out .. " key " .. tostring(key) .. "," end
  if stats ~= nil then out = out .. " stats: " .. (statsText(stats) ~= "" and statsText(stats) or "none") .. "," end
  return (out:gsub(",$", ""))
end

-- "k=v, k=v" for a table's fields outside `known` (sorted), or "" (a game object can't be walked: says so).
local function extraFields(t, known)
  if type(t) == "userdata" then return "(a game object: its other fields can't be listed)" end
  if type(t) ~= "table" then return "" end
  local keys = {}
  for k in pairs(t) do
    if not known[k] then keys[#keys + 1] = tostring(k) end
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    local v = t[k]
    if type(v) == "table" then
      local n = 0
      for _ in pairs(v) do n = n + 1 end
      parts[#parts + 1] = k .. "=<table of " .. n .. ">"
    else
      parts[#parts + 1] = k .. "=" .. tostring(v)
    end
  end
  return table.concat(parts, ", ")
end

local function number(v) if type(v) == "number" then return v end return nil end

function D.RecipeLines(text)
  local ok, book = pcall(ShroudGetKnownRecipes)
  local known = ok and T.List(book) or {}
  if #known == 0 then return { "No known recipes yet (the recipe book may still be loading)." } end
  text = T.Trim(text or "")
  if text == "" then
    return { #known .. " known recipes. /toolbox recipe <part of a name> shows one as the game reports it, and "
      .. "what it takes from raw materials." }
  end
  local want, exact, matches = text:lower(), nil, {}
  for _, r in ipairs(known) do
    local name = T.Field(r, "name")
    if type(name) == "string" and name:lower():find(want, 1, true) then
      matches[#matches + 1] = r
      if name:lower() == want then exact = r end
    end
  end
  if #matches == 0 then return { "No known recipe has '" .. text .. "' in its name." } end
  if not exact and #matches > 1 then
    local lines = { #matches .. " known recipes match '" .. text .. "'; type more of the name:" }
    for i = 1, math.min(#matches, D.PROBE_MATCHES) do
      local r = matches[i]
      lines[#lines + 1] = "  " .. tostring(T.Field(r, "name")) .. " (" .. tostring(T.Field(r, "category")) .. ")"
    end
    if #matches > D.PROBE_MATCHES then lines[#lines + 1] = "  ... and " .. (#matches - D.PROBE_MATCHES) .. " more" end
    return lines
  end
  local pick = exact or matches[1]
  local function makersOf(name)
    local list = D.MakersOf(name)
    return list and #list > 0 and list or nil
  end

  local lines = {}
  local function say(s)
    if #lines < D.PROBE_LINES then lines[#lines + 1] = s
    elseif #lines == D.PROBE_LINES then lines[#lines + 1] = "... (cut short: " .. D.PROBE_LINES .. " lines)" end
  end
  local id = number(T.Field(pick, "id"))
  local okPick, fresh = pcall(ShroudGetRecipe, id)   -- read now: its "have" counts are current
  local rec = okPick and fresh or nil
  if not rec then return { "The game gave nothing for '" .. tostring(T.Field(pick, "name")) .. "'." } end
  say("Recipe '" .. tostring(T.Field(rec, "name")) .. "' (id " .. tostring(id) .. ", "
    .. tostring(T.Field(rec, "category")) .. " / " .. tostring(T.Field(rec, "categoryKey")) .. ", level "
    .. tostring(T.Field(rec, "requiredLevel")) .. ", refine " .. tostring(T.Field(rec, "refine")) .. ")")
  local station = T.Field(rec, "station")
  if station ~= nil then                 -- API 37
    local places = {}
    for _, l in ipairs(T.List(T.Field(rec, "locations"))) do places[#places + 1] = tostring(l) end
    say("  Made at: " .. tostring(station) .. " (" .. tostring(T.Field(rec, "stationKey")) .. "), where: "
      .. (#places > 0 and table.concat(places, ", ") or "not given") .. (T.Field(rec, "favorite") == true
        and ", a favorite" or ""))
  end
  local extra = extraFields(rec, RECIPE_FIELDS)
  if extra ~= "" then say("  other fields: " .. extra) end
  local results = T.List(T.Field(rec, "results"))
  if #results == 0 then say("  Makes: no fixed yield (a rolled result)") end
  for _, res in ipairs(results) do
    local more = extraFields(res, RESULT_FIELDS)
    say("  Makes " .. tostring(T.Field(res, "quantity")) .. " x " .. tostring(T.Field(res, "name"))
      .. itemText(res) .. (more ~= "" and ("  {" .. more .. "}") or ""))
  end
  say("Ingredients, as the game gives them:")
  for _, ing in ipairs(T.List(T.Field(rec, "ingredients"))) do
    local flags = {}
    if T.Field(ing, "optional") == true then flags[#flags + 1] = "optional" end
    if T.Field(ing, "tool") == true then flags[#flags + 1] = "tool" end
    local more = extraFields(ing, INGREDIENT_FIELDS)
    if T.Field(ing, "group") == true then flags[#flags + 1] = "group" end
    say("  " .. tostring(T.Field(ing, "quantity")) .. " x " .. tostring(T.Field(ing, "name")) .. " (have "
      .. tostring(T.Field(ing, "have")) .. ")" .. (#flags > 0 and (" [" .. table.concat(flags, ", ") .. "]") or "")
      .. itemText(ing) .. (more ~= "" and ("  {" .. more .. "}") or ""))
    if T.Field(ing, "group") == true then  -- API 37: the slot's material choices
      local choices = T.List(T.Field(ing, "choices"))
      local chosen = T.Field(ing, "chosenKey")
      say("    " .. tostring(T.Field(ing, "groupKey")) .. ", " .. tostring(T.Field(ing, "choiceCount") or #choices)
        .. " choices" .. (T.Field(ing, "choosable") == true and " (picked in the crafting window)" or "")
        .. (chosen ~= nil and (", picked " .. tostring(chosen)) or ""))
      for i = 1, math.min(#choices, D.PROBE_CHOICES) do
        local c = choices[i]
        local have = T.Field(c, "have")
        say("    - " .. tostring(T.Field(c, "name")) .. (have ~= nil and (" (have " .. tostring(have) .. ")") or "")
          .. itemText(c))
      end
      if #choices > D.PROBE_CHOICES then say("    ... and " .. (#choices - D.PROBE_CHOICES) .. " more") end
    end
  end

  -- from scratch: through the first known recipe that makes each ingredient (API 55: the game names them)
  say("From scratch, through the recipes you know:")
  local raw = {}
  -- The item a slot stands for: its own name, or for a group slot (API 37: "Metal Sheet") the material picked for it
  -- in the crafting window, else the game's first choice (the ones you can craft with now come first). Returns the
  -- name and a note for the line ("" for a plain slot).
  local function slotItem(ing)
    local iname = T.Field(ing, "name")
    if T.Field(ing, "group") ~= true then return iname, "" end
    local choices = T.List(T.Field(ing, "choices"))
    local chosen = T.Field(ing, "chosenKey")
    for _, c in ipairs(choices) do
      if chosen ~= nil and T.Field(c, "key") == chosen and type(T.Field(c, "name")) == "string" then
        return T.Field(c, "name"), "  (for " .. tostring(iname) .. ": picked)"
      end
    end
    local first = choices[1] and T.Field(choices[1], "name")
    if type(first) ~= "string" then return iname, "" end
    return first, "  (for " .. tostring(iname) .. ": the first choice; pick one in the crafting window)"
  end
  local read = {}                       -- the makers' recipes, read as needed
  local function recipes(rid)
    if read[rid] == nil then
      local got, r = pcall(ShroudGetRecipe, rid)
      read[rid] = (got and r) or false
    end
    return read[rid] or nil
  end
  local function expand(name, qty, depth, seen, note)
    local pad = string.rep("  ", depth)
    local makers = makersOf(name)
    if not makers or depth >= D.PROBE_DEPTH or seen[name] then
      say(pad .. qty .. " x " .. name .. note .. (seen[name] and "  (made from itself: stops here)" or ""))
      raw[name] = (raw[name] or 0) + qty
      return
    end
    -- the recipe named like the item first ("Iron Ingot", not "Iron Ingot from Metal Scraps"): the usual way
    local m = makers[1]
    for _, mk in ipairs(makers) do
      if (mk.name or T.Field(recipes(mk.id), "name")) == name then m = mk end
    end
    local also = {}
    for _, mk in ipairs(makers) do
      if mk ~= m then also[#also + 1] = tostring(mk.name or T.Field(recipes(mk.id), "name")) end
    end
    local mrec = recipes(m.id)
    if m.yield <= 0 then
      say(pad .. qty .. " x " .. name .. "  <- " .. tostring(T.Field(mrec, "name")) .. " (no fixed yield: stops here)"
        .. note)
      raw[name] = (raw[name] or 0) + qty
      return
    end
    local crafts = math.floor((qty + m.yield - 1) / m.yield)
    say(pad .. qty .. " x " .. name .. "  <- " .. crafts .. " x " .. tostring(T.Field(mrec, "name")) .. " ("
      .. tostring(T.Field(mrec, "category")) .. ", makes " .. m.yield .. ")" .. note
      .. (#also > 0 and ("  [also made by: " .. table.concat(also, "; ") .. "]") or ""))
    seen[name] = true
    for _, ing in ipairs(T.List(T.Field(mrec, "ingredients"))) do
      local iname, inote = slotItem(ing)
      local iqty = number(T.Field(ing, "quantity")) or 0
      if type(iname) == "string" and T.Field(ing, "tool") ~= true and T.Field(ing, "optional") ~= true then
        expand(iname, iqty * crafts, depth + 1, seen, inote)
      end
    end
    seen[name] = nil
  end
  for _, ing in ipairs(T.List(T.Field(rec, "ingredients"))) do
    local iname, inote = slotItem(ing)
    local iqty = number(T.Field(ing, "quantity")) or 0
    if type(iname) == "string" and T.Field(ing, "tool") ~= true and T.Field(ing, "optional") ~= true then
      expand(iname, iqty, 1, {}, inote)
    end
  end
  local names = {}
  for n in pairs(raw) do names[#names + 1] = n end
  table.sort(names)
  say("Raw materials in all (tools and optional ones left out):")
  for _, n in ipairs(names) do say("  " .. raw[n] .. " x " .. n) end
  return lines
end

-- ---------------------------------------------------------------------------
-- The crafting planner (Toolbox.Planner, PL; owner, 2026-10-15, the 1.9.0 feature): pick a known recipe and a
-- number of crafts; each slot that takes a choice of material ("Metal Sheet", API 37) gets a dropdown, each choice
-- with how many you have, starting on the first you have enough of (the game's order puts the ones you can craft with
-- first); a line under it says what the picked one adds to the item. A slot you pick yourself keeps your pick
-- (`picks`, per recipe). (A "Use what I have" / "Stats I care about" mode with watched stats came and went the same
-- day: owner, 2026-10-15, the counts and the line under each slot show it all.) Reset clears the plan (the recipe,
-- crafts, ticks and this recipe's picks).
-- An ingredient you're short of and a known recipe makes gets an "I'll craft" tick (a tick, not a button: owner,
-- 2026-10-15, "Make it" read as if it would craft; always offered since 1.10.0, owner 2026-10-29: the From scratch
-- switch that offered it is gone, a saved `scratch` dropped at start): the shortfall is to be crafted, that recipe's
-- ingredients planned below it (`makes`, by the row's path; a recipe never inside itself;
-- several recipes making one item: the one named like it, or the one picked). The plan's views: Plan (the slots),
-- Shopping list (what to buy or gather) and Build order (the crafts by station, deepest first, ticked off as their
-- count reaches 0: the game's `have` counts what's on the crafting table, so a craft made counts at once). The
-- result line adds the picks' stats to the result's base stats (the reference: a slot that doesn't pass its
-- material's bonus on lists only its weight, which isn't added). Its window takes turns with Map overlays
-- (OV.DropWindow; the text budget), built when opened. The plan is worked out again on a change: inventory, a craft, a
-- learned recipe (at most every PL.REFRESH_GAP s while shown), with the plan's recipes read fresh (`have`).
-- Which recipes make an item: the game's answer (API 55, D.MakersOf); before it, the recipes named like it ("Iron
-- Ingot", "Iron Ingot from ...", a few calls: `plQuickMakers`). (The recipe book read for it, with its confirmation,
-- progress bar and settings, went in 1.10.0; owner, 2026-10-29. A saved `book` is dropped at start.)
-- Saved var "planner" (character scope; a reset keeps it): { v = 1, crafts = n, recipe = id,
-- view = a PL.VIEWS name, makes = { [path] = true }, makers = { [item key] = recipe id },
-- picks = { ["r" .. recipe id] = { at = n, ["s" .. slot] = item key } } (at most PL.PICKS_MAX recipes, the oldest
-- picked dropped), pickAt = n } (`mode` and `watch`, saved for a few hours of development, are dropped at start).
-- ---------------------------------------------------------------------------
local PL = {}
Toolbox.Planner = PL
PL.KEY = "planner"
PL.WINDOW_ID = "toolbox_planner"
PL.DEPTH = 8                          -- levels of I'll craft below the recipe
PL.MATCHES = 15                       -- recipes a search lists
PL.CHOICES_SHOWN = 10                 -- a slot's choices in its dropdown (the game gives up to 30): the text budget
PL.ROWS_MAX = 60
PL.PICKS_MAX = 60
PL.RESULT_STATS = 8                   -- stats on the result line
PL.REFRESH_GAP = 2
-- A plan refreshed on a change reads each of its recipes again (their `have` counts; requests 26 and 29 would make
-- it cheaper), each a slow call in game (review 67): the gap grows by PL.GAP_PER_READ s for each recipe the last
-- refresh read, to PL.GAP_MAX at most. A player's own change still refreshes at once.
PL.GAP_PER_READ = 0.5
PL.GAP_MAX = 20
PL.INDENT = 14
PL.CRAFTS = { 1, 2, 3, 4, 5, 10, 20, 50, 100 }
PL.VIEWS = { "Shopping list", "Plan", "Build order" }   -- the shopping list first, and by default (owner)
PL.NO_RECIPE = "Find a recipe first"
PL.PICK_ONE = "%d matches: pick one"      -- the Recipe list's first line while it lists matches, not yet picked
PL.MIN_TYPED = 3
PL.debug = false                        -- /toolbox plan debug: the search box's events in chat
PL.STAT_NAMES = { weight = "Weight", durability = "Durability", damageMin = "Min damage", damageMax = "Max damage",
                  critical = "Critical", parry = "Parry", chargeSeconds = "Charge time", resistance = "Resistance",
                  avoidance = "Avoidance" }

local plPrefs = {}
local plWin, plEl = nil, {}
local plMatches = {}                  -- the recipe dropdown's names -> recipe ids
local plFresh = {}                    -- recipe id -> ShroudGetRecipe's table, read for this plan
local plPlan = nil                    -- the last PL.Expand result
local plDirty, plAt = false, -math.huge
local plRows = {}                     -- the Plan view's rows as built: { sig, label, pick, make, via, values }
local plBodySig = nil                 -- what the body was built for (rebuilt only when it changes)
local plBody, plCol = nil, nil
local plBuilt = {}                    -- recipe id -> { name, station, depth }: every craft the plan has asked for
local plDone = {}                     -- recipe id -> true: a step below the recipe once all its crafts were done
local plMade = {}                     -- recipe id -> crafts made since the plan was set (ShroudOnCraftResults)
local plPriceSeen = nil               -- Prices.version the market line and shopping rows were set for
local plPricesShown = nil             -- PL.GetPrices() as they were set (review 80: the Loot Tracker's can change it)

local function plNum(v) if type(v) == "number" and v == v then return v end return nil end

local function plSave() T.Save(PL.KEY, plPrefs) end

-- An item's key (API 37: "item:" + 32 hex), or its name when it has none.
function PL.KeyOf(item)
  local key = T.Field(item, "key")
  if type(key) == "string" and key ~= "" then return key end
  return tostring(T.Field(item, "name"))
end

-- API 55 (part of request 29): ShroudGetOwnedCounts, only timed by /toolbox perf recipes. Not used for the plan's
-- counts: on the QA client it took 2.3 ms an item against 0.4 ms for a whole recipe read again (owner, 2026-10-27:
-- 12 counts 27 ms, 6 recipes 2.5 ms), and a recipe's `have` also counts the crafting table and trunks.

-- How many of an item the craft can reach: `have` (a choice has it only when choosable), else `carried`, else 0.
function PL.HaveOf(item)
  return plNum(T.Field(item, "have")) or plNum(T.Field(item, "carried")) or 0
end

function PL.StatName(sr)
  local name = T.Field(sr, "name")
  if type(name) == "string" and name ~= "" then return name end
  local key = tostring(T.Field(sr, "key"))
  if PL.STAT_NAMES[key] then return PL.STAT_NAMES[key] end
  return (key:gsub("^stat:", ""))
end

-- "+0.2" / "-1" / "220": a stat's number, short.
function PL.Number(v, signed)
  local text = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
  if signed and v >= 0 then text = "+" .. text end
  return text
end

-- A group slot's choice: the player's pick (`manual`, an item key) when it's still offered; else the first you have
-- enough of (`avail(choice)`), else the one you have most of. Nil without choices.
function PL.PickChoice(choices, need, avail, manual)
  if manual then
    for _, c in ipairs(choices) do
      if PL.KeyOf(c) == manual then return c end
    end
  end
  local most, mostN = nil, -1
  for _, c in ipairs(choices) do
    local n = avail(c)
    if n >= need then return c end
    if n > mostN then most, mostN = c, n end
  end
  return most
end

-- Of several recipes making an item: the player's (`picked`, a recipe id), else the one named like the item ("Iron
-- Ingot", not "Iron Ingot from Metal Scraps"), else the first. `makers`: { { id, yield } }, `nameOf(id)`.
function PL.PickMaker(makers, itemName, picked, nameOf)
  local named = nil
  for _, m in ipairs(makers) do
    if picked and m.id == picked then return m end
    if not named and (m.name or nameOf(m.id)) == itemName then named = m end
  end
  return named or makers[1]
end

-- Works a plan out: `crafts` crafts of recipe `rootId`. `ctx`: recipe(id) -> the recipe's table; makers(key, name) ->
-- { { id, yield } } (yield > 0); makes (set of row paths), pick(id,
-- slot) -> an item key or nil, maker(key) -> a recipe id or nil. Your bags are shared across the plan (an item used
-- in one branch isn't counted again in another; a tool isn't used up, review 49; what a craft makes past its row's
-- need is there for the next rows, review 50). Returns { rows, shop (list of { key, name, n, tool }), gather (every
-- item the plan takes rather than crafts: { key, name, need, have, tool }, have = what your bags give it, by name),
-- build (list of { id, name, station, crafts, depth }, deepest first, then by station), cut (rows past PL.ROWS_MAX) }.
function PL.Expand(rootId, crafts, ctx)
  local out = { rows = {}, shop = {}, gather = {}, build = {}, used = {}, cut = false }
  local pool, shopBy, buildBy, gatherBy, usedBy = {}, {}, {}, {}, {}
  local made = {}                        -- of pool, what the plan's own crafts left over (review 79: not "used")
  local function avail(item)
    local key = PL.KeyOf(item)
    if pool[key] == nil then return PL.HaveOf(item) end
    return pool[key]
  end
  local function take(item, need, keep)
    local key = PL.KeyOf(item)
    if pool[key] == nil then pool[key] = PL.HaveOf(item) end
    local use = math.min(pool[key], need)
    local fromMade = 0
    if not keep then
      pool[key] = pool[key] - use
      fromMade = math.min(use, made[key] or 0)       -- a craft's surplus first: its materials are counted already
      made[key] = (made[key] or 0) - fromMade
    end
    return need - use, use, fromMade
  end
  local function addShop(r)
    local s = shopBy[r.key]
    if not s then
      s = { key = r.key, name = r.name, n = 0, tool = r.tool }
      shopBy[r.key] = s
      out.shop[#out.shop + 1] = s
    end
    if r.tool then s.n = math.max(s.n, r.short) else s.n = s.n + r.short end   -- one tool serves every recipe
  end
  local function addGather(r)
    local g = gatherBy[r.key]
    if not g then
      g = { key = r.key, name = r.name, need = 0, have = 0, tool = r.tool }
      gatherBy[r.key] = g
      out.gather[#out.gather + 1] = g
    end
    if r.tool then
      g.need, g.have = math.max(g.need, r.need), math.max(g.have, r.have)
    else
      g.need, g.have = g.need + r.need, g.have + r.have
    end
  end
  local function addSpent(r, n)          -- used up by the crafts (a tool isn't), from your bags or bought
    if r.tool or n <= 0 then return end
    local u = usedBy[r.key]
    if not u then
      u = { key = r.key, name = r.name, n = 0 }
      usedBy[r.key] = u
      out.used[#out.used + 1] = u
    end
    u.n = u.n + n
  end
  local function walk(id, n, depth, path, seen)
    local rec = ctx.recipe(id)
    if not rec then return end
    local b = buildBy[id]
    if not b then
      b = { id = id, name = tostring(T.Field(rec, "name")), station = tostring(T.Field(rec, "station")
        or T.Field(rec, "category") or ""), crafts = 0, depth = depth }
      buildBy[id] = b
      out.build[#out.build + 1] = b
    end
    b.crafts = b.crafts + n
    if depth > b.depth then b.depth = depth end
    seen[id] = true
    for i, ing in ipairs(T.List(T.Field(rec, "ingredients"))) do
      local qty = plNum(T.Field(ing, "quantity")) or 0
      local r = { depth = depth, path = path .. "." .. i, recipe = id, slot = i,
                  slotName = tostring(T.Field(ing, "name")),
                  tool = T.Field(ing, "tool") == true, optional = T.Field(ing, "optional") == true,
                  group = T.Field(ing, "group") == true, short = 0, have = 0 }
      r.need = r.tool and qty or qty * n
      local item = ing
      if r.group then
        r.choices = T.List(T.Field(ing, "choices"))
        local manual = ctx.pick(id, i)
        if manual == nil and type(T.Field(ing, "chosenKey")) == "string" then manual = T.Field(ing, "chosenKey") end
        item = PL.PickChoice(r.choices, r.need, avail, manual) or ing
        r.pick = item ~= ing and PL.KeyOf(item) or nil
      end
      r.item, r.name, r.key = item, tostring(T.Field(item, "name")), PL.KeyOf(item)
      if #out.rows < PL.ROWS_MAX then out.rows[#out.rows + 1] = r else out.cut = true end
      if not r.optional then
        local fromMade = 0
        r.short, r.have, fromMade = take(item, r.need, r.tool)
        local makers = {}
        for _, m in ipairs(ctx.makers(r.key, r.name)) do
          if not seen[m.id] and m.yield > 0 then makers[#makers + 1] = m end
        end
        r.makers = makers
        r.canMake = r.short > 0 and #makers > 0 and not r.tool and depth + 1 <= PL.DEPTH
        r.making = r.canMake and ctx.makes[r.path] == true
        if r.making then
          local m = PL.PickMaker(makers, r.name, ctx.maker(r.key), function(mid)
            return T.Field(ctx.recipe(mid), "name")
          end)
          r.maker = m.id
          r.crafts = math.floor((r.short + m.yield - 1) / m.yield)
          walk(m.id, r.crafts, depth + 1, r.path, seen)
          local surplus = r.crafts * m.yield - r.short
          pool[r.key] = (pool[r.key] or 0) + surplus   -- the surplus, for the next rows
          made[r.key] = (made[r.key] or 0) + surplus
          addSpent(r, r.need - r.short - fromMade)   -- what you had of it (the rest is made from its own ingredients)
        else
          addSpent(r, r.need - fromMade)
          addGather(r)
          if r.short > 0 then addShop(r) end
        end
      end
    end
    seen[id] = nil
  end
  walk(rootId, crafts, 0, "p", {})
  table.sort(out.build, function(a, b)
    if a.depth ~= b.depth then return a.depth > b.depth end
    if a.station ~= b.station then return a.station < b.station end
    return a.name < b.name
  end)
  table.sort(out.shop, function(a, b) return a.name < b.name end)
  table.sort(out.gather, function(a, b) return a.name < b.name end)
  table.sort(out.used, function(a, b) return a.name < b.name end)
  return out
end

-- Market prices (owner, 2026-10-30, for 1.10.0): the plan in gold at SotANET's 90-day average sale prices
-- (Toolbox.Prices, the Loot Tracker's). Pure: `price(name)` -> the average or nil, and whether it was looked up.
-- `results`: the recipe's results ({ name, quantity } each, one craft's). To buy = the shopping list (a tool
-- too); materials = everything the crafts use up, what you have included (selling it is the other choice); makes =
-- the results x crafts. Each with the count of items without a price (`...Missing`) and those not looked up yet
-- (`pending`). Profit only when every material and result has a price.
function PL.Value(plan, results, crafts, price)
  local v = { buy = 0, buyMissing = 0, used = 0, usedMissing = 0, makes = 0, makesMissing = 0, pending = 0 }
  local asked = {}
  local function sum(list, count, total, missing)
    for _, it in ipairs(list) do
      local each, known = price(it.name)
      if not known and not asked[it.name] then
        asked[it.name] = true
        v.pending = v.pending + 1
      end
      if each then v[total] = v[total] + each * count(it) else v[missing] = v[missing] + 1 end
    end
  end
  sum(plan and plan.shop or {}, function(it) return it.n end, "buy", "buyMissing")
  sum(plan and plan.used or {}, function(it) return it.n end, "used", "usedMissing")
  sum(results or {}, function(it) return (it.quantity or 0) * (crafts or 1) end, "makes", "makesMissing")
  if v.usedMissing == 0 and v.makesMissing == 0 and #(results or {}) > 0 then v.profit = v.makes - v.used end
  return v
end

local function plGold(g, signed)
  local P = T.Prices
  if signed and g < 0 then return "-" .. P.Format(-g) end
  return (signed and g >= 0.5 and "+" or "") .. (g < 0.5 and "0g" or P.Format(g))
end

local function plMissing(n)
  if n <= 0 then return "" end
  return " (" .. n .. (n == 1 and " item" or " items") .. " without a price)"
end

-- The planner's market line: two lines of text from PL.Value's answer. `shopN`: the shopping list's length.
function PL.ValueText(v, shopN)
  local buy = shopN == 0 and "Estimated Buy: nothing" or ("Estimated Buy: " .. plGold(v.buy) .. plMissing(v.buyMissing))
  local used = "materials used: " .. plGold(v.used) .. plMissing(v.usedMissing)
  local makes = nil
  if v.makesMissing > 0 and v.makes == 0 then
    makes = "Estimated Sell: no recent sales on SotANET"
  else
    makes = "Estimated Sell: " .. plGold(v.makes) .. plMissing(v.makesMissing)
  end
  local profit = v.profit and ("; profit " .. plGold(v.profit, true)) or ""
  local waiting = v.pending > 0 and ("\nLooking up " .. v.pending .. (v.pending == 1 and " price" or " prices")
    .. " on SotANET...") or ""
  return buy .. "; " .. used .. "\n" .. makes .. profit .. waiting
end

PL.VALUE_TIP = "Estimates at SotANET's 90-day average sale prices (shroudoftheavatar.net, player-uploaded receipts)."
  .. " Estimated Buy: what you're short of. Materials used: everything the crafts use up, what you have included."
  .. " Estimated Sell: the results at their average sale; crafted gear's price varies with its stats. Profit:"
  .. " the sell less the materials, once every one has a price."

-- The result line's stats: the result's base stats with what the recipe's own slots add (each row's item, weight
-- left out: an ingredient's weight is its own). { { key, name, base, add } }.
function PL.Preview(rec, rows)
  local list, by = {}, {}
  local function entry(key, name)
    if not by[key] then
      by[key] = { key = key, name = name, base = nil, add = 0 }
      list[#list + 1] = by[key]
    end
    return by[key]
  end
  local res = T.List(T.Field(rec, "results"))[1]
  for _, sr in ipairs(res and T.List(T.Field(res, "stats")) or {}) do
    local key, v = T.Field(sr, "key"), plNum(T.Field(sr, "value"))
    if type(key) == "string" and v then
      local e = entry(key, PL.StatName(sr))
      e.name, e.base = PL.StatName(sr), (e.base or 0) + v
    end
  end
  for _, r in ipairs(rows) do
    if r.depth == 0 and not r.tool then
      for _, sr in ipairs(T.List(T.Field(r.item, "stats"))) do
        local key, v = T.Field(sr, "key"), plNum(T.Field(sr, "value"))
        if type(key) == "string" and key ~= "weight" and v then
          local e = entry(key, PL.StatName(sr))
          e.name, e.add = PL.StatName(sr), e.add + v
        end
      end
    end
  end
  return list
end

function PL.PreviewText(list)
  local parts = {}
  for i = 1, math.min(#list, PL.RESULT_STATS) do
    local e = list[i]
    local text = e.name .. " " .. (e.base and PL.Number(e.base) or "0")
    if e.add ~= 0 then text = text .. " " .. PL.Number(e.add, true) end
    parts[#parts + 1] = text
  end
  if #list > PL.RESULT_STATS then parts[#parts + 1] = "..." end
  if #parts == 0 then return "Result: no stats given for it" end
  return "Result: " .. table.concat(parts, ", ")
end

-- ---- the player's choices ----

local function plRecipeId() return plNum(plPrefs.recipe) end

local plReads = 0                       -- ShroudGetRecipe calls the planner made (the refresh gap grows with a plan's)
local plLastReads = 0                   -- how many the last refresh made
-- A read budget (nil: none): /toolbox perf recipes works its plan out a recipe a step. A read past it returns nil
-- and counts in plShortN, so the caller knows the plan was cut short.
local plBudget, plShortN = nil, 0
local function plRecipe(id)
  if plFresh[id] == nil then
    if plBudget then
      if plBudget <= 0 then
        plShortN = plShortN + 1
        return nil
      end
      plBudget = plBudget - 1
    end
    plReads = plReads + 1
    local t0, tt = T.PerfT(), D.TraceT()
    local ok, rec = pcall(ShroudGetRecipe, id)
    T.PerfAdd("planner:a recipe read", t0)
    D.TraceCall("ShroudGetRecipe " .. tostring(id), tt)
    plFresh[id] = (ok and rec) or false
  end
  return plFresh[id] or nil
end

local function plPickOf(id, slot)
  local p = type(plPrefs.picks) == "table" and plPrefs.picks["r" .. id]
  local key = type(p) == "table" and p["s" .. slot]
  return type(key) == "string" and key or nil
end

-- Remembers the player's material for one slot of a recipe (nil: back to the first you have enough of).
function PL.SetPick(id, slot, key)
  plPrefs.picks = type(plPrefs.picks) == "table" and plPrefs.picks or {}
  local p = plPrefs.picks["r" .. id] or {}
  p["s" .. slot] = key
  plPrefs.pickAt = (plNum(plPrefs.pickAt) or 0) + 1
  p.at = plPrefs.pickAt
  plPrefs.picks["r" .. id] = p
  local n, oldest, oldestAt = 0, nil, math.huge
  for k, v in pairs(plPrefs.picks) do
    n = n + 1
    local at = type(v) == "table" and plNum(v.at) or 0
    if at < oldestAt then oldest, oldestAt = k, at end
  end
  if n > PL.PICKS_MAX and oldest then plPrefs.picks[oldest] = nil end
  plSave()
  PL.Refresh(true)
end

function PL.SetMaking(path, on)
  plPrefs.makes = type(plPrefs.makes) == "table" and plPrefs.makes or {}
  plPrefs.makes[path] = on and true or nil
  plSave()
  PL.Refresh(true)
end

function PL.SetMaker(key, id)
  plPrefs.makers = type(plPrefs.makers) == "table" and plPrefs.makers or {}
  plPrefs.makers[key] = id
  plSave()
  PL.Refresh(true)
end

function PL.SetCrafts(n)
  n = plNum(n)
  if not n or n < 1 then return end
  plPrefs.crafts = math.floor(n)
  plSave()
  PL.Refresh(true)
end
function PL.GetCrafts() return plNum(plPrefs.crafts) or 1 end

-- Market prices in the planner (`prices`; unset: as the Loot Tracker's estimated values, off at first, since both
-- send item names to SotANET; owner, 2026-10-30); the lookups run while either is on (Toolbox.Prices).
function PL.GetPrices()
  if type(plPrefs.prices) == "boolean" then return plPrefs.prices end
  return T.DailyDetail ~= nil and T.DailyDetail.GetValues()
end
function PL.SetPrices(on)
  plPrefs.prices = on == true
  plSave()
  if plPrefs.prices and T.Prices then
    T.Prices.Wake()
    local note = T.Prices.LanguageNote()
    if note then T.Print("Market prices: " .. note) end
  end
  plPriceSeen, plBodySig = nil, nil
  PL.Refresh(true)
  if T.Config and T.Config.Sync then T.Config.Sync() end
end

function PL.SetView(view)
  for _, v in ipairs(PL.VIEWS) do
    if v == view then plPrefs.view = v end
  end
  plSave()
  PL.Refresh(true)
end
function PL.GetView() return plPrefs.view or PL.VIEWS[1] end   -- the shopping list unless picked

-- Plans a recipe (by id): a new plan, so the I'll craft ticks and the crafts made start over.
function PL.SetRecipe(id)
  plPrefs.recipe, plPrefs.makes, plPrefs.got = id, {}, {}
  plBuilt, plMade, plDone = {}, {}, {}
  plSave()
  PL.Refresh(true)
end

-- Known recipes whose name has `text` in it (an exact name alone): { { id, name } }, at most PL.MATCHES, and how
-- many matched in all.
function PL.Find(text)
  local want = T.Trim(text or ""):lower()
  local found, n = {}, 0
  if want == "" then return found, 0 end
  for _, k in ipairs(D.KnownRecipes(true) or {}) do
    if k.lower:find(want, 1, true) then
      if k.lower == want then return { { id = k.id, name = k.name } }, 1 end
      n = n + 1
      if #found < PL.MATCHES then found[#found + 1] = { id = k.id, name = k.name } end
    end
  end
  return found, n
end

local function plMakers(key, name) return D.MakersOf(key or name) or {} end

-- The crafts still to make: the plan's, less those made since it was set (a made one's materials are used up, so
-- they aren't asked for again; owner, 2026-10-17: the Crafting Planner HUD finishes when this reaches 0).
function PL.Remaining()
  local id = plRecipeId()
  return math.max(0, PL.GetCrafts() - (id and plMade[id] or 0))
end

-- Before a plan is worked out again: its recipes read fresh, for their counts.
local function plStartRefresh() plFresh = {} end

-- Works the plan out again (nil without a recipe).
function PL.Plan()
  local id = plRecipeId()
  if not id or not plRecipe(id) then return nil end
  return PL.Expand(id, PL.Remaining(), {
    recipe = plRecipe, makers = plMakers,
    makes = type(plPrefs.makes) == "table" and plPrefs.makes or {},
    pick = plPickOf,
    maker = function(key) return type(plPrefs.makers) == "table" and plNum(plPrefs.makers[key]) or nil end,
  })
end

-- ---- the window ----

local function plMsg(text) if plEl.msg then T.SetText(plEl.msg, text or "") end end

local function plDrop()
  if plWin then pcall(function() plWin:Destroy() end) end
  plWin, plEl, plRows, plBodySig, plBody, plCol = nil, {}, {}, nil, nil, nil
end
function PL.Drop() plDrop() end        -- Map overlays opening: they take turns

-- A choice as its dropdown shows it: "Iron Sheet (have 3)" (what it adds: the line under the slot, PL.AddsText).
local function plChoiceText(c)
  return tostring(T.Field(c, "name")) .. " (have " .. T.FormatNumber(PL.HaveOf(c)) .. ")"
end

-- What the picked material adds to the item, on its own line under the slot (owner, 2026-10-15: the result line
-- sums them; "some users may want to see things specific to the item they are selecting"): "Adds Armor Damage
-- Resistance +0.2, Focus +10; weight 2". A slot that doesn't pass its material's bonus on lists only the weight.
function PL.AddsText(item)
  local parts, weight = {}, nil
  for _, sr in ipairs(T.List(T.Field(item, "stats"))) do
    local key, v = T.Field(sr, "key"), plNum(T.Field(sr, "value"))
    if v and key == "weight" then
      weight = v
    elseif v and type(key) == "string" then
      parts[#parts + 1] = PL.StatName(sr) .. " " .. PL.Number(v, true)
    end
  end
  local text = #parts > 0 and ("Adds " .. table.concat(parts, ", ")) or "Adds nothing to the item's stats here"
  if weight then text = text .. "; weight " .. PL.Number(weight) end
  return text
end

-- A row's text: "7 x Metal Sheet:" for a slot with a dropdown, "4 x Iron Ingot: have 3, 1 short" for the rest.
local function plRowText(r)
  local lead = (r.optional and "(optional) " or "") .. (r.tool and "Tool: " or "") .. T.FormatNumber(r.need) .. " x "
  if r.group then return lead .. r.slotName .. ":" end
  local text = lead .. r.name
  if r.optional then return text end
  if r.short <= 0 then return text .. ": have them" end
  text = text .. ": have " .. T.FormatNumber(r.have) .. ", " .. T.FormatNumber(r.short) .. " short"
  if r.making then text = text .. ", craft " .. T.FormatNumber(r.crafts) end
  return text
end

local function plGroupStatus(r)
  if r.optional then return "" end
  if r.short <= 0 then return "have them" end
  local text = T.FormatNumber(r.short) .. " short"
  if r.making then text = text .. ", craft " .. T.FormatNumber(r.crafts) end
  return text
end

-- The choices a slot's dropdown lists: the first PL.CHOICES_SHOWN, the picked one always among them.
local function plShownChoices(r)
  local names, values = {}, {}
  local pickedIn = false
  for i, c in ipairs(r.choices) do
    if i <= PL.CHOICES_SHOWN or PL.KeyOf(c) == r.pick then
      local text = plChoiceText(c)
      if values[text] == nil then
        names[#names + 1] = text
        values[text] = PL.KeyOf(c)
        if PL.KeyOf(c) == r.pick then pickedIn = text end
      end
    end
  end
  return names, values, pickedIn
end

local function plMakerNames(r)
  local names, values, chosen = {}, {}, nil
  for _, m in ipairs(r.makers or {}) do
    local rec = plRecipe(m.id)
    local name = tostring(rec and T.Field(rec, "name") or m.id)
    if values[name] == nil then
      names[#names + 1] = name
      values[name] = m.id
      if m.id == r.maker then chosen = name end
    end
  end
  return names, values, chosen
end

-- The structure the Plan view's elements were made for: rebuilt only when it changes (the creation cap); the
-- counts change in place.
local function plRowSig(r)
  return table.concat({ r.path, tostring(r.group), tostring(r.canMake), tostring(r.making),
    tostring(r.making and r.makers and #r.makers) }, "|")
end

local function plPlanRows(plan)
  local children = {}
  plRows = {}
  for i, r in ipairs(plan.rows) do
    local e = { sig = plRowSig(r) }
    local parts = {}
    e.label = UI.Label{ text = plRowText(r), class = r.optional and "dim" or "text", style = { flexShrink = 1,
      marginLeft = r.depth * PL.INDENT, whiteSpace = "wrap" } }
    parts[#parts + 1] = e.label
    if r.group then
      local names, values, picked = plShownChoices(r)
      if #names == 0 then names = { "No choices given" } end
      e.values, e.names = values, table.concat(names, "\n")
      e.pick = T.Window.Dropdown(UI, { id = "pl_pick_" .. i, choices = names, value = picked or names[1],
        style = { flexGrow = 1, flexShrink = 1, marginLeft = 4 },
        tooltip = "The material for this slot (the game lists up to 30; the first " .. PL.CHOICES_SHOWN .. " here)",
        onChange = function(_, text)
          local key = e.values[text]
          if key then PL.SetPick(r.recipe, r.slot, key) end
        end })
      parts[#parts + 1] = e.pick
      e.status = UI.Label{ text = plGroupStatus(r), class = "dim", style = { marginLeft = 4 } }
      parts[#parts + 1] = e.status
    end
    if r.canMake then
      e.make = UI.Toggle{ id = "pl_make_" .. i, text = "I'll craft", value = r.making == true,
        style = { marginLeft = 4 },
        tooltip = "Ticked: you'll craft the " .. T.FormatNumber(r.short) .. " you're short of, and the plan lists"
          .. " what that takes below it. Unticked: they're on the shopping list. (Toolbox never crafts anything.)",
        onChange = function(_, on) PL.SetMaking(r.path, on == true) end }
      parts[#parts + 1] = e.make
    end
    children[#children + 1] = UI.Row{ style = { alignItems = "center", marginTop = 2 }, children = parts }
    if r.group then
      e.adds = UI.Label{ id = "pl_adds_" .. i, text = PL.AddsText(r.item), class = "dim",
        style = { marginLeft = r.depth * PL.INDENT + PL.INDENT, whiteSpace = "wrap" },
        tooltip = "What the picked material adds to the finished item, for this recipe's amount of it" }
      children[#children + 1] = e.adds
    end
    if r.making and #r.makers > 1 then
      local names, values, chosen = plMakerNames(r)
      e.makerValues = values
      e.via = T.Window.Dropdown(UI, { id = "pl_via_" .. i, choices = names, value = chosen or names[1],
        style = { flexGrow = 1, flexShrink = 1 }, tooltip = "Which of your recipes makes it",
        onChange = function(_, name)
          local mid = e.makerValues[name]
          if mid then PL.SetMaker(r.key, mid) end
        end })
      children[#children + 1] = UI.Row{ style = { alignItems = "center", marginLeft = (r.depth + 1) * PL.INDENT },
        children = { UI.Label{ text = "made by", class = "dim", style = { marginRight = 4 } }, e.via } }
    end
    plRows[i] = e
  end
  if plan.cut then
    children[#children + 1] = UI.Label{ text = "... and more (the plan is cut at " .. PL.ROWS_MAX .. " lines)",
      class = "dim" }
  end
  return children
end

-- ---- the Crafting Planner HUD (owner, 2026-10-17) ----
-- A small strip to follow the plan with the planner closed. It starts on the shopping list: each item the plan was
-- short of, what you have against what it needs ("[ ] 12 / 40 Iron Ore"), ticked and faded once you have enough (a
-- line stays once listed: `got`, saved, cleared with another recipe). Once every line is ticked it moves to the
-- build order ("[ ] Smelter: Iron Ingot, 6 crafts"), ticked off as you craft; its button switches between the two
-- (crafting from the lot's containers, the shopping list can be skipped: going back to it stays there, `hudStay`,
-- until an item is short again). When every craft is done it plays "craft_done" (the Sounds page) and closes after
-- `hudClose` s (PL.HUD_CLOSE_DEFAULT; 0 = never). The plan counts the crafts still to make (crafts less those made,
-- PL.Remaining), so what the made ones used isn't asked for again. Its own HUD frame (`PL.HUD_KEY`), built only
-- while on (`hud`); the plan is worked out again on a change at most every PL.HUD_GAP s while only the strip
-- shows. Counts are set in place; the strip is rebuilt when its lines come or go. Saved in "planner": hud = bool,
-- hudStage = "shop"/"build", hudStay = bool, hudClose = seconds, hudStart = "shop"/"build" (what it opens on),
-- hudAuto = false (stays on the list once all is gathered), shade = 0..T.SHADE_MAX, hx, hy,
-- got = { [item key] = true }.
PL.HUD_KEY = "shopping"
PL.HUD_FRAME = "toolbox_shopping"
PL.HUD_HOME = { 600, 140 }
PL.HUD_NAME = "Crafting Planner HUD"
PL.HUD_MAX = 20                       -- item or craft lines (the rest: "+ N more")
PL.HUD_GAP = 3
PL.HUD_CHARS = { 26, 48 }             -- the strip's width in characters, least and most
PL.HUD_BUILD_CHARS = 36               -- the least on the build order: room for its three buttons
PL.HUD_DONE = 0.5                     -- a ticked line's opacity
PL.HUD_CLOSE_DEFAULT = 30
PL.HUD_CLOSE = { { 0, "Never" }, { 10, "10 s" }, { 30, "30 s" }, { 60, "1 min" }, { 120, "2 min" }, { 300, "5 min" } }
PL.HUD_SOUND = "craft_done"
PL.HUD_STARTS = { { "shop", "Shopping list" }, { "build", "Build order" } }   -- what it opens on (hudStart)

local SH = { FRAME_ID = PL.HUD_FRAME, HOME = PL.HUD_HOME }
PL.Strip = SH
local shEl = {}                       -- title, note, lines, switch, close (empty until built)
local function shFresh()
  return { stage = "shop", title = "Shopping list", lines = {}, note = "Working the plan out...",
           chars = PL.HUD_CHARS[1] }
end
local shState = shFresh()
local shDoneAt = nil                  -- T.Now() when every craft was done (the close's countdown)

function PL.GetHud() return plPrefs.hud == true end
function PL.HudStage() return plPrefs.hudStage == "build" and "build" or "shop" end

function PL.GetHudClose()
  local n = plNum(plPrefs.hudClose)
  for _, c in ipairs(PL.HUD_CLOSE) do if c[1] == n then return n end end
  return PL.HUD_CLOSE_DEFAULT
end
function PL.HudCloseName(n)
  for _, c in ipairs(PL.HUD_CLOSE) do if c[1] == n then return c[2] end end
  return nil
end
-- Seconds (one of PL.HUD_CLOSE) or its name ("30 s", "never"); false for anything else.
-- What the strip opens on (and Start over goes back to): "shop" or "build" (crafting from the lot's containers).
function PL.GetHudStart() return plPrefs.hudStart == "build" and "build" or "shop" end
function PL.HudStartName(key)
  for _, c in ipairs(PL.HUD_STARTS) do if c[1] == key then return c[2] end end
  return nil
end
-- A PL.HUD_STARTS key ("shop", "build") or its name ("build order"); false for anything else.
function PL.SetHudStart(v)
  local want = type(v) == "string" and v:lower() or ""
  for _, c in ipairs(PL.HUD_STARTS) do
    if c[1] == want or c[2]:lower() == want then
      plPrefs.hudStart = c[1]
      plSave()
      T.Config.Sync()
      return true
    end
  end
  return false
end

-- Whether the shopping list moves on to the build order by itself once everything is gathered (default on).
function PL.GetHudAuto() return plPrefs.hudAuto ~= false end
function PL.SetHudAuto(on)
  plPrefs.hudAuto = on == true
  plSave()
  T.Config.Sync()
  PL.Refresh(true)
end

-- The background shade (0..T.SHADE_MAX %), set in place.
function PL.GetHudShade() return T.ShadeOf(plPrefs.shade) end
function PL.SetHudShade(n)
  if type(n) ~= "number" or T.ShadeOf(n) ~= n then return false end
  plPrefs.shade = n
  plSave()
  if shEl.column then T.SetStyle(shEl.column, { backgroundColor = T.ShadeColor(n) }) end
  T.Config.Sync()
  return true
end

function PL.SetHudClose(v)
  local want = type(v) == "string" and v:lower() or v
  for _, c in ipairs(PL.HUD_CLOSE) do
    if c[1] == want or c[2]:lower() == want or tostring(c[1]) == want then
      plPrefs.hudClose = c[1]
      plSave()
      T.Config.Sync()
      return true
    end
  end
  return false
end

-- The shopping lines: the plan's gather entries listed since the recipe was planned (nil without a plan).
function PL.HudItems(plan)
  if not plan then return nil end
  plPrefs.got = type(plPrefs.got) == "table" and plPrefs.got or {}
  local got, dirty, list, inPlan = plPrefs.got, false, {}, {}
  for _, g in ipairs(plan.gather) do
    inPlan[g.key] = true
    if g.have < g.need and not got[g.key] then got[g.key], dirty = true, true end
    if got[g.key] then list[#list + 1] = g end
  end
  for k in pairs(got) do
    if not inPlan[k] then got[k], dirty = nil, true end
  end
  if dirty then plSave() end
  return list
end

function PL.HudLine(g)
  return (g.have >= g.need and "[x] " or "[ ] ") .. T.FormatNumber(g.have) .. " / " .. T.FormatNumber(g.need) .. " "
    .. g.name .. (g.tool and " (a tool)" or "")
end

function PL.HudBuildLine(b)
  local where = b.station ~= "" and (b.station .. ": ") or ""
  local made = (b.root and b.made > 0) and (" (" .. T.FormatNumber(b.made) .. " made)") or ""
  return (b.left > 0 and "[ ] " or "[x] ") .. where .. b.name .. (b.left > 0 and (", " .. T.FormatNumber(b.left)
    .. (b.left == 1 and " craft" or " crafts")) or ": done") .. made
end

local function shWidth() return math.ceil(T.Window.GetFont() * T.Location.CHAR_W * shState.chars) end

local function shStyle(done)
  return T.Window.TextStyle{ width = shWidth(), marginLeft = 0, marginRight = 0, paddingLeft = 0, paddingRight = 0,
    whiteSpace = "nowrap", opacity = done and PL.HUD_DONE or 1 }
end

local function shButtonStyle(left)
  local f, line = T.Window.GetFont(), T.Window.LineHeight()
  return { fontSize = f, height = line + 4, minHeight = line + 4, paddingLeft = 6, paddingRight = 6,
           marginLeft = left or 0, marginRight = 0, marginTop = 0, marginBottom = 0 }
end

local function shSwitchText() return PL.HudStage() == "shop" and "Build order" or "Shopping list" end
local function shSwitchTip()
  return PL.HudStage() == "shop" and "Skip to the build order (crafting from your lot's containers, say)"
    or "Back to the shopping list"
end

local function shSig(st) return st.stage .. #st.lines .. (st.note ~= "" and "n" or "") end

function SH.BuildContent()
  local pad = T.Hud.STRIP_PAD
  local built = { lines = {} }
  built.title = UI.Label{ id = "sh_title", text = shState.title, class = "title", style = shStyle() }
  local children = { built.title }
  for i, line in ipairs(shState.lines) do
    built.lines[i] = UI.Label{ id = "sh_" .. i, text = line.text, class = "text", style = shStyle(line.done) }
    children[#children + 1] = built.lines[i]
  end
  if shState.note ~= "" then
    built.note = UI.Label{ id = "sh_note", text = shState.note, class = "dim", style = shStyle() }
    children[#children + 1] = built.note
  end
  built.switch = UI.Button{ id = "sh_switch", text = shSwitchText(), tooltip = shSwitchTip(), style = shButtonStyle(),
    onClick = function() PL.SwitchHud() end }
  if shState.stage == "build" then
    built.again = UI.Button{ id = "sh_again", text = "Start over", style = shButtonStyle(4),
      tooltip = "The same recipe and crafts again, as if nothing were made yet (another batch), from the "
        .. PL.HudStartName(PL.GetHudStart()):lower(), onClick = function() PL.StartOver() end }
  end
  built.close = UI.Button{ id = "sh_close", text = "Close", tooltip = "Close the " .. PL.HUD_NAME
      .. " (the planner's button opens it again)", style = shButtonStyle(4),
    onClick = function() PL.SetHud(false) end }
  local buttons = { built.switch }
  if built.again then buttons[#buttons + 1] = built.again end
  buttons[#buttons + 1] = built.close
  children[#children + 1] = UI.Row{ style = { marginTop = 4, marginLeft = 0, marginRight = 0 }, children = buttons }
  built.column = UI.Column{ id = "sh_strip", tooltip = PL.HUD_NAME .. ": the plan's shopping list, then its build"
      .. " order (/toolbox plan opens the planner)",
    style = { paddingLeft = pad, paddingRight = pad, paddingTop = pad, paddingBottom = pad,
              marginLeft = 0, marginRight = 0, marginTop = 0, marginBottom = 0, borderRadius = 3,
              backgroundColor = T.ShadeColor(PL.GetHudShade()) },
    children = children }
  built.sig = shSig(shState)
  shEl = built
  return built.column
end

function SH.ContentSize()
  local pad, line = T.Hud.STRIP_PAD, T.Window.LineHeight()
  local n = 1 + #shState.lines + (shState.note ~= "" and 1 or 0)
  return shWidth() + 2 * pad, n * line + (line + 8) + 2 * pad
end

function SH.IsShown() return PL.GetHud() end
function SH.Wanted() return PL.GetHud() end
function SH.Unbuilt() shEl = {} end
function SH.GetSavedPosition() return plPrefs.hx, plPrefs.hy end
-- Position commands for the settings' Position row (hud.lua loads after this file: the mover is made at first use).
local shMover = nil
local function shMove() shMover = shMover or T.Hud.MoverFor(PL.HUD_KEY, PL.HUD_HOME) return shMover end
function SH.GetPosition() return shMove().Get() end
function SH.Nudge(dx, dy) return shMove().Nudge(dx, dy) end
function SH.ResetPosition() return shMove().Reset() end
function SH.SavePosition(x, y)
  if x ~= plPrefs.hx or y ~= plPrefs.hy then
    plPrefs.hx, plPrefs.hy = x, y
    plSave()
  end
end

-- The build order as shown: every craft the plan has asked for since it was set (plBuilt, so a finished one stays,
-- ticked), deepest first, then by station: { id, name, station, depth, left, made, root }. A step below the recipe
-- stays done once all its crafts were (plDone; owner, 2026-10-17: crafting the bows used up the strings made for
-- them, and the strings showed as to craft again).
local function plBuildList(plan)
  local now = {}
  for _, b in ipairs(plan.build) do
    now[b.id] = b
    plBuilt[b.id] = plBuilt[b.id] or { name = b.name, station = b.station, depth = b.depth }
  end
  local list, rootId = {}, plRecipeId()
  for id, b in pairs(plBuilt) do
    local left = now[id] and now[id].crafts or 0
    if id ~= rootId then
      if left <= 0 then plDone[id] = true elseif plDone[id] then left = 0 end
    end
    list[#list + 1] = { id = id, name = b.name, station = b.station, depth = b.depth, left = left,
                        made = plMade[id] or 0, root = id == rootId }
  end
  table.sort(list, function(a, b)
    if a.depth ~= b.depth then return a.depth > b.depth end
    if a.station ~= b.station then return a.station < b.station end
    return a.name < b.name
  end)
  return list
end

local function shDoneNote()
  local close = PL.GetHudClose()
  if close <= 0 or not shDoneAt then return "All crafted!" end
  return "All crafted! Closing in " .. math.max(0, math.ceil(close - (T.Now() - shDoneAt))) .. " s"
end

-- From PL.Refresh: the strip follows the plan (in place, or rebuilt when its lines come or go).
local function shUpdate(plan)
  if not PL.GetHud() then return end
  local items = PL.HudItems(plan)
  local id = plRecipeId()
  local rec = plan and id and plRecipe(id)
  local name = rec and (tostring(T.Field(rec, "name")) .. (PL.GetCrafts() > 1 and (" x " .. PL.GetCrafts()) or ""))
  local st = { lines = {}, note = "" }
  local done = false
  if items then
    local short = false
    for _, g in ipairs(items) do if g.have < g.need then short = true end end
    if short then plPrefs.hudStay = nil end
    local list = plBuildList(plan)
    done = #list > 0
    for _, b in ipairs(list) do if b.left > 0 then done = false end end
    if PL.HudStage() == "shop" and (done or (not short and not plPrefs.hudStay and PL.GetHudAuto())) then
      plPrefs.hudStage = "build"       -- everything gathered: on to the crafts
      plSave()
    end
    st.stage = PL.HudStage()
    local shown = st.stage == "shop" and items or list
    for i = 1, math.min(#shown, PL.HUD_MAX) do
      local e = shown[i]
      if st.stage == "shop" then
        st.lines[i] = { text = PL.HudLine(e), done = e.have >= e.need }
      else
        st.lines[i] = { text = PL.HudBuildLine(e), done = e.left <= 0 }
      end
    end
    if #shown > PL.HUD_MAX then
      st.note = "+ " .. (#shown - PL.HUD_MAX) .. " more in the planner"
    elseif st.stage == "shop" and #shown == 0 then
      st.note = "Nothing to get: you have everything"
    end
  else
    st.stage = PL.HudStage()
    st.note = id and "That recipe isn't in your book any more" or "No recipe planned: /toolbox plan"
  end
  st.title = (st.stage == "shop" and "Shopping list" or "Build order") .. (name and (": " .. name) or "")
  if done then
    if not shDoneAt then
      shDoneAt = T.Now()
      if T.Sounds then T.Sounds.Play(PL.HUD_SOUND) end
    end
    st.note = shDoneNote()
  else
    shDoneAt = nil
  end
  local most = #st.title
  for _, line in ipairs(st.lines) do most = math.max(most, #line.text) end
  most = math.max(most, #st.note, done and #"All crafted! Closing in 300 s" or 0)
  st.chars = math.min(PL.HUD_CHARS[2], math.max(st.stage == "build" and PL.HUD_BUILD_CHARS or PL.HUD_CHARS[1], most))
  local widen = st.chars ~= shState.chars
  shState = st
  if not shEl.column or shEl.sig ~= shSig(st) then
    T.Hud.Rebuild(PL.HUD_KEY)
    return
  end
  T.SetText(shEl.title, st.title)
  if shEl.note then T.SetText(shEl.note, st.note) end
  for i, line in ipairs(st.lines) do
    T.SetText(shEl.lines[i], line.text)
    T.SetStyle(shEl.lines[i], shStyle(line.done))
  end
  if widen then
    T.SetStyle(shEl.title, shStyle())
    if shEl.note then T.SetStyle(shEl.note, shStyle()) end
    T.Hud.Refresh()
  end
end

-- Every tick while the strip shows: the close's countdown once every craft is done.
local function shTick()
  if not (shDoneAt and PL.GetHud()) then return end
  local close = PL.GetHudClose()
  if close > 0 and T.Now() - shDoneAt >= close then
    PL.SetHud(false)
    return
  end
  if shEl.note then T.SetText(shEl.note, shDoneNote()) end
end

local function plHudButtonText() return (PL.GetHud() and "Hide" or "Show") .. " the " .. PL.HUD_NAME end

-- Shows (on the shopping list) or hides the strip: the planner's button, its Close, /toolbox plan hud.
function PL.SetHud(on)
  plPrefs.hud = on == true
  if plPrefs.hud then plPrefs.hudStage, plPrefs.hudStay = PL.GetHudStart(), nil end
  shDoneAt = nil
  plSave()
  if plEl.hud then T.SetText(plEl.hud, plHudButtonText()) end
  if plPrefs.hud then
    shEl = {}
    PL.Refresh(true)                   -- works the list out and builds the strip
  else
    T.Hud.Rebuild(PL.HUD_KEY)          -- not wanted: its frame goes
  end
  T.Config.Sync()                      -- Settings > Crafting's Show the HUD (the strip's Close, the auto close too)
end

-- The strip's Start over (owner, 2026-10-17: the next batch): the same recipe and crafts, nothing made, back on what
-- the strip opens on (the shopping list unless Settings > Crafting says the build order).
function PL.StartOver()
  plBuilt, plMade, plDone = {}, {}, {}
  plPrefs.got, plPrefs.hudStage, plPrefs.hudStay = {}, PL.GetHudStart(), nil
  shDoneAt = nil
  plSave()
  PL.Refresh(true)
end

-- The strip's button: the shopping list or the build order.
function PL.SwitchHud()
  if PL.HudStage() == "shop" then
    plPrefs.hudStage, plPrefs.hudStay = "build", nil
  else
    plPrefs.hudStage, plPrefs.hudStay = "shop", true   -- stays, though everything is gathered
  end
  plSave()
  if shEl.switch then
    T.SetText(shEl.switch, shSwitchText())
    T.SetTooltip(shEl.switch, shSwitchTip())
  end
  PL.Refresh(true)
end

-- Follows the text size and line spacing settings (Toolbox.Window.ApplyText).
function PL.ApplyText()
  if not shEl.column then return end
  T.SetStyle(shEl.title, shStyle())
  if shEl.note then T.SetStyle(shEl.note, shStyle()) end
  for i, line in ipairs(shState.lines) do T.SetStyle(shEl.lines[i], shStyle(line.done)) end
  T.SetStyle(shEl.switch, shButtonStyle())
  if shEl.again then T.SetStyle(shEl.again, shButtonStyle(4)) end
  T.SetStyle(shEl.close, shButtonStyle(4))
  T.Hud.Refresh()
end

local function plShopRows(plan)
  local children = {}
  local P = PL.GetPrices() and T.Prices or nil
  for _, s in ipairs(plan.shop) do
    local each = P and P.Average(s.name)
    children[#children + 1] = UI.Label{ text = T.FormatNumber(s.n) .. " x " .. s.name .. (s.tool and " (a tool)"
      or "") .. (each and (" (about " .. P.FormatEach(each) .. " each)") or ""), class = "text" }
  end
  if #children == 0 then
    children[1] = UI.Label{ text = "Nothing to get: you have everything the plan needs.", class = "dim" }
  end
  return children
end

local function plBuildRows(plan)
  local children, station = {}, nil
  for _, b in ipairs(plBuildList(plan)) do
    if b.station ~= station then
      station = b.station
      children[#children + 1] = UI.Label{ text = station ~= "" and station or "Station", class = "text",
        style = { marginTop = 4 } }
    end
    local left, made = b.left, b.made
    local text = (left > 0 and "[ ] " or "[x] ") .. b.name .. (left > 0 and (": " .. T.FormatNumber(left)
      .. " crafts") or ": done") .. (made > 0 and (" (made " .. T.FormatNumber(made) .. ")") or "")
    children[#children + 1] = UI.Label{ text = text, class = left > 0 and "text" or "dim",
      style = { marginLeft = PL.INDENT } }
  end
  return children
end

-- The plan's text, in place when the Plan view's structure is the same (counts, choices' have).
local function plUpdateRows(plan)
  for i, r in ipairs(plan.rows) do
    local e = plRows[i]
    if e then
      T.SetText(e.label, plRowText(r))
      if e.status then T.SetText(e.status, plGroupStatus(r)) end
      if e.adds then T.SetText(e.adds, PL.AddsText(r.item)) end
      if e.pick then
        local names, values, picked = plShownChoices(r)
        local joined = table.concat(names, "\n")
        if #names > 0 and joined ~= e.names then
          e.values, e.names = values, joined
          pcall(T.Window.SetChoices, e.pick, names)
        end
        if picked then pcall(function() e.pick:SetValue(picked) end) end
      end
    end
  end
end

-- How long a change waits before the plan is worked out again: the window's or the HUD's gap, longer for a plan
-- whose last refresh read more recipes.
function PL.Gap(shown)
  return math.min(PL.GAP_MAX, (shown and PL.REFRESH_GAP or PL.HUD_GAP) + PL.GAP_PER_READ * plLastReads)
end

-- /toolbox perf recipes (owner, 2026-10-27: performance testing around API 50 and 55): times the planner's game calls
-- for the plan set, the way before those APIs and the way after, so the change can be measured in game. ONE recipe
-- call a step, PL.PERF_STEP s apart, the plan itself worked out a recipe a step too (`plBudget`, in its own cache)
-- before the timing: all at once, the QA client's watchdog stopped Toolbox ("exceeded its execution time budget",
-- owner 2026-10-27, twice: the second time the start's plan, read whole with the planner closed). Each kind's line
-- is printed as it finishes. `clock`: os.clock (T.PerfClock), nil when the sandbox has none. Returns false and why
-- when it can't start; the command itself makes no game call.
PL.PERF_STEP = 0.25
PL.PERF_ID = "toolbox_perf_recipes"
PL.PERF_STEPS_MAX = 400                 -- the plan's working out: a stop for a plan that never settles
local plPerf = nil
local function perfRefresh() plStartRefresh(); PL.Plan() end
local function perfKnown() return ShroudGetKnownRecipes() end

local function perfStop()
  plPerf = nil
  T.RemovePeriodic(PL.PERF_ID)
end

-- The timing's steps once the plan is known.
local function perfQueue(run, plan)
  local ids, keys, seenKey = {}, {}, {}
  for _, b in ipairs(plan.build) do ids[#ids + 1] = b.id end
  for _, r in ipairs(plan.rows) do
    if type(r.key) == "string" and r.key:sub(1, 5) == "item:" and not seenKey[r.key] then
      seenKey[r.key] = true
      keys[#keys + 1] = r.key
    end
  end
  local function section(label, list, fn)
    local sec = { label = label, n = 0, total = 0, longest = 0, left = #list }
    for _, x in ipairs(list) do run.steps[#run.steps + 1] = { sec = sec, fn = fn, x = x } end
  end
  local once = { false }
  section("ShroudGetRecipe, each recipe (a refresh reads them all)", ids, ShroudGetRecipe)
  section("ShroudGetKnownRecipes, the list (once a session)", once, perfKnown)
  section("ShroudGetRecipesMaking, each ingredient (API 50; kept for the session)", keys, ShroudGetRecipesMaking)
  section("ShroudGetOwnedCounts, each ingredient (API 55; Toolbox doesn't use it: the recipes are cheaper)", keys,
    ShroudGetOwnedCounts)
  section("A refresh of the plan as Toolbox does it (every recipe read again)", once, perfRefresh)
  T.Print(string.format("Timing %d recipes and %d ingredients, a call every %.2f s (ms; about %d s more):", #ids,
    #keys, PL.PERF_STEP, math.floor(#run.steps * PL.PERF_STEP + 0.99)))
end

-- One step of the plan's working out: at most one recipe read, in the run's own cache (the planner's refreshes
-- meanwhile keep theirs). True when the plan is whole.
local function perfPlanStep(run)
  local fresh = plFresh
  plFresh = run.fresh
  plBudget = 1
  local short = plShortN
  local ok, plan = pcall(PL.Plan)
  plBudget = nil
  local whole = plShortN == short
  plFresh = fresh
  if not ok then plan = nil end
  return whole, plan
end

local function perfStep()
  local run = plPerf
  if not run then return T.RemovePeriodic(PL.PERF_ID) end
  if not run.steps then
    run.planSteps = run.planSteps + 1
    local t0 = run.clock()
    local whole, plan = perfPlanStep(run)
    local d = run.clock() - t0
    run.planTotal, run.planLongest = run.planTotal + d, math.max(run.planLongest, d)
    if not whole and run.planSteps < PL.PERF_STEPS_MAX then return end
    if not plan then
      perfStop()
      T.Print("The recipe planned isn't in your book any more: plan another.")
      return
    end
    run.steps = {}
    T.Print(string.format("  Working the plan out (a recipe read and the plan's Lua each step; the first reads"
      .. " since the planner's): %d steps, %.1f in all, the longest %.1f", run.planSteps, run.planTotal * 1000,
      run.planLongest * 1000))
    perfQueue(run, plan)
    return
  end
  local step = run.steps[run.at]
  if not step then
    perfStop()
    T.Print("Done timing the crafting planner's calls.")
    return
  end
  run.at = run.at + 1
  local sec = step.sec
  local t0 = run.clock()
  pcall(step.fn, step.x)
  local d = run.clock() - t0
  sec.n, sec.total, sec.longest, sec.left = sec.n + 1, sec.total + d, math.max(sec.longest, d), sec.left - 1
  if sec.left == 0 then
    T.Print(string.format("  %s: %d calls, %.1f in all, the longest %.1f", sec.label, sec.n, sec.total * 1000,
      sec.longest * 1000))
  end
end

function PL.PerfRunning() return plPerf ~= nil end

function PL.PerfStart(clock)
  if plPerf then return false, "Already timing the crafting planner's calls: the lines come in chat." end
  if not clock then return false, "This game client doesn't let add-ons time anything (no os.clock)." end
  if not plRecipeId() then
    return false, "Plan a recipe in the crafting planner first (some I'll craft ticked): the timing"
      .. " uses its recipes and ingredients."
  end
  local run = { clock = clock, at = 1, planSteps = 0, planTotal = 0, planLongest = 0, fresh = {} }
  if not T.RegisterPeriodic(PL.PERF_ID, perfStep, PL.PERF_STEP, true) then
    return false, "The game refused the timing's timer: try again in a moment."
  end
  plPerf = run
  return true, "Timing the crafting planner's game calls, one at a time: working the plan out first, a recipe"
    .. " every " .. string.format("%.2f", PL.PERF_STEP) .. " s. The lines come in chat."
end

-- The rows of `view` for `plan`, in a column added to the body (PL.Refresh, through T.BuildOrDrop).
local function plAddRows(view, plan)
  local children = nil
  if view == "Plan" then children = plPlanRows(plan)
  elseif view == "Shopping list" then children = plShopRows(plan)
  else children = plBuildRows(plan) end
  return plBody:Add(UI.Column{ children = children })
end

-- The market line under the plan (with PL.GetPrices): the plan in gold, its items asked of SotANET when not known.
local function plPriced(name)
  local P = T.Prices
  return P.Average(name), P.Known(name)
end
local function plShowValue(plan, rec)
  if not plEl.value then return end
  local P = T.Prices
  plPricesShown = PL.GetPrices()
  local on = plPricesShown and P ~= nil and plan ~= nil and rec ~= nil
  T.SetVisible(plEl.value, on)
  if not on then return end
  plPriceSeen = P.version
  local results = {}
  for _, res in ipairs(T.List(T.Field(rec, "results"))) do
    local name = T.Field(res, "name")
    if type(name) == "string" then
      results[#results + 1] = { name = name, quantity = plNum(T.Field(res, "quantity")) }
    end
  end
  for _, list in ipairs({ plan.shop, plan.used, results }) do
    for _, it in ipairs(list) do P.Want(it.name) end
  end
  local text = PL.ValueText(PL.Value(plan, results, PL.Remaining(), plPriced), #plan.shop)
  local why = P.StatusLine() or P.LanguageNote()
  T.SetText(plEl.value, why and (text .. "\n" .. why) or text)
end

-- Fills the window from a new plan. `now`: at once (a player's change), else only when something changed and at
-- most every PL.REFRESH_GAP s (PL.Tick).
function PL.Refresh(now)
  plDirty = true
  local inWin = plWin ~= nil and plBody ~= nil
  if not (inWin or PL.GetHud()) then return end
  if not now then
    local shown = inWin and PL.IsShown()
    -- only the HUD shows: not in a fight (the counts catch up after it; review 67)
    if not shown and T.BuffBar and T.BuffBar.InCombatWindow() then return end
    if T.Now() - plAt < PL.Gap(shown) then return end
  end
  plDirty, plAt = false, T.Now()
  plStartRefresh()
  local t0 = T.PerfT()
  local reads = plReads
  local plan = PL.Plan()
  plLastReads = plReads - reads
  T.PerfAdd("planner:the plan", t0)
  D.TraceMark("the plan worked out (" .. plLastReads .. " recipes read)")
  plPlan = plan
  shUpdate(plan)
  D.TraceMark("the Crafting Planner HUD updated")
  if not inWin then
    T.PerfAdd("planner", t0)
    return
  end
  local view = PL.GetView()
  pcall(function()
    plEl.crafts:SetValue(tostring(PL.GetCrafts()))
    plEl.view:SetValue(view)
  end)
  local id = plRecipeId()
  local rec = id and plRecipe(id)
  if not plan or not rec then
    T.SetText(plEl.title, id and "That recipe isn't in your book any more: find another" or
      "Type part of a recipe's name and Find it")
    T.SetText(plEl.result, "")
    plShowValue(nil, nil)
    if plCol then pcall(function() plCol:Destroy() end) end
    plCol, plBodySig, plRows = nil, nil, {}
    T.PerfAdd("planner", t0)
    return
  end
  local yield = 0
  for _, res in ipairs(T.List(T.Field(rec, "results"))) do yield = yield + (plNum(T.Field(res, "quantity")) or 0) end
  T.SetText(plEl.title, tostring(T.Field(rec, "name")) .. " at " .. tostring(T.Field(rec, "station")
    or T.Field(rec, "category")) .. (yield > 0 and (": makes " .. T.FormatNumber(yield * PL.GetCrafts())) or ""))
  T.SetText(plEl.result, PL.PreviewText(PL.Preview(rec, plan.rows)))
  plShowValue(plan, rec)
  D.TraceMark("the title and the preview set")
  local sigParts = { view, tostring(id) }
  if view == "Plan" then
    for _, r in ipairs(plan.rows) do sigParts[#sigParts + 1] = plRowSig(r) end
  elseif view == "Shopping list" then
    for _, s in ipairs(plan.shop) do sigParts[#sigParts + 1] = s.key .. "=" .. s.n end
    if PL.GetPrices() and T.Prices then sigParts[#sigParts + 1] = "$" .. T.Prices.version end
  else
    for _, b in ipairs(plan.build) do sigParts[#sigParts + 1] = b.id .. "=" .. b.crafts end
    for k, n in pairs(plMade) do sigParts[#sigParts + 1] = "m" .. k .. "=" .. n end
  end
  local sig = table.concat(sigParts, ";")
  local tRows, same = T.PerfT(), sig == plBodySig and plCol ~= nil
  if same then
    if view == "Plan" then plUpdateRows(plan) end
  else
    if plCol then pcall(function() plCol:Destroy() end) end
    plCol, plRows = nil, {}
    local ok, col = pcall(T.BuildOrDrop, plAddRows, view, plan)   -- (a refused build's elements go, review 74)
    if ok then
      plCol, plBodySig = col, sig
    else
      plRows, plBodySig = {}, nil
      plDirty = true                    -- the creation cap: tried again at the next tick
    end
  end
  T.PerfAdd(same and "planner:rows set" or "planner:rows built", tRows)
  D.TraceMark(same and "the rows set" or ("the " .. view .. " rows built"))
  T.PerfAdd("planner", t0)
end

-- The search: `pick` (Find, Enter) plans the first match; as you type (owner, 2026-10-15: Enter never reached the
-- field in game, its onChange does, like the settings search) the Recipe list only fills with the matches from
-- PL.MIN_TYPED letters, a single match planned at once.
local function plFind(text, pick)
  text = text or (plEl.find and plEl.find:GetText()) or ""
  local typed = T.Trim(text)
  if not pick and #typed < PL.MIN_TYPED then return end
  local found, n = PL.Find(typed)
  if #found == 0 then
    plMsg(typed == "" and "Type part of a recipe's name first." or "No recipe you know has that in its name.")
    return
  end
  local names = {}
  plMatches = {}
  local auto = pick or #found == 1
  if not auto then names[1] = string.format(PL.PICK_ONE, n) end
  for _, f in ipairs(found) do
    local name = f.name
    if plMatches[name] then name = name .. " (" .. f.id .. ")" end
    names[#names + 1] = name
    plMatches[name] = f.id
  end
  pcall(function()
    T.Window.SetChoices(plEl.recipe, names)
    plEl.recipe:SetValue(names[1])
  end)
  if auto then PL.SetRecipe(found[1].id) end
  plMsg(n > #found and (n .. " recipes match: the first " .. #found .. " are listed; type more of the name.")
    or (#found > 1 and (#found .. " recipes match: pick one in the Recipe list.") or nil))
end

local function plBuild()
  local crafts = {}
  for i, n in ipairs(PL.CRAFTS) do crafts[i] = tostring(n) end
  local function line(children, top)
    return UI.Row{ style = { alignItems = "center", marginTop = top or 4 }, children = children }
  end
  local id = plRecipeId()
  local rec = id and plRecipe(id)
  local first = rec and tostring(T.Field(rec, "name")) or PL.NO_RECIPE
  plMatches = {}
  if rec then plMatches[first] = id end
  plEl = {
    find = T.TextField{ id = "pl_find", text = "", placeholder = "Part of a recipe's name: plate chest...",
      maxLength = 60, style = { flexGrow = 1, flexShrink = 1 },
      tooltip = "Search the recipes you know: the Recipe list fills as you type",
      onChange = function(_, text)
        if PL.debug then T.Print("[plan debug] the search box changed: '" .. tostring(text) .. "'") end
        plFind(text, false)
      end,
      onSubmit = function(_, text)
        if PL.debug then T.Print("[plan debug] Enter in the search box: '" .. tostring(text) .. "'") end
        plFind(text, true)
      end },
    recipe = T.Window.Dropdown(UI, { id = "pl_recipe", choices = { first }, value = first,
      style = { flexGrow = 1, flexShrink = 1 },
      tooltip = "The recipe planned (Find lists the ones matching)",
      onChange = function(_, name)
        local rid = plMatches[name]
        if rid and rid ~= plRecipeId() then PL.SetRecipe(rid) end
      end }),
    crafts = T.Window.Dropdown(UI, { id = "pl_crafts", choices = crafts, value = tostring(PL.GetCrafts()),
      tooltip = "How many times to craft it",
      onChange = function(_, v) PL.SetCrafts(tonumber(v)) end }),
    title = UI.Label{ id = "pl_title", text = "", class = "text", style = { flexGrow = 1, flexShrink = 1,
      whiteSpace = "wrap", marginLeft = 6 } },
    view = T.Window.Dropdown(UI, { id = "pl_view", choices = PL.VIEWS, value = PL.GetView(),
      tooltip = "The slots, what to buy or gather, or the crafts in order by station",
      onChange = function(_, v) PL.SetView(v) end }),
    result = UI.Label{ id = "pl_result", text = "", class = "text", style = { whiteSpace = "wrap" },
      tooltip = "The result's base stats, plus what the picked materials add (an exceptional craft adds more)" },
    msg = UI.Label{ id = "pl_msg", text = "", class = "dim", style = { whiteSpace = "wrap" } },
    value = UI.Label{ id = "pl_value", text = "", class = "text", visible = false, style = { whiteSpace = "wrap" },
      tooltip = PL.VALUE_TIP },
    findGo = UI.Button{ id = "pl_find_go", text = "Find", style = { marginLeft = 4 },
      tooltip = "Plan the first recipe you know with this in its name", onClick = function() plFind(nil, true) end },
    hud = UI.Button{ id = "pl_hud", text = plHudButtonText(),
      tooltip = "A small HUD strip to follow the plan with the planner closed: the shopping list (what you have"
        .. " against what's needed) while you gather, then the build order as you craft",
      onClick = function() PL.SetHud(not PL.GetHud()) end },
    reset = UI.Button{ id = "pl_reset", text = "Reset", style = { marginLeft = 2 },
      tooltip = "Start over: no recipe, 1 craft, no I'll craft ticks, and this recipe's materials back to the"
        .. " first you have enough of", onClick = function() PL.Reset() end },
  }
  plBody = UI.Column{ id = "pl_body", style = { paddingRight = 4 } }
  plWin = UI.Window{
    id = PL.WINDOW_ID, title = "Crafting planner", width = 500, height = 460, minWidth = 380, minHeight = 300,
    x = T.Window.DEFAULT_X, y = T.Window.DEFAULT_Y, escCloses = true,
    style = { paddingLeft = 8, paddingRight = 8, paddingTop = 4, paddingBottom = 6 },
    children = {
      line({ plEl.find, plEl.findGo, plEl.reset }, 0),
      line({ UI.Label{ text = "Recipe", class = "text", style = { marginRight = 6 } }, plEl.recipe }),
      line({ UI.Label{ text = "Crafts", class = "text", style = { marginRight = 6 } }, plEl.crafts, plEl.title }),
      line({ UI.Label{ text = "Show", class = "text", style = { marginRight = 6 } }, plEl.view }),
      UI.Scroll{ style = { flexGrow = 1, marginTop = 4 }, children = { plBody } },
      plEl.result,
      plEl.value,
      plEl.msg,
      line({ plEl.hud }),
    },
  }
end

-- Reset (owner, 2026-10-15): the plan's fields cleared: no recipe, 1 craft, no I'll craft
-- ticks or crafts made, and the recipe's own picks gone. The view is how you plan: kept.
function PL.Reset()
  local id = plRecipeId()
  if id and type(plPrefs.picks) == "table" then plPrefs.picks["r" .. id] = nil end
  plPrefs.recipe, plPrefs.crafts, plPrefs.makes, plPrefs.got = nil, 1, {}, {}
  plBuilt, plMade, plDone, plMatches = {}, {}, {}, {}
  plSave()
  if plEl.find then
    pcall(function()
      plEl.find:SetText("")
      T.Window.SetChoices(plEl.recipe, { PL.NO_RECIPE })
      plEl.recipe:SetValue(PL.NO_RECIPE)
    end)
  end
  PL.Refresh(true)
  plMsg("")
end

function PL.IsShown() return plWin ~= nil and plWin:IsShown() end
function PL.LastPlan() return plPlan end

-- Opens the planner (or closes it when it's open and `text` is empty); `text`: a recipe to find. True when shown.
function PL.Open(text)
  text = T.Trim(text or "")
  if PL.IsShown() and text == "" then
    plWin:Hide()
    return false
  end
  D.TraceStart()
  D.TraceMark("opening the planner")
  if not plWin then
    T.Overlays.DropWindow()               -- it takes turns with Map overlays (the text budget)
    D.PrepareKnown()                    -- the known recipes, indexed in the background (under a second)
    D.TraceMark("the known recipes' indexing started")
    local ok, err = pcall(T.BuildOrDrop, plBuild)     -- (what a refused build made goes, review 74)
    D.TraceMark("the window built")
    if not ok then
      plDrop()
      T.Print("The crafting planner can't open right now; try again in a moment. (" .. tostring(err) .. ")")
      return false
    end
  end
  if not plWin:IsShown() and not plWin:Show() then
    T.Print("The crafting planner can't reopen right now; try again in a few seconds.")
    return false
  end
  D.TraceMark("the window shown")
  plBodySig = nil
  if text ~= "" then
    plFind(text, true)
  else
    PL.Refresh(true)
  end
  D.TraceMark("open")
  return true
end

-- T.ViewsTick: a change since the last refresh shows (at most every PL.REFRESH_GAP s).
function PL.Tick()
  if not (PL.IsShown() or PL.GetHud()) then return end
  if not plDirty and PL.IsShown() and PL.GetPrices() and T.Prices and plPriceSeen ~= T.Prices.version then
    plDirty = true                       -- prices came: the market line and the shopping list's
  end
  if not plDirty and PL.IsShown() and plPricesShown ~= nil and PL.GetPrices() ~= plPricesShown then
    plDirty, plBodySig = true, nil        -- switched on or off another way (the Loot Tracker's values, inherited)
  end
  if plDirty then PL.Refresh(false) end
  shTick()
end

-- Your bags, the table or your recipes changed (ShroudOnInventoryChanged, ShroudOnCraftingStateChanged,
-- ShroudOnRecipesChanged): the plan is worked out again.
function PL.Changed()
  plDirty = true
end

-- ShroudOnRecipesChanged: which recipes make what is found again.
function PL.RecipesChanged()
  plDirty = true
end

-- ShroudOnCraftResults: the crafts made for the build order's "made" counts.
function PL.OnCraftResults(results)
  if not plRecipeId() then return end
  for _, r in ipairs(T.List(results)) do
    local id, n = plNum(T.Field(r, "recipeId")), plNum(T.Field(r, "crafted")) or 0
    if id and n > 0 and (plBuilt[id] or id == plRecipeId()) then plMade[id] = (plMade[id] or 0) + n end
  end
  plDirty = true
end

-- Re-runnable (another character, or a login after the login screen): its own plan and picks, and its own
-- recipes; the window, built for the last one, goes.
function PL.Init()
  if plWin then plDrop() end
  D.ForgetRecipes()                    -- another character knows other recipes
  if plPerf then perfStop() end       -- /toolbox perf recipes: the last character's plan
  local saved = T.ReadSaved(PL.KEY)
  plPrefs = type(saved) == "table" and saved or {}
  -- (book: the recipe book's read, scratch: the From scratch switch; both 1.9.x)
  plPrefs.v, plPrefs.mode, plPrefs.watch, plPrefs.book, plPrefs.scratch = 1, nil, nil, nil, nil
  plFresh, plBuilt, plMade, plDone, plPlan = {}, {}, {}, {}, nil
  plPriceSeen, plPricesShown = nil, nil
  plDirty, plAt = PL.GetHud(), -math.huge   -- the strip's list, worked out at the first tick
  shEl, shState, shDoneAt = {}, shFresh(), nil
  local order = T.Hud.ORDER
  local listed = false
  for _, k in ipairs(order) do if k == PL.HUD_KEY then listed = true end end
  if not listed then table.insert(order, #order, PL.HUD_KEY) end   -- before the target, built last
  T.Hud.NAMES[PL.HUD_KEY] = PL.HUD_NAME
  T.Hud.Register(PL.HUD_KEY, SH)
end

T.Backup.OTHER_KEYS[#T.Backup.OTHER_KEYS + 1] = PL.KEY

-- ---------------------------------------------------------------------------
-- The farming probe (Toolbox.Farm, FA; owner, 2026-12-01, FUTURE.md's farmer's helper, step 1): /toolbox farm probe
-- reads what the game says is under the mouse (ShroudGetKindUnderMouse / NameUnderMouse / DescriptionUnderMouse /
-- IdUnderMouse) every FA.EVERY s for FA.SECONDS s (or as asked, at most FA.MAX_SECONDS) and prints each new reading
-- in chat: hover your crops one after another. If a planted crop's tooltip names its growth or water, a watering
-- tracker can fill itself in on hover. On API 51 the readings also go to farm-probe.json in the data folder, whole,
-- for the owner to send. Nothing is saved otherwise; no element is built.
-- Planting (owner, 2026-12-01: the API has no planting event): while probing, the bags are read at each
-- ShroudOnInventoryChanged and every count that moved is printed with its itemClass / itemType (API 52: does a seed say
-- "Seed"?), and ShroudOnDecoPlacementStarted (API 53) is printed (does planting count as placing?). Every reading
-- carries where you stood (the API gives no plant's position).
-- ---------------------------------------------------------------------------
local FA = {}
Toolbox.Farm = FA
FA.EVERY, FA.SECONDS, FA.MAX_SECONDS = 0.5, 120, 600
FA.CHAT_MAX = 300                      -- characters of a description in chat (the file has it whole)
FA.KEEP = 100                          -- readings kept for the file
local FA_PERIODIC = "toolbox_farm_probe"
local probe = nil                      -- while probing: { untilAt, last = signature, list = readings, bags = counts }

local function under(fn)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn)
  if ok then return v end
  return nil
end

-- What's under the mouse now: { kind, name, text, id }, or nil when nothing (or only the UI) is.
function FA.Read()
  local kind = under(ShroudGetKindUnderMouse)
  if type(kind) ~= "string" or kind == "none" or kind == "ui" then return nil end
  local name, text, id = under(ShroudGetNameUnderMouse), under(ShroudGetDescriptionUnderMouse),
    under(ShroudGetIdUnderMouse)
  return { kind = kind, name = type(name) == "string" and name or "", text = type(text) == "string" and text or "",
           id = type(id) == "number" and id or -1 }
end

-- A reading as one chat line (pure): "object 'Carrot Plant' (id 12): Carrot Plant / Needs water / 18h left".
-- The game can send a crop's whole tooltip as its name too (seen 2026-12-01): one line each, the name's first only.
-- Where you stand, whole metres ("(2014, 30, -3016)"), or "".
local function here()
  local x, y, z = ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ
  if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return "" end
  return string.format("(%d, %d, %d)", math.floor(x + 0.5), math.floor(y + 0.5), math.floor(z + 0.5))
end

local function keep(r)
  if #probe.list < FA.KEEP then
    r.at, r.where = T.ClockText(), here()
    probe.list[#probe.list + 1] = r
  end
end

-- The bags: name -> { n, class, type } (API 52's itemClass / itemType when given).
function FA.ReadBags()
  local out = {}
  local ok, list = pcall(ShroudGetInventoryItems)
  if not ok then return out end
  for _, it in ipairs(T.List(list)) do
    local name, n = T.Field(it, "name"), T.Field(it, "quantity")
    if type(name) == "string" and type(n) == "number" then
      local e = out[name] or { n = 0, class = T.Field(it, "itemClass"), type = T.Field(it, "itemType") }
      e.n = e.n + n
      out[name] = e
    end
  end
  return out
end

-- The counts that moved between two reads (pure): { { name, from, to, class, type } }, by name.
function FA.BagChanges(before, after)
  local out = {}
  for name, a in pairs(after) do
    local b = before[name]
    if not b or b.n ~= a.n then out[#out + 1] = { name = name, from = b and b.n or 0, to = a.n, class = a.class,
                                                type = a.type } end
  end
  for name, b in pairs(before) do
    if not after[name] then out[#out + 1] = { name = name, from = b.n, to = 0, class = b.class, type = b.type } end
  end
  table.sort(out, function(x, y) return x.name < y.name end)
  return out
end

FA.BAG_LINES = 6                       -- bag changes printed at once (the rest counted)
function FA.OnInventory()
  if not probe then return end
  local now = FA.ReadBags()
  local changes = FA.BagChanges(probe.bags or now, now)
  probe.bags = now
  for i, c in ipairs(changes) do
    if i > FA.BAG_LINES then
      T.Print("Bags: and " .. (#changes - FA.BAG_LINES) .. " more.")
      break
    end
    T.Print("Bags: " .. c.name .. " " .. math.floor(c.from) .. " -> " .. math.floor(c.to) .. " [class "
      .. tostring(c.class or "none") .. ", kind " .. tostring(c.type or "none") .. "] at " .. here())
    keep({ kind = "bags", name = c.name, from = c.from, to = c.to, class = c.class, type = c.type })
  end
end

function FA.OnDecoPlacement(info)
  if not probe then return end
  local name, key = T.Field(info, "name"), T.Field(info, "key")
  T.Print("Placing a decoration: " .. tostring(name) .. " (" .. tostring(key) .. ") at " .. here())
  keep({ kind = "placing", name = type(name) == "string" and name or "", key = type(key) == "string" and key or "" })
end

function FA.Line(r)
  local text = r.text:gsub("\r", ""):gsub("\n", " / ")
  if #text > FA.CHAT_MAX then text = text:sub(1, FA.CHAT_MAX) .. "..." end
  local name = r.name:match("^[^\r\n]*") or ""
  return r.kind .. " '" .. name .. "'" .. (r.id ~= -1 and (" (id " .. math.floor(r.id) .. ")") or "") .. ": " .. text
end

local function writeFile()
  if not (probe and #probe.list > 0) then return end
  local scene = T.SceneName()
  local _, date = T.Today()
  local ok, why = T.Data.Write("farm-probe.json", { toolbox = "farm_probe", v = 1, date = date, scene = scene,
    readings = probe.list })
  if ok then
    T.Print(T.Data.WrittenNote("farm-probe.json") .. ": " .. #probe.list .. " readings.")
  else
    T.Print("Couldn't save the readings: " .. T.Data.Why(why) .. ".")
  end
end

function FA.Stop(quiet)
  if not probe then return false end
  T.RemovePeriodic(FA_PERIODIC)
  writeFile()
  if not quiet then T.Print("Farm probe: stopped (" .. #probe.list .. " readings).") end
  probe = nil
  return true
end

function FA.Tick()
  if not probe then return end
  if T.Now() >= probe.untilAt then
    FA.Stop()
    return
  end
  local r = FA.Read()
  if not r then return end
  local sig = r.kind .. "|" .. r.id .. "|" .. r.name .. "|" .. r.text
  if sig == probe.last then return end
  probe.last = sig
  T.Print("Under the mouse: " .. FA.Line(r) .. " (you at " .. here() .. ")")
  keep(r)
end

function FA.Start(seconds)
  if probe then FA.Stop(true) end
  local s = math.max(5, math.min(FA.MAX_SECONDS, math.floor(seconds or FA.SECONDS)))
  probe = { untilAt = T.Now() + s, last = nil, list = {} }
  probe.bags = FA.ReadBags()                         -- the baseline: what's in the bags now
  T.RegisterPeriodic(FA_PERIODIC, FA.Tick, FA.EVERY, true)
  T.Print("Farm probe: for " .. s .. " seconds, chat shows what the game says about whatever is under your mouse."
    .. " Hover your crops, planted and watered or not, one at a time; plant a seed and water it: chat shows what"
    .. " leaves your bags. /" .. T.commands[1] .. " farm probe stop ends"
    .. " it; the readings are then saved to farm-probe.json in Toolbox's data folder.")
  return true
end

function FA.IsProbing() return probe ~= nil end

-- ---------------------------------------------------------------------------
-- The farm tracker (owner, 2026-12-01, for 1.13.0; FUTURE.md: what the probe found, and the decisions): your crops,
-- ACCOUNT-wide (any character tends the same lot), saved var "farm" (account scope): { v = 2, on = bool (default
-- true), lead = minutes (FA.LEADS; default 5), x, y (the window), hud, hx, hy, shade (the Farm HUD), nextId, plants =
-- BATCHES { { id, plant, raw, scene, x, y, z (one of its spots), n = plants, spots = "planter:0,2-5;planter:1",
-- stage = "sprout"/"plant"/"mature", water = "needs"/"watered" or nil, due = clock (the soonest watering) or nil,
-- ripe = clock (the soonest grown) or nil, rate, paused, told = the due last told, toldReady } }, planters = {
-- [scene id] = "planter x y z;..." } }. Clock = T.Clock() (os.time): no clock, no tracker.
-- Batches (owner, 2026-12-11: large farmers have 10,000+ plants across lots and towns; bulk planting, watering and
-- harvesting): the plants of one kind in one scene, in the same stage and water state, whose watering and ripe times
-- are within FA.BATCH_SECONDS of the batch's first are one record, holding their spots packed as text. A batch shows
-- its soonest times (a reminder is never late). 1.13.0 / 2.0.0 kept one record a plant (`crop` = the spot), at most
-- 150: v = 1 is grouped at the first start (FA.Init). While you're in a scene its batches are unpacked into one entry a
-- spot (`faCur`, memory only), readings update the entries, and the kinds that changed are grouped again (FB.regroup).
-- How it learns (API 59, owner 2026-12-07): the game lists the planting spots near you (ShroudGetCrops: an id the same
-- every session, the stage, needs water, seconds to the next watering and to ripe, in every language): FA.ReadCrops
-- every FA.CROPS_EVERY s (the periodic's own period) while in a scene with your planters or a player town / basement,
-- out to your farthest planter there (FA.CropRadius), the full FA.CROPS_RADIUS every FA.CROPS_FULL_EVERY s. It lists
-- EVERY planter in range, a neighbor's too, with no owner, so a planter is yours (at most FA.PLANTERS_MAX) once you
-- plant in or water one of its spots within FA.NEAR m (two readings apart: a spot first seen is no change), or Add
-- planters near me (FA.AddNear, FA.ADD_NEAR m). A spot read empty, or a planter of yours not listed while well in
-- range (it was picked up), drops its plants; Forget gives up the planters too.
-- Telling: the "farm" notification source (docs.lua): water due (FA lead minutes early), ready to harvest, and once a
-- session what came due while away; the Farm window (FA.Open). Not saved per change: FA.SAVE_EVERY s, and
-- T.SavePrefs.
-- ---------------------------------------------------------------------------
FA.KEY = "farm"
FA.FORMAT = 2                   -- the saved form: 2 = batches (2.1.0); 1 = a record a plant (2.0.0)
FA.BATCH_SECONDS = 60           -- plants whose watering and ripe times are this close share a batch (owner)
FA.SAVE_EVERY = 10
FA.CHECK_EVERY = 5              -- seconds between due checks
FA.LEADS = { { 0, "When it's due" }, { 5, "5 minutes before" }, { 15, "15 minutes before" },
             { 30, "30 minutes before" } }
FA.ROWS = 12                    -- the window's rows (a fixed pool: 4 elements each, the element budget)
FA.WINDOW_ID = "toolbox_farm"
FA.CONFIRM = 5
FA.STAGES = { sprout = "sprout", plant = "growing", mature = "ready" }
FA.CROPS_EVERY = 5              -- seconds between crop readings
FA.CROPS_RADIUS = 60            -- metres of the full reading where you have planters (the game's default)
FA.CROPS_FULL_EVERY = 60        -- seconds between full readings; between them only out to your farthest planter
FA.CROPS_MARGIN = 15            -- metres read past your farthest planter
FA.CROPS_LISTED = 1000          -- the most spots one reading lists (nearest first): past it, the reach is the last's
FA.GONE_INSIDE = 5              -- metres inside the reach: a planter of yours not listed there was picked up
FA.NEAR = 8                     -- metres: a spot you plant in or water this close is yours
FA.ADD_NEAR = 10                -- metres: Add planters near me
FA.PLANTERS_MAX = 3000          -- planters followed, every scene together (about 30 bytes each saved)
FA.MOVED = 2                    -- metres a planter's kept place may be off before it is saved again
FA.RATE_SLACK = 0.01            -- a growth rate this share off the one kept is the same (no save for a wobble)
FA.CROP_STAGES = { sprout = "sprout", growing = "plant", mature = "mature" }
local FB = {}                   -- the batches' helpers (one local: the file's 200)
local function faFresh() return { on = true, lead = 5, plants = {}, nextId = 1, planters = {} } end
local faPrefs = faFresh()       -- planters in memory: { [scene id] = { [planter] = { x, y, z } or {} } }
local faPlanterCount = 0
local faPacked = {}             -- scene id -> its planters packed as saved (remade when they change)
local faCur = { raw = nil, entries = nil }   -- the scene being read: its batches unpacked, spot id -> entry
local faFullWarned = false      -- FA.PLANTERS_MAX told once a session
local faDirty, faSavedAt, faCheckedAt = false, -math.huge, -math.huge
local faNotes = { n = 0, list = {} }    -- the notification queue (transient)
local faSummed = nil            -- the character the login summary was told for
local faPrev = { raw = nil, spots = {}, listed = {} }  -- the last reading's spots near you: id -> { at, planted, ... }
local faCropsAt = -math.huge
local faFullAt = -math.huge     -- the last full (FA.CROPS_RADIUS) reading
local faFullRaw = nil           -- ... and its scene (a new scene starts with one)
local faAddNear = false         -- Add planters near me asked: the next reading adopts

local function faClock() return T.Clock() end
function FA.Has() return faClock() ~= nil end
function FA.GetOn() return faPrefs.on ~= false end
function FA.Plants() return faPrefs.plants end   -- the batches
function FA.PlantCount()
  local n = 0
  for _, b in ipairs(faPrefs.plants) do n = n + (b.n or 1) end
  return n
end
function FA.PlanterCount() return faPlanterCount end

local function faScene()
  local okR, raw = pcall(T.SceneRaw)
  local okS, scene = pcall(T.SceneName)
  return (okR and type(raw) == "string") and raw or "", (okS and type(scene) == "string") and scene or ""
end

-- ---------------------------------------------------------------------------
-- Batches: spots packed as text, entries, grouping
-- ---------------------------------------------------------------------------

-- "planter:0,2-5;planter2:1" from entries (each with planter, slot). Pure.
function FB.slotSort(a, b) return a < b end
function FA.PackSpots(list)
  local by, order = {}, {}
  for _, e in ipairs(list) do
    local s = by[e.planter]
    if not s then
      s = {}
      by[e.planter], order[#order + 1] = s, e.planter
    end
    s[#s + 1] = e.slot
  end
  table.sort(order)
  local parts = {}
  for _, planter in ipairs(order) do
    local slots = by[planter]
    table.sort(slots, FB.slotSort)
    local ranges, i = {}, 1
    while i <= #slots do
      local j = i
      while j < #slots and slots[j + 1] == slots[j] + 1 do j = j + 1 end
      ranges[#ranges + 1] = (j > i) and (slots[i] .. "-" .. slots[j]) or tostring(slots[i])
      i = j + 1
    end
    parts[#parts + 1] = planter .. ":" .. table.concat(ranges, ",")
  end
  return table.concat(parts, ";")
end

-- Calls fn(planter, slot) for each spot of a packed text. Pure.
function FA.EachSpot(packed, fn)
  if type(packed) ~= "string" then return end
  for part in packed:gmatch("[^;]+") do
    local colon = part:find(":", 1, true)
    if colon and colon > 1 then
      local planter = part:sub(1, colon - 1)
      for run in part:sub(colon + 1):gmatch("[^,]+") do
        local dash = run:find("-", 1, true)
        local a = tonumber(dash and run:sub(1, dash - 1) or run)
        local b = dash and tonumber(run:sub(dash + 1)) or a
        if a and b and b >= a and b - a < 10000 then
          for slot = math.floor(a), math.floor(b) do fn(planter, slot) end
        end
      end
    end
  end
end

-- The grouping key: plants that may share a batch.
function FB.key(plant, stage, water, paused, rate)
  return tostring(plant):lower() .. "|" .. tostring(stage) .. "|" .. (water or "") .. "|" .. (paused and "p" or "")
    .. "|" .. (rate and string.format("%.2f", rate) or "")
end
function FB.keyOf(r) return FB.key(r.plant, r.stage, r.water, r.paused, r.rate) end

function FB.near(a, b)
  if a == nil or b == nil then return a == b end
  return math.abs(a - b) <= FA.BATCH_SECONDS
end
-- Told for its watering: the due told is this one's (the times shift by a second or so a reading).
local function faToldNear(r) return r.told ~= nil and r.due ~= nil and FB.near(r.told, r.due) end
FA.ToldFor = faToldNear

-- A scene's batches unpacked: spot id -> { id, planter, slot, plant, stage, water, due, ripe, rate, paused, told,
-- toldReady, x, y, z, b = its batch }.
function FB.expand(raw)
  local entries = {}
  for _, b in ipairs(faPrefs.plants) do
    if b.raw == raw then
      FA.EachSpot(b.spots, function(planter, slot)
        local id = planter .. ":" .. slot
        entries[id] = { id = id, planter = planter, slot = slot, plant = b.plant, stage = b.stage, water = b.water,
                        due = b.due, ripe = b.ripe, rate = b.rate, paused = b.paused, told = b.told,
                        toldReady = b.toldReady, x = b.x, y = b.y, z = b.z, b = b }
      end)
    end
  end
  return entries
end

function FB.entries(raw)
  if faCur.raw ~= raw or not faCur.entries then faCur = { raw = raw, entries = FB.expand(raw) } end
  return faCur.entries
end

function FB.timeOrder(field)
  return function(a, b)
    local x, y = a[field] or -1, b[field] or -1
    if x ~= y then return x < y end
    return a.id < b.id
  end
end
FB.byDue, FB.byRipe = FB.timeOrder("due"), FB.timeOrder("ripe")

-- Runs of a sorted list whose `field` is within FA.BATCH_SECONDS of the run's first. Pure.
function FB.runs(list, field)
  local out, cur = {}, nil
  for _, e in ipairs(list) do
    if not cur or not FB.near(e[field], cur[1][field]) then
      cur = {}
      out[#out + 1] = cur
    end
    cur[#cur + 1] = e
  end
  return out
end

function FB.batchOf(list, raw, scene)
  local first = list[1]
  local b = { id = faPrefs.nextId, plant = first.plant, raw = raw, scene = scene, x = first.x, y = first.y,
              z = first.z, n = #list, spots = FA.PackSpots(list), stage = first.stage, water = first.water,
              rate = first.rate, paused = first.paused }
  faPrefs.nextId = faPrefs.nextId + 1
  local told, ready = true, true
  for _, e in ipairs(list) do
    if e.due and (b.due == nil or e.due < b.due) then b.due = e.due end
    if e.ripe and (b.ripe == nil or e.ripe < b.ripe) then b.ripe = e.ripe end
    if not faToldNear(e) then told = false end
    if not e.toldReady then ready = false end
  end
  if told and b.due then b.told = b.due end
  if ready and b.stage == "mature" then b.toldReady = true end
  for _, e in ipairs(list) do e.b = b end
  return b
end

-- Groups again the entries of scene `raw` whose key is in `keys` (the kinds that changed): their old batches go, new
-- ones come. A batch's told marks (DueGroups, the summary) reach its entries first.
function FB.regroup(raw, scene, entries, keys)
  local kept = {}
  for _, b in ipairs(faPrefs.plants) do
    if b.raw ~= raw or not keys[FB.keyOf(b)] then
      kept[#kept + 1] = b
    elseif scene == "" then
      scene = b.scene or ""
    end
  end
  local byKey, order = {}, {}
  for _, e in pairs(entries) do
    local k = FB.keyOf(e)
    if keys[k] then
      local b = e.b
      if b then
        if b.told and (e.told == nil or b.told > e.told) then e.told = b.told end
        if b.toldReady and e.stage == "mature" then e.toldReady = true end
      end
      local list = byKey[k]
      if not list then
        list = {}
        byKey[k], order[#order + 1] = list, k
      end
      list[#list + 1] = e
    end
  end
  table.sort(order)
  for _, k in ipairs(order) do
    local list = byKey[k]
    table.sort(list, FB.byDue)
    for _, run in ipairs(FB.runs(list, "due")) do
      table.sort(run, FB.byRipe)
      for _, batch in ipairs(FB.runs(run, "ripe")) do kept[#kept + 1] = FB.batchOf(batch, raw, scene) end
    end
  end
  faPrefs.plants = kept
  faDirty = true
end

-- Every kind in a scene grouped again (a conversion, Forget).
function FB.regroupAll(raw, scene, entries)
  local keys = {}
  for _, b in ipairs(faPrefs.plants) do if b.raw == raw then keys[FB.keyOf(b)] = true end end
  for _, e in pairs(entries) do keys[FB.keyOf(e)] = true end
  FB.regroup(raw, scene, entries, keys)
end

-- ---------------------------------------------------------------------------
-- Planters: { [scene id] = { [planter] = { x, y, z } } }, saved packed a scene at a time: "planter x y z;...", sorted.
-- A saved batch names a planter by its place in that list ("3:0-3"), not its 12-character id (10,000 plants on 2,500
-- planters: 105 KB with the ids twice).
-- ---------------------------------------------------------------------------
-- { text, index = { [planter] = "n" } }
function FB.packPlanters(list)
  local ids = {}
  for planter in pairs(list) do ids[#ids + 1] = planter end
  table.sort(ids)
  local parts, index = {}, {}
  for i, planter in ipairs(ids) do
    local p = list[planter]
    parts[i] = (p.x and (planter .. " " .. p.x .. " " .. p.y .. " " .. p.z)) or planter
    index[planter] = tostring(i)
  end
  return { text = table.concat(parts, ";"), index = index }
end

-- The planters, how many, and { ["n"] = planter } (their places in the text).
function FB.unpackPlanters(text)
  local list, n, byIndex = {}, 0, {}
  if type(text) ~= "string" then return list, n, byIndex end
  for part in text:gmatch("[^;]+") do
    local w = {}
    for word in part:gmatch("%S+") do w[#w + 1] = word end
    if w[1] then
      local x, y, z = tonumber(w[2]), tonumber(w[3]), tonumber(w[4])
      list[w[1]] = (x and y and z) and { x = x, y = y, z = z } or {}
      n = n + 1
      byIndex[tostring(n)] = w[1]
    end
  end
  return list, n, byIndex
end

-- A packed spots text with each part's planter renamed through `map` (planter -> index, or back); a part whose
-- planter isn't in it is left out. Pure.
function FB.renameSpots(text, map)
  local parts = {}
  for part in tostring(text):gmatch("[^;]+") do
    local colon = part:find(":", 1, true)
    local to = colon and map[part:sub(1, colon - 1)]
    if to then parts[#parts + 1] = to .. part:sub(colon) end
  end
  return table.concat(parts, ";")
end

function FB.plantersChanged(raw)
  faPacked[raw] = nil
  faDirty = true
end

local function faSave()
  faDirty, faSavedAt = false, T.Now()
  local out = {}
  for k, v in pairs(faPrefs) do out[k] = v end
  out.v = FA.FORMAT
  out.planters, out.plants = {}, {}
  for raw, list in pairs(faPrefs.planters) do
    if next(list) then
      faPacked[raw] = faPacked[raw] or FB.packPlanters(list)
      out.planters[raw] = faPacked[raw].text
    end
  end
  for i, b in ipairs(faPrefs.plants) do
    local packed = faPacked[b.raw]
    if packed and (b.savedFor ~= packed or b.savedOf ~= b.spots) then   -- (kept until the planters change)
      b.savedFor, b.savedOf, b.saved = packed, b.spots, FB.renameSpots(b.spots, packed.index)
    end
    local copy = {}
    for k, v in pairs(b) do
      if k ~= "savedFor" and k ~= "savedOf" and k ~= "saved" then copy[k] = v end
    end
    copy.spots = packed and b.saved or ""
    out.plants[i] = copy
  end
  return T.SetSavedVar(FA.KEY, T.ForSaving(out), "account")
end
function FA.SaveNow() if faDirty then faSave() end end

-- Where to read the crops: a scene with your planters, or a player town or basement (a lot, a home), read from the
-- scene's info at most every FA.TOWN_EVERY s (its own reading: the auto map's is kept once a scene).
FA.TOWN_EVERY = 10
local faTown = { raw = nil, at = -math.huge, yes = false }
local function faPlantersIn(raw)
  local list = faPrefs.planters[raw]
  return list ~= nil and next(list) ~= nil
end

local function faWatching()
  if not (FA.GetOn() and FA.Has()) then return false end
  local raw = faScene()
  if raw == "" then return false end
  if faPlantersIn(raw) then return true end
  local now = T.Now()
  if faTown.raw ~= raw or now - faTown.at >= FA.TOWN_EVERY then
    local ok, info = pcall(ShroudGetSceneInfo)
    faTown.raw, faTown.at = raw, now
    faTown.yes = ok and info ~= nil and (T.Field(info, "isPot") == true or T.Field(info, "isBasement") == true)
  end
  return faTown.yes
end

function FA.Watch()
  if FA.IsProbing() then return end                      -- (the probe reads under the mouse)
  if not faWatching() then return end
  if T.Now() - faCropsAt >= FA.CROPS_EVERY - 1 then FA.ReadCrops() end   -- (Add near may have just read)
end

-- ---------------------------------------------------------------------------
-- The crop reading
-- ---------------------------------------------------------------------------
local function faDist(ax, ay, az, bx, by, bz)
  local dx, dy, dz = ax - bx, ay - by, az - bz
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function faAdopt(planter, raw)
  local list = faPrefs.planters[raw]
  if list and list[planter] then return false end
  if faPlanterCount >= FA.PLANTERS_MAX then
    if not faFullWarned then
      faFullWarned = true
      T.Print("Farm: Toolbox follows at most " .. FA.PLANTERS_MAX .. " planters; Forget plants you no longer tend"
        .. " (the Farm window) to follow new ones.")
    end
    return false
  end
  if not list then
    list = {}
    faPrefs.planters[raw] = list
  end
  list[planter] = {}
  faPlanterCount = faPlanterCount + 1
  FB.plantersChanged(raw)
  return true
end

-- Two readings apart by more than `slack` (or one missing): a change worth saving. A due or ripe time moves by a
-- second or so each reading, and the growth rate may wobble (FA.RATE_SLACK): each would save the account file.
local function faMoved(a, b, slack) return (a == nil) ~= (b == nil) or (a ~= nil and math.abs(a - b) > slack) end

-- A spot's reading onto its entry; true when something kept changed. `now` = clock.
local function faApplySpot(r, c, now)
  local stage = FA.CROP_STAGES[c.stage] or "plant"
  local water, due = nil, nil
  if stage ~= "mature" then
    if c.needsWater == true then
      water = "needs"
      due = (r.due ~= nil and r.due <= now) and r.due or now
    else
      water = c.watered == true and "watered" or nil
      if type(c.nextWaterIn) == "number" then due = now + c.nextWaterIn end
    end
  end
  local ripe = (type(c.matureIn) == "number" and c.matureIn > 0) and (now + c.matureIn) or nil
  local rate = type(c.growthRate) == "number" and c.growthRate or nil
  local paused = c.paused == true or nil
  local rateMoved = faMoved(r.rate, rate, FA.RATE_SLACK * math.max(rate or 0, r.rate or 0))
  local diff = r.stage ~= stage or r.water ~= water or faMoved(r.due, due, 60) or faMoved(r.ripe, ripe, 60)
    or rateMoved or r.paused ~= paused
  if faMoved(r.due, due, 60) then r.due = due end
  if faMoved(r.ripe, ripe, 60) then r.ripe = ripe end
  if rateMoved then r.rate = rate end
  r.stage, r.water, r.paused = stage, water, paused
  if stage ~= "mature" then r.toldReady = nil end
  return diff
end

function FB.slotOf(c)
  if type(c.slot) == "number" then return math.floor(c.slot) end
  local colon = c.id:find(":", 1, true)
  return colon and tonumber(c.id:sub(colon + 1)) or nil
end

-- One reading: adopts what you planted in or watered near you, then follows your planters' spots. `rows` =
-- ShroudGetCrops' list, `raw`/`scene` where you are, `x, y, z` you, `radius` what was read, `now` the clock.
function FA.ApplyCrops(rows, raw, scene, x, y, z, radius, now)
  local tnow = T.Now()
  if faPrev.raw ~= raw then faPrev = { raw = raw, spots = {}, listed = {} } end
  local prev = faPrev.spots                              -- (kept in place, stamped `at`: no garbage a reading)
  local added, sown = 0, nil                             -- sown: spots near you planted since the last reading
  local reach = radius
  for _, c in ipairs(rows) do
    if type(c) == "table" and type(c.id) == "string" and type(c.planter) == "string" and type(c.x) == "number"
        and type(c.y) == "number" and type(c.z) == "number" then
      local planted = c.stage ~= "empty"
      local d = faDist(c.x, c.y, c.z, x, y, z)
      if d <= FA.NEAR or (faAddNear and d <= FA.ADD_NEAR) then
        local was = prev[c.id]
        local byYou = was and tnow - was.at <= 3 * FA.CROPS_EVERY
          and ((planted and not was.planted) or (c.watered == true and not was.watered))
        if (byYou or (faAddNear and d <= FA.ADD_NEAR)) and faAdopt(c.planter, raw) then added = added + 1 end
        if was then
          if planted and not was.planted then
            sown = sown or {}
            sown[c.id] = true
          end
          was.at, was.planted, was.watered = tnow, planted, c.watered == true
        else
          prev[c.id] = { at = tnow, planted = planted, watered = c.watered == true }
        end
      end
      if #rows >= FA.CROPS_LISTED then reach = math.min(reach, d) end   -- (nearest first: the last listed)
    end
  end
  for id, was in pairs(prev) do
    if was.at ~= tnow then prev[id] = nil end          -- not near you in this reading
  end
  if faAddNear then faAddNear = false end
  local own = faPrefs.planters[raw]
  if not own then return added end
  local entries = FB.entries(raw)
  local keys, touched, listed, plantedNow = {}, false, faPrev.listed, {}   -- listed[planter] = this reading's tnow
  for _, c in ipairs(rows) do
    local p = type(c) == "table" and type(c.id) == "string" and type(c.planter) == "string" and own[c.planter]
    local slot = p and FB.slotOf(c)
    if slot and type(c.x) == "number" and type(c.y) == "number" and type(c.z) == "number" then
      listed[c.planter] = tnow
      local px, py, pz = math.floor(c.x + 0.5), math.floor(c.y + 0.5), math.floor(c.z + 0.5)
      if not p.x or faDist(p.x, p.y, p.z, px, py, pz) > FA.MOVED then
        p.x, p.y, p.z = px, py, pz
        FB.plantersChanged(raw)
      end
      local e = entries[c.id]
      if c.stage == "empty" then
        if e then                                          -- harvested or dug up
          if e.stage == "mature" then FB.harvested(e.plant, tnow) end
          keys[FB.keyOf(e)], entries[c.id], touched = true, nil, true
        end
      else
        local name = type(c.name) == "string" and c.name ~= "" and c.name or "Crop"
        if e and e.stage == "mature" and (c.stage ~= "mature" or e.plant:lower() ~= name:lower()) then
          FB.harvested(e.plant, tnow)                      -- harvested and planted again between two readings
        end
        if e and e.plant:lower() ~= name:lower() then      -- another crop in that spot
          keys[FB.keyOf(e)], e = true, nil
        end
        local isNew = e == nil
        if isNew then
          e = { id = c.id, planter = c.planter, slot = slot, plant = name }
          entries[c.id] = e
          if sown and sown[c.id] then plantedNow[name] = (plantedNow[name] or 0) + 1 end
        end
        e.x, e.y, e.z = px, py, pz
        e.cx, e.cy, e.cz = c.x, c.y, c.z                   -- (the exact place, memory only: Find dry plants)
        local stage, water, paused, rate = e.stage, e.water, e.paused, e.rate   -- (its key built only on a change)
        if faApplySpot(e, c, now) or isNew then
          if not isNew then keys[FB.key(e.plant, stage, water, paused, rate)] = true end
          keys[FB.keyOf(e)], touched = true, true
        end
        if isNew and e.water == "needs" then e.told = e.due end   -- you're there: no reminder for this one
      end
    end
  end
  -- a planter of yours not listed well inside what was read: picked up, its plants gone
  for planter, p in pairs(own) do
    if listed[planter] ~= tnow and p.x and faDist(p.x, p.y, p.z, x, y, z) <= reach - FA.GONE_INSIDE then
      own[planter], listed[planter] = nil, nil
      faPlanterCount = faPlanterCount - 1
      FB.plantersChanged(raw)
      for id, e in pairs(entries) do
        if e.planter == planter then keys[FB.keyOf(e)], entries[id], touched = true, nil, true end
      end
    end
  end
  if touched then FB.regroup(raw, scene, entries, keys) end
  FB.lastRead = tnow
  local names = {}
  for name in pairs(plantedNow) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local n = plantedNow[name]
    T.Print("Farm: planted " .. (n > 1 and (n .. " ") or "") .. name .. (scene ~= "" and (" (" .. scene .. ")") or "")
      .. ".")
  end
  return added
end

-- How far to read (pure): a scene with nothing of yours, FA.NEAR m (Add planters near me: FA.ADD_NEAR); else the
-- full FA.CROPS_RADIUS every FA.CROPS_FULL_EVERY s (`full`), and between, out to your farthest planter there plus
-- FA.CROPS_MARGIN (a busy town lists hundreds of neighbors' spots: each a table the game builds and Toolbox walks).
-- `planters` = the scene's { [planter] = { x, y, z } }.
function FA.CropRadius(planters, x, y, z, mine, full, addNear)
  local least = addNear and FA.ADD_NEAR or FA.NEAR
  if not mine then return least end
  if full then return FA.CROPS_RADIUS end
  local far = 0
  for _, p in pairs(planters or {}) do
    if type(p.x) == "number" then far = math.max(far, faDist(p.x, p.y, p.z, x, y, z)) end
  end
  if far == 0 then return FA.CROPS_RADIUS end             -- (places not known yet: a full reading learns them)
  return math.min(FA.CROPS_RADIUS, math.max(least, math.ceil(far + FA.CROPS_MARGIN)))
end

function FA.ReadCrops()
  local tnow = T.Now()
  faCropsAt = tnow
  local now = faClock()
  local x, y, z = ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ
  if not now or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
  local raw, scene = faScene()
  if raw == "" then return nil end
  local mine = faPlantersIn(raw)
  local full = mine and (tnow - faFullAt >= FA.CROPS_FULL_EVERY or faFullRaw ~= raw)
  local radius = FA.CropRadius(faPrefs.planters[raw], x, y, z, mine, full, faAddNear)
  if full then faFullAt, faFullRaw = tnow, raw end
  local ok, rows = pcall(ShroudGetCrops, radius)
  if not ok or type(rows) ~= "table" then return nil end
  local added = FA.ApplyCrops(rows, raw, scene, x, y, z, radius, now)
  if FB.dry.on then FA.DryAfterReading() end
  return added
end

-- Add planters near me (the window's button, /toolbox farm add): every planter with a spot within FA.ADD_NEAR m.
function FA.AddNear()
  faAddNear = true
  local added = FA.ReadCrops()
  faAddNear = false
  if added == nil then
    T.Print("Farm: the game didn't list the crops right now; try again in a moment.")
    return 0
  end
  if added > 0 then FA.SaveNow() end
  T.Print(added > 0 and ("Farm: added " .. added .. (added == 1 and " planter" or " planters") .. " near you.")
    or ("Farm: no new planter within " .. FA.ADD_NEAR .. " m of you."))
  FA.Refresh(true)
  return added
end

-- ---------------------------------------------------------------------------
-- Telling: what's due (pure), the notification queue, the summary
-- ---------------------------------------------------------------------------

-- "2h 10m", "45m", "3d 4h" (whole minutes; "now" under one). Pure.
function FA.Left(seconds)
  local m = math.floor(math.max(0, seconds) / 60)
  if m < 1 then return "now" end
  if m < 60 then return m .. "m" end
  local h = math.floor(m / 60)
  if h < 24 then return h .. "h " .. (m % 60) .. "m" end
  return math.floor(h / 24) .. "d " .. (h % 24) .. "h"
end

-- "3 Red Rose Bush (Brittany lot), 1 Carrot (Soltown)" from { [scene .. "|" .. plant] = { n, plant, scene } }. Pure.
local function groupText(groups)
  local keys = {}
  for k in pairs(groups) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    local g = groups[k]
    parts[#parts + 1] = g.n .. " " .. g.plant .. (g.scene ~= "" and (" (" .. g.scene .. ")") or "")
  end
  return table.concat(parts, ", ")
end

local function faQueue(text)
  faNotes.n = faNotes.n + 1
  faNotes.list[#faNotes.list + 1] = { id = faNotes.n, text = text }
  while #faNotes.list > 10 do table.remove(faNotes.list, 1) end
end

-- Water coming due (within `lead` s) and plants turned ready, not told yet: each told once (`told` = the due told,
-- `toldReady`). Returns the water and ready groups. Marks them told. Pure but for the batches.
function FA.DueGroups(plants, now, lead)
  local water, ready, any = {}, {}, false
  for _, r in ipairs(plants) do
    local key = (r.scene or "") .. "|" .. r.plant
    local n = r.n or 1
    if r.stage == "mature" then
      if not r.toldReady then
        r.toldReady = true
        local g = ready[key] or { n = 0, plant = r.plant, scene = r.scene or "" }
        g.n, ready[key], any = g.n + n, g, true
      end
    elseif r.due and now >= r.due - lead and not faToldNear(r) then
      r.told = r.due
      local g = water[key] or { n = 0, plant = r.plant, scene = r.scene or "", soonest = r.due }
      g.n, g.soonest = g.n + n, math.min(g.soonest, r.due)
      water[key], any = g, true
    end
  end
  return water, ready, any
end

function FA.Check()
  if not (FA.GetOn() and FA.Has()) then return end
  local who = T.PlayerName()
  if not who or who == "" then return end
  local now = faClock()
  if faSummed ~= who then                                -- once a session: what came due while away
    faSummed = who
    local needs, ready, places = 0, 0, {}
    for _, r in ipairs(faPrefs.plants) do
      if r.stage == "mature" then
        ready, r.toldReady = ready + (r.n or 1), true
        places[r.scene or ""] = true
      elseif r.due and r.due <= now then
        needs, r.told = needs + (r.n or 1), r.due
        places[r.scene or ""] = true
      end
    end
    if needs + ready > 0 then
      local names = {}
      for s in pairs(places) do if s ~= "" then names[#names + 1] = s end end
      table.sort(names)
      local parts = {}
      if needs > 0 then parts[#parts + 1] = needs .. (needs == 1 and " plant needs" or " plants need") .. " water" end
      if ready > 0 then parts[#parts + 1] = ready .. (ready == 1 and " is" or " are") .. " ready to harvest" end
      faQueue(table.concat(parts, ", ") .. (#names > 0 and (" (" .. table.concat(names, ", ") .. ")")
        or "") .. ".")
      faDirty = true
    end
    return
  end
  local water, ready, any = FA.DueGroups(faPrefs.plants, now, (faPrefs.lead or 0) * 60)
  if not any then return end
  faDirty = true
  if next(water) then
    local soonest = math.huge
    for _, g in pairs(water) do soonest = math.min(soonest, g.soonest) end
    faQueue((soonest > now and ("Water in " .. FA.Left(soonest - now) .. ": ") or "Water due: ") .. groupText(water)
      .. ".")
  end
  if next(ready) then faQueue("Ready to harvest: " .. groupText(ready) .. ".") end
  if T.Notify then T.Notify.Check() end
end

-- The "farm" notification source (docs.lua).
function FA.NotesCheck(seen)
  local last = type(seen) == "number" and seen or 0
  if faNotes.n <= last then return nil end
  local lines = {}
  for _, e in ipairs(faNotes.list) do
    if e.id > last then lines[#lines + 1] = e.text end
  end
  if #lines == 0 then return nil end
  return { title = "Farm", text = table.concat(lines, " "), seen = faNotes.n }
end

-- A growth rate as the window shows it: "" at the normal speed (or unknown), else "2", "0.5", "1.25" (pure).
function FB.rateText(rate)
  if type(rate) ~= "number" or math.abs(rate - 1) < FA.RATE_SLACK then return "" end
  local t = string.format("%.2f", rate):gsub("0+$", ""):gsub("%.$", "")
  return t
end

-- The window's lines (pure): a place, then its plants grouped by kind, most urgent first:
-- { kind = "place", text, raw, x, y, z } / { kind = "plant", text, status, raw, plant, urgency }.
function FA.Lines(plants, now)
  local places, order = {}, {}
  for _, r in ipairs(plants) do
    local raw = r.raw or ""
    local pl = places[raw]
    if not pl then
      pl = { scene = (r.scene ~= "" and r.scene) or raw, raw = raw, x = r.x, y = r.y, z = r.z, kinds = {},
             urgency = math.huge }
      places[raw], order[#order + 1] = pl, raw
    end
    -- One row a kind AND growth rate (owner, 2026-12-24: wheat in a greenhouse, twice as fast, and outdoors were one
    -- row with the greenhouse's watering time).
    local rate = FB.rateText(r.rate)
    local kk = r.plant .. "|" .. rate
    local k = pl.kinds[kk]
    if not k then
      k = { plant = r.plant, n = 0, ready = 0, needs = 0, soonest = nil, rate = rate, ripe = nil, paused = false }
      pl.kinds[kk] = k
    end
    local n = r.n or 1
    k.n = k.n + n
    if r.paused then k.paused = true end
    if r.ripe and r.stage ~= "mature" and (k.ripe == nil or r.ripe < k.ripe) then k.ripe = r.ripe end
    if r.stage == "mature" then
      k.ready = k.ready + n
    elseif r.due and r.due <= now then
      k.needs = k.needs + n
    elseif r.due and (k.soonest == nil or r.due < k.soonest) then
      k.soonest = r.due
    end
  end
  local lines = {}
  local list = {}
  for _, raw in ipairs(order) do
    local pl = places[raw]
    local kinds = {}
    for _, k in pairs(pl.kinds) do
      k.urgency = (k.needs > 0 and 0) or (k.ready > 0 and 1) or (k.soonest and (k.soonest - now + 2)) or math.huge
      pl.urgency = math.min(pl.urgency, k.urgency)
      kinds[#kinds + 1] = k
    end
    table.sort(kinds, function(a, b)
      if a.urgency ~= b.urgency then return a.urgency < b.urgency end
      if a.plant ~= b.plant then return a.plant < b.plant end
      return a.rate < b.rate
    end)
    pl.list = kinds
    list[#list + 1] = pl
  end
  table.sort(list, function(a, b)
    if a.urgency ~= b.urgency then return a.urgency < b.urgency end
    return a.scene < b.scene
  end)
  for _, pl in ipairs(list) do
    lines[#lines + 1] = { kind = "place", text = pl.scene, raw = pl.raw, x = pl.x, y = pl.y, z = pl.z }
    for _, k in ipairs(pl.list) do
      local parts = {}
      if k.needs > 0 then parts[#parts + 1] = (k.n > 1 and (k.needs .. " ") or "") .. "need water" end
      if k.ready > 0 then parts[#parts + 1] = (k.n > 1 and (k.ready .. " ") or "") .. "ready" end
      if k.soonest then parts[#parts + 1] = "water in " .. FA.Left(k.soonest - now) end
      if #parts == 0 and k.ripe then parts[1] = "ready in " .. FA.Left(k.ripe - now) end
      if #parts == 0 then parts[1] = "growing" end
      local status = table.concat(parts, ", ") .. (k.paused and " (paused)" or "")
        .. (k.rate ~= "" and (" (x" .. k.rate .. ")") or "")
      lines[#lines + 1] = { kind = "plant", text = k.plant .. (k.n > 1 and (" x" .. k.n) or ""), status = status,
                            raw = pl.raw, plant = k.plant, urgency = k.urgency }
    end
  end
  return lines
end

-- "Next: 3 Red Rose Bush, water in 2h 10m." or "" (pure).
function FA.NextText(lines)
  for _, l in ipairs(lines) do
    if l.kind == "plant" then return "Next: " .. l.text .. ", " .. l.status .. "." end
  end
  return ""
end

-- Forgets every plant of `plant` in scene `raw` (every scene: nil) (the window's Forget, /toolbox farm forget).
-- Returns how many. Their planters are given up too, with anything else growing in them (not yours, or the next
-- reading would bring them back).
function FA.Forget(raw, plant)
  local want = tostring(plant):lower()
  local scenes = {}
  for _, b in ipairs(faPrefs.plants) do
    if (raw == nil or b.raw == raw) and b.plant:lower() == want then scenes[b.raw] = b.scene or "" end
  end
  local n = 0
  for sraw, scene in pairs(scenes) do
    local entries = faCur.raw == sraw and faCur.entries or FB.expand(sraw)
    local gone = {}
    for _, e in pairs(entries) do
      if e.plant:lower() == want then
        gone[e.planter] = true
        n = n + 1
      end
    end
    for id, e in pairs(entries) do
      if gone[e.planter] then entries[id] = nil end
    end
    local own = faPrefs.planters[sraw]
    for planter in pairs(gone) do
      if own and own[planter] then
        own[planter] = nil
        faPlanterCount = faPlanterCount - 1
      end
    end
    FB.plantersChanged(sraw)
    FB.regroupAll(sraw, scene, entries)
  end
  if n > 0 then faSave() end
  return n
end

-- The beacon at a place's spot (where you stood with its plants), in that scene only (as a run's Compass).
function FA.Compass(raw, x, y, z, scene)
  if not x then
    T.Print("No spot is known for " .. tostring(scene) .. ".")
    return false
  end
  local okRaw, inScene = pcall(T.SceneRaw)
  if not (okRaw and inScene == raw) then
    T.Print("Your plants there are in " .. tostring(scene) .. ": go there and click Compass again.")
    return false
  end
  local ok, set = pcall(ShroudSetBeacon, x, y, z, "Farm")
  if not (ok and set) then
    T.Print("The game didn't set the beacon right now; try again in a moment.")
    return false
  end
  T.Print("Your compass points at your plants in " .. tostring(scene) .. " (the game's beacon: /beacon clear"
    .. " removes it).")
  return true
end

-- ---------------------------------------------------------------------------
-- Find dry plants (owner, 2026-12-22: on a big farm a plant a bulk watering missed is hard to spot). While on, the
-- game's beacon stands on the nearest of your plants here that needs water (by the readings: one out of reach as last
-- seen, or come due since), moved to the next as each is watered (no gesture: the reference has ShroudSetBeacon safe
-- even from ShroudOnUpdate); the Farm HUD shows how many and the way, an arrow the game turns (FollowHeading reversed:
-- angle = bearing - heading, so up = straight ahead). Off on a scene change, when none is left, or asked again.
-- The bearing (`FA.Bearing`, unconfirmed: the docs don't say which world axis is north): the direction's Y angle as
-- Unity's (atan2(dx, dz)) plus the compass's turn from it (ShroudGetPlayerCompassHeading - ShroudGetPlayerOrientation,
-- both the character's facing); `/toolbox farm dry debug` prints both and the game's compass markers.
-- Find ripe plants (owner, 2026-12-24): the same finder for the plants ready to harvest (`FB.dry.mode` "ripe",
-- FA.FINDERS); one at a time (the game has one beacon): starting one stops the other. The Farm HUD's title row has
-- an icon for each (skillmarks.png's drop and sheaf, lit while that one runs), a click starting or stopping it.
-- ---------------------------------------------------------------------------
FA.DRY_EVERY = 0.5              -- seconds between the finder's distance and arrow updates (and its flashes)
FA.DRY_CLOSE = 3                -- metres (across the ground) from the plant: the arrow flashes, "here" (owner,
                                -- 2026-12-22: 1 m flashed only standing on the spot)
FA.DRY_FLASH = "@green"         -- the arrow's flash color, close to the plant
FA.DRY_TURN = 3                 -- degrees the bearing moves before the arrow is set again
FA.DRY_LABEL_MAX = 40           -- the beacon's label (the game's cut-off)
FB.dry = { on = false }

-- A plant that needs water now (pure): not ready, not paused, and needing it or past its due.
function FA.IsDry(e, now)
  return e.stage ~= "mature" and not e.paused and (e.water == "needs" or (e.due ~= nil and e.due <= now))
end

-- A plant ready to harvest (pure): mature, or (out of reach) grown by its ripe time and not paused.
function FA.IsRipe(e, now)
  return e.stage == "mature" or (not e.paused and e.ripe ~= nil and e.ripe <= now)
end

-- What each finder looks for and says.
FA.FINDERS = {
  dry = { test = FA.IsDry, word = "Dry", what = "dry plants", need = "need water", needs = "needs water",
          verb = "water", done = "is watered", none = "needs water right now",
          icon = "Find dry plants: your compass points at the nearest plant here that needs water" },
  ripe = { test = FA.IsRipe, word = "Ripe", what = "ripe plants", need = "are ready to harvest",
           needs = "is ready to harvest", verb = "harvest", done = "is harvested", none = "is ready to harvest",
           icon = "Find ripe plants: your compass points at the nearest plant here that is ready to harvest" },
}
function FB.finder() return FA.FINDERS[FB.dry.mode or "dry"] or FA.FINDERS.dry end

-- The nearest entry to x, y, z passing `test` (FA.IsDry by default) (pure): entry, how many pass, its distance.
function FA.DryNearest(entries, x, y, z, now, test)
  test = test or FA.IsDry
  local best, bestD, n = nil, math.huge, 0
  for _, e in pairs(entries) do
    if type(e.x) == "number" and test(e, now) then
      n = n + 1
      local d = faDist(e.x, e.y, e.z, x, y, z)
      if d < bestD or (d == bestD and best and e.id < best.id) then best, bestD = e, d end
    end
  end
  return best, n, best and bestD or nil
end

-- The compass bearing (0 N, 90 E) from you to x, z (pure): `turn` = compass heading less the Y angle of your facing.
function FA.Bearing(fromX, fromZ, x, z, turn)
  local dx, dz = x - fromX, z - fromZ
  if dx == 0 and dz == 0 then return nil end
  local atan2 = math.atan2 or math.atan
  return math.floor(math.deg(atan2(dx, dz)) + turn + 0.5) % 360
end

function FB.dryTurn()
  local okH, h = pcall(ShroudGetPlayerCompassHeading)
  local okO, o = pcall(ShroudGetPlayerOrientation)
  if not (okH and okO and type(h) == "number" and type(o) == "number") then return nil end
  return h - o
end

function FB.dryLabel(e) return ("Farm: " .. e.plant):sub(1, FA.DRY_LABEL_MAX) end

function FB.dryClearBeacon()
  local dry = FB.dry
  if not dry.label then return end
  local ok, bx, _, _, name = pcall(ShroudGetBeacon)
  if ok and bx and name == dry.label then pcall(ShroudClearBeacon) end   -- (only ours: the player may have set one)
  dry.label = nil
end

-- Stops the finder: `why` said in chat (nil says nothing).
function FA.DryStop(why)
  local dry = FB.dry
  if not dry.on then return false end
  FB.dryClearBeacon()
  FB.dry = { on = false }
  T.RemovePeriodic("toolbox_farmdry")
  if why then T.Print(why) end
  FA.HudUpdate(true)
  FA.Refresh(true)
  return true
end

-- Picks the target again (after a reading or at the start); the beacon moved when it changes. True while some remain.
function FB.dryTarget()
  local dry, now = FB.dry, faClock()
  local x, y, z = ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ
  if not now or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return true end
  local entries = FB.entries(dry.raw)
  local cur = dry.id and entries[dry.id]
  local n = 0
  local test = FB.finder().test
  if cur and test(cur, now) then
    for _, e in pairs(entries) do if type(e.x) == "number" and test(e, now) then n = n + 1 end end
  else
    cur, n = FA.DryNearest(entries, x, y, z, now, test)
  end
  dry.left = n
  if not cur then return false end
  if cur.id ~= dry.id then
    if dry.plant and cur.plant ~= dry.plant then         -- a kind done: said, so the move is noticed
      local d = faDist(cur.x, cur.y, cur.z, x, y, z)
      T.Print("Farm: next, " .. cur.plant .. ", " .. math.floor(d + 0.5) .. " m away (" .. n .. " left to "
        .. FB.finder().verb .. ").")
    end
    dry.id, dry.plant = cur.id, cur.plant
    dry.x, dry.y, dry.z = cur.cx or cur.x, cur.cy or cur.y, cur.cz or cur.z
    local label = FB.dryLabel(cur)
    local ok, set = pcall(ShroudSetBeacon, dry.x, dry.y, dry.z, label)
    dry.label = (ok and set) and label or nil
  end
  return true
end

-- The finder's distance and arrow (its own periodic while on): stops on a scene change.
function FA.DryTick()
  local dry = FB.dry
  if not dry.on then return end
  local raw = faScene()
  if raw ~= dry.raw or not FA.GetOn() then
    FA.DryStop("Farm: stopped looking for " .. FB.finder().what .. " (you left " .. tostring(dry.scene) .. ").")
    return
  end
  local x, y, z = ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ
  if not (dry.x and type(x) == "number" and type(y) == "number" and type(z) == "number") then return end
  dry.dist = faDist(dry.x, 0, dry.z, x, 0, z)            -- (across the ground: a planter stands above your feet)
  local turn = FB.dryTurn()
  dry.bearing = turn and FA.Bearing(x, z, dry.x, dry.z, turn) or nil
  dry.close = dry.dist <= FA.DRY_CLOSE
  dry.blink = dry.close and not dry.blink
  if not FB.dryShow() then FA.HudUpdate(true) end        -- (the whole strip only when its row isn't built)
end

-- After each reading while on: the next plant once this one is watered; done when none is left.
function FA.DryAfterReading()
  local dry = FB.dry
  if not dry.on or faScene() ~= dry.raw then return end
  if not FB.dryTarget() then
    local f = FB.finder()
    FA.DryStop("Farm: every " .. (f == FA.FINDERS.ripe and "ripe " or "") .. "plant of yours in "
      .. tostring(dry.scene) .. " " .. f.done .. ".")
    return
  end
  FA.DryTick()
end

-- Starts (or stops) a finder, `mode` "dry" (default) or "ripe": the window's buttons, the HUD's icons, /toolbox
-- farm dry / ripe. Another one running is stopped first.
function FA.Find(mode)
  mode = FA.FINDERS[mode] and mode or "dry"
  local f = FA.FINDERS[mode]
  if FB.dry.on then
    local was = FB.finder()
    FA.DryStop(was == f and ("Farm: stopped looking for " .. f.what .. ".") or nil)
    if was == f then return true end
  end
  if not (FA.GetOn() and FA.Has()) then
    T.Print("Farm: the farm tracker is off (Settings, Crafting: Farm tracker).")
    return false
  end
  local raw, scene = faScene()
  if raw == "" or not faPlantersIn(raw) then
    T.Print("Farm: no planters of yours are known here. Finding " .. f.what .. " works where your plants are.")
    return false
  end
  faFullAt = -math.huge                                  -- a full reading first: the freshest picture
  FA.ReadCrops()
  FB.dry = { on = true, mode = mode, raw = raw, scene = scene }
  if not FB.dryTarget() then
    FB.dry = { on = false }
    T.Print("Farm: nothing of yours in " .. scene .. " " .. f.none .. ".")
    FA.HudUpdate(true)
    FA.Refresh(true)
    return false
  end
  local dry = FB.dry
  T.RegisterPeriodic("toolbox_farmdry", FA.DryTick, FA.DRY_EVERY, true)
  FA.DryTick()
  FA.Refresh(true)
  T.Print("Farm: " .. dry.left .. (dry.left == 1 and (" plant in " .. scene .. " " .. f.needs)
    or (" plants in " .. scene .. " " .. f.need)) .. "."
    .. " Your compass points at the nearest, " .. dry.plant .. (dry.dist and (", " .. math.floor(dry.dist + 0.5)
    .. " m away") or "") .. ", and moves to the next as you " .. f.verb .. " them (Farm HUD: the way to go).")
  return true
end
function FA.FindDry() return FA.Find("dry") end
function FA.FindRipe() return FA.Find("ripe") end
-- True while a finder runs (`mode` given: that one).
function FA.IsFinding(mode) return FB.dry.on == true and (mode == nil or (FB.dry.mode or "dry") == mode) end

-- The finder's state for the HUD (pure-ish): nil when off, else { text, bearing }.
function FA.DryLine()
  local dry = FB.dry
  if not dry.on or not dry.plant then return nil end
  local where = dry.close and ": here" or (dry.dist and (", " .. math.floor(dry.dist + 0.5) .. " m") or "")
  return { text = FB.finder().word .. ": " .. dry.left .. " here; " .. dry.plant .. where, bearing = dry.bearing,
           close = dry.close, blink = dry.blink }
end

function FA.DryDebugLines()
  local dry = FB.dry
  local turn = FB.dryTurn()
  local okH, h = pcall(ShroudGetPlayerCompassHeading)
  local okO, o = pcall(ShroudGetPlayerOrientation)
  local lines = { string.format("Finder: %s; you %s, %s, %s; heading %s, orientation %s, turn %s",
    dry.on and ((dry.mode or "dry") .. " on") or "off", tostring(ShroudPlayerX), tostring(ShroudPlayerY),
    tostring(ShroudPlayerZ),
    tostring(okH and h), tostring(okO and o), tostring(turn)) }
  if dry.on then
    lines[#lines + 1] = string.format("  target %s (%s) at %s, %s, %s: %s m, bearing %s; %s left; beacon %s",
      tostring(dry.plant), tostring(dry.id), tostring(dry.x), tostring(dry.y), tostring(dry.z),
      dry.dist and string.format("%.1f", dry.dist) or "?", tostring(dry.bearing), tostring(dry.left),
      tostring(dry.label))
  end
  local now = faClock()
  if dry.raw and now then                                -- what counts as dry here, by kind
    local kinds, order = {}, {}
    for _, e in pairs(FB.entries(dry.raw)) do
      local k = kinds[e.plant]
      if not k then
        k = { dry = 0, ripe = 0, all = 0, noPlace = 0 }
        kinds[e.plant], order[#order + 1] = k, e.plant
      end
      k.all = k.all + 1
      if FA.IsDry(e, now) then k.dry = k.dry + 1 end
      if FA.IsRipe(e, now) then k.ripe = k.ripe + 1 end
      if type(e.x) ~= "number" then k.noPlace = k.noPlace + 1 end
    end
    table.sort(order)
    for _, name in ipairs(order) do
      local k = kinds[name]
      lines[#lines + 1] = string.format("  %s: %d dry, %d ripe of %d%s", name, k.dry, k.ripe, k.all,
        k.noPlace > 0 and string.format(" (%d with no place)", k.noPlace) or "")
    end
  end
  local ok, markers = pcall(ShroudGetCompassMarkers)
  for _, m in ipairs(ok and type(markers) == "table" and markers or {}) do
    lines[#lines + 1] = string.format("  compass marker %s (%s): bearing %s", tostring(T.Field(m, "name")),
      tostring(T.Field(m, "kind")), tostring(T.Field(m, "bearing")))
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Harvest yields (owner, 2026-12-22, for 2.2.0): what a harvest brought. The game reports a harvest as plain items
-- gained (the Loot Tracker's Looted view; owner), so the items gained in a scene with your planters are kept a short
-- while (`FB.gains`, memory only), and a reading that finds ripe plants of yours harvested (`FB.harvested` from
-- FA.ApplyCrops: a mature spot now empty, or planted again) opens a harvest taking the items gained since the reading
-- before and for `FA.HARVEST_AFTER` s more (a bulk harvest over several readings stays one). Water (a bucket back from
-- planting) and tools are left out. Several kinds at once: each item goes to the kind sharing most words with its name,
-- else the kind harvested most. Then chat says it ("Farm: harvested 40 Red Rose Bush: 160 Red Rose, 2 Red Rose Bush
-- Seed (about 640g)": the value only when every item has a price) and the character's totals keep it, per kind
-- (`faPrefs.yields[character][plant] = { h = harvests, p = plants, items = { [name] = n } }`; skill makes a
-- difference, owner: seeds and decorative plants are a low chance), shown as each item's share per plant (the
-- Farm window's Yields view, /toolbox farm yields). Nothing is classed (a decorative plant is just its own name);
-- `/toolbox farm yields debug` prints the last harvest's items with their itemType / itemClass.
-- ---------------------------------------------------------------------------
FA.HARVEST_BEFORE = 2           -- seconds before the reading before a harvest's items may have come
FA.HARVEST_AFTER = 8            -- seconds a harvest takes items after its last harvested spot was seen
FA.GAINS_KEEP = 30              -- seconds an item gained near your planters is kept for a harvest
FA.GAINS_MAX = 200
FA.YIELD_ITEMS = 12             -- item names kept a kind (the least given dropped)
FA.YIELD_KINDS = 40             -- kinds kept a character (the least harvested dropped)
FA.YIELD_CHARS = 12             -- characters kept (the fewest harvests dropped)
FB.gains = {}
FB.harvest = nil                -- the harvest being gathered: { plants = { [plant] = n }, from, til, items = {...} }
FB.lastHarvest = nil            -- its rows, for /toolbox farm yields debug

function FB.farmKeeps(it)
  local class = type(it.itemClass) == "string" and it.itemClass:lower() or ""
  return type(it.name) == "string" and it.name ~= "" and class ~= "water" and it.isTool ~= true
end

-- From D.OnItems (rows from D.ReadItems): kept while in a scene with your planters, not crafting at a station
-- (planting is a craft at the planter, "Planter Box": that one doesn't count as crafting).
function FA.OnItems(rows)
  if not (FA.GetOn() and type(rows) == "table") then return end
  if D.stationOpen and not (D.stationName or ""):lower():find("planter", 1, true) then return end
  local raw = faScene()
  if raw == "" or not faPlantersIn(raw) then return end
  local now = T.Now()
  for _, it in ipairs(rows) do
    if FB.farmKeeps(it) then
      local n = type(it.quantity) == "number" and math.max(1, math.floor(it.quantity)) or 1
      local g = { t = now, name = it.name, n = n, itemType = it.itemType, itemClass = it.itemClass }
      local h = FB.harvest
      if h and now <= h.til then
        h.items[#h.items + 1] = g
      else
        FB.gains[#FB.gains + 1] = g
      end
    end
  end
  while #FB.gains > FA.GAINS_MAX or (FB.gains[1] and now - FB.gains[1].t > FA.GAINS_KEEP) do
    table.remove(FB.gains, 1)
  end
end

-- A ripe plant of yours seen harvested in the reading at `tnow`.
function FB.harvested(plant, tnow)
  local h = FB.harvest
  if not h then
    local from = (FB.lastRead or (tnow - FA.CROPS_EVERY)) - FA.HARVEST_BEFORE
    h = { plants = {}, items = {}, from = from, scene = select(2, faScene()) }
    local rest = {}
    for _, g in ipairs(FB.gains) do
      if g.t >= from then h.items[#h.items + 1] = g else rest[#rest + 1] = g end
    end
    FB.gains, FB.harvest = rest, h
  end
  h.plants[plant] = (h.plants[plant] or 0) + 1
  h.til = tnow + FA.HARVEST_AFTER
end

function FB.yieldWords(text)
  local words = {}
  for w in text:lower():gmatch("%a+") do words[w] = true end
  return words
end

-- Which harvested kind an item belongs to (pure): the one sharing most words with its name, else the most plants.
function FA.YieldKind(plants, name)
  local best, bestShared, bestN = nil, 0, -1
  local words = FB.yieldWords(name)
  local kinds = {}
  for plant in pairs(plants) do kinds[#kinds + 1] = plant end
  table.sort(kinds)
  for _, plant in ipairs(kinds) do
    local shared = 0
    for w in pairs(FB.yieldWords(plant)) do if words[w] then shared = shared + 1 end end
    local n = plants[plant]
    if shared > bestShared or (shared == bestShared and n > bestN) then best, bestShared, bestN = plant, shared, n end
  end
  return best
end

-- A harvest's items by kind (pure): { [plant] = { [name] = n } } and each kind's names in the order given.
function FA.SplitHarvest(plants, items)
  local out, order = {}, {}
  for plant in pairs(plants) do out[plant], order[plant] = {}, {} end
  for _, g in ipairs(items) do
    local plant = FA.YieldKind(plants, g.name)
    if plant then
      local t = out[plant]
      if not t[g.name] then order[plant][#order[plant] + 1] = g.name end
      t[g.name] = (t[g.name] or 0) + g.n
    end
  end
  return out, order
end

-- The chat line for one kind (pure): "harvested 40 Red Rose Bush: 160 Red Rose, 2 Red Rose Bush Seed". `price` =
-- name -> gold each or nil; the value added only when every item has one.
function FA.HarvestText(plant, n, items, order, price)
  local parts, value, priced = {}, 0, true
  for _, name in ipairs(order) do
    local k = items[name]
    parts[#parts + 1] = T.FormatNumber(k) .. " " .. name
    local each = price and price(name)
    if type(each) == "number" then value = value + each * k else priced = false end
  end
  local text = "harvested " .. T.FormatNumber(n) .. " " .. plant
    .. (#parts > 0 and (": " .. table.concat(parts, ", ")) or ": nothing came to your bags")
  if #parts > 0 and priced and value > 0 then text = text .. " (about " .. T.Prices.Format(value) .. ")" end
  return text
end

function FB.yieldPrice(name) return T.Prices and T.Prices.Average(name) or nil end

function FB.yieldChar()
  local ok, name = pcall(T.CharacterName)
  return (ok and type(name) == "string" and name ~= "") and name or nil
end

function FB.trimLeast(t, size, max)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  while n > max do
    local least, leastSize = nil, math.huge
    for k, v in pairs(t) do
      local s = size(v)
      if s < leastSize or (s == leastSize and least and k < least) then least, leastSize = k, s end
    end
    t[least], n = nil, n - 1
  end
end
function FB.itemCount(n) return n end
function FB.kindSize(k) return k.p or 0 end
function FB.charSize(c)
  local h = 0
  for _, k in pairs(c) do h = h + (k.h or 0) end
  return h
end

-- Adds one harvest to the character's totals (pure over `yields`).
function FA.AddYield(yields, char, plant, n, items)
  yields[char] = yields[char] or {}
  local c = yields[char]
  c[plant] = c[plant] or { h = 0, p = 0, items = {} }
  local k = c[plant]
  k.h, k.p = k.h + 1, k.p + n
  for name, count in pairs(items) do k.items[name] = (k.items[name] or 0) + count end
  FB.trimLeast(k.items, FB.itemCount, FA.YIELD_ITEMS)
  FB.trimLeast(c, FB.kindSize, FA.YIELD_KINDS)
  FB.trimLeast(yields, FB.charSize, FA.YIELD_CHARS)
end

-- Closes the harvest once its items have come (FA.ViewTick).
function FA.HarvestTick()
  local h = FB.harvest
  if not h or T.Now() <= h.til then return end
  FB.harvest = nil
  local split, order = FA.SplitHarvest(h.plants, h.items)
  FB.lastHarvest = h
  local char = FB.yieldChar()
  local kinds = {}
  for plant in pairs(h.plants) do kinds[#kinds + 1] = plant end
  table.sort(kinds)
  for _, plant in ipairs(kinds) do
    T.Print("Farm: " .. FA.HarvestText(plant, h.plants[plant], split[plant], order[plant], FB.yieldPrice)
      .. (h.scene ~= "" and (" (" .. h.scene .. ")") or "") .. ".")
    if char then
      faPrefs.yields = faPrefs.yields or {}
      FA.AddYield(faPrefs.yields, char, plant, h.plants[plant], split[plant])
      faDirty = true
    end
  end
  FA.Refresh(true)
end

-- An item's share (pure): "4.1 each" from one a plant, else a percentage ("2.5%").
function FA.ShareText(count, plants)
  if plants <= 0 then return "" end
  local per = count / plants
  if per >= 1 then return string.format("%.1f each", per) end
  return string.format("%.1f%%", per * 100)
end

function FB.yieldOrder(a, b) return a.n > b.n or (a.n == b.n and a.name < b.name) end

-- The Yields view's lines (pure) for a character's totals: a kind's line, then its items, the most given first.
function FA.YieldLines(c)
  local lines, kinds = {}, {}
  for plant in pairs(c or {}) do kinds[#kinds + 1] = plant end
  table.sort(kinds)
  for _, plant in ipairs(kinds) do
    local k = c[plant]
    lines[#lines + 1] = { kind = "yield", plant = plant, text = plant, status = T.FormatNumber(k.p) .. " harvested"
      .. (k.h > 1 and (" (" .. k.h .. " harvests)") or "") }
    local items = {}
    for name, n in pairs(k.items) do items[#items + 1] = { name = name, n = n } end
    table.sort(items, FB.yieldOrder)
    for _, it in ipairs(items) do
      lines[#lines + 1] = { kind = "item", plant = plant, text = "  " .. it.name, status = FA.ShareText(it.n, k.p) }
    end
  end
  return lines
end

function FA.Yields(char)
  local all = faPrefs.yields or {}
  return all[char or FB.yieldChar() or ""]
end

-- Forgets a kind's yields for this character (plant nil: all of them); returns how many kinds went.
function FA.ResetYields(plant)
  local c = FA.Yields()
  if not c then return 0 end
  local n = 0
  for k in pairs(c) do
    if plant == nil or k:lower() == plant:lower() then c[k], n = nil, n + 1 end
  end
  if n > 0 then faSave() end
  return n
end

-- The saved yields, checked (another version's or a hand edit): { [char] = { [plant] = { h, p, items } } }.
function FB.readYields(saved)
  local out = nil
  for char, c in pairs(type(saved) == "table" and saved or {}) do
    for plant, k in pairs(type(c) == "table" and c or {}) do
      if type(char) == "string" and type(plant) == "string" and type(k) == "table" and type(k.h) == "number"
          and type(k.p) == "number" and k.p >= 1 and type(k.items) == "table" then
        local items = {}
        for name, n in pairs(k.items) do
          if type(name) == "string" and type(n) == "number" and n > 0 then items[name] = math.floor(n) end
        end
        out = out or {}
        out[char] = out[char] or {}
        out[char][plant] = { h = math.max(1, math.floor(k.h)), p = math.floor(k.p), items = items }
      end
    end
  end
  return out
end

function FA.YieldDebugLines()
  local stored = {}
  for char, c in pairs(faPrefs.yields or {}) do
    local kinds = {}
    for plant, k in pairs(c) do kinds[#kinds + 1] = plant .. " " .. tostring(k.p) end
    table.sort(kinds)
    stored[#stored + 1] = tostring(char) .. ": " .. table.concat(kinds, ", ")
  end
  table.sort(stored)
  local head = string.format("Farm yields: character %s, view %s, window %s; kept: %s", tostring(FB.yieldChar()),
    tostring(FB.view), tostring(FA.IsShown()), #stored > 0 and table.concat(stored, "; ") or "none")
  local h = FB.lastHarvest
  if not h then return { head, "No harvest seen since the start." } end
  local kinds = {}
  for plant, n in pairs(h.plants) do kinds[#kinds + 1] = n .. " " .. plant end
  table.sort(kinds)
  local lines = { head, "Last harvest: " .. table.concat(kinds, ", ") .. "; items gained:" }
  for _, g in ipairs(h.items) do
    lines[#lines + 1] = string.format("  %d %s (itemType %s, itemClass %s)", g.n, g.name, tostring(g.itemType),
      tostring(g.itemClass))
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- The Farm window
-- ---------------------------------------------------------------------------
local faWin, faRows, faEl = nil, {}, {}
local faShown = {}             -- the lines each row shows (for its button)
local faConfirm = nil          -- { row, at }: a Forget clicked once

local function faDrop()
  if faWin then pcall(function() faWin:Destroy() end) end
  faWin, faRows, faEl, faShown = nil, {}, {}, {}
end

function FA.IsShown() return faWin ~= nil and faWin:IsShown() end

local function faClick(i)
  local l = faShown[i]
  if not l then return end
  if l.kind == "place" then
    FA.Compass(l.raw, l.x, l.y, l.z, l.text)
    return
  end
  if l.kind == "item" then return end
  local now = T.Now()
  if faConfirm and faConfirm.row == i and now - faConfirm.at <= FA.CONFIRM then
    faConfirm = nil
    if l.kind == "yield" then
      FA.ResetYields(l.plant)
      T.Print("Farm: cleared your " .. l.plant .. " yields.")
    else
      local n = FA.Forget(l.raw, l.plant)
      T.Print("Farm: forgot " .. n .. " " .. l.plant .. ".")
    end
    FA.Refresh(true)
    return
  end
  faConfirm = { row = i, at = now }
  T.SetText(faRows[i].button, "Sure?")
end

local function faBuild()
  local rows = {}
  local list = UI.Column{ id = "fa_list" }
  for i = 1, FA.ROWS do
    local name = UI.Label{ text = "", class = "text", style = T.Window.TextStyle{ flexGrow = 1, flexShrink = 1 } }
    local status = UI.Label{ text = "", class = "text",
      style = T.Window.TextStyle{ textAlign = "right", marginLeft = 6 } }
    local button = UI.Button{ text = "", style = { marginLeft = 6, flexShrink = 0 },
      onClick = function() faClick(i) end }
    local line = UI.Row{ id = "fa_row_" .. i, visible = false, style = { alignItems = "center" },
      children = { name, status, button } }
    list:Add(line)
    rows[i] = { row = line, name = name, status = status, button = button }
  end
  faEl.next = UI.Label{ id = "fa_next", text = "", class = "text", style = T.Window.TextStyle{ whiteSpace = "wrap" } }
  faEl.empty = UI.Label{ id = "fa_empty", text = "", class = "dim", style = T.Window.TextStyle{ whiteSpace = "wrap" } }
  faEl.add = UI.Button{ id = "fa_add", text = "Add planters",
    tooltip = "Your planters within " .. FA.ADD_NEAR .. " m: Toolbox follows their crops (planting or watering one"
      .. " adds it too)", style = { marginTop = 4 }, onClick = function() FA.AddNear() end }
  faEl.dry = UI.Button{ id = "fa_dry", text = "Find dry",
    tooltip = "Find dry plants: your compass points at the nearest of your plants here that needs water, and moves"
      .. " to the next as you water them; the Farm HUD shows how many and the way. Click again to stop",
    style = { marginTop = 4, marginLeft = 6 }, onClick = function() FA.FindDry() end }
  faEl.ripe = UI.Button{ id = "fa_ripe", text = "Find ripe",
    tooltip = "Find ripe plants: your compass points at the nearest of your plants here that is ready to harvest,"
      .. " and moves to the next as you harvest them; the Farm HUD shows how many and the way. Click again to stop",
    style = { marginTop = 4, marginLeft = 6 }, onClick = function() FA.FindRipe() end }
  faEl.view = UI.Button{ id = "fa_view", text = "Yields",
    tooltip = "Switch between your plants and what your harvests gave", style = { marginTop = 4, marginLeft = 6 },
    onClick = function() FA.ToggleView() end }
  faWin = UI.Window{
    id = FA.WINDOW_ID, title = "Farm", width = 360, height = 360, minWidth = 260, minHeight = 160,
    x = faPrefs.x or T.Window.DEFAULT_X, y = faPrefs.y or T.Window.DEFAULT_Y, escCloses = true,
    style = { paddingLeft = 8, paddingRight = 8, paddingTop = 4, paddingBottom = 6 },
    children = { faEl.empty, UI.Scroll{ style = { flexGrow = 1, marginTop = 2 }, children = { list } }, faEl.next,
                 UI.Row{ style = { alignItems = "center" }, children = { faEl.add, faEl.dry, faEl.ripe, faEl.view } } },
  }
  faRows = rows
end

local faDrawnAt, faDrawnMinute = -math.huge, nil
function FA.Refresh(force)
  if not FA.IsShown() then return end
  local now = faClock()
  if not now then
    T.SetText(faEl.empty, "The farm tracker needs the computer's clock, which this game client doesn't give add-ons.")
    return
  end
  local minute = math.floor(now / 60)
  if not force and not faDirty and minute == faDrawnMinute and T.Now() - faDrawnAt < 30 then return end
  faDrawnAt, faDrawnMinute = T.Now(), minute
  local yields = FB.view == "yields"
  local lines = yields and FA.YieldLines(FA.Yields()) or FA.Lines(faPrefs.plants, now)
  faShown = {}
  for i, r in ipairs(faRows) do
    local l = lines[i]
    faShown[i] = l
    T.SetVisible(r.row, l ~= nil)
    if l then
      T.SetText(r.name, l.text)
      T.SetStyle(r.name, { color = (l.kind == "place" or l.kind == "yield") and "@gold" or "@text" })
      T.SetText(r.status, l.status or "")
      local confirming = faConfirm and faConfirm.row == i and T.Now() - faConfirm.at <= FA.CONFIRM
      T.SetVisible(r.button, l.kind ~= "item")
      if l.kind == "yield" then
        T.SetText(r.button, confirming and "Sure?" or "Reset")
        T.SetTooltip(r.button, "Clear this kind's yields (click twice): to start counting again, say at a new skill"
          .. " level")
      else
        T.SetText(r.button, l.kind == "place" and "Compass" or (confirming and "Sure?" or "Forget"))
        T.SetTooltip(r.button, l.kind == "place" and "Point your compass at these plants (the game's beacon; in"
          .. " that scene)" or "Forget these plants (dug up, or not yours): click twice")
      end
    end
  end
  T.SetText(faEl.dry, FA.IsFinding("dry") and "Stop" or "Find dry")
  T.SetText(faEl.ripe, FA.IsFinding("ripe") and "Stop" or "Find ripe")
  T.SetText(faEl.view, yields and "Plants" or "Yields")
  local more = #lines - #faRows
  local moreText = more > 0 and (" (+" .. more .. " more lines)") or ""
  if yields then
    T.SetText(faEl.next, #lines == 0 and "" or ("What each plant gave " .. (FB.yieldChar() or "you")
      .. ", by kind: skill makes a difference." .. moreText))
    T.SetText(faEl.empty, #lines == 0 and ("No harvests yet. Harvest your ripe plants: each harvest says in chat what"
      .. " it gave, and this lists what each plant gives you on average, seeds and decorative plants too.") or "")
  else
    T.SetText(faEl.next, FA.NextText(lines) .. moreText)
    T.SetText(faEl.empty, #lines == 0 and ("Nothing planted yet. Plant or water a crop at your planter, or stand by"
      .. " it and click Add planters: the Farm window lists your crops, and reminds you when they need water.")
      or "")
  end
  T.SetVisible(faEl.empty, #lines == 0)
end

-- The window's view: your plants or the yields (memory only).
function FA.ToggleView()
  FB.view = FB.view == "yields" and "plants" or "yields"
  faConfirm = nil
  FA.Refresh(true)
end

function FA.Open()
  if FA.IsShown() then
    faWin:Hide()
    return false
  end
  if not faWin then
    local ok, err = pcall(T.BuildOrDrop, faBuild)
    if not ok then
      faDrop()
      T.Print("The Farm window can't open right now; try again in a moment. (" .. tostring(err) .. ")")
      return false
    end
  end
  if not faWin:IsShown() and not faWin:Show() then
    T.Print("The Farm window can't reopen right now; try again in a few seconds.")
    return false
  end
  FA.Refresh(true)
  return true
end

local function faWinPosition() return faWin:GetPosition() end   -- (one function, not a closure a second)

-- ---------------------------------------------------------------------------
-- The Farm HUD (owner, 2026-12-10): a strip of your crops, the most urgent first across every place (a line a kind of
-- plant in a place, with the place's name; at most FA.HUD_LINES), shown only while one needs water, is ready, or
-- comes due within the Remind me lead (or with settings open, to place it). Built only then (Wanted): a title and
-- FA.HUD_LINES labels. Off at first; `hud`, its place `hx` / `hy` and `shade` in the account's "farm".
-- ---------------------------------------------------------------------------
FA.HUD_KEY = "farm"
FA.HUD_FRAME = "toolbox_farmhud"
FA.HUD_HOME = { 600, 300 }
FA.HUD_NAME = "Farm HUD"
FA.HUD_LINES = 5
FA.HUD_CHARS = { 24, 64 }              -- the strip's width in characters: at least, at most

local function fhOrder(a, b)
  if a.urgency ~= b.urgency then return a.urgency < b.urgency end
  return a.n < b.n
end

-- The strip's lines (pure): the FA.Lines plants, most urgent first whatever the place, "Red Rose Bush x3: need water
-- (Brittany Lot)". Returns the lines (at most FA.HUD_LINES), how many more, and whether anything is due within
-- `lead` s (water needed or coming, a plant ready).
function FA.HudLines(plants, now, lead)
  local flat, where = {}, ""
  for _, l in ipairs(FA.Lines(plants, now)) do
    if l.kind == "place" then
      where = l.text or ""
    else
      flat[#flat + 1] = { text = l.text .. ": " .. l.status .. (where ~= "" and (" (" .. where .. ")") or ""),
                          urgency = l.urgency, n = #flat }
    end
  end
  table.sort(flat, fhOrder)
  local out = {}
  for i = 1, math.min(#flat, FA.HUD_LINES) do out[i] = flat[i].text end
  return out, math.max(0, #flat - FA.HUD_LINES), flat[1] ~= nil and flat[1].urgency <= lead + 2
end

local FH = { FRAME_ID = FA.HUD_FRAME, HOME = FA.HUD_HOME }
FA.Strip = FH
local fhEl = {}                        -- column, title, lines (empty until built)
local function fhFresh() return { title = "Farm", lines = {}, due = false, chars = FA.HUD_CHARS[1] } end
-- fhState.dry: Find dry plants' line ({ text, bearing }) or nil; the arrow row is built only while it is on
local fhState = fhFresh()
local fhWanted, fhAt, fhPlacing = false, -math.huge, false

function FA.GetHud() return faPrefs.hud == true end
function FA.GetHudShade() return T.ShadeOf(faPrefs.shade) end

local function fhWants()
  if FB.dry.on then return true end                      -- (finding shows the strip, the HUD setting off too)
  return FA.GetHud() and FA.GetOn() and FA.Has() and (fhState.due or T.Config.IsShown())
end

-- skillmarks.png (T.MARK_PATH), loaded once: false when missing.
FB.arrowTex = -1
function FB.markTex()
  if FB.arrowTex < 0 then
    local ok, tex = pcall(ShroudLoadTexture, T.MARK_PATH)
    if ok and type(tex) == "number" and tex >= 0 then FB.arrowTex = tex end
  end
  return FB.arrowTex >= 0
end

-- The finder's arrow: skillmarks.png's arrow frame (the location strip's needle), turned by the game.
function FB.arrow()
  if not FB.markTex() then return nil end
  local s = T.Window.LineHeight()
  return UI.Image{ id = "fh_dry_arrow", width = s, height = s, texture = FB.arrowTex, uv = T.MarkUV(0, true),
    tint = T.Launcher.COLOR, tooltip = "The way to the nearest dry plant: straight up is ahead of you",
    style = { marginLeft = 0, marginRight = 4, marginTop = 0, marginBottom = 0 } }
end
-- The title row's finder icons (owner, 2026-12-24: start and stop them from the HUD, "simple icons to keep them
-- small"): skillmarks.png's drop and sheaf, lit (LN.LIT) while that finder runs, else dimmed (LN.DIM).
FA.FIND_ICONS = { { mode = "dry", frame = 4 }, { mode = "ripe", frame = 5 } }
FA.FIND_ICON_GAP = 4
function FB.findOpacity(mode) return FA.IsFinding(mode) and T.Launcher.LIT or T.Launcher.DIM end
function FB.findTip(mode)
  local f = FA.FINDERS[mode]
  return FA.IsFinding(mode) and ("Stop finding " .. f.what) or (f.icon .. " (click again to stop)")
end
function FB.findIcon(i)
  local d = FA.FIND_ICONS[i]
  local s = T.Window.LineHeight()
  return UI.Image{ id = "fh_find_" .. d.mode, width = s, height = s, texture = FB.arrowTex,
    uv = T.MarkUV(d.frame, true), tint = T.Launcher.COLOR, tooltip = FB.findTip(d.mode),
    onClick = function() FA.Find(d.mode) end,
    style = { opacity = FB.findOpacity(d.mode), marginLeft = FA.FIND_ICON_GAP, marginRight = 0, marginTop = 0,
              marginBottom = 0 } }
end
function FB.findIconsWidth()
  if FB.arrowTex < 0 then return 0 end
  return #FA.FIND_ICONS * (T.Window.LineHeight() + FA.FIND_ICON_GAP)
end

function FB.followArrow(img, bearing) img:FollowHeading{ offset = bearing, reverse = true } end
function FB.tintArrow(img, color) img:SetTint(color) end

-- The finder's row set in place (from FA.DryTick, twice a second, and FA.HudUpdate): its text, the arrow's bearing,
-- and within FA.DRY_CLOSE m a flash (the arrow green every other tick). False when the row isn't built or the text
-- outgrew the strip (FA.HudUpdate then).
function FB.dryShow(style)
  local d = FA.DryLine()
  if not (d and fhEl.column and fhEl.hasDry) then return false end
  if not style and #d.text > fhState.chars and fhState.chars < FA.HUD_CHARS[2] then return false end
  fhState.dry = d
  T.SetText(fhEl.dry, d.text)
  if style then T.SetStyle(fhEl.dry, style) end
  local img = fhEl.arrow
  if img then
    local b, at = d.bearing, fhEl.arrowAt
    if b ~= nil and (at == nil or math.abs(((b - at + 180) % 360) - 180) >= FA.DRY_TURN) then
      pcall(FB.followArrow, img, b)
      fhEl.arrowAt = b
    end
    T.SetVisible(img, b ~= nil or d.close)
    local tint = d.blink and FA.DRY_FLASH or T.Launcher.COLOR
    if fhEl.tint ~= tint then
      pcall(FB.tintArrow, img, tint)
      fhEl.tint = tint
    end
  end
  return true
end

local function fhWidth() return math.ceil(T.Window.GetFont() * T.Location.CHAR_W * fhState.chars) end
local function fhStyle()
  return T.Window.TextStyle{ width = fhWidth(), marginLeft = 0, marginRight = 0, paddingLeft = 0, paddingRight = 0,
    whiteSpace = "nowrap" }
end

function FH.BuildContent()
  local pad = T.Hud.STRIP_PAD
  local built = { lines = {} }
  built.title = UI.Label{ id = "fh_title", text = fhState.title, class = "title", style = fhStyle() }
  local children = {}
  if fhState.dry then
    built.dry = UI.Label{ id = "fh_dry", text = fhState.dry.text, class = "title", style = fhStyle() }
    built.arrow = FB.arrow()
    built.arrowAt = nil
    children[1] = UI.Row{ id = "fh_dry_row", style = { alignItems = "center", marginLeft = 0, marginRight = 0 },
      children = built.arrow and { built.arrow, built.dry } or { built.dry } }
  end
  if FB.markTex() then                                 -- the finder icons after the title
    local titled = { built.title }
    built.icons = {}
    for i = 1, #FA.FIND_ICONS do
      built.icons[i] = FB.findIcon(i)
      titled[#titled + 1] = built.icons[i]
    end
    children[#children + 1] = UI.Row{ id = "fh_title_row", style = { alignItems = "center", marginLeft = 0,
      marginRight = 0 }, children = titled }
  else
    children[#children + 1] = built.title
  end
  for i = 1, FA.HUD_LINES do
    built.lines[i] = UI.Label{ id = "fh_" .. i, text = fhState.lines[i] or "", class = "text", style = fhStyle(),
      visible = fhState.lines[i] ~= nil }
    children[#children + 1] = built.lines[i]
  end
  built.column = UI.Column{ id = "fh_strip", tooltip = FA.HUD_NAME .. ": your crops, the most urgent first (the"
      .. " menu's sprout button opens the Farm window)",
    style = { paddingLeft = pad, paddingRight = pad, paddingTop = pad, paddingBottom = pad,
              marginLeft = 0, marginRight = 0, marginTop = 0, marginBottom = 0, borderRadius = 3,
              backgroundColor = T.ShadeColor(FA.GetHudShade()) },
    children = children }
  built.size = #fhState.lines .. "," .. fhState.chars
  built.hasDry = fhState.dry ~= nil
  fhEl = built
  return built.column
end

function FH.ContentSize()
  local pad, line = T.Hud.STRIP_PAD, T.Window.LineHeight()
  local dry = fhState.dry and 1 or 0
  local arrow = (fhState.dry and FB.arrowTex >= 0) and (line + 4) or 0
  return fhWidth() + math.max(arrow, FB.findIconsWidth()) + 2 * pad, (1 + dry + #fhState.lines) * line + 2 * pad
end

function FH.Wanted() return fhWanted end
function FH.IsShown() return fhWanted end
function FH.Unbuilt() fhEl = {} end
function FH.GetSavedPosition() return faPrefs.hx, faPrefs.hy end
local fhMover = nil
local function fhMove() fhMover = fhMover or T.Hud.MoverFor(FA.HUD_KEY, FA.HUD_HOME) return fhMover end
function FH.GetPosition() return fhMove().Get() end
function FH.Nudge(dx, dy) return fhMove().Nudge(dx, dy) end
function FH.ResetPosition() return fhMove().Reset() end
function FH.SavePosition(x, y)
  if x ~= faPrefs.hx or y ~= faPrefs.hy then faPrefs.hx, faPrefs.hy, faDirty = x, y, true end
end

-- The strip follows the crops: its lines worked out again every FA.CHECK_EVERY s (or at once: `force`), built when
-- something comes due and taken down when nothing is, texts set in place.
function FA.HudUpdate(force)
  local placing = T.Config.IsShown()
  local now = T.Now()
  if not force and placing == fhPlacing and now - fhAt < FA.CHECK_EVERY then return end
  fhAt, fhPlacing = now, placing
  local clock = faClock()
  if (FA.GetHud() or FB.dry.on) and FA.GetOn() and clock then
    local lines, more, due = FA.HudLines(faPrefs.plants, clock, (faPrefs.lead or 0) * 60)
    local st = { lines = lines, due = due }
    st.title = #lines == 0 and "Farm: nothing planted yet"
      or ("Farm" .. (due and "" or ": nothing due") .. (more > 0 and (" (+" .. more .. " more)") or ""))
    local most = #st.title
    for _, l in ipairs(lines) do most = math.max(most, #l) end
    st.chars = math.max(FA.HUD_CHARS[1], math.min(FA.HUD_CHARS[2], most))
    fhState = st
  else
    fhState = fhFresh()
  end
  fhState.dry = FA.DryLine()
  if fhState.dry then
    fhState.chars = math.max(fhState.chars, math.min(FA.HUD_CHARS[2], #fhState.dry.text))
  end
  local want = fhWants() == true
  if want ~= fhWanted then
    fhWanted = want
    T.Hud.Build(true)                  -- built or taken down (missing ones only)
    return
  end
  if not fhEl.column then return end
  if fhEl.hasDry ~= (fhState.dry ~= nil) then           -- the finder started or stopped: its row comes or goes
    T.Hud.Rebuild(FA.HUD_KEY)
    return
  end
  local style = fhStyle()
  if fhState.dry then FB.dryShow(style) end
  for i, icon in ipairs(fhEl.icons or {}) do
    local mode = FA.FIND_ICONS[i].mode
    T.SetStyle(icon, { opacity = FB.findOpacity(mode) })
    T.SetTooltip(icon, FB.findTip(mode))
  end
  T.SetText(fhEl.title, fhState.title)
  T.SetStyle(fhEl.title, style)
  for i, label in ipairs(fhEl.lines) do
    local text = fhState.lines[i]
    T.SetText(label, text or "")
    T.SetVisible(label, text ~= nil)
    T.SetStyle(label, style)
  end
  local size = #fhState.lines .. "," .. fhState.chars
  if fhEl.size ~= size then             -- lines came or went, or the width changed: the strip refitted
    fhEl.size = size
    T.Hud.Refresh()
  end
end

-- Shows the strip (while something is due) or not: settings, /toolbox farm hud.
function FA.SetHud(on)
  faPrefs.hud = on == true
  faSave()
  FA.HudUpdate(true)
  T.Config.Sync()
end

-- The background shade (0..T.SHADE_MAX %), set in place.
function FA.SetHudShade(n)
  if type(n) ~= "number" or T.ShadeOf(n) ~= n then return false end
  faPrefs.shade = n
  faSave()
  if fhEl.column then T.SetStyle(fhEl.column, { backgroundColor = T.ShadeColor(n) }) end
  T.Config.Sync()
  return true
end

-- From T.ViewsTick: the window's times, the due checks, a pending save.
function FA.ViewTick()
  local now = T.Now()
  if faConfirm and now - faConfirm.at > FA.CONFIRM then faConfirm = nil end
  if now - faCheckedAt >= FA.CHECK_EVERY then
    faCheckedAt = now
    FA.Check()
  end
  FA.HarvestTick()
  FA.HudUpdate()
  if faWin and faWin.GetPosition then
    local ok, x, y = pcall(faWinPosition)
    if ok and type(x) == "number" and type(y) == "number" and (x ~= faPrefs.x or y ~= faPrefs.y) and x >= 0
        and y >= 0 then
      faPrefs.x, faPrefs.y, faDirty = x, y, true
    end
  end
  FA.Refresh()
  if faDirty and now - faSavedAt >= FA.SAVE_EVERY then faSave() end
end

-- Settings
function FA.SetOn(on)
  faPrefs.on = on == true
  faSave()
  FA.HudUpdate(true)
  T.Config.Sync()
end
function FA.GetLead() return faPrefs.lead or 0 end
function FA.LeadName(m)
  for _, c in ipairs(FA.LEADS) do if c[1] == m then return c[2] end end
  return FA.LEADS[1][2]
end
function FA.SetLead(v)
  for _, c in ipairs(FA.LEADS) do
    if c[1] == v or c[2] == v then faPrefs.lead = c[1] end
  end
  faSave()
  FA.HudUpdate(true)
  T.Config.Sync()
end

-- 2.0.0's records (v = 1: one a plant, `crop` = its spot) as batches. Records without a spot (hovered by the
-- development builds before API 59) are left out.
function FB.convert(saved)
  local byRaw = {}
  for _, r in ipairs(type(saved.plants) == "table" and saved.plants or {}) do
    local colon = type(r) == "table" and type(r.crop) == "string" and r.crop:find(":", 1, true)
    local slot = colon and tonumber(r.crop:sub(colon + 1))
    if slot and type(r.plant) == "string" and r.plant ~= "" and type(r.raw) == "string" then
      local planter = r.crop:sub(1, colon - 1)
      local list = byRaw[r.raw]
      if not list then
        list = { scene = type(r.scene) == "string" and r.scene or "", entries = {} }
        byRaw[r.raw] = list
      end
      list.entries[r.crop] = { id = r.crop, planter = planter, slot = math.floor(slot), plant = r.plant,
        stage = FA.STAGES[r.stage] and r.stage or "plant", water = (r.water == "needs" or r.water == "watered")
        and r.water or nil, due = type(r.due) == "number" and r.due or nil, ripe = type(r.ripe) == "number" and r.ripe
        or nil, rate = type(r.rate) == "number" and r.rate or nil, paused = r.paused == true or nil,
        told = type(r.told) == "number" and r.told or nil, toldReady = r.toldReady == true or nil,
        x = type(r.x) == "number" and r.x or nil, y = type(r.y) == "number" and r.y or nil,
        z = type(r.z) == "number" and r.z or nil }
      local own = faPrefs.planters[r.raw]
      if own and own[planter] and not own[planter].x and type(r.x) == "number" and type(r.y) == "number"
          and type(r.z) == "number" then
        own[planter].x, own[planter].y, own[planter].z = r.x, r.y, r.z
      end
    end
  end
  local raws = {}
  for raw in pairs(byRaw) do raws[#raws + 1] = raw end
  table.sort(raws)
  for _, raw in ipairs(raws) do FB.regroupAll(raw, byRaw[raw].scene, byRaw[raw].entries) end
end

-- Re-runnable: the account's plants (another character tends the same ones); this session's links go.
function FA.Init()
  local saved = T.FromSaved(ShroudGetSavedVar(FA.KEY, "account"))
  faPrefs, faPlanterCount, faPacked = faFresh(), 0, {}
  faCur = { raw = nil, entries = nil }
  local convert = false
  if type(saved) == "table" then
    faPrefs.on = saved.on ~= false
    for _, c in ipairs(FA.LEADS) do if c[1] == saved.lead then faPrefs.lead = c[1] end end
    if type(saved.x) == "number" and type(saved.y) == "number" then faPrefs.x, faPrefs.y = saved.x, saved.y end
    if type(saved.hx) == "number" and type(saved.hy) == "number" then faPrefs.hx, faPrefs.hy = saved.hx, saved.hy end
    if saved.hud == true then faPrefs.hud = true end
    if type(saved.shade) == "number" and T.ShadeOf(saved.shade) == saved.shade then faPrefs.shade = saved.shade end
    if type(saved.nextId) == "number" then faPrefs.nextId = math.floor(saved.nextId) end
    faPrefs.yields = FB.readYields(saved.yields)
    local planters = type(saved.planters) == "table" and saved.planters or {}
    if saved.v == FA.FORMAT then
      local byIndex = {}
      for raw, text in pairs(planters) do
        if type(raw) == "string" and type(text) == "string" then
          local list, n, order = FB.unpackPlanters(text)
          if n > 0 then faPrefs.planters[raw], faPlanterCount, byIndex[raw] = list, faPlanterCount + n, order end
        end
      end
      for _, b in ipairs(type(saved.plants) == "table" and saved.plants or {}) do
        if type(b) == "table" and type(b.id) == "number" and type(b.plant) == "string" and b.plant ~= ""
            and type(b.raw) == "string" and type(b.spots) == "string" and type(b.n) == "number" and b.n >= 1
            and byIndex[b.raw] then
          b.spots = FB.renameSpots(b.spots, byIndex[b.raw])
          faPrefs.plants[#faPrefs.plants + 1] = b
          if b.id >= faPrefs.nextId then faPrefs.nextId = b.id + 1 end
        end
      end
    else                                                 -- 2.0.0's: planter -> scene, a record a plant
      for planter, raw in pairs(planters) do
        if type(planter) == "string" and type(raw) == "string" then
          faPrefs.planters[raw] = faPrefs.planters[raw] or {}
          faPrefs.planters[raw][planter] = {}
          faPlanterCount = faPlanterCount + 1
        end
      end
      convert = true
    end
  end
  if convert then
    FB.convert(saved)
    faSave()
  end
  faSummed, faFullWarned = nil, false
  FB.gains, FB.harvest, FB.lastRead = {}, nil, nil
  if FB.dry.on then T.RemovePeriodic("toolbox_farmdry") end
  FB.dry = { on = false }
  faPrev, faCropsAt, faAddNear = { raw = nil, spots = {} }, -math.huge, false
  faFullAt, faFullRaw = -math.huge, nil
  faDirty, faSavedAt, faCheckedAt = false, -math.huge, -math.huge
  if faWin then faDrop() end
  fhEl, fhState, fhWanted, fhAt, fhPlacing = {}, fhFresh(), false, -math.huge, false
  local listed = false
  for _, k in ipairs(T.Hud.ORDER) do if k == FA.HUD_KEY then listed = true end end
  if not listed then table.insert(T.Hud.ORDER, #T.Hud.ORDER, FA.HUD_KEY) end   -- before the target, built last
  T.Hud.NAMES[FA.HUD_KEY] = FA.HUD_NAME
  T.Hud.Register(FA.HUD_KEY, FH)
  T.RegisterPeriodic("toolbox_farm", FA.Watch, FA.CROPS_EVERY, true)
end

function FA.DebugLines()
  local now = faClock()
  local lines = { string.format("Farm: %s; %d plants in %d batches; %d planters; lead %d min; clock %s; watching %s",
    FA.GetOn() and "on" or "off", FA.PlantCount(), #faPrefs.plants, faPlanterCount, faPrefs.lead or 0, tostring(now),
    tostring(faWatching())) }
  for i, r in ipairs(faPrefs.plants) do
    if i > 10 then break end
    lines[#lines + 1] = string.format("  #%d %d %s in %s: %s, water %s, due %s, ripe %s", r.id, r.n or 1, r.plant,
      tostring(r.scene), tostring(r.stage), tostring(r.water), r.due and now and FA.Left(r.due - now) or "--",
      r.ripe and now and FA.Left(r.ripe - now) or "--")
  end
  return lines
end

T.AddCommand("farm", "the farm tracker: your crops and when they need water (farm: the Farm window; farm list; farm"
  .. " forget <plant>; farm add (planters near you); farm dry [stop|debug] (your compass at the nearest plant needing"
  .. " water); farm ripe [stop|debug] (at the nearest ready to harvest); farm yields [reset [plant]|debug] (what"
  .. " your harvests gave); farm hud [on|off]; farm on|off; farm debug; farm probe [seconds|stop])",
  function(rest)
  local word, args = T.ParseArgs(rest)
  word = word:lower()
  if word == "" then
    FA.Open()
  elseif word == "probe" then
    if args:lower() == "stop" then
      if not FA.Stop() then T.Print("Farm probe: not running.") end
      return
    end
    FA.Start(tonumber(args))
  elseif word == "list" then
    local now = faClock()
    if not now then
      T.Print("The farm tracker needs the computer's clock, which this game client doesn't give add-ons.")
      return
    end
    local lines = FA.Lines(faPrefs.plants, now)
    if #lines == 0 then
      T.Print("Farm: nothing planted yet (plant or water a crop at your planter, or stand by it and use farm add).")
    end
    for _, l in ipairs(lines) do
      T.Print(l.kind == "place" and (l.text .. ":") or ("  " .. l.text .. ": " .. l.status))
    end
  elseif word == "forget" and args ~= "" then
    local n = FA.Forget(nil, args)
    T.Print(n > 0 and ("Farm: forgot " .. n .. " " .. args .. ".") or ("Farm: no plant named '" .. args .. "'."))
  elseif word == "add" then
    FA.AddNear()
  elseif word == "yields" then
    local a = args:lower()
    if a == "debug" then
      for _, l in ipairs(FA.YieldDebugLines()) do T.Print(l) end
    elseif a:sub(1, 5) == "reset" then
      local plant = Toolbox.Trim(args:sub(6))
      local n = FA.ResetYields(plant ~= "" and plant or nil)
      T.Print(n > 0 and ("Farm: cleared " .. (plant ~= "" and (plant .. " yields") or "all your yields") .. ".")
        or "Farm: no such yields.")
    else
      local lines = FA.YieldLines(FA.Yields())
      if #lines == 0 then T.Print("Farm: no harvests counted yet for this character.") end
      for _, l in ipairs(lines) do T.Print(l.text .. ": " .. l.status) end
    end
  elseif word == "dry" or word == "ripe" then
    local what = FA.FINDERS[word].what
    if args:lower() == "debug" then
      for _, l in ipairs(FA.DryDebugLines()) do T.Print(l) end
    elseif args:lower() == "stop" then
      if not (FA.IsFinding(word) and FA.DryStop("Farm: stopped looking for " .. what .. ".")) then
        T.Print("Farm: not looking for " .. what .. ".")
      end
    else
      FA.Find(word)
    end
  elseif word == "on" or word == "off" then
    FA.SetOn(word == "on")
    T.Print("Farm tracker: " .. (FA.GetOn() and "on" or "off") .. ".")
  elseif word == "hud" then
    local a = args:lower()
    FA.SetHud(a == "on" or (a ~= "off" and not FA.GetHud()))
    T.Print(FA.HUD_NAME .. ": " .. (FA.GetHud() and "on (it shows while a crop needs water, is ready, or comes due)"
      or "off") .. ".")
  elseif word == "debug" then
    for _, l in ipairs(FA.DebugLines()) do T.Print(l) end
  else
    T.Print("Use /" .. T.commands[1] .. " farm (the window), farm list, farm forget <plant>, farm add, farm hud"
      .. " [on|off], farm on|off, farm debug or farm probe.")
  end
end)
