-- Fake SotA host for headless tests. Runs under Lua 5.1 (LuaJIT) through 5.4+.
--
-- It models only what Toolbox uses, and follows the documented rules where they
-- matter for correctness:
--   * Shroud.UI constructors and Shroud.Command raise outside a callback.
--   * Constructors reject unknown fields.
--   * Saved vars live in memory and reach "disk" on flush, logout, disable/unload.
--   * /lua reload tears down UI, commands and periodics; ShroudTime keeps running.
--   * A client restart resets ShroudTime and keeps only what was flushed to disk.

local H = {}

local ROOT = (arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]")) or "."
H.ROOT = ROOT
H.PACKAGE = ROOT .. "/toolbox"

local CALLBACKS = {
  "ShroudOnStart", "ShroudOnUpdate", "ShroudOnExperienceGain", "ShroudOnExperienceChanged",
  "ShroudOnLogOut", "ShroudOnBeforeLogOut", "ShroudOnDisableScript", "ShroudOnSceneLoaded", "ShroudOnSceneUnloaded",
  "ShroudOnSocialChanged", "ShroudOnHttpResponse", "ShroudOnGuildMotdChanged", "ShroudOnTargetChanged",
  "ShroudOnSkillsChanged", "ShroudOnDeathChanged", "ShroudOnFriendStatusChanged", "ShroudOnGuildMemberStatusChanged",
  "ShroudOnPartyChanged", "ShroudOnHudLockChanged",
}

-- About the JSON the game writes for `v` (its text is escaped ASCII: no escapes in the JSON).
function H.JsonSize(v)
  local kind = type(v)
  if kind == "string" then return #v + 2 end
  if kind == "number" then return #tostring(v) end
  if kind == "boolean" then return v and 4 or 5 end
  if kind ~= "table" then return 4 end
  local n = 2
  for k, x in pairs(v) do n = n + #tostring(k) + 4 + H.JsonSize(x) end
  return n
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end
H.copy = copy

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

local S   -- current host state

H.CREATE_BURST, H.CREATE_RATE = 500, 200
H.MAX_WINDOWS = 8                     -- (30 from API 41: H.apiVersion)
H.apiVersion = nil                    -- the client's ShroudLuaApiVersion for every boot and reload (65 when nil)
H.hudLocked = nil                     -- true: the HUD starts locked (the game's default; see ShroudIsHudLocked)
H.MAX_HUD_FRAMES = 8          -- docs: HUD frames per add-on
H.MAX_ELEMENTS = 2000         -- docs: elements per add-on (live: made and not destroyed; S.live counts them)
-- Docs: "65,536 characters of text in total (labels, buttons, toggle labels, tooltips, placeholders and
-- dropdown choices all count)" per add-on. S.text counts the live elements' (S.textPeak the most seen); past
-- the limit the harness raises (what the game does isn't documented: an error each tick would get the add-on
-- disabled, so treat it as fatal).
H.MAX_TEXT = 65536

-- What an element's text costs against H.MAX_TEXT.
local TEXT_KINDS = { Label = true, Button = true, Toggle = true }
local function textCost(kind, e)
  local n = 0
  if TEXT_KINDS[kind] and type(e.text) == "string" then n = n + #e.text end
  if type(e.tooltip) == "string" then n = n + #e.tooltip end
  if type(e.placeholder) == "string" then n = n + #e.placeholder end
  if type(e.choices) == "table" then
    for _, c in ipairs(e.choices) do n = n + #tostring(c) end
  end
  return n
end
-- Charges element e's text now (after a change); raises past the limit.
local function chargeText(e)
  local cost = textCost(e.kind, e)
  local delta = cost - (e.textCharged or 0)
  if delta > 0 and (S.text or 0) + delta > H.MAX_TEXT then
    error("Shroud.UI: this add-on's text is over " .. H.MAX_TEXT .. " characters", 3)
  end
  S.text = (S.text or 0) + delta
  e.textCharged = cost
  if S.text > (S.textPeak or 0) then S.textPeak = S.text end
end

-- A player action (typing a command, clicking, changing a control) happens at human speed, long
-- after start-up, so the creation budget has refilled by then.
local function humanPace()
  if S and S.createBucket then S.createBucket.tokens = H.CREATE_BURST end
end

local function fresh(disk)
  S = {
    char = { name = "Tester", adv = 1000000, prod = 500000, advPool = 25000, prodPool = 4000, gold = 5000,
             hp = 943, focus = 700,
             present = true,
             progress = {
               adventurer = { level = 50, experience = 1000000, intoLevel = 20000, forLevel = 100000, percent = 0.2 },
               producer = { level = 40, experience = 500000, intoLevel = 5000, forLevel = 50000, percent = 0.1 },
             } },
    memory = copy(disk or {}),   -- saved vars cache: [scope][key]
    disk = copy(disk or {}),
    date = "2026-09-27",               -- what os.date("%Y-%m-%d") returns
    serverTime = "2026-09-27 12:00:00",
    files = { ["toolbox/clock.png"] = true },   -- files that exist, relative to the Lua folder
    clips = {}, clipPaths = {}, clipState = {}, pendingClips = {}, played = {}, markers = {}, mapTitles = {},
    backups = {},
    screen = { width = 1920, height = 1080, uiWidth = 1920, uiHeight = 1080, uiScale = 1, displayWidth = 1920,
               displayHeight = 1080, fullScreen = true, mode = "fullscreen" },
    buffs = {},                        -- { name, remaining, icon, debuff, tooltip } per effect
    -- ShroudGetSocialSummary(); H.setGuild / H.setMotd change it
    social = { inGuild = false, guildName = "", guildRole = "", guildMotd = "",
               guildMembers = 0, guildOnline = 0, friends = 0, friendsOnline = 0 },
    -- ShroudGetNotifications(); H.setNotes changes it
    notes = { unreadMail = 0, mailExpiring = false, ransoms = 0, newRewards = false, guildApplications = -1 },
    stats = {},                        -- { name, label, value, hidden }
    gear = {},                         -- worn items, ShroudGetEquipmentItems() fields; H.setGear
    vigor = nil,                       -- ShroudGetVigor() (API 20); nil = below Vigor's level; H.setVigor
    frames = {},
    logs = {},
    commands = {},
    keybinds = {},
    taken = {},
    periodics = {},
    windows = {},
    inCallback = false,
    showRefused = false,
    flushes = 0,
  }
  H.S = S
end

-- ---------------------------------------------------------------------------
-- API stubs
-- ---------------------------------------------------------------------------

local function need_callback(what)
  if not S.inCallback then error(what .. " called outside a callback", 3) end
end

local function scopeOf(scope)
  if type(scope) == "string" and scope:lower() == "account" then return "account" end
  -- the login screen: the game's "no character" (a late ShroudOnBeforeLogOut's writes still go to the character)
  if not S.char.present and not S.char.leaving then return "character:nochar" end
  return "character:" .. S.char.name
end

-- The game's MoonSharp raises "pattern too complex" for a lazy ".-" pattern over long text (a
-- buff description, 2026-09-28), where standard Lua copes. Model it, so tests catch it.
local LAZY_LIMIT = 120
local realFind = string.find
for _, fname in ipairs({ "match", "find", "gmatch", "gsub" }) do
  local real = string[fname]
  string[fname] = function(s, pattern, ...)
    if type(s) == "string" and #s > LAZY_LIMIT and type(pattern) == "string" and realFind(pattern, "%.%-") then
      error("pattern too complex", 2)
    end
    return real(s, pattern, ...)
  end
end

local realDate = os.date
local realTime = os.time

