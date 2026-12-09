-- Toolbox: dailydetail.lua
-- The "Loot Tracker" window (/toolbox loot, dd; it was "Today Detailed"): today's totals plus every
-- item gained, with counts. Pops up when the Today window is hovered (daily.lua), or
-- can be pinned open like XP Detailed.
--
-- Rows can't be reordered and creating elements quickly is capped (~500 burst, then
-- ~200/s), so the list is never rebuilt on a timer. New item names are appended (a
-- batch sorted by count) and after that only the counts change. When the window is
-- shown and the rows are out of order, the list is rebuilt sorted, at most once every
-- DD.RESORT_SECONDS; rows are capped at DD.MAX_ROWS (4 elements each) to stay well
-- inside the burst.
--
-- Views (API 18 clients; a "Show" dropdown): Looted (today's items, less what was crafted or
-- gathered unless the "include" option is on), Crafted (items taken off crafting stations, with the
-- crafts per recipe) and Gathered (what harvested nodes held). Switching rebuilds the rows. The
-- counts come from Toolbox.Daily (daily.lua).
--
-- Optional estimated values (Toolbox.Prices, below the window code): each row's count times
-- the item's 90-day average sale price from SotANET's public price API, and a total in the
-- header. Off by default; it also needs the player to switch Internet on for Toolbox in the
-- add-on manager. Items with no recent sales stay blank.

local T = Toolbox
local DD = {}
Toolbox.DailyDetail = DD

local UI = T.UI
local WINDOW_ID = "toolbox_daily_detail"
local GUTTER = 8
DD.MAX_ROWS = 20       -- item rows shown; the rest are summarised in one line (60 before 1.10.0, 30 to 1.11.0: the
                       -- element budget, owner 2026-12-01; review 66, the
                       -- worst case with a party past the element and text budgets; a row is about 150 characters)
DD.RESORT_SECONDS = 10 -- minimum time between sorted rebuilds

local win = nil
local el = {}          -- fixed labels by id
local rows = {}        -- item name -> { name = label, count = label, value = label }
local order = {}       -- item names in row order
local rowCount = 0
local lastRebuild = -math.huge
local listKey = nil    -- day key the rows were built for
local prefs = { open = false, values = false, view = "looted", include = false }
local popup = false
local shown = {}       -- the counts the rows show (name -> n), for the current view

DD.VIEWS = { { "looted", "Looted" }, { "crafted", "Crafted" }, { "gathered", "Gathered" }, { "runs", "Runs" } }

local HEADER_IDS = { "date", "dd_reset", "dd_today", "summary", "items_summary", "view_note", "value_summary",
                     "more", "runs_chart", "runs_chart_note", "dd_export" }
local P = {}           -- Toolbox.Prices (defined below)

local function text(id, class, extra)
  return UI.Label{ id = id, text = "", class = class, style = T.Window.TextStyle(extra) }
end

-- The value column (Estimated values): every row's value has the same MINIMUM width, from the longest value
-- shown (DD.VALUE_CHAR of the text size per character), so the counts and values line up whether a row has a
-- price or not (owner, 2026-10-04: "more table like"). A minimum, not a fixed width: a fixed one cut a big value
-- ("...336,608g") however wide the window. A row without a price shows DD.NO_PRICE (no sales on SotANET in 90
-- days) or DD.LOOKING (not looked up yet); its tooltip says which. Plain ASCII: the game's font lacks some.
-- The minimum is set only by DD.RefreshValues (T.SetStyle), never in valueStyle.
DD.VALUE_CHAR, DD.NO_PRICE, DD.LOOKING, DD.QUEST = 0.7, "--", "...", "quest"
local function valueStyle()
  return T.Window.TextStyle{ textAlign = "right", marginLeft = 8, flexShrink = 0, whiteSpace = "nowrap" }
end

-- `run` (the Runs view): that run's number, for its Beacon button. A row the game refuses part way leaves nothing
-- alive (T.BuildOrDrop, review 74); the error goes on.
local function makeRow(name, shownName, run)
  local nameLabel = UI.Label{ text = shownName or name, class = "text",
    style = T.Window.TextStyle{ flexGrow = 1, flexShrink = 1 } }
  local countLabel = UI.Label{ text = "", class = "text",
    style = T.Window.TextStyle{ textAlign = "right", marginLeft = 6 } }
  local valueLabel = UI.Label{ text = "", class = "text", visible = prefs.values == true,   -- (dim was too light)
    style = valueStyle() }
  local children = { nameLabel, countLabel, valueLabel }
  local mark = nil
  if run then
    mark = UI.Button{ text = "Compass", visible = false, style = { marginLeft = 6, flexShrink = 0 },
      tooltip = DD.MARK_TIP, onClick = function() DD.MarkRun(run) end }
    children[4] = mark
  end
  el.list:Add(UI.Row{ style = { alignItems = "center" }, children = children })
  return { name = nameLabel, count = countLabel, value = valueLabel, mark = mark }
end
local function addRow(name, shownName, run)
  if rowCount >= DD.MAX_ROWS then return false end
  rows[name] = T.BuildOrDrop(makeRow, name, shownName, run)
  rowCount = rowCount + 1
  order[rowCount] = name
  return true
end

