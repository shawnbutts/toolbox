-- Stress: a long-played character with every list at its maximum, full bars and heavy combat. The
-- idle / combat budgets in test_perf.lua use light fixtures; these check that a veteran's saved
-- data and a busy screen don't cost dramatically more (review, 2026-09-29). They also count
-- elements created and container Add/Clear calls.
local H = require("harness")

return function(t)
  -- Measured 2026-09-29 (Lua 5.4 / LuaJIT), after the fixes these tests prompted (the gear notification
  -- read the equipment every check; BB.Track made a closure per buff per tick; Loot Tracker redrew
  -- 250 names every second):
  --   veteran idle   2 calls/s,  3.3 / 4.6 KB/s,  0 made/s
  --   full bars      0 calls/s,  8.3 / 18.2 KB/s, 0 made/s (2026-09-30: the game runs the sweeps; before,
  --                  16 calls/s and 8 made/s replacing sweep pictures); 1.1 calls/s, 9.0 / 22.9 KB/s with the
  --                  buff block showing every effect too (2026-10-03)
  --   heavy combat  67 calls/s, 61 / 75 KB/s (incl. the test's own 50 event tables a second), 0 made/s
  -- The 1.8.0 performance pass (2026-10-14, Lua 5.5): veteran idle 4.0 calls/s, 4.2 KB/s; full bars 1.1 calls/s,
  -- 6.7 KB/s (the buff block too); heavy combat 66.6 calls/s, 60.5 KB/s; 0 made/s.
  -- STRESS_PRINT=1 lua tests/run.lua stress prints them. Limits leave headroom.
  local LIMITS = {
    veteran = { calls = 10, kb = 12, made = 1 },
    bars = { calls = 10, kb = 30, made = 1 },
    combat = { calls = 90, kb = 120, made = 2 },
  }

  local CHAR = "character:Tester"
  local DAY = "local:2026-09-27"                 -- the harness's default date

  -- UI calls, KB of garbage and elements created per second over `secs` seconds (`each` before
  -- every second).
  local function measure(secs, each)
    local calls = 0
    local mt = getmetatable(H.S.windows.toolbox_config or H.S.windows.toolbox_compact or H.S.frames.toolbox_buffs)
    local saved = {}
    for _, m in ipairs({ "SetText", "SetStyle", "SetTooltip", "SetValue", "SetVisible", "SetUV", "SetTexture",
                         "SetSize", "SetColor", "Add", "Clear" }) do
      saved[m] = mt[m]
      mt[m] = function(self, ...)
        calls = calls + 1
        return saved[m](self, ...)
      end
    end
    local made0 = H.S.constructed or 0
    -- The harness's saved-var writes and flush copy the values (the game does it in C#): not Toolbox's garbage. It
    -- grew with the saved data (a full set of map overlays, 2026-10-13).
    local flush, store, hostKb = ShroudFlushSavedVars, ShroudSetSavedVar, 0
    local function host(fn)
      return function(...)
        local b = collectgarbage("count")
        local r = fn(...)
        hostKb = hostKb + collectgarbage("count") - b
        return r
      end
    end
    ShroudFlushSavedVars, ShroudSetSavedVar = host(flush), host(store)
    collectgarbage("collect")
    collectgarbage("stop")
    local before = collectgarbage("count")
    for s = 1, secs do
      if each then each(s) end
      H.advance(1)
    end
    local kb = collectgarbage("count") - before - hostKb
    collectgarbage("restart")
    ShroudFlushSavedVars, ShroudSetSavedVar = flush, store
    for m, f in pairs(saved) do mt[m] = f end
    return calls / secs, kb / secs, ((H.S.constructed or 0) - made0) / secs
  end

  local function within(what, limit, calls, kb, made)
    if os.getenv("STRESS_PRINT") then
      print(string.format("  %s: %.1f calls/s, %.1f KB/s, %.1f made/s", what, calls, kb, made))
    end
    t.ok(calls <= limit.calls, string.format("%s: %.1f UI calls/s (limit %d)", what, calls, limit.calls))
    -- garbage only under standard Lua: LuaJIT's count includes its compiler's own allocations and
    -- varied 17-38 KB/s run to run for the same scenario (2026-09-29)
    if not rawget(_G, "jit") then
      t.ok(kb <= limit.kb, string.format("%s: %.1f KB/s of garbage (limit %d)", what, kb, limit.kb))
    end
    t.ok(made <= limit.made, string.format("%s: %.1f elements created/s (limit %d)", what, made, limit.made))
  end

  local function noErrors(what)
    for _, l in ipairs(H.logs()) do
      t.no(l:find("Couldn't") or l:find("error") or l:find("too fast"), what .. ": " .. l)
    end
  end

  -- Saved data of a character that has played a lot: every list at its cap. `corrupt` mixes in
  -- wrong types and out-of-range values alongside.
  local function veteranDisk(corrupt)
    local items = {}
    for i = 1, 250 do items[string.format("Loot Item %03d", i)] = i end   -- Daily.MAX_KINDS
    local history = {}
    for i = 1, 20 do
      history[i] = { when = string.format("%02d:%02d", 10 + i % 10, i), title = "Notice " .. i,
        text = "A long notice text that goes on for a while so that it needs its tooltip " .. i .. ". "
          .. string.rep("More words. ", 10) }
    end
    local parts, extra = {}, {}
    for i = 1, 20 do
      parts[i] = "GroupPart" .. i
      extra[i] = "ExtraName" .. i
    end
    local prices = {}
    for i = 1, 250 do
      prices[string.format("loot item %03d", i)] = { avg = i * 3, sold = i, last = "2026-09-20", day = DAY }
    end
    -- Map overlays at their room (OV.BUDGET, the character file's share): Novia's 10 full (the shown one's 39 places
    -- on the map), and 90 other scenes with two overlays of 12 places each; as saved (packed places; marked "%E").
    local function packed(n)
      local each = {}
      for i = 1, n do
        each[i] = string.format("%d|A long place name %03d|-%d|12|%d|5|8", i, i, 1000 + i, 2000 + i)
      end
      return table.concat(each, ";")
    end
    local scenes, nextId = {}, 1
    local function addScene(raw, n, places)
      local list = {}
      for o = 1, n do
        list[o] = { id = nextId, name = "Overlay number " .. o, icon = "star", color = "Blue", nextPlace = places + 1,
                    places = packed(places) }
        nextId = nextId + 1
      end
      scenes[raw] = { scene = "A scene with a long name " .. raw, shown = list[1].id, list = list }
    end
    addScene("Novia", 10, 39)
    for i = 1, 90 do addScene(string.format("Scene_%03d_R4_Long_Raw_Name", i), 2, 12) end
    local disk = {
      [CHAR] = {
        map_overlays = { v = 2, nextId = nextId, scenes = scenes, ["%E"] = 1 },
        daily = { v = 1, key = DAY, gold = 123456, kills = 900, a = 5000000, p = 2000000, items = items, dropped = 3,
                  last = {} },
        daily_detail = { open = false, values = true },
        notify_history = { v = 1, list = history },
        buffbar = { show = true, group = parts },
        consumables = { show = true, extra = extra },
        combat = { show = true, stats = { "MagicResistance", "CombatHealthRegen", "CombatFocusRegen", "Dodge",
                                          "Parry", "Block", "Strength", "Dexterity" } },
      },
      account = { prices = { v = 1, items = prices } },
    }
    if corrupt then
      local c = disk[CHAR]
      c.daily.items["Bad Count"] = -5                       -- invalid: the whole day is discarded
      c.notify_history.list[5] = "not a table"
      c.notify_history.list[25] = { title = "past the cap", text = "x" }
      c.buffbar.group[21] = 42
      c.buffbar.size = 9999
      c.consumables.extra[3] = false
      c.consumables.x = "left"
      c.combat.stats[9] = { "table" }
      c.gear = { threshold = 7, show = "yes" }
      c.vitals = { width = -3, scale = "big", bg = 12 }
      disk.account.prices.items["weird"] = { avg = "cheap", day = DAY }
      c.buff_durations = { v = 2, durations = { Light = "long", Heal = -1 } }
      c.session = { v = 1, broken = true }
    end
    return disk
  end

  local function openEverything()
    for _, c in ipairs({ "/tbx xp", "/tbx xpdetailed", "/tbx daily", "/tbx dd", "/tbx buffs", "/tbx vitals",
                         "/tbx combat", "/tbx combat detail", "/tbx notify via hud" }) do
      H.chat(c)
    end
  end

  t.test("a veteran character (every saved list at its cap) logs in cleanly and idles within budget", function()
    H.boot(veteranDisk(false))
    H.advance(70)
    noErrors("login")
    t.eq(#(function() local n = {} for k in pairs(Toolbox.Daily.day.items) do n[#n + 1] = k end return n end)(),
      250, "the day's 250 item names kept")
    openEverything()
    H.advance(10)
    noErrors("opening everything")
    t.eq(#H.detailRows(), Toolbox.DailyDetail.MAX_ROWS, "Loot Tracker shows its maximum rows")
    t.eq(#(H.S.requests or {}), 0, "cached prices: no lookups")
    local use = Toolbox.Overlays.StorageUse()
    t.ok(use > 0.85 and use <= 1, "the overlays fill their room: " .. use)
    t.eq(#Toolbox.Overlays.Places(Toolbox.Overlays.Shown()), 39, "Novia's shown overlay read")
    t.eq(rawget(Toolbox.Overlays.List("Scene_001_R4_Long_Raw_Name")[1], "places"), nil, "other scenes' places not read")
    within("veteran idle", LIMITS.veteran, measure(60))
  end)

  -- The harness's stand-ins for the buff getters build tables and strings on every call, which the
  -- game doesn't do on the Lua side; for a measurement of Toolbox's own garbage, swap in ones that
  -- return the same values without allocating (the list must not change while they're in place).
  local function quietBuffGetters()
    local names, tips, left, n = {}, {}, {}, ShroudGetBuffCount()
    for i = 0, n - 1 do
      names[i], tips[i], left[i] = ShroudGetBuffName(i), ShroudGetBuffTooltip(i), ShroudGetBuffTimeRemaining(i)
    end
    local t0 = ShroudTime
    ShroudGetBuffCount = function() return n end
    ShroudGetBuffName = function(i) return names[i] or "Invalid" end
    ShroudGetBuffTooltip = function(i) return tips[i] or "" end
    ShroudGetBuffTimeRemaining = function(i)
      local l = left[i]
      if not l then return -1 end
      if l <= 0 then return l end                         -- permanent
      return math.max(0, l - (ShroudTime - t0))
    end
  end

  t.test("full bars (30 buffs and debuffs, consumables, 12 worn items to repair) within budget", function()
    H.boot()
    H.S.durationMode = "remaining"
    H.advance(Toolbox.BuffBar.SETTLE + 1)
    H.chat("/tbx buffs")
    H.chat("/tbx vitals")
    H.chat("/tbx notify via hud")
    H.chat("/tbx buffs block on")                      -- and every effect again on the buff block
    H.chat("/tbx buffs group after off")               -- all 20 on the bar, none grouped
    -- long enough that none runs out during the measurement
    local list = {}
    for i = 1, 20 do list[#list + 1] = { name = "Buff" .. i, remaining = 90 + i * 60, icon = i } end
    for i = 1, 10 do list[#list + 1] = { name = "Bane" .. i, remaining = 80 + i * 10, icon = 40 + i, debuff = true } end
    for i = 1, 4 do
      list[#list + 1] = { name = "RuneFood_Dish" .. i, remaining = 600 * i, total = 29088, icon = 60 + i }
    end
    list[#list + 1] = { name = "BlessingOfStamina", remaining = 300000, total = 604800, icon = 70 }
    H.addBuffs(list)
    local gear = {}
    for i = 1, 12 do gear[i] = { name = "Worn Piece " .. i, durability = i, maxDurability = 100 } end
    H.setGear(gear)
    H.advance(12)
    noErrors("full bars")
    t.eq(#H.slots("buffs"), 20)
    t.eq(#H.slots("debuffs"), 10)
    t.eq(#H.gearSlots(), 12)
    quietBuffGetters()
    local calls, kb, made = measure(60)
    within("full bars", LIMITS.bars, calls, kb, made)
    t.ok(made < 0.5, string.format("sweeps make no elements (the game runs them): %.1f/s", made))
  end)

  t.test("heavy combat (50 lines a second, 6 targets, a full fight history) within budget", function()
    H.boot()
    for _, c in ipairs({ "/tbx combat", "/tbx combat detail", "/tbx buffs", "/tbx vitals", "/tbx xp", "/tbx daily" }) do
      H.chat(c)
    end
    H.advance(70)
    -- ten finished fights first (the session keeps C.HISTORY)
    for f = 1, Toolbox.Combat.HISTORY + 2 do
      H.setCombat(true)
      H.combat({ { kind = "hit", fromYou = true, amount = 100 + f, rune = "Thrust", runeId = 10, target = "Wolf",
                   targetKey = f, damageType = "blade", time = ShroudTime },
                 { kind = "death", fromYou = true, target = "Wolf", targetKey = f, time = ShroudTime } })
      H.advance(2)
      H.setCombat(false)
      H.advance(14)
    end
    H.setCombat(true)
    local types = { "blade", "fire", "earth", "poison", "bludgeon", "air" }
    local calls, kb, made = measure(60, function()
      local batch = {}
      for i = 1, 50 do
        local k = i % 6 + 1
        if i % 5 == 0 then
          batch[i] = { kind = "hit", toYou = true, amount = 30, rune = "Bite", runeId = 900 + k, source = "Wolf " .. k,
                       sourceKey = 100 + k, damageType = types[k], time = ShroudTime }
        elseif i % 7 == 0 then
          batch[i] = { kind = "heal", fromYou = true, amount = 80, overheal = 20, rune = "Heal", runeId = 7,
                       time = ShroudTime }
        else
          batch[i] = { kind = i % 3 == 0 and "critical" or "hit", fromYou = true, amount = 50 + i,
                       rune = "Skill " .. (i % 10), runeId = 200 + i % 10, target = "Wolf " .. k, targetKey = 100 + k,
                       damageType = types[k],
                       time = ShroudTime }
        end
      end
      H.combat(batch)
      H.gain(300, 0)
    end)
    noErrors("heavy combat")
    within("heavy combat", LIMITS.combat, calls, kb, made)
  end)

  -- The add-on's on-screen text (docs: 65,536 characters per add-on, labels, tooltips, choices...) at its
  -- worst: a veteran's data, every window and strip open, full bars and a target, a full notification
  -- history, then each settings page and every guide topic and the version window in turn. Measured
  -- 2026-10-02: 35,094 characters with everything open, 40,327 at the peak; most of it is the 30 buff and
  -- 8 target tooltips (~400 characters each here: the game cuts a tooltip at 512). STRESS_PRINT=1 prints it.
  -- 2026-10-13: 47,712 at the peak (the guide's Commands topic, 4,790), so guide topics and a version's notes are
  -- now held to Docs.TOPIC_MAX (3,500): 46,641, the Sounds settings page the biggest addition (Today and the Loot
  -- Tracker the guide's, 46,307). 2026-10-15: 46,703 with the crafting planner's Plan (four 30-choice slots,
  -- each with what its pick adds). The limit leaves room for the game counting more than the harness.
  -- 2026-10-28 (review 66): at the client's 25 HUD frames (the harness's documented 8 had left strips unbuilt) and
  -- API 55 with a 12-member party, 4 effects each (the Party Toolbelt's defaults): 1,659 elements and 48,719
  -- characters at first, so the Loot Tracker shows 30 item rows (60), Combat Detailed 6 skills and 6 fights (8, 10)
  -- in 20 timeline columns (30): 1,495 and 44,099; with the buff block's 30 slots (40), 1,454. A full 16-member
  -- party with 6 effects each is test_party's. 2026-11-01: with the aggro meter's six rows on its own strip (more than
  -- its Toolbelt line), 1,475 and 43,871 (1,577 elements at the peak). 2026-12-01: with the pet strip and the location
  -- strip (left out until then, 1,513 with its needle), trimmed (owner): the Loot Tracker's 20 rows, XP Detailed's 20
  -- columns a track, the buff block's 24 slots, the skill level's two outline copies: 1,417 (1,507 at the peak); with
  -- the Farm window open (1.13.0, 12 rows), 1,472.
  -- STRESS_PRINT=1 lists the elements a frame or window holds; STRESS_DEEP=<id> (STRESS_DEPTH=n) breaks one down.
  -- 50,000 since 2026-12-09 (owner): Docs or the version notes beside Map overlays or the planner, 48,477 measured
  LIMITS.text = 50000
  t.test("on-screen text at its worst stays well inside the game's 65,536 characters", function()
    local frames = H.MAX_HUD_FRAMES
    H.MAX_HUD_FRAMES = 25
    local ok, err = pcall(function()
    H.boot(veteranDisk(false))
    H.advance(70)
    openEverything()
    H.chat("/tbx party on")
    H.chat("/tbx party watch add Buff")
    local members = {}
    for i = 1, 12 do
      local runes = {}
      for k = 1, 4 do
        runes[k] = { RuneName = (k % 2 == 0 and "Bane" or "Buff") .. k, RuneId = k, IsDebuff = k % 2 == 0,
          IconId = k, Category = "Other", StackCount = 1, Effects = { { Description = "", Value = 0,
          CurrentDuration = 30, TotalDuration = 60, TotalTick = 0 } } }
      end
      members[i] = { name = i == 1 and "Tester" or ("A Party Member " .. i), hp = 500, maxHp = 1000, focus = 50,
                     maxFocus = 100, buffs = runes }
    end
    H.setParty(members)
    if not Toolbox.BuffBar.IsEnabled() then H.chat("/tbx buffs") end   -- the veteran's was on: the toggle hid it
    H.chat("/tbx buffs block on")                                     -- every effect again, short tooltips
    H.chat("/tbx skills on")                                          -- the skill activity strip
    H.chat("/tbx combat shout on")                                    -- and the Toolbelt's shout overlay
    H.chat("/tbx buffs group after off")
    H.chat("/tbx target on")
    H.chat("/tbx target text on")
    local effects = {}
    for i = 1, 10 do
      effects[i] = { name = "Effect " .. i, remaining = 20 + i, total = 60, icon = 80 + i, debuff = i % 2 == 0,
                     tooltip = string.rep("A long effect description. ", 18) }
    end
    -- the aggro meter (its own strip: more than the Toolbelt's line), the game's six with long names
    H.chat("/tbx aggro on")
    H.chat("/tbx aggro toolbelt off")
    -- the location strip with its needle (API 38) and the shown overlay's line
    H.S.files["toolbox/skillmarks.png"], H.S.files["toolbox/launcher.png"] = true, true
    H.chat("/tbx location on")
    -- a bar style (owner, 2026-12-04): the health bars', target's and pet's bars each in a slot with a picture
    H.S.files["toolbox/bars.png"] = true
    H.chat("/tbx bars glossy")
    -- the pet strip, every icon slot taken
    H.chat("/tbx pet on")
    local petBuffs = {}
    for i = 1, Toolbox.Pet.SLOTS + 2 do
      petBuffs[i] = { name = "A Long Pet Effect Name " .. i, id = 900 + i, left = 30 * i, total = 600,
                      debuff = i % 3 == 0, dismissable = i == 1 }
    end
    H.setPet{ name = "An Elder Wyrmling With A Long Name\n<Tester>", hp = 5000, maxHp = 9000, buffs = petBuffs }
    local aggro = { target = "A Party Member 2", entries = {} }
    for i = 1, 6 do
      aggro.entries[i] = { name = i == 3 and "Tester" or ("A Party Member " .. (i + 1)), value = 1000 - i * 100,
                           share = 1 - i * 0.1, unreachable = i == 6, you = i == 3 }
    end
    H.setTarget{ id = 3, name = "An Ancient Elder Dragon of the Northern Wastes", hp = 900000, maxHp = 1000000,
                 focus = 400, maxFocus = 500, effects = effects, aggro = aggro }
    local list, tip = {}, string.rep("What this effect does, at length. ", 12)    -- ~400 characters
    for i = 1, 20 do list[#list + 1] = { name = "Buff" .. i, remaining = 90 + i * 60, icon = i, tooltip = tip } end
    for i = 1, 20 do                  -- a second effect each, its tooltip merged into the icon's, at the cap
      list[#list + 1] = { name = "Buff" .. i, remaining = 60 + i * 60, icon = i,
                          tooltip = string.rep("And more. ", 9) .. i }
    end
    for i = 1, 10 do
      list[#list + 1] = { name = "Bane" .. i, remaining = 80 + i * 10, icon = 40 + i, debuff = true, tooltip = tip }
    end
    H.addBuffs(list)
    for n = 1, Toolbox.Notify.Hud.KEEP do
      H.setMotd(string.rep("Guild news, line " .. n .. ". ", 12))
      H.advance(1)
    end
    H.advance(10)
    noErrors("everything open")
    t.eq(#H.slots("buffs") + #H.slots("debuffs"), 30, "every buff and debuff on the bar")
    t.eq(#H.targetSlots(), Toolbox.Target.SLOTS)
    t.eq(Toolbox.Notify.Hud.Count(), Toolbox.Notify.Hud.KEEP)
    local base = H.S.text
    H.chat("/tbx config")
    local cats = H.configRaw():Find("category")
    for _, label in ipairs(cats.choices) do H.change("toolbox_config", "category", label) end
    H.chat("/tbx docs")
    local pick = H.S.windows.toolbox_docs:Find("docs_pick")
    for _, topic in ipairs(pick.choices) do H.call(function() pick.onChange(pick, topic) end) end
    H.chat("/tbx version")
    H.advance(5)
    H.chat("/tbx overlay window")                  -- the 8th window's third user: a full overlay's places here
    H.change("toolbox_config", "category", "Map & location")
    H.advance(2)
    -- and its fourth, the crafting planner: a recipe with four 30-choice slots, every choice with seven stats
    local ings = {}
    for g = 1, 4 do
      local choices = {}
      for c = 1, 30 do
        local stats = { { key = "weight", value = 1.25 } }
        for k = 1, 6 do
          stats[#stats + 1] = { key = "stat:S" .. k, value = c * 0.01 + k, name = "Long Stat Name Number " .. k }
        end
        choices[c] = { name = "A Long Material Name " .. g .. "-" .. c, key = "item:" .. string.rep(tostring(g), 30)
          .. string.format("%02d", c), have = c, carried = c, stats = stats }
      end
      ings[g] = { name = "Material Slot " .. g, quantity = 7, have = 30, group = true, choosable = true,
                  choiceCount = 30, choices = choices }
    end
    for i = 5, 12 do ings[i] = { name = "Plain Ingredient Number " .. i, key = "item:" .. string.rep("f", 30) .. i,
                                 quantity = 3, have = 1 } end
    H.S.recipes = { [99] = { id = 99, name = "An Augmented Masterwork Plate Chest Armor", station = "Blacksmithing",
      categoryKey = "Crafting_Blacksmithing", ingredients = ings,
      results = { { name = "An Augmented Masterwork Plate Chest Armor", quantity = 1,
                    stats = { { key = "resistance", value = 9 } } } } } }
    H.chat("/tbx plan augmented masterwork")
    H.change("toolbox_planner", "pl_view", "Plan")
    H.chat("/tbx farm")                            -- the Farm window (its own from API 41): its rows are built empty
    H.chat("/tbx farm hud on")                     -- the Farm HUD, built with settings open (to place it): its five
    H.advance(1)                                   -- lines hidden with nothing planted
    t.ok(H.S.frames.toolbox_farmhud ~= nil, "the Farm HUD built")
    H.advance(2)
    noErrors("settings, the guide, the version, Map overlays and planner windows")
    if os.getenv("STRESS_PRINT") then
      print(string.format("  text: %d characters with everything open, %d at the peak (limit %d); %d elements, %d at"
        .. " the peak", base, H.S.textPeak, LIMITS.text, H.S.live, H.S.livePeak))
      local function count(e)
        local n = 1
        for _, c in ipairs(e.children or {}) do n = n + count(c) end
        return n
      end
      local parts = {}
      for id, f in pairs(H.S.frames) do parts[#parts + 1] = { id, count(f) } end
      for id, w in pairs(H.S.windows) do parts[#parts + 1] = { id, count(w) } end
      table.sort(parts, function(a, b) return a[2] > b[2] end)
      for _, p in ipairs(parts) do print(string.format("    %-28s %d", p[1], p[2])) end
      local deep = os.getenv("STRESS_DEEP")
      if deep then
        local root = H.S.frames[deep] or H.S.windows[deep]
        local function walk(e, depth)
          if depth > tonumber(os.getenv("STRESS_DEPTH") or 4) then return end
          for _, c in ipairs(e.children or {}) do
            local n = count(c)
            if n >= 3 then print(string.rep("  ", depth + 2) .. tostring(c.id or c.kind) .. " " .. n) end
            walk(c, depth + 1)
          end
        end
        if root then walk(root, 0) end
      end
    end
    t.ok(H.S.textPeak <= LIMITS.text, string.format("at most %d characters of text on screen: %d",
      LIMITS.text, H.S.textPeak))
    -- elements: 1,400 measured 2026-10-03 with the buff block's 60 slots built, 1,490 after the skill strip's
    -- markers; the block has 40 slots since (the game counts MORE than the harness, against its 2,000: keep a
    -- margin); 1,520 since 2026-12-09 (owner): the version notes open beside the planner, 1,513 measured; 1,530
    -- since 2026-12-10 (owner): the Farm HUD, 1,523 measured
    t.ok(H.S.live <= 1530, "at most 1,530 live elements with everything open: " .. H.S.live)
    t.ok(H.S.frames.toolbox_party ~= nil, "the party strip built")
    t.ok(H.S.frames.toolbox_aggro ~= nil and H.S.frames.toolbox_aggro:Find("ag_row_6").visible ~= false,
      "the aggro meter built, its six rows shown")
    t.ok(H.S.frames.toolbox_pet ~= nil and H.S.frames.toolbox_pet:Find("pe_fx_" .. Toolbox.Pet.SLOTS).visible ~= false,
      "the pet strip built, every icon slot shown")
    t.ok(next(Toolbox.Hud.errors) == nil, "no strip left out")
    -- a page or topic switch builds the next before the last is gone: 1,590 measured 2026-10-28, 1,549
    -- with the buff block's 30 slots
    t.ok(H.S.livePeak <= 1650, "at most 1,650 elements at any moment: " .. H.S.livePeak)
    end)
    H.MAX_HUD_FRAMES = frames
    if not ok then error(err, 0) end
  end)

  -- The account file holds the prices, every setup and every character's shared copy: 256 KB in all (the game's
  -- limit is a whole file's, confirmed 2026-10-13). All at their caps, and nine characters, still fit.
  t.test("a full account file: 600 prices, 20 setups and nine characters fit in 256 KB", function()
    local disk = veteranDisk(false)
    local prices = disk.account.prices.items
    for i = 251, Toolbox.Prices.MAX_KEEP do
      prices[string.format("loot item %03d", i)] = { avg = i * 3, sold = i, last = "2026-09-20", day = DAY }
    end
    H.boot(disk)
    H.chat("/tbx settings share on")
    for i = 1, Toolbox.Backup.SETUP_MAX - 1 do H.chat("/tbx settings export A long setup name " .. i) end
    t.ok(H.logged("Exported your settings"), H.lastLog())
    for i = 1, 8 do
      H.logout()
      H.S.char.name = "Character" .. i
      H.callback("ShroudOnSceneLoaded", "Novia")
      H.chat("/tbx buffs")
      H.chat("/tbx vitals")
      H.advance(5)
    end
    t.ok(Toolbox.Flush() ~= false)
    local used, max = Toolbox.FileUse("account")
    if os.getenv("STRESS_PRINT") then
      print(string.format("  account file: %d of %d estimated, %d as written", used, max,
        H.JsonSize(H.S.memory.account)))
    end
    t.ok(used <= max, "estimate " .. used)
    t.ok(used >= H.JsonSize(H.S.memory.account), "the estimate is never below what is written")
    t.eq(next(Toolbox.saveRefused), nil, "nothing refused")
  end)

  t.test("maximum saved data with corrupted entries: loads, keeps what is valid, drops the rest", function()
    H.boot(veteranDisk(true))
    H.advance(70)
    noErrors("login with corrupted data")
    t.eq(next(Toolbox.Daily.day.items), nil, "an invalid day is started afresh")
    t.eq(#Toolbox.BuffBar.GroupParts(), 20, "grouping names kept, the number dropped")
    t.eq(Toolbox.BuffBar.GetSize(), Toolbox.BuffBar.SIZE_DEFAULT, "an impossible icon size falls back")
    local extra = Toolbox.Consumables.Extra()
    t.eq(#extra, 19, "extra names kept, the bad entry skipped")
    t.eq(Toolbox.Gear.Threshold(), 20, "an unknown threshold falls back")
    t.eq(Toolbox.Vitals.GetWidth(), Toolbox.Vitals.WIDTH_DEFAULT)
    openEverything()
    H.advance(5)
    noErrors("opening everything")
    local rows = 0
    for i = 1, Toolbox.Notify.Hud.KEEP do
      if H.nhudRow(i) then rows = rows + 1 end
    end
    t.ok(rows >= 1 and rows <= Toolbox.Notify.Hud.KEEP, "notification history rows: " .. rows)
  end)
end