local function install_api()
  ShroudLuaApiVersion = H.apiVersion or 65
  ShroudLuaPath = S.luaPath or "/Users/tester/SotA/Lua"
  InvalidStatResult = -999
  ShroudTime = S.time or 100
  ShroudPlayerGold = S.char.gold
  ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ = 0, 0, 0
  ShroudPlayerCurrentHealth, ShroudPlayerCurrentFocus = S.char.hp, S.char.focus
  ShroudServerTime = S.serverTime
  -- The local clock the add-on reads for the daily reset.
  os.date = function(fmt, ...)
    if fmt == "%Y-%m-%d" and S.date then return S.date end
    return realDate(fmt, ...)
  end
  -- The local clock (Toolbox.Clock): H.S.clock when set; H.S.noClock = true: none.
  os.time = function(...)
    if S.noClock then return nil end
    if S.clock and select("#", ...) == 0 then return S.clock end
    return realTime(...)
  end

  ShroudConsoleLog = function(msg)
    S.logs[#S.logs + 1] = tostring(msg)
    return msg
  end

  -- The scene you're in: H.S.scene (default "Novia"), "" with no character.
  ShroudGetCurrentSceneName = function()
    if not S.char.present then return "" end
    return S.scene or "Novia"
  end
  -- The internal scene id: H.S.sceneRaw, else the scene's name without spaces.
  ShroudGetCurrentSceneNameRaw = function()
    if not S.char.present then return "" end
    return S.sceneRaw or (S.scene or "Novia"):gsub(" ", "")
  end
  -- The scene's kind and rules (API 14): H.S.sceneInfo's fields (isPot, isBasement, isOverworld...) over a plain
  -- adventure area's; loaded false with no character.
  ShroudGetSceneInfo = function()
    local raw = ShroudGetCurrentSceneNameRaw()
    local info = { loaded = raw ~= "", name = ShroudGetCurrentSceneName(), rawName = raw, isOverworld = false,
                   isDungeon = false, isBasement = false, isSiege = false, isBattleground = false, isPvp = false,
                   isPot = false, maxPlayers = 40, levelCap = 0, skillCap = 0, craftingSkillCap = 0,
                   overworldX = -1, overworldY = -1 }
    for k, v in pairs(S.sceneInfo or {}) do info[k] = v end
    -- H.S.sceneInfoObject: a game object read by field only (real userdata on LuaJIT via newproxy)
    if S.sceneInfoObject then
      local proxy = rawget(_G, "newproxy")
      if proxy then
        local u = proxy(true)
        getmetatable(u).__index = info
        return u
      end
      return setmetatable({}, { __index = info })
    end
    return info
  end
  -- Which way you face, as the HUD compass names it (API 10): H.S.heading (default 0), 0 with no character.
  ShroudGetPlayerCompassHeading = function()
    if not S.char.present then return 0 end
    return S.heading or 0
  end
  -- Where you stand: H.S.pos = { x, y, z } (default the origin), read as ShroudPlayerX/Y/Z each step.
  -- The beacon (API 9): H.S.beacon = { x, y, z, name } or nil; H.S.noMap refuses it (loading).
  ShroudSetBeacon = function(x, y, z, label)
    if S.noMap or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return false end
    if math.abs(x) > 100000 or math.abs(y) > 100000 or math.abs(z) > 100000 then return false end
    local name = (type(label) == "string" and label ~= "") and label:gsub("[%[%]<>]", ""):sub(1, 40) or "Beacon"
    S.beacon = { x, y, z, name }
    return true
  end
  ShroudGetBeacon = function()
    if not S.beacon then return nil end
    return S.beacon[1], S.beacon[2], S.beacon[3], S.beacon[4]
  end
  ShroudClearBeacon = function()
    local had = S.beacon ~= nil
    S.beacon = nil
    return had
  end
  -- Map markers (API 30; H.S.noMarkers: an older client): ours, per scene, for the session. S.markers[raw scene][id] =
  -- { id, x, y, z, label, icon, color, note, at }; H.S.markerRefuse = a reason refuses every set (e.g. "pvp");
  -- H.S.markerAllow = n allows n more sets, then "rate".
  if not S.noMarkers then
    local ICONS = { pin = true, diamond = true, circle = true, square = true, star = true, flag = true }
    local OPTIONS = { label = true, icon = true, color = true, note = true }
    local function here()
      local raw = ShroudGetCurrentSceneNameRaw()
      if raw == "" then return nil end
      S.markers[raw] = S.markers[raw] or {}
      return S.markers[raw]
    end
    ShroudSetMapMarker = function(id, x, y, z, o)
      assert(S.inCallback, "ShroudSetMapMarker at file top level")
      assert(type(o) == "table", "options must be a table")
      for k in pairs(o) do assert(OPTIONS[k], "unknown option field " .. tostring(k)) end
      if type(id) ~= "string" or not id:find("^[%w_%.%-]+$") or #id > 32 then return false, "bad_id" end
      local function coord(v) return type(v) == "number" and v == v and math.abs(v) <= 100000 end
      if not (coord(x) and coord(z) and (y == nil or coord(y))) then return false, "bad_position" end
      if type(o.label) ~= "string" or o.label == "" or #o.label > 40 or o.label:find("\n") then
        return false, "bad_label"
      end
      local extra = false
      for _, name in ipairs(S.markerIcons or {}) do extra = extra or name == o.icon end
      if o.icon ~= nil and not ICONS[o.icon] and not extra then return false, "bad_icon" end
      if o.color ~= nil and not (type(o.color) == "string" and (o.color:find("^#%x%x%x$")
        or o.color:find("^#%x%x%x%x%x%x$"))) then return false, "bad_color" end
      if o.note ~= nil then
        local lines = select(2, tostring(o.note):gsub("\n", "")) + 1
        if type(o.note) ~= "string" or #o.note > 200 or lines > 4 then return false, "bad_note" end
      end
      if S.markerRefuse then return false, S.markerRefuse end
      if S.markerAllow then                         -- H.S.markerAllow = n: n more changes, then "rate"
        if S.markerAllow <= 0 then return false, "rate" end
        S.markerAllow = S.markerAllow - 1
      end
      local list = here()
      if not list then return false, "no_scene" end
      local old = list[id]
      local m = { id = id, x = x, y = y, z = z, label = o.label, icon = o.icon or "pin", color = o.color or "#ffffff",
                  note = o.note or "", at = ShroudTime }
      if old and old.x == x and old.y == y and old.z == z and old.label == m.label and old.icon == m.icon
          and old.color == m.color and old.note == m.note then return true end      -- the same again: free
      if old and (old.x ~= x or old.y ~= y or old.z ~= z) and ShroudTime - old.at < 10 then return false, "too_soon" end
      if not old then
        local n = 0
        for _ in pairs(list) do n = n + 1 end
        if n >= 50 then return false, "too_many" end
      end
      S.markerSets = (S.markerSets or 0) + 1
      list[id] = m
      return true
    end
    ShroudRemoveMapMarker = function(id)
      local list = here()
      if not (list and list[id]) then return false end
      list[id] = nil
      return true
    end
    ShroudClearMapMarkers = function()
      local list, n = here(), 0
      for id in pairs(list or {}) do list[id], n = nil, n + 1 end
      return n
    end
    ShroudGetMapMarkers = function()
      local out, ids = {}, {}
      for id in pairs(here() or {}) do ids[#ids + 1] = id end
      table.sort(ids)
      for i, id in ipairs(ids) do
        local m = S.markers[ShroudGetCurrentSceneNameRaw()][id]
        out[i] = { id = m.id, x = m.x, y = m.y, z = m.z, icon = m.icon, color = m.color, label = m.label,
                   note = m.note }
      end
      return out
    end
    -- The map title (API 40; H.S.noMapTitle: an older client): H.S.mapTitles[raw] = text; H.S.titleRefuse = a reason;
    -- H.S.titleSets counts the changes made.
    if not S.noMapTitle then
      ShroudSetMapTitle = function(text)
        assert(S.inCallback, "ShroudSetMapTitle at file top level")
        if text ~= nil and type(text) ~= "string" then return false, "bad_title" end
        local raw = ShroudGetCurrentSceneNameRaw()
        local clean = text and text:gsub("[%[%]<>]", ""):gsub("\n", " ") or ""
        if #clean > 60 then clean = clean:sub(1, 60) end
        if clean:find("^%s*$") then
          S.mapTitles[raw] = nil
          return true
        end
        if raw == "" then return false, "no_scene" end
        if S.mapTitles[raw] == clean then return true end
        if S.titleRefuse then return false, S.titleRefuse end
        S.titleSets = (S.titleSets or 0) + 1
        S.mapTitles[raw] = clean
        return true
      end
      ShroudGetMapTitle = function() return S.mapTitles[ShroudGetCurrentSceneNameRaw()] end
    else
      ShroudSetMapTitle, ShroudGetMapTitle = nil, nil
    end
    -- H.S.markerIcons: the shapes a newer client offers (set, then H.reload()).
    ShroudListMapMarkerIcons = function()
      return S.markerIcons or { "pin", "diamond", "circle", "square", "star", "flag" }
    end
  else
    ShroudSetMapMarker, ShroudRemoveMapMarker, ShroudClearMapMarkers = nil, nil, nil
    ShroudGetMapMarkers, ShroudListMapMarkerIcons = nil, nil
    ShroudSetMapTitle, ShroudGetMapTitle = nil, nil
  end
  -- The world calendar (API 35; H.S.noCalendar: an older client). H.S.calendar = { status, rows = { row tables },
  -- stronghold }: a row's documented fields (key, ordinal, occurrence, source, title, location, startsUnix, endsUnix,
  -- startsText, state, callState, featured); S.calendarReads counts the reads of a range.
  if not S.noCalendar then
    local function cal() return S.calendar or { status = "ready", rows = {} } end
    local function copyRow(r)
      local out = { tags = {}, sceneKey = "", host = "", guild = "", featured = false, contest = false,
                    reminded = false, reminderLead = -1, callState = "", location = "" }
      for k, v in pairs(r) do out[k] = v end
      if out.occurrence == nil and out.key then out.occurrence = out.key .. "." .. tostring(out.ordinal or 0) end
      return out
    end
    ShroudGetCalendarEvents = function(from, to)
      assert(type(from) == "number" and type(to) == "number", "numbers")
      if not S.char.present then return {}, "unavailable" end
      if to <= from then return {}, "bad range" end
      S.calendarReads = (S.calendarReads or 0) + 1
      local c, out = cal(), {}
      for _, r in ipairs(c.rows) do
        if r.startsUnix >= from and r.startsUnix < to then out[#out + 1] = copyRow(r) end
      end
      table.sort(out, function(a, b) return a.startsUnix < b.startsUnix end)
      return out, c.status or "ready"
    end
    ShroudGetCalendarSummary = function()
      if not S.char.present then return { status = "unavailable", happeningNow = {}, changeKey = "" } end
      local c = cal()
      local now, happening, nextRow = os.time(), {}, nil
      for _, r in ipairs(c.rows) do
        if r.state == "running" then happening[#happening + 1] = copyRow(r) end
        if r.state == "scheduled" and now and r.startsUnix >= now
            and (nextRow == nil or r.startsUnix < nextRow.startsUnix) then nextRow = copyRow(r) end
      end
      return { status = c.status or "ready", happeningNow = happening, next = nextRow, stronghold = c.stronghold,
               changeKey = tostring(#c.rows) }
    end
    ShroudGetCalendarEvent = function() return nil end
    ShroudGetCalendarReminders = function() return {} end
    ShroudGetCalendarTags = function() return { { key = "pvp", label = "PvP" } } end
  else
    ShroudGetCalendarEvents, ShroudGetCalendarSummary, ShroudGetCalendarEvent = nil, nil, nil
    ShroudGetCalendarReminders, ShroudGetCalendarTags = nil, nil
  end
  -- The screen (API 31; H.S.noScreen: an older client): H.S.screen's fields; H.screenChanged{...} changes them.
  if not S.noScreen then
    ShroudGetScreenInfo = function()
      local out = {}
      for k, v in pairs(S.screen) do out[k] = v end
      return out
    end
  else
    ShroudGetScreenInfo = nil
  end
  -- Fishable water (API 32; H.S.noWater: an older client): H.S.water = { kind, metres } (nil: none within 30 m),
  -- H.S.sceneWater = the scene's kinds ({} while reading).
  if not S.noWater then
    ShroudGetNearestWaterType = function()
      if not (S.char.present and S.water) then return nil end
      return S.water[1], S.water[2]
    end
    ShroudGetSceneWaterTypes = function()
      local out = {}
      for i, k in ipairs(S.char.present and S.sceneWater or {}) do out[i] = k end
      return out
    end
  else
    ShroudGetNearestWaterType, ShroudGetSceneWaterTypes = nil, nil
  end
  -- API 29 (H.S.noApi29 = true: an older client): /loc's line, and a position as /loc writes it.
  if not S.noApi29 then
    ShroudFormatLocation = function(x, y, z)
      local function n(v)
        if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
        local text = string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", "")
        if text == "-0" then text = "0" end
        return text
      end
      local a, b, c = n(x), n(y), n(z)
      if not (a and b and c) then return nil end
      return "(" .. a .. ", " .. b .. ", " .. c .. ")"
    end
    ShroudGetLocationText = function()
      if not S.char.present then return "" end
      local p = S.pos or { 0, 0, 0 }
      return "Area: " .. (S.scene or "Novia") .. " (" .. ShroudGetCurrentSceneNameRaw() .. ") Loc: "
        .. ShroudFormatLocation(p[1], p[2], p[3])
    end
  else
    ShroudFormatLocation, ShroudGetLocationText = nil, nil
  end
  ShroudGetPlayerName = function()
    if not S.char.present then return "INVALID" end
    return S.char.name .. (S.char.tags or "")    -- the display name: "[PVP]", "[404040][AFK][-]" (same file)
  end
  -- API 28 player frame bars (H.S.noApi28 = true: an older client). Released on reload, like the buff bar's.
  if S.noApi28 then
    ShroudSetPlayerVitalBarsVisible, ShroudIsPlayerVitalBarsVisible = nil, nil
  else
    ShroudSetPlayerVitalBarsVisible = function(v)
      S.vitalBarsCalls = (S.vitalBarsCalls or 0) + 1
      S.vitalBarsHidden = v == false
    end
    ShroudIsPlayerVitalBarsVisible = function() return not S.vitalBarsHidden end
  end
  -- API 16 buff bar (H.S.noApi16 = true: an older client without it). Hiding is per add-on and
  -- released on reload (see H.reload); dismissing needs a gesture (H.clickSlot).
  if S.noApi16 then
    ShroudSetBuffBarVisible, ShroudIsBuffBarVisible, ShroudCanDismissBuff, ShroudDismissBuff = nil, nil, nil, nil
    ShroudGetTrackedSkills, ShroudSetSkillTracked = nil, nil
  else
    ShroudSetBuffBarVisible = function(v)
      S.stockCalls = (S.stockCalls or 0) + 1
      S.stockHidden = v == false
    end
    ShroudIsBuffBarVisible = function() return not S.stockHidden and not S.otherHides end
    ShroudCanDismissBuff = function(i)
      local e = S.char.present and S.buffs[i + 1]
      return e ~= nil and e ~= false and e.dismissable == true
    end
    -- Docs (API 27): a skill's training mode, as the skills window's menu sets it; Set needs a gesture. A skill
    -- entry's `mastery` makes "train" stop instead (notSpecialized), `low` makes unlearn stop (belowFloor),
    -- `elixir` refuses (specialRule). S.modeCalls counts the Sets. The retired Maintaining mode (the reference,
    -- 2026-11-14): its words are still taken and mean Not training.
    local MODE_WORDS = { learning = "Learning", train = "Learning", learn = "Learning", maintaining = "NotLearning",
                         maintain = "NotLearning", hold = "NotLearning", lock = "NotLearning",
                         unlearning = "Unlearning", unlearn = "Unlearning", notlearning = "NotLearning",
                         off = "NotLearning" }
    local function findSkill(skill)
      local sk = nil
      for _, s in ipairs(S.skills or {}) do
        if s.id == skill or s.key == skill or (type(skill) == "string" and type(s.name) == "string"
            and s.name:lower() == skill:lower()) then sk = s end
      end
      return sk
    end
    local function modeAnswer(skill, mode)
      local want = type(mode) == "string" and MODE_WORDS[mode:lower()]
      if not want then return false, "badMode" end
      local sk = findSkill(skill)
      if not sk then return false, "unknownSkill" end
      if sk.elixir then return false, "specialRule", sk.mode, sk end
      if want == "Learning" and sk.mastery then return true, "notSpecialized", "NotLearning", sk end
      if want == "Unlearning" and sk.low then
        return true, "belowFloor", "NotLearning", sk
      end
      return true, "ok", want, sk
    end
    -- A list (docs): one call, one of the gesture's three actions; one unknown skill refuses it all; an elixir
    -- skill is left as it is; the modes after come back as { [key] = mode }. S.modeLists records the lists set.
    local function listAnswer(list, mode, set)
      if not (type(mode) == "string" and MODE_WORDS[mode:lower()]) then return false, "badMode" end
      for _, k in ipairs(list) do
        if not findSkill(k) then return false, "unknownSkill" end
      end
      local modes, reason = {}, "ok"
      for _, k in ipairs(list) do
        local ok, why, now, sk = modeAnswer(k, mode)
        if why ~= "ok" and reason == "ok" then reason = why end
        if set and ok and sk then sk.mode = now end
        modes[sk.key] = now
      end
      return true, reason, modes
    end
    ShroudCanSetSkillMode = function(skill, mode)
      if type(skill) == "table" and skill[1] ~= nil then return listAnswer(skill, mode, false) end
      local ok, reason, now = modeAnswer(skill, mode)
      return ok, reason, now
    end
    -- S.modeThrow: the call raises; S.modeObjects: a list's modes come back as a game object (read by name only).
    ShroudSetSkillMode = function(skill, mode)
      if S.modeThrow then error("ShroudSetSkillMode: " .. tostring(S.modeThrow)) end
      if S.modeRefuse then return false, S.modeRefuse end
      if not S.gesture then return false, "needsGesture" end
      S.gestureUses = (S.gestureUses or 0) + 1
      if S.gestureUses > 3 then return false, "gestureSpent" end
      S.modeCalls = (S.modeCalls or 0) + 1
      if type(skill) == "table" and skill[1] ~= nil then
        S.modeLists = S.modeLists or {}
        S.modeLists[#S.modeLists + 1] = { skills = skill, mode = mode }
        local ok, reason, modes = listAnswer(skill, mode, true)
        if S.modeObjects and type(modes) == "table" then
          local proxy = rawget(_G, "newproxy")
          if proxy then
            local u = proxy(true)
            getmetatable(u).__index = modes
            modes = u
          else
            modes = setmetatable({}, { __index = modes })
          end
        end
        return ok, reason, modes
      end
      local ok, reason, now, sk = modeAnswer(skill, mode)
      if ok and sk then sk.mode = now end
      return ok, reason, now
    end
    -- Docs (API 27): the HUD's skill advancement column, top to bottom (S.tracked = { skill ids }, S.pinned = { [id] =
    -- true }); at most 7, 6 pinned. A full column takes the newest in place of its oldest unpinned ("queued", the pin
    -- not kept). No gesture. S.trackReads / S.trackCalls count. The skill tables carry tracked / pinned too.
    ShroudGetTrackedSkills = function()
      S.trackReads = (S.trackReads or 0) + 1
      local out = {}
      if not S.char.present then return out end
      for _, id in ipairs(S.tracked or {}) do
        local sk = findSkill(id)
        if sk then
          out[#out + 1] = { id = sk.id, key = sk.key, name = sk.name, pinned = (S.pinned or {})[id] == true }
        end
      end
      return out
    end
    ShroudSetSkillTracked = function(skill, tracked, pinned)
      S.trackCalls = (S.trackCalls or 0) + 1
      if not S.char.present then return false, "notNow" end
      local sk = findSkill(skill)
      if not sk then return false, "unknownSkill" end
      S.tracked, S.pinned = S.tracked or {}, S.pinned or {}
      local at = nil
      for i, id in ipairs(S.tracked) do if id == sk.id then at = i end end
      if tracked == false then
        if at then table.remove(S.tracked, at) end
        S.pinned[sk.id] = nil
        return true, "ok"
      end
      local reason = "ok"
      if not at then
        if #S.tracked >= 7 then
          for i, id in ipairs(S.tracked) do
            if not S.pinned[id] then table.remove(S.tracked, i); break end
          end
          reason = "queued"
        end
        S.tracked[#S.tracked + 1] = sk.id
      end
      if reason == "ok" and pinned ~= nil then
        if pinned then
          local n = 0
          for _ in pairs(S.pinned) do n = n + 1 end
          if not S.pinned[sk.id] and n >= 6 then return false, "pinLimit" end
          S.pinned[sk.id] = true
        else
          S.pinned[sk.id] = nil
        end
      end
      return true, reason
    end
    -- The bags as rows (base API; API 52's itemClass / itemType as given): S.inventory = { { name, quantity, ... } }.
    -- S.inventoryReads counts the calls.
    ShroudGetInventoryItems = function()
      S.inventoryReads = (S.inventoryReads or 0) + 1
      if not S.char.present then return nil end
      return copy(S.inventory or {})
    end
    -- What's under the mouse (base API): S.underMouse = { kind, name, text, id } or nil (nothing: "none").
    ShroudGetKindUnderMouse = function() return S.underMouse and S.underMouse.kind or "none" end
    ShroudGetNameUnderMouse = function() return S.underMouse and S.underMouse.name or "" end
    ShroudGetDescriptionUnderMouse = function() return S.underMouse and S.underMouse.text or "" end
    ShroudGetIdUnderMouse = function() return S.underMouse and S.underMouse.id or -1 end
    -- Docs (API 14): the game's own windows, opened or closed only on a player gesture.
    ShroudToggleWindow = function(name, open)
      local known = { skills = true, map = true, bags = true, character = true, journal = true }
      if not known[name] then return false, "unknownWindow" end
      if not S.gesture then return false, "needsGesture" end
      S.stockOpen = S.stockOpen or {}
      if open == nil then open = not S.stockOpen[name] end
      S.stockOpen[name] = open == true
      return true, "ok"
    end
    ShroudDismissBuff = function(i)
      local e = S.char.present and S.buffs[i + 1]
      if type(i) ~= "number" or not e then return false, "badIndex" end
      if not e.dismissable then return false, "notDismissable" end
      if not S.gesture then return false, "needsGesture" end
      S.dismissed = S.dismissed or {}
      S.dismissed[#S.dismissed + 1] = e.name
      local kept = {}
      for _, b in ipairs(S.buffs) do if b.name ~= e.name then kept[#kept + 1] = b end end
      S.buffs = kept                       -- every effect of that rune
      return true, "ok"
    end
  end
  -- The client: H.S.language = { "German", "de" } sets its language (default English); H.S.noLanguage leaves
  -- the language fields out.
  ShroudGetClientInfo = function()
    local lang = S.language or { "English", "en" }
    local info = { uiScale = 1, theme = "Default", build = 1234, pingMs = -1, playedMinutes = -1,
                   characterPlayedMinutes = -1 }
    if not S.noLanguage then info.language, info.languageCode = lang[1], lang[2] end
    return info
  end
  -- Web requests: H.S.httpRefuse = "not_permitted" (etc.) refuses them; H.S.requests records the
  -- accepted ones ({ id, url, done }); H.httpRespond answers one.
  ShroudHttpGet = function(url)
    if S.httpRefuse then return nil, S.httpRefuse end
    if type(url) ~= "string" or not url:match("^https://shroudoftheavatar%.net/") then
      return nil, "host_not_allowed"
    end
    if #url > 2048 then return nil, "url_too_long" end
    S.requests = S.requests or {}
    local id = #S.requests + 1
    S.requests[id] = { id = id, url = url }
    return id
  end
  ShroudGetNotifications = function()
    if not S.char.present then return nil end
    return copy(S.notes)
  end
  -- Vigor (API 20): the documented table, a fresh copy per call; nil below the level where it applies.
  ShroudGetVigor = function()
    if not S.char.present or not S.vigor then return nil end
    return copy(S.vigor)
  end
  -- Crafting window state (API 18; current clients have it). H.S.noCrafting = true: an older client.
  if not S.noCrafting then
    ShroudGetCraftingState = function()
      return copy(S.craftingState or { open = false, station = "", busy = false })
    end
    -- A known recipe by id (H.S.recipes[id] = { name, ingredients = { { name, quantity, tool, optional } } }).
    ShroudGetRecipe = function(id)
      S.recipeCalls = (S.recipeCalls or 0) + 1
      local r = S.recipes and S.recipes[id]
      return r and copy(r) or nil
    end
    -- The recipe book: every H.S.recipes entry as { id, name, category, categoryKey, requiredLevel, favorite }.
    ShroudGetKnownRecipes = function()
      if not S.char.present then return nil end
      local ids = {}
      for id in pairs(S.recipes or {}) do ids[#ids + 1] = id end
      table.sort(ids)
      local out = {}
      for _, id in ipairs(ids) do
        local r = S.recipes[id]
        out[#out + 1] = { id = id, name = r.name, category = r.category or "Blacksmithy",
                          categoryKey = r.categoryKey or "Blacksmithy", requiredLevel = r.requiredLevel or 1,
                          favorite = r.favorite == true }
      end
      return out
    end
    -- API 37: the book in one call, each as ShroudGetRecipe gives it (one categoryKey's only, when given);
    -- H.S.noRecipeBook = true: an older client. H.S.bookCalls counts the calls.
    if not S.noRecipeBook then
      ShroudGetRecipeBook = function(categoryKey)
        if not S.char.present then return nil end
        S.bookCalls = (S.bookCalls or 0) + 1
        local ids = {}
        for id in pairs(S.recipes or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        local out = {}
        for _, id in ipairs(ids) do
          local r = S.recipes[id]
          if categoryKey == nil or (r.categoryKey or "Blacksmithy") == categoryKey then
            local c = copy(r)
            c.id = c.id or id
            out[#out + 1] = c
          end
        end
        return out
      end
    else
      ShroudGetRecipeBook = nil
    end
    -- API 50 (H.apiVersion >= 50): the known recipes making an item, by key or name (case ignored), and the index.
    -- H.S.makingCalls / H.S.indexCalls count the calls.
    if (H.apiVersion or 65) >= 50 then
      local function sortedIds()
        local ids = {}
        for id in pairs(S.recipes or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
      end
      ShroudGetRecipesMaking = function(keyOrName)
        if not S.char.present then return nil end
        S.makingCalls = (S.makingCalls or 0) + 1
        local want, out = tostring(keyOrName):lower(), {}
        for _, id in ipairs(sortedIds()) do
          local r = S.recipes[id]
          for _, res in ipairs(r.results or {}) do
            if (res.key and res.key:lower() == want) or (res.name and res.name:lower() == want) then
              out[#out + 1] = { id = id, name = r.name, quantity = res.quantity or 1, station = r.station or "",
                                stationKey = r.categoryKey or "" }
              break
            end
          end
        end
        return out
      end
      ShroudGetRecipeIndex = function(categoryKey)
        if not S.char.present then return nil end
        S.indexCalls = (S.indexCalls or 0) + 1
        local out = {}
        for _, id in ipairs(sortedIds()) do
          local r = S.recipes[id]
          if categoryKey == nil or (r.categoryKey or "Blacksmithy") == categoryKey then
            local results = {}
            for i, res in ipairs(r.results or {}) do
              results[i] = { key = res.key, name = res.name, quantity = res.quantity or 1 }
            end
            out[#out + 1] = { id = id, name = r.name, station = r.station or "", stationKey = r.categoryKey or "",
                              results = results }
          end
        end
        return out
      end
    else
      ShroudGetRecipesMaking, ShroudGetRecipeIndex = nil, nil
    end
  else
    ShroudGetCraftingState, ShroudGetRecipe, ShroudGetRecipeBook = nil, nil, nil
    ShroudGetRecipesMaking, ShroudGetRecipeIndex = nil, nil
  end
  -- API 55 (H.apiVersion >= 55): what you own of an item, by key or exact name (case ignored). H.S.owned[key or
  -- name] = { carried, bank, bankInContainers, bankKnown } wins; else an item the recipes list counts its `carried`
  -- (first seen), bank 0; nil for an unknown item or no character. H.S.countCalls counts the calls.
  if (H.apiVersion or 65) >= 55 then
    ShroudGetOwnedCounts = function(keyOrName)
      if not S.char.present then return nil end
      S.countCalls = (S.countCalls or 0) + 1
      local want = tostring(keyOrName):lower()
      for k, o in pairs(S.owned or {}) do
        if k:lower() == want then
          local bankKnown = o.bankKnown ~= false
          local bank = bankKnown and (o.bank or 0) or 0
          return { key = o.key or k, name = o.name or k, carried = o.carried or 0, bank = bank,
                   bankInContainers = o.bankInContainers or 0, bankKnown = bankKnown,
                   total = (o.carried or 0) + bank }
        end
      end
      local found = nil                 -- an entry with a count wins over one without (a result): any order of pairs
      local function look(item)
        if type(item) ~= "table" then return end
        if (item.key and item.key:lower() == want) or (item.name and item.name:lower() == want and item.key) then
          local counted = item.carried ~= nil or item.have ~= nil
          if not found or (counted and found.carried == nil and found.have == nil) then found = item end
        end
      end
      for _, r in pairs(S.recipes or {}) do
        for _, ing in ipairs(r.ingredients or {}) do
          look(ing)
          for _, c in ipairs(ing.choices or {}) do look(c) end
        end
        for _, res in ipairs(r.results or {}) do look(res) end
      end
      if not found then return nil end
      local carried = found.carried or found.have or 0
      return { key = found.key, name = found.name, carried = carried, bank = 0, bankInContainers = 0,
               bankKnown = true, total = carried }
    end
  else
    ShroudGetOwnedCounts = nil
  end
  -- API 56 (H.apiVersion >= 56): combat decks' share codes and layouts. Toolbox doesn't use them; /toolbox api tells
  -- them. Answered as the reference's "not loaded".
  if (H.apiVersion or 65) >= 56 then
    ShroudGetDeckCode = function() return nil, "not_loaded" end
    ShroudGetDeckLayout = function() return nil, "not_loaded" end
  else
    ShroudGetDeckCode, ShroudGetDeckLayout = nil, nil
  end
  -- API 57: nameplates' places on screen. Unused; /toolbox api tells them. No plate drawn in the harness.
  if (H.apiVersion or 65) >= 57 then
    ShroudGetNameplateRect = function() return nil, "not_found" end
    ShroudGetNameplateRects = function() return {} end
  else
    ShroudGetNameplateRect, ShroudGetNameplateRects = nil, nil
  end
  -- API 49: dismissing your pet's effects (a gesture; only one marked `dismissable`), by rune id or name (any case).
  -- H.S.petDismissed lists what went.
  if (H.apiVersion or 65) >= 49 then
    local function petRune(idOrName)
      for i, b in ipairs(S.pet and S.pet.buffs or {}) do
        if b.id == idOrName or (type(idOrName) == "string" and b.name:lower() == idOrName:lower()) then return b, i end
      end
      return nil
    end
    ShroudCanDismissPetBuff = function(idOrName)
      local b = petRune(idOrName)
      return b ~= nil and b.dismissable == true
    end
    ShroudDismissPetBuff = function(idOrName)
      if not S.pet then return false, "noPet" end
      local b, i = petRune(idOrName)
      if not b then return false, "notFound" end
      if not b.dismissable then return false, "notDismissable" end
      if not S.gesture then return false, "needsGesture" end
      S.gestureUses = (S.gestureUses or 0) + 1
      if S.gestureUses > 1 then return false, "gestureSpent" end
      table.remove(S.pet.buffs, i)
      S.petDismissed = S.petDismissed or {}
      S.petDismissed[#S.petDismissed + 1] = b.name
      return true, "ok"
    end
  else
    ShroudCanDismissPetBuff, ShroudDismissPetBuff = nil, nil
  end
  -- API 58: the HUD lock (Lock HUD Positions; locked by default in game). H.S.hudUnlocked = false: locked, true:
  -- unlocked; nil: H.hudLocked (set it for a whole test; nil, the tests' default, is unlocked, so the strips keep the
  -- grip's room as most tests expect); H.hudLock(on).
  local function hudLocked()
    if S.hudUnlocked == nil then return H.hudLocked == true end
    return S.hudUnlocked == false
  end
  if (H.apiVersion or 65) >= 58 then
    ShroudIsHudLocked = hudLocked
  else
    ShroudIsHudLocked = nil
  end
  -- API 61: the lock set on a gesture (one action a gesture here); ShroudOnHudLockChanged fires as for the player's.
  if (H.apiVersion or 65) >= 61 then
    ShroudSetHudLocked = function(on)
      if type(on) ~= "boolean" then return false, "badValue" end
      if not S.gesture then return false, "needsGesture" end
      if hudLocked() == on then return true, "ok" end
      S.gestureUses = (S.gestureUses or 0) + 1
      if S.gestureUses > 1 then return false, "gestureSpent" end
      S.hudUnlocked = not on
      H.callback("ShroudOnHudLockChanged", on)
      return true, "ok"
    end
    ShroudToggleHudLock = function() return ShroudSetHudLocked(not hudLocked()) end
  else
    ShroudSetHudLocked, ShroudToggleHudLock = nil, nil
  end
  -- API 60: the center-screen banner. H.S.notices lists the lines shown ("Toolbox: " + the text, cleaned and cut
  -- as the game does); one an add-on in 10 s of ShroudTime ("tooSoon"); H.S.noticeRefuse = a reason refuses each.
  if (H.apiVersion or 65) >= 60 then
    ShroudShowNotice = function(text, seconds)
      if seconds ~= nil and type(seconds) ~= "number" then error("ShroudShowNotice: seconds must be a number") end
      local line = tostring(text or ""):gsub("[%[%]<>]", ""):gsub("%s+", " ")
      line = line:match("^%s*(.-)%s*$")
      if line == "" then return false, "empty" end
      if S.noticeRefuse then return false, S.noticeRefuse end
      if S.noticeAt and ShroudTime - S.noticeAt < 10 then return false, "tooSoon" end
      if #line > 200 then line = line:sub(1, 197) .. "..." end
      S.noticeAt = ShroudTime
      S.notices = S.notices or {}
      S.notices[#S.notices + 1] = "Toolbox: " .. line
      return true, "ok"
    end
  else
    ShroudShowNotice = nil
  end
  -- API 64: the game's options, read only. H.S.options = { { id, section, name, type, value, default, choices } }.
  if (H.apiVersion or 65) >= 64 then
    ShroudGetOptions = function() return copy(S.options or {}) end
    ShroudGetOption = function(id)
      for _, o in ipairs(S.options or {}) do
        if o.id == id then return copy(o.value) end
      end
      return nil, "unknownOption"
    end
  else
    ShroudGetOptions, ShroudGetOption = nil, nil
  end
  -- API 59: the planting spots near you. H.S.crops = { { id, planter, slot, x, y, z, stage, key, name, growth,
  -- growthRate, watered, needsWater, nextWaterIn, matureIn, paused }, ... } (as the game's rows); ShroudGetCrops
  -- gives copies within the radius (default 60, at most 200) of H.S.pos, nearest first. H.S.cropReads counts the
  -- calls, H.S.cropRadius is the last radius.
  if (H.apiVersion or 65) >= 59 then
    ShroudGetCrops = function(radius)
      if radius ~= nil and (type(radius) ~= "number" or radius ~= radius or radius == math.huge) then
        error("ShroudGetCrops: radius must be a number")
      end
      local r = math.max(1, math.min(200, radius or 60))
      S.cropReads, S.cropRadius = (S.cropReads or 0) + 1, r
      local pos = S.pos or { 0, 0, 0 }
      local out = {}
      for _, c in ipairs(S.crops or {}) do
        local dx, dy, dz = c.x - pos[1], c.y - pos[2], c.z - pos[3]
        local d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if d <= r then
          local row = {}
          for k, v in pairs(c) do row[k] = v end
          out[#out + 1] = { d = d, row = row }
        end
      end
      table.sort(out, function(a, b) return a.d < b.d end)
      for i, e in ipairs(out) do out[i] = e.row end
      return out
    end
  else
    ShroudGetCrops = nil
  end
  -- API 51: the add-on's data files (docs, "Add-on data files"), kept in H.S.dataFiles[name] = { data, time }
  -- across reloads and restarts. Names 1-64 of [A-Za-z0-9_-] and ".json"; 16 files; 1 MB (H.JsonSize); one write a
  -- file in 10 s and 4 an add-on in 10 s (ShroudTime); no function / cycle / nesting past 64. H.S.dataRefuse = a
  -- reason refuses every write; H.S.folderOpened counts ShroudOpenDataFolder (a gesture).
  if (H.apiVersion or 65) >= 51 then
    S.dataFiles = S.dataFiles or {}
    S.dataWrites = S.dataWrites or {}
    local function goodName(name)
      return type(name) == "string" and #name <= 69 and name:match("^[A-Za-z0-9_%-]+%.json$") ~= nil
        and #name - 5 >= 1 and #name - 5 <= 64
    end
    local function plain(v, depth, seen)
      local kind = type(v)
      if kind == "string" or kind == "boolean" then return true end
      if kind == "number" then return v == v and v ~= math.huge and v ~= -math.huge end
      if kind ~= "table" or depth > 64 or seen[v] then return false end
      seen[v] = true
      for k, x in pairs(v) do
        if (type(k) ~= "string" and type(k) ~= "number") or not plain(x, depth + 1, seen) then return false end
      end
      seen[v] = nil
      return true
    end
    ShroudWriteDataFile = function(name, value)
      if not goodName(name) then return false, "badName" end
      if type(value) ~= "table" or not plain(value, 1, {}) then return false, "badValue" end
      if S.dataRefuse then return false, S.dataRefuse end
      local now = ShroudTime
      local recent = {}
      for _, w in ipairs(S.dataWrites) do
        if now - w.at < 10 then recent[#recent + 1] = w end
      end
      S.dataWrites = recent
      if #recent >= 4 then return false, "tooOften" end
      for _, w in ipairs(recent) do
        if w.name == name then return false, "tooOften" end
      end
      if not S.dataFiles[name] then
        local n = 0
        for _ in pairs(S.dataFiles) do n = n + 1 end
        if n >= 16 then return false, "tooMany" end
      end
      if H.JsonSize(value) > 1024 * 1024 then return false, "tooBig" end
      S.dataFiles[name] = { data = copy(value), time = math.floor(S.clock or 1700000000) }
      recent[#recent + 1] = { name = name, at = now }
      return true, "ok"
    end
    ShroudReadDataFile = function(name)
      if not goodName(name) then return nil, "badName" end
      local f = S.dataFiles[name]
      if not f then return nil, "notFound" end
      if f.unreadable then return nil, "unreadable" end
      return copy(f.data), "ok"
    end
    ShroudDeleteDataFile = function(name)
      if not goodName(name) then return false, "badName" end
      if not S.dataFiles[name] then return false, "notFound" end
      S.dataFiles[name] = nil
      return true, "ok"
    end
    ShroudListDataFiles = function()
      local out = {}
      for name, f in pairs(S.dataFiles) do
        out[#out + 1] = { name = name, size = H.JsonSize(f.data), time = f.time }
      end
      table.sort(out, function(a, b) return a.name < b.name end)
      return out
    end
    ShroudOpenDataFolder = function()
      if not S.gesture then return false, "needsGesture" end
      S.folderOpened = (S.folderOpened or 0) + 1
      return true, "ok"
    end
  else
    ShroudWriteDataFile, ShroudReadDataFile, ShroudDeleteDataFile = nil, nil, nil
    ShroudListDataFiles, ShroudOpenDataFolder = nil, nil
  end
  -- Worn items (documented fields; empty slots skipped). Game objects when H.S.buffObjects is set.
  ShroudGetEquipmentItems = function()
    if not S.char.present then return {} end
    local out = {}
    for i, it in ipairs(S.gear) do
      local item = { name = it.name, durability = it.durability,
                     primaryDurability = it.primaryDurability or it.maxDurability,
                     maxDurability = it.maxDurability, weight = 1, quantity = 1, value = 10, icon = it.icon or 7 }
      out[i] = item
    end
    return out
  end
  -- API 18: H.S.friends / H.S.guildMembers = { { name, online }, ... } (nil: empty lists).
  ShroudGetFriends = function() return S.char.present and copy(S.friends or {}) or nil end
  ShroudGetGuildMembers = function() return S.char.present and copy(S.guildMembers or {}) or nil end
  -- The party (H.S.party, set by H.setParty): { { name, hp, maxHp, focus, maxFocus, online (default true),
  -- inScene (default true), scene, dead, leader, buffs }, ... } in slot order, slot 0 (the first) you; nil = no party.
  -- Sentinels as documented: -1 for a member out of your scene, "None" past the end. H.S.partyReads counts
  -- ShroudGetParty calls.
  local function pm(slot) local p = S.char.present and S.party; return p and type(slot) == "number" and p[slot + 1] end
  local function here(m) return m and m.inScene ~= false and m.online ~= false end
  local function byName(name)
    for _, m in ipairs(S.char.present and S.party or {}) do
      if type(name) == "string" and m.name:lower() == name:lower() then return m end
    end
    return nil
  end
  local function vital(m, k) if here(m) then return m[k] or -1 end return -1 end
  ShroudGetPartyMemberCount = function() return S.char.present and S.party and #S.party or 0 end
  ShroudGetPartyMemberCountInScene = function()
    local n = 0
    for _, m in ipairs(S.char.present and S.party or {}) do if here(m) then n = n + 1 end end
    return n
  end
  ShroudGetPartyMemberName = function(slot) local m = pm(slot); return m and m.name or "None" end
  ShroudGetPartyMemberCurrentHealth = function(slot) return vital(pm(slot), "hp") end
  ShroudGetPartyMemberMaxHealth = function(slot) return vital(pm(slot), "maxHp") end
  ShroudGetPartyMemberCurrentFocus = function(slot) return vital(pm(slot), "focus") end
  ShroudGetPartyMemberMaxFocus = function(slot) return vital(pm(slot), "maxFocus") end
  ShroudGetPartyMemberNamesInScene = function()
    local out = {}
    for _, m in ipairs(S.char.present and S.party or {}) do if here(m) then out[#out + 1] = m.name end end
    return out
  end
  ShroudGetPartyMemberCurrentHealthInScene = function(name) local m = byName(name); return vital(m, "hp") end
  ShroudGetPartyMemberMaxHealthInScene = function(name) local m = byName(name); return vital(m, "maxHp") end
  ShroudGetPartyMemberCurrentFocusInScene = function(name) local m = byName(name); return vital(m, "focus") end
  ShroudGetPartyMemberMaxFocusInScene = function(name) local m = byName(name); return vital(m, "maxFocus") end
  ShroudGetPartyMemberBuffs = function(slotOrName)
    local m = type(slotOrName) == "number" and pm(slotOrName) or byName(slotOrName)
    if not here(m) then return nil end
    return copy(m.buffs or {})
  end
  if (H.apiVersion or 65) >= 45 then              -- API 45: the whole party in one call
    ShroudGetParty = function()
      S.partyReads = (S.partyReads or 0) + 1
      local out = {}
      for i, m in ipairs(S.char.present and S.party or {}) do
        local row = { slot = i - 1, name = m.name, online = m.online ~= false, inScene = here(m),
                      role = m.leader and "leader" or "member", leader = m.leader == true }
        if m.online ~= false then row.scene = m.scene or (here(m) and "Here" or nil) end
        if here(m) then
          row.dead, row.health, row.maxHealth, row.focus, row.maxFocus = m.dead == true, m.hp, m.maxHp, m.focus,
            m.maxFocus
        end
        out[i] = row
      end
      return out
    end
  else
    ShroudGetParty = nil
  end
  -- API 46: near or far within `meters` (a member's `distance` in metres; none: near).
  if (H.apiVersion or 65) >= 46 then
    ShroudGetPartyMemberRange = function(slotOrName, meters)
      local m = type(slotOrName) == "number" and pm(slotOrName) or byName(slotOrName)
      if not here(m) then return nil end
      if slotOrName == 0 or m == (S.party or {})[1] then return "near" end
      meters = math.max(1, math.min(200, meters or 30))
      if m.distance and m.distance > meters then return "far" end
      return "near"
    end
  else
    ShroudGetPartyMemberRange = nil
  end
  -- The target (H.S.target, set by H.setTarget): { id, name, hp, maxHp, focus, maxFocus, dead, hidden,
  -- effects = { { name, remaining, total, icon, debuff, category, tooltip } } }. Sentinels as documented.
  local function tg() return S.char.present and S.target or nil end
  local function teff(i) local t = tg(); return t and t.effects and t.effects[i + 1] or nil end
  -- Skills (H.S.skills, set by H.setSkills): { { id, key, name, trainedLevel, level }, ... }; nil = not loaded.
  -- A skill stored as the retired "Maintaining" (a test's S.skills entry) reads as NotLearning, as the game sets it
  -- when the character loads (the reference, 2026-11-14); S.oldModes: a client from before, reading it as it is.
  ShroudGetSkills = function()
    if not S.char.present or not S.skills then return nil end
    local list = copy(S.skills)
    if not S.oldModes then
      for _, sk in ipairs(list) do
        if sk.mode == "Maintaining" then sk.mode = "NotLearning" end
      end
    end
    return list
  end
  ShroudHasTarget = function() return tg() ~= nil end
  ShroudGetTargetName = function() local t = tg(); return t and t.name or "None" end
  ShroudGetTargetId = function() local t = tg(); return t and t.id or -1 end
  -- API 48 (H.apiVersion >= 48): H.setTarget{ ..., difficulty = { tier, rank, color } } (nil: a player, friendly...).
  -- H.S.difficultyCalls counts the calls.
  if (H.apiVersion or 65) >= 48 then
    ShroudGetTargetDifficulty = function()
      S.difficultyCalls = (S.difficultyCalls or 0) + 1
      local t = tg()
      return t and t.difficulty and copy(t.difficulty) or nil
    end
  else
    ShroudGetTargetDifficulty = nil
  end
  -- API 54 (H.apiVersion >= 54): H.setTarget{ ..., aggro = { target = name, entries = { { name, value, share,
  -- unreachable, you } } } } (nil: none yet, a player...). H.S.aggroCalls counts the calls.
  if (H.apiVersion or 65) >= 54 then
    ShroudGetTargetAggro = function()
      S.aggroCalls = (S.aggroCalls or 0) + 1
      local t = tg()
      return t and t.aggro and copy(t.aggro) or nil
    end
  else
    ShroudGetTargetAggro = nil
  end
  ShroudIsTargetDead = function() local t = tg(); return t ~= nil and t.dead == true end
  ShroudIsTargetHealthHidden = function() local t = tg(); return t ~= nil and t.hidden == true end
  ShroudGetTargetCurrentHealth = function()
    local t = tg()
    if not t then return -1 end
    if t.hidden then return t.maxHp end
    return t.hp
  end
  ShroudGetTargetMaxHealth = function() local t = tg(); return t and t.maxHp or -1 end
  -- the documented PetInfo table (a fresh one per call), or nil with no pet out (H.setPet)
  ShroudGetPetInfo = function()
    local p = S.pet
    if not p then return nil end
    S.petReads = (S.petReads or 0) + 1
    return { Name = p.name, Level = p.level or 40, isSummon = p.summon == true, CurrentHealth = p.hp,
             MaxHealth = p.maxHp, Strength = 30, Dexterity = 30, Intelligence = 30 }
  end
  -- the pet's effects (H.setPet's `buffs` = { { name, id, debuff, left, total, dismissable } }) as RuneEffects tables,
  -- or nil with no pet out; H.S.petBuffReads counts the calls
  ShroudGetPetBuff = function()
    local p = S.pet
    if not p then return nil end
    S.petBuffReads = (S.petBuffReads or 0) + 1
    local out = {}
    for _, b in ipairs(p.buffs or {}) do
      out[#out + 1] = { RuneName = b.name, RuneId = b.id or 0, IsDebuff = b.debuff == true, StackCount = 1,
        Category = "Pet", Effects = { { Description = "Effect", Value = 1, CurrentDuration = b.left or 0,
          TotalDuration = b.total or 0, TotalTick = 0 } } }
    end
    return out
  end
  -- a rune's icon by name (H.S.skillIcons[name], else -1)
  ShroudGetSkillIcon = function(name) return (S.skillIcons or {})[name] or -1 end
  ShroudGetTargetCurrentFocus = function() local t = tg(); return t and (t.focus or 0) or -1 end
  ShroudGetTargetMaxFocus = function() local t = tg(); return t and (t.maxFocus or 0) or -1 end
  ShroudGetTargetBuffCount = function() local t = tg(); return t and t.effects and #t.effects or 0 end
  ShroudGetTargetBuffName = function(i) local e = teff(i); return e and e.name or "Invalid" end
  ShroudGetTargetBuffDescription = function(i) local e = teff(i); return e and (e.label or e.name) or "Invalid" end
  ShroudGetTargetBuffTimeRemaining = function(i) local e = teff(i); return e and e.remaining or -1 end
  ShroudGetTargetBuffIcon = function(i) local e = teff(i); return e and (e.icon or -1) or -1 end
  ShroudGetTargetBuffTooltip = function(i)
    local e = teff(i)
    return e and (e.tooltip or (e.name .. "\n" .. math.floor(e.remaining or 0) .. "s")) or ""
  end
  ShroudGetTargetBuffCategory = function(i) local e = teff(i); return e and (e.category or "Other") or nil end
  ShroudGetTargetBuff = function()
    local t = tg()
    if not t then return nil end
    S.targetBuffReads = (S.targetBuffReads or 0) + 1
    local out, by = {}, {}
    for _, e in ipairs(t.effects or {}) do
      local r = by[e.name]
      if not r then
        r = { RuneName = e.name, RuneId = #out + 1, IsDebuff = e.debuff == true, Category = e.category or "Other",
              StackCount = 0, Effects = {} }
        by[e.name] = r
        out[#out + 1] = r
      end
      r.StackCount = r.StackCount + 1
      local eff = { Description = "", Value = 0, CurrentDuration = e.remaining or 0,
                    TotalDuration = e.total or 0, TotalTick = 0 }
      if (H.apiVersion or 65) >= 47 then          -- API 47: who applied it (an effect's `fromYou` in H.setTarget)
        eff.FromYou, eff.SourceKey = e.fromYou == true, e.fromYou and 1 or (e.source or 0)
        r.FromYou = r.FromYou == true or e.fromYou == true
        r.FromYouCount = (r.FromYouCount or 0) + (e.fromYou and 1 or 0)
      end
      r.Effects[#r.Effects + 1] = eff
    end
    return out
  end
  ShroudGetSocialSummary = function()
    if not S.char.present then return nil end
    return copy(S.social)
  end
  -- API 18: the guild message ("" outside a guild). H.S.noGuildMotd = true: an older client.
  if S.noGuildMotd then
    ShroudGetGuildMotd = nil
  else
    ShroudGetGuildMotd = function()
      if not S.char.present or not S.social.inGuild then return "" end
      return S.social.motdGetter or S.social.guildMotd or ""
    end
  end
  ShroudGetTotalAdventurerExperience = function() return S.char.present and S.char.adv or 0 end
  ShroudGetTotalProducerExperience = function() return S.char.present and S.char.prod or 0 end
  -- Character stats: { name, label, value, hidden } (H.S.stats).
  ShroudGetStatCount = function() return #S.stats end
  ShroudGetStatNameByNumber = function(i) local st = S.stats[i + 1]; return st and st.name or "INVALID" end
  ShroudGetStatDescriptionByNumber = function(i) local st = S.stats[i + 1]; return st and st.label or "INVALID" end
  ShroudGetStatValueByNumber = function(i)
    local st = S.stats[i + 1]
    if not st then return -999 end
    return st.hidden and 0 or st.value
  end
  ShroudIsStatVisible = function(i)
    local st = type(i) == "number" and S.stats[i + 1]
    if type(i) == "string" then
      for _, x in ipairs(S.stats) do if x.name == i then st = x end end
    end
    return st ~= nil and st ~= false and not st.hidden
  end
  -- API 25: the maximums are the Health / Focus stats (as the docs say), the current values the character's.
  ShroudGetPlayerVitals = function()
    if not S.char.present then return nil end
    local function st(name) for _, x in ipairs(S.stats) do if x.name == name then return x.value end end end
    return { health = S.char.hp, maxHealth = st("Health") or S.char.hp, focus = S.char.focus,
             maxFocus = st("Focus") or S.char.focus }
  end
  ShroudGetStatValueByName = function(name)
    for _, x in ipairs(S.stats) do if x.name == name then return x.hidden and 0 or x.value end end
    return -999
  end
  -- H.S.xpCalls counts the level-progress and pool reads (review 83).
  local function xpCall(k) S.xpCalls = S.xpCalls or {} S.xpCalls[k] = (S.xpCalls[k] or 0) + 1 end
  ShroudGetPooledAdventurerExperience = function()
    xpCall("advPool")
    return S.char.present and S.char.advPool or 0
  end
  ShroudGetPooledProducerExperience = function()
    xpCall("prodPool")
    return S.char.present and S.char.prodPool or 0
  end
  ShroudGetPlayerCombatMode = function() return S.combat == true end
  ShroudGetLevelProgress = function()
    xpCall("progress")
    if not S.char.present then return nil end
    return copy(S.char.progress)
  end

  -- H.S.api43: the client refuses a character-scope write with no character (one console line an add-on).
  local function noCharRefused(scope)
    if not (S.api43 and scopeOf(scope) == "character:nochar") then return false end
    if not S.noCharLogged then
      S.noCharLogged = true
      S.logs[#S.logs + 1] = "[game] no character: character-scope saved variable not written"
    end
    return true
  end
  ShroudSetSavedVar = function(key, value, scope)
    if noCharRefused(scope) then return false end
    if S.saveRefused then return false end      -- H.S.saveRefused: the game refuses to store anything
    if S.refuseKeys and S.refuseKeys[key] then return false end   -- H.S.refuseKeys = { [key] = true }: just those
    if type(key) ~= "string" or key == "" or #key > 128 or key:find("[/\\%c]") then return false end
    local t = type(value)
    if t == "function" or t == "thread" or t == "userdata" then return false end
    -- In game (2026-10-07) a "/" in saved text was written as "\/", which the game's loader refuses, dropping the
    -- whole file: Toolbox must never hand one over (core.lua's encodeText). Raised here so every test checks it.
    -- And (2026-10-08) a negative number: the loader stops at its "-" ("Unexpected token : '-'"), same loss. Numbers
    -- the saver could write with an exponent ("1E-05", "1E+15") or as NaN / Infinity are refused here too.
    local function slash(v, path)
      if type(v) == "string" and v:find("/", 1, true) then
        error("saved var '" .. key .. "' holds a '/' (" .. path .. "): the game's loader refuses it", 3)
      end
      -- Stricter than the game is known to be: only the text Toolbox's escaping leaves (core.lua's T.SAVED_CHARS).
      if type(v) == "string" and v:find("[^ !#$%%&'()*+,%-%.0-9:;<=>?@A-Z%[%]^_`a-z{|}~]") then
        error("saved var '" .. key .. "' holds unescaped text " .. string.format("%q", v) .. " (" .. path .. ")", 3)
      end
      if type(v) == "number" and (v < 0 or v ~= v or v >= 1e15 or (v > 0 and v < 1e-4)
          or (v == 0 and 1 / v < 0)) then
        error("saved var '" .. key .. "' holds the number " .. tostring(v) .. " (" .. path .. "): the game's loader"
          .. " refuses a '-' (or an exponent)", 3)
      end
      if type(v) == "table" then
        for k, x in pairs(v) do
          slash(k, path .. " key")
          slash(x, path .. "." .. tostring(k))
        end
      end
    end
    slash(value, key)
    local sc = scopeOf(scope)
    S.memory[sc] = S.memory[sc] or {}
    S.memory[sc][key] = copy(value)
    S.dirty = true
    return true
  end
  ShroudGetSavedVar = function(key, scope)
    if S.api43 and scopeOf(scope) == "character:nochar" then return nil end
    local t = S.memory[scopeOf(scope)]
    return t and t[key]      -- by reference, as documented
  end
  ShroudDeleteSavedVar = function(key, scope)
    if noCharRefused(scope) then return false end
    if S.deleteRefuse and S.deleteRefuse[key] then return false end   -- H.S.deleteRefuse = { [key] = true }
    local t = S.memory[scopeOf(scope)]
    if not t or t[key] == nil then return false end
    t[key] = nil
    return true
  end
  ShroudFlushSavedVars = function()
    if S.flushFails then return false end     -- H.S.flushFails: the game refuses the write
    -- The game's 256 KB is a whole file's (an add-on's scope; confirmed 2026-10-13): past it, nothing of that file is
    -- written. Raised here, so a test can't pass with a file the game would drop (Toolbox refuses the write first).
    -- H.S.fileLimitAsGame: as the game, that file is left as it was on disk and the flush answers false.
    local over = nil
    for scope, keys in pairs(S.memory) do
      local size = H.JsonSize(keys)
      if size > 256 * 1024 then
        if not S.fileLimitAsGame then
          error("saved file '" .. tostring(scope) .. "' is " .. size .. " bytes: past the game's 256 KB a file, it"
            .. " wouldn't be written at all", 2)
        end
        over = over or {}
        over[scope] = true
      end
    end
    if over then
      for scope, keys in pairs(S.memory) do
        if not over[scope] then S.disk[scope] = copy(keys) end
      end
      S.flushes = S.flushes + 1
      return false
    end
    S.disk = copy(S.memory)
    S.flushes = S.flushes + 1
    S.dirty = false
    return true
  end
  -- Backups (API 39; H.S.noBackups: an older client): H.S.backups[file] = { { name, data = the file on disk } },
  -- newest first, 5 kept, one a minute a file; the name names the file (the scope's).
  if not S.noBackups and not H.olderClient then
    S.backupAt = S.backupAt or {}
    ShroudBackupSavedVars = function(scope)
      if not S.inCallback then return false, "noAddon" end
      local sc = scopeOf(scope)
      if S.disk[sc] == nil or next(S.disk[sc]) == nil then return false, "noFile" end
      if S.backupAt[sc] and ShroudTime - S.backupAt[sc] < 60 then return false, "rateLimited" end
      S.backupAt[sc] = ShroudTime
      local list = S.backups[sc] or {}
      S.backups[sc] = list
      local name = H.BackupName(sc)
      table.insert(list, 1, { name = name, data = copy(S.disk[sc]) })
      while #list > 5 do table.remove(list) end
      return true, name
    end
    ShroudListSavedVarBackups = function(scope)
      if not S.inCallback then return nil, "noAddon" end
      local out = {}
      for i, b in ipairs(S.backups[scopeOf(scope)] or {}) do out[i] = { name = b.name, time = 0, size = 100 } end
      return out
    end
    -- The backup in place of the file, on disk and in memory (unflushed changes lost); the replaced file kept as a
    -- backup first (nil when there was none). H.S.restoreRefuse = a reason.
    ShroudRestoreSavedVarBackup = function(scope, name)
      if not S.inCallback then return false, "noAddon" end
      if S.restoreRefuse then return false, S.restoreRefuse end
      local sc = scopeOf(scope)
      local list = S.backups[sc] or {}
      local found = nil
      for _, b in ipairs(list) do
        if b.name == name then found = b end
      end
      if type(name) ~= "string" or not name:find("^toolbox%.") then return false, "badName" end
      if not found then return false, "notFound" end
      S.restoreAt = S.restoreAt or {}        -- one a minute a file, counted only when it passes every check
      if S.restoreAt[sc] and ShroudTime - S.restoreAt[sc] < 60 then return false, "rateLimited" end
      S.restoreAt[sc] = ShroudTime
      local kept = nil
      if S.disk[sc] ~= nil and next(S.disk[sc]) ~= nil then
        kept = H.BackupName(sc)
        table.insert(list, 1, { name = kept, data = copy(S.disk[sc]) })
        while #list > 5 do table.remove(list) end
      end
      S.disk[sc] = copy(found.data)
      S.memory[sc] = copy(found.data)
      S.restores = (S.restores or 0) + 1
      return true, kept
    end
  else
    ShroudBackupSavedVars = nil
    ShroudListSavedVarBackups = nil
    ShroudRestoreSavedVarBackup = nil
  end

  ShroudRegisterPeriodic = function(name, fn, period, repeating)
    -- H.S.periodMin: a client refusing shorter periods than the documented 0.01 (as the live one did, 2026-10-14)
    if type(fn) ~= "function" or period < (S.periodMin or 0.01) then return false end
    S.periodics[name] = { fn = fn, period = period, repeating = repeating, due = ShroudTime + period }
    return true
  end
  -- An enumerator, as in game: only `for name in list do` walks it (a function here).
  ShroudListPeriodics = function()
    local out = {}
    for name in pairs(S.periodics) do out[#out + 1] = name end
    table.sort(out)
    local i = 0
    return function()
      i = i + 1
      return out[i]
    end
  end
  ShroudRemovePeriodic = function(name)
    local had = S.periodics[name] ~= nil
    S.periodics[name] = nil
    return had
  end

  -- Textures and sound (async load: a clip shows up in ShroudListSound after a moment).
  AudioType = { WAV = "WAV", OGGVORBIS = "OGGVORBIS", MPEG = "MPEG" }
  ShroudLoadTexture = function(path) return S.files[path] and 7 or -1 end
  ShroudLoadSound = function(path, _)
    if type(path) ~= "string" or path:find("%.%.") then return false end
    if not S.files[path] and not S.acceptMissing then return false end
    if S.files[path] then
      S.pendingClips[#S.pendingClips + 1] = { name = path:match("([^/\\]+)%.%w+$"), due = ShroudTime + 0.5 }
    end
    return true
  end
  ShroudListSound = function()
    local out = {}
    for i, c in ipairs(S.clips) do out[i] = c end
    return out
  end
  -- Sound handles (API 34; H.S.noSoundHandles: an older client). The id is the clip's slot, taken at the call and
  -- listed as "" until loaded; the same path (any case, \ or /) loading or loaded gives the same id; a failed load's
  -- slot stays empty. S.clipPaths[id] = its path; H.S.failSounds[path] = true: the file is found but won't decode.
  if not S.noSoundHandles then
    local function samePath(a, b) return a:gsub("\\", "/"):lower() == b:gsub("\\", "/"):lower() end
    ShroudLoadSoundHandle = function(path, _)
      if type(path) ~= "string" or path == "" or path:find("%.%.") or path:find("^/") or path:find("^%a:") then
        return nil, "badPath"
      end
      if not S.files[path] then return nil, "missing" end
      for id, p in pairs(S.clipPaths) do
        if samePath(p, path) and S.clipState[id] ~= "failed" then return id end
      end
      local id = #S.clips + 1
      S.clips[id], S.clipPaths[id], S.clipState[id] = "", path, "loading"
      S.pendingClips[#S.pendingClips + 1] = { id = id, name = path:match("([^/\\]+)%.%w+$"), due = ShroudTime + 0.5,
        fail = S.failSounds and S.failSounds[path] }
      return id
    end
    ShroudGetSoundState = function(id)
      return type(id) == "number" and S.clipState[id] or "none"
    end
    ShroudListSoundPaths = function()
      local out = {}
      for i = 1, #S.clips do out[i] = S.clipPaths[i] or "" end
      return out
    end
  else
    ShroudLoadSoundHandle, ShroudGetSoundState, ShroudListSoundPaths = nil, nil, nil
  end
  -- The file picker (API 33; H.S.noPicker: an older client): opens on a gesture, one list at a time; H.pickFile(path)
  -- answers it (nil = the player closed it). S.pick = { kind, fn, title } while open.
  if not S.noPicker then
    ShroudPickFile = function(kind, fn, options)
      if kind ~= "sound" and kind ~= "image" then return false, "badKind" end
      if type(fn) ~= "function" then return false, "badCallback" end
      if options ~= nil then
        assert(type(options) == "table", "options must be a table")
        for k in pairs(options) do assert(k == "title", "unknown option " .. tostring(k)) end
        assert(options.title == nil or (type(options.title) == "string" and #options.title <= 64), "title: 64 at most")
      end
      if S.pick then return false, "busy" end
      if not S.gesture then return false, "needsGesture" end
      S.pick = { kind = kind, fn = fn, title = options and options.title }
      return true
    end
  else
    ShroudPickFile = nil
  end
  ShroudListSoundReset = function()
    local had = #S.clips > 0
    S.clips, S.clipPaths, S.clipState = {}, {}, {}
    return had
  end
  ShroudPlaySoundChannel = function(id, volume)
    if type(id) ~= "number" or id < 1 or id > #S.clips or S.clips[id] == "" or S.channelsBusy then return -1 end
    S.played[#S.played + 1] = { name = S.clips[id], volume = volume }
    S.channel = { name = S.clips[id], untilT = ShroudTime + (S.undecodable and 0 or 1) }
    return 1
  end
  -- What channel 1 is playing ("" once finished; at once for a clip that didn't decode).
  ShroudIsChannelPlaying = function(ch)
    if ch ~= 1 or not S.channel or ShroudTime >= S.channel.untilT then return "" end
    return S.channel.name
  end

  -- Buffs: one flat entry per effect; grouped by name for ShroudGetPlayerBuff.
  local function effect(i) return S.char.present and S.buffs[i + 1] or nil end
  ShroudGetBuffCount = function() return S.char.present and #S.buffs or 0 end
  ShroudGetBuffName = function(i) local e = effect(i); return e and e.name or "Invalid" end
  -- H.S.staleEvery = N: the game refreshes the value only every N seconds (holding it in between).
  ShroudGetBuffTimeRemaining = function(i)
    local e = effect(i)
    if not e then return -1 end
    if S.staleEvery and e.remaining and e.remaining > 0 then
      if not e.reportedAt or ShroudTime - e.reportedAt >= S.staleEvery then
        e.reported, e.reportedAt = e.remaining, ShroudTime
      end
      return e.reported
    end
    return e.remaining
  end
  ShroudGetBuffIcon = function(i) local e = effect(i); return e and (e.icon or -1) or -1 end
  -- Buff categories (API 23). H.S.noCategories = true: an older client.
  if not S.noCategories then
    ShroudBuffCategories = { "Other", "Food", "Potion", "Blessing", "Poison", "Skill", "Song", "Pet", "Consumable",
                             "Equipment", "Event", "Environment", "Creature" }
    ShroudGetBuffCategory = function(i) local e = effect(i); return e and H.categoryOf(e) or nil end
  else
    ShroudBuffCategories, ShroudGetBuffCategory = nil, nil
  end
  ShroudGetBuffDescription = function(i) local e = effect(i); return e and (e.label or e.name) or "Invalid" end
  ShroudGetBuffTooltip = function(i)
    local e = effect(i)
    if not e then return "" end
    return e.tooltip or ((e.label or e.name) .. "\n" .. math.floor(e.remaining or 0) .. "s")   -- its name first
  end
  ShroudGetPlayerBuff = function()
    if not S.char.present then return nil end
    local out, by = {}, {}
    for _, e in ipairs(S.buffs) do
      local r = by[e.name]
      if not r then
        r = { RuneName = e.name, RuneId = #out + 1, IsDebuff = e.debuff == true, IconId = e.icon or -1,
              StackCount = 0, Effects = {} }
        if not S.noCategories then r.Category = H.categoryOf(e) end
        by[e.name] = r
        out[#out + 1] = r
      end
      r.StackCount = r.StackCount + 1
      -- Durations by H.S.durationMode: "remaining" is what the game reports (seconds; CurrentDuration = left).
      local total, rem, cur, tot = e.total or e.remaining or 0, e.remaining or 0, 0, 0
      if S.durationMode == "elapsed" then tot, cur = total, total - rem
      elseif S.durationMode == "remaining" then tot, cur = total, rem
      elseif S.durationMode == "ms" then tot, cur = total * 1000, (total - rem) * 1000
      elseif S.durationMode == "nonsense" then tot, cur = 7, 3 end
      if S.durationMode == "absent" then       -- what the game seemed to report while its objects went unread
        r.Effects[#r.Effects + 1] = { Description = "", Value = 0 }
      else
        r.Effects[#r.Effects + 1] = { Description = e.description or "", Value = e.value or 0, CurrentDuration = cur,
                                      TotalDuration = tot, TotalTick = 0 }
      end
    end
    -- H.S.buffObjects: like the game (2026-09-28), entries are objects whose fields can only be read
    -- by name, not the documented tables: real userdata where the runtime can make it (LuaJIT's
    -- newproxy), else empty tables with an __index.
    if S.buffObjects then
      local proxy = rawget(_G, "newproxy")
      for i, r in ipairs(out) do
        if proxy then
          local u = proxy(true)
          getmetatable(u).__index = r
          out[i] = u
        else
          out[i] = setmetatable({}, { __index = r })
        end
      end
    end
    return out
  end

  Shroud = { UI = H.makeUI(), Command = H.command,
    Keybind = H.keybind, GetKeybind = H.getKeybind, RemoveCommand = function(name)
    local had = S.commands[name] ~= nil
    S.commands[name] = nil
    return had
  end }
end

-- ---------------------------------------------------------------------------
-- Shroud.Command
-- ---------------------------------------------------------------------------

function H.command(spec)
  need_callback("Shroud.Command")
  for k in pairs(spec) do
    if k ~= "name" and k ~= "help" and k ~= "run" then error("Shroud.Command: unknown field " .. k, 2) end
  end
  if type(spec.help) ~= "string" or spec.help == "" then error("Shroud.Command: help is required", 2) end
  if #spec.help > 120 then error("Shroud.Command: help longer than 120", 2) end
  if type(spec.run) ~= "function" then error("Shroud.Command: run must be a function", 2) end
  local name = tostring(spec.name or ""):gsub("^/", ""):lower()
  if not name:match("^[a-z][a-z0-9]+$") or #name < 3 or #name > 24 then return false, "badName" end
  if S.taken[name] then return false, S.taken[name] end
  S.commands[name] = spec.run
  return true, "ok"
end

-- Key bindings. H.S.badKeys[key] = true makes a suggested key unusable (raises, as the docs
-- say for "a key it cannot use"); H.S.gameKeys[key] = true makes it a game key.
function H.keybind(spec)
  need_callback("Shroud.Keybind")
  for k in pairs(spec) do
    if k ~= "id" and k ~= "label" and k ~= "key" and k ~= "onPress" then
      error("Shroud.Keybind: unknown field " .. k, 2)
    end
  end
  if type(spec.label) ~= "string" or spec.label == "" or #spec.label > 48 then error("Shroud.Keybind: bad label", 2) end
  if type(spec.onPress) ~= "function" then error("Shroud.Keybind: onPress must be a function", 2) end
  -- (Keys listed in H.S.badKeys are refused, as the game refuses an unusable key.)
  local badKey = type(spec.key) ~= "string" or (S.badKeys or {})[spec.key]
  if spec.key ~= nil and badKey then error("Shroud.Keybind: can't use key " .. tostring(spec.key), 2) end
  S.keybinds[spec.id] = { key = spec.key or "", onPress = spec.onPress }
  return true, "ok"
end

function H.getKeybind(id)
  local b = S.keybinds[id]
  if not b then return nil end
  if b.key == "" then return "", "unbound" end
  if (S.gameKeys or {})[b.key] then return b.key, "gameKey" end
  return b.key, "bound"
end

-- The player presses a binding's key.
function H.press(id)
  humanPace()
  local b = S.keybinds[id]
  assert(b and b.key ~= "", "no key for " .. id)
  return H.call(b.onPress)
end

-- Types a chat command, e.g. H.chat("/tbx reset").
function H.chat(line)
  humanPace()
  local name, args = line:match("^/(%S+)%s?(.*)$")
  local run = S.commands[name:lower()]
  assert(run, "no command /" .. name)
  -- running a command is a player gesture (docs, Slash commands)
  S.gesture, S.gestureUses = true, 0
  local ok, res = pcall(H.call, function() return run(args or "") end)
  S.gesture, S.gestureUses = false, 0
  if not ok then error(res, 2) end
  return res
end

-- ---------------------------------------------------------------------------
-- Shroud.UI
-- ---------------------------------------------------------------------------

local COMMON = { id = true, class = true, style = true, visible = true, tooltip = true, onHover = true }
local FIELDS = {
  Window = { title = 1, width = 1, height = 1, x = 1, y = 1, minWidth = 1, minHeight = 1, resizable = 1,
             escCloses = 1, onClose = 1, children = 1, compact = 1 },
  Row = { children = 1 }, Column = { children = 1 }, Scroll = { children = 1 },
  Grid = { columns = 1, children = 1 },
  Label = { text = 1 },
  Button = { text = 1, onClick = 1, enabled = 1 },
  Image = { texture = 1, width = 1, height = 1, onClick = 1, tint = 1, uv = 1, rotation = 1, sweep = 1 },
  IconButton = { texture = 1, onClick = 1, tint = 1, uv = 1, rotation = 1, sweep = 1 },
  HudFrame = { x = 1, y = 1, width = 1, height = 1, children = 1 },
  TextField = { text = 1, placeholder = 1, maxLength = 1, onChange = 1, onSubmit = 1, enabled = 1 },
  Dropdown = { choices = 1, value = 1, onChange = 1, enabled = 1 },
  Bar = { value = 1, color = 1 },
  Slider = { min = 1, max = 1, step = 1, value = 1, onChange = 1, enabled = 1 },
  Toggle = { text = 1, value = 1, onChange = 1, enabled = 1 },
}

-- As in game: destroying an element destroys everything inside it, and using a destroyed element
-- raises "Shroud.UI: this <Kind> was destroyed" (reported 2026-09-29 after gluing a strip).
-- A frame or window the game refused (no room) wasn't made: it leaves the counts (its children are the caller's).
local function uncount(e)
  e.destroyed = true
  S.live = math.max(0, (S.live or 0) - 1)
  S.text = math.max(0, (S.text or 0) - (e.textCharged or 0))
end

local function destroyTree(e)
  if type(e) ~= "table" or e.destroyed then return end
  e.destroyed = true
  S.live = math.max(0, (S.live or 0) - 1)
  S.text = math.max(0, (S.text or 0) - (e.textCharged or 0))
  for _, c in ipairs(e.children or {}) do destroyTree(c) end
end
H.destroyTree = destroyTree

local Element = {}
-- element -> its parent (a side table: a parent field would make element trees cyclic for copy())
local PARENT = setmetatable({}, { __mode = "k" })
Element.__index = Element

-- The game clamps margins to -64..256 and paddings to 0..256 (docs: "every value is clamped to
-- a sensible range"); do the same so layouts that rely on a bigger overlap fail here too.
local CLAMP = { margin = { -64, 256 }, marginLeft = { -64, 256 }, marginRight = { -64, 256 },
                marginTop = { -64, 256 }, marginBottom = { -64, 256 }, padding = { 0, 256 },
                paddingLeft = { 0, 256 }, paddingRight = { 0, 256 }, paddingTop = { 0, 256 },
                paddingBottom = { 0, 256 } }
-- The style properties the reference documents ("Styles and classes"). An unknown one made the game refuse a whole
-- settings page (flexBasis, 2026-10-10: the page showed blank), so it raises here too.
local STYLE_KEYS = {}
for k in ("width height minWidth minHeight maxWidth maxHeight flexDirection flexGrow flexShrink flexWrap alignItems "
    .. "alignSelf justifyContent margin marginLeft marginRight marginTop marginBottom padding paddingLeft "
    .. "paddingRight paddingTop paddingBottom color backgroundColor borderColor tint rotate opacity borderWidth "
    .. "borderRadius fontSize fontStyle textAlign whiteSpace"):gmatch("%S+") do STYLE_KEYS[k] = true end
-- Values the game checks (its own error, 2026-10-23: "flex-end" refused, so the planner's confirmation window wasn't
-- made): the reference lists none, so only the ones seen.
local STYLE_VALUES = { justifyContent = { start = true, center = true, ["end"] = true, ["space-between"] = true,
                                          ["space-around"] = true } }
local function clampStyle(style)
  for k, v in pairs(style) do
    if not STYLE_KEYS[k] then error("Shroud.UI: unknown style property '" .. tostring(k) .. "'", 3) end
    if STYLE_VALUES[k] and not STYLE_VALUES[k][v] then
      error("Shroud.UI: style " .. k .. ": expected \"start\", \"center\", \"end\", \"space-between\" or"
        .. " \"space-around\" (got " .. tostring(v) .. ")", 3)
    end
  end
  for k, range in pairs(CLAMP) do
    local v = style[k]
    if type(v) == "number" then style[k] = math.max(range[1], math.min(range[2], v)) end
  end
  return style
end

function Element:Find(id)
  for _, c in ipairs(self.children or {}) do
    if c.id == id then return c end
    local hit = c.Find and c:Find(id)
    if hit then return hit end
  end
  return nil
end
function Element:SetStyle(style)
  self.style = self.style or {}
  for k, v in pairs(style) do self.style[k] = v end
  clampStyle(self.style)
end
function Element:Add(child)
  self.children = self.children or {}
  self.children[#self.children + 1] = child
  if type(child) == "table" then PARENT[child] = self end
  S.created = (S.created or 0) + 1
  return child
end
function Element:Clear()
  S.destroyed = (S.destroyed or 0) + #(self.children or {})
  for _, c in ipairs(self.children or {}) do destroyTree(c) end   -- cleared children are destroyed
  self.children = {}
end
function Element:SetVisible(v) self.visible = v end
-- Docs: SetEnabled / IsEnabled on every element (a disabled one is greyed out and ignores the pointer).
function Element:SetEnabled(on) self.enabled = on == true end
function Element:IsEnabled() return self.enabled ~= false end
function Element:Destroy()
  destroyTree(self)
  local parent = PARENT[self]                   -- as in game, it leaves its parent too
  if parent and parent.children then
    for i, c in ipairs(parent.children) do
      if c == self then table.remove(parent.children, i) break end
    end
  end
  for id, f in pairs(S.frames) do if f == self then S.frames[id] = nil end end
  for id, w in pairs(S.windows) do if w == self then S.windows[id] = nil end end
end
-- Theme classes, as a set (the class field may be a name or a list).
local KNOWN_CLASSES = { button = 1, heading = 1, inset = 1, card = 1, badge = 1, warning = 1, good = 1, bad = 1,
                        bodycopy = 1, text = 1, dim = 1, bright = 1, title = 1, link = 1 }
function Element:Classes()
  if not self.classSet then
    self.classSet = {}
    local c = self.class
    for _, name in ipairs(type(c) == "table" and c or { c }) do self.classSet[name] = true end
  end
  return self.classSet
end
function Element:AddClass(name)
  if not KNOWN_CLASSES[name] then error("unknown class " .. tostring(name), 2) end
  self:Classes()[name] = true
end
function Element:RemoveClass(name) self:Classes()[name] = nil end
function Element:SetTexture(id) self.texture = id end
function Element:SetColor(c) self.color = c end
-- API 25 redraws a picture when SetUV changes it (before, only its first uv was drawn).
function Element:SetUV(x, y, w, h) self.uv = { x, y, w, h } end
function Element:SetTint(color) self.tint = color end
-- API 38: the game turns the picture with the compass heading (true: a needle; a table: { offset, reverse }; false
-- stops it). A client below 38 has no such method: calling it raises, as a missing method on a game object does.
function Element:FollowHeading(on)
  if (H.apiVersion or 65) < 38 then error("attempt to call a nil value (method 'FollowHeading')", 2) end
  if self.kind ~= "Image" and self.kind ~= "IconButton" then
    error("Shroud.UI: FollowHeading is for an Image or IconButton", 2)
  end
  self.following = on
end
-- The cooldown wedge (API 25, Image and IconButton): SetSweep(fraction | nil) sets it and stops a timer;
-- SetSweepTimer(start, duration[, { warnBelow, warnColor }]) lets the game run it on ShroudTime's clock
-- (it clears itself at the end); SetSweepTimer(nil) stops it. Checked like the game: a lone duration
-- is refused ("SetSweepTimer takes a number", seen 2026-09-30), and so is one over a day.
-- `timerCalls` counts the timers set.
local function isPicture(e) return e.kind == "Image" or e.kind == "IconButton" end
function Element:SetSweep(f)
  if not isPicture(self) then error("Shroud.UI: SetSweep is for an Image or IconButton", 2) end
  if f ~= nil and type(f) ~= "number" then error("Shroud.UI: SetSweep takes a number", 2) end
  self.sweepTimer = nil
  self.sweepAmount = f and math.max(0, math.min(1, f)) or nil
end
function Element:SetSweepTimer(start, duration, options)
  if not isPicture(self) then error("Shroud.UI: SetSweepTimer is for an Image or IconButton", 2) end
  if start == nil then self.sweepTimer = nil return end
  if type(start) ~= "number" or type(duration) ~= "number" then
    error("Shroud.UI: SetSweepTimer takes a number", 2)
  end
  -- As in game (2026-09-30): a day at most.
  if duration <= 0 or duration > 86400 then
    error("Shroud.UI: SetSweepTimer duration is seconds, above 0 and at most 86400", 2)
  end
  if options ~= nil then
    if type(options) ~= "table" then error("Shroud.UI: SetSweepTimer options must be a table", 2) end
    for k in pairs(options) do
      if k ~= "warnBelow" and k ~= "warnColor" then error("Shroud.UI: SetSweepTimer has no option '" .. k .. "'", 2) end
    end
  end
  self.sweepAmount = nil
  self.sweepTimer = { start = start, duration = duration, warnBelow = options and options.warnBelow,
                      warnColor = options and options.warnColor }
  self.timerCalls = (self.timerCalls or 0) + 1
end
-- What the wedge shows now: the fraction covered (nil: none) and whether it is in its warning colour.
function Element:SweepNow()
  local t = self.sweepTimer
  if t then
    local now = type(ShroudTime) == "number" and ShroudTime or 0
    if t.duration <= 0 or now >= t.start + t.duration then return nil, false end
    local f = math.max(0, (now - t.start) / t.duration)
    return f, t.warnBelow ~= nil and (t.start + t.duration - now) < t.warnBelow
  end
  if self.sweepAmount and self.sweepAmount > 0 then return self.sweepAmount, false end
  return nil, false
end
function Element:SetSize(w, h) self.width, self.height = w, h end
-- Laid-out size. Models a theme class with a minimum height (H.S.themeMinHeight):
-- an explicit minHeight overrides it; maxHeight caps the result.
function Element:GetSize()
  if self.laidOut then return self.laidOut[1], self.laidOut[2] end   -- a test sets what the game laid out
  local st = self.style or {}
  local h = st.height or 20
  h = math.max(h, st.minHeight or S.themeMinHeight or 0)
  if st.maxHeight then h = math.min(h, st.maxHeight) end
  return 200, h
end
function Element:IsVisible() return self.visible ~= false end
function Element:SetText(t)
  local was = self.text
  self.text = t
  local ok, err = pcall(chargeText, self)
  if not ok then self.text = was; error(err, 2) end
end
function Element:SetTooltip(t)
  local was = self.tooltip
  self.tooltip = t
  local ok, err = pcall(chargeText, self)
  if not ok then self.tooltip = was; error(err, 2) end
end
function Element:GetText() return self.text end
function Element:OnSubmit(fn) self.submitMethod = fn return self end
function Element:SetValue(v) self.value = v end
-- Dropdown (docs): replace or read the choices; the 1-based index of the current one (0 for none).
function Element:SetChoices(list)
  local was = self.choices
  self.choices = copy(list)
  local ok, err = pcall(chargeText, self)
  if not ok then self.choices = was; error(err, 2) end
end
function Element:GetChoices() return copy(self.choices or {}) end
function Element:GetIndex()
  for i, c in ipairs(self.choices or {}) do if c == self.value then return i end end
  return 0
end
function Element:GetValue() return self.value end
function Element:Show()
  if S.showRefused then return false end
  self.shown = true
  return true
end
function Element:Hide() self.shown = false end
function Element:IsShown() return self.shown == true end
function Element:GetPosition() return self.x, self.y end
function Element:SetPosition(x, y) self.x, self.y = x, y end

-- Every method but Destroy raises on a destroyed element, as the game does.
for name, fn in pairs(Element) do
  if type(fn) == "function" and name ~= "Destroy" then
    Element[name] = function(self, ...)
      if type(self) == "table" and self.destroyed then
        error("Shroud.UI: this " .. tostring(self.kind or "element") .. " was destroyed", 2)
      end
      return fn(self, ...)
    end
  end
end

function H.makeUI()
  local UI = {}
  for kind, fields in pairs(FIELDS) do
    UI[kind] = function(spec)
      need_callback("Shroud.UI." .. kind)
      if type(spec) == "string" then spec = { text = spec } end
      for k in pairs(spec) do
        if not COMMON[k] and not fields[k] then error("UI." .. kind .. ": unknown field " .. k, 2) end
      end
      S.constructed = (S.constructed or 0) + 1
      -- The game's cap on live elements (found in game 2026-09-30, the settings window keeping every page).
      if (S.live or 0) >= H.MAX_ELEMENTS then
        error("Shroud.UI: this add-on already has " .. H.MAX_ELEMENTS .. " elements", 2)
      end
      if (S.text or 0) + textCost(kind, spec) > H.MAX_TEXT then
        error("Shroud.UI: this add-on's text is over " .. H.MAX_TEXT .. " characters", 2)
      end
      -- The game's element-creation cap: a burst of CREATE_BURST, refilling CREATE_RATE a second
      -- (AGENTS.md, "Limits"). Exceeding it raises, as in game (2026-09-28, Combat Detailed at start-up); the
      -- element refused isn't made, so it isn't counted.
      local now = type(ShroudTime) == "number" and ShroudTime or 0
      local b = S.createBucket or { tokens = H.CREATE_BURST, at = now }
      b.tokens = math.min(H.CREATE_BURST, b.tokens + math.max(0, now - b.at) * H.CREATE_RATE)
      b.at = now
      S.createBucket = b
      if b.tokens < 1 then error("Shroud.UI: elements are being created too fast", 2) end
      b.tokens = b.tokens - 1
      S.live = (S.live or 0) + 1
      if S.live > (S.livePeak or 0) then S.livePeak = S.live end
      local e = setmetatable(copy(spec), Element)
      if type(e.style) == "table" then clampStyle(e.style) end
      e.kind = kind
      chargeText(e)
      e.children = spec.children     -- keep the real child objects
      for _, c in ipairs(e.children or {}) do
        if type(c) == "table" then PARENT[c] = e end
      end
      e.onClose = spec.onClose
      e.onClick = spec.onClick
      e.onChange = spec.onChange
      if kind == "HudFrame" then
        assert(type(spec.id) == "string", "HudFrame id required")
        -- Docs: at most 8 HUD frames per add-on (one rebuilt under the same id replaces the old one).
        local live = 0
        for id, f in pairs(S.frames) do
          if id ~= spec.id and not f.destroyed then live = live + 1 end
        end
        if live >= H.MAX_HUD_FRAMES then
          uncount(e)                             -- refused: not made, so not counted
          error("Shroud.UI: too many HUD frames (" .. H.MAX_HUD_FRAMES .. " per add-on)", 2)
        end
        S.frames[spec.id] = e
      end
      if kind == "Window" then
        assert(type(spec.id) == "string", "Window id required")
        -- Docs: at most 8 windows per add-on (a window rebuilt under the same id replaces its old one).
        local live = 0
        for id, w in pairs(S.windows) do
          if id ~= spec.id and not w.destroyed then live = live + 1 end
        end
        local most = S.windowCap or (ShroudLuaApiVersion >= 41 and 30 or H.MAX_WINDOWS)   -- API 41: 30 an add-on
        if live >= most then
          uncount(e)
          error("Shroud.UI: too many windows (" .. most .. " per add-on)", 2)
        end
        -- Docs (API 19): a compact window can't hold a TextField or a Dropdown.
        if spec.compact then
          local function scan(x)
            if x.kind == "TextField" or x.kind == "Dropdown" then
              error("Shroud.UI: a compact window can't hold a " .. x.kind, 3)
            end
            for _, c in ipairs(x.children or {}) do scan(c) end
          end
          scan(e)
        end
        e.x, e.y = spec.x or 200, spec.y or 120
        e.shown = spec.visible == true
        e.compact = spec.compact == true
        S.windows[spec.id] = e
      end
      return e
    end
  end
  return UI
end

-- The player clicks a window's close button.
function H.closeWindow(id)
  local w = S.windows[id]
  w.shown = false
  if w.onClose then H.call(function() w.onClose(w) end) end
end

-- The player drags a window.
function H.moveWindow(id, x, y)
  S.windows[id].x, S.windows[id].y = x, y
end

-- The player changes a slider, toggle, ... (fires onChange; our own SetValue never does).
-- The settings window builds a category the first time it is shown; tests look controls up by id
-- across all of them, so build every category first (as picking each from its dropdown would).
-- The settings window keeps only the category shown built (config.lua): to reach a control, show the
-- category holding it, as a player picking it from the dropdown would.
local function allSettings(windowId, elementId)
  if windowId == "toolbox_config" and elementId and S.windows.toolbox_config and Toolbox
      and Toolbox.Config.ShowControl then
    humanPace()
    H.call(function() Toolbox.Config.ShowControl(elementId) end)
  end
end

function H.change(windowId, elementId, value)
  humanPace()
  allSettings(windowId, elementId)
  local c = S.windows[windowId]:Find(elementId)
  assert(c, "no element " .. elementId)
  assert(c.enabled ~= false, elementId .. " is greyed out (disabled): a player can't change it")
  c.value = value
  H.call(function() c.onChange(c, value) end)
end

-- The pointer enters (over = true) or leaves an element; nil elementId = the window itself.
function H.hover(windowId, elementId, over)
  local w = S.windows[windowId]
  local e = elementId and w:Find(elementId) or w
  assert(e.onHover, "no onHover on " .. windowId .. "/" .. tostring(elementId))
  H.call(function() e.onHover(e, over) end)
end

-- The player presses Enter in a text field.
function H.submit(windowId, elementId, text)
  allSettings(windowId, elementId)
  local f = S.windows[windowId]:Find(elementId)
  assert(f, "no element " .. elementId)
  f.text = text
  -- the spec's onSubmit and the OnSubmit method, as a client may run either or both (H.S.specSubmitIgnored: the
  -- live client of 2026-10-15, where Enter did nothing with only the spec's)
  S.submits = (S.submits or 0) + 1
  if f.onSubmit and not S.specSubmitIgnored then H.call(function() f.onSubmit(f, text) end) end
  if f.submitMethod then H.call(function() f.submitMethod(f, text) end) end
end

function H.click(windowId, elementId)
  humanPace()
  allSettings(windowId, elementId)
  local b = S.windows[windowId]:Find(elementId)
  assert(b, "no element " .. elementId)
  assert(b.enabled ~= false, elementId .. " is greyed out (disabled): a player can't click it")
  S.gesture = true                     -- a click in the add-on's window is a gesture (docs)
  local ok, err = pcall(H.call, function() b.onClick(b) end)
  S.gesture, S.gestureUses = false, 0
  if not ok then error(err, 2) end
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function H.call(fn, ...)
  local was = S.inCallback
  S.inCallback = true
  local r = { pcall(fn, ...) }
  S.inCallback = was
  if not r[1] then error(r[2], 2) end
  return select(2, (table.unpack or unpack)(r))
end

-- The player locks or unlocks the HUD (API 58): H.S.hudUnlocked follows, then ShroudOnHudLockChanged fires.
function H.hudLock(locked)
  S.hudUnlocked = not locked
  return H.callback("ShroudOnHudLockChanged", locked)
end

-- The game window changes (API 31): `fields` replace H.S.screen's, then ShroudOnScreenChanged fires.
function H.screenChanged(fields)
  for k, v in pairs(fields) do S.screen[k] = v end
  return H.callback("ShroudOnScreenChanged")
end

-- The player picks `path` in the open file list (nil: closes it).
function H.pickFile(path)
  local pick = assert(S.pick, "no file list open")
  S.pick = nil
  local kind = nil
  if path then kind = path:lower():find("%.wav$") and AudioType.WAV or AudioType.OGGVORBIS end
  return H.call(pick.fn, path, kind)
end

function H.callback(name, ...)
  local fn = _G[name]
  if fn then return H.call(fn, ...) end
end

-- The package's version (manifest.json): a returning player's `version_seen`, so a boot shows no "what's new".
do
  local f = assert(io.open(H.PACKAGE .. "/manifest.json", "r"))
  H.VERSION = assert(f:read("*a"):match('"version"%s*:%s*"([^"]+)"'))
  f:close()
end

local function manifest_files()
  local f = assert(io.open(H.PACKAGE .. "/manifest.json", "r"))
  local text = f:read("*a")
  f:close()
  local list = assert(text:match('"files"%s*:%s*%[([^%]]*)%]'), "manifest has no files list")
  local files = {}
  for name in list:gmatch('"([^"]+)"') do files[#files + 1] = name end
  return files
end

-- Loads the package files in manifest order into the shared global env and runs ShroudOnStart.
function H.load()
  Toolbox = nil
  ToolboxCopies = nil                  -- one copy per (re)load, as in the game
  for _, cb in ipairs(CALLBACKS) do _G[cb] = nil end
  for _, file in ipairs(manifest_files()) do
    local chunk = assert(loadfile(H.PACKAGE .. "/" .. file))
    chunk()   -- top level: not in a callback
  end
  H.callback("ShroudOnStart")
end

-- Fresh client with a character in the world. `disk` seeds saved-var files. Boots as a
-- returning player (already welcomed) unless `firstRun` is true.
-- A logout as the game does it (the reference): the world scene unloads with the character still in, the game
-- flushes, the character leaves (the character scope is then "nochar"), then ShroudOnLogOut. `stay`: still at the
-- login screen afterwards (H.S.char.present = true logs in again); else back in the world at once, as
-- H.S.char.name (set it first, or after: the next tick follows).
-- H.S.api43: ShroudOnBeforeLogOut first, the character still in, and the game's flush right after.
function H.logout(stay)
  if S.api43 then
    H.callback("ShroudOnBeforeLogOut")
    ShroudFlushSavedVars()
  end
  H.callback("ShroudOnSceneUnloaded")
  ShroudFlushSavedVars()
  S.char.present = false
  H.callback("ShroudOnLogOut")
  ShroudFlushSavedVars()
  if not stay then S.char.present = true end
end

-- A logout not chosen (lost connection, kick, idle) on an API 43 client: the character gone at the login screen,
-- then ShroudOnBeforeLogOut late, its writes still keyed to that character (S.char.leaving) though its name reads
-- nil, the flush, then ShroudOnLogOut.
function H.lostConnection(stay)
  S.char.present = false
  H.callback("ShroudOnSceneUnloaded")
  S.char.leaving = true
  H.callback("ShroudOnBeforeLogOut")
  ShroudFlushSavedVars()
  S.char.leaving = nil
  H.callback("ShroudOnLogOut")
  ShroudFlushSavedVars()
  if not stay then S.char.present = true end
end

-- A backup's name as the game makes it: the file's, then the local time ShroudTime stands for on 2026-10-16.
function H.BackupName(sc)
  local t = math.floor(ShroudTime or 0) % 86400
  return "toolbox." .. sc:gsub(":", ".") .. ".json.20261016-" .. string.format("%02d%02d%02d", math.floor(t / 3600),
    math.floor(t / 60) % 60, t % 60)
end

-- H.olderClient = true: every boot and reload is a client without API 39's backups (the recovery copies' path);
-- H.OlderClient(fn) wraps a test in it.
function H.OlderClient(fn)
  return function()
    H.olderClient = true
    local ok, err = pcall(fn)
    H.olderClient = nil
    if not ok then error(err, 0) end
  end
end

function H.boot(disk, time, firstRun)
  disk = copy(disk or {})
  if not firstRun then
    disk.account = disk.account or {}
    if disk.account.welcomed == nil then disk.account.welcomed = true end
    if disk.account.version_seen == nil then disk.account.version_seen = H.VERSION end
    -- a returning player's character ran Toolbox before: its sounds at their old full level (sounds.lua's `base`;
    -- new characters start at 0). A test of a new character's defaults uses H.firstBoot or its own disk.
    local who = "character:" .. (H.BOOT_NAME or "Tester")
    disk[who] = disk[who] or {}
    if disk[who].sounds == nil and not H.newCharacter then
      disk[who].sounds = { v = 3, volume = 70, base = 100, paths = {}, levels = {} }
    end
  end
  fresh(disk)
  S.time = time or 100
  install_api()
  H.load()
end

-- /lua reload: the host unloads (flushing saved vars), tears down UI, commands
-- and timers, then loads the files again. Engine time keeps running.
function H.reload()
  humanPace()                          -- /lua reload is typed by the player
  ShroudFlushSavedVars()
  S.stockHidden = false                -- the game releases an add-on's hide on reload
  S.vitalBarsHidden = false
  S.commands, S.periodics, S.windows, S.keybinds = {}, {}, {}, {}
  S.live = 0                           -- the game removes every element the add-on made
  S.text = 0
  local now = ShroudTime
  install_api()
  ShroudTime = now
  H.load()
end

-- Quit and relaunch the client. Only flushed saved vars survive; time restarts.
function H.restart(time, flushFirst)
  if flushFirst then ShroudFlushSavedVars() end
  local disk, char, date, serverTime, buffs, mode = S.disk, S.char, S.date, S.serverTime, S.buffs, S.durationMode
  local social, notes, gear, vigor, dataFiles = S.social, S.notes, S.gear, S.vigor, S.dataFiles
  fresh(disk)
  S.dataFiles = dataFiles                 -- the add-on's data folder, on disk
  -- the character's buffs and guild live on the server: they survive a client restart
  S.char, S.date, S.serverTime, S.buffs, S.durationMode = char, date, serverTime, buffs, mode
  S.social, S.notes, S.gear, S.vigor = social, notes, gear, vigor
  S.time = time or 50
  install_api()
  H.load()
end

-- Advance engine time in steps (default 1 s), firing due periodics.
function H.advance(seconds, step)
  step = step or 1
  local target = ShroudTime + seconds
  while ShroudTime < target - 1e-9 do
    ShroudTime = math.min(target, ShroudTime + step)
    -- the frame before's real length (H.S.nextDelta: the next step reports that, once: a hitch)
    ShroudRealDeltaTime = S.nextDelta or step
    S.nextDelta = nil
    ShroudPlayerGold = S.char.present and S.char.gold or 0   -- per-frame globals
    local pos = S.pos or { 0, 0, 0 }
    ShroudPlayerX, ShroudPlayerY, ShroudPlayerZ = pos[1], pos[2], pos[3]
    ShroudPlayerCurrentHealth, ShroudPlayerCurrentFocus = S.char.hp, S.char.focus
    ShroudServerTime = S.serverTime
    -- async sound loads finish
    local still = {}
    for _, c in ipairs(S.pendingClips) do
      if ShroudTime < c.due then
        still[#still + 1] = c
      elseif c.id then                             -- a handle's slot (API 34)
        if S.clipState[c.id] == "loading" then
          if c.fail then S.clipState[c.id] = "failed" else S.clips[c.id], S.clipState[c.id] = c.name, "ready" end
        end
      else
        S.clips[#S.clips + 1] = c.name
      end
    end
    S.pendingClips = still
    -- buffs count down; expired ones drop off and the change callback fires
    local kept, changed = {}, false
    for _, b in ipairs(S.buffs) do
      if b.remaining and b.remaining > 0 then b.remaining = b.remaining - step end
      if b.remaining and b.remaining <= 0 and not b.permanent then changed = true else kept[#kept + 1] = b end
    end
    S.buffs = kept
    if changed then H.callback("ShroudOnBuffsChanged") end
    local due = {}
    for name in pairs(S.periodics) do due[#due + 1] = name end
    table.sort(due)
    for _, name in ipairs(due) do
      local p = S.periodics[name]
      if p and ShroudTime >= p.due - 1e-9 then
        p.due = p.due + p.period
        if not p.repeating then S.periodics[name] = nil end
        H.call(p.fn)
      end
    end
  end
end

-- Gained XP lands in both the total and the pool.
function H.gain(adv, prod, fireCallback)
  S.char.adv = S.char.adv + (adv or 0)
  S.char.prod = S.char.prod + (prod or 0)
  S.char.advPool = S.char.advPool + (adv or 0)
  S.char.prodPool = S.char.prodPool + (prod or 0)
  if fireCallback ~= false then
    if (adv or 0) > 0 then H.callback("ShroudOnExperienceGain", "Adventurer", adv) end
    if (prod or 0) > 0 then H.callback("ShroudOnExperienceGain", "Producer", prod) end
  end
end

-- Gold arrives (positive) or is spent (negative).
function H.goldChange(delta)
  S.char.gold = S.char.gold + delta
end

-- Combat chat lines, e.g. { kind = "death", fromYou = true, target = "Wolf" }.
function H.combat(events)
  for _, e in ipairs(events) do
    for _, k in ipairs({ "fromYou", "toYou", "fromYourPet", "toYourPet", "party" }) do
      if e[k] == nil then e[k] = false end
    end
    e.source, e.target, e.amount, e.skill = e.source or "", e.target or "", e.amount or 0, e.skill or ""
  end
  -- H.S.eventObjects: like the buff list in game, events as objects read by field only (real
  -- userdata on LuaJIT via newproxy).
  if S.eventObjects then
    local proxy = rawget(_G, "newproxy")
    for i, e in ipairs(events) do
      if proxy then
        local u = proxy(true)
        getmetatable(u).__index = e
        events[i] = u
      else
        events[i] = setmetatable({}, { __index = e })
      end
    end
  end
  return H.callback("ShroudOnCombatEvents", events, 0)
end

-- Items arrive in the bags: H.items({ { "Iron Ore", 5 }, { "Wolf Pelt", 1 } }, dropped).
function H.items(list, dropped)
  local items = {}
  for _, it in ipairs(list) do
    local row = { name = it[1], quantity = it[2], icon = -1 }
    for k, v in pairs(it[3] or {}) do row[k] = v end     -- API 52's fields: { isQuest = true, ... }
    items[#items + 1] = row
  end
  -- H.S.itemObjects: the list and its rows as game objects (a C# list: Count and 0-based indexes; real userdata on
  -- LuaJIT via newproxy, else tables read through __index).
  if S.itemObjects then
    local proxy = rawget(_G, "newproxy")
    for i, r in ipairs(items) do
      if proxy then
        local u = proxy(true)
        getmetatable(u).__index = r
        items[i] = u
      else
        items[i] = setmetatable({}, { __index = r })
      end
    end
    if proxy then
      local shown, rows = proxy(true), items
      getmetatable(shown).__index = function(_, k)
        if k == "Count" then return #rows end
        if type(k) == "number" then return rows[k + 1] end
        return nil
      end
      items = shown
    else
      items = setmetatable({}, { __index = items })
    end
  end
  return H.callback("ShroudOnItemsGained", items, dropped or 0)
end

function H.detail() return S.windows.toolbox_daily_detail end
-- The Loot Tracker item list as { { name, count }, ... } in display order.
function H.detailRows()
  local out = {}
  for _, row in ipairs(H.detail():Find("list").children or {}) do
    out[#out + 1] = { row.children[1].text, row.children[2].text, row.children[3] and row.children[3].text,
                      row.children[3] and row.children[3].tooltip }
  end
  return out
end

-- The item names a recorded web request asked SotANET for.
function H.requestedItems(n)
  local out = {}
  for v in S.requests[n].url:gmatch("item=([^&]*)") do
    out[#out + 1] = (v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
  end
  return out
end

-- Answers web request n (ok, status, body, err), as ShroudOnHttpResponse.
function H.httpRespond(n, ok, status, body, err)
  S.requests[n].done = true
  return H.callback("ShroudOnHttpResponse", n, ok, status, body, err)
end

-- Adds effects ({ name = , remaining = , debuff = , icon = , permanent = }) and fires the callback.
-- `silent`: the game doesn't fire ShroudOnBuffsChanged (reported 2026-09-28: no debuff sound).
function H.addBuffs(list, silent)
  for _, b in ipairs(list) do
    b.total = b.total or b.remaining             -- full duration (for H.S.durationMode)
    S.buffs[#S.buffs + 1] = b
  end
  if silent then return end
  return H.callback("ShroudOnBuffsChanged")
end

-- The player clicks the n-th visible icon of a bar row: a gesture while the handler runs.
function H.clickSlot(row, n)
  local slot = H.slots(row)[n]
  assert(slot, "no visible slot " .. n .. " in " .. row)
  S.gesture = true
  local ok, err = pcall(H.call, slot.children[1].onClick, slot.children[1])
  S.gesture, S.gestureUses = false, 0
  if not ok then error(err, 2) end
end

function H.removeBuff(name)
  local kept = {}
  for _, b in ipairs(S.buffs) do if b.name ~= name then kept[#kept + 1] = b end end
  S.buffs = kept
  return H.callback("ShroudOnBuffsChanged")
end

function H.frame() return S.frames.toolbox_buffs end
function H.vitals() return S.frames.toolbox_vitals end
function H.hud() return S.frames.toolbox_hud end
function H.combatHud() return S.frames.toolbox_combat end
-- The combat HUD's shown rows as "label=value" strings.
function H.combatRows()
  local out = {}
  for _, group in ipairs(S.frames.toolbox_combat:Find("combat_rows").children) do
    local line = group.children[2]                     -- { light slab, the row }
    if line and group.visible ~= false then
      out[#out + 1] = line.children[1].text .. "=" .. line.children[2].text
    end
  end
  return out
end
-- The first shown combat row's group: { light slab, line }.
function H.combatGroup(n)
  local k = 0
  for _, group in ipairs(S.frames.toolbox_combat:Find("combat_rows").children) do
    if group.children[2] and group.visible ~= false then
      k = k + 1
      if k == (n or 1) then return group end
    end
  end
end
function H.setCombat(on)
  S.combat = on
  return H.callback("ShroudOnCombatModeChanged", on)
end
-- Visible slots of a bar row ("buffs" / "debuffs") as their slot tables.
function H.slots(row)
  local out = {}
  local frame = S.frames.toolbox_buffs or S.frames.toolbox_hud     -- own strip, or glued
  for _, slot in ipairs(frame:Find(row).children) do
    if slot.visible ~= false then out[#out + 1] = slot end
  end
  return out
end
-- The equipment bar's strip, and its visible slots (the icon's tooltip is slot.children[1].tooltip).
-- The player targets something (a table as H.S.target describes) or nothing (nil), and the game fires
-- ShroudOnTargetChanged. H.S.target can also be changed without the callback (health going down).
-- The party (see install_api), then ShroudOnPartyChanged as the game sends it. nil: no party.
function H.setParty(list)
  S.party = list
  return H.callback("ShroudOnPartyChanged")
end

function H.setTarget(t)
  S.target = t
  return H.callback("ShroudOnTargetChanged", t and t.id or -1, t and t.name or "")
end
function H.targetFrame() return S.frames.toolbox_target end
-- Your pet: { name, hp, maxHp, summon } (what ShroudGetPetInfo reports), or nil for none out.
function H.setPet(p) S.pet = p end

-- The skills sheet changes (levels, when levelsChanged isn't false) and ShroudOnSkillsChanged fires.
-- Entries: { key = "Fireball", trainedLevel = 40 } (id and name filled in).
function H.setSkills(list, levelsChanged)
  for i, sk in ipairs(list or {}) do
    sk.id = sk.id or i
    sk.name = sk.name or sk.key
    sk.level = sk.level or sk.trainedLevel
  end
  S.skills = list
  return H.callback("ShroudOnSkillsChanged", levelsChanged ~= false)
end

-- The skill activity strip (skills.lua): its frame, and its visible slots (Columns: frame Row, Bar, Label).
function H.skillsFrame() return S.frames.toolbox_skills end
function H.skillSlots()
  local out = {}
  local f = S.frames.toolbox_skills
  local box = f and f:Find("skills")
  for _, c in ipairs(box and box.children or {}) do
    if c.id ~= "sk_placeholder" and c.id ~= "sk_pause" and c.visible ~= false then out[#out + 1] = c end
  end
  return out
end
-- The n-th visible skill slot's training click areas: the left half (open), the markers (train, unlearn); nil
-- without them. Clicking one is a gesture.
function H.skillMarks(n)
  local slot = H.skillSlots()[n]
  local kids = slot and slot.children[1].children
  local overlay = kids and kids[#kids]
  if not overlay or overlay.kind ~= "Row" then return nil end
  return overlay.children[1], overlay.children[2].children
end
function H.clickSkillPart(n, part)          -- part: "open", "train", "stop" or "unlearn"
  local open, marks = H.skillMarks(n)
  assert(open, "no training click areas on skill slot " .. n)
  local target = open
  if part == "train" then target = marks[1] elseif part == "stop" then target = marks[2]
  elseif part == "unlearn" then target = marks[#marks]
  elseif part ~= "open" then error("no such skill marker: " .. tostring(part), 2) end
  S.gesture = true
  local ok, err = pcall(H.call, target.onClick, target)
  S.gesture, S.gestureUses = false, 0
  if not ok then error(err, 2) end
end

-- The skill strip's Pause skills tile (its Column; nil when not built), and a click on its picture (a gesture).
function H.skillPause()
  local f = S.frames.toolbox_skills
  return f and f:Find("sk_pause")
end
function H.clickSkillPause()
  local tile = H.skillPause()
  assert(tile and tile.visible ~= false, "no Pause skills tile on the skill strip")
  local pic = tile.children[1].children[1]
  S.gesture, S.gestureUses = true, 0
  local ok, err = pcall(H.call, pic.onClick, pic)
  S.gesture, S.gestureUses = false, 0
  if not ok then error(err, 2) end
end

-- The player clicks the n-th visible skill icon: a gesture while the handler runs.
function H.clickSkill(n)
  local slot = H.skillSlots()[n]
  assert(slot, "no visible skill slot " .. n)
  local icon = slot.children[1].children[1]
  S.gesture = true
  local ok, err = pcall(H.call, icon.onClick, icon)
  S.gesture, S.gestureUses = false, 0
  if not ok then error(err, 2) end
end

-- You die (true) or are resurrected (false): ShroudOnDeathChanged.
function H.setDead(dead)
  S.char.dead = dead == true
  return H.callback("ShroudOnDeathChanged", dead == true)
end
-- The element holding e (nil for a frame or window, or one never added).
function H.parentOf(e) return PARENT[e] end
-- The target row (own strip, or in the Toolbelt).
function H.targetRow()
  for _, id in ipairs({ "toolbox_target", "toolbox_buffs", "toolbox_hud" }) do
    local f = S.frames[id]
    local row = f and f:Find("target")
    if row then return row end
  end
  return nil
end
-- Visible effect slots of the target row.
function H.targetSlots()
  local out = {}
  local row = H.targetRow()
  row = row and row:Find("target_body") or row          -- mirrored: the icons are under the name line
  for _, slot in ipairs(row and row.children or {}) do
    if slot.id ~= "target_info" and slot.id ~= "target_hint" and slot.id ~= "target_name" and slot.visible ~= false
    then out[#out + 1] = slot end
  end
  return out
end
function H.gearFrame() return S.frames.toolbox_gear end
function H.gearSlots()
  local out = {}
  local frame = S.frames.toolbox_gear or S.frames.toolbox_buffs or S.frames.toolbox_hud  -- own, or glued
  for _, slot in ipairs(frame:Find("gear").children) do
    if slot.visible ~= false then out[#out + 1] = slot end
  end
  return out
end
function H.playedNames()
  local out = {}
  for _, p in ipairs(S.played) do out[#out + 1] = p.name end
  return table.concat(out, ",")
end

function H.daily() return S.windows.toolbox_daily end
function H.dailyText(id) return H.daily():Find(id).text end

-- A brand-new player: nothing saved, not welcomed yet.
-- Guild membership and message of the day, no callback (as if the guild data just loaded: the
-- next tick sees it). Set it after H.boot; it survives H.reload and H.restart.
function H.setGuild(name, motd)
  S.social.inGuild = name ~= nil
  S.social.guildName = name or ""
  S.social.guildMotd = motd or ""
  S.social.motdGetter = nil
end

-- The guild message changes while playing: the host notices and fires ShroudOnSocialChanged.
function H.setMotd(motd)
  S.social.guildMotd = motd
  S.social.motdGetter = nil
  return H.callback("ShroudOnSocialChanged")
end

-- API 18: only the guild message getter changes, and ShroudOnGuildMotdChanged fires (the social summary
-- keeps its old copy).
function H.guildMotdChanged(motd)
  S.social.motdGetter = motd
  return H.callback("ShroudOnGuildMotdChanged", motd)
end

-- A buff's category as the game gives it (API 23): `category` when a test sets one, otherwise from the
-- names seen in game (food, Obsidian potions, shrine blessings), Creature for a debuff, else Skill.
function H.categoryOf(e)
  if e.category then return e.category end
  local n = e.name or ""
  if n:find("^RuneFood_") then return "Food" end
  if n:find("^BlessingOf") then return "Potion" end
  if n:find("^POT_") or n:find("^Rune_Reward_Blessing") then return "Blessing" end
  if e.debuff then return "Creature" end
  return "Skill"
end

-- API 18 result events, with the documented fields (see the reference): a list of results + dropped.
function H.inventoryChanged() return H.callback("ShroudOnInventoryChanged") end
function H.craftResults(results, dropped) return H.callback("ShroudOnCraftResults", results, dropped or 0) end
function H.gatherResults(results, dropped) return H.callback("ShroudOnGatherResults", results, dropped or 0) end
function H.craftingState(state)
  S.craftingState = state
  return H.callback("ShroudOnCraftingStateChanged", state)
end

-- Worn gear: { { name, durability, maxDurability [, icon] }, ... }. No event: the game has none.
function H.setGear(list) S.gear = list end

-- Vigor changes: { vigor = 64, percent = 64, ... } (missing fields get defaults) or nil, + ShroudOnVigorChanged.
function H.setVigor(v)
  if v then
    v = { vigor = v.vigor, max = v.max or 100, percent = v.percent or math.floor(v.vigor), rested = v.rested == true,
          healthRegenBonus = v.healthRegenBonus or 0, focusRegenBonus = v.focusRegenBonus or 0,
          critBonus = v.critBonus or 0 }
  end
  S.vigor = v
  return H.callback("ShroudOnVigorChanged", v and copy(v) or nil)
end

-- Notification counts / flags change (fields as ShroudGetNotifications), + ShroudOnNotificationsChanged.
function H.setNotes(fields)
  for k, v in pairs(fields) do S.notes[k] = v end
  return H.callback("ShroudOnNotificationsChanged")
end

-- The Notifications window, and one source's section in it ({ shown, title, text }).
function H.notify() return S.windows.toolbox_notify end

-- The notification HUD strip, the text / tooltip of its row i (nil when hidden), and hovering it.
function H.nhud() return S.frames.toolbox_notify_hud end
function H.nhudRow(i)
  local row = S.frames.toolbox_notify_hud:Find("nh_" .. i)
  if row.visible == false then return nil end
  return row.text, row.tooltip
end
function H.nhudHover(over)
  local panel = S.frames.toolbox_notify_hud:Find("nh_panel")
  H.call(function() panel.onHover(panel, over) end)
end
function H.notice(key)
  local w = S.windows.toolbox_notify
  if not w then return nil end
  local sec = w:Find("n_" .. key)
  return { shown = w:IsShown() and sec.visible ~= false, title = w:Find("n_" .. key .. "_title").text,
           text = w:Find("n_" .. key .. "_text").text }
end

function H.firstBoot(time) return H.boot(nil, time, true) end

function H.logs() return S.logs end
function H.clearLogs() S.logs = {} end
function H.lastLog() return S.logs[#S.logs] end
function H.logged(pattern)
  for _, l in ipairs(S.logs) do if l:find(pattern) then return true end end
  return false
end

function H.saved(key, scope)
  local t = S.memory[scopeOf(scope)]
  return t and t[key]
end

-- XP Detailed, or while it has never been built (it is built on first show) a stand-in that says
-- it isn't shown.
local NOT_BUILT = { IsShown = function() return false end,
                    Find = function() error("XP Detailed isn't built yet: open it first", 2) end }
function H.window() return S.windows.toolbox_xp or NOT_BUILT end
-- The settings window, with every category built (see allSettings); nil before it is first opened.
-- The settings window, or nil before it is first opened. Its Find(id) shows the category holding the control
-- first (only the one shown is built); everything else is the window itself.
local configProxy = setmetatable({}, { __index = function(_, k)
  local w = S.windows.toolbox_config
  if k == "Find" then
    return function(_, id)
      allSettings("toolbox_config", id)
      return S.windows.toolbox_config:Find(id)
    end
  end
  local v = w[k]
  if type(v) == "function" then return function(_, ...) return v(w, ...) end end
  return v
end })
function H.config()
  if not S.windows.toolbox_config then return nil end
  return configProxy
end
-- The settings window as the player first sees it (only the categories shown so far built).
function H.configRaw() return S.windows.toolbox_config end
function H.compact() return S.windows.toolbox_compact end
function H.compactText(id) return H.compact():Find(id).text end
function H.text(id) return H.window():Find(id).text end

return H