-- The day as the Loot Tracker shows it: since its Reset (Toolbox.Daily.RunOf), or the whole day. The run's
-- copy is made again only when a count it reads changed (the window refreshes every tick it's shown).
local runDay = nil
local runFrom = {}                    -- what runDay was made from (compared field by field: no garbage per tick)
function DD.Day()
  local day = T.Daily.day
  if not day or type(day.since) ~= "table" then return day end
  local c, g = day.craft or {}, day.gather or {}
  local now = runFrom
  if runDay == nil or now[1] ~= T.Daily.itemsVersion or now[2] ~= day.key or now[3] ~= day.gold
      or now[4] ~= day.kills or now[5] ~= c.n or now[6] ~= c.xp or now[7] ~= g.nodes or now[8] ~= g.xp
      or now[9] ~= day.since then
    now[1], now[2], now[3], now[4], now[5] = T.Daily.itemsVersion, day.key, day.gold, day.kills, c.n
    now[6], now[7], now[8], now[9] = c.xp, g.nodes, g.xp, day.since
    runDay = T.Daily.RunOf(day)
  end
  return runDay
end

-- Reset: the Loot Tracker counts from now; Show all of today: from midnight again (Toolbox.Daily's run).
function DD.ResetRun()
  if not T.Daily.ResetRun() then return false end
  DD.Refresh(true)
  return true
end

function DD.EndRun()
  if not T.Daily.EndRun() then return false end
  DD.Refresh(true)
  return true
end

-- Which list the rows hold: the day, the view, and the run (a reset starts the list again; a filed run changes
-- the Runs view).
local function listKeyOf(day)
  return day.key .. "/" .. DD.View() .. "/" .. tostring(T.Daily.RunStart()) .. "/" .. T.Daily.runsVersion
end

-- ---------------------------------------------------------------------------
-- The Runs view (owner, 2026-10-07): the last runs, newest first: when and where, how long, and per hour of play
-- the gold (the count column) and the estimated loot value (the value column, with estimated values on).
-- ---------------------------------------------------------------------------
local function perHour(n, played)
  local rate = T.Daily.PerHour(n, played)
  return rate and T.FormatNumber(rate) or "--"
end

-- "14:32 Novia (47m)", the date first for another day's run.
function DD.RunLabel(r)
  local _, today = T.Today()
  local when = (r.date ~= "" and r.date ~= today) and (r.date .. " ") or ""
  when = when .. (r.at ~= "" and r.at or "--:--")
  return when .. (r.scene ~= "" and (" " .. r.scene) or "") .. " (" .. T.Daily.Duration(r.played) .. ")"
end

-- Where a run was played most (Toolbox.Daily.MainSpot): its spot if well formed, else nil.
function DD.RunSpot(r)
  local p = type(r) == "table" and r.spot
  if type(p) ~= "table" or type(p.raw) ~= "string" or p.raw == "" then return nil end
  for _, k in ipairs({ "x", "y", "z" }) do
    local v = p[k]
    if type(v) ~= "number" or v ~= v or math.abs(v) > 100000 then return nil end
  end
  if type(p.scene) ~= "string" then p.scene = "" end   -- (a damaged save: the spot still works, unnamed)
  return p
end

-- A position as /loc writes it ("(123.45, 8.2, -90.12)"; pasted in chat it becomes a link), on API 29.
function DD.LocText(p)
  if type(ShroudFormatLocation) == "function" then
    local ok, loc = pcall(ShroudFormatLocation, p.x, p.y, p.z)
    if ok and type(loc) == "string" and loc ~= "" then return loc end
  end
  return string.format("(%d, %d, %d)", math.floor(p.x + 0.5), math.floor(p.y + 0.5), math.floor(p.z + 0.5))
end

-- The Beacon button (owner, 2026-10-08): marks a run's spot on the compass and map with the game's beacon, the
-- one /beacon sets. Only on a click (it replaces the player's own beacon), and only in that run's scene: the
-- beacon marks a spot in the scene you're in.
DD.MARK_TIP = "Point your compass at where this run was played most (it's the game's beacon, so it replaces any"
  .. " beacon you set). Works in that run's scene."

function DD.MarkRun(i)
  local r = DD.RunsList()[i]
  local p = DD.RunSpot(r)
  if not p then
    T.Print("That run has no spot recorded.")
    return false
  end
  local where = p.scene ~= "" and p.scene or "another scene"
  local okRaw, raw = pcall(T.SceneRaw)
  if not (okRaw and raw == p.raw) then
    T.Print("That run was in " .. where .. ". The compass points at a spot in the scene you're in: go"
      .. " there and click Compass again.")
    return false
  end
  local ok, set = pcall(ShroudSetBeacon, p.x, p.y, p.z, "Loot run " .. (r.at ~= "" and r.at or ""))
  if not (ok and set) then
    T.Print("The game didn't set the beacon right now; try again in a moment.")
    return false
  end
  T.Print("Your compass points where your " .. (r.at ~= "" and (r.at .. " ") or "") .. "run was played most: "
    .. where .. " " .. DD.LocText(p) .. " (the game's beacon: /beacon clear removes it).")
  return true
end

-- Run markers (API 30, our request 20; the owner's plan of 2026-10-10): each filed run whose spot is in the scene
-- you're in gets a marker of Toolbox's own on the region map and minimap (a flag), labelled with its time, the note
-- what it brought in. The game keeps an add-on's markers per scene for the session, so they're set on arrival:
-- DD.SyncMarkers (from T.Tick) acts only when the scene, the character, the runs or the setting change, and a
-- refusal (PvP, loading) is tried again after DD.MARKER_RETRY s. Ids come from the run's date and time, so filing a
-- new run moves none (a move within 10 s is refused). The Beacon button stays: markers never reach the compass.
DD.MARKER_ICON = "flag"
DD.MARKER_COLOR = "#e8c060"             -- the game takes #rgb only (no theme token): close to @gold
DD.MARKER_RETRY = 30
local markers = { raw = nil, who = nil, version = nil, on = nil, retryAt = -math.huge, count = 0 }

function DD.HasMarkers()
  return type(ShroudSetMapMarker) == "function" and type(ShroudGetMapMarkers) == "function"
    and type(ShroudRemoveMapMarker) == "function"
end

-- A run's marker id ("run-2026-10-12-1432"; [A-Za-z0-9_.-], at most 32), or "run-<n>" for one without a time.
function DD.MarkerId(r, i)
  local id = "run-" .. tostring(r.date or "") .. "-" .. tostring(r.at or ""):gsub(":", "")
  if not id:find("^run%-%d+%-%d+%-%d+%-%d+$") then id = "run-" .. i end
  return id
end

function DD.MarkerNote(r)
  local F = T.FormatNumber
  local lines = {
    "Started " .. (r.at ~= "" and r.at or "?") .. (r.date ~= "" and (" on " .. r.date) or "") .. ", "
      .. T.Daily.Duration(r.played),
    "Gold " .. F(r.gold) .. " (" .. perHour(r.gold, r.played) .. "/h), kills " .. F(r.kills),
    F(r.items) .. " items" .. ((r.nodes or 0) > 0 and (", " .. F(r.nodes) .. " nodes") or ""),
  }
  if type(r.value) == "number" then lines[#lines + 1] = "Loot value about " .. P.Format(r.value) end
  local note = table.concat(lines, "\n")
  if #note > 200 then note = note:sub(1, 200) end
  return note
end

local function markerOptions(r)
  return { label = "Loot run " .. (r.at ~= "" and r.at or ""), icon = DD.MARKER_ICON, color = DD.MARKER_COLOR,
           note = DD.MarkerNote(r) }
end

function DD.SyncMarkers()
  if not DD.HasMarkers() then return end
  local okRaw, raw = pcall(T.SceneRaw)
  if not okRaw or type(raw) ~= "string" or raw == "" then return end
  local who, version, on = T.CharacterName(), T.Daily.runsVersion, DD.GetMarkers()
  if raw == markers.raw and who == markers.who and version == markers.version and on == markers.on then return end
  if T.Now() < markers.retryAt then return end
  markers.raw, markers.who, markers.version, markers.on = raw, who, version, on
  local want, ids = {}, {}
  if on then
    for i, r in ipairs(T.Daily.Runs()) do
      local p = DD.RunSpot(r)
      if p and p.raw == raw then
        local id = DD.MarkerId(r, i)
        if ids[id] then id = "run-" .. i end           -- two runs filed in one minute
        ids[id] = true
        want[#want + 1] = { id = id, p = p, r = r }
      end
    end
  end
  local okList, have = pcall(ShroudGetMapMarkers)
  for _, m in ipairs(okList and T.List(have) or {}) do        -- ours no longer wanted (a run dropped, switched off)
    local id = T.Field(m, "id")
    if type(id) == "string" and id:sub(1, 4) == "run-" and not ids[id] then pcall(ShroudRemoveMapMarker, id) end
  end
  local failed = nil
  for _, w in ipairs(want) do
    local ok, set, reason = pcall(ShroudSetMapMarker, w.id, w.p.x, w.p.y, w.p.z, markerOptions(w.r))
    if not (ok and set == true) then failed = ok and tostring(reason) or "error" end
  end
  DD.markerFailed = failed
  markers.count, markers.countRaw = #want, raw
  if failed then
    markers.raw, markers.retryAt = nil, T.Now() + DD.MARKER_RETRY
  else
    markers.retryAt = -math.huge
  end
end

-- How many run flags were put up in scene `raw` (the map title names them).
function DD.MarkersIn(raw) return markers.countRaw == raw and markers.count or 0 end

function DD.GetMarkers() return prefs.markers ~= false end

function DD.SetMarkers(on)
  prefs.markers = on == true
  DD.SavePrefs()
  markers.retryAt = -math.huge
  DD.SyncMarkers()
  T.Config.Sync()
end

function DD.RunTooltip(r)
  local F = T.FormatNumber
  local where = r.scene ~= "" and (" in " .. r.scene) or ""
  local lines = {
    "Started " .. (r.at ~= "" and r.at or "?") .. (r.date ~= "" and (" on " .. r.date) or "") .. where .. "; "
      .. T.Daily.Duration(r.played) .. " of play.",
    "Gold " .. F(r.gold) .. " (" .. perHour(r.gold, r.played) .. "/h), kills " .. F(r.kills) .. " ("
      .. perHour(r.kills, r.played) .. "/h).",
    F(r.items) .. " items (" .. F(r.kinds) .. " kinds)" .. ((r.nodes or 0) > 0 and (", " .. F(r.nodes)
      .. " nodes gathered (" .. perHour(r.nodes, r.played) .. "/h)") or "") .. ".",
  }
  if type(r.byKind) == "table" then
    local list = {}
    for kind, n in pairs(r.byKind) do
      if type(kind) == "string" and type(n) == "number" then list[#list + 1] = { kind = kind, n = n } end
    end
    table.sort(list, function(x, y)
      if x.n ~= y.n then return x.n > y.n end
      return x.kind < y.kind
    end)
    local kinds = T.Daily.KindsText(list)
    if kinds then lines[#lines + 1] = kinds .. "." end
  end
  local p = DD.RunSpot(r)
  if p then
    lines[#lines + 1] = "Played most around " .. DD.LocText(p) .. (p.scene ~= "" and (" in " .. p.scene) or "")
      .. (DD.HasMarkers() and DD.GetMarkers() and ". A flag marks it on your map there; Compass points you to it."
        or ". Compass points you to it.")
  end
  if type(r.value) == "number" then
    lines[#lines + 1] = "Estimated loot value " .. P.Format(r.value) .. " (" .. P.Format(T.Daily.PerHour(r.value,
      r.played) or 0) .. "/h), from SotANET prices when the run ended."
  end
  return table.concat(lines, "\n")
end

-- The estimated value of a run's looted items (what the Looted view adds up), or nil with values off or no
-- price known. Called by Toolbox.Daily.FileRun as a run ends.
function DD.RunValue(run)
  if not prefs.values then return nil end
  local total, priced = 0, 0
  for name, n in pairs(DD.Counts(run, "looted", prefs.include)) do
    local each = name ~= T.Daily.OTHER and P.Average(name)
    if each then total, priced = total + n * each, priced + 1 end
  end
  if priced == 0 then return nil end
  return total
end

-- The Runs view's chart (owner, 2026-10-07): one bar per run, oldest on the left, as tall as its loot value per
-- hour (estimated values on and priced) or else its gold per hour; the best run's bar green. One element per bar
-- (Toolbox.Window's XP chart does the same), made the first time the Runs view shows: built with the window they
-- pushed a character switch's rebuild past the game's element-creation rate. An unused bar is a transparent 1 px
-- block, so the others don't slide.
DD.RUN_COL_W, DD.RUN_COL_GAP, DD.RUN_CHART_H = 14, 3, 36
DD.CHART_EMPTY = "#00000000"
local runCols = {}

local function runColumnStyle(h, color)
  if h <= 0 then return { height = 1, marginTop = DD.RUN_CHART_H - 1, backgroundColor = DD.CHART_EMPTY } end
  return { height = h, marginTop = DD.RUN_CHART_H - h, backgroundColor = color }
end

local function runsChart()
  runCols = {}
  return UI.Row{ id = "runs_chart", visible = false,
    style = { marginTop = 4, height = DD.RUN_CHART_H, alignItems = "start" }, children = {} }
end

-- The bars, the first time they're needed: all or none (a set the game refuses part way goes, and is made again
-- the next time; review 74).
local function makeRunCols()
  local cols = {}
  for i = 1, T.Daily.RUNS_KEEP do
    local style = runColumnStyle(0)
    style.width, style.marginLeft = DD.RUN_COL_W, i > 1 and DD.RUN_COL_GAP or 0
    cols[i] = el.runs_chart:Add(UI.Column{ style = style, tooltip = "" })
  end
  return cols
end
local function ensureRunCols()
  if #runCols > 0 or not el.runs_chart then return end
  runCols = T.BuildOrDrop(makeRunCols)
end

-- Fills the chart from `list` (newest first). Returns the line under it.
local function fillRunsChart(list)
  if #list > 0 then ensureRunCols() end
  local useValue = false
  if prefs.values then
    for _, r in ipairs(list) do
      if type(r.value) == "number" then useValue = true end
    end
  end
  local rates, best, peak = {}, nil, 0
  for i, r in ipairs(list) do
    local n = useValue and (type(r.value) == "number" and r.value or 0) or r.gold
    rates[i] = T.Daily.PerHour(n, r.played) or 0
    if rates[i] > peak then peak, best = rates[i], i end
  end
  local count = #list
  for slot, col in ipairs(runCols) do
    local i = count - slot + 1                -- oldest on the left
    local r = list[i]
    if r then
      local h = peak > 0 and math.max(1, math.floor(DD.RUN_CHART_H * rates[i] / peak + 0.5)) or 1
      T.SetStyle(col, runColumnStyle(h, i == best and "@green" or "@gold"))
      T.SetTooltip(col, DD.RunLabel(r) .. "\n" .. (useValue and P.Format(rates[i]) or T.FormatNumber(rates[i]))
        .. (useValue and "/h loot value" or " gold/h"))
    else
      T.SetStyle(col, runColumnStyle(0))
      T.SetTooltip(col, "")
    end
  end
  if not best then return "" end
  local what = useValue and "Loot value per hour" or "Gold per hour"
  local top = useValue and P.Format(rates[best]) or (T.FormatNumber(rates[best]) .. "g")
  return what .. ", oldest to newest. Best: " .. top .. "/h, " .. DD.RunLabel(list[best]) .. "."
end

-- Saving the runs to a file (API 51, T.Data; owner, 2026-11-14): loot-runs-<character>.json = { toolbox =
-- "loot_runs", v = 1, character, exported = date, runs = { the loot_runs entries } }, newest first. Each save adds this
-- character's kept runs to the ones the file has (the same date, start, scene and play time are one run), at most
-- DD.EXPORT_MAX: a history longer than the D.RUNS_KEEP kept in the game, for a spreadsheet.
DD.EXPORT_MAX = 500
-- The run history (owner, 2026-12-01; API 51): every run filed is added to that file too (DD.SaveHistory, from
-- Toolbox.Daily.FileRun), so the Runs view lists the last DD.MAX_ROWS of up to DD.EXPORT_MAX (DD.RunsList: the file
-- read once a character, the kept runs merged in as they're filed), and a totals line sums them all
-- (DD.TotalsText). The chart and the map flags stay the D.RUNS_KEEP kept in the game. A write the game refuses (one a
-- file per 10 s) is tried again after DD.HISTORY_RETRY s (DD.HistoryTick, from T.Tick). Without data files: the kept
-- runs only, as before.
DD.HISTORY_RETRY = 11
local history = { who = nil, list = nil, version = nil, unsaved = false, retryAt = -math.huge }

local function runId(r)
  return tostring(r.date) .. "|" .. tostring(r.at) .. "|" .. tostring(r.scene) .. "|" .. tostring(r.played)
end
local function runOrder(a, b)
  local ka, kb = tostring(a.date) .. " " .. tostring(a.at), tostring(b.date) .. " " .. tostring(b.at)
  return ka > kb
end

-- `kept` and `older` merged (the same date, start, scene and play time are one run), newest first, at most
-- DD.EXPORT_MAX; and how many of `kept` weren't in `older`. Pure.
function DD.MergeRuns(kept, older)
  local list, seen, had, added = {}, {}, {}, 0
  for _, r in ipairs(older) do
    if T.Daily.IsRun(r) then had[runId(r)] = true end
  end
  for _, r in ipairs(kept) do
    local id = runId(r)
    if not seen[id] then
      seen[id] = true
      list[#list + 1] = r
      if not had[id] then added = added + 1 end
    end
  end
  for _, r in ipairs(older) do
    if T.Daily.IsRun(r) and not seen[runId(r)] then
      seen[runId(r)] = true
      list[#list + 1] = r
    end
  end
  table.sort(list, runOrder)
  while #list > DD.EXPORT_MAX do list[#list] = nil end
  return list, added
end

-- The runs a file holds (another player's file is checked run by run: T.Daily.IsRun), or an empty list.
local function readRunsFile(file)
  local old = T.Data.Read(file)                  -- (none yet: notFound)
  if type(old) == "table" and old.toolbox == "loot_runs" and type(old.runs) == "table" then return old.runs end
  return {}
end

-- Every run this character has: the file's and the kept ones, newest first (the kept ones alone without data files).
function DD.RunsList()
  local kept = T.Daily.Runs()
  if not T.Data.Has() then return kept end
  local who = T.PlayerName()
  if not who then return kept end
  if history.who ~= who or history.list == nil then
    history.who, history.unsaved, history.retryAt = who, false, -math.huge
    history.list = DD.MergeRuns(kept, readRunsFile(T.Data.FileName("loot-runs", who)))
    history.version = T.Daily.runsVersion
  elseif history.version ~= T.Daily.runsVersion then   -- a run filed since: merged in
    history.list = DD.MergeRuns(kept, history.list)
    history.version = T.Daily.runsVersion
  end
  return history.list
end

local function writeRuns(who, list)
  local _, today = T.Today()
  return T.Data.Write(T.Data.FileName("loot-runs", who), { toolbox = "loot_runs", v = 1, character = who,
    exported = type(today) == "string" and today or "", runs = list })
end

-- A run was filed (Toolbox.Daily.FileRun): the history file gets it.
function DD.SaveHistory()
  if not T.Data.Has() then return false end
  local who = T.PlayerName()
  if not who then return false end
  local list = DD.RunsList()
  local ok = writeRuns(who, list)
  history.unsaved = not ok
  history.retryAt = ok and -math.huge or (T.Now() + DD.HISTORY_RETRY)
  return ok
end

-- From T.Tick: a refused history write tried again.
function DD.HistoryTick()
  if history.unsaved and T.Now() >= history.retryAt and history.who == T.PlayerName() then DD.SaveHistory() end
end

-- "Save runs to a file": the kept runs added to the file's (the history keeps it so already; this says how many
-- were new to it).
function DD.ExportRuns()
  if not T.Data.Has() then return nil, T.Data.Why("missing") end
  local who = T.PlayerName()
  if not who then return nil, "no character is in the world" end
  local file = T.Data.FileName("loot-runs", who)
  local older = readRunsFile(file)
  local list, added = DD.MergeRuns(DD.RunsList(), older)
  local ok, why = writeRuns(who, list)
  if not ok then return nil, T.Data.Why(why) end
  history.list, history.unsaved = list, false
  return file, #list, added
end

-- The totals of every run listed (owner, 2026-12-01): "All 57 runs since 2026-10-07: 31h 20m of play, gold 120,000
-- (3,800/h), 4,000 items, loot value 500,000 (16,000/h over the 40 priced)". Pure; "" for none.
function DD.TotalsText(list)
  if #list == 0 then return "" end
  local F = T.FormatNumber
  local played, gold, items, value, valuedPlay, priced, first = 0, 0, 0, 0, 0, 0, nil
  for _, r in ipairs(list) do
    played, gold, items = played + r.played, gold + r.gold, items + (tonumber(r.items) or 0)
    if type(r.value) == "number" then
      value, valuedPlay, priced = value + r.value, valuedPlay + r.played, priced + 1
    end
    if type(r.date) == "string" and r.date ~= "" and (first == nil or r.date < first) then first = r.date end
  end
  local line = (#list == 1 and "Your run" or ("All " .. #list .. " runs")) .. (first and (" since " .. first) or "")
    .. ": " .. T.Daily.Duration(played) .. " of play, gold " .. F(gold) .. " (" .. perHour(gold, played) .. "/h), "
    .. F(items) .. " items"
  if priced > 0 then
    line = line .. ", loot value " .. P.Format(value) .. " (" .. P.Format(T.Daily.PerHour(value, valuedPlay) or 0)
      .. "/h" .. (priced < #list and (" over the " .. priced .. " priced") or "") .. ")"
  end
  return line .. "."
end

-- The rows of the Runs view (made by rebuildList; text set here).
local function fillRuns()
  local list = DD.RunsList()
  local values, longest = {}, 3
  for i, r in ipairs(list) do
    local v = "--"
    if type(r.value) == "number" then v = P.Format(T.Daily.PerHour(r.value, r.played) or 0) .. "/h" end
    values[i] = v
    if #v > longest then longest = #v end
  end
  local minWidth = math.ceil(longest * T.Window.GetFont() * DD.VALUE_CHAR) + 2
  for i, r in ipairs(list) do
    local row = rows["run" .. i]
    if row then
      T.SetText(row.count, perHour(r.gold, r.played) .. "g/h")
      T.SetTooltip(row.count, "Gold picked up per hour of play")
      T.SetTooltip(row.name, DD.RunTooltip(r))
      T.SetVisible(row.value, prefs.values == true)
      T.SetText(row.value, values[i])
      T.SetStyle(row.value, { minWidth = minWidth })
      T.SetTooltip(row.value, "Estimated loot value per hour of play (SotANET prices when the run ended)")
      T.SetVisible(row.mark, DD.RunSpot(r) ~= nil)
    end
  end
  local chartNote = fillRunsChart(T.Daily.Runs())       -- the chart: the last D.RUNS_KEEP
  T.SetVisible(el.runs_chart, #list > 0)
  T.SetText(el.runs_chart_note, chartNote)
  T.SetVisible(el.runs_chart_note, chartNote ~= "")
  local listed = math.min(#list, DD.MAX_ROWS)
  T.SetText(el.items_summary, #list == 0 and "No runs yet"
    or ("Last " .. listed .. (listed < #list and (" of " .. #list) or "") .. (#list == 1 and " run" or " runs")
      .. ", newest first"))
  local note = #list == 0 and ("Press Reset to start a run. It's kept here when you press Reset again or Show"
    .. " all of today, or at midnight (if it lasted a minute).") or "Hover a run for its numbers."
  T.SetText(el.view_note, note)
  T.SetTooltip(el.view_note, "")
  T.SetVisible(el.view_note, true)
  T.SetVisible(el.value_summary, false)
  local totals = DD.TotalsText(list)                   -- every run listed, past the rows too
  T.SetText(el.more, totals)
  T.SetTooltip(el.more, T.Data.Has() and ("Every run kept in Toolbox's data folder (up to " .. DD.EXPORT_MAX
    .. ", loot-runs-<character>.json)") or ("The last " .. T.Daily.RUNS_KEEP .. " runs"))
  T.SetVisible(el.more, totals ~= "")
end

-- The view in use: the saved one, or Looted where the client has no crafting results.
function DD.View()
  if not T.Daily.HasResults() then return "looted" end
  return prefs.view
end

-- name -> count for a view of a day (Looted leaves crafted and gathered items out unless included).
function DD.Counts(day, view, include)
  if view == "runs" then return {} end   -- (the Runs view lists runs, not items: fillRuns)
  if view == "crafted" then return day.crafted end
  if view == "gathered" then return day.gathered end
  if include or not T.Daily.HasResults() then return day.items end
  local out = {}
  for name in pairs(day.items) do
    local n = T.Daily.Looted(day, name)
    if n > 0 then out[name] = n end
  end
  return out
end

local function sortedNames(counts)
  local names = {}
  for name in pairs(counts) do names[#names + 1] = name end
  table.sort(names, function(x, y)
    if counts[x] ~= counts[y] then return counts[x] > counts[y] end
    return x < y
  end)
  return names
end

-- (Re)creates the item rows for the current day and view, sorted by count.
local function rebuildList()
  el.list:Clear()
  rows, order, rowCount = {}, {}, 0
  lastRebuild = T.Now()
  local day = DD.Day()
  listKey = day and listKeyOf(day)
  if not day then return end
  shown = DD.Counts(day, DD.View(), prefs.include)
  if DD.View() == "runs" then
    for i, r in ipairs(DD.RunsList()) do
      if not addRow("run" .. i, DD.RunLabel(r), i) then break end
    end
    return
  end
  for _, name in ipairs(sortedNames(shown)) do
    if not addRow(name) then break end
  end
end

local makeWindow = nil           -- (below)
-- The Loot Tracker, built through T.BuildOrDrop: a build the creation cap stops part way leaves nothing
-- alive (review 74); the error goes on to the caller as before.
local function build()
  local ok, err = pcall(T.BuildOrDrop, makeWindow)
  if not ok then
    win = nil
    error(err, 0)
  end
end
-- The Runs view's "Save runs to a file" (API 51), or an empty label without data files (nothing nil in a spec).
local function exportButton()
  if not T.Data.Has() then return UI.Label{ id = "dd_export", text = "", visible = false } end
  return UI.Button{ id = "dd_export", text = "Save runs to a file", visible = false, style = { marginTop = 2 },
    tooltip = "Add the runs kept in the game to your runs file in Toolbox's data folder (Lua/AddonData). Each run"
      .. " goes there as it ends anyway; this adds ones from before",
    onClick = function()
      local file, n, added = DD.ExportRuns()
      local said = file and (T.Data.WrittenNote(file) .. ": " .. n .. (n == 1 and " run" or " runs") .. " in it, "
        .. added .. " new.") or ("Couldn't save them: " .. n .. ".")
      T.Print(said)
    end }
end

makeWindow = function()
  win = UI.Window{
    id = WINDOW_ID, title = "Loot Tracker",
    width = 240, height = 260, minWidth = 170, minHeight = 60,
    x = prefs.x or T.Window.DEFAULT_X, y = prefs.y or T.Window.DEFAULT_Y,   -- never nil in a spec
    escCloses = true,
    onClose = function()
      prefs.open = false
      popup = false
      DD.SavePrefs()
      T.Daily.PopupClosed()
      T.Config.Sync()
    end,
    onHover = function(_, over) T.Daily.PopupHover("window", over) end,
    style = { paddingTop = 4, paddingBottom = 4 },
    children = {
      UI.Column{ id = "header", style = { paddingLeft = GUTTER, paddingRight = GUTTER },
        onHover = function(_, over) T.Daily.PopupHover("header", over) end,
        children = {
          UI.Row{ style = { alignItems = "center" }, children = {
            text("date", "title", { flexGrow = 1 }),
            UI.Button{ id = "dd_reset", text = "Reset", style = { marginLeft = 4 },
              tooltip = "Count from now (a new run). The Today window keeps the whole day; Show all of today"
                .. " brings it back here too",
              onClick = function() DD.ResetRun() end },
          } },
          UI.Button{ id = "dd_today", text = "Show all of today", visible = false, style = { marginTop = 2 },
            tooltip = "Back to everything since midnight", onClick = function() DD.EndRun() end },
          text("summary", "text"),
          UI.Row{ id = "view_row", visible = T.Daily.HasResults(), style = { alignItems = "center", marginTop = 3 },
            children = {
              UI.Label{ text = "Show", class = "text", style = T.Window.TextStyle{ flexGrow = 1 } },
              T.Window.Dropdown(UI, { id = "dd_view", choices = DD.ViewLabels(), value = DD.ViewLabel(DD.View()),
                tooltip = "Looted: items gained today (crafted and gathered ones left out, unless you include"
                  .. " them in settings). Crafted: items taken off crafting stations. Gathered: what you harvested."
                  .. " Runs: your last runs (Reset), to compare spots.",
                onChange = function(_, label) DD.SetView(DD.ViewKey(label)) end }),
            } },
          runsChart(),
          text("runs_chart_note", "text", { whiteSpace = "wrap" }),
          text("items_summary", "heading", { marginTop = 3 }),
          text("view_note", "text", { whiteSpace = "wrap" }),
          text("value_summary", "text"),                  -- (dim was too light: owner, 2026-10-04)
          exportButton(),
        } },
      UI.Scroll{ id = "body", style = { flexGrow = 1 },
        onHover = function(_, over) T.Daily.PopupHover("body", over) end,
        children = {
          UI.Column{ id = "list", style = { paddingLeft = GUTTER, paddingRight = GUTTER } },
          UI.Column{ style = { paddingLeft = GUTTER, paddingRight = GUTTER }, children = { text("more", "text") } },
        } },
    },
  }
  el = { list = win:Find("list"), dd_view = win:Find("dd_view") }
  for _, id in ipairs(HEADER_IDS) do el[id] = win:Find(id) end
  rebuildList()
end

-- True when the rows aren't in count order (or the day's list has rows missing that
-- would fit): worth a rebuild when the window is shown.
local function outOfOrder()
  local day = DD.Day()
  if not day or DD.View() == "runs" then return false end
  local sorted = sortedNames(DD.Counts(day, DD.View(), prefs.include))
  local fit = math.min(#sorted, DD.MAX_ROWS)
  if rowCount ~= fit then return true end
  for i = 1, fit do
    if order[i] ~= sorted[i] then return true end
  end
  return false
end

-- Called whenever the window becomes visible.
local function onShown()
  if T.Now() - lastRebuild >= DD.RESORT_SECONDS and outOfOrder() then rebuildList() end
  DD.Refresh(true)
end

function DD.SavePrefs()
  T.Save("daily_detail", prefs)
end

function DD.IsShown()
  return win ~= nil and win:IsShown()
end

function DD.IsOpen()
  return prefs.open == true
end

function DD.IsPopup()
  return popup and DD.IsShown()
end

function DD.Init()
  if win then pcall(function() win:Destroy() end) end   -- started again for another character
  win = nil
  local saved = T.ReadSaved("daily_detail")
  prefs = { open = false, view = "looted" }
  popup = false
  if type(saved) == "table" then
    prefs.open = saved.open == true
    prefs.values = saved.values == true
    prefs.each = saved.each ~= false
    prefs.include = saved.include == true
    prefs.markers = saved.markers ~= false
    for _, v in ipairs(DD.VIEWS) do
      if saved.view == v[1] then prefs.view = v[1] end
    end
    if type(saved.x) == "number" and type(saved.y) == "number" then prefs.x, prefs.y = saved.x, saved.y end
  end
  build()
  if prefs.open and not win:Show() then
    T.Print("Loot Tracker window could not reopen yet; use /toolbox loot.")
  end
  onShown()
end

-- Pinned open or closed by the player. Returns true when it ends up as asked.
function DD.SetOpen(open)
  if not win then build() end
  local ok = true
  if not open then
    win:Hide()
    prefs.open, popup = false, false
  elseif win:IsShown() then
    prefs.open, popup = true, false          -- pinning a pop-up
  elseif win:Show() then
    prefs.open, popup = true, false
    onShown()
  else
    T.Print("The Loot Tracker window can't reopen right now; try again in a few seconds.")
    ok = false
  end
  DD.SavePrefs()
  T.Config.Sync()
  return ok
end

function DD.Toggle()
  return DD.SetOpen(not DD.IsOpen())
end

function DD.ShowPopup()
  if not win then build() end
  if win:IsShown() or not win:Show() then return false end
  popup = true
  onShown()
  return true
end

function DD.HidePopup()
  if popup and win then win:Hide() end
  popup = false
end

function DD.ApplyText()
  if not win then return end
  local style = T.Window.LineStyle()
  for _, id in ipairs(HEADER_IDS) do el[id]:SetStyle(style) end
  for _, r in pairs(rows) do
    r.name:SetStyle(style)
    r.count:SetStyle(style)
    r.value:SetStyle(valueStyle())
  end
  DD.RefreshValues()                    -- the value column's minimum follows the text size
end

function DD.SampleLabel()
  return DD.IsShown() and el.date or nil
end

function DD.Track()
  if T.Window.TrackPosition(win, prefs) then DD.SavePrefs() end
end

-- The list, counts and values are redrawn only when something they show changed: today's items
-- (Daily.itemsVersion), a price (Prices.version), the values setting, the day, or the window opening;
-- and once a DD.FULL_EVERY as a catch-all (it also re-queues prices past their age). It used to redo
-- all of it every second, ~10 KB/s of garbage with a full day's 250 names (stress test, 2026-09-29).
DD.FULL_EVERY = 60
local drawn = { items = nil, prices = nil, values = nil, at = -math.huge, gold = nil, kills = nil }

local function byCountThenName(counts)
  return function(x, y)
    if counts[x] ~= counts[y] then return counts[x] > counts[y] end
    return x < y
  end
end

DD.NOTE_ITEMS = 15      -- names listed on a note line (the rest summed up)

-- "Label: A 8, B 4, +3 more" for a name -> count table, most first; nil when it's empty.
local function countLine(label, counts)
  local names = sortedNames(counts)
  if #names == 0 then return nil end
  local parts = {}
  for i = 1, math.min(#names, DD.NOTE_ITEMS) do parts[i] = names[i] .. " " .. T.FormatNumber(counts[names[i]]) end
  if #names > DD.NOTE_ITEMS then parts[#parts + 1] = "+" .. (#names - DD.NOTE_ITEMS) .. " more" end
  return label .. ": " .. table.concat(parts, ", ")
end

-- The view's totals line: crafts and recipes, or nodes; or what Looted leaves out.
local function viewNote(day, view)
  local F = T.FormatNumber
  if view == "crafted" then
    local c = day.craft
    local line = "Crafts " .. F(c.n)
    if c.n > 0 then
      line = line .. " (" .. F(c.exc) .. " exceptional, " .. math.floor(c.exc * 100 / c.n) .. "%"
        .. (c.fail > 0 and (", " .. F(c.fail) .. " failed") or "") .. ")"
    end
    if c.salvaged > 0 then line = line .. ", salvaged " .. F(c.salvaged) end
    line = line .. ". XP " .. F(c.xp) .. "."
    if c.dropped > 0 then line = line .. " (+" .. F(c.dropped) .. " results the game didn't list)" end
    local recipes = {}
    for name in pairs(day.recipes) do recipes[#recipes + 1] = name end
    table.sort(recipes, function(x, y)
      if day.recipes[x].n ~= day.recipes[y].n then return day.recipes[x].n > day.recipes[y].n end
      return x < y
    end)
    for _, name in ipairs(recipes) do
      local r = day.recipes[name]
      local extra = {}
      if r.exc > 0 then extra[#extra + 1] = F(r.exc) .. " exc" end
      if r.fail > 0 then extra[#extra + 1] = F(r.fail) .. " failed" end
      line = line .. "\n" .. name .. ": " .. F(r.n) .. (r.n == 1 and " craft" or " crafts")
        .. (#extra > 0 and (" (" .. table.concat(extra, ", ") .. ")") or "")
    end
    local used = countLine("Materials used", day.used)
    if used then line = line .. "\n" .. used end
    local other = countLine("Also off stations, not made", day.station)
    if other then line = line .. "\n" .. other end
    return line
  end
  if view == "gathered" then
    local g = day.gather
    return "Nodes " .. F(g.nodes) .. (g.failed > 0 and (" (" .. F(g.failed) .. " failed)") or "")
      .. ". XP " .. F(g.xp) .. "."
      .. (g.dropped > 0 and (" (+" .. F(g.dropped) .. " harvests the game didn't list)") or "")
  end
  local lines = {}
  local kinds = T.Daily.KindsText(T.Daily.ByKind(shown, day.types), T.Daily.KINDS_SHOWN)   -- API 52's item kinds
  if kinds then lines[#lines + 1] = kinds .. "." end
  if T.Daily.HasResults() and not prefs.include and (next(day.crafted) or next(day.gathered)) then
    lines[#lines + 1] = "Crafted and gathered items are left out (see Crafted and Gathered)."
  end
  return table.concat(lines, "\n")
end

-- The view note's tooltip: every kind (Looted, API 52), or nothing.
local function viewNoteTip(day, view)
  if view ~= "looted" then return "" end
  local list = T.Daily.ByKind(shown, day.types)
  if #list == 0 then return "" end
  return T.Daily.KindsText(list) .. ".\nFrom the game's item kinds, the same in every language."
end

local SUMMARY = {
  looted = { "Items looted: ", "No items looted yet" },
  gained = { "Items gained: ", "No items gained yet" },      -- Looted with crafted and gathered in
  crafted = { "Items made: ", "Nothing crafted yet" },
  gathered = { "Items gathered: ", "Nothing gathered yet" },
}

-- "Gold 1,240 (1,583/h)  |  Kills 38 (48/h)": per hour of a run's play, once it has lasted D.RATE_AFTER.
local function withRate(n, played)
  local rate = T.Daily.PerHour(n, played)
  if not rate then return T.FormatNumber(n) end
  return T.FormatNumber(n) .. " (" .. T.FormatNumber(rate) .. "/h)"
end

function DD.SummaryLine(day, played)
  return "Gold " .. withRate(day.gold, played) .. "  |  Kills " .. withRate(day.kills, played)
end

-- The rates' tooltip: what "per hour" is measured over.
function DD.RateTip(played)
  if not played then return "" end
  if played < T.Daily.RATE_AFTER then return "Rates per hour show after a minute of play since the reset" end
  return "Per hour over " .. T.Daily.Duration(played) .. " of play since the reset (logged-out time isn't counted)"
end

-- The title line: "Since 14:32 (47m)" during a run, else the day; Show all of today only during a run.
local function setHeader()
  local run = T.Daily.RunStart()
  if run then
    local since = run ~= "" and ("Since " .. run) or "Since your reset"
    T.SetText(el.date, since .. " (" .. T.Daily.Duration(T.Daily.RunPlayed()) .. ")")
    T.SetTooltip(el.date, "The Loot Tracker counts from your reset; the time is play time. The Today window keeps"
      .. " the whole day.")
  else
    local date, tip = T.Daily.DateText()
    T.SetText(el.date, date)
    T.SetTooltip(el.date, tip)
  end
  T.SetVisible(el.dd_today, run ~= nil)
end

function DD.Refresh(force)
  if not DD.IsShown() then return end
  local day = DD.Day()
  if not day then return end
  local now = T.Now()
  if listKeyOf(day) ~= listKey then
    rebuildList()
    force = true
  end
  -- a run's play time moves its header and rates once a minute (owner, 2026-10-04)
  local played = T.Daily.RunPlayed()
  local minute = played and math.floor(played / 60) or -1
  if day.gold ~= drawn.gold or day.kills ~= drawn.kills or minute ~= drawn.minute then
    drawn.gold, drawn.kills = day.gold, day.kills
    T.SetText(el.summary, DD.SummaryLine(day, played))
    T.SetTooltip(el.summary, DD.RateTip(played))
  end
  if minute ~= drawn.minute then
    drawn.minute = minute
    setHeader()
    if prefs.values then T.SetText(el.value_summary, DD.ValueLine()) end
  end
  if not (force or drawn.items ~= T.Daily.itemsVersion or drawn.prices ~= P.version
      or drawn.values ~= prefs.values or now - drawn.at >= DD.FULL_EVERY) then
    if prefs.values then T.SetText(el.value_summary, DD.ValueLine()) end   -- its status can change with time
    return
  end
  drawn.items, drawn.prices, drawn.values, drawn.at = T.Daily.itemsVersion, P.version, prefs.values, now
  setHeader()
  local view = DD.View()
  shown = DD.Counts(day, view, prefs.include)
  T.SetVisible(el.dd_export, view == "runs" and T.Data.Has() and #T.Daily.Runs() > 0)
  if view == "runs" then
    fillRuns()
    return
  end
  T.SetVisible(el.runs_chart, false)          -- (the Runs view's)
  T.SetVisible(el.runs_chart_note, false)

  local kinds, total, new = 0, 0, {}
  for name, n in pairs(shown) do
    kinds, total = kinds + 1, total + n
    if not rows[name] then new[#new + 1] = name end
  end
  -- Append new names highest count first, so a batch lands in a sensible order.
  if #new > 1 then table.sort(new, byCountThenName(shown)) end
  for _, name in ipairs(new) do
    if not addRow(name) then break end
  end
  for name, r in pairs(rows) do T.SetText(r.count, T.FormatNumber(shown[name] or 0)) end
  DD.RefreshValues()
  local hidden = kinds - rowCount
  local words = SUMMARY[view]
  if view == "looted" and (prefs.include or not T.Daily.HasResults()) then words = SUMMARY.gained end
  T.SetText(el.items_summary, kinds == 0 and words[2]
    or (words[1] .. T.FormatNumber(total) .. " (" .. kinds .. (kinds == 1 and " kind)" or " kinds)")))
  local note = viewNote(day, view)
  T.SetText(el.view_note, note)
  T.SetTooltip(el.view_note, viewNoteTip(day, view))
  T.SetVisible(el.view_note, note ~= "")

  local notes = {}
  if hidden > 0 then notes[#notes + 1] = "+" .. hidden .. " more kinds not listed" end
  if view == "looted" and day.dropped > 0 then
    notes[#notes + 1] = "+" .. day.dropped .. " kinds the game didn't itemise"
  end
  if prefs.values and hidden > 0 then notes[#notes + 1] = "the value includes them" end
  T.SetText(el.more, table.concat(notes, "; "))
  T.SetTooltip(el.more, "")
  T.SetVisible(el.more, #notes > 0)
end

-- The value column and the header's value line (estimated values on), or hides them.
local valued = { total = 0, priced = 0, kinds = 0 }   -- the totals behind the value line
function DD.RefreshValues()
  T.SetVisible(el.value_summary, prefs.values == true)
  if not prefs.values then return end
  local total, priced, kinds = 0, 0, 0
  for name, n in pairs(shown) do
    if name ~= T.Daily.OTHER and not P.IsQuest(name) then
      kinds = kinds + 1
      P.Want(name)
      local each = P.Average(name)
      if each then
        total, priced = total + n * each, priced + 1
      end
    end
  end
  local texts, longest = {}, 3
  for name in pairs(rows) do
    local each = P.Average(name)
    local n = shown[name] or 0
    local shownValue = DD.LOOKING                          -- (no "~": the game's font has no tilde)
    if each then
      shownValue = P.Format(n * each)
    elseif P.IsQuest(name) then
      shownValue = DD.QUEST
    elseif P.Known(name) then
      shownValue = DD.NO_PRICE
    end
    texts[name] = shownValue
    if #shownValue > longest then longest = #shownValue end
  end
  local minWidth = math.ceil(longest * T.Window.GetFont() * DD.VALUE_CHAR) + 2
  for name, r in pairs(rows) do
    local count = T.FormatNumber(shown[name] or 0)
    local each = DD.GetEach() and P.Average(name)
    if each then count = count .. " x " .. P.FormatEach(each) end       -- "40 x 5g", "40 x 4.5g"
    T.SetText(r.count, count)
    T.SetText(r.value, texts[name])
    T.SetStyle(r.value, { minWidth = minWidth })           -- the same for every row: they line up
    T.SetTooltip(r.value, P.Tooltip(name))
  end
  valued.total, valued.priced, valued.kinds = total, priced, kinds
  T.SetText(el.value_summary, DD.ValueLine())
end

-- The header's value line, from the last totals and the lookup status (which changes with time).
function DD.ValueLine()
  local line = P.StatusLine()
  if line then return line end
  local total, priced, kinds = valued.total, valued.priced, valued.kinds
  if kinds == 0 then return "Estimated value: nothing gained yet" end
  if priced == 0 and P.Idle() then
    local lang = P.OtherLanguage()
    if lang then return "Estimated value: none found. SotANET lists English item names; the game is in " .. lang end
    return "Estimated value: none of today's items sold recently (" .. P.SourceText() .. ")"
  end
  if priced == 0 then return "Estimated value: looking up prices on SotANET..." end
  local rate = T.Daily.PerHour(total, T.Daily.RunPlayed())
  return "Estimated value " .. P.Format(total) .. (rate and (", " .. P.Format(rate) .. "/h") or "")
    .. " (" .. priced .. " of " .. kinds .. " kinds priced, " .. P.SourceText() .. ")"
end

function DD.GetValues() return prefs.values == true end

function DD.ViewLabels()
  local out = {}
  for i, v in ipairs(DD.VIEWS) do out[i] = v[2] end
  return out
end

function DD.ViewLabel(key)
  for _, v in ipairs(DD.VIEWS) do
    if v[1] == key then return v[2] end
  end
  return DD.VIEWS[1][2]
end

-- The view key for a label or key (any case), or nil.
function DD.ViewKey(labelOrKey)
  local l = tostring(labelOrKey or ""):lower()
  for _, v in ipairs(DD.VIEWS) do
    if v[1] == l or v[2]:lower() == l then return v[1] end
  end
  return nil
end

-- Switches the view ("looted" / "crafted" / "gathered"); returns false for an unknown one or when the
-- client has no crafting results.
function DD.SetView(view)
  if not view or not DD.ViewKey(view) then return false end
  if view ~= "looted" and not T.Daily.HasResults() then return false end
  prefs.view = view
  DD.SavePrefs()
  if el.dd_view then el.dd_view:SetValue(DD.ViewLabel(view)) end
  if win then
    rebuildList()
    DD.Refresh(true)
  end
  return true
end

-- Whether Looted includes crafted and gathered items (off by default).
function DD.GetInclude() return prefs.include == true end

function DD.SetInclude(on)
  prefs.include = on == true
  DD.SavePrefs()
  if win then
    rebuildList()
    DD.Refresh(true)
  end
  T.Config.Sync()
end

-- "Show the price each" (with estimated values; ON by default, owner 2026-10-04): the count reads "40 x 5g"
-- (in the count, not a column of its own, which would add a label per row).
function DD.GetEach() return prefs.each ~= false end
function DD.SetEach(on)
  prefs.each = on == true
  DD.SavePrefs()
  DD.Refresh(true)
  T.Config.Sync()
end

function DD.SetValues(on)
  prefs.values = on == true
  DD.SavePrefs()
  for _, r in pairs(rows) do T.SetVisible(r.value, prefs.values) end
  if prefs.values then
    P.Wake()
    local note = P.LanguageNote()
    if note then T.Print("Estimated values: " .. note) end
  end
  DD.Refresh(true)
  T.Config.Sync()
end

-- ---------------------------------------------------------------------------
-- Estimated values (Toolbox.Prices): SotANET's 90-day average sale prices
-- ---------------------------------------------------------------------------
-- GET https://shroudoftheavatar.net/api/v1/receipts/prices?item=A&item=B (up to 50 names,
-- matched whole and case-insensitively) -> { items = { { item, avg90d (null: no sales in 90
-- days), sold90d, lastPrice, lastSoldAt } }, missing = { names with no sales } }.
-- Through ShroudHttpGet: the manifest declares "network" and the host, and the player must
-- switch Internet on for Toolbox in the add-on manager. Only item names are sent. Prices are
-- kept per account, across reloads and restarts, for P.MAX_AGE (3 days; 24 hours until 2026-11-14) after they
-- were fetched (by the local clock; without one, until local midnight): they barely move (90-day averages; owner,
-- 2026-11-14: fewer SotANET calls), so each name is looked up at most every 3 days. /toolbox dd values refresh
-- forgets them all. Requests are spaced P.GAP apart (the client allows about 6 a minute), one at a
-- time; one that never answers is given up after P.TIMEOUT.
-- Saved var "prices" (account scope): { v = 1, items = { [lower name] = { avg = n|false,
-- sold = n, last = "ISO date"|"", day = Toolbox.Today() key, at = Toolbox.Clock() (if any),
-- quest = true (a quest item: never looked up) } } }.
-- Quest items (API 52's isQuest on ShroudOnItemsGained's rows, P.NoteItems): not sold, so never sent to SotANET;
-- kept in the cache as { avg = false, quest = true } until a gain says otherwise, out of the value line's kinds.
-- The item card's prices (API 63, P.HasCardPrices; owner, 2026-12-07, for 1.13.0): ShroudGetInventoryItems' rows carry
-- what players paid for one in the last month (playersLow / playersHigh, playersSales), in every language. While
-- names wait (and at most every P.CARD_EVERY s) the bags are read once and a name found with a players' price takes
-- it (the middle of low and high; `game = true` in the cache), so SotANET isn't asked for it; the rest go to SotANET
-- as before. Right after login the game hasn't fetched its price list (no row has playersSales): names wait up to
-- P.CARD_WAIT s from start for it.

Toolbox.Prices = P

P.URL = "https://shroudoftheavatar.net/api/v1/receipts/prices"
P.BATCH = 50          -- names per request (the API's limit)
P.URL_MAX = 1900      -- characters: under the client's 2048 limit
P.GAP = 12            -- seconds between requests
P.RETRY = 60          -- seconds after a failed or refused request
P.TIMEOUT = 40        -- seconds before a request with no answer is given up (a reload drops it)
P.MAX_KEEP = 600      -- prices kept: about 70 KB of the account file's 256 KB (2,000 were most of it)
P.MAX_AGE = 3 * 86400 -- seconds a price is used before it is looked up again
P.CARD_EVERY = 10     -- seconds between reads of the bags for the item card's prices (API 63)
P.CARD_WAIT = 120     -- seconds from start that names wait for the game's price list

-- A connection test's steps go to chat and to the settings window's line under its button
-- (P.testStatus, shown by Toolbox.Config.Sync).
P.testStatus = ""
local function testSay(msg)
  T.Print("Price test: " .. msg)
  P.testStatus = msg
  if T.Config and T.Config.Sync then T.Config.Sync() end
end

local cache = {}      -- lower name -> { avg, sold, last, day }
P.version = 0         -- bumped when the cache changes (Loot Tracker redraws its values then)
local queue = {}      -- names (as looted) waiting for a lookup
local queued = {}     -- lower name -> true while queued or in flight
local inflight = nil  -- { id, names, at }
local nextAt = 0
local status = nil    -- nil = fine; otherwise a key of STATUS
local loaded = false
local cardAt = -math.huge     -- the last read of the bags for card prices
local cardHold = false        -- that read found the game's price list not in yet: names wait
local cardTried = {}          -- lower names looked for in the bags since queued: not read for again
local startedAt = nil         -- T.Now() of the first tick (the card prices' wait)

local STATUS = {
  needs_permission = "Estimated values: switch Internet on for Toolbox in the add-on manager",
  unavailable = "Estimated values: this game client can't reach the internet",
  disabled = "Estimated values: internet access is switched off on this server",
  quota = "Estimated values: too many lookups this session; they resume after a restart",
  failed = "Estimated values: SotANET didn't answer; trying again in a minute",
}

-- Gold for display: "1,234g", "12g", "4.5g", "<1g".
-- Gold to the nearest whole piece (owner, 2026-10-04): "1,234g", "5g"; under half a gold "<1g" (not "0g",
-- which would read as worthless).
function P.Format(g)
  if type(g) ~= "number" or g <= 0 then return "0g" end
  if g < 0.5 then return "<1g" end
  return T.FormatNumber(g) .. "g"                -- (rounds to the nearest whole number)
end

-- A price each, to 2 decimals with no trailing zeros ("4.5g", "0.25g", "1,234.67g"): a gold piece can't be split,
-- but a stack's price shared out over its items can come to a fraction (feedback, 2026-10-04). Totals stay whole.
function P.FormatEach(g)
  if type(g) ~= "number" or g <= 0 then return "0g" end
  local cents = math.floor(g * 100 + 0.5)
  if cents < 1 then return "<0.01g" end
  local whole, frac = math.floor(cents / 100), cents % 100
  local eachText = T.FormatNumber(whole)
  if frac > 0 then eachText = eachText .. (string.format(".%02d", frac):gsub("0$", "")) end
  return eachText .. "g"
end

local function key(name) return tostring(name):lower() end

local function readCache()
  if loaded then return end
  loaded = true
  local saved = T.FromSaved(ShroudGetSavedVar("prices", "account"))
  cache = {}
  P.version = P.version + 1
  if type(saved) == "table" and saved.v == 1 and type(saved.items) == "table" then
    for k, e in pairs(saved.items) do
      if type(k) == "string" and type(e) == "table" and type(e.day) == "string"
          and (e.avg == false or type(e.avg) == "number") then
        cache[k] = { avg = e.avg, sold = type(e.sold) == "number" and e.sold or 0,
                     last = type(e.last) == "string" and e.last or "", day = e.day }
        if type(e.at) == "number" then cache[k].at = e.at end
        if e.quest == true then cache[k].avg, cache[k].quest = false, true end
        if e.game == true then cache[k].game = true end
      end
    end
  end
end

local function writeCache()
  local keys = {}
  for k in pairs(cache) do keys[#keys + 1] = k end
  if #keys > P.MAX_KEEP then                 -- drop the oldest days first
    table.sort(keys, function(a, b) return cache[a].day > cache[b].day end)
    for i = P.MAX_KEEP + 1, #keys do cache[keys[i]] = nil end
  end
  T.SetSavedVar("prices", T.ForSaving({ v = 1, items = cache }), "account")
end

-- At start: a cache kept by 1.7.0 or before (2,000 prices, most of the account file's 256 KB) cut to P.MAX_KEEP at
-- once, before other account writes find the file full.
function P.KeepSize()
  readCache()
  local n = 0
  for _ in pairs(cache) do n = n + 1 end
  if n > P.MAX_KEEP then writeCache() end
end

-- The 90-day average price per unit, or nil (not looked up yet, or no recent sales).
function P.Average(name)
  readCache()
  local e = cache[key(name)]
  if e and type(e.avg) == "number" and e.avg > 0 then return e.avg end
  return nil
end

-- Whether `name` has been looked up (a price or "no sales"), not only queued.
function P.Known(name)
  readCache()
  return cache[key(name)] ~= nil
end

-- Whether `name` was gained as a quest item (API 52): it has no price and is never looked up.
function P.IsQuest(name)
  readCache()
  local e = cache[key(name)]
  return e ~= nil and e.quest == true
end

-- From ShroudOnItemsGained: notes the quest items (API 52's isQuest; absent before, so nothing changes) and
-- forgets a name's quest mark when a gain says it isn't one. Saves only when a mark changes.
function P.NoteItems(items)
  readCache()
  local changed = false
  for _, it in ipairs(T.List(items)) do
    local name, quest = T.Field(it, "name"), T.Field(it, "isQuest")
    if type(name) == "string" and name ~= "" and type(quest) == "boolean" then
      local k = key(name)
      local e = cache[k]
      if quest and not (e and e.quest) then
        local clock = T.Clock()
        cache[k] = { avg = false, sold = 0, last = "", day = T.Today(), at = clock, quest = true }
        changed = true
      elseif not quest and e and e.quest then
        cache[k] = nil
        changed = true
      end
    end
  end
  if changed then
    P.version = P.version + 1
    writeCache()
  end
end

-- A row's tooltip: the unit price and sales, or why it has none.
function P.Tooltip(name)
  readCache()
  local e = cache[key(name)]
  if not e then return "Looking up its price on SotANET..." end
  if e.quest then return "A quest item: it isn't sold, so it isn't looked up on SotANET" end
  if type(e.avg) ~= "number" then
    local note = P.LanguageNote()
    return "No sales on SotANET in the last 90 days" .. (note and ("\n" .. note) or "")
  end
  if e.game then
    return "About " .. P.FormatEach(e.avg) .. " each: what players paid in the last month (the game's item card, "
      .. T.FormatNumber(e.sold) .. (e.sold == 1 and " sale)" or " sales)")
  end
  local when = e.last ~= "" and ("; last sold " .. e.last:sub(1, 10)) or ""
  return "About " .. P.FormatEach(e.avg) .. " each: the average of " .. T.FormatNumber(e.sold)
    .. " sold in the last 90 days" .. when .. " (SotANET, from player-uploaded receipts)"
end

-- Whether a cached price is still good: under P.MAX_AGE old by the local clock, or (no clock,
-- or saved without a time) from today.
function P.Fresh(e)
  if type(e) ~= "table" then return false end
  if e.quest then return true end
  local now = T.Clock()
  if now and type(e.at) == "number" then return now >= e.at and now - e.at < P.MAX_AGE end
  return e.day == T.Today()
end

-- Queues a name for a lookup unless it has a fresh price or is already waiting.
function P.Want(name)
  readCache()
  local k = key(name)
  if queued[k] then return end
  if P.Fresh(cache[k]) then return end
  queued[k], cardTried[k] = true, nil
  queue[#queue + 1] = name
end

-- SotANET lists items by their English names, and the game names what you loot in your language: on another
-- language most lookups find nothing ("--"). The client's language (ShroudGetClientInfo): its name ("German")
-- when it isn't English, else nil (English or unknown). Read once: it changes only with a restart.
local otherLanguage = nil      -- nil = not read yet; false = English or unknown; else the language's name
function P.OtherLanguage()
  if otherLanguage == nil then
    otherLanguage = false
    local ok, info = false, nil
    if type(ShroudGetClientInfo) == "function" then ok, info = pcall(ShroudGetClientInfo) end
    local code = ok and T.Field(info, "languageCode") or nil
    if type(code) == "string" and code ~= "" and code:lower():sub(1, 2) ~= "en" then
      local name = T.Field(info, "language")
      otherLanguage = (type(name) == "string" and name ~= "") and name or code
    end
  end
  return otherLanguage or nil
end

-- The note for players on another language, or nil.
function P.LanguageNote()
  local lang = P.OtherLanguage()
  if not lang then return nil end
  return "SotANET lists items by their English names; with the game in " .. lang .. ", most items won't be"
    .. " found (--)."
end

function P.HasCardPrices()
  return type(ShroudLuaApiVersion) == "number" and ShroudLuaApiVersion >= 63
    and type(ShroudGetInventoryItems) == "function"
end

-- Where prices come from, for the header: "SotANET", or with the item card's (API 63) "game, SotANET".
function P.SourceText() return P.HasCardPrices() and "game, SotANET" or "SotANET" end

-- The card prices of the bags (pure but for the read): lower name -> { avg, sold }, and whether the game's price
-- list is in (a row with playersSales).
function P.CardPrices(items)
  local out, fetched = {}, false
  for _, it in ipairs(T.List(items)) do
    local name = T.Field(it, "name")
    local low, high, sales = T.Field(it, "playersLow"), T.Field(it, "playersHigh"), T.Field(it, "playersSales")
    if type(sales) == "number" then fetched = true end
    if type(name) == "string" and name ~= "" and type(low) == "number" and type(high) == "number"
        and T.Field(it, "noValue") ~= true and low + high > 0 then
      out[key(name)] = { avg = (low + high) / 2, sold = type(sales) == "number" and sales or 0 }
    end
  end
  return out, fetched
end

-- The waiting names with a card price take it; returns false while they wait for a read of the bags. The bags are
-- read only for names not looked for yet (a name the card doesn't price, or no longer in the bags, waits for SotANET
-- with no more reads: SotANET off or failing kept them waiting, and the bags read every P.CARD_EVERY s for good),
-- and again every P.CARD_EVERY s while the game's price list isn't in (at most P.CARD_WAIT s from start).
local function fromCards(now)
  if not cardHold then
    local fresh = false
    for _, name in ipairs(queue) do
      if not cardTried[key(name)] then
        fresh = true
        break
      end
    end
    if not fresh then return true end
  end
  if now < cardAt + P.CARD_EVERY then return false end
  cardAt, cardHold = now, false
  local ok, items = pcall(ShroudGetInventoryItems)
  if not ok or items == nil then
    for _, name in ipairs(queue) do cardTried[key(name)] = true end
    return true
  end
  local prices, fetched = P.CardPrices(items)
  if not fetched and now - (startedAt or now) < P.CARD_WAIT then
    cardHold = true
    return false
  end
  for _, name in ipairs(queue) do cardTried[key(name)] = true end
  local today, clock, rest, any = T.Today(), T.Clock(), {}, false
  for _, name in ipairs(queue) do
    local k = key(name)
    local c = prices[k]
    if c and not (cache[k] and cache[k].quest) then
      cache[k] = { avg = c.avg, sold = c.sold, last = "", day = today, at = clock, game = true }
      queued[k], any = nil, true
    else
      rest[#rest + 1] = name
    end
  end
  queue = rest
  if any then
    P.version = P.version + 1
    writeCache()
  end
  return true
end

-- True when nothing is waiting or in flight.
function P.Idle() return #queue == 0 and inflight == nil end

function P.StatusLine() return status and STATUS[status] or nil end

-- Retry now (the setting was switched on).
function P.Wake()
  nextAt, status = 0, nil
end

-- The next request's names (up to P.BATCH, the URL under P.URL_MAX) and its URL.
function P.NextBatch(names)
  local url, batch = P.URL, {}
  for _, name in ipairs(names) do
    local part = (#batch == 0 and "?item=" or "&item=") .. T.UrlEncode(name)
    if #batch >= P.BATCH or #url + #part > P.URL_MAX then break end
    url = url .. part
    batch[#batch + 1] = name
  end
  return batch, url
end

-- From Toolbox.Tick (1 s): sends the next request when it's time.
function P.Tick()
  local now = T.Now()
  if inflight then
    if now - inflight.at < P.TIMEOUT then return end
    if inflight.test then
      testSay("no answer after " .. P.TIMEOUT .. " s (network_error or a dropped request).")
    else
      for _, name in ipairs(inflight.names) do queue[#queue + 1] = name end   -- never answered
    end
    inflight = nil
  end
  if not (prefs.values or (T.Planner and T.Planner.GetPrices())) then return end   -- the planner's market line too
  local quests = 0                                  -- names marked quest items since they were queued go
  for _, name in ipairs(queue) do
    if P.IsQuest(name) then quests = quests + 1 end
  end
  if quests > 0 then
    local rest = {}
    for _, name in ipairs(queue) do
      if P.IsQuest(name) then queued[key(name)] = nil else rest[#rest + 1] = name end
    end
    queue = rest
  end
  if #queue > 0 and P.HasCardPrices() then
    startedAt = startedAt or now
    if not fromCards(now) then return end              -- the game's list isn't in yet: wait for it
  end
  if #queue == 0 or now < nextAt then return end
  if type(ShroudHttpGet) ~= "function" then
    status = "unavailable"
    return
  end
  local batch, url = P.NextBatch(queue)
  local ok, id, reason = pcall(ShroudHttpGet, url)
  if not ok then id, reason = nil, "failed" end
  if not id then
    -- Refused before anything was sent: wait, and say why in the header (a busy client is normal).
    local waits = { rate_limited = P.GAP, too_many_in_flight = P.GAP, not_permitted = P.RETRY,
                    disabled = 600, quota_exceeded = 3600 }
    local says = { not_permitted = "needs_permission", disabled = "disabled", quota_exceeded = "quota" }
    nextAt = now + (waits[reason] or P.RETRY)
    if says[reason] then
      status = says[reason]
    elseif not waits[reason] then
      status = "failed"
    end
    return
  end
  local rest = {}
  for i = #batch + 1, #queue do rest[#rest + 1] = queue[i] end
  queue = rest
  inflight = { id = id, names = batch, at = now }
  nextAt = now + P.GAP
end

-- Stores the answer for `names`: a price for each item listed, "no sales" for the rest.
function P.Apply(names, data)
  local today, clock = T.Today(), T.Clock()
  local function put(k, e)
    if cache[k] and cache[k].quest then return end      -- marked a quest item while its lookup was out
    e.day = today
    if clock then e.at = clock end
    cache[k] = e
  end
  P.version = P.version + 1
  local found = {}
  for _, it in ipairs(type(data) == "table" and type(data.items) == "table" and data.items or {}) do
    if type(it) == "table" and type(it.item) == "string" then
      local avg = type(it.avg90d) == "number" and it.avg90d or false
      put(key(it.item), { avg = avg, sold = type(it.sold90d) == "number" and it.sold90d or 0,
                          last = type(it.lastSoldAt) == "string" and it.lastSoldAt or "" })
      found[key(it.item)] = true
    end
  end
  for _, name in ipairs(names) do
    local k = key(name)
    if not found[k] then put(k, { avg = false, sold = 0, last = "" }) end
    queued[k] = nil
  end
  writeCache()
end

-- How many prices are kept.
function P.Count()
  readCache()
  local n = 0
  for _ in pairs(cache) do n = n + 1 end
  return n
end

-- /toolbox dd values refresh: forgets every cached price; what's on screen is looked up again.
function P.Forget()
  readCache()
  local n = 0
  local kept = {}
  for k, e in pairs(cache) do
    if e.quest then kept[k] = e else n = n + 1 end    -- quest marks stay: they aren't prices
  end
  cache = kept
  writeCache()
  nextAt, status = 0, nil
  P.version = P.version + 1
  DD.Refresh()
  return n
end

-- /toolbox dd values test [item]: one lookup now, whatever the setting, each step in chat. For
-- checking the connection without looting anything; the answer is kept like any other.
P.TEST_ITEM = "Iron Ore"
local REFUSALS = {
  not_permitted = "switch Internet on for Toolbox in the add-on manager",
  disabled = "internet access is switched off on this server",
  rate_limited = "too many requests just now; wait a minute",
  too_many_in_flight = "other requests are still running; try again in a few seconds",
  quota_exceeded = "the limit for this play session is used up",
  host_not_allowed = "the package doesn't declare shroudoftheavatar.net",
}
function P.Test(name)
  name = T.Trim(name)
  if name == "" then name = P.TEST_ITEM end
  if type(ShroudHttpGet) ~= "function" then
    testSay("this game client has no internet access for add-ons (no ShroudHttpGet).")
    return
  end
  if inflight then
    testSay("a lookup is already running; try again in a few seconds.")
    return
  end
  local _, url = P.NextBatch({ name })
  local ok, id, reason = pcall(ShroudHttpGet, url)
  if not ok then
    testSay("ShroudHttpGet raised an error: " .. tostring(id))
    return
  end
  if not id then
    testSay("the game refused the request: " .. tostring(reason)
      .. (REFUSALS[reason] and (" (" .. REFUSALS[reason] .. ")") or ""))
    return
  end
  testSay("asked SotANET for '" .. name .. "'...")
  inflight = { id = id, names = { name }, at = T.Now(), test = true }
  nextAt = T.Now() + P.GAP
end

-- The chat lines for a test lookup's answer.
function P.Report(name, ok, code, body, err, data)
  if not ok then
    local snippet = type(body) == "string" and body ~= "" and (": " .. body:sub(1, 120)) or ""
    testSay("failed, " .. tostring(err) .. " (HTTP " .. tostring(code) .. ")" .. snippet)
    return
  end
  if type(data) ~= "table" then
    testSay("the answer wasn't JSON: " .. tostring(body):sub(1, 120))
    return
  end
  local it = type(data.items) == "table" and data.items[1] or nil
  local note = P.LanguageNote()
  note = note and (" " .. note) or ""
  if type(it) ~= "table" or type(it.avg90d) ~= "number" then
    testSay("connected. '" .. name .. "' has no sales on SotANET in the last 90 days"
      .. " (or no item has that exact name)." .. note)
    return
  end
  testSay(string.format("connected. '%s': about %s each (90-day average), %s sold in 90 days, last sold %s.%s",
    tostring(it.item), P.FormatEach(it.avg90d), T.FormatNumber(it.sold90d or 0),
    type(it.lastSoldAt) == "string" and it.lastSoldAt:sub(1, 10) or "?", note))
end

-- ShroudOnHttpResponse (from core.lua). Returns true when the answer was ours.
function P.OnResponse(id, ok, code, body, err)
  if not inflight or id ~= inflight.id then return false end
  local names, test = inflight.names, inflight.test
  inflight = nil
  local data = ok and T.JsonDecode(body) or nil
  if test then
    P.Report(names[1], ok, code, body, err, data)
    if type(data) == "table" then P.Apply(names, data) end
    DD.Refresh()
    return true
  end
  if type(data) ~= "table" then
    -- 4xx/5xx (429 too many requests), no answer, or not JSON: try these again later
    for _, name in ipairs(names) do queue[#queue + 1] = name end
    nextAt = T.Now() + P.RETRY
    status = "failed"
    P.lastError = tostring(err or code)      -- for tests and debugging
    DD.Refresh()
    return true
  end
  status = nil
  P.Apply(names, data)
  DD.Refresh()
  return true
end
